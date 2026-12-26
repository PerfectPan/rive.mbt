///|
test "retargeting a moving layout uses the previous path as its new origin" {
  let cfg : LayoutInterpConfig = {
    interpolation: 1,
    interpolator: None,
    time: 1.0,
  }
  let start : LayoutRect = { x: 0.0, y: 0.0, w: 200.0, h: 80.0, }
  let entry = make_snapped_anim_entry(start, cfg, false)
  retarget_anim_entry(entry, { ..start, w: 100.0, }, cfg, true)
  step_anim_entry(entry, 0.25)
  assert_eq(entry.current.w, 200.0)
  step_anim_entry(entry, 0.25)
  assert_eq(entry.current.w, 175.0)
  retarget_anim_entry(entry, { ..start, w: 60.0, }, cfg, true)
  step_anim_entry(entry, 0.25)
  assert_eq(entry.current.w, 150.0)
  step_anim_entry(entry, 0.0)
  assert_eq(entry.current.w, 108.75)
  let snapped = { ..start, w: 120.0, }
  retarget_anim_entry(entry, snapped, Default::default(), true)
  step_anim_entry(entry, 1.0)
  assert_true(entry.current == snapped)
  assert_true(entry.previous is None)
}

///|
test "mounted rows have independent layout state and reset drops the old slot" {
  let first : LayoutAnimState = Default::default()
  let peer : LayoutAnimState = Default::default()
  let slot : LayoutRect = { x: 20.0, y: 15.0, w: 100.0, h: 50.0, }
  first.host_slot = Some(
    make_snapped_anim_entry(slot, Default::default(), false),
  )
  first.target_size = Some((80.0, 50.0))
  first.initialized = true
  assert_eq(first.displayed_host_slot(), Some((20.0, 15.0, 100.0, 50.0)))
  assert_true(peer.displayed_host_slot() is None)
  first.reset()
  assert_false(first.initialized)
  assert_true(first.target_size is None)
  assert_true(first.displayed_host_slot() is None)
}
