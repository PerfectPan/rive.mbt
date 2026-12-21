///|
fn make_test_node(
  fm : FocusManager,
  parent : Int32,
  target_id : Int32,
  can_focus~ : Bool = true,
  can_traverse~ : Bool = true,
  edge_behavior~ : Int32 = 0,
  tab_index~ : Int32 = 0,
) -> Int32 {
  let id = fm.nodes.length()
  let node : FocusNode = {
    scope_id: 0,
    fd_id: target_id,
    target_id,
    parent,
    children: [],
    can_focus,
    can_traverse,
    edge_behavior,
    tab_index,
    has_focus: false,
    eligible: true,
    has_bounds: false,
    bounds_min_x: 0.0,
    bounds_min_y: 0.0,
    bounds_max_x: 0.0,
    bounds_max_y: 0.0,
    has_pos: false,
    pos_x: 0.0,
    pos_y: 0.0,
    captures_input: false,
  }
  fm.nodes.push(node)
  fm.node_by_target[(0, target_id)] = id
  if parent >= 0 {
    fm.nodes[parent].children.push(id)
  } else {
    fm.roots.push(id)
  }
  id
}

///|
fn set_test_bounds(
  fm : FocusManager,
  id : Int32,
  min_x : Double,
  min_y : Double,
  max_x : Double,
  max_y : Double,
) -> Unit {
  let n = fm.nodes[id]
  n.has_bounds = true
  n.bounds_min_x = min_x
  n.bounds_min_y = min_y
  n.bounds_max_x = max_x
  n.bounds_max_y = max_y
  n.has_pos = true
  n.pos_x = (min_x + max_x) * 0.5
  n.pos_y = (min_y + max_y) * 0.5
}

///|
test "focus pre-order traversal forward and reverse" {
  let fm = FocusManager::new()
  let root = make_test_node(fm, -1, 1)
  let a = make_test_node(fm, root, 2)
  let a1 = make_test_node(fm, a, 3)
  let a2 = make_test_node(fm, a, 4)
  let b = make_test_node(fm, root, 5)
  let expected = [root, a, a1, a2, b]
  for want in expected {
    assert_true(fm.focus_next())
    assert_eq(fm.primary, want)
  }
  assert_false(fm.focus_next())
  assert_eq(fm.primary, -1)

  for i = expected.length() - 1; i >= 0; i = i - 1 {
    assert_true(fm.focus_previous())
    assert_eq(fm.primary, expected[i])
  }
  assert_false(fm.focus_previous())
  assert_eq(fm.primary, -1)
}

///|
test "focus traversal respects tabIndex and parent flags do not prune children" {
  let fm = FocusManager::new()
  let n1 = make_test_node(fm, -1, 1, tab_index=3)
  let container = make_test_node(
    fm,
    -1,
    2,
    can_focus=false,
    can_traverse=false,
    tab_index=1,
  )
  let child = make_test_node(fm, container, 3)
  let n2 = make_test_node(fm, -1, 4, tab_index=2)
  let skipped = make_test_node(fm, -1, 5, can_traverse=false, tab_index=2)

  // Container cannot take focus directly.
  fm.set_focus(container)
  assert_eq(fm.primary, -1)

  // Non-traversable but focusable node can still be focused directly.
  fm.set_focus(skipped)
  assert_eq(fm.primary, skipped)
  assert_false(fm.drop_focus_if_target_hidden())
  assert_eq(fm.primary, skipped)

  fm.clear_focus()
  assert_true(fm.focus_next())
  assert_eq(fm.primary, child)
  assert_true(fm.focus_next())
  assert_eq(fm.primary, n2)
  assert_true(fm.focus_next())
  assert_eq(fm.primary, n1)
  assert_false(fm.focus_next())
  assert_eq(fm.primary, -1)
}

///|
test "focus edgeBehavior closedLoop, stop, and childless inert" {
  // closedLoop on non-focusable scope wraps both forward and backward.
  let fm = FocusManager::new()
  let scope = make_test_node(fm, -1, 1, can_focus=false, edge_behavior=1)
  let c1 = make_test_node(fm, scope, 2)
  let c2 = make_test_node(fm, scope, 3)
  fm.set_focus(c2)
  assert_true(fm.focus_next())
  assert_eq(fm.primary, c1)
  assert_true(fm.focus_previous())
  assert_eq(fm.primary, c2)

  // stop holds at both ends of scope.
  fm.nodes[scope].edge_behavior = 2
  assert_false(fm.focus_next())
  assert_eq(fm.primary, c2)
  fm.set_focus(c1)
  assert_false(fm.focus_previous())
  assert_eq(fm.primary, c1)

  // edgeBehavior on a childless leaf is inert.
  let fm2 = FocusManager::new()
  let l1 = make_test_node(fm2, -1, 1, edge_behavior=1)
  let l2 = make_test_node(fm2, -1, 2, edge_behavior=2)
  fm2.set_focus(l1)
  assert_true(fm2.focus_next())
  assert_eq(fm2.primary, l2)
}

///|
test "focus change notifications preserve common ancestor and re-home hidden targets" {
  let fm = FocusManager::new()
  let root_a = make_test_node(fm, -1, 1)
  let leaf_a = make_test_node(fm, root_a, 2)
  let leaf_b = make_test_node(fm, root_a, 3)
  let root_b = make_test_node(fm, -1, 4)

  fm.set_focus(leaf_a)
  assert_true(fm.nodes[root_a].has_focus)
  assert_true(fm.nodes[leaf_a].has_focus)
  assert_eq(fm.queued_events.length(), 2)
  fm.queued_events.clear()

  // Moving to sibling blurs leaf_a and focuses leaf_b, leaving root_a untouched.
  fm.set_focus(leaf_b)
  assert_true(fm.nodes[root_a].has_focus)
  assert_false(fm.nodes[leaf_a].has_focus)
  assert_true(fm.nodes[leaf_b].has_focus)
  assert_eq(fm.queued_events.length(), 2)
  assert_eq(fm.queued_events[0].target_id, 2)
  assert_false(fm.queued_events[0].is_focus)
  assert_eq(fm.queued_events[1].target_id, 3)
  assert_true(fm.queued_events[1].is_focus)

  // Hiding leaf_b re-homes to sibling leaf_a.
  fm.nodes[leaf_b].eligible = false
  assert_true(fm.drop_focus_if_target_hidden())
  assert_eq(fm.primary, leaf_a)

  // Hiding leaf_a falls back to parent root_a.
  fm.nodes[leaf_a].eligible = false
  assert_true(fm.drop_focus_if_target_hidden())
  assert_eq(fm.primary, root_a)

  // Hiding root_a clears rather than crossing into unrelated root_b.
  fm.nodes[root_a].eligible = false
  assert_true(fm.drop_focus_if_target_hidden())
  assert_eq(fm.primary, -1)
  assert_false(fm.nodes[root_b].has_focus)
}

///|
test "spatial directional navigation scores bounds in all four directions" {
  let fm = FocusManager::new()
  let center = make_test_node(fm, -1, 1)
  let left = make_test_node(fm, -1, 2)
  let right = make_test_node(fm, -1, 3)
  let up = make_test_node(fm, -1, 4)
  let down = make_test_node(fm, -1, 5)
  set_test_bounds(fm, center, 100.0, 100.0, 110.0, 110.0)
  set_test_bounds(fm, left, 0.0, 100.0, 10.0, 110.0)
  set_test_bounds(fm, right, 200.0, 100.0, 210.0, 110.0)
  set_test_bounds(fm, up, 100.0, 0.0, 110.0, 10.0)
  set_test_bounds(fm, down, 100.0, 200.0, 110.0, 210.0)

  // Nothing focused -> directional moves return false.
  assert_false(fm.focus_direction(0))
  assert_false(fm.focus_direction(1))
  assert_false(fm.focus_direction(2))
  assert_false(fm.focus_direction(3))

  fm.set_focus(center)
  assert_true(fm.focus_direction(0))
  assert_eq(fm.primary, left)
  assert_false(fm.focus_direction(0))
  assert_eq(fm.primary, left)

  fm.set_focus(center)
  assert_true(fm.focus_direction(1))
  assert_eq(fm.primary, right)

  fm.set_focus(center)
  assert_true(fm.focus_direction(2))
  assert_eq(fm.primary, up)

  fm.set_focus(center)
  assert_true(fm.focus_direction(3))
  assert_eq(fm.primary, down)
}

///|
test "keyboard input phase, key wildcard, and modifier bitmask matching" {
  let a_down_up : KeyboardInputSpec = {
    key_type: 65U,
    key_phase: 5U,
    modifiers: 0U,
  }
  assert_true(keyboard_input_matches(a_down_up, 65, 0, true, false))
  assert_false(keyboard_input_matches(a_down_up, 65, 0, true, true))
  assert_true(keyboard_input_matches(a_down_up, 65, 0, false, false))
  assert_false(keyboard_input_matches(a_down_up, 65, 1, true, false))
  assert_false(keyboard_input_matches(a_down_up, 66, 0, true, false))

  let zero_phase : KeyboardInputSpec = {
    key_type: 69U,
    key_phase: 0U,
    modifiers: 0U,
  }
  assert_false(keyboard_input_matches(zero_phase, 69, 0, true, false))
  assert_false(keyboard_input_matches(zero_phase, 69, 0, true, true))
  assert_false(keyboard_input_matches(zero_phase, 69, 0, false, false))

  let d_shift_meta : KeyboardInputSpec = {
    key_type: 68U,
    key_phase: 1U,
    modifiers: 9U,
  }
  assert_true(keyboard_input_matches(d_shift_meta, 68, 9, true, false))
  assert_false(keyboard_input_matches(d_shift_meta, 68, 1, true, false))
  assert_false(keyboard_input_matches(d_shift_meta, 68, 9, false, false))

  let any_key_down : KeyboardInputSpec = {
    key_type: KEY_TYPE_WILDCARD,
    key_phase: 1U,
    modifiers: 0U,
  }
  assert_true(keyboard_input_matches(any_key_down, 32, 0, true, false))
  assert_true(keyboard_input_matches(any_key_down, 258, 0, true, false))
  assert_false(keyboard_input_matches(any_key_down, 32, 0, false, false))
}

///|
test "valid key/modifier guard and bounded captured key press table" {
  assert_true(is_valid_key_input(65, 0))
  assert_true(is_valid_key_input(348, 15))
  assert_false(is_valid_key_input(0, 0))
  assert_false(is_valid_key_input(-1, 0))
  assert_false(is_valid_key_input(65536, 0))
  assert_false(is_valid_key_input(65, -1))
  assert_false(is_valid_key_input(65, 16))
  assert_false(is_valid_key_input(65, 255))

  let fm = FocusManager::new()
  let n0 = make_test_node(fm, -1, 1)
  // Invalid keys and negative node IDs are rejected from the capture table.
  fm.record_captured_press(0, n0)
  fm.record_captured_press(-5, n0)
  fm.record_captured_press(70000, n0)
  fm.record_captured_press(65, -1)
  assert_eq(fm.captured_presses.length(), 0)

  // Table stays bounded at MAX_CAPTURED_PRESSES and evicts oldest entries.
  for i in 1..<=40 {
    fm.record_captured_press(32 + i, n0)
  }
  assert_eq(fm.captured_presses.length(), MAX_CAPTURED_PRESSES)
  assert_eq(fm.find_captured_press(33), -1)
  assert_true(fm.find_captured_press(72) >= 0)
}
