///|
fn wb_obj(
  kind : Int32,
  props : Array[(Int32, @rive.RivValue)],
) -> @rive.RivObject {
  let m : Map[Int32, @rive.RivValue] = Map([])
  for p in props {
    m[p.0] = p.1
  }
  { kind, props: m, }
}

///|
fn wb_frame(objects : Array[@rive.RivObject]) -> Frame {
  let children : Array[Array[Int32]] = Array::makei(objects.length(), fn(_) {
    []
  })
  for i in 1..<objects.length() {
    let p = int_field(objects[i], 5, 0)
    if p >= 0 && p < children.length() {
      children[p].push(i)
    }
  }
  {
    objects,
    children,
    pose: Map([]),
    text_overrides: Map([]),
    template_once: Map([]),
    styled_runs: Map([]),
    eases: Map([]),
    triggers: TriggerChanges::new(),
    constraints: [],
    bone_ids: [],
    has_solo: false,
    layout_sizes_box: false,
    fit_resizes_box: false,
  }
}

///|
test "ListenerAlignTarget transforms pointer positions into rotated/scaled parent space" {
  // Parent node 1 at (100, 50), rotated +90 deg, scaled (2, 0.5).
  // Child node 2 starts at local (10, 20).
  let frame = wb_frame([
    wb_obj(1, [(7, @rive.Float32(500.0)), (8, @rive.Float32(500.0))]),
    wb_obj(2, [
      (5, @rive.Uint(0U)),
      (13, @rive.Float32(100.0)),
      (14, @rive.Float32(50.0)),
      (15, @rive.Float32(@math.PI / 2.0)),
      (16, @rive.Float32(2.0)),
      (17, @rive.Float32(0.5)),
    ]),
    wb_obj(3, [
      (5, @rive.Uint(1U)),
      (13, @rive.Float32(10.0)),
      (14, @rive.Float32(20.0)),
    ]),
  ])
  // Direct follow: world (90, 90) -> relative (-10, 40).
  // Rotated +90 deg maps local +x -> world +y (scale 2) and local +y -> world -x (scale 0.5):
  // local_x = 40 / 2 = 20, local_y = 10 / 0.5 = 20.
  assert_true(
    apply_listener_align_target(
      frame,
      2,
      false,
      SrcPointer(pt(90.0, 90.0), pt(100.0, 50.0)),
      None,
    ),
  )
  assert_true((frame.num(2, 13, 0.0) - 20.0).abs() < 1.0e-6)
  assert_true((frame.num(2, 14, 0.0) - 20.0).abs() < 1.0e-6)

  // Preserve offset: moving world delta (-5, 10) -> local delta (+5, +10).
  assert_true(
    apply_listener_align_target(
      frame,
      2,
      true,
      SrcPointer(pt(85.0, 100.0), pt(90.0, 90.0)),
      None,
    ),
  )
  assert_true((frame.num(2, 13, 0.0) - 25.0).abs() < 1.0e-6)
  assert_true((frame.num(2, 14, 0.0) - 30.0).abs() < 1.0e-6)
}

///|
test "ListenerAlignTarget rejects singular parent, missing/non-Node target, and non-finite input" {
  let frame = wb_frame([
    wb_obj(1, [(7, @rive.Float32(200.0)), (8, @rive.Float32(200.0))]),
    wb_obj(2, [
      (5, @rive.Uint(0U)),
      (16, @rive.Float32(0.0)),
      (17, @rive.Float32(1.0)),
    ]),
    wb_obj(3, [
      (5, @rive.Uint(1U)),
      (13, @rive.Float32(12.0)),
      (14, @rive.Float32(34.0)),
    ]),
    wb_obj(18, [(5, @rive.Uint(0U))]), // SolidColor (not a Node)
    wb_obj(41, [(5, @rive.Uint(0U))]), // RootBone (not a Node)
  ])
  // Singular parent scaleX == 0 must not mutate child.
  assert_false(
    apply_listener_align_target(
      frame,
      2,
      false,
      SrcPointer(pt(50.0, 60.0), pt(40.0, 50.0)),
      None,
    ),
  )
  assert_eq(frame.num(2, 13, 0.0), 12.0)
  assert_eq(frame.num(2, 14, 0.0), 34.0)

  // Missing ID, non-Node components, and NaN coordinates return false cleanly.
  assert_false(
    apply_listener_align_target(
      frame,
      99,
      false,
      SrcPointer(pt(1.0, 2.0), pt(1.0, 2.0)),
      None,
    ),
  )
  assert_false(
    apply_listener_align_target(
      frame,
      3,
      false,
      SrcPointer(pt(1.0, 2.0), pt(1.0, 2.0)),
      None,
    ),
  )
  assert_false(
    apply_listener_align_target(
      frame,
      4,
      false,
      SrcPointer(pt(1.0, 2.0), pt(1.0, 2.0)),
      None,
    ),
  )
  frame.pose[(1, 16)] = @rive.Float32(1.0)
  assert_false(
    apply_listener_align_target(
      frame,
      2,
      false,
      SrcPointer(pt(0.0 / 0.0, 2.0), pt(1.0, 2.0)),
      None,
    ),
  )
  assert_eq(frame.num(2, 13, 0.0), 12.0)

  // Non-pointer source defaults to (0, 0) and (0, 0) matching upstream.
  assert_true(apply_listener_align_target(frame, 2, false, SrcNone, None))
  assert_eq(frame.num(2, 13, 0.0), 0.0)
  assert_eq(frame.num(2, 14, 0.0), 0.0)
}
