///|
test "通常の式で成功値を変換し、失敗を型に残す" {
  assert_eq(double_positive(3), 6)

  try double_positive(-3) catch {
    NonPositive(value) => assert_eq(value, -6)
    _ => fail("NonPositive を期待した")
  } noraise {
    _ => fail("失敗を期待した")
  }
}

///|
test "catch で特定のエラーだけを回復する" {
  assert_eq(double_or_zero(-3), 0)
}

///|
test "Result は成功と失敗を第一級の値にする" {
  match double_positive_result(3) {
    Ok(value) => assert_eq(value, 6)
    Err(_) => fail("成功を期待した")
  }

  match double_positive_result(-3) {
    Err(NonPositive(value)) => assert_eq(value, -6)
    _ => fail("NonPositive を期待した")
  }
}

///|
test "Array.map は raise? を通じて失敗を伝播できる" {
  assert_eq(double_all([1, 2, 3]), [2, 4, 6])
}

///|
test "defer は失敗時にも cleanup を一度だけ実行する" {
  let events = Ref([])
  let failing_work : () -> Int raise PatternError = () => raise WorkFailed

  try with_resource(events, failing_work) catch {
    WorkFailed => ()
    _ => fail("WorkFailed を期待した")
  } noraise {
    _ => fail("失敗を期待した")
  }

  assert_eq(events.val, ["acquire", "release"])
}
