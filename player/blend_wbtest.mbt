///|
fn write_keyed_x(buf : Array[Byte], target : UInt32, x : Double) -> Unit {
  img_write_varuint(buf, 31U)
  img_write_varuint(buf, 55U)
  img_write_str(buf, "Pose")
  img_write_varuint(buf, 56U)
  img_write_varuint(buf, 60U)
  img_write_varuint(buf, 57U)
  img_write_varuint(buf, 60U)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 25U)
  img_write_varuint(buf, 51U)
  img_write_varuint(buf, target)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 26U)
  img_write_varuint(buf, 53U)
  img_write_varuint(buf, 13U)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 30U)
  img_write_varuint(buf, 67U)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 68U)
  img_write_varuint(buf, 1U)
  img_write_varuint(buf, 70U)
  img_write_f32(buf, x)
  img_write_varuint(buf, 0U)
}

///|
test "empty BlendAnimation1D source participates in weights without playing another clip or crashing" {
  // Artboard with 1 rect at x=20 and 1 clip moving it to x=120.
  // BlendState1DInput (driver=input 0) has: empty (no 165) @ 0, clip 0 @ 100, with reset=true.
  let buf = img_header()
  img_add_artboard(buf, 200.0, 100.0)
  img_add_rect_shape(buf, 0U, 1U, 20.0, 50.0, 20.0, 20.0)
  write_keyed_x(buf, 1U, 120.0)

  // StateMachine (53) + Number input (56, initial=0) + Layer (57)
  img_write_varuint(buf, 53U)
  img_write_varuint(buf, 55U)
  img_write_str(buf, "SM")
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 56U)
  img_write_varuint(buf, 138U)
  img_write_str(buf, "mix")
  img_write_varuint(buf, 140U)
  img_write_f32(buf, 0.0)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 57U)
  img_write_varuint(buf, 0U)
  // Entry (63) -> state 1
  img_write_varuint(buf, 63U)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 65U)
  img_write_varuint(buf, 151U)
  img_write_varuint(buf, 1U)
  img_write_varuint(buf, 0U)
  // BlendState1DInput (76, driver=0, reset flag=2)
  img_write_varuint(buf, 76U)
  img_write_varuint(buf, 167U)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 536U)
  img_write_varuint(buf, 2U)
  img_write_varuint(buf, 0U)
  // Source 0: BlendAnimation1D (75) with omitted 165 at threshold 0
  img_write_varuint(buf, 75U)
  img_write_varuint(buf, 166U)
  img_write_f32(buf, 0.0)
  img_write_varuint(buf, 0U)
  // Source 1: BlendAnimation1D (75) with clip=0 at threshold 100
  img_write_varuint(buf, 75U)
  img_write_varuint(buf, 165U)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 166U)
  img_write_f32(buf, 100.0)
  img_write_varuint(buf, 0U)

  let movie = load(Bytes::from_array(buf))
  assert_eq(movie.info.boards[0].machines[0].inputs[0].range, [0.0, 100.0])
  let p = movie.play(machine=0)
  // At input=0 (empty source): stays at authored x=20, never plays clip 0 at weight 1.
  let p0 = p.picture()
  rig_near(p0.draws[0].transform.x, 20.0, 1.0e-5)
  assert_eq(p0.contributions.length(), 1)
  assert_eq(p0.contributions[0].clip, 0)
  rig_near(p0.contributions[0].weight, 0.0, 1.0e-5)
  // At input=50 (halfway between empty and clip 0): blends 50% -> x=70.
  p.input(0, 50.0)
  let p50 = p.picture()
  rig_near(p50.draws[0].transform.x, 70.0, 1.0e-5)
  rig_near(p50.contributions[0].weight, 0.5, 1.0e-5)
  // At input=100: full clip 0 -> x=120.
  p.input(0, 100.0)
  rig_near(p.picture().draws[0].transform.x, 120.0, 1.0e-5)
}

///|
test "explicit out-of-range BlendAnimation clip is still rejected" {
  let buf = img_header()
  img_add_artboard(buf, 100.0, 100.0)
  img_add_rect_shape(buf, 0U, 1U, 20.0, 20.0, 10.0, 10.0)
  write_keyed_x(buf, 1U, 80.0)
  img_write_varuint(buf, 53U)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 56U)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 57U)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 63U)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 65U)
  img_write_varuint(buf, 151U)
  img_write_varuint(buf, 1U)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 76U)
  img_write_varuint(buf, 167U)
  img_write_varuint(buf, 0U)
  img_write_varuint(buf, 0U)
  // Explicit invalid animationId=99 (only 1 clip exists) must fail!
  img_write_varuint(buf, 75U)
  img_write_varuint(buf, 165U)
  img_write_varuint(buf, 99U)
  img_write_varuint(buf, 166U)
  img_write_f32(buf, 50.0)
  img_write_varuint(buf, 0U)

  let err = try {
    ignore(load(Bytes::from_array(buf)))
    ""
  } catch {
    e => e.to_string()
  }
  assert_true(err.contains("invalid blend animation"))
}
