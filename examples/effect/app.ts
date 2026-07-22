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

export interface User {
  readonly name: string
}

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
