///|
/// A key/phase/modifier matcher attached to a `ListenerInputTypeKeyboard` (665).
/// Uses full `UInt32` wire fields matching `KeyboardInputBase`:
/// - `key_type`: `0xFFFF_FFFFU` matches any key; otherwise exact `rive::Key` code.
/// - `key_phase`: bit 0 = down, bit 1 = repeat, bit 2 = up; `0U` matches none.
/// - `modifiers`: bit 0 = shift, bit 1 = ctrl, bit 2 = alt, bit 3 = meta.
priv struct KeyboardInputSpec {
  key_type : UInt32
  key_phase : UInt32
  modifiers : UInt32
}

///|
const KEY_TYPE_WILDCARD : UInt32 = 0xFFFF_FFFFU

///|
fn key_phase_matches(key_phase : UInt32, is_down : Bool, repeat : Bool) -> Bool {
  let bit = if !is_down { 4U } else if repeat { 2U } else { 1U }
  (key_phase & bit) != 0U
}

///|
fn keyboard_input_matches(
  spec : KeyboardInputSpec,
  key : Int32,
  modifiers : Int32,
  is_down : Bool,
  repeat : Bool,
) -> Bool {
  key >= 0 &&
  modifiers >= 0 &&
  (
    spec.key_type == KEY_TYPE_WILDCARD ||
    spec.key_type == key.reinterpret_as_uint()
  ) &&
  spec.modifiers == modifiers.reinterpret_as_uint() &&
  key_phase_matches(spec.key_phase, is_down, repeat)
}

///|
/// Mirrors `ListenerInputTypeKeyboard::keyboardListenerConstraintsMet`.
/// A keyboard input type with zero `KeyboardInput` children matches any key.
fn keyboard_listener_constraints_met(
  listener : ListenerDef,
  key : Int32,
  modifiers : Int32,
  is_down : Bool,
  repeat : Bool,
) -> Bool {
  listener.triggers.any(tr => {
    tr.kind == 15 &&
    (
      tr.keys.is_empty() ||
      tr.keys.any(ki => {
        keyboard_input_matches(ki, key, modifiers, is_down, repeat)
      })
    )
  })
}

///|
/// Mirrors `ListenerInputTypeKeyboard::keyboardListenerOwnsKey`: true only when
/// the listener names this exact key and modifier combination (not wildcard).
fn keyboard_listener_owns_key(
  listener : ListenerDef,
  key : Int32,
  modifiers : Int32,
) -> Bool {
  guard key >= 0 && modifiers >= 0 else { return false }
  let key_u = key.reinterpret_as_uint()
  let mod_u = modifiers.reinterpret_as_uint()
  listener.triggers.any(tr => {
    tr.kind == 15 &&
    tr.keys.any(ki => ki.key_type == key_u && ki.modifiers == mod_u)
  })
}

///|
fn machine_has_capture_keyboard(machine : Machine, target_id : Int32) -> Bool {
  machine_has_listener_trigger(machine, target_id, 15, true)
}

///|
fn InputScope::dispatch_focus(self : InputScope, ev : FocusEventItem) -> Bool {
  let prev = self.queue.enter_focus(ev.scope_id)
  apply_focus_text_input(
    self.scene.text_inputs,
    self.scene.frame,
    ev.target_id,
    ev.is_focus,
    ev.by_traversal,
  )
  let want = if ev.is_focus { 13 } else { 14 }
  let mut fired = false
  for sm in self.scene.machines {
    let ctx = self.listener(sm)
    for def in sm.machine.listener_defs {
      if def.target == ev.target_id &&
        def.phase == 0 &&
        listener_has_trigger(def, want) &&
        ctx.run_actions(def.actions, source=SrcFocus(ev.is_focus)) {
        fired = true
      }
    }
    if ctx.apply_local() {
      fired = true
    }
  }
  self.queue.restore_focus(prev)
  fired
}

///|
fn Player::process_focus_events(self : Player) -> Bool {
  if self.focus.queued_events.is_empty() {
    return false
  }
  // Why: listeners can queue focus changes for the next pass.
  let batch = self.focus.queued_events.copy()
  self.focus.queued_events.clear()
  let context = self.vm_context()
  let mut fired = false
  for ev in batch {
    if self.input_scope(ev.scope_id, context) is Some(scope) &&
      scope.dispatch_focus(ev) {
      fired = true
    }
  }
  fired
}

///|
fn FocusManager::capture_path(
  self : FocusManager,
  boundary : Int32,
) -> Array[Int32] {
  let mut node = self.primary
  if boundary >= 0 {
    let mut anc = node
    while anc >= 0 && anc != boundary {
      anc = self.nodes[anc].parent
    }
    if anc >= 0 {
      node = anc
    }
  }
  let rev : Array[Int32] = []
  let mut cur = node
  while cur >= 0 {
    if self.nodes[cur].captures_input {
      rev.push(cur)
    }
    cur = self.nodes[cur].parent
  }
  rev.rev_in_place()
  rev
}

///|
fn FocusManager::find_captured_press(self : FocusManager, key : Int32) -> Int32 {
  self.captured_presses.search_by(entry => entry.key == key).unwrap_or(-1)
}

///|
/// Maximum number of active captured key presses tracked per player when key
/// releases are dropped (e.g. window blur).
const MAX_CAPTURED_PRESSES : Int32 = 32

///|
/// Valid upstream `rive::Key` numeric range (`1..0xFFFF`) and `KeyModifiers`
/// bitmask (`0..15`). Rejects zero/negative/out-of-range inputs before routing
/// so wildcard keyboard listeners never observe invalid keys or modifiers.
fn is_valid_key_input(key : Int32, modifiers : Int32) -> Bool {
  key > 0 && key <= 0xFFFF && modifiers >= 0 && (modifiers & 15) == modifiers
}

///|
fn FocusManager::record_captured_press(
  self : FocusManager,
  key : Int32,
  claimed_node : Int32,
) -> Unit {
  guard key > 0 && key <= 0xFFFF && self.nodes.get(claimed_node) is Some(node) else {
    return
  }
  let existing = self.find_captured_press(key)
  if existing >= 0 {
    ignore(self.captured_presses.remove(existing))
  } else if self.captured_presses.length() >= MAX_CAPTURED_PRESSES {
    ignore(self.captured_presses.remove(0))
  }
  self.captured_presses.push({ key, target: (node.scope_id, node.target_id), })
}

///|
/// Dispatch a keyboard event along the active focus path using upstream Rive
/// `Key` and `KeyModifiers` codes. `system_modifier` selects the active
/// platform shortcut modifier for `TextInput` editing (`2` = Ctrl on Windows,
/// `8` = Meta elsewhere; default `8`), while keyboard listeners always observe
/// the raw `modifiers`. Returns `true` when a focused listener or `TextInput`
/// handled or claimed the key, or `false` so the host may continue handling it.
pub fn Player::key_input(
  self : Player,
  key : Int32,
  modifiers~ : Int32 = 0,
  is_down~ : Bool = true,
  repeat~ : Bool = false,
  system_modifier~ : Int32 = 8,
) -> Bool {
  guard is_valid_key_input(key, modifiers) && system_modifier is (2 | 8) else {
    return false
  }
  self.dispatch_focused(
    Key({ key, modifiers, is_down, repeat, system_modifier, }),
  )
}
