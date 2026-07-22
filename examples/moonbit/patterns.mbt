///|
/// パターン集で利用する、回復可能な失敗。
pub(all) suberror PatternError {
  NonPositive(Int)
  WorkFailed
}

///|
/// `Effect.map` と `Effect.flatMap` に対応する直接スタイルの処理。
pub fn double_positive(value : Int) -> Int raise PatternError {
  let doubled = value * 2
  guard doubled > 0 else { raise NonPositive(doubled) }
  doubled
}

///| `Effect.catchTag("NonPositive", ...)` に対応する局所的な回復。

///|
/// 他のエラーは回復せず、呼び出し元へ伝播する。
pub fn double_or_zero(value : Int) -> Int raise PatternError {
  double_positive(value) catch {
    NonPositive(_) => 0
    error => raise error
  }
}

///|
/// `Effect.either` のように、成功・失敗を値として保持する。
pub fn double_positive_result(value : Int) -> Result[Int, PatternError] {
  Ok(double_positive(value)) catch {
    error => Err(error)
  }
}

///|
/// `Effect.forEach` に対応する、失敗を伝播できる配列変換。
pub fn double_all(values : Array[Int]) -> Array[Int] raise PatternError {
  values.map(value => double_positive(value))
}

///|
/// `Effect.acquireUseRelease` の同期的な cleanup に対応する `defer`。
pub fn[A, E : Error] with_resource(
  events : Ref[Array[String]],
  work : () -> A raise E,
) -> A raise E {
  events.val.push("acquire")
  defer events.val.push("release")
  work()
}
