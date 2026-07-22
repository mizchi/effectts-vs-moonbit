///|
/// このユースケースで起こり得る、呼び出し元が処理すべき失敗。
pub(all) suberror AppError {
  InvalidPort(Int)
  UserNotFound(String)
}

///|
/// メール送信に必要な最小限のユーザー情報。
pub(all) struct User {
  name : String
}

///|
pub fn User::new(name : String) -> User {
  { name, }
}

///| 外部 I/O を、普通の関数のレコードとして受け取る。

///|
/// 実装時は HTTP/DB/SMTP を渡し、テスト時はその場の関数を渡せる。
pub(all) struct Dependencies {
  find_user : (String) -> User raise AppError
  send_welcome : (User, Int) -> Unit raise AppError
}

///|
/// 指定ポートのアプリケーションから、ユーザーにウェルカムメールを送る。
pub fn invite_user(
  deps : Dependencies,
  port : Int,
  user_id : String,
) -> Unit raise AppError {
  guard port > 0 else { raise InvalidPort(port) }
  let user = (deps.find_user)(user_id)
  (deps.send_welcome)(user, port)
}
