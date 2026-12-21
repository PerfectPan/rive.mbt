///|
/// A minimal Rive 7 file with a rectangle, two poses and one direct blend.
/// Inlining the wire data keeps the same public API test portable to Wasm-GC.
fn mix_file() -> Bytes raise {
  let header = "52495645070000001700"
  let artboard = "0104034d6978070000c8420800007042ec010000"
  let rectangle = "0305000d0000a0410e0000f04100" +
    "070501140000404115000040411f0000000000" +
    "1405010012050325ff527bff00"
  let left = "1f37044c656674383c393c3b0100193301001a350d001e43004401460000a04100"
  let right = "1f37055269676874383c393c3b0100193301001a350d001e43004401460000a04200"
  let machine = "3537034d697800388a0101588c01000000000039004900" +
    "4da50100a9020000c842aa0201004da50101a80100003e003f0041970100004000"
  @hex.decode(header + artboard + rectangle + left + right + machine)
}

///|
test "players sharing one file isolate clocks and direct blend poses" {
  let movie = @player.load(mix_file())
  let a = movie.play(machine=0)
  let b = movie.play(machine=0)
  a.input(0, 25.0)
  a.advance(0.25)
  let saved = a.picture()
  // The left pose has a fixed 100% weight. The right one mixes on top.
  assert_eq(saved.contributions[0].weight, 1.0)
  assert_eq(saved.contributions[1].weight, 0.25)
  assert_eq(saved.draws[0].transform.x, 35.0)
  assert_eq(saved.frames[0], 15.0)
  assert_eq(b.picture().frames[0], 0.0)
  assert_eq(b.picture().draws[0].transform.x, 20.0)
  b.input(0, 100.0)
  b.seek(0.5)
  assert_eq(b.picture().draws[0].transform.x, 80.0)
  assert_eq(a.picture().draws[0].transform.x, 35.0)
  a.input(0, 50.0)
  assert_eq(a.picture().draws[0].transform.x, 50.0)
  assert_eq(saved.inputs[0], 25.0)
  assert_eq(saved.contributions[1].weight, 0.25)
}
