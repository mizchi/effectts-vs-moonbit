# Effect 的な機能を MoonBit の関数ユーティリティで補う

## 結論

EffectTS の API のうち、**一つの操作を繰り返す・同期 cleanup を保証する**ものは、MoonBit では小さな高階関数として定義できる。

タイムアウト、race、fork のような非同期操作は、`moonbitlang/async` が提供する時計・キャンセル・task group を土台にして、意図が読める薄い関数として定義できる。ここで実装する `race`・`timeout`・`fork` は独自の実行基盤を作るものではなく、その API の名前と契約をこの比較用に揃えるものだ。

このリポジトリでは、次の utility を実装している。

| EffectTS の代表例 | MoonBit utility | 対応範囲 |
| --- | --- | --- |
| `Effect.retry({ times })` | `retry` | 即時再試行。初回実行に加えて最大 N 回再試行 |
| `Effect.retry({ while })` | `retry_if` | ドメインエラーを見て再試行可否を決める |
| `Effect.ensuring` | `ensuring` | 同期 cleanup を必ず実行する |
| `Effect.firstSuccessOf` | `first_success` | 順に試し、最初の成功を返す |
| `Effect.timeout` | `timeout` | 指定時間で操作を中断し `TimeoutError` を送出する |
| `Effect.race` | `race` | 最初に成功した子タスクの値を返す |
| `Effect.fork` | `fork` | task group に属する `Task` を返す |

同期 utility の実装は [examples/moonbit/effect_utils.mbt](examples/moonbit/effect_utils.mbt)、非同期 utility は [async_utils.mbt](examples/moonbit/async_utils.mbt) にある。契約テストはそれぞれ [effect_utils_test.mbt](examples/moonbit/effect_utils_test.mbt) と [async_utils_test.mbt](examples/moonbit/async_utils_test.mbt) にある。

## `retry`: 最小で有用な再試行

```moonbit
pub fn[A, E : Error] retry(
  max_retries : Int,
  action : () -> A raise E,
) -> A raise E {
  for attempt = 0; ; attempt = attempt + 1 {
    try action() catch {
      error if attempt >= max_retries => raise error
      _ => ()
    } noraise {
      value => return value
    }
  }
}
```

```moonbit
let value = retry(3, () => fetch_from_cache())
```

`retry(3, action)` は `action` を一度実行し、失敗した場合に最大 3 回追加で実行する。すべて失敗すれば最後のエラーをそのまま `raise` する。`E : Error` を保っているので、呼び出し側は新しい曖昧なエラー型を処理する必要がない。

これは Effect の再試行オプションのうち「回数」を切り出したものだ。Effect の `retry` は回数に加え、条件や `Schedule` を合成できる。[Effect の retry API](https://effect-ts.github.io/effect/effect/Effect.ts.html)

## `retry_if`: ドメインエラーで再試行を選ぶ

```moonbit
pub fn[A, E : Error] retry_if(
  max_retries : Int,
  should_retry : (E) -> Bool,
  action : () -> A raise E,
) -> A raise E {
  for attempt = 0; ; attempt = attempt + 1 {
    try action() catch {
      error if attempt >= max_retries || !should_retry(error) => raise error
      _ => ()
    } noraise {
      value => return value
    }
  }
}
```

```moonbit
let retryable : (ApiError) -> Bool = error => match error {
  RateLimited => true
  TemporaryNetwork(_) => true
  InvalidRequest(_) => false
}

let user = retry_if(2, retryable, () => fetch_user(id))
```

`should_retry` の型を `E` にしているのが重要である。`Error` 全般を文字列で判定するのではなく、ドメインの error constructor を exhaustively match できる。MoonBit の `raise` と高階関数の error polymorphism により、このような utility も元のエラー契約を保持できる。[MoonBit の error polymorphism](https://docs.moonbitlang.com/en/stable/language/error-handling.html)

### 再試行に追加しないもの

この `retry` は意図的に待機しない。指数バックオフ、jitter、総時間上限、外部からのキャンセルを一つの同期 utility に詰め込むと、時計と待機の実装を暗黙に選ぶことになる。

時間を伴う再試行は、アプリケーションが使う非同期実行環境に合わせて実装する。必要なら `should_retry` と `max_retries` の判断だけをこの utility から再利用し、待機やキャンセルはその実行環境に委ねる。

## `ensuring`: `defer` の再利用可能な形

```moonbit
pub fn[A, E : Error] ensuring(
  action : () -> A raise E,
  cleanup : () -> Unit,
) -> A raise E {
  defer cleanup()
  action()
}
```

これは Effect の `ensuring` に近いが、同じものではない。MoonBit の `defer` は成功・`raise`・`return` などの脱出で実行される一方、cleanup は同期的で `raise` や `async` を含められない。したがって、これは「単純な close / unlock / ログ」のための helper と位置付ける。[MoonBit の `defer` の仕様](https://docs.moonbitlang.com/en/stable/language/fundamentals.html)

## `first_success`: fallback の列を試す

```moonbit
pub fn[A, E : Error] first_success(
  actions : Array[() -> A raise E],
  on_empty : () -> E,
) -> A raise E {
  let mut last_error : E? = None
  for action in actions {
    try action() catch {
      error => last_error = Some(error)
    } noraise {
      value => return value
    }
  }
  match last_error {
    Some(error) => raise error
    None => raise on_empty()
  }
}
```

各候補を順番に実行し、最初の成功を返す。全て失敗したときは最後のエラーを返し、候補が空なら `on_empty` によりアプリケーション固有のエラーを作る。空ケースを `fail` で済ませないことで、戻り値の `E` を保てる。

## 非同期 utility: `timeout`、`race`、`fork`

これらは `moonbitlang/async` を import して使う。各関数は async ライブラリの API を直接露出させず、EffectTS の用語と比較しやすい最小の表面だけを提供する。

```moonbit
pub async fn[A] timeout(
  milliseconds : Int,
  action : async () -> A,
) -> A {
  @async.with_timeout(milliseconds, action)
}

pub async fn[A] race(
  tasks : ArrayView[async () -> A],
  allow_failure? : Bool = false,
) -> A {
  @async.any(tasks, allow_failure~)
}

pub fn[G, A] fork(
  group : @async.TaskGroup[G],
  task : async () -> A,
) -> @async.Task[A] {
  group.spawn(task)
}
```

### `timeout`: 期限を error にする

```moonbit
let response = timeout(500, () => request())
```

`timeout` はミリ秒で期限を受け取り、期限内に完了しなければ `@async.TimeoutError` を送出する。Effect の `timeout` と同様、呼び出し側は時間切れを通常の失敗とは区別して回復できる。

### `race`: 最初の成功を採用する

```moonbit
let endpoint = race([
  () => fetch_from_primary(),
  () => fetch_from_replica(),
], allow_failure=true)
```

`race` は最初に成功した子タスクの値を返し、残りをキャンセルする。既定では候補の失敗をそのまま送出する。Effect の `race` と同じく別の候補の成功を待ちたい場合は `allow_failure=true` を渡す。既定値はより厳しいため、移植時には失敗の扱いを明示する。

### `fork`: 子タスクを scope に所属させる

```moonbit
let value = @async.with_task_group(group => {
  let task = fork(group, () => refresh_cache())
  task.wait()
})
```

`fork` は detached な処理を作らず、必ず `@async.with_task_group` の group を受け取る。戻り値の `Task` を `wait()` すれば値を取得でき、`cancel()` すれば子タスクを中断できる。親 group の終了と子タスクの寿命が結び付くため、呼び出し元が待機・失敗・中断の責任を持つ場所がコード上で分かる。

## あえて utility にしないもの

以下は MoonBit の直接スタイルで十分なので、Effect の名前を再現する utility を増やさない。

| EffectTS | MoonBit の直接スタイル |
| --- | --- |
| `map` / `flatMap` | `let` と通常の関数呼び出し |
| `tap` | `let value = action()`、観測してから `value` を返す |
| `filterOrFail` | `guard condition else { raise ... }` |
| `catchTag` | `catch` のパターンマッチと再送出 |
| `forEach` | `Array.map` または `for` |

これらを combinator として包むと、直接スタイルの利点を失い、型推論やスタックトレースを読む際の間接層だけが増えやすい。

## さらに設計が要るもの

| EffectTS の機能 | なぜ単一関数では足りないか |
| --- | --- |
| `acquireUseRelease` の完全版 | 非同期 release、終了理由、スコープ全体の寿命を扱う必要がある |
| `Context` / `Layer` | 依存グラフの構築、上書き、ライフサイクル管理が必要 |
| `Stream` | backpressure、終端、失敗、リソースの寿命をまとめて扱う必要がある |
| `Schema` | 実行時の検証規則と decoder / encoder の合成が必要 |

ここを無理に `Effect` 風の汎用型で再実装し始めると、MoonBit の `raise` と直接スタイルの上に別の effect runtime を作ることになる。必要になった機能だけを、対象の I/O・並行性・データ形式に合わせて設計するほうが境界が明確になる。

## 検証

```sh
just test
just typecheck
```

`retry`、`retry_if`、`ensuring`、`first_success`、`timeout`、`race`、`fork` の成功・失敗・上限・cleanup・時間切れ・task group を MoonBit テストで検証している。
