///|
fn sem_emit_semantic_data(
  buf : Array[Byte],
  parent : UInt32,
  role : UInt32,
  label : String,
  state_flags? : UInt32,
) -> Unit {
  write_varuint(buf, 668U)
  write_varuint(buf, 5U)
  write_varuint(buf, parent)
  if role != 0U {
    write_varuint(buf, 982U)
    write_varuint(buf, role)
  }
  if label != "" {
    ev_write_str(buf, 983U, label)
  }
  if state_flags is Some(sf) {
    write_varuint(buf, 988U)
    write_varuint(buf, sf)
  }
  write_varuint(buf, 0U)
}

///|
fn sem_emit_semantic_listener(
  buf : Array[Byte],
  target : UInt32,
  action_types : Array[UInt32],
) -> Unit {
  write_varuint(buf, 654U)
  write_varuint(buf, 224U)
  write_varuint(buf, target)
  write_varuint(buf, 0U)
  write_varuint(buf, 669U)
  write_varuint(buf, 965U)
  write_varuint(buf, 16U)
  write_varuint(buf, 0U)
  for at in action_types {
    write_varuint(buf, 670U)
    if at != 0U {
      write_varuint(buf, 1010U)
      write_varuint(buf, at)
    }
    write_varuint(buf, 0U)
  }
}

///|
fn sem_emit_sm_bool_toggle(
  buf : Array[Byte],
  input_idx : UInt32,
  value : UInt32,
) -> Unit {
  write_varuint(buf, 117U)
  write_varuint(buf, 227U)
  write_varuint(buf, input_idx)
  write_varuint(buf, 228U)
  write_varuint(buf, value)
  write_varuint(buf, 0U)
}

///|
fn build_nested_semantic_movie() -> Bytes {
  let buf : Array[Byte] = []
  riv_header(buf)

  // Board 0: Root hosting two same-named instances ("Card") of Board 1 + hidden node.
  ev_emit_artboard_named(buf, "Root", 300.0, 200.0)
  // 1: NestedArtboard "Card" at (0, 0) -> Board 1
  ev_emit_nested_named(buf, 0U, "Card", 1U, 0.0, 0.0)
  // 2: NestedStateMachine (machine 0)
  emit_nested_sm(buf, 1U, 0U)
  // 3: NestedArtboard "Card" at (150, 0) -> Board 1 (duplicate host name!)
  ev_emit_nested_named(buf, 0U, "Card", 1U, 150.0, 0.0)
  // 4: NestedStateMachine (machine 0)
  emit_nested_sm(buf, 3U, 0U)
  // 5: Hidden group with SemanticState::Hidden (256)
  write_varuint(buf, 2U)
  write_varuint(buf, 5U)
  write_varuint(buf, 0U)
  write_varuint(buf, 0U)
  // 6: SemanticData on Hidden group
  sem_emit_semantic_data(buf, 5U, 9U, "Secret", state_flags=256U)
  // 7: Child button inside Hidden group
  emit_rect(buf, 5U, 20.0, 120.0, 60.0, 30.0, 0xFF336699U, 7U) // slots 7,8,9,10
  // 11: SemanticData on child button
  sem_emit_semantic_data(buf, 7U, 1U, "Hidden Action")
  // Root StateMachine listens to bubbled Ping event (id 6 in Board 1) from first Card (slot 1)
  write_varuint(buf, 53U)
  ev_write_str(buf, 55U, "RootSM")
  write_varuint(buf, 0U)
  write_varuint(buf, 59U)
  ev_write_str(buf, 138U, "heard_first")
  write_varuint(buf, 0U)
  write_varuint(buf, 57U)
  write_varuint(buf, 0U)
  write_varuint(buf, 63U)
  write_varuint(buf, 0U)
  write_varuint(buf, 62U)
  write_varuint(buf, 0U)
  write_varuint(buf, 64U)
  write_varuint(buf, 0U)
  // Listener on slot 1 (first Card) for bubbled event id 7 -> heard_first = true
  write_varuint(buf, 654U)
  write_varuint(buf, 224U)
  write_varuint(buf, 1U)
  write_varuint(buf, 0U)
  write_varuint(buf, 659U)
  write_varuint(buf, 962U)
  write_varuint(buf, 7U)
  write_varuint(buf, 0U)
  sem_emit_sm_bool_toggle(buf, 0U, 1U)
  // Semantic listener on hidden button (slot 7) -> must never fire while hidden
  sem_emit_semantic_listener(buf, 7U, [0U])
  sem_emit_sm_bool_toggle(buf, 0U, 1U)

  // Board 1: Child card with button firing local bool + Event "Ping"
  ev_emit_artboard_named(buf, "CardBoard", 120.0, 80.0)
  // 1..4: button rect
  emit_rect(buf, 0U, 60.0, 40.0, 100.0, 50.0, 0xFF22AA44U, 1U)
  // 5: first SemanticData on button
  sem_emit_semantic_data(buf, 1U, 1U, "Press")
  // 6: second SemanticData on same button
  sem_emit_semantic_data(buf, 1U, 7U, "Subtitle")
  // 7: Event "Ping"
  ev_emit_event(buf, 128U, 0U, "Ping")
  // StateMachine
  write_varuint(buf, 53U)
  ev_write_str(buf, 55U, "CardSM")
  write_varuint(buf, 0U)
  write_varuint(buf, 59U)
  ev_write_str(buf, 138U, "pressed")
  write_varuint(buf, 0U)
  write_varuint(buf, 57U)
  write_varuint(buf, 0U)
  write_varuint(buf, 63U)
  write_varuint(buf, 0U)
  write_varuint(buf, 62U)
  write_varuint(buf, 0U)
  write_varuint(buf, 64U)
  write_varuint(buf, 0U)
  // Semantic tap on slot 1 -> toggle pressed + fire event 7
  sem_emit_semantic_listener(buf, 1U, [0U])
  sem_emit_sm_bool_toggle(buf, 0U, 2U)
  write_varuint(buf, 168U)
  write_varuint(buf, 389U)
  write_varuint(buf, 7U)
  write_varuint(buf, 0U)

  Bytes::from_array(buf)
}

///|
test "semantic_nodes and semantic_action isolate instances, bubble nested events, and keep players independent" {
  let movie = @player.load(build_nested_semantic_movie())
  let p1 = movie.play(machine=0)
  let p2 = movie.play(machine=0)

  let nodes = p1.semantic_nodes()
  // Repeated read is read-only and deterministic.
  assert_eq(p1.semantic_nodes().map(n => n.key), nodes.map(n => n.key))
  // Hidden group and its child button are excluded.
  assert_eq(
    nodes
    .filter(n => n.label == "Secret" || n.label == "Hidden Action")
    .length(),
    0,
  )
  assert_false(p1.semantic_action("11", "tap"))
  assert_eq(p1.picture().inputs[0], 0.0)

  // Two same-named nested instances have distinct keys ("1/5" vs "3/5") and secondary sibling nodes ("1/6", "3/6").
  let buttons = nodes.filter(n => n.label == "Press")
  assert_eq(buttons.length(), 2)
  assert_not_eq(buttons[0].key, buttons[1].key)
  assert_eq(buttons[0].actions, ["tap"])
  assert_eq(buttons[1].actions, ["tap"])
  let subs = nodes.filter(n => n.label == "Subtitle")
  assert_eq(subs.length(), 2)
  assert_eq(subs[0].actions, [])
  assert_false(p1.semantic_action(subs[0].key, "tap"))

  // Tapping first Card fires event, bubbles to RootSM (setting heard_first=1), and leaves p2 untouched.
  assert_true(p1.semantic_action(buttons[0].key, "tap"))
  assert_eq(p1.picture().inputs[0], 1.0)
  assert_eq(p1.take_events().map(e => e.name), ["Ping"])
  assert_eq(p2.picture().inputs[0], 0.0)
  assert_eq(p2.events().length(), 0)

  // Tapping second Card does NOT trigger first Card's listener on RootSM, and reports its own event.
  assert_true(p2.semantic_action(buttons[1].key, "tap"))
  assert_eq(p2.picture().inputs[0], 0.0)
  assert_eq(p2.take_events().map(e => e.name), ["Ping"])

  // Overlong keys are rejected immediately.
  assert_false(p1.semantic_action("1".repeat(300), "tap"))
}
