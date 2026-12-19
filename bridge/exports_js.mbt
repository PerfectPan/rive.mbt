// JS interface. The functions keep the names and signatures the host imports.

///|
/// Create a handle without selecting an artboard. Loading errors stay on the
/// handle so `describe` can return them to the host.
#export_name("loadRive")
pub fn load_rive(data : Bytes) -> Handle {
  create_handle(data)
}

///|
/// Return JSON describing the loaded file, or an object with an `error` field if
/// loading failed.
#export_name("describeRive")
pub fn describe(h : Handle) -> String {
  h.describe()
}

///|
/// Select a board and at most one clip or machine. Use `-1` for an omitted mode.
/// A nonempty error string leaves the previous selection active.
#export_name("selectRive")
pub fn select_player(
  h : Handle,
  board : Int32,
  clip : Int32,
  machine : Int32,
) -> String {
  h.select_player(board, clip, machine)
}

///|
/// Advance one logical step without constructing a picture. An empty string
/// means success.
#export_name("advanceRive")
pub fn advance(h : Handle, seconds : Double) -> String {
  h.step(seconds, false)
}

///|
/// Read the selected machine's input values as JSON without a playback step.
#export_name("inputsRive")
pub fn inputs(h : Handle) -> String {
  h.inputs()
}

///|
/// Return a frame as JSON after a relative advance or an absolute seek in
/// seconds. Use `current` for a read without evaluation.
#export_name("frameRive")
pub fn render(h : Handle, seconds : Double, seek : Bool) -> String {
  h.render(seconds, seek)
}

///|
/// Set a state-machine input by index, processing an immediate tick. Boolean and
/// trigger inputs accept zero or one. Success returns an empty string.
#export_name("inputRive")
pub fn set_value(h : Handle, id : Int32, value : Double) -> String {
  h.set_value(id, value)
}

///|
/// Dispatch a host hit by component ID and Rive event code. Use the
/// coordinate-based functions when the player owns hit testing.
#export_name("pointerRive")
pub fn pointer(h : Handle, id : Int32, event : Int32) -> Bool {
  h.pointer(id, event)
}

///|
/// Return raw in-band bytes for an image asset once at load time (empty when
/// absent or non-image) so hosts decode binary directly without per-frame Base64.
#export_name("assetBytesRive")
pub fn asset_bytes(h : Handle, index : Int32) -> Bytes {
  h.asset_bytes(index)
}

///|
/// Inspect without ticking. Some blend states intentionally accumulate on
/// each clock event, including an explicit zero-second update.
#export_name("currentRive")
pub fn current(h : Handle) -> String {
  h.current()
}

///|
/// Read the event queue as JSON without consuming it. An explicit advance clears
/// the preceding queue.
#export_name("eventsRive")
pub fn events(h : Handle) -> String {
  h.events()
}

///|
/// Return queued events as a JSON array and clear them in the same call.
#export_name("takeEventsRive")
pub fn take_events(h : Handle) -> String {
  h.take_events()
}

///|
/// Press at a root artboard position. Buttons 0, 1 and 2 select primary,
/// secondary and middle respectively.
#export_name("pointerDownRive")
pub fn pointer_down(h : Handle, x : Double, y : Double, button : Int32) -> Bool {
  h.pointer_down(x, y, button)
}

///|
/// Release at a root artboard position. A matching press can also dispatch a
/// click, so the host should send one release.
#export_name("pointerUpRive")
pub fn pointer_up(h : Handle, x : Double, y : Double, button : Int32) -> Bool {
  h.pointer_up(x, y, button)
}

///|
/// Update hover targets in root artboard coordinates, including enter and exit
/// actions.
#export_name("pointerMoveRive")
pub fn pointer_move(h : Handle, x : Double, y : Double) -> Bool {
  h.pointer_move(x, y)
}

///|
/// Notify the player that the pointer left the artboard, ending the active hover.
#export_name("pointerExitRive")
pub fn pointer_exit(h : Handle, x : Double, y : Double) -> Bool {
  h.pointer_exit(x, y)
}

///|
/// Dispatch a scroll wheel content displacement in root artboard coordinates.
/// Returns false when no scroll view handled the event.
#export_name("scrollRive")
pub fn scroll(
  h : Handle,
  x : Double,
  y : Double,
  dx : Double,
  dy : Double,
) -> Bool {
  h.scroll(x, y, dx, dy)
}

///|
/// Return JSON with a numeric `value` for a nested input or a null value for an
/// unknown path or name.
#export_name("nestedInputRive")
pub fn nested_input(h : Handle, path : String, name : String) -> String {
  h.nested_input(path, name)
}

///|
/// Address a nested machine by slash-separated component names. Return an empty
/// string on success or an error message.
#export_name("setNestedInputRive")
pub fn set_nested_input(
  h : Handle,
  path : String,
  name : String,
  value : Double,
) -> String {
  h.set_nested_input(path, name, value)
}

///|
/// Queue a pulse on a named nested trigger. A missing path or an input of another
/// kind returns an error string.
#export_name("fireNestedTriggerRive")
pub fn fire_nested_trigger(h : Handle, path : String, name : String) -> String {
  h.fire_nested_trigger(path, name)
}

///|
/// Fire the component trigger `name` on the root artboard or, with a
/// slash-separated component `path`, on a nested artboard. The next frame
/// processes the fire. A missing path or trigger, or a component of another
/// kind, returns an error string.
#export_name("fireComponentTriggerRive")
pub fn fire_component_trigger(
  h : Handle,
  name : String,
  path : String,
) -> String {
  h.fire_component_trigger(name, path)
}

///|
/// Fetch raw embedded font bytes once by global FileAsset index.
/// Returns empty bytes when the index does not reference an embedded FontAsset.
#export_name("fontBytesRive")
pub fn font_bytes(h : Handle, index : Int32) -> Bytes {
  h.font_bytes(index)
}

///|
/// Look up a run by name along a JSON array of nested component names. The JSON
/// `found` flag distinguishes missing runs from empty text.
#export_name("textRunRive")
pub fn text_run(h : Handle, name : String, path : String) -> String {
  h.text_run(name, path)
}

///|
/// Override a named run along a JSON path of component names. Return false if the
/// instance or run is absent.
#export_name("setTextRunRive")
pub fn set_text_run(
  h : Handle,
  name : String,
  value : String,
  path : String,
) -> Bool {
  h.set_text_run(name, value, path)
}

///|
/// Override a root text run by component ID, including unnamed runs. Invalid IDs
/// return false.
#export_name("setTextRunByIdRive")
pub fn set_text_run_by_id(h : Handle, id : Int32, value : String) -> Bool {
  h.set_text_run_by_id(id, value)
}

///|
/// Return evaluated root text in request order. Invalid or missing IDs occupy
/// null slots. An invalid input array returns an empty array.
#export_name("textRunsByIdsRive")
pub fn text_runs_by_ids(h : Handle, ids_json : String) -> String {
  h.text_runs_by_ids(ids_json)
}

///|
/// Enumerate the requested instance as JSON. The empty path selects the root. An
/// unresolved instance produces an empty array.
#export_name("vmPropertiesRive")
pub fn vm_properties(h : Handle, path : String) -> String {
  h.vm_properties(path)
}

///|
/// Read a property by slash-separated path. The JSON `value` is null for an
/// unresolved property.
#export_name("vmGetRive")
pub fn vm_get(h : Handle, path : String) -> String {
  h.vm_get(path)
}

///|
/// Set a file image index. The bridge uses -1 for an explicit clear.
/// A nonempty error leaves the image property unchanged.
#export_name("vmSetImageRive")
pub fn vm_set_image(h : Handle, path : String, index : Int32) -> String {
  h.vm_set_image(path, index)
}

///|
/// Write a finite number through a view-model path. Use a zero-second frame to
/// evaluate pending changes.
#export_name("vmSetNumberRive")
pub fn vm_set_number(h : Handle, path : String, value : Double) -> String {
  h.vm_set_number(path, value)
}

///|
/// Write through the view model so later binding updates can still control the
/// text run.
#export_name("vmSetStringRive")
pub fn vm_set_string(h : Handle, path : String, value : String) -> String {
  h.vm_set_string(path, value)
}

///|
/// Write a boolean through a view-model path. A missing property or type mismatch
/// returns an error string.
#export_name("vmSetBooleanRive")
pub fn vm_set_boolean(h : Handle, path : String, value : Bool) -> String {
  h.vm_set_boolean(path, value)
}

///|
/// Write a packed unsigned ARGB color with alpha in the high byte. Success
/// returns an empty string.
#export_name("vmSetColorRive")
pub fn vm_set_color(h : Handle, path : String, argb : UInt32) -> String {
  h.vm_set_color(path, argb)
}

///|
/// Set an enum property by zero-based member index. Invalid indices return an
/// error string.
#export_name("vmSetEnumRive")
pub fn vm_set_enum(h : Handle, path : String, index : Int32) -> String {
  h.vm_set_enum(path, index)
}

///|
/// Set an enum by its exact member name. Unknown names return an error string.
#export_name("vmSetEnumNameRive")
pub fn vm_set_enum_name(h : Handle, path : String, name : String) -> String {
  h.vm_set_enum_name(path, name)
}

///|
/// Point a view-model artboard property at a file artboard index. `-1` clears
/// it; an unknown path, another property type or an index outside the file
/// returns an error string and leaves the value unchanged.
#export_name("vmSetArtboardRive")
pub fn vm_set_artboard(h : Handle, path : String, index : Int32) -> String {
  h.vm_set_artboard(path, index)
}

///|
/// Increment the trigger count for a view-model path. The player processes
/// listeners on its next tick.
#export_name("vmTriggerRive")
pub fn vm_trigger(h : Handle, path : String) -> String {
  h.vm_trigger(path)
}

///|
/// Return the item count of a ViewModel list at `path` in JSON `length`, or null
/// when `path` does not resolve to a list property.
#export_name("vmListLengthRive")
pub fn vm_list_length(h : Handle, path : String) -> String {
  h.vm_list_length(path)
}

///|
/// Instantiate `model` (using `instance` template when nonempty, otherwise its
/// default or blank model) and insert it at `index` in the list at `path`.
/// Returns JSON `{"ok": true/false}` or `{"error": ...}`.
#export_name("vmListInsertRive")
pub fn vm_list_insert(
  h : Handle,
  path : String,
  index : Int32,
  model : String,
  instance : String,
) -> String {
  h.vm_list_insert(path, index, model, instance)
}

///|
/// Remove the item at `index` from the ViewModel list at `path` and reclaim
/// unreachable ViewModel instances. Returns JSON `{"ok": true/false}` or
/// `{"error": ...}`.
#export_name("vmListRemoveRive")
pub fn vm_list_remove(h : Handle, path : String, index : Int32) -> String {
  h.vm_list_remove(path, index)
}

///|
/// Swap items at `first` and `second` in the ViewModel list at `path`. Returns
/// JSON `{"ok": true/false}` or `{"error": ...}`.
#export_name("vmListSwapRive")
pub fn vm_list_swap(
  h : Handle,
  path : String,
  first : Int32,
  second : Int32,
) -> String {
  h.vm_list_swap(path, first, second)
}

///|
/// Bind a blank instance when `blank` is set. Otherwise use the named instance or
/// the default for an empty name.
#export_name("resetViewModelRive")
pub fn reset_view_model(h : Handle, name : String, blank : Bool) -> String {
  h.reset_view_model(name, blank)
}

///|
/// Return an evaluated scalar in the JSON `value` field. Use an empty path for
/// the root and a slash-separated path for a nested board.
#export_name("componentPropRive")
pub fn component_prop(
  h : Handle,
  name : String,
  property : Int32,
  path : String,
) -> String {
  h.component_prop(name, property, path)
}

///|
/// Enumerate currently visible semantic nodes as a JSON array in reading order
/// without advancing time or mutating state.
#export_name("semanticNodesRive")
pub fn semantic_nodes(h : Handle) -> String {
  h.semantic_nodes()
}

///|
/// Dispatch a semantic action (`"tap"`, `"increase"`, `"decrease"`) to a node
/// identified by a `key` returned from `semanticNodesRive`.
#export_name("semanticActionRive")
pub fn semantic_action(h : Handle, key : String, action : String) -> Bool {
  h.semantic_action(key, action)
}

///|
/// Move focus to the next traversable focus stop. Returns `true` when focus
/// lands on a stop, or `false` when focus clears past the root end or stays put.
#export_name("focusNextRive")
pub fn focus_next(h : Handle) -> Bool {
  h.focus_next()
}

///|
/// Move focus to the previous traversable focus stop. Returns `true` when focus
/// lands on a stop, or `false` when focus clears past the root start or stays
/// put.
#export_name("focusPreviousRive")
pub fn focus_previous(h : Handle) -> Bool {
  h.focus_previous()
}

///|
/// Clear primary focus on the active player, firing blur listeners along the
/// blurred focus chain.
#export_name("clearFocusRive")
pub fn clear_focus(h : Handle) -> Unit {
  h.clear_focus()
}

///|
/// Return `true` when any focusable node currently holds primary focus.
#export_name("hasFocusRive")
pub fn has_focus(h : Handle) -> Bool {
  h.has_focus()
}

///|
/// Return `true` when the active artboard tree contains at least one focus node.
#export_name("hasFocusNodesRive")
pub fn has_focus_nodes(h : Handle) -> Bool {
  h.has_focus_nodes()
}

///|
/// Programmatically focus the `FocusData` attached to `target` on the root
/// artboard (empty `path`) or a nested artboard addressed by slash-separated
/// component names. Returns `true` when focus lands on that target.
#export_name("focusTargetRive")
pub fn focus_target(h : Handle, target : Int32, path : String) -> Bool {
  h.focus_target(target, path)
}

///|
/// Return JSON with `bounds` as `[minX, minY, maxX, maxY]` in root artboard
/// space, or `null` when no layout-backed element holds primary focus.
#export_name("focusBoundsRive")
pub fn focus_bounds(h : Handle) -> String {
  h.focus_bounds()
}

///|
/// Dispatch a keyboard event along the active focus path using upstream Rive
/// `Key` and `KeyModifiers` codes. Uses `Meta (8)` as the default `TextInput`
/// shortcut modifier. Returns `true` when handled by the scene.
#export_name("keyInputRive")
pub fn key_input(
  h : Handle,
  key : Int32,
  modifiers : Int32,
  is_down : Bool,
  repeat : Bool,
) -> Bool {
  h.key_input(key, modifiers, is_down, repeat)
}

///|
/// Dispatch a keyboard event along the active focus path with an explicit host
/// `system_modifier` (`2` = Ctrl on Windows, `8` = Meta elsewhere) for
/// `TextInput` shortcuts while preserving raw `modifiers` for listeners.
#export_name("keyInputWithSystemRive")
pub fn key_input_with_system(
  h : Handle,
  key : Int32,
  modifiers : Int32,
  is_down : Bool,
  repeat : Bool,
  system_modifier : Int32,
) -> Bool {
  h.key_input_with_system(key, modifiers, is_down, repeat, system_modifier)
}

///|
/// Dispatch host-committed text along the active focus path. Returns `true`
/// when a focused text input accepts the text, or `false` when unhandled or
/// only observed by non-claiming listeners.
#export_name("textInputRive")
pub fn text_input(h : Handle, text : String) -> Bool {
  h.text_input(text)
}

///|
/// Set the `(x, y)` axis coordinates of a `Joystick` (148) component identified
/// by its artboard slot ID, optionally addressing a nested artboard by
/// slash-separated component names. Invalid IDs, paths, or non-finite values
/// return `false` without mutating other nodes.
#export_name("setJoystickRive")
pub fn set_joystick(
  h : Handle,
  id : Int32,
  x : Double,
  y : Double,
  path : String,
) -> Bool {
  h.set_joystick(id, x, y, path)
}

///|
/// Submit a little-endian v2 gamepad batch buffer. Validates the entire batch
/// before mutating tracked devices or dispatching listeners; returns `false`
/// with no state changes on malformed, out-of-range, or unknown-device input.
#export_name("submitGamepadsRive")
pub fn submit_gamepads(h : Handle, data : Bytes) -> Bool {
  h.submit_gamepads(data)
}
