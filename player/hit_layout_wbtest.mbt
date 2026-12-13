///|
test "layout hit-testing enforces layout bounds, display:none collapse, hidden ancestors, and non-mutating misses" {
  // Artboard (300x200) with:
  // - Layout 1 (id 1): 100x100 at (0,0), clip=false
  //   - Child Shape (id 3) with Rect (id 4, 240x80 at x=120, y=50 -> spans x=[0..240])
  //     extending beyond Layout 1's 100x100 bounds!
  // - Layout 2 (id 5): display:none (596=1) 100x100 at (0,0)
  // - Hidden Layout 3 (id 7, drawableFlags 129=1): 100x100
  //   - Child Shape (id 9) with Rect (id 10, 60x60 at 200,150) — hidden via ancestor!
  let objects : Array[@rive.RivObject] = [
    rig_obj(1, [(7, @rive.Float32(300)), (8, @rive.Float32(200))]),
    // 1: Layout 1 (409), 100x100, styleId=2
    rig_obj(409, [
      (5, @rive.Uint(0U)),
      (7, @rive.Float32(100)),
      (8, @rive.Float32(100)),
      (494, @rive.Uint(2U)),
    ]),
    // 2: LayoutComponentStyle (420) for Layout 1: position=absolute(2)
    rig_obj(420, [(5, @rive.Uint(1U)), (597, @rive.Uint(2U))]),
    // 3: Overflowing child Shape under Layout 1
    rig_obj(3, [
      (5, @rive.Uint(1U)),
      (13, @rive.Float32(120)),
      (14, @rive.Float32(50)),
    ]),
    // 4: Rectangle 240x80
    rig_obj(7, [
      (5, @rive.Uint(3U)),
      (20, @rive.Float32(240)),
      (21, @rive.Float32(80)),
    ]),
    // 5: Collapsed Layout 2 (409), 100x100, styleId=6
    rig_obj(409, [
      (5, @rive.Uint(0U)),
      (7, @rive.Float32(100)),
      (8, @rive.Float32(100)),
      (494, @rive.Uint(6U)),
    ]),
    // 6: LayoutComponentStyle (420) display:none (596=1), absolute
    rig_obj(420, [
      (5, @rive.Uint(5U)),
      (596, @rive.Uint(1U)),
      (597, @rive.Uint(2U)),
    ]),
    // 7: Explicitly hidden Layout 3 (409, drawableFlags 129=1), 100x100
    rig_obj(409, [
      (5, @rive.Uint(0U)),
      (7, @rive.Float32(100)),
      (8, @rive.Float32(100)),
      (129, @rive.Uint(1U)),
      (494, @rive.Uint(8U)),
    ]),
    // 8: Style for Layout 3: absolute
    rig_obj(420, [(5, @rive.Uint(7U)), (597, @rive.Uint(2U))]),
    // 9: Child Shape under hidden Layout 3 at (200, 150)
    rig_obj(3, [
      (5, @rive.Uint(7U)),
      (13, @rive.Float32(200)),
      (14, @rive.Float32(150)),
    ]),
    // 10: Rectangle 60x60
    rig_obj(7, [
      (5, @rive.Uint(9U)),
      (20, @rive.Float32(60)),
      (21, @rive.Float32(60)),
    ]),
    // StateMachine (53)
    rig_obj(53, [(55, @rive.Text("SM"))]),
    rig_obj(59, [(138, @rive.Text("hitLayout1"))]),
    rig_obj(59, [(138, @rive.Text("hitChild3"))]),
    rig_obj(59, [(138, @rive.Text("hitCollapsed5"))]),
    rig_obj(59, [(138, @rive.Text("hitHidden9"))]),
    rig_obj(57, []),
    rig_obj(63, []),
    // Listener 0: target Layout 1 (id 1), down (2), set bool input 0 = 1
    rig_obj(114, [(224, @rive.Uint(1U)), (225, @rive.Uint(2U))]),
    rig_obj(117, [(227, @rive.Uint(0U)), (228, @rive.Uint(1U))]),
    // Listener 1: target Shape 3 (id 3), down (2), set bool input 1 = 1
    rig_obj(114, [(224, @rive.Uint(3U)), (225, @rive.Uint(2U))]),
    rig_obj(117, [(227, @rive.Uint(1U)), (228, @rive.Uint(1U))]),
    // Listener 2: target Collapsed Layout 2 (id 5), down (2), set bool input 2 = 1
    rig_obj(114, [(224, @rive.Uint(5U)), (225, @rive.Uint(2U))]),
    rig_obj(117, [(227, @rive.Uint(2U)), (228, @rive.Uint(1U))]),
    // Listener 3: target Shape 9 under hidden Layout 3, down (2), set bool input 3 = 1
    rig_obj(114, [(224, @rive.Uint(9U)), (225, @rive.Uint(2U))]),
    rig_obj(117, [(227, @rive.Uint(3U)), (228, @rive.Uint(1U))]),
  ]
  let movie = load(invalid_encode(objects))
  let player = movie.play(machine=0)

  // 1) Miss query outside everything must not mutate inputs or events.
  assert_eq(player.pointer_down(290.0, 190.0), false)
  assert_eq(player.picture().inputs, [0.0, 0.0, 0.0, 0.0])
  assert_eq(player.events().length(), 0)

  // 2) Clicking (200, 150) over Shape 9 under hidden Layout 3 must NOT hit.
  assert_eq(player.pointer_down(200.0, 150.0), false)
  assert_eq(player.picture().inputs, [0.0, 0.0, 0.0, 0.0])

  // 3) Clicking (150, 50) hits overflowing Shape 3 (centered at x=120, layout-sized
  //    to 100x100 -> spans x=[70..170]) BEYOND Layout 1's [0..100] box:
  //    Shape 3 (input 1) fires, Layout 1 (input 0) MUST NOT fire!
  assert_eq(player.pointer_down(150.0, 50.0), true)
  assert_eq(player.picture().inputs, [0.0, 1.0, 0.0, 0.0])

  // 4) Clicking (50, 50) inside Layout 1's 100x100 box fires Layout 1 (input 0),
  //    while display:none Layout 2 (input 2) at the same position MUST NOT fire!
  assert_eq(player.pointer_down(50.0, 50.0), true)
  assert_eq(player.picture().inputs, [1.0, 1.0, 0.0, 0.0])
}
