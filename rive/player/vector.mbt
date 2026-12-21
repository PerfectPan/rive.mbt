///|
/// Extract the root vector draws before applying any animation, with artboard,
/// node and shape opacities set to one. Local contours, authored transforms,
/// paints and paint-specific path overrides are retained. Compilers can use these
/// contours as geometry sources. Nested scenes, text and images
/// require their own runtime and are excluded. Fails for an unknown artboard.
pub fn Movie::vector_geometry(
  self : Movie,
  board~ : Int32 = 0,
) -> Array[Draw] raise {
  guard self.boards.get(board) is Some(b) else { fail("unknown artboard") }
  let frame = b.frame.instantiate()
  for i, obj in frame.objects {
    if obj.kind is (1 | 2 | 3) {
      frame.pose[(i, 18)] = @rive.Float32(1.0)
    }
  }
  let draws : Array[Draw] = []
  display_artboard(
    frame,
    [],
    Map([]),
    identity(),
    1.0,
    [],
    true,
    None,
    draws,
    [],
    order=b.order,
  )
  draws.filter(d => {
    d.id >= 0 && d.text is None && d.image is None && d.surface is None
  })
}
