///|
test "layer display list carries explicit paint, merged gradients and focus" {
  let root = parse_json_text(
    @showcase.showcase_layers(0.0, 0, 0, 1.0, 0.0, 0.0, true),
  )
  guard root
    is {
      "layers": Array(layers),
      "focus": Array(focus),
      "background": Array(bg),
      "grain": Number(grain, ..),
      ..
    } else {
    fail("layers root shape mismatch")
  }
  assert_eq(focus.length(), 4)
  assert_eq(bg.length(), 3)
  assert_true(grain > 0.0 && grain <= 0.2)
  let mut sky_count = 0
  let mut lake_count = 0
  let mut scrim_count = 0
  let mut saw_radial = false
  let mut saw_paper = false
  let ids : Set[String] = Set([])
  for layer in layers {
    guard layer
      is {
        "id": String(id),
        "kind": String(kind),
        "blend": String(blend),
        "points": Array(points),
        "fill": Array(fill),
        "paint": Object(paint),
        ..
      } else {
      fail("layer is missing semantic fields")
    }
    assert_true(ids.insert_and_check(id))
    assert_true(kind != "band")
    assert_true(kind.length() > 0)
    assert_true(blend == "normal" || blend == "screen")
    assert_true(points.length() >= 3)
    assert_eq(fill.length(), 4)
    guard paint.get("t") is Some(String(kind_of_paint)) else {
      fail("paint.t missing")
    }
    assert_true(
      kind_of_paint == "solid" ||
      kind_of_paint == "linear" ||
      kind_of_paint == "radial",
    )
    if kind_of_paint == "radial" {
      saw_radial = true
    }
    if kind == "sky" || kind == "lake" || kind == "scrim" {
      if kind == "sky" {
        sky_count += 1
      } else if kind == "lake" {
        lake_count += 1
      } else {
        scrim_count += 1
      }
      assert_eq(kind_of_paint, "linear")
      guard paint.get("s") is Some(Array(stops)) else {
        fail("gradient stops missing")
      }
      assert_true(stops.length() >= 3)
      assert_true(stops[0].stringify() != stops[stops.length() - 1].stringify())
    }
    if kind == "paper" {
      saw_paper = true
    }
  }
  assert_eq(sky_count, 1)
  assert_eq(lake_count, 1)
  assert_eq(scrim_count, 1)
  assert_true(saw_radial)
  assert_true(saw_paper)
}

///|
test "poster svg export renders three distinct scene modes" {
  let dawn = @showcase.showcase_poster_svg(800.0, 450.0, 0)
  let day = @showcase.showcase_poster_svg(800.0, 450.0, 1)
  let night = @showcase.showcase_poster_svg(800.0, 450.0, 2)
  assert_true(dawn.has_prefix("<svg"))
  assert_true(dawn.length() > 2000)
  assert_true(day.length() > 2000)
  assert_true(night.length() > 2000)
  assert_true(dawn != day)
  assert_true(day != night)
  assert_true(dawn != night)
  assert_true(!dawn.contains("<script"))
  assert_true(!dawn.contains("<image"))
  assert_true(!dawn.contains("<foreignObject"))
}
