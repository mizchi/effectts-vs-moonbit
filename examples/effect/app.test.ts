import assert from "node:assert/strict"
import test from "node:test"
import { Effect, Exit } from "effect"

import { AppError, inviteUser, Mailer, UserRepo } from "./app.js"

test("有効なポートと既知のユーザーならメールを送る", async () => {
  const sent: Array<string> = []
  const program = inviteUser(3000, "ada").pipe(
    Effect.provideService(UserRepo, {
      findUser: (id) =>
        id === "ada"
          ? Effect.succeed({ name: "Ada" })
          : Effect.fail(new AppError.UserNotFound({ id })),
    }),
    Effect.provideService(Mailer, {
      sendWelcome: (user, port) => Effect.sync(() => void sent.push(`${user.name}@${port}`)),
    }),
  )

  await Effect.runPromise(program)

  assert.deepEqual(sent, ["Ada@3000"])
})

test("不正なポートは依存サービスを呼ばずに失敗する", async () => {
  const program = inviteUser(0, "ada").pipe(
    Effect.provideService(UserRepo, { findUser: () => Effect.die("呼ばれないはず") }),
    Effect.provideService(Mailer, { sendWelcome: () => Effect.die("呼ばれないはず") }),
  )

  const exit = await Effect.runPromiseExit(program)

  assert(Exit.isFailure(exit))
  assert.equal(exit.cause._tag, "Fail")
  assert.equal(exit.cause.error._tag, "InvalidPort")
})
