// Wasm-GC interface. Handles are indices into a table owned by this module,
// bytes cross the exported linear memory and strings are JavaScript strings.
// The host writes a file at the offset `reserveRive` returns before calling
// `loadRive`, and copies asset bytes out before their next call.

///|
type HostHandle = Int32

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
fn resolve_handle(id : HostHandle) -> Handle {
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
#export_name("assetBytesRive")
pub fn asset_bytes(handle : Int32, index : Int32) -> Int32 {
  stage_out(resolve_handle(handle).asset_bytes(index))
}

///|
#export_name("fontBytesRive")
pub fn font_bytes(handle : Int32, index : Int32) -> Int32 {
  stage_out(resolve_handle(handle).font_bytes(index))
}

///|
#export_name("submitGamepadsRive")
pub fn submit_gamepads(handle : Int32, data : Int32) -> Bool {
  resolve_handle(handle).submit_gamepads(staged_bytes(data))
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
