///|
fn tune(data : Bytes) -> @player.Picture raise {
  let movie = @player.load(data)
  let player = movie.play(board=0, machine=0)
  player.input(0, 93.0)
  player.advance(1.0 / 60.0)
  player.picture()
}

///|
test "the standalone package exposes the tuner example" {
  let pic = tune(@hex.decode(radio))
  assert_eq(pic.contributions.length(), 3)
  assert_eq(pic.contributions[0].weight, 0.5)
  assert_eq(pic.contributions[1].weight, 0.5)
}

///|
test "an external player toggles the upstream lamp at artboard coordinates" {
  let m = @player.load(@hex.decode(light_switch))
  let instance = m.play(machine=0)
  assert_eq(instance.picture().inputs[0], 1.0)
  for expected in [0.0, 1.0] {
    ignore(instance.pointer_down(150.0, 258.0))
    ignore(instance.pointer_up(150.0, 258.0))
    instance.advance(0.25)
    assert_eq(instance.picture().inputs[0], expected)
  }
}

///|
test "a bound Solo keeps its selected page inside the parent layout" {
  let m = @player.load(@hex.decode(solo_nested_layout_switch))
  let instance = m.play(machine=0)
  for index in [0.0, 1.0, 0.0] {
    instance.vm_set_number("index", index)
    instance.advance(0.016)
    let page = instance.picture()
    assert_eq(page.draws.length(), 1)
    let panes = page.layouts.filter(b => b.name == "Pane")
    assert_eq(panes.length(), 1)
    assert_eq(panes[0].width, 400.0)
    assert_eq(panes[0].height, 300.0)
  }
}

///|
test "native, JS and Wasm-GC expose authored IK endpoints across the package boundary" {
  let movie = @player.load(@hex.decode(two_bone_ik))
  let player = movie.play(clip=0)
  for (time, x, y) in [(0.0, 296.0, 202.0), (1.0, 450.0, 337.0)] {
    player.seek(time)
    let bones = player.picture().bones
    assert_eq(bones.length(), 2)
    assert_true((bones[1].tip_x - x).abs() < 0.001)
    assert_true((bones[1].tip_y - y).abs() < 0.001)
  }
}

///|
test "raw inspection survives a drawable rejected by the playback API" {
  let bytes = @hex.decode(solar_system)
  let file = @rive.decode(bytes)
  assert_eq(file.major, 7)
  let error = try {
    ignore(@player.load(bytes))
    ""
  } catch {
    e => e.to_string()
  }
  assert_true(error.contains("invalid blend mode"))
}
