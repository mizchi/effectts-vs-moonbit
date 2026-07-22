///|
test "有効なポートと既知のユーザーならメールを送る" {
  let mut sent_to = None
  let deps : Dependencies = {
    find_user: id => {
      if id == "ada" {
        User::new("Ada")
      } else {
        raise UserNotFound(id)
      }
    },
    send_welcome: (user, port) => sent_to = Some("\{user.name}@\{port}"),
  }

  invite_user(deps, 3000, "ada")

  assert_eq(sent_to, Some("Ada@3000"))
}

///|
test "不正なポートは依存サービスを呼ばずに失敗する" {
  let deps : Dependencies = {
    find_user: _ => User::new("unused"),
    send_welcome: (_, _) => (),
  }

  try invite_user(deps, 0, "ada") catch {
    InvalidPort(port) => assert_eq(port, 0)
    _ => fail("InvalidPort を期待した")
  } noraise {
    _ => fail("例外を期待した")
  }
}
