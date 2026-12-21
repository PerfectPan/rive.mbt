///|
/// A small board encoded locally, with one green rectangle centered at (32, 20).
test "a static board yields one transformed contour without a running clock" {
  let bytes = @hex.decode(
    "52495645070000001700" +
    "010700008042080000204200" +
    "0305000d000000420e0000a04100" +
    "0705011400002041150000004100" +
    "140501001205032500ff00ff00",
  )
  let movie = @player.load(bytes)
  let player = movie.play()
  let pic = player.picture()
  assert_eq(pic.draws.length(), 1)
  assert_eq(pic.clips.length(), 0)
  let draw = pic.draws[0]
  assert_eq(draw.transform.x, 32.0)
  assert_eq(draw.transform.y, 20.0)
  assert_eq(draw.paths.length(), 1)
  assert_true(draw.paths[0].closed)
  assert_eq(draw.paths[0].segments[0], [-5.0, -4.0])
  assert_eq(draw.paints[0].stops[0].argb, 0xff00ff00U)
}
