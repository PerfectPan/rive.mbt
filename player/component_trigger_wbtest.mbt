///|
fn bound_trigger(flags : UInt32) -> Player raise {
  let file = invalid_encode([
    rig_obj(435, [(557, @rive.Text("Item"))]),
    rig_obj(502, [(557, @rive.Text("fire"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]),
    rig_obj(501, [(554, @rive.Uint(0U))]),
    wb_model_board("Main", 0U),
    rig_obj(613, [(4, @rive.Text("Trig")), (5, @rive.Uint(0U))]),
    wb_model_binding(b"\x00\x00", flags, property=870U),
  ])
  load(file).play()
}

///|
fn trigger_counts(p : Player) -> (UInt32, UInt32) raise {
  guard p.component_value("Trig", 870) is Some(@rive.Uint(component)) &&
    p.vm_get("fire") is Some(model) else {
    fail("missing trigger")
  }
  (component, model.trigger_count)
}

///|
test "the binding direction breaks a tie without echoing either trigger" {
  for (flags, expected) in [(2U, (1U, 2U)), (10U, (2U, 1U))] {
    let p = bound_trigger(flags)
    assert_eq(trigger_counts(p), (0U, 0U))
    p.fire_component_trigger("Trig")
    p.vm_trigger("fire")
    for _ in 0..<2 {
      p.advance(0)
      assert_eq(trigger_counts(p), expected, msg="flags \{flags}")
    }
  }
}

///|
test "Once stops listening to the model but still writes back a burst once" {
  let p = bound_trigger(6U)
  p.fire_component_trigger("Trig")
  p.fire_component_trigger("Trig")
  p.vm_trigger("fire")
  p.advance(0)
  assert_eq(trigger_counts(p), (2U, 2U))
  p.vm_trigger("fire")
  p.advance(0)
  assert_eq(trigger_counts(p), (2U, 3U))
  p.fire_component_trigger("Trig")
  p.advance(0)
  assert_eq(trigger_counts(p), (3U, 4U))
}

///|
test "a pulse pending before rebinding does not reach the new model" {
  let p = bound_trigger(2U)
  p.fire_component_trigger("Trig")
  p.advance(0)
  assert_eq(trigger_counts(p), (1U, 1U))
  p.fire_component_trigger("Trig")
  p.reset_view_model()
  p.advance(0)
  assert_eq(trigger_counts(p), (2U, 0U))
  p.vm_trigger("fire")
  p.advance(0)
  assert_eq(trigger_counts(p), (3U, 1U))
}

///|
/// Both fixtures put the component trigger at slot 2. Only gated layers
/// require the Enabled input in addition to the pulse.
fn add_trigger_machine(
  objects : Array[@rive.RivObject],
  gates : Array[Bool],
) -> Unit {
  objects.push(rig_obj(53, []))
  objects.push(rig_obj(59, [(138, @rive.Text("Enabled"))]))
  for gated in gates {
    objects.push(rig_obj(57, []))
    objects.push(rig_obj(63, []))
    objects.push(rig_obj(65, [(151, @rive.Uint(1U))]))
    objects.push(rig_obj(61, [(149, @rive.Uint(0U))]))
    objects.push(rig_obj(65, [(151, @rive.Uint(2U))]))
    if gated {
      objects.push(rig_obj(71, [(155, @rive.Uint(0U))]))
    }
    objects.push(rig_obj(482, [(650, @rive.Uint(1U))]))
    objects.push(rig_obj(667, [(977, @rive.Uint(2U)), (978, @rive.Uint(870U))]))
    objects.push(rig_obj(505, []))
    objects.push(rig_obj(61, [(149, @rive.Uint(1U))]))
    objects.push(rig_obj(62, []))
    objects.push(rig_obj(64, []))
  }
}

///|
test "a wrapped count still fires and a blocked layer cannot reuse it later" {
  let objects = [
    rig_obj(1, []),
    rig_obj(548, [(5, @rive.Uint(0U))]),
    rig_obj(613, [
      (5, @rive.Uint(1U)),
      (4, @rive.Text("Press")),
      (870, @rive.Uint(0xffffffffU)),
    ]),
    rig_obj(613, [(5, @rive.Uint(1U))]),
    rig_obj(31, [(55, @rive.Text("Idle"))]),
    rig_obj(31, [(55, @rive.Text("Pressed"))]),
  ]
  add_trigger_machine(objects, [false, true])
  let p = load(invalid_encode(objects)).play(machine=0)
  assert_eq(p.component_value("", 870), Some(@rive.Uint(0U)))
  assert_eq(p.component_value("Press", 870), Some(@rive.Uint(0xffffffffU)))
  p.fire_component_trigger("Press")
  p.advance(0.016)
  assert_eq(p.component_value("Press", 870), Some(@rive.Uint(0U)))
  assert_eq(p.picture().clips, [1, 0])
  p.input(0, 1.0)
  assert_eq(p.picture().clips, [1, 0])
  p.fire_component_trigger("Press")
  p.advance(0.0)
  assert_eq(p.picture().clips, [1, 1])
  p.seek(0.5)
  assert_eq(p.picture().clips, [1, 1])
  assert_eq(p.component_value("Press", 870), Some(@rive.Uint(1U)))
}

///|
test "only the addressed child enters the clip that reports an event" {
  let objects = [rig_obj(1, [(4, @rive.Text("Host"))])]
  for name in ["Left", "Right"] {
    let id = objects.length().reinterpret_as_uint()
    objects.push(
      rig_obj(92, [
        (5, @rive.Uint(0U)),
        (4, @rive.Text(name)),
        (197, @rive.Uint(1U)),
      ]),
    )
    objects.push(rig_obj(95, [(5, @rive.Uint(id)), (198, @rive.Uint(0U))]))
  }
  objects.append([
    rig_obj(1, [(4, @rive.Text("Child"))]),
    rig_obj(548, [(5, @rive.Uint(0U))]),
    rig_obj(613, [(5, @rive.Uint(1U)), (4, @rive.Text("Ping"))]),
    rig_obj(128, [(5, @rive.Uint(0U)), (4, @rive.Text("Bang"))]),
    rig_obj(31, [(55, @rive.Text("Idle"))]),
    rig_obj(31, [(55, @rive.Text("Pressed")), (57, @rive.Uint(60U))]),
    rig_obj(25, [(51, @rive.Uint(3U))]),
    rig_obj(26, [(53, @rive.Uint(395U))]),
    rig_obj(171, []),
  ])
  add_trigger_machine(objects, [false])
  let p = load(invalid_encode(objects)).play()
  p.fire_component_trigger("Ping", path="Right")
  p.advance(0.016)
  assert_true(p.take_events().is_empty())
  p.advance(0.016)
  assert_eq(p.take_events().map(e => (e.name, e.artboard, e.source_path)), [
    ("Bang", "Child", "Right"),
  ])
  assert_eq(p.component_value("Ping", 870, path="Left"), Some(@rive.Uint(0U)))
}
