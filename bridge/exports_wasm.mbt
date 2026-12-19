// Wasm-GC interface. Handles are indices into a table owned by this module,
// bytes cross the exported linear memory and strings are JavaScript strings.
// The host writes a file at the offset `reserveRive` returns before calling
// `loadRive`, and copies asset bytes out before their next call.

///|
let handles : Array[Handle?] = [None]

///|
let free_ids : Array[Int32] = []

///|
priv struct Stage {
  mut base : Int32
  mut end : Int32
  mut len : Int32
}

///|
let stage : Stage = { base: 0, end: 0, len: 0, }

///|
const PAGE : Int32 = 65536

// Why: the module's own memory sits below the staging area, and growth moves
// the area to the pages just obtained, so the two never overlap.

///|
extern "wasm" fn grow_memory(pages : Int32) -> Int32 =
  #|(func (param i32) (result i32) (memory.grow (local.get 0)))

///|
extern "wasm" fn load_byte(addr : Int32) -> Int32 =
  #|(func (param i32) (result i32) (i32.load8_u (local.get 0)))

///|
extern "wasm" fn load_word(addr : Int32) -> UInt64 =
  #|(func (param i32) (result i64) (i64.load (local.get 0)))

///|
extern "wasm" fn store_byte(addr : Int32, value : Int32) -> Unit =
  #|(func (param i32 i32) (i32.store8 (local.get 0) (local.get 1)))

///|
fn reserve(len : Int32) -> Int32 {
  if stage.end - stage.base >= len {
    return stage.base
  }
  let have = stage.end - stage.base
  let want = if len > 2 * have { len } else { 2 * have }
  let pages = (want + PAGE - 1) / PAGE
  let before = grow_memory(pages)
  if before < 0 {
    return -1
  }
  stage.base = before * PAGE
  stage.end = stage.base + pages * PAGE
  stage.base
}

///|
fn staged_bytes(len : Int32) -> Bytes {
  let bytes : FixedArray[Byte] = FixedArray::make(len, b'\x00')
  let words = len / 8
  for w in 0..<words {
    let at = w * 8
    bytes.unsafe_write_uint64_le(at, load_word(stage.base + at))
  }
  for i in (words * 8)..<len {
    bytes[i] = load_byte(stage.base + i).to_byte()
  }
  bytes.unsafe_reinterpret_as_bytes()
}

///|
fn stage_out(data : Bytes) -> Int32 {
  let len = data.length()
  if reserve(len) < 0 {
    return -1
  }
  for i in 0..<len {
    store_byte(stage.base + i, data[i].to_int())
  }
  len
}

// Why: an unknown or released index behaves like a handle without a player,
// so every wrapper is one call and none indexes outside the table.

///|
fn at(id : Int32) -> Handle {
  if id > 0 && id < handles.length() {
    match handles[id] {
      Some(h) => return h
      None => ()
    }
  }
  { movie: Err("No movie"), active: None, }
}

///|
#export_name("loadRive")
pub fn load_rive() -> Int32 {
  let id = match free_ids.pop() {
    Some(free) => free
    None => {
      handles.push(None)
      handles.length() - 1
    }
  }
  handles[id] = Some(create_handle(staged_bytes(stage.len)))
  id
}

///|
#export_name("describeRive")
pub fn describe(handle : Int32) -> String {
  at(handle).describe()
}

///|
#export_name("selectRive")
pub fn select_player(
  handle : Int32,
  board : Int32,
  clip : Int32,
  machine : Int32,
) -> String {
  at(handle).select_player(board, clip, machine)
}

///|
/// Advance one logical step without constructing a picture. An empty string
/// means success.
#export_name("advanceRive")
pub fn advance(handle : Int32, seconds : Double) -> String {
  at(handle).step(seconds, false)
}

///|
/// Read the selected machine's input values as JSON without a playback step.
#export_name("inputsRive")
pub fn inputs(handle : Int32) -> String {
  at(handle).inputs()
}

///|
#export_name("frameRive")
pub fn render(handle : Int32, seconds : Double, seek : Bool) -> String {
  at(handle).render(seconds, seek)
}

///|
#export_name("inputRive")
pub fn set_value(handle : Int32, id : Int32, value : Double) -> String {
  at(handle).set_value(id, value)
}

///|
#export_name("pointerRive")
pub fn pointer(handle : Int32, id : Int32, event : Int32) -> Bool {
  at(handle).pointer(id, event)
}

///|
#export_name("assetBytesRive")
pub fn asset_bytes(handle : Int32, index : Int32) -> Int32 {
  stage_out(at(handle).asset_bytes(index))
}

///|
#export_name("currentRive")
pub fn current(handle : Int32) -> String {
  at(handle).current()
}

///|
#export_name("eventsRive")
pub fn events(handle : Int32) -> String {
  at(handle).events()
}

///|
#export_name("takeEventsRive")
pub fn take_events(handle : Int32) -> String {
  at(handle).take_events()
}

///|
#export_name("pointerDownRive")
pub fn pointer_down(
  handle : Int32,
  x : Double,
  y : Double,
  button : Int32,
) -> Bool {
  at(handle).pointer_down(x, y, button)
}

///|
#export_name("pointerUpRive")
pub fn pointer_up(
  handle : Int32,
  x : Double,
  y : Double,
  button : Int32,
) -> Bool {
  at(handle).pointer_up(x, y, button)
}

///|
#export_name("pointerMoveRive")
pub fn pointer_move(handle : Int32, x : Double, y : Double) -> Bool {
  at(handle).pointer_move(x, y)
}

///|
#export_name("pointerExitRive")
pub fn pointer_exit(handle : Int32, x : Double, y : Double) -> Bool {
  at(handle).pointer_exit(x, y)
}

///|
#export_name("scrollRive")
pub fn scroll(
  handle : Int32,
  x : Double,
  y : Double,
  dx : Double,
  dy : Double,
) -> Bool {
  at(handle).scroll(x, y, dx, dy)
}

///|
#export_name("nestedInputRive")
pub fn nested_input(handle : Int32, path : String, name : String) -> String {
  at(handle).nested_input(path, name)
}

///|
#export_name("setNestedInputRive")
pub fn set_nested_input(
  handle : Int32,
  path : String,
  name : String,
  value : Double,
) -> String {
  at(handle).set_nested_input(path, name, value)
}

///|
#export_name("fireNestedTriggerRive")
pub fn fire_nested_trigger(
  handle : Int32,
  path : String,
  name : String,
) -> String {
  at(handle).fire_nested_trigger(path, name)
}

///|
#export_name("fireComponentTriggerRive")
pub fn fire_component_trigger(
  handle : Int32,
  name : String,
  path : String,
) -> String {
  at(handle).fire_component_trigger(name, path)
}

///|
#export_name("fontBytesRive")
pub fn font_bytes(handle : Int32, index : Int32) -> Int32 {
  stage_out(at(handle).font_bytes(index))
}

///|
#export_name("textRunRive")
pub fn text_run(handle : Int32, name : String, path : String) -> String {
  at(handle).text_run(name, path)
}

///|
#export_name("setTextRunRive")
pub fn set_text_run(
  handle : Int32,
  name : String,
  value : String,
  path : String,
) -> Bool {
  at(handle).set_text_run(name, value, path)
}

///|
#export_name("setTextRunByIdRive")
pub fn set_text_run_by_id(handle : Int32, id : Int32, value : String) -> Bool {
  at(handle).set_text_run_by_id(id, value)
}

///|
#export_name("textRunsByIdsRive")
pub fn text_runs_by_ids(handle : Int32, ids_json : String) -> String {
  at(handle).text_runs_by_ids(ids_json)
}

///|
#export_name("vmPropertiesRive")
pub fn vm_properties(handle : Int32, path : String) -> String {
  at(handle).vm_properties(path)
}

///|
#export_name("vmGetRive")
pub fn vm_get(handle : Int32, path : String) -> String {
  at(handle).vm_get(path)
}

///|
#export_name("vmSetImageRive")
pub fn vm_set_image(handle : Int32, path : String, index : Int32) -> String {
  at(handle).vm_set_image(path, index)
}

///|
#export_name("vmSetNumberRive")
pub fn vm_set_number(handle : Int32, path : String, value : Double) -> String {
  at(handle).vm_set_number(path, value)
}

///|
#export_name("vmSetStringRive")
pub fn vm_set_string(handle : Int32, path : String, value : String) -> String {
  at(handle).vm_set_string(path, value)
}

///|
#export_name("vmSetBooleanRive")
pub fn vm_set_boolean(handle : Int32, path : String, value : Bool) -> String {
  at(handle).vm_set_boolean(path, value)
}

///|
#export_name("vmSetColorRive")
pub fn vm_set_color(handle : Int32, path : String, argb : UInt32) -> String {
  at(handle).vm_set_color(path, argb)
}

///|
#export_name("vmSetEnumRive")
pub fn vm_set_enum(handle : Int32, path : String, index : Int32) -> String {
  at(handle).vm_set_enum(path, index)
}

///|
#export_name("vmSetEnumNameRive")
pub fn vm_set_enum_name(handle : Int32, path : String, name : String) -> String {
  at(handle).vm_set_enum_name(path, name)
}

///|
#export_name("vmSetArtboardRive")
pub fn vm_set_artboard(handle : Int32, path : String, index : Int32) -> String {
  at(handle).vm_set_artboard(path, index)
}

///|
#export_name("vmTriggerRive")
pub fn vm_trigger(handle : Int32, path : String) -> String {
  at(handle).vm_trigger(path)
}

///|
#export_name("vmListLengthRive")
pub fn vm_list_length(handle : Int32, path : String) -> String {
  at(handle).vm_list_length(path)
}

///|
#export_name("vmListInsertRive")
pub fn vm_list_insert(
  handle : Int32,
  path : String,
  index : Int32,
  model : String,
  instance : String,
) -> String {
  at(handle).vm_list_insert(path, index, model, instance)
}

///|
#export_name("vmListRemoveRive")
pub fn vm_list_remove(handle : Int32, path : String, index : Int32) -> String {
  at(handle).vm_list_remove(path, index)
}

///|
#export_name("vmListSwapRive")
pub fn vm_list_swap(
  handle : Int32,
  path : String,
  first : Int32,
  second : Int32,
) -> String {
  at(handle).vm_list_swap(path, first, second)
}

///|
#export_name("resetViewModelRive")
pub fn reset_view_model(handle : Int32, name : String, blank : Bool) -> String {
  at(handle).reset_view_model(name, blank)
}

///|
#export_name("componentPropRive")
pub fn component_prop(
  handle : Int32,
  name : String,
  property : Int32,
  path : String,
) -> String {
  at(handle).component_prop(name, property, path)
}

///|
#export_name("semanticNodesRive")
pub fn semantic_nodes(handle : Int32) -> String {
  at(handle).semantic_nodes()
}

///|
#export_name("semanticActionRive")
pub fn semantic_action(handle : Int32, key : String, action : String) -> Bool {
  at(handle).semantic_action(key, action)
}

///|
#export_name("focusNextRive")
pub fn focus_next(handle : Int32) -> Bool {
  at(handle).focus_next()
}

///|
#export_name("focusPreviousRive")
pub fn focus_previous(handle : Int32) -> Bool {
  at(handle).focus_previous()
}

///|
#export_name("clearFocusRive")
pub fn clear_focus(handle : Int32) -> Unit {
  at(handle).clear_focus()
}

///|
#export_name("hasFocusRive")
pub fn has_focus(handle : Int32) -> Bool {
  at(handle).has_focus()
}

///|
#export_name("hasFocusNodesRive")
pub fn has_focus_nodes(handle : Int32) -> Bool {
  at(handle).has_focus_nodes()
}

///|
#export_name("focusTargetRive")
pub fn focus_target(handle : Int32, target : Int32, path : String) -> Bool {
  at(handle).focus_target(target, path)
}

///|
#export_name("focusBoundsRive")
pub fn focus_bounds(handle : Int32) -> String {
  at(handle).focus_bounds()
}

///|
#export_name("keyInputRive")
pub fn key_input(
  handle : Int32,
  key : Int32,
  modifiers : Int32,
  is_down : Bool,
  repeat : Bool,
) -> Bool {
  at(handle).key_input(key, modifiers, is_down, repeat)
}

///|
#export_name("keyInputWithSystemRive")
pub fn key_input_with_system(
  handle : Int32,
  key : Int32,
  modifiers : Int32,
  is_down : Bool,
  repeat : Bool,
  system_modifier : Int32,
) -> Bool {
  at(handle).key_input_with_system(
    key, modifiers, is_down, repeat, system_modifier,
  )
}

///|
#export_name("textInputRive")
pub fn text_input(handle : Int32, text : String) -> Bool {
  at(handle).text_input(text)
}

///|
#export_name("setJoystickRive")
pub fn set_joystick(
  handle : Int32,
  id : Int32,
  x : Double,
  y : Double,
  path : String,
) -> Bool {
  at(handle).set_joystick(id, x, y, path)
}

///|
#export_name("submitGamepadsRive")
pub fn submit_gamepads(handle : Int32, data : Int32) -> Bool {
  at(handle).submit_gamepads(staged_bytes(data))
}

///|
#export_name("reserveRive")
pub fn reserve_rive(len : Int32) -> Int32 {
  let base = reserve(len)
  if base >= 0 {
    stage.len = len
  }
  base
}

///|
#export_name("stagedRive")
pub fn staged_rive() -> Int32 {
  stage.base
}

///|
#export_name("releaseRive")
pub fn release_rive(id : Int32) -> Unit {
  if id > 0 && id < handles.length() && handles[id] is Some(_) {
    handles[id] = None
    free_ids.push(id)
  }
}
