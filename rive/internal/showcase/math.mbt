///|
type Vec2 = (Double, Double)

///|
type Vec3 = (Double, Double, Double)

///|
fn clamp01(x : Double) -> Double {
  if x < 0.0 {
    0.0
  } else if x > 1.0 {
    1.0
  } else {
    x
  }
}

///|
fn clamp_unit(x : Double) -> Double {
  if x < -1.0 {
    -1.0
  } else if x > 1.0 {
    1.0
  } else {
    x
  }
}

///|
fn lerp(a : Double, b : Double, t : Double) -> Double {
  if t <= 0.0 {
    a
  } else if t >= 1.0 {
    b
  } else {
    a + (b - a) * t
  }
}

///|
fn ease_out_cubic(t : Double) -> Double {
  let inv = 1.0 - clamp01(t)
  1.0 - inv * inv * inv
}

///|
fn hash01(n : Int32) -> Double {
  let x = @math.sin(n.to_double() * 12.9898 + 78.233) * 43758.5453
  x - @math.floor(x)
}

///|
fn vadd(a : Vec3, b : Vec3) -> Vec3 {
  (a.0 + b.0, a.1 + b.1, a.2 + b.2)
}

///|
fn vsub(a : Vec3, b : Vec3) -> Vec3 {
  (a.0 - b.0, a.1 - b.1, a.2 - b.2)
}

///|
fn vscale(a : Vec3, s : Double) -> Vec3 {
  (a.0 * s, a.1 * s, a.2 * s)
}

///|
fn vdot(a : Vec3, b : Vec3) -> Double {
  a.0 * b.0 + a.1 * b.1 + a.2 * b.2
}

///|
fn vcross(a : Vec3, b : Vec3) -> Vec3 {
  (a.1 * b.2 - a.2 * b.1, a.2 * b.0 - a.0 * b.2, a.0 * b.1 - a.1 * b.0)
}

///|
fn vlength(a : Vec3) -> Double {
  vdot(a, a).sqrt()
}

///|
fn vnormalize(a : Vec3) -> Vec3 {
  let l = vlength(a)
  if l < 1.0e-9 {
    (0.0, 1.0, 0.0)
  } else {
    (a.0 / l, a.1 / l, a.2 / l)
  }
}

///|
fn vlerp(a : Vec3, b : Vec3, t : Double) -> Vec3 {
  (lerp(a.0, b.0, t), lerp(a.1, b.1, t), lerp(a.2, b.2, t))
}

///|
fn rotate_x(p : Vec3, a : Double) -> Vec3 {
  let c = @math.cos(a)
  let s = @math.sin(a)
  (p.0, p.1 * c - p.2 * s, p.1 * s + p.2 * c)
}

///|
fn rotate_y(p : Vec3, a : Double) -> Vec3 {
  let c = @math.cos(a)
  let s = @math.sin(a)
  (p.0 * c + p.2 * s, p.1, -p.0 * s + p.2 * c)
}

///|
fn rotate_z(p : Vec3, a : Double) -> Vec3 {
  let c = @math.cos(a)
  let s = @math.sin(a)
  (p.0 * c - p.1 * s, p.0 * s + p.1 * c, p.2)
}

///|
fn clamp_mode(mode : Int32) -> Int32 {
  if mode < 0 {
    0
  } else if mode > 2 {
    2
  } else {
    mode
  }
}

///|
fn rgb8(r : Double, g : Double, b : Double) -> Array[Double] {
  [r / 255.0, g / 255.0, b / 255.0]
}

///|
fn blend_rgb(a : Array[Double], b : Array[Double], t : Double) -> Array[Double] {
  [lerp(a[0], b[0], t), lerp(a[1], b[1], t), lerp(a[2], b[2], t)]
}

///|
fn rgba(rgb : Array[Double], alpha : Double) -> Array[Double] {
  [rgb[0], rgb[1], rgb[2], alpha]
}
