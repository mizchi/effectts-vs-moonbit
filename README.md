# EffectTS と MoonBit: TypeScript で表現している effect はどこまで消えるか

## 結論

`Effect<A, E, R>` が主に担っているのが「失敗しうる処理を直列に合成すること」なら、MoonBit ではかなり普通のコードになる。

このリポジトリの同一ユースケースは、ポートを検証し、ユーザーを取得し、ウェルカムメールを送るものだ。

- EffectTS は `Effect.gen`、各 `yield*`、`Context.Tag`、実行時の `provide` / `runPromise` を使う。
- MoonBit は `raise AppError`、普通の関数呼び出し、依存レコードを引数に取るだけである。

ただし、これは「MoonBit が Effect の完全な代替」という意味ではない。Effect の値はエラーだけでなく、遅延実行、キャンセル、並行実行、リトライ、リソースのスコープ、テスト用のランタイムも表す。MoonBit の `raise` が直接置き換えるのは、そのうち**チェック可能な失敗の伝播**である。

`map`、`catchTag`、`forEach`、`Context` / `Layer` / `Scope`、リソース管理、並行性、timeout、retry / `Schedule`、`Stream`、`Schema` ごとの対応は [EffectTS → MoonBit パターン集](PATTERNS.md) にまとめている。

Effect の一部を MoonBit の小さな高階関数として補う実装と、その適用範囲は [Effect 的 utility を MoonBit で定義する](UTILITIES.md) にまとめている。

## 比較するユースケース

```text
port を検証する
  → userId からユーザーを取得する
  → そのユーザーにウェルカムメールを送る
```

失敗は `InvalidPort` と `UserNotFound`。DB とメール送信は外部依存なので、実装とテストで差し替える。

## EffectTS: 型に値・エラー・必要な環境を載せる

Effect の型は `Effect<A, E, R>` で、`A` は成功値、`E` は失敗、`R` は実行に必要な依存環境である。`Context` は Tag から Service への型安全な依存注入テーブルであり、`Layer` / `provide` で実装を渡せる。[Effect の Context API](https://effect-ts.github.io/effect/effect/Context.ts.html) と [Layer API](https://effect-ts.github.io/effect/effect/Layer.ts.html) を参照。

```ts
import { Context, Data, Effect } from "effect"

export namespace AppError {
  export class InvalidPort extends Data.TaggedError("InvalidPort")<{
    readonly port: number
  }> {}

  export class UserNotFound extends Data.TaggedError("UserNotFound")<{
    readonly id: string
  }> {}
}

export type AppError = AppError.InvalidPort | AppError.UserNotFound
export interface User { readonly name: string }

export class UserRepo extends Context.Tag("UserRepo")<
  UserRepo,
  { readonly findUser: (id: string) => Effect.Effect<User, AppError.UserNotFound> }
>() {}

export class Mailer extends Context.Tag("Mailer")<
  Mailer,
  { readonly sendWelcome: (user: User, port: number) => Effect.Effect<void> }
>() {}

export const inviteUser = (
  port: number,
  userId: string,
): Effect.Effect<void, AppError, UserRepo | Mailer> =>
  Effect.gen(function* () {
    if (port <= 0) {
      return yield* new AppError.InvalidPort({ port })
    }
    const repo = yield* UserRepo
    const mailer = yield* Mailer
    const user = yield* repo.findUser(userId)
    yield* mailer.sendWelcome(user, port)
  })
```

実行するには、依存を満たしてからランタイム境界を越える。

```ts
const program = inviteUser(3000, "ada").pipe(
  Effect.provideService(UserRepo, liveUserRepo),
  Effect.provideService(Mailer, liveMailer),
)

await Effect.runPromise(program)
```

この冗長さは単なる偶然ではない。未実行のプログラム、必要な依存、失敗の種類をすべて値の型に残すためのコストである。あとから `retry`、`timeout`、並行実行、テスト用実装の差し替えを合成できるのが、ここで得る対価になる。

## MoonBit: `raise` と通常の直列コード

MoonBit では、関数シグネチャの `raise AppError` が「この関数はこの種類のエラーを送出しうる」と示す。呼び出し元はそのまま再送出するか、`try ... catch` で処理する必要がある。[公式のエラーハンドリング仕様](https://docs.moonbitlang.com/en/stable/language/error-handling.html) を参照。

```moonbit
pub(all) suberror AppError {
  InvalidPort(Int)
  UserNotFound(String)
}

pub(all) struct User {
  name : String
}

pub(all) struct Dependencies {
  find_user : (String) -> User raise AppError
  send_welcome : (User, Int) -> Unit raise AppError
}

pub fn invite_user(
  deps : Dependencies,
  port : Int,
  user_id : String,
) -> Unit raise AppError {
  guard port > 0 else {
    raise InvalidPort(port)
  }
  let user = (deps.find_user)(user_id)
  (deps.send_welcome)(user, port)
}
```

`repo` / `mailer` を Context から取り出す操作も、`yield*` もない。処理の本体だけならこの例は EffectTS の 10 行に対して MoonBit は 7 行で、読み順は同期コードと同じになる。全ての型定義を含む実装ファイル全体でも 41 行対 35 行なので、**行数が半分になるわけではない**。本質的な差は、エラー伝播と依存呼び出しに専用の合成 DSL を読まなくてよいことだ。

依存の明示性は失わない。`Dependencies` を引数に渡すため、テストではインメモリ実装をその場で作れる。これは小さなアプリケーションでは `Context` / `Layer` より軽い。一方で、起動時に多数の依存を組み立て、スコープ付きの取得・解放まで管理するなら、Effect の Layer のほうが意図を表しやすい。

## 何が簡単になり、何が残るか

| 関心 | EffectTS | MoonBit |
| --- | --- | --- |
| エラーの契約 | `Effect<A, E, R>` の `E`、`Data.TaggedError` | `-> A raise ErrorType`、`suberror` |
| 直列合成 | `Effect.gen` と各 `yield*` | 通常の関数呼び出し |
| 依存の要求 | `Context.Tag` | レコードまたは引数 |
| 依存の構築と寿命 | `Layer` / `Scope` | composition root、`defer`、`TaskGroup` |
| 実行境界 | `Effect.runPromise` など | `main` から通常呼び出し |
| エラー回復 | `catchTag` 等の combinator | `try ... catch` |
| リトライ方針 | `Schedule` と `retry` | `retry` / `retry_if` / `@async.retry` |
| 複数値の非同期処理 | `Stream` | 有限列は `Array` / `Iter`、継続的なものは queue + task group |
| 実行時データ契約 | `Schema` | 境界ごとの decoder と `raise` |
| タイムアウト・並行性 | Effect ランタイムの主要機能 | `moonbitlang/async` と task group |

つまり、TS で「`Promise` と `throw` だけでは、失敗と依存を型で追えない」ために Effect を採用している箇所は、MoonBit では言語の `raise` がかなり肩代わりする。反対に、Effect を採用している理由がフォーク・キャンセル・リトライ・リソース安全性・観測性なら、MoonBit に移すだけでは同じ性質を得られない。

## 実行可能な比較

ここに示したユースケースは、両方とも「成功時は 1 回送信する」「不正なポートでは依存を呼ばず失敗する」をテストしている。

```sh
just test
just typecheck
```

- EffectTS の実装: [examples/effect/app.ts](examples/effect/app.ts)
- MoonBit の実装: [examples/moonbit/app.mbt](examples/moonbit/app.mbt)
- 対応するテスト: [EffectTS](examples/effect/app.test.ts) / [MoonBit](examples/moonbit/app_test.mbt)

検証時のバージョンは Effect 3.22.0 と MoonBit 0.10.4 である。
