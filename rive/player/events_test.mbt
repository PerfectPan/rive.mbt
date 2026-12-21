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
) -> Unit {
  write_varuint(buf, 1U)
  ev_write_str(buf, 4U, name)
  write_varuint(buf, 7U)
  write_f32(buf, w)
  write_varuint(buf, 8U)
  write_f32(buf, h)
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
  write_varuint(buf, 31U)
  ev_write_str(buf, 55U, "Run")
  write_varuint(buf, 56U)
  write_varuint(buf, 60U)
  write_varuint(buf, 57U)
  write_varuint(buf, 60U)
  write_varuint(buf, 59U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U)
  // Track for Score (slot 2, prop 243)
  write_varuint(buf, 25U)
  write_varuint(buf, 51U)
  write_varuint(buf, 2U)
  write_varuint(buf, 0U)
  write_varuint(buf, 26U)
  write_varuint(buf, 53U)
  write_varuint(buf, 243U)
  write_varuint(buf, 0U)
  write_varuint(buf, 30U)
  write_varuint(buf, 67U)
  write_varuint(buf, 0U)
  write_varuint(buf, 68U)
  write_varuint(buf, 1U)
  write_varuint(buf, 70U)
  write_f32(buf, 10.0)
  write_varuint(buf, 0U)
  write_varuint(buf, 30U)
  write_varuint(buf, 67U)
  write_varuint(buf, 60U)
  write_varuint(buf, 68U)
  write_varuint(buf, 1U)
  write_varuint(buf, 70U)
  write_f32(buf, 90.0)
  write_varuint(buf, 0U)
  // Callback tracks: slot 1 @30, slot 5 @45, slot 6 @60
  for pair in [(1U, 30U), (5U, 45U), (6U, 60U)] {
    write_varuint(buf, 25U)
    write_varuint(buf, 51U)
    write_varuint(buf, pair.0)
    write_varuint(buf, 0U)
    write_varuint(buf, 26U)
    write_varuint(buf, 53U)
    write_varuint(buf, 395U)
    write_varuint(buf, 0U)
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

  // State machine:
  // Input 0: bool "hovered" (0)
  // Input 1: number "moves" (0)
  // Input 2: trigger "go"
  // Input 3: bool "transition_flag" (0)
  write_varuint(buf, 53U)
  ev_write_str(buf, 55U, "SM")
  write_varuint(buf, 0U)
  // Input 0: bool
  write_varuint(buf, 59U)
  ev_write_str(buf, 138U, "hovered")
  write_varuint(buf, 141U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U)
  // Input 1: number
  write_varuint(buf, 56U)
  ev_write_str(buf, 138U, "moves")
  write_varuint(buf, 140U)
  write_f32(buf, 0.0)
  write_varuint(buf, 0U)
  // Input 2: trigger
  write_varuint(buf, 58U)
  ev_write_str(buf, 138U, "go")
  write_varuint(buf, 0U)
  // Input 3: bool
  write_varuint(buf, 59U)
  ev_write_str(buf, 138U, "transition_flag")
  write_varuint(buf, 141U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U)

  // Layer 0
  write_varuint(buf, 57U)
  write_varuint(buf, 0U)
  // State 0: Idle (clip 0)
  write_varuint(buf, 61U)
  write_varuint(buf, 149U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U)
  // Transition 0 -> 1 on trigger "go" (input 2), duration 0, with Transition ListenerBoolChange (flags = (1<<1)|0 = 2) setting input 3 = 1 AND StateMachineFireEvent "LoopA" (atStart)
  write_varuint(buf, 65U)
  write_varuint(buf, 151U)
  write_varuint(buf, 1U)
  write_varuint(buf, 0U)
  write_varuint(buf, 68U)
  write_varuint(buf, 155U)
  write_varuint(buf, 2U)
  write_varuint(buf, 0U)
  // Transition action: ListenerBoolChange with flags = 2 (parent=Transition, occurs=atStart)
  write_varuint(buf, 117U)
  write_varuint(buf, 980U)
  write_varuint(buf, 2U)
  write_varuint(buf, 227U)
  write_varuint(buf, 3U)
  write_varuint(buf, 228U)
  write_varuint(buf, 1U)
  write_varuint(buf, 0U)
  // Transition fire event: LoopA (slot 5) atStart
  write_varuint(buf, 169U)
  write_varuint(buf, 392U)
  write_varuint(buf, 5U)
  write_varuint(buf, 393U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U)
  // State 1: Active (clip 1)
  write_varuint(buf, 61U)
  write_varuint(buf, 149U)
  write_varuint(buf, 1U)
  write_varuint(buf, 0U)
  // State 2: Any
  write_varuint(buf, 62U)
  write_varuint(buf, 0U)
  // State 3: Entry -> State 0
  write_varuint(buf, 63U)
  write_varuint(buf, 0U)
  write_varuint(buf, 65U)
  write_varuint(buf, 151U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U)
  // State 4: Exit
  write_varuint(buf, 64U)
  write_varuint(buf, 0U)

  // Listeners on button (slot 1):
  // enter (0) -> hovered = 1
  write_varuint(buf, 114U)
  write_varuint(buf, 224U)
  write_varuint(buf, 1U)
  write_varuint(buf, 225U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U)
  write_varuint(buf, 117U)
  write_varuint(buf, 227U)
  write_varuint(buf, 0U)
  write_varuint(buf, 228U)
  write_varuint(buf, 1U)
  write_varuint(buf, 0U)
  // exit (1) -> hovered = 0
  write_varuint(buf, 114U)
  write_varuint(buf, 224U)
  write_varuint(buf, 1U)
  write_varuint(buf, 225U)
  write_varuint(buf, 1U)
  write_varuint(buf, 0U)
  write_varuint(buf, 117U)
  write_varuint(buf, 227U)
  write_varuint(buf, 0U)
  write_varuint(buf, 228U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U)
  // move (4) -> moves = 42
  write_varuint(buf, 114U)
  write_varuint(buf, 224U)
  write_varuint(buf, 1U)
  write_varuint(buf, 225U)
  write_varuint(buf, 4U)
  write_varuint(buf, 0U)
  write_varuint(buf, 118U)
  write_varuint(buf, 227U)
  write_varuint(buf, 1U)
  write_varuint(buf, 229U)
  write_f32(buf, 42.0)
  write_varuint(buf, 0U)
  // click (6) -> fire ClickEv (slot 7) + fire trigger "go" (input 2)
  write_varuint(buf, 114U)
  write_varuint(buf, 224U)
  write_varuint(buf, 1U)
  write_varuint(buf, 225U)
  write_varuint(buf, 6U)
  write_varuint(buf, 0U)
  write_varuint(buf, 168U)
  write_varuint(buf, 389U)
  write_varuint(buf, 7U)
  write_varuint(buf, 0U)
  write_varuint(buf, 115U)
  write_varuint(buf, 227U)
  write_varuint(buf, 2U)
  write_varuint(buf, 0U)
  // Intentional event cycle: LoopA (5) -> LoopB (6), LoopB (6) -> LoopA (5)
  write_varuint(buf, 114U)
  write_varuint(buf, 224U)
  write_varuint(buf, 0U)
  write_varuint(buf, 225U)
  write_varuint(buf, 5U)
  write_varuint(buf, 399U)
  write_varuint(buf, 5U)
  write_varuint(buf, 0U)
  write_varuint(buf, 168U)
  write_varuint(buf, 389U)
  write_varuint(buf, 6U)
  write_varuint(buf, 0U)
  write_varuint(buf, 114U)
  write_varuint(buf, 224U)
  write_varuint(buf, 0U)
  write_varuint(buf, 225U)
  write_varuint(buf, 5U)
  write_varuint(buf, 399U)
  write_varuint(buf, 6U)
  write_varuint(buf, 0U)
  write_varuint(buf, 168U)
  write_varuint(buf, 389U)
  write_varuint(buf, 5U)
  write_varuint(buf, 0U)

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
  // NestedStateMachine (95) -> child machine 0
  write_varuint(buf, 95U)
  write_varuint(buf, 5U)
  write_varuint(buf, 1U)
  write_varuint(buf, 198U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U) // slot 2
  // NestedTrigger (122) -> child input 0
  write_varuint(buf, 122U)
  ev_write_str(buf, 4U, "Pulse")
  write_varuint(buf, 5U)
  write_varuint(buf, 2U)
  write_varuint(buf, 237U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U) // slot 3

  // Parent Clip 0: fires NestedTrigger (slot 3, prop 401) at frame 15 (0.25s)
  write_varuint(buf, 31U)
  ev_write_str(buf, 55U, "Drive")
  write_varuint(buf, 56U)
  write_varuint(buf, 60U)
  write_varuint(buf, 57U)
  write_varuint(buf, 60U)
  write_varuint(buf, 59U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U)
  write_varuint(buf, 25U)
  write_varuint(buf, 51U)
  write_varuint(buf, 3U)
  write_varuint(buf, 0U)
  write_varuint(buf, 26U)
  write_varuint(buf, 53U)
  write_varuint(buf, 401U)
  write_varuint(buf, 0U)
  write_varuint(buf, 171U)
  write_varuint(buf, 67U)
  write_varuint(buf, 15U)
  write_varuint(buf, 0U)

  // Board 1: Child
  ev_emit_artboard_named(buf, "Child", 100.0, 100.0)
  emit_rect(buf, 0U, 10.0, 50.0, 20.0, 20.0, 0xff22c55eU, 1U) // slots 1..4
  ev_emit_event(buf, 128U, 0U, "Done") // slot 5
  emit_linear_slide_clip(buf, 1U, 10.0, 10.0, 60U, 0U)
  emit_linear_slide_clip(buf, 1U, 80.0, 80.0, 60U, 0U)
  // Child SM 0: Trigger 0 "Fire", State 0 (Clip 0) -> State 1 (Clip 1, atStart fires Done)
  write_varuint(buf, 53U)
  ev_write_str(buf, 55U, "ChildSM")
  write_varuint(buf, 0U)
  write_varuint(buf, 58U)
  ev_write_str(buf, 138U, "Fire")
  write_varuint(buf, 0U)
  write_varuint(buf, 57U)
  write_varuint(buf, 0U)
  write_varuint(buf, 61U)
  write_varuint(buf, 149U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U)
  write_varuint(buf, 65U)
  write_varuint(buf, 151U)
  write_varuint(buf, 1U)
  write_varuint(buf, 0U)
  write_varuint(buf, 68U)
  write_varuint(buf, 155U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U)
  write_varuint(buf, 61U)
  write_varuint(buf, 149U)
  write_varuint(buf, 1U)
  write_varuint(buf, 0U)
  write_varuint(buf, 169U)
  write_varuint(buf, 392U)
  write_varuint(buf, 5U)
  write_varuint(buf, 393U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U)
  write_varuint(buf, 62U)
  write_varuint(buf, 0U)
  write_varuint(buf, 63U)
  write_varuint(buf, 0U)
  write_varuint(buf, 65U)
  write_varuint(buf, 151U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U)
  write_varuint(buf, 64U)
  write_varuint(buf, 0U)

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
  write_varuint(buf, 53U)
  ev_write_str(buf, 55U, "SM")
  write_varuint(buf, 0U)
  // Input 0: bool "flag" = false
  write_varuint(buf, 59U)
  ev_write_str(buf, 138U, "flag")
  write_varuint(buf, 141U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U)
  // Input 1: trigger "T"
  write_varuint(buf, 58U)
  ev_write_str(buf, 138U, "T")
  write_varuint(buf, 0U)

  // Layer 0: Entry -> 0 --(flag==false, dur=0)--> 1
  write_varuint(buf, 57U)
  write_varuint(buf, 0U)
  write_varuint(buf, 61U)
  write_varuint(buf, 149U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U)
  write_varuint(buf, 65U)
  write_varuint(buf, 151U)
  write_varuint(buf, 1U)
  write_varuint(buf, 0U)
  write_varuint(buf, 71U)
  write_varuint(buf, 155U)
  write_varuint(buf, 0U)
  write_varuint(buf, 156U)
  write_varuint(buf, 1U) // false
  write_varuint(buf, 0U)
  write_varuint(buf, 61U)
  write_varuint(buf, 149U)
  write_varuint(buf, 1U)
  write_varuint(buf, 0U)
  write_varuint(buf, 62U)
  write_varuint(buf, 0U)
  write_varuint(buf, 63U)
  write_varuint(buf, 0U)
  write_varuint(buf, 65U)
  write_varuint(buf, 151U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U)
  write_varuint(buf, 64U)
  write_varuint(buf, 0U)

  // Layers 1 & 2: trigger toggle 0 <-> 1 (dur=0)
  for _ in 0..<2 {
    write_varuint(buf, 57U)
    write_varuint(buf, 0U)
    write_varuint(buf, 61U)
    write_varuint(buf, 149U)
    write_varuint(buf, 0U)
    write_varuint(buf, 0U)
    write_varuint(buf, 65U)
    write_varuint(buf, 151U)
    write_varuint(buf, 1U)
    write_varuint(buf, 0U)
    write_varuint(buf, 68U)
    write_varuint(buf, 155U)
    write_varuint(buf, 1U)
    write_varuint(buf, 0U)
    write_varuint(buf, 61U)
    write_varuint(buf, 149U)
    write_varuint(buf, 1U)
    write_varuint(buf, 0U)
    write_varuint(buf, 65U)
    write_varuint(buf, 151U)
    write_varuint(buf, 0U)
    write_varuint(buf, 0U)
    write_varuint(buf, 68U)
    write_varuint(buf, 155U)
    write_varuint(buf, 1U)
    write_varuint(buf, 0U)
    write_varuint(buf, 62U)
    write_varuint(buf, 0U)
    write_varuint(buf, 63U)
    write_varuint(buf, 0U)
    write_varuint(buf, 65U)
    write_varuint(buf, 151U)
    write_varuint(buf, 0U)
    write_varuint(buf, 0U)
    write_varuint(buf, 64U)
    write_varuint(buf, 0U)
  }

  // Machine 1: valid zero-layer empty state machine declaration
  write_varuint(buf, 53U)
  ev_write_str(buf, 55U, "EmptyLibrarySM")
  write_varuint(buf, 0U)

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
