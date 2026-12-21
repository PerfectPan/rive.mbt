///|
test "rebinding keeps the 512-instance limit per active view model graph" {
  // The root occupies one of the slots shared by all children.
  let wide_objects : Array[@rive.RivObject] = [
    rig_obj(435, [(557, @rive.Text("Leaf"))]),
    rig_obj(431, [(557, @rive.Text("v"))]),
    rig_obj(435, [(557, @rive.Text("Wide"))]),
  ]
  for i in 0..<(MAX_VM_INSTANCES + 1) {
    wide_objects.push(
      rig_obj(436, [
        (557, @rive.Text("c" + i.to_string())),
        (565, @rive.Uint(0U)),
      ]),
    )
  }
  wide_objects.push(
    rig_obj(1, [
      (4, @rive.Text("WideBoard")),
      (7, @rive.Float32(100.0)),
      (8, @rive.Float32(100.0)),
      (583, @rive.Uint(1U)),
    ]),
  )
  let wide_movie = load(invalid_encode(wide_objects))
  let wide_player = wide_movie.play(board=0)
  for _ in 0..<2 {
    wide_player.reset_view_model(blank=true)
    assert_eq(wide_player.vm_store.instances.length(), 512)
    assert_true(wide_player.vm_get("c510/v") is Some(_))
    assert_true(wide_player.vm_get("c511/v") is None)
  }
}

///|
test "a fresh view model still stops expanding at depth 16" {
  let deep_objects : Array[@rive.RivObject] = []
  for i in 0..<19 {
    deep_objects.push(rig_obj(435, [(557, @rive.Text("L" + i.to_string()))]))
    if i + 1 < 19 {
      deep_objects.push(
        rig_obj(436, [
          (557, @rive.Text("next")),
          (565, @rive.Uint((i + 1).reinterpret_as_uint())),
        ]),
      )
    } else {
      deep_objects.push(rig_obj(431, [(557, @rive.Text("leaf"))]))
    }
  }
  deep_objects.push(
    rig_obj(1, [
      (4, @rive.Text("DeepChain")),
      (7, @rive.Float32(100.0)),
      (8, @rive.Float32(100.0)),
      (583, @rive.Uint(0U)),
    ]),
  )
  let deep_movie = load(invalid_encode(deep_objects))
  let deep_player = deep_movie.play(board=0)
  deep_player.reset_view_model()
  assert_eq(deep_player.vm_store.instances.length(), 17)
}
