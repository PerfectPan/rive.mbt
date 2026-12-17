///|
fn follow_parent(id : Int32) -> (Int32, @rive.RivValue) {
  (5, @rive.Uint(id.reinterpret_as_uint()))
}

///|
fn text_path_board(
  paths : Array[@rive.RivObject],
  target~ : Int32 = 1,
  count~ : Int32 = 1,
) -> (Board, Int32) raise {
  let objects = [
    txt_obj(1, [(7, @rive.Float32(420.0)), (8, @rive.Float32(260.0))]),
    txt_obj(3, [follow_parent(0)]),
    ..paths,
  ]
  let text = objects.length()
  objects.push(txt_obj(134, [follow_parent(0)]))
  objects.push(txt_obj(159, [follow_parent(text)]))
  for _ in 0..<count {
    let modifier = txt_obj(547, [follow_parent(text + 1)])
    if target >= 0 {
      modifier.props[778] = @rive.Uint(target.reinterpret_as_uint())
    }
    objects.push(modifier)
  }
  (board_from(objects, []), text + 2)
}

///|
fn followed(
  f : Frame,
  id : Int32,
  text~ : Matrix = identity(),
  worlds~ : Map[Int32, Matrix] = {},
) -> TextFollowPathDraw {
  f.text_follow_path(id, text, worlds, {})
}

///|
fn followed_lines(count : Int32) -> Array[@rive.RivObject] {
  let paths : Array[@rive.RivObject] = []
  for i in 0..<count {
    let path = paths.length() + 2
    paths.push(txt_obj(16, [follow_parent(1)]))
    for x in [4 * i, 4 * i + 1] {
      paths.push(
        txt_obj(5, [follow_parent(path), (24, @rive.Float32(x.to_double()))]),
      )
    }
  }
  paths
}

///|
test "directed samples use the solved path transform in text space" {
  let (board, id) = text_path_board(followed_lines(1))
  let f = board.frame
  f.pose[(1, 16)] = @rive.Float32(100.0)
  f.pose[(1, 14)] = @rive.Float32(87.0)
  f.pose[(2, 13)] = @rive.Float32(0.25)
  let text = { ..identity(), x: 40.0, y: 25.0, }
  let line = followed(f, id, text~)
  assert_true(line.orient && !line.radial && !line.wrap)
  assert_eq(line.strength, 1.0)
  assert_eq(line.length, 100.0)
  assert_eq(line.spans[0].samples, [(-15.0, 62.0, 0.0), (85.0, 62.0, 0.0)])
  let worlds = Map([(2, { ..identity(), x: 120.0, y: 110.0, })])
  let moved = followed(f, id, text~, worlds~)
  assert_eq(moved.spans[0].samples[0], (80.0, 85.0, 0.0))
  let turn = rotation_scale(@math.PI / 2, 1, 1, 40, 25)
  let rotated = followed(f, id, text=turn)
  let (x, y, angle) = rotated.spans[0].samples[0]
  rig_near(x, 62.0, 1.0e-6)
  rig_near(y, 15.0, 1.0e-6)
  rig_near(angle, -@math.PI / 2, 1.0e-6)
}

///|
test "a cubic arch is measured and sampled by arc length" {
  // The two handles meet at (40, -60). At tolerance 0.1 the reference
  // uses 24 chords, a little shorter than the continuous arc (123.30245).
  let reach = pt(40, 60).length()
  let (board, id) = text_path_board([
    txt_obj(16, [follow_parent(1)]),
    txt_obj(6, [
      follow_parent(2),
      (86, @rive.Float32(@math.atan2(-60, 40))),
      (87, @rive.Float32(reach)),
    ]),
    txt_obj(6, [
      follow_parent(2),
      (24, @rive.Float32(80.0)),
      (84, @rive.Float32(@math.atan2(-60, -40))),
      (85, @rive.Float32(reach)),
    ]),
  ])
  let arch = followed(board.frame, id)
  rig_near(arch.length, 123.26420991, 1.0e-6)
  let samples = arch.spans[0].samples
  assert_true(samples.length() >= 100 && samples.length() <= 256)
  let half = samples[samples.length() / 2]
  rig_near(half.0, 40.0, 0.6)
  rig_near(half.1, -45.0, 0.3)
  rig_near(half.2, 0.0, 0.05)
  rig_near(samples[0].2, @math.atan2(-60, 40), 1.0e-6)
  rig_near(samples[samples.length() - 1].2, @math.atan2(60, 40), 1.0e-6)
  for i in 1..<samples.length() {
    assert_true(samples[i - 1].2 < samples[i].2)
  }
}

///|
test "a closed path wraps only across its whole range" {
  let (board, id) = text_path_board([
    txt_obj(7, [
      follow_parent(1),
      (20, @rive.Float32(100.0)),
      (21, @rive.Float32(60.0)),
    ]),
  ])
  let f = board.frame.instantiate()
  let full = followed(f, id)
  assert_true(full.wrap)
  assert_eq(full.length, 320.0)
  assert_eq(full.spans[3].end_distance, 320.0)
  rig_near(full.spans[3].samples[1].2, -@math.PI / 2, 1.0e-6)
  for
    (start, end, offset, low, high, wraps) in [
      (0.2, 0.8, 0.0, 0.2, 0.8, false),
      (0.9, 0.1, 0.5, 0.6, 1.4, false),
      (0.1, 0.9, -0.25, 0.85, 1.65, false),
      (-0.5, 1.5, 0.0, 0.0, 1.0, true),
    ] {
    f.pose[(id, 783)] = @rive.Float32(start)
    f.pose[(id, 784)] = @rive.Float32(end)
    f.pose[(id, 786)] = @rive.Float32(offset)
    let result = followed(f, id)
    rig_near(result.from, low, 1.0e-6)
    rig_near(result.to, high, 1.0e-6)
    assert_eq(result.wrap, wraps)
  }
}

///|
test "pose edits affect only the current text instance" {
  let (board, id) = text_path_board(followed_lines(1))
  let live = board.frame.instantiate()
  let peer = board.frame.instantiate()
  live.pose[(id, 779)] = @rive.Flag(true)
  live.pose[(id, 782)] = @rive.Flag(false)
  live.pose[(id, 785)] = @rive.Float32(0.4)
  live.pose[(id, 786)] = @rive.Float32(0.5)
  let path = followed(live, id)
  assert_true(path.radial && !path.orient)
  assert_eq((path.from, path.to, path.strength), (0.5, 1.5, 0.4))
  assert_eq(followed(live, id).spans[0].samples, path.spans[0].samples)
  assert_eq(followed(peer, id).from, 0.0)
}

///|
test "an invalid target is diagnosed and a degenerate transform is inert" {
  for target in [-1, 0, 3, 999] {
    let (board, id) = text_path_board(followed_lines(1), target~)
    assert_eq(board.info.warnings, ["TextFollowPathModifier"])
    let path = followed(board.frame, id)
    assert_eq(path.length, 0.0)
    assert_true(path.spans.is_empty())
  }
  let (flat, id) = text_path_board([
    txt_obj(16, [follow_parent(1)]),
    txt_obj(5, [follow_parent(2)]),
  ])
  assert_true(followed(flat.frame, id).spans.is_empty())
  let (board, id) = text_path_board(followed_lines(1))
  let singular = { ..identity(), a: 0.0, }
  assert_eq(followed(board.frame, id, text=singular).length, 0.0)
}

///|
test "dense contours are sampled without exceeding the budget" {
  for n in [128, 129] {
    let segments = Array::makei(n + 1, i => {
      [2.0 * i.to_double(), if i % 2 == 0 { 0.0 } else { 40.0 }]
    })
    let (measured, length) = measure_follow_contours(
      [{ segments, closed: false, }],
      tolerance=0.1,
    )
    let spans = text_path_spans(measured, length)
    let count = spans.fold(init=0, (sum, s) => sum + s.samples.length())
    assert_true(count <= 256 && count > 200)
    assert_eq(spans.length(), if n == 128 { 128 } else { 1 })
    // Every sample belongs to the triangular wave with period four.
    for span in spans {
      for (x, y, _) in span.samples {
        rig_near(y, 40.0 - 20.0 * (x % 4.0 - 2.0).abs(), 1.0e-6)
      }
    }
    assert_eq(spans[spans.length() - 1].end_distance, length)
  }
}

///|
test "disconnected contours stay separate or the entire modifier is inert" {
  let (board, id) = text_path_board(followed_lines(128))
  let line = followed(board.frame, id)
  assert_eq(line.spans.length(), 128)
  assert_eq(line.spans[0].samples[1].0, 1.0)
  assert_eq(line.spans[1].samples[0].0, 4.0)
  assert_eq(line.spans[127].end_distance, 128.0)
  let (crowded, id) = text_path_board(followed_lines(129))
  assert_eq(crowded.info.warnings, ["TextFollowPathModifier"])
  assert_eq(followed(crowded.frame, id).length, 0.0)
}

///|
test "repeated references cannot multiply the board's sample budget without bound" {
  let (board, id) = text_path_board(followed_lines(1), count=257)
  assert_eq(board.info.warnings, ["TextFollowPathModifier"])
  assert_eq(followed(board.frame, id + 255).length, 1.0)
  assert_true(followed(board.frame, id + 256).spans.is_empty())
}
