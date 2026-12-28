///|
priv struct CameraPose {
  eye : Vec3
  target : Vec3
  up : Vec3
  fov : Double
  near : Double
  far : Double
}

///|
priv struct BoatPose {
  x : Double
  y : Double
  z : Double
  roll : Double
  pitch : Double
  yaw : Double
  sail : Double
}

///|
fn pal_color(p : Map[String, Array[Double]], key : String) -> Array[Double] {
  match p.get(key) {
    Some(c) => c
    None => [0.0, 0.0, 0.0]
  }
}

///|
fn palette_json(p : Map[String, Array[Double]]) -> Json {
  let o : Map[String, Json] = Map([])
  for key, rgb in p {
    o[key] = @json.to_json(rgb)
  }
  Json::object(o)
}

///|
fn vec_json(v : Vec3) -> Json {
  @json.to_json([v.0, v.1, v.2])
}

///|
fn rgb_json(p : Map[String, Array[Double]], key : String) -> Json {
  @json.to_json(pal_color(p, key))
}

///|
fn camera_pose(
  time_ms : Double,
  look : Look,
  pointer_x : Double,
  pointer_y : Double,
  reduced : Bool,
) -> CameraPose {
  let time = if time_ms.is_finite() { time_ms.max(0.0) } else { 0.0 }
  let sec = if reduced { 0.0 } else { time / 1000.0 }
  let intro = if reduced { 1.0 } else { ease_out_cubic(clamp01(time / 2600.0)) }
  let behind = 1.0 - intro
  let drift_x = if reduced { 0.0 } else { @math.sin(sec * 0.10) * 0.20 }
  let drift_y = if reduced { 0.0 } else { @math.cos(sec * 0.075) * 0.07 }
  let drift_z = if reduced { 0.0 } else { @math.sin(sec * 0.065 + 0.6) * 0.14 }
  let px = if reduced { 0.0 } else { pointer_x }
  let py = if reduced { 0.0 } else { pointer_y }
  let eye = (
    look.eye.0 + behind * 2.1 + drift_x + px * 0.42,
    look.eye.1 + behind * 1.15 + drift_y - py * 0.15,
    look.eye.2 + behind * 3.4 + drift_z,
  )
  let target = (
    look.target.0 + behind * 0.35 + drift_x * 0.22 + px * 0.11,
    look.target.1 - behind * 0.15 + drift_y * 0.25 - py * 0.045,
    look.target.2 - behind * 0.35,
  )
  { eye, target, up: (0.0, 1.0, 0.0), fov: 38.0, near: 0.1, far: 90.0, }
}

///|
fn boat_pose_for(look : Look, reduced : Bool, sec : Double) -> BoatPose {
  let bobbing = if reduced { 0.0 } else { 1.0 }
  let x = look.boat_x +
    (if reduced { 0.0 } else { @math.sin(sec * 0.21) * 0.14 })
  let y = 0.025 + bobbing * @math.sin(sec * 0.9) * 0.048
  let z = -0.75 + bobbing * @math.cos(sec * 0.17) * 0.09
  let roll = 0.028 + bobbing * @math.sin(sec * 0.72) * 0.042
  let pitch = 0.012 + bobbing * @math.sin(sec * 0.58) * 0.025
  let yaw = -0.36 + bobbing * @math.sin(sec * 0.16) * 0.045
  let sail = 1.0 + bobbing * @math.sin(sec * 1.15) * 0.12
  { x, y, z, roll, pitch, yaw, sail, }
}

///|
fn boat_local_point(p : Vec3, pose : BoatPose) -> Vec3 {
  let q = rotate_x(p, pose.roll)
  let q = rotate_z(q, pose.pitch)
  let q = rotate_y(q, pose.yaw)
  (q.0 + pose.x, q.1 + pose.y, q.2 + pose.z)
}

///|
fn frame_camera_json(cam : CameraPose) -> Json {
  Json::object({
    "eye": vec_json(cam.eye),
    "target": vec_json(cam.target),
    "up": vec_json(cam.up),
    "fovDeg": Json::number(cam.fov),
    "near": Json::number(cam.near),
    "far": Json::number(cam.far),
  })
}

///|
fn frame_light_json(look : Look, pal : Map[String, Array[Double]]) -> Json {
  Json::object({
    "keyDir": vec_json(look.key_dir),
    "keyColor": vec_json(look.key_color),
    "keyIntensity": Json::number(look.key_intensity),
    "ambient": vec_json(look.ambient),
    "fogColor": rgb_json(pal, "fog"),
    "fogDensity": Json::number(look.fog_density),
  })
}

///|
fn frame_boat_json(
  look : Look,
  pal : Map[String, Array[Double]],
  pose : BoatPose,
) -> Json {
  let lamp = boat_local_point((0.05, 0.48, 0.40), pose)
  let lamp_intensity = 1.0 + look.firefly * 1.6
  Json::object({
    "x": Json::number(pose.x),
    "y": Json::number(pose.y),
    "z": Json::number(pose.z),
    "roll": Json::number(pose.roll),
    "pitch": Json::number(pose.pitch),
    "yaw": Json::number(pose.yaw),
    "sail": Json::number(pose.sail),
    "lantern": vec_json(lamp),
    "lanternColor": rgb_json(pal, "lantern"),
    "lanternIntensity": Json::number(lamp_intensity),
  })
}

///|
fn frame_sun_json(look : Look, pal : Map[String, Array[Double]]) -> Json {
  Json::object({
    "x": Json::number(look.sun.0),
    "y": Json::number(look.sun.1),
    "z": Json::number(look.sun.2),
    "radius": Json::number(look.sun_radius),
    "intensity": Json::number(look.sun_intensity),
    "color": rgb_json(pal, "sun"),
    "haloColor": rgb_json(pal, "sunHalo"),
  })
}

///|
fn frame_fireflies_json(
  look : Look,
  reduced : Bool,
  sec : Double,
) -> Array[Json] {
  let out : Array[Json] = []
  for seed in firefly_seeds() {
    let t = if reduced { 0.0 } else { sec }
    let x = seed.x +
      @math.sin(t * 0.55 + seed.phase) * 0.34 +
      @math.sin(t * 0.21 + seed.phase * 2.0) * 0.14
    let y = seed.y + @math.sin(t * 0.73 + seed.phase * 1.7) * 0.17
    let z = seed.z + @math.cos(t * 0.47 + seed.phase) * 0.25
    let pulse = 0.55 + 0.45 * @math.sin(t * 1.9 + seed.phase * 2.3)
    let intensity = look.firefly * pulse * (0.62 + 0.38 * seed.size)
    out.push(
      Json::object({
        "x": Json::number(x),
        "y": Json::number(y),
        "z": Json::number(z),
        "size": Json::number(seed.size),
        "intensity": Json::number(intensity),
        "phase": Json::number(seed.phase),
      }),
    )
  }
  out
}

///|
fn frame_clouds_json(look : Look, reduced : Bool, sec : Double) -> Array[Json] {
  let out : Array[Json] = []
  let mode_scale = clamp01(look.cloud_opacity / 0.82)
  for c in cloud_instances() {
    let t = if reduced { 0.0 } else { sec }
    let drift = @math.sin(t * (0.035 + c.speed * 0.35) + c.phase) * 1.4
    let bob = @math.sin(t * 0.11 + c.phase * 1.3) * 0.16
    let x = c.x + (if reduced { 0.0 } else { drift })
    let y = c.y + (if reduced { 0.0 } else { bob })
    let rot = c.rot +
      (if reduced { 0.0 } else { @math.sin(t * 0.08 + c.phase) * 0.015 })
    out.push(
      Json::object({
        "variant": Json::number(c.variant.to_double()),
        "x": Json::number(x),
        "y": Json::number(y),
        "z": Json::number(c.z),
        "scaleX": Json::number(c.scale_x),
        "scaleY": Json::number(c.scale_y),
        "rot": Json::number(rot),
        "opacity": Json::number(clamp01(c.opacity * mode_scale)),
      }),
    )
  }
  out
}

///|
fn frame_birds_json(reduced : Bool, sec : Double) -> Array[Json] {
  let base : Array[(Double, Double, Double, Double)] = [
    (-4.6, 6.5, -12.5, 0.38),
    (-3.7, 6.85, -13.0, 0.34),
    (-2.7, 6.35, -12.0, 0.36),
    (-1.4, 7.05, -14.0, 0.42),
    (0.2, 6.6, -13.0, 0.40),
    (1.5, 7.2, -15.0, 0.36),
    (2.8, 6.7, -13.5, 0.34),
    (4.0, 7.3, -16.0, 0.31),
    (1.0, 5.9, -10.5, 0.44),
  ]
  let out : Array[Json] = []
  for i, b in base {
    let phase = i.to_double() * 1.17
    let t = if reduced { 0.0 } else { sec }
    let x = b.0 + @math.sin(t * 0.16 + phase) * 0.95
    let y = b.1 + @math.sin(t * 0.50 + phase * 1.4) * 0.16
    let z = b.2 + @math.cos(t * 0.11 + phase) * 0.50
    let yaw = 0.18 * @math.sin(t * 0.22 + phase * 0.7)
    let flap = @math.sin(t * 5.2 + phase * 2.2) * 0.58
    out.push(
      Json::object({
        "x": Json::number(x),
        "y": Json::number(y),
        "z": Json::number(z),
        "scale": Json::number(b.3),
        "yaw": Json::number(yaw),
        "flap": Json::number(flap),
      }),
    )
  }
  out
}

///|
fn build_frame_json(
  time_ms : Double,
  from_mode : Int32,
  to_mode : Int32,
  mix : Double,
  pointer_x : Double,
  pointer_y : Double,
  reduced : Bool,
) -> String {
  let from = clamp_mode(from_mode)
  let to = clamp_mode(to_mode)
  let t = clamp01(if mix.is_finite() { mix } else { 0.0 })
  let px = clamp_unit(if pointer_x.is_finite() { pointer_x } else { 0.0 })
  let py = clamp_unit(if pointer_y.is_finite() { pointer_y } else { 0.0 })
  let pal = blend_palette(palette_for_mode(from), palette_for_mode(to), t)
  let look = blend_look(look_for_mode(from), look_for_mode(to), t)
  let time = if time_ms.is_finite() { time_ms.max(0.0) } else { 0.0 }
  let sec = if reduced { 0.0 } else { time / 1000.0 }
  let cam = camera_pose(time, look, px, py, reduced)
  let boat = boat_pose_for(look, reduced, sec)
  let mist_density = 0.70 + look.fog_density * 12.0
  let water = Json::object({
    "level": Json::number(0.0),
    "time": Json::number(sec),
    "waveAmp": Json::number(look.wave_amp),
    "waveSpeed": Json::number(look.wave_speed),
    "choppiness": Json::number(0.72),
    "reflection": Json::number(look.reflection),
    "deep": rgb_json(pal, "waterDeep"),
    "shallow": rgb_json(pal, "waterShallow"),
    "glitter": rgb_json(pal, "sun"),
    "windDir": @json.to_json([0.86, 0.5]),
  })
  let mist = Json::object({
    "density": Json::number(mist_density),
    "time": Json::number(sec),
    "color": rgb_json(pal, "mist"),
  })
  let stars = Json::object({ "intensity": Json::number(look.star) })
  let effects = Json::object({
    "bloom": Json::number(look.bloom),
    "exposure": Json::number(look.exposure),
    "vignette": Json::number(0.34),
    "grain": Json::number(0.035),
    "saturation": Json::number(1.04),
  })
  let root = Json::object({
    "camera": frame_camera_json(cam),
    "light": frame_light_json(look, pal),
    "water": water,
    "boat": frame_boat_json(look, pal, boat),
    "sun": frame_sun_json(look, pal),
    "fireflies": Json::array(frame_fireflies_json(look, reduced, sec)),
    "clouds": Json::array(frame_clouds_json(look, reduced, sec)),
    "birds": Json::array(frame_birds_json(reduced, sec)),
    "mist": mist,
    "stars": stars,
    "effects": effects,
    "palette": palette_json(pal),
    "mode": Json::number(to.to_double()),
    "fromMode": Json::number(from.to_double()),
    "toMode": Json::number(to.to_double()),
    "mix": Json::number(t),
    "reduced": Json::boolean(reduced),
    "timeMs": Json::number(time),
  })
  root.stringify()
}
