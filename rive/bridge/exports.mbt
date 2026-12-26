///|
/// Return JSON describing the loaded file, or an object with an `error` field if
/// loading failed.
#export_name("describeRive")
pub fn describe(h : HostHandle) -> String {
  match resolve_handle(h).movie {
    Ok(movie) => @json.to_json(movie.info).stringify()
    Err(message) => error_json(message)
  }
}

///|
/// Select a board and at most one clip or machine. Use `-1` for an omitted mode.
/// A nonempty error string leaves the previous selection active.
#export_name("selectRive")
pub fn select_player(
  h : HostHandle,
  board : Int32,
  clip : Int32,
  machine : Int32,
) -> String {
  resolve_handle(h).select_player(board, clip, machine)
}

///|
/// Select the artboard without starting its default timeline or machine.
#export_name("selectStaticRive")
pub fn select_static(h : HostHandle, board : Int32) -> String {
  resolve_handle(h).select_player(board, -1, -1, still=true)
}

///|
/// Advance one logical step without constructing a picture. An empty string
/// means success.
#export_name("advanceRive")
pub fn advance(h : HostHandle, seconds : Double) -> String {
  resolve_handle(h).step(seconds, false)
}

///|
/// Read the selected machine's input values as JSON without a playback step.
#export_name("inputsRive")
pub fn inputs(h : HostHandle) -> String {
  resolve_handle(h).active_json(fn(p) { @json.to_json(p.input_values()) })
}

///|
/// Return a frame as JSON after a relative advance or an absolute seek in
/// seconds. Use `current` for a read without evaluation.
#export_name("frameRive")
pub fn render(h : HostHandle, seconds : Double, seek : Bool) -> String {
  let handle = resolve_handle(h)
  let error = handle.step(seconds, seek)
  if error != "" {
    error_json(error)
  } else {
    handle.current()
  }
}

///|
/// Set a state-machine input by index, processing an immediate tick. Boolean and
/// trigger inputs accept zero or one. Success returns an empty string.
#export_name("inputRive")
pub fn set_value(h : HostHandle, id : Int32, value : Double) -> String {
  resolve_handle(h).active_call(fn(p) raise { p.input(id, value) })
}

///|
/// Dispatch a host hit by component ID and Rive event code. Use the
/// coordinate-based functions when the player owns hit testing.
#export_name("pointerRive")
pub fn pointer(h : HostHandle, id : Int32, event : Int32) -> Bool {
  resolve_handle(h).active is Some(p) && p.pointer(id, event)
}

///|
/// Inspect without ticking. Some blend states intentionally accumulate on
/// each clock event, including an explicit zero-second update.
#export_name("currentRive")
pub fn current(h : HostHandle) -> String {
  resolve_handle(h).current()
}

///|
/// Read the event queue as JSON without consuming it. An explicit advance clears
/// the preceding queue.
#export_name("eventsRive")
pub fn events(h : HostHandle) -> String {
  resolve_handle(h).active_json(fn(p) { @json.to_json(p.events()) })
}

///|
/// Return queued events as a JSON array and clear them in the same call.
#export_name("takeEventsRive")
pub fn take_events(h : HostHandle) -> String {
  resolve_handle(h).active_json(fn(p) { @json.to_json(p.take_events()) })
}

///|
/// Press at a root artboard position. Buttons 0, 1 and 2 select primary,
/// secondary and middle respectively.
#export_name("pointerDownRive")
pub fn pointer_down(
  h : HostHandle,
  x : Double,
  y : Double,
  button : Int32,
) -> Bool {
  resolve_handle(h).active is Some(p) && p.pointer_down(x, y, button~)
}

///|
/// Release at a root artboard position. A matching press can also dispatch a
/// click, so the host should send one release.
#export_name("pointerUpRive")
pub fn pointer_up(
  h : HostHandle,
  x : Double,
  y : Double,
  button : Int32,
) -> Bool {
  resolve_handle(h).active is Some(p) && p.pointer_up(x, y, button~)
}

///|
/// Update hover targets in root artboard coordinates, including enter and exit
/// actions.
#export_name("pointerMoveRive")
pub fn pointer_move(h : HostHandle, x : Double, y : Double) -> Bool {
  resolve_handle(h).active is Some(p) && p.pointer_move(x, y)
}

///|
/// Notify the player that the pointer left the artboard, ending the active hover.
#export_name("pointerExitRive")
pub fn pointer_exit(h : HostHandle, x : Double, y : Double) -> Bool {
  resolve_handle(h).active is Some(p) && p.pointer_exit(x, y)
}

///|
/// Dispatch a scroll wheel content displacement in root artboard coordinates.
/// Returns false when no scroll view handled the event.
#export_name("scrollRive")
pub fn scroll(
  h : HostHandle,
  x : Double,
  y : Double,
  dx : Double,
  dy : Double,
) -> Bool {
  resolve_handle(h).active is Some(p) && p.scroll(x, y, dx, dy)
}

///|
/// Return JSON with a numeric `value` for a nested input or a null value for an
/// unknown path or name.
#export_name("nestedInputRive")
pub fn nested_input(h : HostHandle, path : String, name : String) -> String {
  resolve_handle(h).active_json(fn(p) {
    { "value": optional_json(p.nested_input(path, name)) }
  })
}

///|
/// Address a nested machine by slash-separated component names. Return an empty
/// string on success or an error message.
#export_name("setNestedInputRive")
pub fn set_nested_input(
  h : HostHandle,
  path : String,
  name : String,
  value : Double,
) -> String {
  resolve_handle(h).active_call(fn(p) raise {
    p.set_nested_input(path, name, value)
  })
}

///|
/// Queue a pulse on a named nested trigger. A missing path or an input of another
/// kind returns an error string.
#export_name("fireNestedTriggerRive")
pub fn fire_nested_trigger(
  h : HostHandle,
  path : String,
  name : String,
) -> String {
  resolve_handle(h).active_call(fn(p) raise {
    p.fire_nested_trigger(path, name)
  })
}

///|
/// Fire the component trigger `name` on the root artboard or, with a
/// slash-separated component `path`, on a nested artboard. The next frame
/// processes the fire. A missing path or trigger, or a component of another
/// kind, returns an error string.
#export_name("fireComponentTriggerRive")
pub fn fire_component_trigger(
  h : HostHandle,
  name : String,
  path : String,
) -> String {
  resolve_handle(h).active_call(fn(p) raise {
    p.fire_component_trigger(name, path~)
  })
}

///|
/// Look up a run by name along a JSON array of nested component names. The JSON
/// `found` flag distinguishes missing runs from empty text.
#export_name("textRunRive")
pub fn text_run(h : HostHandle, name : String, path : String) -> String {
  resolve_handle(h).active_json(fn(p) {
    match p.text_run(name, path=parse_nested_path(path)) {
      Some(value) => { "found": true, "value": value }
      None => { "found": false }
    }
  })
}

///|
/// Override a named run along a JSON path of component names. Return false if the
/// instance or run is absent.
#export_name("setTextRunRive")
pub fn set_text_run(
  h : HostHandle,
  name : String,
  value : String,
  path : String,
) -> Bool {
  resolve_handle(h).active is Some(p) &&
  p.set_text_run(name, value, path=parse_nested_path(path))
}

///|
/// Override a root text run by component ID, including unnamed runs. Invalid IDs
/// return false.
#export_name("setTextRunByIdRive")
pub fn set_text_run_by_id(h : HostHandle, id : Int32, value : String) -> Bool {
  resolve_handle(h).active is Some(p) && p.set_text_run_by_id(id, value)
}

///|
/// Return evaluated root text in request order. Invalid or missing IDs occupy
/// null slots. An invalid input array returns an empty array.
#export_name("textRunsByIdsRive")
pub fn text_runs_by_ids(h : HostHandle, ids_json : String) -> String {
  resolve_handle(h).active_json(fn(p) {
    let parsed = @json.parse(ids_json) catch { _ => return Json::array([]) }
    guard parsed is Array(items) else { return Json::array([]) }
    Json::array(
      items.map(item => {
        match item {
          Number(n, ..) if n >= 0 &&
            n <= 2147483647 &&
            n.to_int().to_double() == n =>
            optional_json(p.text_run_by_id(n.to_int()))
          _ => Json::null()
        }
      }),
    )
  })
}

///|
/// Enumerate the requested instance as JSON. The empty path selects the root. An
/// unresolved instance produces an empty array.
#export_name("vmPropertiesRive")
pub fn vm_properties(h : HostHandle, path : String) -> String {
  resolve_handle(h).active_json(fn(p) { @json.to_json(p.vm_properties(path~)) })
}

///|
/// Read a property by slash-separated path. The JSON `value` is null for an
/// unresolved property.
#export_name("vmGetRive")
pub fn vm_get(h : HostHandle, path : String) -> String {
  resolve_handle(h).active_json(fn(p) {
    { "value": optional_json(p.vm_get(path)) }
  })
}

///|
/// Set a file image index. The bridge uses -1 for an explicit clear.
/// A nonempty error leaves the image property unchanged.
#export_name("vmSetImageRive")
pub fn vm_set_image(h : HostHandle, path : String, index : Int32) -> String {
  resolve_handle(h).active_call(fn(p) raise {
    let selection : Int32? = if index == -1 { None } else { Some(index) }
    p.vm_set_image(path, selection)
  })
}

///|
/// Write a finite number through a view-model path. Use a zero-second frame to
/// evaluate pending changes.
#export_name("vmSetNumberRive")
pub fn vm_set_number(h : HostHandle, path : String, value : Double) -> String {
  resolve_handle(h).active_call(fn(p) raise { p.vm_set_number(path, value) })
}

///|
/// Write through the view model so later binding updates can still control the
/// text run.
#export_name("vmSetStringRive")
pub fn vm_set_string(h : HostHandle, path : String, value : String) -> String {
  resolve_handle(h).active_call(fn(p) raise { p.vm_set_string(path, value) })
}

///|
/// Write a boolean through a view-model path. A missing property or type mismatch
/// returns an error string.
#export_name("vmSetBooleanRive")
pub fn vm_set_boolean(h : HostHandle, path : String, value : Bool) -> String {
  resolve_handle(h).active_call(fn(p) raise { p.vm_set_boolean(path, value) })
}

///|
/// Write a packed unsigned ARGB color with alpha in the high byte. Success
/// returns an empty string.
#export_name("vmSetColorRive")
pub fn vm_set_color(h : HostHandle, path : String, argb : UInt32) -> String {
  resolve_handle(h).active_call(fn(p) raise { p.vm_set_color(path, argb) })
}

///|
/// Set an enum property by zero-based member index. Invalid indices return an
/// error string.
#export_name("vmSetEnumRive")
pub fn vm_set_enum(h : HostHandle, path : String, index : Int32) -> String {
  resolve_handle(h).active_call(fn(p) raise { p.vm_set_enum(path, index) })
}

///|
/// Set an enum by its exact member name. Unknown names return an error string.
#export_name("vmSetEnumNameRive")
pub fn vm_set_enum_name(h : HostHandle, path : String, name : String) -> String {
  resolve_handle(h).active_call(fn(p) raise { p.vm_set_enum_name(path, name) })
}

///|
/// Point a view-model artboard property at a file artboard index. `-1` clears
/// it; an unknown path, another property type or an index outside the file
/// returns an error string and leaves the value unchanged.
#export_name("vmSetArtboardRive")
pub fn vm_set_artboard(h : HostHandle, path : String, index : Int32) -> String {
  resolve_handle(h).active_call(fn(p) raise { p.vm_set_artboard(path, index) })
}

///|
/// Increment the trigger count for a view-model path. The player processes
/// listeners on its next tick.
#export_name("vmTriggerRive")
pub fn vm_trigger(h : HostHandle, path : String) -> String {
  resolve_handle(h).active_call(fn(p) raise { p.vm_trigger(path) })
}

///|
/// Return the item count of a ViewModel list at `path` in JSON `length`, or null
/// when `path` does not resolve to a list property.
#export_name("vmListLengthRive")
pub fn vm_list_length(h : HostHandle, path : String) -> String {
  resolve_handle(h).active_json(fn(p) {
    { "length": optional_json(p.vm_list_length(path)) }
  })
}

///|
/// Instantiate `model` (using `instance` template when nonempty, otherwise its
/// default or blank model) and insert it at `index` in the list at `path`.
/// Returns JSON `{"ok": true/false}` or `{"error": ...}`.
#export_name("vmListInsertRive")
pub fn vm_list_insert(
  h : HostHandle,
  path : String,
  index : Int32,
  model : String,
  instance : String,
) -> String {
  resolve_handle(h).list_action(fn(p) raise {
    p.vm_list_insert(path, index, model, instance~)
  })
}

///|
/// Remove the item at `index` from the ViewModel list at `path` and reclaim
/// unreachable ViewModel instances. Returns JSON `{"ok": true/false}` or
/// `{"error": ...}`.
#export_name("vmListRemoveRive")
pub fn vm_list_remove(h : HostHandle, path : String, index : Int32) -> String {
  resolve_handle(h).list_action(fn(p) raise { p.vm_list_remove(path, index) })
}

///|
/// Swap items at `first` and `second` in the ViewModel list at `path`. Returns
/// JSON `{"ok": true/false}` or `{"error": ...}`.
#export_name("vmListSwapRive")
pub fn vm_list_swap(
  h : HostHandle,
  path : String,
  first : Int32,
  second : Int32,
) -> String {
  resolve_handle(h).list_action(fn(p) raise {
    p.vm_list_swap(path, first, second)
  })
}

///|
/// Bind a blank instance when `blank` is set. Otherwise use the named instance or
/// the default for an empty name.
#export_name("resetViewModelRive")
pub fn reset_view_model(h : HostHandle, name : String, blank : Bool) -> String {
  resolve_handle(h).active_call(fn(p) raise {
    p.reset_view_model(name~, blank~)
  })
}

///|
/// Return an evaluated scalar in the JSON `value` field. Use an empty path for
/// the root and a slash-separated path for a nested board.
#export_name("componentPropRive")
pub fn component_prop(
  h : HostHandle,
  name : String,
  property : Int32,
  path : String,
) -> String {
  resolve_handle(h).active_json(fn(p) {
    { "value": p.component_prop_json(name, property, path~) }
  })
}

///|
/// Enumerate currently visible semantic nodes as a JSON array in reading order
/// without advancing time or mutating state.
#export_name("semanticNodesRive")
pub fn semantic_nodes(h : HostHandle) -> String {
  resolve_handle(h).active_json(fn(p) { @json.to_json(p.semantic_nodes()) })
}

///|
/// Dispatch a semantic action (`"tap"`, `"increase"`, `"decrease"`) to a node
/// identified by a `key` returned from `semanticNodesRive`.
#export_name("semanticActionRive")
pub fn semantic_action(h : HostHandle, key : String, action : String) -> Bool {
  resolve_handle(h).active is Some(p) && p.semantic_action(key, action)
}

///|
/// Focus the component owning a visible key from `semanticNodesRive`.
/// Returns `false` if the key is stale or the target cannot take focus.
#export_name("focusSemanticRive")
pub fn focus_semantic(h : HostHandle, key : String) -> Bool {
  resolve_handle(h).active is Some(p) && p.focus_semantic(key)
}

///|
/// Move focus to the next traversable focus stop. Returns `true` when focus
/// lands on a stop, or `false` when focus clears past the root end or stays put.
#export_name("focusNextRive")
pub fn focus_next(h : HostHandle) -> Bool {
  resolve_handle(h).active is Some(p) && p.focus_next()
}

///|
/// Move focus to the previous traversable focus stop. Returns `true` when focus
/// lands on a stop, or `false` when focus clears past the root start or stays
/// put.
#export_name("focusPreviousRive")
pub fn focus_previous(h : HostHandle) -> Bool {
  resolve_handle(h).active is Some(p) && p.focus_previous()
}

///|
/// Clear primary focus on the active player, firing blur listeners along the
/// blurred focus chain.
#export_name("clearFocusRive")
pub fn clear_focus(h : HostHandle) -> Unit {
  if resolve_handle(h).active is Some(p) {
    p.clear_focus()
  }
}

///|
/// Return `true` when any focusable node currently holds primary focus.
#export_name("hasFocusRive")
pub fn has_focus(h : HostHandle) -> Bool {
  resolve_handle(h).active is Some(p) && p.has_focus()
}

///|
/// Return `true` when the active artboard tree contains at least one focus node.
#export_name("hasFocusNodesRive")
pub fn has_focus_nodes(h : HostHandle) -> Bool {
  resolve_handle(h).active is Some(p) && p.has_focus_nodes()
}

///|
/// Programmatically focus the `FocusData` attached to `target` on the root
/// artboard (empty `path`) or a nested artboard addressed by slash-separated
/// component names. Returns `true` when focus lands on that target.
#export_name("focusTargetRive")
pub fn focus_target(h : HostHandle, target : Int32, path : String) -> Bool {
  resolve_handle(h).active is Some(p) && p.focus_target(target, path~)
}

///|
/// Return JSON with `bounds` as `[minX, minY, maxX, maxY]` in root artboard
/// space, or `null` when no layout-backed element holds primary focus.
#export_name("focusBoundsRive")
pub fn focus_bounds(h : HostHandle) -> String {
  resolve_handle(h).active_json(fn(p) {
    let b = p.focus_bounds()
    let bounds = if b.length() == 4 { @json.to_json(b) } else { Json::null() }
    { "bounds": bounds }
  })
}

///|
/// Dispatch a keyboard event along the active focus path using upstream Rive
/// `Key` and `KeyModifiers` codes. Uses `Meta (8)` as the default `TextInput`
/// shortcut modifier. Returns `true` when handled by the scene.
#export_name("keyInputRive")
pub fn key_input(
  h : HostHandle,
  key : Int32,
  modifiers : Int32,
  is_down : Bool,
  repeat : Bool,
) -> Bool {
  resolve_handle(h).active is Some(p) &&
  p.key_input(key, modifiers~, is_down~, repeat~)
}

///|
/// Dispatch a keyboard event along the active focus path with an explicit host
/// `system_modifier` (`2` = Ctrl on Windows, `8` = Meta elsewhere) for
/// `TextInput` shortcuts while preserving raw `modifiers` for listeners.
#export_name("keyInputWithSystemRive")
pub fn key_input_with_system(
  h : HostHandle,
  key : Int32,
  modifiers : Int32,
  is_down : Bool,
  repeat : Bool,
  system_modifier : Int32,
) -> Bool {
  resolve_handle(h).active is Some(p) &&
  p.key_input(key, modifiers~, is_down~, repeat~, system_modifier~)
}

///|
/// Dispatch host-committed text along the active focus path. Returns `true`
/// when a focused text input accepts the text, or `false` when unhandled or
/// only observed by non-claiming listeners.
#export_name("textInputRive")
pub fn text_input(h : HostHandle, text : String) -> Bool {
  resolve_handle(h).active is Some(p) && p.text_input(text)
}

///|
/// Set the `(x, y)` axis coordinates of a `Joystick` (148) component identified
/// by its artboard slot ID, optionally addressing a nested artboard by
/// slash-separated component names. Invalid IDs, paths, or non-finite values
/// return `false` without mutating other nodes.
#export_name("setJoystickRive")
pub fn set_joystick(
  h : HostHandle,
  id : Int32,
  x : Double,
  y : Double,
  path : String,
) -> Bool {
  resolve_handle(h).active is Some(p) && p.set_joystick(id, x, y, path~)
}
