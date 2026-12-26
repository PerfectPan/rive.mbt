///|
fn write_varuint(buf : Array[Byte], value : UInt32) -> Unit {
  let mut v = value
  while true {
    let chunk = (v & 127U).to_byte()
    v = v >> 7
    if v != 0U {
      buf.push(chunk | b'\x80')
    } else {
      buf.push(chunk)
      break
    }
  }
}

///|
fn write_f32(buf : Array[Byte], value : Double) -> Unit {
  let bits = Float::from_double(value).reinterpret_as_uint()
  buf.push((bits & 255U).to_byte())
  buf.push(((bits >> 8) & 255U).to_byte())
  buf.push(((bits >> 16) & 255U).to_byte())
  buf.push(((bits >> 24) & 255U).to_byte())
}

///|
fn write_u32(buf : Array[Byte], value : UInt32) -> Unit {
  buf.push((value & 255U).to_byte())
  buf.push(((value >> 8) & 255U).to_byte())
  buf.push(((value >> 16) & 255U).to_byte())
  buf.push(((value >> 24) & 255U).to_byte())
}

///|
/// A varuint property: `key` followed by `value`.
fn ev_varuint(buf : Array[Byte], key : UInt32, value : UInt32) -> Unit {
  write_varuint(buf, key)
  write_varuint(buf, value)
}

///|
/// An f32 property: `key` followed by its little-endian bits.
fn ev_f32(buf : Array[Byte], key : UInt32, value : Double) -> Unit {
  write_varuint(buf, key)
  write_f32(buf, value)
}

///|
/// A u32 property: `key` followed by its little-endian bits.
fn ev_u32(buf : Array[Byte], key : UInt32, value : UInt32) -> Unit {
  write_varuint(buf, key)
  write_u32(buf, value)
}

///|
/// One authored property value on the wire.
enum EvField {
  EvUint(UInt32)
  EvF32(Double)
  EvColor(UInt32)
  EvText(String)
}

///|
/// A record of `kind` with typed `fields`, ended by key 0.
fn ev_emit(
  buf : Array[Byte],
  kind : UInt32,
  fields : Array[(UInt32, EvField)],
) -> Unit {
  write_varuint(buf, kind)
  for pair in fields {
    let key = pair.0
    match pair.1 {
      EvUint(v) => ev_varuint(buf, key, v)
      EvF32(v) => ev_f32(buf, key, v)
      EvColor(v) => ev_u32(buf, key, v)
      EvText(v) => ev_write_str(buf, key, v)
    }
  }
  write_varuint(buf, 0U)
}

///|
/// Any, Entry -> State 0 and Exit, closing the active machine layer.
fn ev_close_layer(buf : Array[Byte]) -> Unit {
  ev_record(buf, 62U, [])
  ev_record(buf, 63U, [])
  ev_record(buf, 65U, [(151U, 0U)])
  ev_record(buf, 64U, [])
}

///|
/// The message of the error raised by `run`, or `""` if it returns normally.
fn ev_error(run : () -> Unit raise) -> String {
  try {
    run()
    ""
  } catch {
    e => e.to_string()
  }
}

///|
fn riv_header(buf : Array[Byte]) -> Unit {
  for b in [b'R', b'I', b'V', b'E', b'\x07', b'\x00', b'\x00', b'\x00'] {
    buf.push(b)
  }
  write_varuint(buf, 23U)
  write_varuint(buf, 0U)
}

///|
/// A fresh Rive 7 file buffer with its header written.
fn riv_buf() -> Array[Byte] {
  let buf : Array[Byte] = []
  riv_header(buf)
  buf
}

///|
/// A record of `kind` with varuint `props`, ended by the key 0 like every record.
fn ev_record(
  buf : Array[Byte],
  kind : UInt32,
  props : Array[(UInt32, UInt32)],
) -> Unit {
  write_varuint(buf, kind)
  for (key, value) in props {
    write_varuint(buf, key)
    write_varuint(buf, value)
  }
  write_varuint(buf, 0U)
}

///|
fn emit_artboard(buf : Array[Byte], w : Double, h : Double) -> Unit {
  ev_emit(buf, 1U, [(7U, EvF32(w)), (8U, EvF32(h))])
}

///|
fn emit_rect(
  buf : Array[Byte],
  parent : UInt32,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  color : UInt32,
  shape_id : UInt32,
) -> Unit {
  // Shape (3)
  ev_emit(buf, 3U, [(5U, EvUint(parent)), (13U, EvF32(x)), (14U, EvF32(y))])
  // Rectangle (7)
  ev_emit(buf, 7U, [(5U, EvUint(shape_id)), (20U, EvF32(w)), (21U, EvF32(h))])
  // Fill (20)
  ev_emit(buf, 20U, [(5U, EvUint(shape_id))])
  // SolidColor (18)
  ev_emit(buf, 18U, [(5U, EvUint(shape_id + 2U)), (37U, EvColor(color))])
}

///|
fn emit_nested(
  buf : Array[Byte],
  parent : UInt32,
  artboard_id : UInt32,
  x : Double,
  y : Double,
  speed~ : Double = 1.0,
  quantize~ : Double = -1.0,
  paused~ : Bool = false,
) -> Unit {
  write_varuint(buf, 92U)
  ev_varuint(buf, 5U, parent)
  ev_f32(buf, 13U, x)
  ev_f32(buf, 14U, y)
  ev_varuint(buf, 197U, artboard_id)
  if speed != 1.0 {
    ev_f32(buf, 907U, speed)
  }
  if quantize >= 0.0 {
    ev_f32(buf, 908U, quantize)
  }
  if paused {
    ev_varuint(buf, 895U, 1U)
  }
  write_varuint(buf, 0U)
}

///|
fn emit_nested_simple(
  buf : Array[Byte],
  parent : UInt32,
  anim_id : UInt32,
  playing : Bool,
  speed : Double,
) -> Unit {
  write_varuint(buf, 96U)
  ev_varuint(buf, 5U, parent)
  ev_varuint(buf, 198U, anim_id)
  if playing {
    ev_varuint(buf, 201U, 1U)
  }
  if speed != 1.0 {
    ev_f32(buf, 199U, speed)
  }
  write_varuint(buf, 0U)
}

///|
fn emit_nested_sm(buf : Array[Byte], parent : UInt32, anim_id : UInt32) -> Unit {
  ev_record(buf, 95U, [(5U, parent), (198U, anim_id)])
}

///|
fn emit_linear_slide_clip(
  buf : Array[Byte],
  target_id : UInt32,
  from_x : Double,
  to_x : Double,
  duration : UInt32,
  loop_mode : UInt32,
) -> Unit {
  ev_emit_clip(buf, duration~, loop_mode~)
  ev_record(buf, 25U, [(51U, target_id)])
  ev_record(buf, 26U, [(53U, 13U)])
  ev_emit_keyframe(buf, 0U, from_x)
  ev_emit_keyframe(buf, duration, to_x)
}

///|
fn chain_file(count : Int32, reverse : Bool) -> Bytes {
  let buf = riv_buf()
  for i in 0..<count {
    emit_artboard(buf, 100.0, 100.0)
    if reverse {
      if i > 0 {
        emit_nested(buf, 0U, (i - 1).reinterpret_as_uint(), 0.0, 0.0)
      } else {
        emit_rect(buf, 0U, 20.0, 20.0, 10.0, 10.0, 0xffff0000U, 1U)
      }
    } else if i + 1 < count {
      emit_nested(buf, 0U, (i + 1).reinterpret_as_uint(), 0.0, 0.0)
    } else {
      emit_rect(buf, 0U, 20.0, 20.0, 10.0, 10.0, 0xffff0000U, 1U)
    }
  }
  Bytes::from_array(buf)
}

///|
test "nesting depth limit holds for both top-down and bottom-up artboard orders" {
  // 17 boards = depth 16 (legal maximum) in bottom-up order.
  let ok = @player.load(chain_file(17, true))
  let p = ok.play(board=16)
  assert_eq(p.picture().draws.length(), 1)
  assert_eq(p.picture().draws[0].id, -1)

  // 20 boards = depth 19 must be rejected in BOTH top-down and bottom-up order.
  let top_down_err = ev_error(() => ignore(@player.load(chain_file(20, false))))
  assert_true(top_down_err.contains("depth"))
  let bottom_up_err = ev_error(() => ignore(@player.load(chain_file(20, true))))
  assert_true(bottom_up_err.contains("depth"))
}

///|
test "cyclic and missing references are isolated while excessive expansion fails" {
  // Self cycle: board 0 -> board 0 (kept loadable, cyclic edge pruned with warning)
  let self_cycle = riv_buf()
  emit_artboard(self_cycle, 100.0, 100.0)
  emit_rect(self_cycle, 0U, 10.0, 10.0, 20.0, 20.0, 0xffff0000U, 1U)
  emit_nested(self_cycle, 0U, 0U, 0.0, 0.0)
  let self_movie = @player.load(Bytes::from_array(self_cycle))
  assert_true(
    self_movie.info.boards[0].warnings.contains("NestedArtboardCycle"),
  )
  assert_eq(self_movie.play(board=0).picture().draws.length(), 1)

  // Mutual cycle: board 0 -> board 1 -> board 0 (both edges pruned; own shapes survive)
  let mutual = riv_buf()
  emit_artboard(mutual, 100.0, 100.0)
  emit_nested(mutual, 0U, 1U, 0.0, 0.0)
  emit_artboard(mutual, 100.0, 100.0)
  emit_rect(mutual, 0U, 15.0, 15.0, 20.0, 20.0, 0xff00ff00U, 1U)
  emit_nested(mutual, 0U, 0U, 0.0, 0.0)
  let mutual_movie = @player.load(Bytes::from_array(mutual))
  assert_true(
    mutual_movie.info.boards[0].warnings.contains("NestedArtboardCycle"),
  )
  assert_true(
    mutual_movie.info.boards[1].warnings.contains("NestedArtboardCycle"),
  )
  assert_eq(mutual_movie.play(board=0).picture().draws.length(), 0)
  assert_eq(mutual_movie.play(board=1).picture().draws.length(), 1)

  // Non-cyclic incoming edge into a self-looping board: board 0 -> board 1 -> board 1
  // Edge 0 -> 1 is preserved so board 0 renders board 1's shape; 1 -> 1 is pruned.
  let incoming = riv_buf()
  emit_artboard(incoming, 100.0, 100.0)
  emit_nested(incoming, 0U, 1U, 10.0, 20.0)
  emit_artboard(incoming, 50.0, 50.0)
  emit_rect(incoming, 0U, 5.0, 5.0, 10.0, 10.0, 0xff0000ffU, 1U)
  emit_nested(incoming, 0U, 1U, 0.0, 0.0)
  let incoming_movie = @player.load(Bytes::from_array(incoming))
  assert_true(
    !incoming_movie.info.boards[0].warnings.contains("NestedArtboardCycle"),
  )
  assert_true(
    incoming_movie.info.boards[1].warnings.contains("NestedArtboardCycle"),
  )
  let p0_draws = incoming_movie.play(board=0).picture().draws
  assert_eq(p0_draws.length(), 1)
  assert_eq(p0_draws[0].transform.x, 15.0)
  assert_eq(p0_draws[0].transform.y, 25.0)
  assert_eq(incoming_movie.play(board=1).picture().draws.length(), 1)

  // Explicit out-of-range artboardId (197=5 on a 2-board file) is isolated as
  // an empty placeholder with "NestedArtboardMissing", preserving host draws
  // and sibling valid nested artboards without mapping to board 0 or expanding.
  let oob = riv_buf()
  emit_artboard(oob, 100.0, 100.0)
  emit_rect(oob, 0U, 20.0, 20.0, 10.0, 10.0, 0xffff0000U, 1U)
  emit_nested(oob, 0U, 5U, 0.0, 0.0)
  emit_nested(oob, 0U, 1U, 40.0, 40.0)
  emit_artboard(oob, 40.0, 40.0)
  emit_rect(oob, 0U, 10.0, 10.0, 8.0, 8.0, 0xff0000ffU, 1U)
  let oob_movie = @player.load(Bytes::from_array(oob))
  assert_true(
    oob_movie.info.boards[0].warnings.contains("NestedArtboardMissing"),
  )
  let oob_pic = oob_movie.play(board=0).picture()
  // Exactly 2 draws: board 0's own rect (id=1) + valid child board 1's rect (id=-1).
  // Invalid 197=5 must not map to board 0 or emit extra draws.
  assert_eq(oob_pic.draws.length(), 2)
  assert_eq(oob_pic.draws.filter(d => d.id >= 0).length(), 1)
  assert_eq(oob_pic.draws.filter(d => d.id == -1).length(), 1)

  // Exponential DAG: 9 layers where each board references the next twice = 1022 instances > 256.
  let dag = riv_buf()
  for i in 0..<10 {
    emit_artboard(dag, 50.0, 50.0)
    if i < 9 {
      let next = (i + 1).reinterpret_as_uint()
      emit_nested(dag, 0U, next, 0.0, 0.0)
      emit_nested(dag, 0U, next, 10.0, 0.0)
    } else {
      emit_rect(dag, 0U, 5.0, 5.0, 4.0, 4.0, 0xff00ff00U, 1U)
    }
  }
  let dag_err = ev_error(() => ignore(@player.load(Bytes::from_array(dag))))
  assert_true(dag_err.contains("instance limit"))
}

///|
test "quantized seek preserves remainder for subsequent advance and picture stays read-only" {
  // Board 0 (static parent) nests Board 1 at quantize = 10 Hz (0.1s step) with a 1s linear slide 0 -> 100.
  let buf = riv_buf()
  emit_artboard(buf, 200.0, 100.0)
  emit_nested(buf, 0U, 1U, 0.0, 0.0, quantize=10.0)
  emit_nested_simple(buf, 1U, 0U, true, 1.0)
  // Board 1 (child): rect at x=0 animated 0 -> 100 over 60 frames (1s)
  emit_artboard(buf, 200.0, 100.0)
  emit_rect(buf, 0U, 0.0, 50.0, 10.0, 10.0, 0xff112233U, 1U)
  emit_linear_slide_clip(buf, 1U, 0.0, 100.0, 60U, 0U)

  let movie = @player.load(Bytes::from_array(buf))
  assert_true(movie.info.boards[0].nested_playing)
  let p = movie.play(board=0)

  // Seek to 0.15s at 10 Hz -> quantized position 0.10s (x=10) with 0.05s remainder preserved.
  p.seek(0.15)
  let at_seek = p.picture()
  assert_true((at_seek.draws[0].transform.x - 10.0).abs() < 0.01)
  assert_eq(p.picture().draws[0].transform.x, at_seek.draws[0].transform.x)

  // Advancing 0.06s adds to the 0.05s remainder -> 0.11s > 0.10s -> steps to 0.20s (x=20).
  p.advance(0.06)
  let after_adv = p.picture()
  assert_true((after_adv.draws[0].transform.x - 20.0).abs() < 0.01)

  p.seek(0.15)
  assert_true((p.picture().draws[0].transform.x - 10.0).abs() < 0.01)

  // Why: exactly one period stays pending until elapsed time exceeds it.
  p.seek(0.1)
  assert_eq(p.picture().draws[0].transform.x, 0.0)
  p.advance(0.001)
  assert_true((p.picture().draws[0].transform.x - 10.0).abs() < 0.01)
}

///|
test "two instances of the same child keep isolated clocks and invalid nested refs warn" {
  // Board 0 mounts Board 1 twice: slot 1 at speed 2.0, slot 3 paused.
  // Also mounts an invalid NestedAnimation (id 9) and invalid NestedStateMachine (id 4).
  let buf = riv_buf()
  emit_artboard(buf, 300.0, 100.0)
  emit_nested(buf, 0U, 1U, 0.0, 0.0, speed=2.0) // id 1
  emit_nested_simple(buf, 1U, 0U, true, 1.0) // id 2
  emit_nested(buf, 0U, 1U, 0.0, 50.0, paused=true) // id 3 (paused)
  emit_nested_simple(buf, 3U, 0U, true, 1.0) // id 4
  emit_nested_simple(buf, 3U, 9U, true, 1.0) // id 5 (invalid clip ref -> warning)
  emit_nested_sm(buf, 3U, 4U) // id 6 (invalid state machine ref -> warning)
  // Board 1: rect x=0 -> 100 in 1s
  emit_artboard(buf, 300.0, 50.0)
  emit_rect(buf, 0U, 0.0, 20.0, 10.0, 10.0, 0xff22aa44U, 1U)
  emit_linear_slide_clip(buf, 1U, 0.0, 100.0, 60U, 0U)

  let movie = @player.load(Bytes::from_array(buf))
  assert_true(movie.info.boards[0].warnings.contains("NestedAnimation"))
  assert_true(movie.info.boards[0].warnings.contains("NestedStateMachine"))

  let p = movie.play(board=0)
  p.advance(0.25)
  let pic = p.picture()
  assert_eq(pic.draws.length(), 2)
  // Draw order is reverse component ID: id 3 (paused, y=50, x=0) then id 1 (speed 2x, 0.25*2=0.5s -> x=50).
  assert_true((pic.draws[0].transform.x - 0.0).abs() < 0.01)
  assert_true((pic.draws[1].transform.x - 50.0).abs() < 0.01)
  assert_eq(pic.draws[0].id, -1)
  assert_eq(pic.draws[1].id, -1)
}
