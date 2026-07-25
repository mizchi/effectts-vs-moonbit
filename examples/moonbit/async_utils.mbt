///| 複数の非同期操作を開始し、最初に成功した値を返す。

///|
/// デフォルトでは候補の一つが失敗した時点でそのエラーを送出する。
/// `allow_failure=true` にすると、失敗した候補を無視して次の成功を待つ。
pub async fn[A] race(
  tasks : ArrayView[async () -> A],
  allow_failure? : Bool = false,
) -> A {
  @async.any(tasks, allow_failure~)
}

///|
/// 指定時間内に完了しない非同期操作を中断し、`TimeoutError` を送出する。
pub async fn[A] timeout(milliseconds : Int, action : async () -> A) -> A {
  @async.with_timeout(milliseconds, action)
}

///| task group に子タスクを登録し、待機・キャンセル可能な Task を返す。

///|
/// 子タスクは group の寿命に属する。呼び出し元は `task.wait()` で結果を
/// 待つか、`task.cancel()` で明示的に中断できる。
pub fn[G, A] fork(
  group : @async.TaskGroup[G],
  task : async () -> A,
) -> @async.Task[A] {
  group.spawn(task)
}
