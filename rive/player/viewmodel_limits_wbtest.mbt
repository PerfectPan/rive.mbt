///|
test "rebinding keeps the 512-instance limit per active view model graph" {
  // The root occupies one of the slots shared by all children.
  let wide_objects : Array[@rive.RivObject] = [
    rig_obj(435, [(557, Text("Leaf"))]),
    rig_obj(431, [(557, Text("v"))]),
    rig_obj(435, [(557, Text("Wide"))]),
  ]
  for i in 0..<(MAX_VM_INSTANCES + 1) {
    wide_objects.push(
      rig_obj(436, [(557, Text("c" + i.to_string())), (565, Uint(0U))]),
    )
  }
  wide_objects.push(rig_board(100.0, 100.0, name="WideBoard", vm=1U))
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
    deep_objects.push(rig_obj(435, [(557, Text("L" + i.to_string()))]))
    if i + 1 < 19 {
      deep_objects.push(
        rig_obj(436, [
          (557, Text("next")),
          (565, Uint((i + 1).reinterpret_as_uint())),
        ]),
      )
    } else {
      deep_objects.push(rig_obj(431, [(557, Text("leaf"))]))
    }
  }
  deep_objects.push(rig_board(100.0, 100.0, name="DeepChain", vm=0U))
  let deep_movie = load(invalid_encode(deep_objects))
  let deep_player = deep_movie.play(board=0)
  deep_player.reset_view_model()
  assert_eq(deep_player.vm_store.instances.length(), 17)
}
