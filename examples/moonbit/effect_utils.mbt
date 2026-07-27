///| 失敗した操作を、最大 `max_retries` 回だけ即時に再試行する。

///|
/// `max_retries` が 0 以下でも、操作は一度だけ実行する。
pub fn[A, E : Error] retry(
  max_retries : Int,
  action : () -> A raise E,
) -> A raise E {
  for attempt = 0; ; attempt = attempt + 1 {
    try action() catch {
      error if attempt >= max_retries => raise error
      _ => ()
    } noraise {
      value => return value
    }
  }
}

///|
/// `should_retry` が true を返す失敗だけを、最大回数まで再試行する。
pub fn[A, E : Error] retry_if(
  max_retries : Int,
  should_retry : (E) -> Bool,
  action : () -> A raise E,
) -> A raise E {
  for attempt = 0; ; attempt = attempt + 1 {
    try action() catch {
      error if attempt >= max_retries || !should_retry(error) => raise error
      _ => ()
    } noraise {
      value => return value
    }
  }
}

///| 成否にかかわらず、同期的な cleanup を実行する。

///|
/// cleanup 自体は raise や async を含められない。
pub fn[A, E : Error] ensuring(
  action : () -> A raise E,
  cleanup : () -> Unit,
) -> A raise E {
  defer cleanup()
  action()
}

///| 順番に試し、最初に成功した操作の値を返す。

///|
/// 全て失敗した場合は最後のエラーを返す。空配列の場合は `on_empty` の
/// エラーを返すため、呼び出し元がドメインに合う失敗を定義できる。
pub fn[A, E : Error] first_success(
  actions : Array[() -> A raise E],
  on_empty : () -> E,
) -> A raise E {
  let mut last_error : E? = None
  for action in actions {
    try action() catch {
      error => last_error = Some(error)
    } noraise {
      value => return value
    }
  }
  match last_error {
    Some(error) => raise error
    None => raise on_empty()
  }
}
