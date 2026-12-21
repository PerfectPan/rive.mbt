///|
// Core type keys from rive-runtime generated *_base.hpp.
const TYPE_ARTBOARD : Int32 = 1

///|
const TYPE_KEYED_OBJECT : Int32 = 25

///|
const TYPE_KEYED_PROPERTY : Int32 = 26

///|
const TYPE_CUBIC_EASE_INTERPOLATOR : Int32 = 28

///|
const TYPE_KEYFRAME_DOUBLE : Int32 = 30

///|
const TYPE_LINEAR_ANIMATION : Int32 = 31

///|
const TYPE_KEYFRAME_COLOR : Int32 = 37

///|
const TYPE_KEYFRAME_ID : Int32 = 50

///|
const TYPE_STATE_MACHINE : Int32 = 53

///|
const TYPE_KEYFRAME_BOOL : Int32 = 84

///|
const TYPE_CUBIC_VALUE_INTERPOLATOR : Int32 = 138

///|
const TYPE_KEYFRAME_STRING : Int32 = 142

///|
const TYPE_CUBIC_INTERPOLATOR_COMPONENT : Int32 = 163

///|
const TYPE_KEYFRAME_CALLBACK : Int32 = 171

///|
const TYPE_ELASTIC_INTERPOLATOR : Int32 = 174

///|
const TYPE_SCRIPTED_INTERPOLATOR : Int32 = 972

///|
const TYPE_KEYFRAME_UINT : Int32 = 450

///|
// DataBind records do not claim artboard object slots in rive-runtime File::readObjects.
const TYPE_DATA_BIND : Int32 = 446

///|
const TYPE_DATA_BIND_CONTEXT : Int32 = 447

///|
const TYPE_DATA_BIND_PATH : Int32 = 643

///|
// Property keys from rive-runtime generated *_base.hpp.
const PROP_KEYED_OBJECT_ID : Int32 = 51

///|
const PROP_KEYED_PROPERTY_KEY : Int32 = 53

///|
const PROP_ANIMATION_NAME : Int32 = 55

///|
const PROP_LINEAR_FPS : Int32 = 56

///|
const PROP_LINEAR_DURATION : Int32 = 57

///|
const PROP_LINEAR_LOOP : Int32 = 59

///|
const PROP_CUBIC_X1 : Int32 = 63

///|
const PROP_CUBIC_Y1 : Int32 = 64

///|
const PROP_CUBIC_X2 : Int32 = 65

///|
const PROP_CUBIC_Y2 : Int32 = 66

///|
const PROP_KEYFRAME_FRAME : Int32 = 67

///|
const PROP_KEYFRAME_INTERPOLATION_TYPE : Int32 = 68

///|
const PROP_KEYFRAME_INTERPOLATOR_ID : Int32 = 69

///|
const PROP_KEYFRAME_DOUBLE_VALUE : Int32 = 70

///|
const PROP_KEYFRAME_COLOR_VALUE : Int32 = 88

///|
const PROP_KEYFRAME_ID_VALUE : Int32 = 122

///|
const PROP_KEYFRAME_BOOL_VALUE : Int32 = 181

///|
const PROP_KEYFRAME_STRING_VALUE : Int32 = 280

///|
const PROP_CUBIC_COMP_X1 : Int32 = 337

///|
const PROP_CUBIC_COMP_Y1 : Int32 = 338

///|
const PROP_CUBIC_COMP_X2 : Int32 = 339

///|
const PROP_CUBIC_COMP_Y2 : Int32 = 340

///|
const PROP_ELASTIC_EASING : Int32 = 405

///|
const PROP_ELASTIC_AMPLITUDE : Int32 = 406

///|
const PROP_ELASTIC_PERIOD : Int32 = 407

///|
const PROP_KEYFRAME_UINT_VALUE : Int32 = 631

///|
fn prop_uint(obj : RivObject, key : Int32, default : UInt32) -> UInt32 {
  match obj.props.get(key) {
    Some(Uint(v)) => v
    _ => default
  }
}

///|
fn prop_int(obj : RivObject, key : Int32, default : Int32) -> Int32 {
  match obj.props.get(key) {
    Some(Uint(v)) => v.reinterpret_as_int()
    _ => default
  }
}

///|
fn prop_double(obj : RivObject, key : Int32, default : Double) -> Double {
  match obj.props.get(key) {
    Some(Float32(v)) => v
    _ => default
  }
}

///|
fn prop_string(obj : RivObject, key : Int32, default : String) -> String {
  match obj.props.get(key) {
    Some(Text(v)) => v
    _ => default
  }
}

///|
fn prop_color(obj : RivObject, key : Int32, default : UInt32) -> UInt32 {
  match obj.props.get(key) {
    Some(Color(v)) => v
    _ => default
  }
}

///|
fn prop_bool(obj : RivObject, key : Int32, default : Bool) -> Bool {
  match obj.props.get(key) {
    Some(Flag(v)) => v
    Some(Uint(v)) => v == 1U
    _ => default
  }
}

///|
fn parse_interpolation(raw : Int32) -> Interpolation {
  match raw {
    1 => Linear
    2 => Cubic
    3 | 4 => Elastic
    _ => Hold
  }
}

///|
/// Parse an interpolator core object (`28`, `138`, `163`, `174`) into `Interpolator`.
pub fn parse_interpolator(obj : RivObject) -> Interpolator? {
  match obj.kind {
    TYPE_CUBIC_EASE_INTERPOLATOR =>
      Some(
        CubicEase(
          x1=prop_double(obj, PROP_CUBIC_X1, 0.42),
          y1=prop_double(obj, PROP_CUBIC_Y1, 0.0),
          x2=prop_double(obj, PROP_CUBIC_X2, 0.58),
          y2=prop_double(obj, PROP_CUBIC_Y2, 1.0),
        ),
      )
    TYPE_CUBIC_VALUE_INTERPOLATOR =>
      Some(
        CubicValue(
          x1=prop_double(obj, PROP_CUBIC_X1, 0.42),
          y1=prop_double(obj, PROP_CUBIC_Y1, 0.0),
          x2=prop_double(obj, PROP_CUBIC_X2, 0.58),
          y2=prop_double(obj, PROP_CUBIC_Y2, 1.0),
        ),
      )
    TYPE_CUBIC_INTERPOLATOR_COMPONENT =>
      Some(
        CubicEase(
          x1=prop_double(obj, PROP_CUBIC_COMP_X1, 0.42),
          y1=prop_double(obj, PROP_CUBIC_COMP_Y1, 0.0),
          x2=prop_double(obj, PROP_CUBIC_COMP_X2, 0.58),
          y2=prop_double(obj, PROP_CUBIC_COMP_Y2, 1.0),
        ),
      )
    TYPE_ELASTIC_INTERPOLATOR =>
      Some(
        Elastic(
          easing=prop_int(obj, PROP_ELASTIC_EASING, 1),
          amplitude=prop_double(obj, PROP_ELASTIC_AMPLITUDE, 1.0),
          period=prop_double(obj, PROP_ELASTIC_PERIOD, 1.0),
        ),
      )
    _ => None
  }
}

///|
fn parse_keyframe_value(obj : RivObject) -> RivValue? {
  match obj.kind {
    TYPE_KEYFRAME_DOUBLE =>
      Some(Float32(prop_double(obj, PROP_KEYFRAME_DOUBLE_VALUE, 0.0)))
    TYPE_KEYFRAME_COLOR =>
      Some(Color(prop_color(obj, PROP_KEYFRAME_COLOR_VALUE, 0U)))
    TYPE_KEYFRAME_BOOL =>
      Some(Flag(prop_bool(obj, PROP_KEYFRAME_BOOL_VALUE, false)))
    TYPE_KEYFRAME_ID => Some(Uint(prop_uint(obj, PROP_KEYFRAME_ID_VALUE, 0U)))
    TYPE_KEYFRAME_UINT =>
      Some(Uint(prop_uint(obj, PROP_KEYFRAME_UINT_VALUE, 0U)))
    TYPE_KEYFRAME_STRING =>
      Some(Text(prop_string(obj, PROP_KEYFRAME_STRING_VALUE, "")))
    _ => None
  }
}

///|
priv struct IndexedKey {
  key : Key
  source : Int32
  index : Int32
}

///|
/// Stable O(n log n) sort by keyframe number with an O(n) fast path when
/// keyframes are already ordered (the common `.riv` export case). When
/// `sources` is provided, its entries permute identically to `keys`.
fn sort_keys_by_frame(keys : Array[Key], sources? : Array[Int32]) -> Unit {
  let n = keys.length()
  if n <= 1 {
    return
  }
  let mut sorted = true
  for i = 1; i < n; i = i + 1 {
    if keys[i - 1].frame > keys[i].frame {
      sorted = false
      break
    }
  }
  if sorted {
    return
  }
  let indexed : Array[IndexedKey] = Array::makei(n, i => {
    key: keys[i],
    source: match sources {
      Some(s) => s[i]
      None => -1
    },
    index: i,
  })
  indexed.sort_by((a, b) => {
    let cmp = a.key.frame.compare(b.key.frame)
    if cmp != 0 {
      cmp
    } else {
      a.index.compare(b.index)
    }
  })
  for i = 0; i < n; i = i + 1 {
    keys[i] = indexed[i].key
    if sources is Some(s) {
      s[i] = indexed[i].source
    }
  }
}

///|
/// A present slot with no curve denotes a scripted interpolator. It is a
/// valid reference, but scripts are never executed when sampling a track.
fn read_track_key(
  obj : RivObject,
  value : RivValue,
  curves : Map[Int32, Interpolator?],
) -> Key? {
  let interpolator : Interpolator? = match
    obj.props.get(PROP_KEYFRAME_INTERPOLATOR_ID) {
    None | Some(Uint(0xFFFF_FFFFU)) => None
    Some(Uint(slot)) =>
      match curves.get(slot.reinterpret_as_int()) {
        Some(curve) => curve
        None => return None
      }
    _ => return None
  }
  let mode = prop_int(obj, PROP_KEYFRAME_INTERPOLATION_TYPE, 0)
  let interpolation = if mode != 0 && interpolator is None {
    Linear
  } else {
    parse_interpolation(mode)
  }
  Some({
    frame: prop_int(obj, PROP_KEYFRAME_FRAME, 0),
    value,
    interpolation,
    interpolator,
  })
}

///|
fn extract_animations(
  file : RivFile,
  collect_sources : Bool,
) -> (Array[Clip], Array[Array[Array[Int32]]]) {
  let clips : Array[Clip] = []
  let clip_sources : Array[Array[Array[Int32]]] = []
  let mut artboard_index = -1
  let mut in_artboard_components = false
  let mut artboard_slot = 0
  let mut artboard_interpolators : Map[Int32, Interpolator?] = Map([])
  let mut current_clip : Clip? = None
  let mut current_clip_sources : Array[Array[Int32]]? = None
  let mut current_target : Int32? = None
  let mut current_track : Track? = None
  let mut current_track_sources : Array[Int32]? = None
  let mut current_object_track_start = 0

  for obj_index, obj in file.objects {
    match obj.kind {
      TYPE_ARTBOARD => {
        artboard_index += 1
        in_artboard_components = true
        // Artboard itself occupies slot 0 of its own component table.
        artboard_slot = 1
        artboard_interpolators = Map([])
        current_clip = None
        current_clip_sources = None
        current_target = None
        current_track = None
        current_track_sources = None
      }
      TYPE_LINEAR_ANIMATION => {
        in_artboard_components = false
        current_target = None
        current_track = None
        current_track_sources = None
        if artboard_index >= 0 {
          let duration = prop_int(obj, PROP_LINEAR_DURATION, 60)
          let area = prop_bool(obj, 62, false)
          let start = if area { prop_int(obj, 60, 0) } else { 0 }
          let end = if area { prop_int(obj, 61, duration) } else { duration }
          let clip : Clip = {
            artboard: artboard_index,
            name: prop_string(obj, PROP_ANIMATION_NAME, ""),
            fps: prop_int(obj, PROP_LINEAR_FPS, 60),
            duration,
            speed: prop_double(obj, 58, 1),
            start_frame: start,
            end_frame: end,
            quantize: prop_bool(obj, 376, false),
            loop_mode: prop_int(obj, PROP_LINEAR_LOOP, 0),
            tracks: [],
          }
          clips.push(clip)
          current_clip = Some(clip)
          if collect_sources {
            let cs : Array[Array[Int32]] = []
            clip_sources.push(cs)
            current_clip_sources = Some(cs)
          } else {
            current_clip_sources = None
          }
        } else {
          current_clip = None
          current_clip_sources = None
        }
      }
      TYPE_STATE_MACHINE => {
        in_artboard_components = false
        current_clip = None
        current_clip_sources = None
        current_target = None
        current_track = None
        current_track_sources = None
      }
      TYPE_KEYED_OBJECT => {
        in_artboard_components = false
        current_track = None
        current_track_sources = None
        match current_clip {
          Some(clip) => {
            current_target = Some(prop_int(obj, PROP_KEYED_OBJECT_ID, 0))
            current_object_track_start = clip.tracks.length()
          }
          None => current_target = None
        }
      }
      TYPE_KEYED_PROPERTY => {
        in_artboard_components = false
        match (current_clip, current_target) {
          (Some(clip), Some(target)) => {
            let prop = prop_int(obj, PROP_KEYED_PROPERTY_KEY, 0)
            let track : Track = { target, property: prop, keys: [], }
            clip.tracks.push(track)
            current_track = Some(track)
            if current_clip_sources is Some(cs) {
              let ts : Array[Int32] = []
              cs.push(ts)
              current_track_sources = Some(ts)
            } else {
              current_track_sources = None
            }
          }
          _ => {
            current_track = None
            current_track_sources = None
          }
        }
      }
      _ =>
        match parse_keyframe_value(obj) {
          Some(value) =>
            if current_track is Some(track) && current_clip is Some(clip) {
              match read_track_key(obj, value, artboard_interpolators) {
                Some(key) => {
                  track.keys.push(key)
                  if current_track_sources is Some(ts) {
                    ts.push(obj_index)
                  }
                }
                None => {
                  // A broken reference invalidates this KeyedObject, including
                  // any preceding properties, until the next target begins.
                  clip.tracks.truncate(current_object_track_start)
                  if current_clip_sources is Some(cs) {
                    cs.truncate(current_object_track_start)
                  }
                  current_track = None
                  current_track_sources = None
                  current_target = None
                }
              }
            }
          None =>
            if artboard_index >= 0 && in_artboard_components {
              if obj.kind != TYPE_DATA_BIND &&
                obj.kind != TYPE_DATA_BIND_CONTEXT &&
                obj.kind != TYPE_DATA_BIND_PATH {
                if obj.kind == TYPE_SCRIPTED_INTERPOLATOR {
                  artboard_interpolators[artboard_slot] = None
                } else {
                  match parse_interpolator(obj) {
                    Some(interp) =>
                      artboard_interpolators[artboard_slot] = Some(interp)
                    None => ()
                  }
                }
                artboard_slot += 1
              }
            }
        }
    }
  }

  for ci, clip in clips {
    for ti, track in clip.tracks {
      if collect_sources {
        sort_keys_by_frame(track.keys, sources=clip_sources[ci][ti])
      } else {
        sort_keys_by_frame(track.keys)
      }
    }
  }
  (clips, clip_sources)
}

///|
/// Extract all linear animation clips across all artboards in a decoded file.
///
/// Tracks are reconstructed from the official `.riv` stream hierarchy:
/// `Artboard` -> `LinearAnimation` -> `KeyedObject` -> `KeyedProperty` -> `KeyFrame*`.
/// Interpolators are resolved by artboard component slot index.
pub fn animations(file : RivFile) -> Array[Clip] {
  let (clips, _) = extract_animations(file, false)
  clips
}

///|
/// Extract all linear animation clips together with the source `RivFile.objects`
/// index of each surviving keyframe. Every index in `sources[c][t][k]` aligns
/// with `clips[c].tracks[t].keys[k]` after invalid-object truncation and stable
/// frame sorting so callers can associate trailing metadata (such as data binds)
/// with the exact keyframe record without re-parsing the object stream.
pub fn animations_with_key_sources(
  file : RivFile,
) -> (Array[Clip], Array[Array[Array[Int32]]]) {
  extract_animations(file, true)
}

///|
/// Extract all callback keyframe tracks (`KeyFrameCallback`, type 171) across
/// all artboards and linear animation clips in a decoded file.
pub fn callbacks(file : RivFile) -> Array[CallbackTrack] {
  let tracks : Array[CallbackTrack] = []
  let mut artboard_index = -1
  let mut clip_index = -1
  let mut current_target : Int32? = None
  let mut current_property : Int32? = None
  let mut current_track : CallbackTrack? = None

  for obj in file.objects {
    match obj.kind {
      TYPE_ARTBOARD => {
        artboard_index += 1
        clip_index = -1
        current_target = None
        current_property = None
        current_track = None
      }
      TYPE_LINEAR_ANIMATION => {
        if artboard_index >= 0 {
          clip_index += 1
        }
        current_target = None
        current_property = None
        current_track = None
      }
      TYPE_STATE_MACHINE => {
        current_target = None
        current_property = None
        current_track = None
      }
      TYPE_KEYED_OBJECT => {
        current_property = None
        current_track = None
        if artboard_index >= 0 && clip_index >= 0 {
          current_target = Some(prop_int(obj, PROP_KEYED_OBJECT_ID, 0))
        } else {
          current_target = None
        }
      }
      TYPE_KEYED_PROPERTY => {
        current_track = None
        if artboard_index >= 0 && clip_index >= 0 && current_target is Some(_) {
          current_property = Some(prop_int(obj, PROP_KEYED_PROPERTY_KEY, 0))
        } else {
          current_property = None
        }
      }
      TYPE_KEYFRAME_CALLBACK =>
        match (current_target, current_property) {
          (Some(target), Some(property)) if artboard_index >= 0 &&
            clip_index >= 0 => {
            let track = match current_track {
              Some(t) => t
              None => {
                let t : CallbackTrack = {
                  artboard: artboard_index,
                  clip: clip_index,
                  target,
                  property,
                  frames: [],
                }
                tracks.push(t)
                current_track = Some(t)
                t
              }
            }
            track.frames.push(prop_int(obj, PROP_KEYFRAME_FRAME, 0))
          }
          _ => ()
        }
      _ => ()
    }
  }

  for track in tracks {
    track.frames.sort_by((a, b) => a.compare(b))
  }
  tracks
}

///|
// Cubic Bezier solver matching rive-runtime `CubicInterpolatorSolver`.
const SPLINE_TABLE_SIZE : Int32 = 11

///|
const SAMPLE_STEP_SIZE : Double = 0.1

///|
const NEWTON_ITERATIONS : Int32 = 4

///|
const NEWTON_MIN_SLOPE : Double = 0.001

///|
const SUBDIVISION_PRECISION : Double = 0.0000001

///|
const SUBDIVISION_MAX_ITERATIONS : Int32 = 10

///|
fn calc_bezier(t : Double, a1 : Double, a2 : Double) -> Double {
  (((1.0 - 3.0 * a2 + 3.0 * a1) * t + (3.0 * a2 - 6.0 * a1)) * t + 3.0 * a1) * t
}

///|
fn bezier_slope(t : Double, a1 : Double, a2 : Double) -> Double {
  3.0 * (1.0 - 3.0 * a2 + 3.0 * a1) * t * t +
  2.0 * (3.0 * a2 - 6.0 * a1) * t +
  3.0 * a1
}

///|
fn cubic_get_t(x1 : Double, x2 : Double, x : Double) -> Double {
  let samples : Array[Double] = Array::make(SPLINE_TABLE_SIZE, 0.0)
  for i = 0; i < SPLINE_TABLE_SIZE; i = i + 1 {
    samples[i] = calc_bezier(i.to_double() * SAMPLE_STEP_SIZE, x1, x2)
  }

  let mut interval_start = 0.0
  let mut current_sample = 1
  let last_sample = SPLINE_TABLE_SIZE - 1
  while current_sample != last_sample && samples[current_sample] <= x {
    interval_start += SAMPLE_STEP_SIZE
    current_sample += 1
  }
  current_sample -= 1

  let denom = samples[current_sample + 1] - samples[current_sample]
  let dist = if denom == 0.0 {
    0.0
  } else {
    (x - samples[current_sample]) / denom
  }
  let mut guess_t = interval_start + dist * SAMPLE_STEP_SIZE
  let initial_slope = bezier_slope(guess_t, x1, x2)
  if initial_slope >= NEWTON_MIN_SLOPE {
    for i = 0; i < NEWTON_ITERATIONS; i = i + 1 {
      let current_slope = bezier_slope(guess_t, x1, x2)
      if current_slope == 0.0 {
        return guess_t
      }
      let current_x = calc_bezier(guess_t, x1, x2) - x
      guess_t -= current_x / current_slope
    }
    guess_t
  } else if initial_slope == 0.0 {
    guess_t
  } else {
    let mut a = interval_start
    let mut b = interval_start + SAMPLE_STEP_SIZE
    let mut cur_t = guess_t
    for i = 0; i < SUBDIVISION_MAX_ITERATIONS; i = i + 1 {
      cur_t = a + (b - a) / 2.0
      let cur_x = calc_bezier(cur_t, x1, x2) - x
      if cur_x > 0.0 {
        b = cur_t
      } else {
        a = cur_t
      }
      if cur_x.abs() <= SUBDIVISION_PRECISION {
        break
      }
    }
    cur_t
  }
}

///|
fn cubic_ease_factor(
  x1 : Double,
  y1 : Double,
  x2 : Double,
  y2 : Double,
  factor : Double,
) -> Double {
  let t = cubic_get_t(x1, x2, factor)
  calc_bezier(t, y1, y2)
}

///|
fn cubic_value_eval(
  x1 : Double,
  y1 : Double,
  x2 : Double,
  y2 : Double,
  v0 : Double,
  v1 : Double,
  factor : Double,
) -> Double {
  let t = cubic_get_t(x1, x2, factor)
  let a = v1 + 3.0 * (y1 - y2) - v0
  let b = 3.0 * (y2 - 2.0 * y1 + v0)
  let c = 3.0 * (y1 - v0)
  ((a * t + b) * t + c) * t + v0
}

///|
fn elastic_actual_amplitude(
  amplitude : Double,
  s : Double,
  time : Double,
) -> Double {
  if amplitude < 1.0 {
    let t = s.abs()
    let abs_time = time.abs()
    if abs_time < t && t > 0.0 {
      let l = abs_time / t
      return amplitude * l + (1.0 - l)
    }
  }
  amplitude
}

///|
fn elastic_factor(
  easing : Int32,
  amplitude : Double,
  raw_period : Double,
  factor : Double,
) -> Double {
  let period = if raw_period == 0.0 { 0.5 } else { raw_period }
  let two_pi = 2.0 * @math.PI
  let s = if amplitude < 1.0 {
    period / 4.0
  } else {
    period / two_pi * @math.asin(1.0 / amplitude)
  }
  // Easing enum in rive-runtime: 0 = easeIn, 1 = easeOut, 2 = easeInOut.
  match easing {
    0 => {
      let time = factor - 1.0
      let amp = elastic_actual_amplitude(amplitude, s, time)
      -(amp *
      @math.pow(2.0, 10.0 * time) *
      @math.sin((-time - s) * two_pi / period))
    }
    1 => {
      let time = factor
      let amp = elastic_actual_amplitude(amplitude, s, time)
      amp *
      @math.pow(2.0, -10.0 * time) *
      @math.sin((time - s) * two_pi / period) +
      1.0
    }
    2 => {
      let time = factor * 2.0 - 1.0
      let amp = elastic_actual_amplitude(amplitude, s, time)
      if time < 0.0 {
        -0.5 *
        amp *
        @math.pow(2.0, 10.0 * time) *
        @math.sin((-time - s) * two_pi / period)
      } else {
        0.5 *
        amp *
        @math.pow(2.0, -10.0 * time) *
        @math.sin((time - s) * two_pi / period) +
        1.0
      }
    }
    _ => factor
  }
}

///|
fn lerp_channel(a : UInt32, b : UInt32, mix : Double) -> UInt32 {
  let raw = a.to_double() * (1.0 - mix) + b.to_double() * mix
  let clamped = if raw < 0.0 { 0.0 } else if raw > 255.0 { 255.0 } else { raw }
  (clamped + 0.5).floor().to_int().reinterpret_as_uint() & 0xFFU
}

///|
/// ARGB color interpolation matching `rive::colorLerp` (per-channel clamped round).
fn color_lerp(from : UInt32, to : UInt32, mix : Double) -> UInt32 {
  let a = lerp_channel((from >> 24) & 0xFFU, (to >> 24) & 0xFFU, mix)
  let r = lerp_channel((from >> 16) & 0xFFU, (to >> 16) & 0xFFU, mix)
  let g = lerp_channel((from >> 8) & 0xFFU, (to >> 8) & 0xFFU, mix)
  let b = lerp_channel(from & 0xFFU, to & 0xFFU, mix)
  (a << 24) | (r << 16) | (g << 8) | b
}

///|
fn eval_float_segment(
  from : Key,
  v0 : Double,
  v1 : Double,
  f : Double,
) -> Double {
  match from.interpolator {
    Some(CubicEase(x1~, y1~, x2~, y2~)) => {
      let t = cubic_ease_factor(x1, y1, x2, y2, f)
      v0 + (v1 - v0) * t
    }
    Some(CubicValue(x1~, y1~, x2~, y2~)) =>
      cubic_value_eval(x1, y1, x2, y2, v0, v1, f)
    Some(Elastic(easing~, amplitude~, period~)) => {
      let t = elastic_factor(easing, amplitude, period, f)
      v0 + (v1 - v0) * t
    }
    None =>
      match from.interpolation {
        Hold => v0
        Linear => v0 + (v1 - v0) * f
        Cubic => {
          let t = cubic_ease_factor(0.42, 0.0, 0.58, 1.0, f)
          v0 + (v1 - v0) * t
        }
        Elastic => {
          let t = elastic_factor(1, 1.0, 1.0, f)
          v0 + (v1 - v0) * t
        }
      }
  }
}

///|
/// Evaluate a normalized easing curve (`factor` in `[0, 1]`) using the shared
/// Bezier / Elastic math used by keyframe tracks and state-machine transitions.
pub fn ease_factor(
  interpolation : Interpolation,
  interpolator : Interpolator?,
  factor : Double,
) -> Double {
  match interpolator {
    Some(CubicEase(x1~, y1~, x2~, y2~)) =>
      cubic_ease_factor(x1, y1, x2, y2, factor)
    Some(CubicValue(_)) => factor
    Some(Elastic(easing~, amplitude~, period~)) =>
      elastic_factor(easing, amplitude, period, factor)
    None =>
      match interpolation {
        Hold => if factor >= 1.0 { 1.0 } else { 0.0 }
        Linear => factor
        Cubic => cubic_ease_factor(0.42, 0.0, 0.58, 1.0, factor)
        Elastic => elastic_factor(1, 1.0, 1.0, factor)
      }
  }
}

///|
fn eval_factor_segment(from : Key, f : Double) -> Double {
  match from.interpolator {
    Some(_) => ease_factor(from.interpolation, from.interpolator, f)
    None =>
      match from.interpolation {
        Hold => 0.0
        _ => ease_factor(from.interpolation, None, f)
      }
  }
}

///|
/// Sample a track at `frame` while resolving each touched keyframe's value via
/// `resolve(key_index, authored_value)` without copying the track.
///
/// Expects `track.keys` sorted by ascending `frame` (guaranteed for tracks
/// returned by `animations` and `animations_with_key_sources`). Returns `None`
/// if `track.keys` is empty or `frame` is NaN.
pub fn sample_with(
  track : Track,
  frame : Double,
  resolve : (Int32, RivValue) -> RivValue,
) -> RivValue? {
  let n = track.keys.length()
  if n == 0 || frame.is_nan() {
    return None
  }
  if frame <= track.keys[0].frame.to_double() {
    return Some(resolve(0, track.keys[0].value))
  }
  if frame >= track.keys[n - 1].frame.to_double() {
    return Some(resolve(n - 1, track.keys[n - 1].value))
  }

  // Binary search for the first keyframe with key.frame >= frame.
  let mut lo = 0
  let mut hi = n - 1
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if track.keys[mid].frame.to_double() < frame {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  let to = track.keys[lo]
  if frame == to.frame.to_double() || lo == 0 {
    return Some(resolve(lo, to.value))
  }
  let from = track.keys[lo - 1]
  let from_val = resolve(lo - 1, from.value)
  if from.interpolation == Hold || to.frame <= from.frame {
    return Some(from_val)
  }
  let to_val = resolve(lo, to.value)

  let f = (frame - from.frame.to_double()) / (to.frame - from.frame).to_double()
  match (from_val, to_val) {
    (Float32(v0), Float32(v1)) =>
      Some(Float32(eval_float_segment(from, v0, v1, f)))
    (Color(c0), Color(c1)) => {
      let t = eval_factor_segment(from, f)
      Some(Color(color_lerp(c0, c1, t)))
    }
    _ => Some(from_val)
  }
}

///|
/// Sample a track at `frame` (in frames, may be fractional).
///
/// Expects `track.keys` sorted by ascending `frame` (guaranteed for tracks
/// returned by `animations`). Returns `None` if `track.keys` is empty or
/// `frame` is NaN. Clamps before the first keyframe and after the last keyframe.
pub fn sample(track : Track, frame : Double) -> RivValue? {
  sample_with(track, frame, fn(_, value) { value })
}
