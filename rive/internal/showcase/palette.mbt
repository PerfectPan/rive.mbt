///|
priv struct Look {
  eye : Vec3
  target : Vec3
  sun : Vec3
  sun_radius : Double
  sun_intensity : Double
  key_dir : Vec3
  key_color : Vec3
  key_intensity : Double
  ambient : Vec3
  fog_density : Double
  wave_amp : Double
  wave_speed : Double
  reflection : Double
  cloud_opacity : Double
  firefly : Double
  star : Double
  bloom : Double
  exposure : Double
  boat_x : Double
}

///|
fn palette_for_mode(mode : Int32) -> Map[String, Array[Double]] {
  let p : Map[String, Array[Double]] = {
    "ink": rgb8(14.0, 26.0, 43.0),
    "lake": rgb8(14.0, 78.0, 88.0),
    "ridge": rgb8(53.0, 97.0, 94.0),
    "paper": rgb8(244.0, 228.0, 190.0),
    "ember": rgb8(221.0, 114.0, 87.0),
    "glow": rgb8(241.0, 200.0, 96.0),
  }
  match clamp_mode(mode) {
    0 => {
      p["skyTop"] = rgb8(34.0, 38.0, 92.0)
      p["skyMid"] = rgb8(138.0, 74.0, 118.0)
      p["skyHorizon"] = rgb8(255.0, 142.0, 96.0)
      p["horizonGlow"] = rgb8(255.0, 176.0, 96.0)
      p["sun"] = rgb8(255.0, 158.0, 64.0)
      p["sunHalo"] = rgb8(255.0, 108.0, 64.0)
      p["star"] = rgb8(232.0, 226.0, 255.0)
      p["ridgeFar"] = rgb8(136.0, 94.0, 142.0)
      p["ridgeMid"] = rgb8(88.0, 76.0, 124.0)
      p["ridgeNear"] = rgb8(46.0, 58.0, 102.0)
      p["snow"] = rgb8(255.0, 226.0, 196.0)
      p["waterDeep"] = rgb8(24.0, 34.0, 74.0)
      p["waterShallow"] = rgb8(132.0, 86.0, 116.0)
      p["fog"] = rgb8(200.0, 132.0, 134.0)
      p["mist"] = rgb8(255.0, 196.0, 174.0)
      p["cloud"] = rgb8(255.0, 206.0, 164.0)
      p["cloudShade"] = rgb8(156.0, 98.0, 132.0)
      p["treeNear"] = rgb8(30.0, 40.0, 68.0)
      p["treeMid"] = rgb8(56.0, 60.0, 98.0)
      p["treeFar"] = rgb8(104.0, 88.0, 128.0)
      p["island"] = rgb8(98.0, 72.0, 96.0)
      p["islandTop"] = rgb8(136.0, 96.0, 114.0)
      p["shore"] = rgb8(28.0, 31.0, 56.0)
      p["reed"] = rgb8(52.0, 48.0, 74.0)
      p["hull"] = rgb8(104.0, 52.0, 72.0)
      p["hullDark"] = rgb8(52.0, 28.0, 48.0)
      p["deck"] = rgb8(150.0, 88.0, 88.0)
      p["mast"] = rgb8(68.0, 42.0, 58.0)
      p["sail"] = rgb8(255.0, 242.0, 204.0)
      p["sailShade"] = rgb8(232.0, 186.0, 156.0)
      p["sailSmall"] = rgb8(255.0, 120.0, 80.0)
      p["flag"] = rgb8(255.0, 96.0, 68.0)
      p["lantern"] = rgb8(255.0, 218.0, 136.0)
      p["bird"] = rgb8(42.0, 34.0, 62.0)
    }
    1 => {
      p["skyTop"] = rgb8(36.0, 104.0, 165.0)
      p["skyMid"] = rgb8(96.0, 170.0, 192.0)
      p["skyHorizon"] = rgb8(250.0, 226.0, 188.0)
      p["horizonGlow"] = rgb8(255.0, 240.0, 196.0)
      p["sun"] = rgb8(255.0, 244.0, 200.0)
      p["sunHalo"] = rgb8(255.0, 224.0, 160.0)
      p["star"] = rgb8(255.0, 255.0, 255.0)
      p["ridgeFar"] = rgb8(108.0, 156.0, 164.0)
      p["ridgeMid"] = rgb8(56.0, 122.0, 122.0)
      p["ridgeNear"] = rgb8(32.0, 96.0, 100.0)
      p["snow"] = rgb8(255.0, 249.0, 234.0)
      p["waterDeep"] = rgb8(16.0, 82.0, 92.0)
      p["waterShallow"] = rgb8(52.0, 152.0, 152.0)
      p["fog"] = rgb8(186.0, 212.0, 206.0)
      p["mist"] = rgb8(220.0, 238.0, 224.0)
      p["cloud"] = rgb8(255.0, 247.0, 229.0)
      p["cloudShade"] = rgb8(180.0, 210.0, 210.0)
      p["treeNear"] = rgb8(18.0, 61.0, 70.0)
      p["treeMid"] = rgb8(30.0, 84.0, 88.0)
      p["treeFar"] = rgb8(61.0, 124.0, 120.0)
      p["island"] = rgb8(42.0, 83.0, 78.0)
      p["islandTop"] = rgb8(71.0, 122.0, 107.0)
      p["shore"] = rgb8(22.0, 47.0, 48.0)
      p["reed"] = rgb8(35.0, 72.0, 62.0)
      p["hull"] = rgb8(42.0, 64.0, 76.0)
      p["hullDark"] = rgb8(26.0, 42.0, 54.0)
      p["deck"] = rgb8(139.0, 102.0, 78.0)
      p["mast"] = rgb8(40.0, 52.0, 60.0)
      p["sail"] = rgb8(255.0, 245.0, 218.0)
      p["sailShade"] = rgb8(222.0, 196.0, 152.0)
      p["sailSmall"] = rgb8(221.0, 114.0, 87.0)
      p["flag"] = rgb8(221.0, 114.0, 87.0)
      p["lantern"] = rgb8(255.0, 235.0, 168.0)
      p["bird"] = rgb8(33.0, 48.0, 58.0)
    }
    _ => {
      p["skyTop"] = rgb8(5.0, 11.0, 28.0)
      p["skyMid"] = rgb8(10.0, 28.0, 52.0)
      p["skyHorizon"] = rgb8(22.0, 58.0, 80.0)
      p["horizonGlow"] = rgb8(48.0, 86.0, 112.0)
      p["sun"] = rgb8(255.0, 244.0, 214.0)
      p["sunHalo"] = rgb8(140.0, 176.0, 255.0)
      p["star"] = rgb8(226.0, 232.0, 255.0)
      p["ridgeFar"] = rgb8(34.0, 54.0, 84.0)
      p["ridgeMid"] = rgb8(20.0, 42.0, 66.0)
      p["ridgeNear"] = rgb8(10.0, 28.0, 48.0)
      p["snow"] = rgb8(190.0, 210.0, 238.0)
      p["waterDeep"] = rgb8(6.0, 22.0, 44.0)
      p["waterShallow"] = rgb8(14.0, 58.0, 80.0)
      p["fog"] = rgb8(20.0, 46.0, 66.0)
      p["mist"] = rgb8(140.0, 178.0, 198.0)
      p["cloud"] = rgb8(150.0, 158.0, 196.0)
      p["cloudShade"] = rgb8(58.0, 72.0, 112.0)
      p["treeNear"] = rgb8(5.0, 16.0, 28.0)
      p["treeMid"] = rgb8(10.0, 32.0, 50.0)
      p["treeFar"] = rgb8(22.0, 50.0, 72.0)
      p["island"] = rgb8(14.0, 34.0, 52.0)
      p["islandTop"] = rgb8(28.0, 56.0, 76.0)
      p["shore"] = rgb8(4.0, 14.0, 26.0)
      p["reed"] = rgb8(12.0, 28.0, 42.0)
      p["hull"] = rgb8(22.0, 34.0, 54.0)
      p["hullDark"] = rgb8(8.0, 15.0, 28.0)
      p["deck"] = rgb8(63.0, 54.0, 64.0)
      p["mast"] = rgb8(28.0, 38.0, 52.0)
      p["sail"] = rgb8(248.0, 236.0, 202.0)
      p["sailShade"] = rgb8(136.0, 140.0, 162.0)
      p["sailSmall"] = rgb8(214.0, 98.0, 76.0)
      p["flag"] = rgb8(228.0, 102.0, 76.0)
      p["lantern"] = rgb8(255.0, 206.0, 112.0)
      p["bird"] = rgb8(5.0, 14.0, 26.0)
    }
  }
  p
}

///|
fn blend_palette(
  from : Map[String, Array[Double]],
  to : Map[String, Array[Double]],
  t : Double,
) -> Map[String, Array[Double]] {
  let out : Map[String, Array[Double]] = Map([])
  for key, a in from {
    match to.get(key) {
      Some(b) => out[key] = blend_rgb(a, b, t)
      None => out[key] = a
    }
  }
  out
}

///|
fn look_for_mode(mode : Int32) -> Look {
  match clamp_mode(mode) {
    0 =>
      {
        eye: (0.15, 2.15, 11.6),
        target: (0.0, 1.82, -3.8),
        sun: (-11.0, 8.4, -28.0),
        sun_radius: 2.2,
        sun_intensity: 2.1,
        key_dir: (-0.52, 0.36, 0.62),
        key_color: (1.0, 0.76, 0.56),
        key_intensity: 1.85,
        ambient: (0.34, 0.30, 0.42),
        fog_density: 0.0095,
        wave_amp: 0.060,
        wave_speed: 0.85,
        reflection: 0.88,
        cloud_opacity: 0.72,
        firefly: 0.65,
        star: 0.10,
        bloom: 0.68,
        exposure: 1.12,
        boat_x: -2.05,
      }
    1 =>
      {
        eye: (0.55, 2.35, 11.2),
        target: (0.3, 2.05, -3.6),
        sun: (5.8, 10.6, -28.0),
        sun_radius: 1.45,
        sun_intensity: 2.35,
        key_dir: (-0.48, 0.72, 0.50),
        key_color: (1.0, 0.95, 0.84),
        key_intensity: 1.75,
        ambient: (0.40, 0.50, 0.54),
        fog_density: 0.0075,
        wave_amp: 0.052,
        wave_speed: 1.0,
        reflection: 0.72,
        cloud_opacity: 0.78,
        firefly: 0.08,
        star: 0.0,
        bloom: 0.30,
        exposure: 1.0,
        boat_x: -2.35,
      }
    _ =>
      {
        eye: (0.35, 2.12, 11.6),
        target: (0.15, 2.15, -3.8),
        sun: (6.8, 10.4, -27.0),
        sun_radius: 1.85,
        sun_intensity: 2.3,
        key_dir: (0.48, 0.58, 0.66),
        key_color: (0.62, 0.76, 1.0),
        key_intensity: 1.05,
        ambient: (0.15, 0.21, 0.36),
        fog_density: 0.0105,
        wave_amp: 0.095,
        wave_speed: 0.78,
        reflection: 0.95,
        cloud_opacity: 0.40,
        firefly: 1.0,
        star: 1.15,
        bloom: 0.82,
        exposure: 1.2,
        boat_x: -2.6,
      }
  }
}

///|
fn blend_look(from : Look, to : Look, t : Double) -> Look {
  {
    eye: vlerp(from.eye, to.eye, t),
    target: vlerp(from.target, to.target, t),
    sun: vlerp(from.sun, to.sun, t),
    sun_radius: lerp(from.sun_radius, to.sun_radius, t),
    sun_intensity: lerp(from.sun_intensity, to.sun_intensity, t),
    key_dir: vnormalize(vlerp(from.key_dir, to.key_dir, t)),
    key_color: vlerp(from.key_color, to.key_color, t),
    key_intensity: lerp(from.key_intensity, to.key_intensity, t),
    ambient: vlerp(from.ambient, to.ambient, t),
    fog_density: lerp(from.fog_density, to.fog_density, t),
    wave_amp: lerp(from.wave_amp, to.wave_amp, t),
    wave_speed: lerp(from.wave_speed, to.wave_speed, t),
    reflection: lerp(from.reflection, to.reflection, t),
    cloud_opacity: lerp(from.cloud_opacity, to.cloud_opacity, t),
    firefly: lerp(from.firefly, to.firefly, t),
    star: lerp(from.star, to.star, t),
    bloom: lerp(from.bloom, to.bloom, t),
    exposure: lerp(from.exposure, to.exposure, t),
    boat_x: lerp(from.boat_x, to.boat_x, t),
  }
}
