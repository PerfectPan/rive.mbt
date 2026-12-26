///|
fn machine_has_capture_text(machine : Machine, target_id : Int32) -> Bool {
  machine_has_listener_trigger(machine, target_id, 8, true)
}

///|
/// Why: pointer focus checks must not instantiate a view model on the way
/// to the target. Only the owning frame's object kind is needed.
fn Player::is_focus_node_text_input(self : Player, node_id : Int32) -> Bool {
  guard self.focus.nodes.get(node_id) is Some(node) else { return false }
  fn contains(scene : Scene) -> Bool {
    if scene.scope_id == node.scope_id {
      return is_text_input_object(scene.frame, node.target_id)
    }
    scene.any_child(inst => contains(inst.scene))
  }
  contains(self.scene)
}

///|
/// Dispatch host-committed text along the active focus path (capture from root
/// to focus, then bubble from focus to root). Returns `true` when a focused
/// `TextInput` accepts the text, or `false` when unhandled or only observed by
/// non-claiming text listeners.
pub fn Player::text_input(self : Player, text : String) -> Bool {
  self.dispatch_focused(Text(text))
}
