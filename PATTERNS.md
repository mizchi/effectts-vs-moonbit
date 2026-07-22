# EffectTS → MoonBit パターン集

Effect の API を MoonBit の名前に置換するための表ではない。Effect は**未実行のプログラムとその実行環境**を値で表し、MoonBit は `raise` と `async` を言語の制御フローに組み込む。したがって、対応には次の 3 種類がある。

| 区分 | 意味 |
| --- | --- |
| ✅ 直接対応 | 同じ目的を標準の言語機能で自然に表せる |
| ⚠️ 部分対応 | 似た API はあるが、実行モデル・表現力が異なる |
| ⛔ 非対応 | 言語機能だけでは Effect の性質を再現しない |

このリポジトリの ✅ パターンはテスト済みである。`just test` を実行すると、EffectTS と MoonBit の両方を検証できる。

## 早見表

| EffectTS | MoonBit | 区分 | 重要な差 |
| --- | --- | --- | --- |
| `Effect.succeed` / `map` / `flatMap` | 通常の式と関数呼び出し | ✅ | MoonBit はその場で実行する。Effect は未実行の値を作る |
| `Effect.gen` + `yield*` | 順番どおりの文 | ✅ | `yield*` が不要 |
| `Effect.fail` / `catchTag` | `raise` / `try ... catch` | ✅ | MoonBit の catch はパターンマッチ。未処理分は再送出する |
| `Effect.either` | `Result[T, E]` | ✅ | Effect は実行後に Either を得る。MoonBit はその場で Result を作る |
| `Effect.forEach` | `Array.map` / `for` | ✅ | MoonBit の `raise?` がコールバックの失敗を伝播できる |
| `Context` / `Layer` | 依存レコードを引数に渡す | ⚠️ | Layer の自動合成・スコープ管理は別途設計する |
| `acquireUseRelease` / `ensuring` | `defer` | ⚠️ | 同期 cleanup は直接対応。非同期 cleanup と `Exit` は別物 |
| `Effect.all({ concurrency })` | `@async.all(..., max_concurrent=)` | ⚠️ | タスク値と async 関数配列で入力の形が異なる |
| `Effect.retry` | `@async.retry` | ⚠️ | スケジュールとエラー選別の表現が異なる |
| `Effect.timeout` | `@async.with_timeout` | ⚠️ | どちらもキャンセルを伴う。失敗型の表現が異なる |
| `Stream` | `Iter`、または async ライブラリ | ⛔ | `Iter` は同期イテレータで、backpressure 付き Stream ではない |
| `Schema` | 型定義 + 個別の decoder | ⛔ | MoonBit の言語機能にランタイム schema はない |

## 1. `map` と `flatMap`: 直接スタイルへ戻す ✅

Effect は成功値を変換するたびに `map` / `flatMap` で新しい Effect を作る。

```ts
export const doublePositive = (value: number): Effect.Effect<number, PatternError.NonPositive> =>
  Effect.succeed(value).pipe(
    Effect.map((current) => current * 2),
    Effect.flatMap((doubled) =>
      doubled > 0
        ? Effect.succeed(doubled)
        : Effect.fail(new PatternError.NonPositive({ value: doubled })),
    ),
  )
```

MoonBit では、成功値はただの値である。`guard` の失敗だけが `raise` として型に現れる。

```moonbit
pub fn double_positive(value : Int) -> Int raise PatternError {
  let doubled = value * 2
  guard doubled > 0 else { raise NonPositive(doubled) }
  doubled
}
```

ここで減るのは `map` という能力ではなく、**Effect コンテナをまたぐ記法**である。ただし Effect 版はまだ実行されない。一方 MoonBit 版は呼び出した時点で実行されるので、遅延評価や実行の差し替えが要る箇所では、後述の依存注入や async の境界を明示する。

## 2. タグ付きエラーの回復: `catchTag` → `catch` ✅

Effect の `catchTag` は、指定した `_tag` の失敗だけを回復する。ほかの失敗は型に残る。

```ts
const doubleOrZero = (value: number): Effect.Effect<number> =>
  doublePositive(value).pipe(
    Effect.catchTag("NonPositive", () => Effect.succeed(0)),
  )
```

MoonBit では error constructor をマッチし、意図しないエラーは再送出する。

```moonbit
pub fn double_or_zero(value : Int) -> Int raise PatternError {
  double_positive(value) catch {
    NonPositive(_) => 0
    error => raise error
  }
}
```

`_ => 0` のような fallback にすると、想定外の失敗まで回復してしまう。Effect の `catchTag` と同じ安全性を保ちたいなら、`error => raise error` を常に書く。MoonBit は `suberror` と `raise` をシグネチャに載せ、呼び出し元へ処理または再送出を要求する。[MoonBit のエラーハンドリング仕様](https://docs.moonbitlang.com/en/stable/language/error-handling.html)

## 3. 成功・失敗を値にする: `either` → `Result` ✅

失敗をすぐに伝播せず、保存・比較・複数結果の収集をしたいときは、両方とも結果をデータにできる。

```ts
const outcome = doublePositive(value).pipe(Effect.either)
// Effect<Either.Either<number, PatternError.NonPositive>, never, R>
```

```moonbit
pub fn double_positive_result(value : Int) -> Result[Int, PatternError] {
  Ok(double_positive(value)) catch {
    error => Err(error)
  }
}
```

Effect の `either` は error channel を `never` にするが、Effect の実行境界は残る。MoonBit の `Result` はすでに値なので、必要な場合だけこの変換を行う。直後に `match` するだけなら、`raise` / `catch` のままにしたほうが余計なラップを作らない。

## 4. 複数値の走査: `forEach` → `Array.map` / `for` ✅

```ts
const doubleAll = (values: ReadonlyArray<number>) =>
  Effect.forEach(values, doublePositive)
```

```moonbit
pub fn double_all(values : Array[Int]) -> Array[Int] raise PatternError {
  values.map(value => double_positive(value))
}
```

MoonBit の `Array.map` はコールバックの `raise?` を結果へ伝播する。そのため、エラーを出さないラムダなら非 raise、`double_positive` のようなラムダなら raise として推論される。非同期関数にはこの error polymorphism を組み合わせられないため、同じ書き方を async に持ち込めない点に注意する。

## 5. 依存注入: `Context` / `Layer` → 引数のレコード ⚠️

EffectTS では依存を Tag として要求し、実行境界で渡す。

```ts
const program = inviteUser(3000, "ada").pipe(
  Effect.provideService(UserRepo, liveUserRepo),
  Effect.provideService(Mailer, liveMailer),
)

await Effect.runPromise(program)
```

MoonBit では、必要な操作をレコードにしてユースケースの引数にする。

```moonbit
pub(all) struct Dependencies {
  find_user : (String) -> User raise AppError
  send_welcome : (User, Int) -> Unit raise AppError
}

pub fn invite_user(
  deps : Dependencies,
  port : Int,
  user_id : String,
) -> Unit raise AppError {
  guard port > 0 else { raise InvalidPort(port) }
  let user = (deps.find_user)(user_id)
  (deps.send_welcome)(user, port)
}
```

小さなサービスならこの明示性は利点になる。依存グラフをまとめて構築したい、起動・終了を自動でスコープ化したい、実装を階層的に上書きしたい場合は Layer 相当をアプリケーション側で設計する必要がある。MoonBit に `Context` / `Layer` と同じ組み込み機構があるわけではない。

## 6. リソース安全性: `acquireUseRelease` → `defer` ⚠️

Effect は acquire・use・release を一つの Effect として組み、失敗や interruption を含む `Exit` を release に渡せる。

```ts
const withResource = <A, E, R>(events: Array<string>, work: Effect.Effect<A, E, R>) =>
  Effect.acquireUseRelease(
    Effect.sync(() => void events.push("acquire")),
    () => work,
    () => Effect.sync(() => void events.push("release")),
  )
```

同期的に閉じられるリソースなら、MoonBit の `defer` がそのまま対応する。

```moonbit
pub fn[A, E : Error] with_resource(
  events : Ref[Array[String]],
  work : () -> A raise E,
) -> A raise E {
  events.val.push("acquire")
  defer events.val.push("release")
  work()
}
```

`defer` は return・raise・break を含む全ての脱出経路で走る。しかし通常の `defer` の右辺は `raise` や `async` を呼べない。非同期の close、キャンセル中でも完了させる cleanup、終了理由に応じた分岐が必要なら、これは `acquireUseRelease` の 1:1 変換ではない。async task group の cleanup や専用のリソース抽象化を設計する。[MoonBit の `defer` の制約](https://docs.moonbitlang.com/en/stable/language/fundamentals.html)

## 7. 並行実行: `Effect.all` → `@async.all` ⚠️

以降の MoonBit 例には `moonbitlang/async` を依存に追加し、`moon.pkg` から import する必要がある。

```sh
moon add moonbitlang/async
```

```ts
const profiles = yield* Effect.all(
  ids.map((id) => fetchProfile(id)),
  { concurrency: 8 },
)
```

MoonBit の公式 async ライブラリには、順序を保ってタスクを待ち、同時実行数を制限する `@async.all` がある。

```moonbit
async fn fetch_all_profiles() -> Array[Profile] {
  let profiles = @async.all(
    [
      () => fetch_profile("ada"),
      () => fetch_profile("lin"),
      () => fetch_profile("sam"),
    ],
    max_concurrent=8,
  )
  profiles
}
```

どちらも子タスクの失敗を親へ伝え、残りをキャンセルする構造化並行性の形を取れる。Effect は Effect 値の配列を受け取り、MoonBit は async 関数の配列を受け取るため、既存コードを移すときはタスクの生成位置を明確にする。

## 8. タイムアウト: `timeout` → `with_timeout` ⚠️

```ts
const response = yield* request.pipe(Effect.timeout("500 millis"))
```

```moonbit
async fn load() -> Response {
  @async.with_timeout(500, () => request())
}
```

Effect は `TimeoutException` を Effect の error channel に加える。MoonBit の `with_timeout` は既定で `TimeoutError` を raise し、`with_timeout_opt` ならタイムアウトを `None` にできる。どちらも内部処理をキャンセルし得るため、リソース解放と中断安全性を同時にレビューする。

## 9. リトライ: `retry` → `@async.retry` ⚠️

```ts
const response = yield* request.pipe(Effect.retry({ times: 3 }))
```

```moonbit
async fn load_with_retry() -> Response {
  @async.retry(FixedDelay(100), max_retry=3) <| () => request()
}
```

Effect は `Schedule` により細かい再試行方針を合成できる。MoonBit async には即時・固定遅延・指数遅延の方針と `fatal_error` フックがある。MoonBit 版は一般の `Error` を捕捉して再試行するため、「どの失敗は再試行せず即時に失敗させるか」を `fatal_error` で明示する設計が重要になる。

## 10. Stream と Schema は移植ではなく再設計 ⛔

Effect `Stream` は、非同期の要素列、失敗、resource scope、backpressure を Effect の実行モデルに統合する。MoonBit の組み込み `Iter[T]` は同期的な外部イテレータであり、変換・filter・flat map には有用だが Stream の代替ではない。非同期ストリームが必要なら、ターゲットと async ライブラリの機能に合わせて channel / queue / task group を設計する。

Effect `Schema` は入力検証・変換・エラー表示を実行時の schema 値として合成する。MoonBit の struct / enum はコンパイル時の契約であり、JSON 等の外部入力を検証する decoder そのものではない。MoonBit では decoder を個別に選び、境界で `Result` または `raise` へ変換する。これは劣化ではなく、別の責務分割である。

## 変換時の判断順

1. その Effect は「型付きエラーを伴う直列処理」だけか。そうなら `raise` と普通の関数に戻す。
2. 依存の差し替えだけが目的か。そうなら操作レコードを引数にする。
3. 取得と解放が同期的か。そうなら `defer` を使う。非同期なら別途スコープを設計する。
4. リトライ、timeout、並行性、キャンセルが本質か。失敗・キャンセル・cleanup の意味を先に確認する。
5. Stream、Schema、Layer のようなランタイム抽象化か。対応 API を探す前に、必要な意味論を書き出して再設計する。

## 実行済みサンプル

- EffectTS: [examples/effect/patterns.ts](examples/effect/patterns.ts)
- MoonBit: [examples/moonbit/patterns.mbt](examples/moonbit/patterns.mbt)
- テスト: [EffectTS](examples/effect/patterns.test.ts) / [MoonBit](examples/moonbit/patterns_test.mbt)

Effect の API の詳細は [Effect API リファレンス](https://effect-ts.github.io/effect/effect/Effect.ts.html)、MoonBit のエラー・非同期仕様は上記の公式ドキュメントを参照する。
