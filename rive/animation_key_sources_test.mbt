///|
fn mk_obj(
  kind : Int32,
  props : Array[(Int32, @rive.RivValue)],
) -> @rive.RivObject {
  let map : Map[Int32, @rive.RivValue] = Map([])
  for pair in props {
    map[pair.0] = pair.1
  }
  { kind, props: map, }
}

///|
test "animations_with_key_sources aligns interleaved, reversed, duplicate-frame, and truncated tracks" {
  let objects : Array[@rive.RivObject] = [
    mk_obj(1, [(7, Float32(200.0)), (8, Float32(200.0))]),
    mk_obj(3, []),
    mk_obj(31, [(55, Text("first")), (56, Uint(60U)), (57, Uint(60U))]),
    mk_obj(25, [(51, Uint(1U))]),
    mk_obj(26, [(53, Uint(14U))]),
    mk_obj(30, [(67, Uint(0U)), (68, Uint(1U)), (70, Float32(10.0))]),
    mk_obj(30, [
      (67, Uint(60U)),
      (68, Uint(1U)),
      (69, Uint(999U)),
      (70, Float32(20.0)),
    ]),
    mk_obj(25, [(51, Uint(1U))]),
    mk_obj(26, [(53, Uint(13U))]),
    mk_obj(30, [(67, Uint(60U)), (68, Uint(1U)), (70, Float32(300.0))]),
    mk_obj(30, [(67, Uint(10U)), (68, Uint(1U)), (70, Float32(100.0))]),
    mk_obj(30, [(67, Uint(10U)), (68, Uint(1U)), (70, Float32(200.0))]),
    mk_obj(53, [(55, Text("SM"))]),
    mk_obj(57, []),
    mk_obj(31, [(55, Text("second")), (56, Uint(60U)), (57, Uint(60U))]),
    mk_obj(25, [(51, Uint(1U))]),
    mk_obj(26, [(53, Uint(13U))]),
    mk_obj(30, [(67, Uint(0U)), (68, Uint(0U)), (70, Float32(42.0))]),
  ]
  let file : @rive.RivFile = {
    major: 7,
    minor: 0,
    file_id: 0UL,
    toc: Map([]),
    objects,
  }
  let plain = @rive.animations(file)
  let (clips, sources) = @rive.animations_with_key_sources(file)
  assert_eq(clips, plain)
  assert_eq(clips.length(), 2)
  assert_eq(sources.length(), 2)

  // Clip 0 kept only the surviving KeyedObject (track 0 = prop 13), sorted
  // stably so duplicate frame 10 keeps source order [10, 11], then frame 60 [9].
  assert_eq(clips[0].tracks.length(), 1)
  assert_eq(clips[0].tracks[0].property, 13)
  assert_eq(sources[0], [[10, 11, 9]])
  assert_eq(clips[0].tracks[0].keys[0].value, @rive.Float32(100.0))
  assert_eq(clips[0].tracks[0].keys[1].value, @rive.Float32(200.0))
  assert_eq(clips[0].tracks[0].keys[2].value, @rive.Float32(300.0))

  // Clip 1 after interleaved StateMachine still maps cleanly to source index 17.
  assert_eq(clips[1].tracks.length(), 1)
  assert_eq(sources[1], [[17]])
  assert_eq(clips[1].tracks[0].keys[0].value, @rive.Float32(42.0))
}

///|
test "sample_with resolves endpoints without mutating or copying the track" {
  let track : @rive.Track = {
    target: 1,
    property: 13,
    keys: [
      @rive.Key::new(0, Float32(1.0), interpolation=Linear),
      @rive.Key::new(10, Float32(2.0), interpolation=Hold),
      @rive.Key::new(
        20,
        Float32(3.0),
        interpolation=Cubic,
        interpolator=Some(CubicValue(x1=0.0, y1=50.0, x2=1.0, y2=100.0)),
      ),
      @rive.Key::new(30, Float32(4.0)),
    ],
  }
  let overrides : Array[Double] = [10.0, 50.0, 20.0, 120.0]
  let calls : Ref[Int32] = Ref(0)
  let resolve = fn(idx : Int32, _v : @rive.RivValue) -> @rive.RivValue {
    calls.val += 1
    @rive.Float32(overrides[idx])
  }
  // Midpoint of linear segment [0, 10] resolves keys 0 and 1: (10 + 50) / 2 = 30.
  assert_eq(@rive.sample_with(track, 5.0, resolve), Some(@rive.Float32(30.0)))
  assert_eq(calls.val, 2)
  // Hold segment [10, 20] only resolves key 1 and skips key 2.
  calls.val = 0
  assert_eq(@rive.sample_with(track, 15.0, resolve), Some(@rive.Float32(50.0)))
  assert_eq(calls.val, 1)
  // CubicValue segment [20, 30] uses resolved endpoints (20 -> 120), not authored (3 -> 4).
  match @rive.sample_with(track, 25.0, resolve) {
    Some(@rive.Float32(v)) => assert_true(v > 50.0 && v < 100.0)
    _ => fail("expected Float32 from CubicValue segment")
  }
  // Original track values and plain sample() stay untouched.
  assert_eq(@rive.sample(track, 5.0), Some(@rive.Float32(1.5)))
}
