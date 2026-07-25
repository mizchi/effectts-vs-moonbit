///|
pub(all) suberror AsyncUtilityError {
  Unavailable
}

///|
async test "race は最初に完了したタスクの値を返す" {
  let value = race([
    () => {
      @async.sleep(30)
      "slow"
    },
    () => {
      @async.sleep(5)
      "fast"
    },
  ])

  assert_eq(value, "fast")
}

///|
async test "race は既定で最初の失敗を送出する" {
  try
    race([
      () => {
        @async.sleep(5)
        raise Unavailable
      },
      () => {
        @async.sleep(30)
        "available"
      },
    ])
  catch {
    Unavailable => ()
    _ => fail("Unavailable を期待した")
  } noraise {
    _ => fail("失敗を期待した")
  }
}

///|
async test "race は allow_failure なら失敗した候補を無視する" {
  let value = race(
    [
      () => {
        @async.sleep(5)
        raise Unavailable
      },
      () => {
        @async.sleep(30)
        "available"
      },
    ],
    allow_failure=true,
  )

  assert_eq(value, "available")
}

///|
async test "fork は task group 内で待機できる Task を返す" {
  let value = @async.with_task_group(group => {
    let task = fork(group, () => {
      @async.sleep(5)
      42
    })
    task.wait()
  })

  assert_eq(value, 42)
}

///|
async test "timeout は期限を過ぎた操作を TimeoutError にする" {
  try
    timeout(5, () => {
      @async.sleep(30)
      42
    })
  catch {
    @async.TimeoutError => ()
    _ => fail("TimeoutError を期待した")
  } noraise {
    _ => fail("timeout を期待した")
  }
}
