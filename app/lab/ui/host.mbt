///|
fn[T : Eq] observe_host(
  initial : T,
  subscribe : ((T) -> Unit) -> Unit,
  after_render? : () -> Unit,
) -> @rabbita.Val[T] {
  let (state, _) = @rabbita.create_state_with_init(
    init=fn(emit) {
      (
        initial,
        @cmd.custom_cmd(fn(scheduler) {
          subscribe(value => scheduler.add(emit(value)))
        }),
      )
    },
    update=fn(_, value, _) {
      let effect = match after_render {
        Some(sync) => @cmd.custom_cmd(_ => sync(), kind=@cmd.after_render)
        None => @cmd.none
      }
      (value, effect)
    },
  )
  state
}
