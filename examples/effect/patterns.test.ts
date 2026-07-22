import assert from "node:assert/strict"
import test from "node:test"
import { Effect, Either, Exit } from "effect"

import {
  PatternError,
  doubleAll,
  doubleOrZero,
  doublePositive,
  doublePositiveEither,
  withResource,
} from "./patterns.js"

test("map と flatMap で成功値を変換し、失敗を型に残す", async () => {
  assert.equal(await Effect.runPromise(doublePositive(3)), 6)

  const exit = await Effect.runPromiseExit(doublePositive(-3))
  assert(Exit.isFailure(exit))
  assert.equal(exit.cause._tag, "Fail")
  assert.equal(exit.cause.error._tag, "NonPositive")
  assert.equal(exit.cause.error.value, -6)
})

test("catchTag で特定のエラーだけを回復する", async () => {
  assert.equal(await Effect.runPromise(doubleOrZero(-3)), 0)
})

test("either は成功と失敗を第一級の値にする", async () => {
  const success = await Effect.runPromise(doublePositiveEither(3))
  assert(Either.isRight(success))
  assert.equal(success.right, 6)

  const failure = await Effect.runPromise(doublePositiveEither(-3))
  assert(Either.isLeft(failure))
  assert.equal(failure.left._tag, "NonPositive")
})

test("forEach は失敗を保ったままコレクションを走査する", async () => {
  assert.deepEqual(await Effect.runPromise(doubleAll([1, 2, 3])), [2, 4, 6])
})

test("acquireUseRelease は失敗時にも release を一度だけ呼ぶ", async () => {
  const events: Array<string> = []
  const exit = await Effect.runPromiseExit(withResource(events, Effect.fail(new PatternError.WorkFailed())))

  assert(Exit.isFailure(exit))
  assert.deepEqual(events, ["acquire", "release"])
})
