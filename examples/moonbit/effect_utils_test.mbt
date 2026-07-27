///|
/// テスト用のエラー。`Transient` だけを再試行可能とみなす。
pub(all) suberror UtilityError {
  Transient(Int)
  Permanent
}

///|
test "retry は成功するまで最大回数だけ再試行する" {
  let attempts = Ref(0)
  let action : () -> Int raise UtilityError = () => {
    attempts.val += 1
    if attempts.val < 3 {
      raise Transient(attempts.val)
    }
    42
  }

  assert_eq(retry(3, action), 42)
  assert_eq(attempts.val, 3)
}

///|
test "retry は上限に達した最後のエラーを再送出する" {
  let attempts = Ref(0)
  let action : () -> Unit raise UtilityError = () => {
    attempts.val += 1
    raise Transient(attempts.val)
  }

  try retry(1, action) catch {
    Transient(attempt) => assert_eq(attempt, 2)
    _ => fail("Transient を期待した")
  } noraise {
    _ => fail("失敗を期待した")
  }

  assert_eq(attempts.val, 2)
}

///|
test "retry_if は再試行しないエラーをそのまま返す" {
  let attempts = Ref(0)
  let action : () -> Unit raise UtilityError = () => {
    attempts.val += 1
    raise Permanent
  }

  let should_retry : (UtilityError) -> Bool = error => {
    match error {
      Transient(_) => true
      _ => false
    }
  }

  try retry_if(5, should_retry, action) catch {
    Permanent => ()
    _ => fail("Permanent を期待した")
  } noraise {
    _ => fail("失敗を期待した")
  }

  assert_eq(attempts.val, 1)
}

///|
test "ensuring は失敗時にも同期 cleanup を実行する" {
  let events = Ref([])
  let action : () -> Unit raise UtilityError = () => {
    events.val.push("work")
    raise Permanent
  }
  let cleanup = () => events.val.push("cleanup")

  try ensuring(action, cleanup) catch {
    Permanent => ()
    _ => fail("Permanent を期待した")
  } noraise {
    _ => fail("失敗を期待した")
  }

  assert_eq(events.val, ["work", "cleanup"])
}

///|
test "first_success は最初に成功した操作の値を返す" {
  let first : () -> Int raise UtilityError = () => raise Transient(1)
  let second : () -> Int raise UtilityError = () => 42

  assert_eq(first_success([first, second], () => Permanent), 42)
}

///|
test "first_success は全て失敗した場合に最後のエラーを返す" {
  let first : () -> Int raise UtilityError = () => raise Transient(1)
  let second : () -> Int raise UtilityError = () => raise Transient(2)

  try first_success([first, second], () => Permanent) catch {
    Transient(attempt) => assert_eq(attempt, 2)
    _ => fail("最後の Transient を期待した")
  } noraise {
    _ => fail("失敗を期待した")
  }
}

///|
test "first_success は空入力なら呼び出し側が指定したエラーを返す" {
  let actions : Array[() -> Int raise UtilityError] = []

  try first_success(actions, () => Permanent) catch {
    Permanent => ()
    _ => fail("Permanent を期待した")
  } noraise {
    _ => fail("失敗を期待した")
  }
}
