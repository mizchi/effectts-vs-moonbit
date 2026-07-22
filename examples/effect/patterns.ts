import { Data, Effect } from "effect"

export namespace PatternError {
  export class NonPositive extends Data.TaggedError("NonPositive")<{
    readonly value: number
  }> {}

  export class WorkFailed extends Data.TaggedError("WorkFailed")<{}> {}
}

export const doublePositive = (value: number): Effect.Effect<number, PatternError.NonPositive> =>
  Effect.succeed(value).pipe(
    Effect.map((current) => current * 2),
    Effect.flatMap((doubled) =>
      doubled > 0
        ? Effect.succeed(doubled)
        : Effect.fail(new PatternError.NonPositive({ value: doubled })),
    ),
  )

export const doubleOrZero = (value: number): Effect.Effect<number> =>
  doublePositive(value).pipe(Effect.catchTag("NonPositive", () => Effect.succeed(0)))

export const doublePositiveEither = (value: number) => doublePositive(value).pipe(Effect.either)

export const doubleAll = (values: ReadonlyArray<number>) => Effect.forEach(values, doublePositive)

export const withResource = <A, E, R>(
  events: Array<string>,
  work: Effect.Effect<A, E, R>,
): Effect.Effect<A, E, R> =>
  Effect.acquireUseRelease(
    Effect.sync(() => {
      events.push("acquire")
    }),
    () => work,
    () =>
      Effect.sync(() => {
        events.push("release")
      }),
  )
