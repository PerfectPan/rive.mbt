///|
fn parse_json_text(text : String) -> Json raise {
  @json.parse(text) catch {
    _ => fail("expected valid JSON, got: " + text[:160].to_owned())
  }
}

///|
fn numbers_of(json : Json) -> Array[Double] raise {
  match json {
    Array(items) => {
      let out : Array[Double] = []
      for item in items {
        match item {
          Number(value, ..) => out.push(value)
          _ => fail("expected number in array")
        }
      }
      out
    }
    _ => fail("expected JSON array")
  }
}

///|
fn frame_numbers(
  frame : Json,
  group : String,
  key : String,
) -> Array[Double] raise {
  guard frame is Object(root) else { fail("frame must be an object") }
  guard root.get(group) is Some(Object(section)) else {
    fail("missing " + group)
  }
  guard section.get(key) is Some(value) else {
    fail("missing " + group + "." + key)
  }
  numbers_of(value)
}

///|
fn frame_scalar(frame : Json, group : String, key : String) -> Double raise {
  guard frame is Object(root) else { fail("frame must be an object") }
  guard root.get(group) is Some(Object(section)) else {
    fail("missing " + group)
  }
  guard section.get(key) is Some(Number(value, ..)) else {
    fail("missing number " + group + "." + key)
  }
  value
}

///|
test "manifest meshes are non-degenerate and expose paper lake instances" {
  let root = parse_json_text(@showcase.showcase_manifest())
  guard root
    is {
      "version": Number(version, ..),
      "palette": Object(palette),
      "meshes": Array(meshes),
      "materials": Object(materials),
      "instances": {
        "firs": Array(firs),
        "fireflies": Array(fireflies),
        "clouds": Array(clouds),
        ..
      },
      ..
    } else {
    fail("manifest shape mismatch")
  }
  assert_eq(version.to_int(), 1)
  for key in ["ink", "lake", "ridge", "paper", "ember", "glow"] {
    assert_true(palette.contains(key))
  }
  assert_true(meshes.length() >= 24)
  assert_true(materials.contains("water"))
  assert_true(materials.contains("fir"))
  assert_true(materials.contains("sun"))
  assert_eq(firs.length(), 29)
  assert_eq(fireflies.length(), 26)
  assert_eq(clouds.length(), 7)

  let mut saw_water = false
  let mut saw_sail = false
  let mut saw_mist = false
  let mut total_triangles = 0
  for mesh in meshes {
    guard mesh
      is {
        "id": String(id),
        "material": String(material),
        "positions": Array(positions_json),
        "normals": Array(normals_json),
        "indices": Array(indices_json),
        ..
      } else {
      fail("mesh shape mismatch")
    }
    assert_true(materials.contains(material))
    assert_eq(positions_json.length() % 3, 0)
    assert_eq(normals_json.length(), positions_json.length())
    assert_eq(indices_json.length() % 3, 0)
    assert_true(positions_json.length() > 0)
    let positions = numbers_of(Json::array(positions_json))
    let indices = numbers_of(Json::array(indices_json))
    let mut tri = 0
    while tri * 3 + 2 < indices.length() {
      let ia = indices[tri * 3].to_int()
      let ib = indices[tri * 3 + 1].to_int()
      let ic = indices[tri * 3 + 2].to_int()
      assert_true(ia >= 0 && ib >= 0 && ic >= 0)
      assert_true(ia * 3 + 2 < positions.length())
      assert_true(ib * 3 + 2 < positions.length())
      assert_true(ic * 3 + 2 < positions.length())
      let ax = positions[ia * 3]
      let ay = positions[ia * 3 + 1]
      let az = positions[ia * 3 + 2]
      let ux = positions[ib * 3] - ax
      let uy = positions[ib * 3 + 1] - ay
      let uz = positions[ib * 3 + 2] - az
      let vx = positions[ic * 3] - ax
      let vy = positions[ic * 3 + 1] - ay
      let vz = positions[ic * 3 + 2] - az
      let cx = uy * vz - uz * vy
      let cy = uz * vx - ux * vz
      let cz = ux * vy - uy * vx
      let area2 = cx * cx + cy * cy + cz * cz
      if !(area2 > 1.0e-12) {
        fail("zero-area triangle in " + id + " at " + tri.to_string())
      }
      tri += 1
      total_triangles += 1
    }
    assert_eq(indices.length() % 3, 0)
    if id == "water" {
      saw_water = true
      assert_eq(positions.length(), 64 * 44 * 3)
    }
    if id == "boat_sail_main" {
      saw_sail = true
    }
    if id.has_prefix("mist") {
      saw_mist = true
    }
  }
  assert_true(saw_water)
  assert_true(saw_sail)
  assert_true(saw_mist)
  assert_true(total_triangles > 7000)
}

///|
test "frame modes differ in light, palette and camera while staying finite" {
  let dawn = parse_json_text(
    @showcase.showcase_frame(1200.0, 0, 0, 0.0, 0.0, 0.0, false),
  )
  let day = parse_json_text(
    @showcase.showcase_frame(1200.0, 1, 1, 0.0, 0.0, 0.0, false),
  )
  let night = parse_json_text(
    @showcase.showcase_frame(1200.0, 2, 2, 0.0, 0.0, 0.0, false),
  )
  let dawn_eye = frame_numbers(dawn, "camera", "eye")
  let day_eye = frame_numbers(day, "camera", "eye")
  let night_eye = frame_numbers(night, "camera", "eye")
  assert_true((dawn_eye[0] - day_eye[0]).abs() > 0.1)
  assert_true((day_eye[0] - night_eye[0]).abs() > 0.05)
  let dawn_fog = frame_scalar(dawn, "light", "fogDensity")
  let night_fog = frame_scalar(night, "light", "fogDensity")
  assert_true(night_fog > dawn_fog)
  guard dawn
    is {
      "palette": Object(dawn_pal),
      "water": Object(dawn_water),
      "sun": Object(dawn_sun),
      ..
    } else {
    fail("missing dawn keys")
  }
  guard night
    is {
      "palette": Object(night_pal),
      "water": Object(night_water),
      "sun": Object(night_sun),
      ..
    } else {
    fail("missing night keys")
  }
  assert_true(dawn_pal["skyTop"].stringify() != night_pal["skyTop"].stringify())
  assert_true(
    dawn_water["shallow"].stringify() != night_water["shallow"].stringify(),
  )
  assert_true(
    dawn_sun["intensity"].stringify() != night_sun["intensity"].stringify(),
  )
  for
    point in [
      frame_numbers(dawn, "camera", "eye"),
      frame_numbers(dawn, "camera", "target"),
      frame_numbers(dawn, "light", "keyDir"),
      frame_numbers(dawn, "light", "ambient"),
      frame_numbers(dawn, "water", "deep"),
      frame_numbers(dawn, "water", "shallow"),
    ] {
    assert_eq(point.length(), 3)
    for v in point {
      assert_true(v.is_finite())
    }
  }
}

///|
test "reduced motion ignores time and pointer but keeps mode response" {
  let a = parse_json_text(
    @showcase.showcase_frame(400.0, 0, 0, 0.0, 0.8, -0.6, true),
  )
  let b = parse_json_text(
    @showcase.showcase_frame(9300.0, 0, 0, 0.0, -0.9, 0.7, true),
  )
  assert_eq(
    frame_numbers(a, "camera", "eye"),
    frame_numbers(b, "camera", "eye"),
  )
  assert_eq(
    frame_numbers(a, "camera", "target"),
    frame_numbers(b, "camera", "target"),
  )
  let water_time_a = frame_scalar(a, "water", "time")
  let water_time_b = frame_scalar(b, "water", "time")
  assert_eq(water_time_a, 0.0)
  assert_eq(water_time_b, 0.0)
  let night_reduced = parse_json_text(
    @showcase.showcase_frame(400.0, 0, 2, 1.0, -0.9, 0.7, true),
  )
  let night_direct = parse_json_text(
    @showcase.showcase_frame(7300.0, 2, 2, 0.0, 0.8, -0.5, true),
  )
  for key in ["fogDensity", "keyIntensity"] {
    assert_eq(
      frame_scalar(night_reduced, "light", key),
      frame_scalar(night_direct, "light", key),
    )
    assert_true(
      frame_scalar(night_reduced, "light", key) != frame_scalar(a, "light", key),
    )
  }
  for key in ["keyDir", "keyColor", "ambient", "fogColor"] {
    assert_eq(
      frame_numbers(night_reduced, "light", key),
      frame_numbers(night_direct, "light", key),
    )
    assert_true(
      frame_numbers(night_reduced, "light", key) !=
      frame_numbers(a, "light", key),
    )
  }
  let a_target = frame_numbers(a, "camera", "target")
  let n_target = frame_numbers(night_reduced, "camera", "target")
  assert_true(a_target[0] != n_target[0] || a_target[1] != n_target[1])
  let moving_a = @showcase.showcase_frame(400.0, 2, 2, 0.0, 0.0, 0.0, false)
  let moving_b = @showcase.showcase_frame(9300.0, 2, 2, 0.0, 0.0, 0.0, false)
  assert_true(moving_a != moving_b)
}

///|
test "mix transitions change palette and light continuously" {
  let mid = parse_json_text(
    @showcase.showcase_frame(0.0, 0, 1, 0.5, 0.0, 0.0, true),
  )
  let dawn = parse_json_text(
    @showcase.showcase_frame(0.0, 0, 0, 0.0, 0.0, 0.0, true),
  )
  let day = parse_json_text(
    @showcase.showcase_frame(0.0, 1, 1, 0.0, 0.0, 0.0, true),
  )
  let mid_pal = frame_numbers(mid, "water", "shallow")
  let dawn_pal = frame_numbers(dawn, "water", "shallow")
  let day_pal = frame_numbers(day, "water", "shallow")
  for i in 0..<3 {
    assert_true(mid_pal[i] > dawn_pal[i].min(day_pal[i]))
    assert_true(mid_pal[i] < dawn_pal[i].max(day_pal[i]))
  }
}

///|
test "layers keep pines visible, rooted and clear of the boat" {
  let text = @showcase.showcase_layers(1200.0, 0, 0, 0.0, 0.0, 0.0, true)
  let again = @showcase.showcase_layers(8800.0, 0, 0, 0.0, 0.8, -0.7, true)
  assert_eq(text, again)
  let moving = @showcase.showcase_layers(1200.0, 0, 0, 0.0, 0.0, 0.0, false)
  let moving_later = @showcase.showcase_layers(
    5200.0, 0, 0, 0.0, 0.0, 0.0, false,
  )
  assert_true(moving != moving_later)
  let root = parse_json_text(text)
  guard root
    is {
      "width": Number(width, ..),
      "height": Number(height, ..),
      "layers": Array(layers),
      ..
    } else {
    fail("layers shape mismatch")
  }
  assert_eq(width.to_int(), 1600)
  assert_eq(height.to_int(), 900)
  assert_true(layers.length() > 150)
  assert_true(layers.length() < 520)

  let ids : Set[String] = Set([])
  for layer in layers {
    guard layer
      is { "id": String(id), "points": Array(points), "fill": Array(fill), .. } else {
      fail("layer shape mismatch")
    }
    assert_true(ids.insert_and_check(id))
    guard fill is [Number(r, ..), Number(g, ..), Number(b, ..), Number(a, ..)] else {
      fail("layer fill must have four numbers")
    }
    for channel in [r, g, b, a] {
      assert_true(channel >= 0.0 && channel <= 1.0)
    }
    assert_true(points.length() >= 3)
    for point in points {
      guard point is [Number(x, ..), Number(y, ..)] else {
        fail("point must be [x,y]")
      }
      assert_true(x >= 0.0 && x <= 1.0)
      assert_true(y >= 0.0 && y <= 1.0)
    }
  }

  let mut fore_trees = 0
  let mut fore_roots = 0
  let mut island_trees = 0
  let mut snow_caps = 0
  let mut bad_snow = 0
  let mut reed_tufts = 0
  let mut reed_blades = 0
  let mut boat_sail = false
  let mut boat_contact = false
  for layer in layers {
    guard layer is { "id": String(id), "points": Array(points), .. } else {
      fail("layer shape mismatch")
    }
    let mut min_x = 1.0
    let mut max_x = 0.0
    let mut first_y = 0.0
    let mut is_first = true
    for point in points {
      guard point is [Number(x, ..), Number(y, ..)] else { fail("point") }
      if is_first {
        first_y = y
        is_first = false
      }
      min_x = min_x.min(x)
      max_x = max_x.max(x)
    }
    if id.has_prefix("fir-fore-") {
      if id.contains("-root-") {
        fore_roots += 1
      } else {
        fore_trees += 1
        assert_true(max_x < 0.30 || min_x > 0.70)
      }
    }
    if id.has_prefix("fir-island-") {
      island_trees += 1
    }
    if id.has_prefix("snow-") {
      if id.contains("-cap-") {
        snow_caps += 1
      } else {
        bad_snow += 1
      }
    }
    if id.has_prefix("reeds-") {
      if id.contains("-tuft-") {
        reed_tufts += 1
        assert_true(first_y > 0.68)
      } else {
        reed_blades += 1
      }
    }
    if id == "boat-sail-main" {
      boat_sail = true
    }
    if id == "boat-water-contact" {
      boat_contact = true
    }
  }
  assert_true(fore_trees >= 4)
  assert_true(fore_roots >= 4)
  assert_true(island_trees >= 8)
  assert_true(snow_caps >= 2)
  assert_eq(bad_snow, 0)
  assert_true(reed_tufts >= 12)
  assert_true(reed_blades >= 36)
  assert_true(boat_sail)
  assert_true(boat_contact)
}

///|
test "invalid inputs are clamped to finite scene values" {
  let root = parse_json_text(
    @showcase.showcase_frame(-50.0, 99, 9, 3.0, 12.0, -9.0, false),
  )
  guard root
    is {
      "mode": Number(mode, ..),
      "mix": Number(mix, ..),
      "camera": Object(camera),
      ..
    } else {
    fail("frame shape mismatch")
  }
  assert_eq(mode.to_int(), 2)
  assert_eq(mix, 1.0)
  assert_true(camera.contains("eye"))
  let layers = parse_json_text(
    @showcase.showcase_layers(0.0, -4, 9, -2.0, 5.0, 5.0, true),
  )
  guard layers is { "layers": Array(ls), .. } else { fail("layers") }
  assert_true(ls.length() > 0)
}
