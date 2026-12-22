///|
fn ev_write_str(buf : Array[Byte], key : UInt32, s : String) -> Unit {
  write_varuint(buf, key)
  write_varuint(buf, s.length().reinterpret_as_uint())
  for i in 0..<s.length() {
    buf.push(s[i].to_int().to_byte())
  }
}

///|
fn ev_emit_artboard_named(
  buf : Array[Byte],
  name : String,
  w : Double,
  h : Double,
  vm? : UInt32,
) -> Unit {
  write_varuint(buf, 1U)
  ev_write_str(buf, 4U, name)
  write_varuint(buf, 7U)
  write_f32(buf, w)
  write_varuint(buf, 8U)
  write_f32(buf, h)
  if vm is Some(id) {
    write_varuint(buf, 583U)
    write_varuint(buf, id)
  }
  write_varuint(buf, 0U)
}

///|
/// A clip of `duration` frames at 60 fps, looping as `loop_mode` says.
fn ev_emit_clip(
  buf : Array[Byte],
  name? : String,
  duration~ : UInt32 = 60U,
  loop_mode~ : UInt32 = 0U,
) -> Unit {
  write_varuint(buf, 31U)
  if name is Some(n) {
    ev_write_str(buf, 55U, n)
  }
  write_varuint(buf, 56U)
  write_varuint(buf, 60U)
  write_varuint(buf, 57U)
  write_varuint(buf, duration)
  write_varuint(buf, 59U)
  write_varuint(buf, loop_mode)
  write_varuint(buf, 0U)
}

///|
fn ev_emit_machine(buf : Array[Byte], name : String) -> Unit {
  write_varuint(buf, 53U)
  ev_write_str(buf, 55U, name)
  write_varuint(buf, 0U)
}

///|
/// A boolean input `name`, which starts false unless `value` is given.
fn ev_emit_input_bool(buf : Array[Byte], name : String, value? : Bool) -> Unit {
  write_varuint(buf, 59U)
  ev_write_str(buf, 138U, name)
  if value is Some(v) {
    write_varuint(buf, 141U)
    write_varuint(buf, if v { 1U } else { 0U })
  }
  write_varuint(buf, 0U)
}

///|
fn ev_emit_input_trigger(buf : Array[Byte], name : String) -> Unit {
  write_varuint(buf, 58U)
  ev_write_str(buf, 138U, name)
  write_varuint(buf, 0U)
}

///|
/// A number keyframe at `frame` holding `value`, interpolated linearly.
fn ev_emit_keyframe(buf : Array[Byte], frame : UInt32, value : Double) -> Unit {
  write_varuint(buf, 30U)
  write_varuint(buf, 67U)
  write_varuint(buf, frame)
  write_varuint(buf, 68U)
  write_varuint(buf, 1U)
  write_varuint(buf, 70U)
  write_f32(buf, value)
  write_varuint(buf, 0U)
}

///|
fn ev_emit_event(
  buf : Array[Byte],
  kind : UInt32,
  parent : UInt32,
  name : String,
  url? : String,
  target? : UInt32,
  asset_id? : UInt32,
) -> Unit {
  write_varuint(buf, kind)
  ev_write_str(buf, 4U, name)
  write_varuint(buf, 5U)
  write_varuint(buf, parent)
  if url is Some(u) {
    ev_write_str(buf, 248U, u)
  }
  if target is Some(t) {
    write_varuint(buf, 249U)
    write_varuint(buf, t)
  }
  if asset_id is Some(a) {
    write_varuint(buf, 408U)
    write_varuint(buf, a)
  }
  write_varuint(buf, 0U)
}

///|
fn ev_emit_custom_num(
  buf : Array[Byte],
  parent : UInt32,
  name : String,
  v : Double,
) -> Unit {
  write_varuint(buf, 127U)
  ev_write_str(buf, 4U, name)
  write_varuint(buf, 5U)
  write_varuint(buf, parent)
  write_varuint(buf, 243U)
  write_f32(buf, v)
  write_varuint(buf, 0U)
}

///|
fn ev_emit_custom_bool(
  buf : Array[Byte],
  parent : UInt32,
  name : String,
  v : Bool,
) -> Unit {
  write_varuint(buf, 129U)
  ev_write_str(buf, 4U, name)
  write_varuint(buf, 5U)
  write_varuint(buf, parent)
  write_varuint(buf, 245U)
  write_varuint(buf, if v { 1U } else { 0U })
  write_varuint(buf, 0U)
}

///|
fn ev_emit_custom_str(
  buf : Array[Byte],
  parent : UInt32,
  name : String,
  v : String,
) -> Unit {
  write_varuint(buf, 130U)
  ev_write_str(buf, 4U, name)
  write_varuint(buf, 5U)
  write_varuint(buf, parent)
  ev_write_str(buf, 246U, v)
  write_varuint(buf, 0U)
}

///|
fn ev_emit_nested_named(
  buf : Array[Byte],
  parent : UInt32,
  name : String,
  artboard_id : UInt32,
  x : Double,
  y : Double,
) -> Unit {
  write_varuint(buf, 92U)
  ev_write_str(buf, 4U, name)
  write_varuint(buf, 5U)
  write_varuint(buf, parent)
  write_varuint(buf, 13U)
  write_f32(buf, x)
  write_varuint(buf, 14U)
  write_f32(buf, y)
  write_varuint(buf, 197U)
  write_varuint(buf, artboard_id)
  write_varuint(buf, 0U)
}

///|
test "general, open_url, audio events and animated custom properties report safely without side effects" {
  // Slot 0: Artboard "Main"
  // Slot 1: General Event "Ping"
  // Slot 2: CustomPropertyNumber "Score" (initial 10.0, animated to 90.0 at frame 60)
  // Slot 3: CustomPropertyBoolean "Flag" (true)
  // Slot 4: CustomPropertyString "Tag" ("ok")
  // Slot 5: OpenUrlEvent "Docs" (url="https://example.invalid", target=2)
  // Slot 6: AudioEvent "Sfx" (asset_id=7)
  let buf : Array[Byte] = []
  riv_header(buf)
  ev_emit_artboard_named(buf, "Main", 200.0, 200.0)
  ev_emit_event(buf, 128U, 0U, "Ping")
  ev_emit_custom_num(buf, 1U, "Score", 10.0)
  ev_emit_custom_bool(buf, 1U, "Flag", true)
  ev_emit_custom_str(buf, 1U, "Tag", "ok")
  ev_emit_event(buf, 131U, 0U, "Docs", url="https://example.invalid", target=2U)
  ev_emit_event(buf, 407U, 0U, "Sfx", asset_id=7U)

  // Clip 0: 60fps, duration 60, oneShot; animates Score 10 -> 90 and fires Ping@30, Docs@45, Sfx@60.
  ev_emit_clip(buf, name="Run")
  // Track for Score (slot 2, prop 243)
  ev_record(buf, 25U, [(51U, 2U)])
  ev_record(buf, 26U, [(53U, 243U)])
  ev_emit_keyframe(buf, 0U, 10.0)
  ev_emit_keyframe(buf, 60U, 90.0)
  // Callback tracks: slot 1 @30, slot 5 @45, slot 6 @60
  for pair in [(1U, 30U), (5U, 45U), (6U, 60U)] {
    write_varuint(buf, 25U)
    write_varuint(buf, 51U)
    write_varuint(buf, pair.0)
    write_varuint(buf, 0U)
    ev_record(buf, 26U, [(53U, 395U)])
    write_varuint(buf, 171U)
    write_varuint(buf, 67U)
    write_varuint(buf, pair.1)
    write_varuint(buf, 0U)
  }

  let movie = @player.load(Bytes::from_array(buf))
  assert_eq(movie.info.boards[0].warnings.length(), 0)
  assert_eq(movie.info.boards[0].events.length(), 3)

  let p = movie.play(clip=0)
  assert_eq(p.events().length(), 0)
  // Advance to 0.55s: crosses Ping@0.50s (delay 0.05s); repeated picture() never duplicates.
  p.advance(0.55)
  ignore(p.picture())
  ignore(p.picture())
  let batch1 = p.take_events()
  assert_eq(batch1.length(), 1)
  assert_eq(batch1[0].name, "Ping")
  assert_eq(batch1[0].kind, "general")
  assert_eq(batch1[0].artboard, "Main")
  assert_eq(batch1[0].source_path, "")
  assert_true((batch1[0].delay - 0.05).abs() < 1.0e-5)
  assert_eq(batch1[0].properties.length(), 3)
  assert_eq(batch1[0].properties[0].name, "Score")
  assert_eq(batch1[0].properties[1].boolean, true)
  assert_eq(batch1[0].properties[2].text, "ok")
  // take_events drained the queue.
  assert_eq(p.events().length(), 0)

  // Advance another 0.45s -> 1.0s: crosses Docs@0.75s and Sfx@1.0s in order.
  p.advance(0.45)
  let batch2 = p.take_events()
  assert_eq(batch2.length(), 2)
  assert_eq(batch2[0].name, "Docs")
  assert_eq(batch2[0].kind, "open_url")
  assert_eq(batch2[0].url, "https://example.invalid")
  assert_eq(batch2[0].target, 2)
  assert_eq(batch2[1].name, "Sfx")
  assert_eq(batch2[1].kind, "audio")
  assert_eq(batch2[1].asset_id, 7)

  // Seeking back and forth across event frames must never replay events.
  p.seek(0.2)
  assert_eq(p.events().length(), 0)
  p.seek(0.9)
  assert_eq(p.events().length(), 0)
}

///|
test "pointer enter/exit/move/down/up/click, transition actions and event cycle guard stay bounded" {
  // Slot 0: Artboard "UI" (200x200)
  // Slot 1..4: Button rect at (100, 100), size 80x80
  // Slot 5: Event "LoopA"
  // Slot 6: Event "LoopB"
  // Slot 7: Event "ClickEv"
  let buf : Array[Byte] = []
  riv_header(buf)
  ev_emit_artboard_named(buf, "UI", 200.0, 200.0)
  emit_rect(buf, 0U, 100.0, 100.0, 80.0, 80.0, 0xff2563ebU, 1U)
  ev_emit_event(buf, 128U, 0U, "LoopA")
  ev_emit_event(buf, 128U, 0U, "LoopB")
  ev_emit_event(buf, 128U, 0U, "ClickEv")

  // Clip 0: Idle (60 frames)
  emit_linear_slide_clip(buf, 1U, 100.0, 100.0, 60U, 0U)
  // Clip 1: Active (60 frames)
  emit_linear_slide_clip(buf, 1U, 140.0, 140.0, 60U, 0U)

  // Inputs, in the order the machine numbers them.
  ev_emit_machine(buf, "SM")
  ev_emit_input_bool(buf, "hovered", value=false)
  write_varuint(buf, 56U)
  ev_write_str(buf, 138U, "moves")
  write_varuint(buf, 140U)
  write_f32(buf, 0.0)
  write_varuint(buf, 0U)
  ev_emit_input_trigger(buf, "go")
  ev_emit_input_bool(buf, "transition_flag", value=false)

  // Layer 0
  ev_record(buf, 57U, [])
  // State 0: Idle (clip 0)
  ev_record(buf, 61U, [(149U, 0U)])
  // Transition 0 -> 1 on trigger "go" (input 2), duration 0, with Transition ListenerBoolChange (flags = (1<<1)|0 = 2) setting input 3 = 1 AND StateMachineFireEvent "LoopA" (atStart)
  ev_record(buf, 65U, [(151U, 1U)])
  ev_record(buf, 68U, [(155U, 2U)])
  // Transition action: ListenerBoolChange with flags = 2 (parent=Transition, occurs=atStart)
  ev_record(buf, 117U, [(980U, 2U), (227U, 3U), (228U, 1U)])
  // Transition fire event: LoopA (slot 5) atStart
  ev_record(buf, 169U, [(392U, 5U), (393U, 0U)])
  // State 1: Active (clip 1)
  ev_record(buf, 61U, [(149U, 1U)])
  // State 2: Any
  ev_record(buf, 62U, [])
  // State 3: Entry -> State 0
  ev_record(buf, 63U, [])
  ev_record(buf, 65U, [(151U, 0U)])
  // State 4: Exit
  ev_record(buf, 64U, [])

  // Listeners on button (slot 1):
  // enter (0) -> hovered = 1
  ev_record(buf, 114U, [(224U, 1U), (225U, 0U)])
  ev_record(buf, 117U, [(227U, 0U), (228U, 1U)])
  // exit (1) -> hovered = 0
  ev_record(buf, 114U, [(224U, 1U), (225U, 1U)])
  ev_record(buf, 117U, [(227U, 0U), (228U, 0U)])
  // move (4) -> moves = 42
  ev_record(buf, 114U, [(224U, 1U), (225U, 4U)])
  write_varuint(buf, 118U)
  write_varuint(buf, 227U)
  write_varuint(buf, 1U)
  write_varuint(buf, 229U)
  write_f32(buf, 42.0)
  write_varuint(buf, 0U)
  // click (6) -> fire ClickEv (slot 7) + fire trigger "go" (input 2)
  ev_record(buf, 114U, [(224U, 1U), (225U, 6U)])
  ev_record(buf, 168U, [(389U, 7U)])
  ev_record(buf, 115U, [(227U, 2U)])
  // Intentional event cycle: LoopA (5) -> LoopB (6), LoopB (6) -> LoopA (5)
  ev_record(buf, 114U, [(224U, 0U), (225U, 5U), (399U, 5U)])
  ev_record(buf, 168U, [(389U, 6U)])
  ev_record(buf, 114U, [(224U, 0U), (225U, 5U), (399U, 6U)])
  ev_record(buf, 168U, [(389U, 5U)])

  let movie = @player.load(Bytes::from_array(buf))
  assert_eq(movie.info.boards[0].warnings.length(), 0)
  let p = movie.play(machine=0)
  assert_eq(p.picture().inputs[0], 0.0)
  assert_eq(p.picture().inputs[1], 0.0)

  // Move outside -> no hover
  ignore(p.pointer_move(10.0, 10.0))
  assert_eq(p.picture().inputs[0], 0.0)
  // Move inside -> enter + move fire
  assert_true(p.pointer_move(100.0, 100.0))
  assert_eq(p.picture().inputs[0], 1.0)
  assert_eq(p.picture().inputs[1], 42.0)
  // Exit artboard -> exit fires
  assert_true(p.pointer_exit(100.0, 100.0))
  assert_eq(p.picture().inputs[0], 0.0)

  // Click button: fires ClickEv + trigger "go" -> transition runs ListenerBoolChange (input 3 = 1)
  // AND fires LoopA which cycles with LoopB but terminates cleanly within bounded iterations/queue!
  ignore(p.pointer_down(100.0, 100.0))
  assert_true(p.pointer_up(100.0, 100.0))
  assert_eq(p.picture().inputs[3], 1.0)
  assert_eq(p.picture().clips[0], 1)
  let evs = p.take_events()
  assert_true(evs.length() >= 3 && evs.length() <= 256)
  assert_eq(evs[0].name, "ClickEv")
  assert_eq(evs[1].name, "LoopA")
  assert_eq(evs[2].name, "LoopB")

  // NaN pointer coords stay safe no-ops.
  assert_true(!p.pointer_down(0.0 / 0.0, 100.0))
}

///|
test "NestedTrigger 122 fires from parent timeline callback and parent listener" {
  // Board 0 ("Host"): nests Board 1 ("Child") at slot 1 ("Sub"), NestedStateMachine at slot 2,
  // NestedTrigger at slot 3 (input_id=0), plus parent timeline firing slot 3 at frame 15 (0.25s).
  // Board 1 ("Child"): rect at slot 1, Clip 0 (x=10), Clip 1 (x=80), SM with trigger 0 switching 0 -> 1 and firing "Done" atStart.
  let buf : Array[Byte] = []
  riv_header(buf)
  // Board 0: Host
  ev_emit_artboard_named(buf, "Host", 200.0, 100.0)
  ev_emit_nested_named(buf, 0U, "Sub", 1U, 0.0, 0.0) // slot 1
  emit_nested_sm(buf, 1U, 0U) // slot 2: the child machine 0
  // NestedTrigger (122) -> child input 0
  write_varuint(buf, 122U)
  ev_write_str(buf, 4U, "Pulse")
  write_varuint(buf, 5U)
  write_varuint(buf, 2U)
  write_varuint(buf, 237U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U) // slot 3

  // Parent Clip 0: fires NestedTrigger (slot 3, prop 401) at frame 15 (0.25s)
  ev_emit_clip(buf, name="Drive")
  ev_record(buf, 25U, [(51U, 3U)])
  ev_record(buf, 26U, [(53U, 401U)])
  ev_record(buf, 171U, [(67U, 15U)])

  // Board 1: Child
  ev_emit_artboard_named(buf, "Child", 100.0, 100.0)
  emit_rect(buf, 0U, 10.0, 50.0, 20.0, 20.0, 0xff22c55eU, 1U) // slots 1..4
  ev_emit_event(buf, 128U, 0U, "Done") // slot 5
  emit_linear_slide_clip(buf, 1U, 10.0, 10.0, 60U, 0U)
  emit_linear_slide_clip(buf, 1U, 80.0, 80.0, 60U, 0U)
  // Child SM 0: Trigger 0 "Fire", State 0 (Clip 0) -> State 1 (Clip 1, atStart fires Done)
  ev_emit_machine(buf, "ChildSM")
  ev_emit_input_trigger(buf, "Fire")
  ev_record(buf, 57U, [])
  ev_record(buf, 61U, [(149U, 0U)])
  ev_record(buf, 65U, [(151U, 1U)])
  ev_record(buf, 68U, [(155U, 0U)])
  ev_record(buf, 61U, [(149U, 1U)])
  ev_record(buf, 169U, [(392U, 5U), (393U, 0U)])
  ev_record(buf, 62U, [])
  ev_record(buf, 63U, [])
  ev_record(buf, 65U, [(151U, 0U)])
  ev_record(buf, 64U, [])

  let movie = @player.load(Bytes::from_array(buf))
  assert_eq(movie.info.boards[0].warnings.length(), 0)
  let p = movie.play(board=0, clip=0)
  assert_eq(p.picture().draws[0].transform.x, 10.0)
  assert_eq(p.events().length(), 0)

  // Before frame 15: still at x=10
  p.advance(0.2)
  assert_eq(p.picture().draws[0].transform.x, 10.0)
  assert_eq(p.events().length(), 0)

  // Crossing frame 15 (0.25s): parent timeline fires NestedTrigger -> child transitions to x=80 and emits "Done"!
  p.advance(0.1)
  assert_eq(p.picture().draws[0].transform.x, 80.0)
  let evs = p.take_events()
  assert_eq(evs.length(), 1)
  assert_eq(evs[0].name, "Done")
  assert_eq(evs[0].artboard, "Child")
  assert_eq(evs[0].source_path, "Sub")
}

///|
test "chained instant transitions settle in one step, triggers do not rebounce, and zero-layer machines load safely" {
  // Layer 0: Entry -> State 0 (Clip 0, x=10) --(bool flag==0, dur=0)--> State 1 (Clip 1, x=80)
  //          Must settle directly to State 1 (x=80) on the very first step without lagging a tick!
  // Layer 1: Entry -> State 0 (Clip 0) --(trigger T, dur=0)--> State 1 (Clip 1) --(trigger T, dur=0)--> State 0
  //          One pulse of T must land on State 1 (never bounce back to State 0 in the same tick).
  // Layer 2: Same trigger T on a second layer must ALSO see T on the same tick!
  // Machine 1: Valid zero-layer Library state machine declaration (no fake layers/clips).
  let buf : Array[Byte] = []
  riv_header(buf)
  ev_emit_artboard_named(buf, "Chain", 100.0, 100.0)
  emit_rect(buf, 0U, 10.0, 50.0, 20.0, 20.0, 0xff2563ebU, 1U)
  emit_linear_slide_clip(buf, 1U, 10.0, 10.0, 60U, 0U) // Clip 0
  emit_linear_slide_clip(buf, 1U, 80.0, 80.0, 60U, 0U) // Clip 1

  // Machine 0
  ev_emit_machine(buf, "SM")
  // Input 0: bool "flag" = false
  ev_emit_input_bool(buf, "flag", value=false)
  // Input 1: trigger "T"
  ev_emit_input_trigger(buf, "T")

  // Layer 0: Entry -> 0 --(flag==false, dur=0)--> 1
  ev_record(buf, 57U, [])
  ev_record(buf, 61U, [(149U, 0U)])
  ev_record(buf, 65U, [(151U, 1U)])
  ev_record(buf, 71U, [(155U, 0U), (156U, 1U)]) // flag == false
  ev_record(buf, 61U, [(149U, 1U)])
  ev_record(buf, 62U, [])
  ev_record(buf, 63U, [])
  ev_record(buf, 65U, [(151U, 0U)])
  ev_record(buf, 64U, [])

  // Layers 1 & 2: trigger toggle 0 <-> 1 (dur=0)
  for _ in 0..<2 {
    ev_record(buf, 57U, [])
    ev_record(buf, 61U, [(149U, 0U)])
    ev_record(buf, 65U, [(151U, 1U)])
    ev_record(buf, 68U, [(155U, 1U)])
    ev_record(buf, 61U, [(149U, 1U)])
    ev_record(buf, 65U, [(151U, 0U)])
    ev_record(buf, 68U, [(155U, 1U)])
    ev_record(buf, 62U, [])
    ev_record(buf, 63U, [])
    ev_record(buf, 65U, [(151U, 0U)])
    ev_record(buf, 64U, [])
  }

  // Machine 1: valid zero-layer empty state machine declaration
  ev_emit_machine(buf, "EmptyLibrarySM")

  let movie = @player.load(Bytes::from_array(buf))
  assert_eq(movie.info.boards[0].machines[0].unsupported, "")
  assert_eq(movie.info.boards[0].machines[1].unsupported, "")
  assert_eq(movie.info.boards[0].machines[1].layers, 0)

  // Zero-layer machine plays cleanly with no fake clips/layers.
  let empty_p = movie.play(machine=1)
  assert_eq(empty_p.picture().clips.length(), 0)
  empty_p.advance(0.1)
  assert_eq(empty_p.picture().clips.length(), 0)

  // Machine 0: Layer 0 must settle Entry -> 0 -> 1 immediately on play()!
  let p = movie.play(machine=0)
  assert_eq(p.picture().clips, [1, 0, 0])

  // Firing trigger T once toggles BOTH Layer 1 and Layer 2 to 1 without bouncing back to 0!
  p.input(1, 1.0)
  assert_eq(p.picture().clips, [1, 1, 1])

  // Firing trigger T again toggles BOTH Layer 1 and Layer 2 back to 0!
  p.input(1, 1.0)
  assert_eq(p.picture().clips, [1, 0, 0])
}
