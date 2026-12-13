///|
const MAX_DASH_SEGMENTS : Int32 = 10000

///|
fn emit_multi_contour_segment(
  measured : Array[MeasuredContour],
  raw_start : Double,
  raw_end : Double,
  builder : PathBuilder,
  start_with_move : Bool,
) -> Unit {
  if raw_end - raw_start <= TRIM_EPS {
    return
  }
  let mut cur_offset = 0.0
  let mut first_emit = true
  for contour in measured {
    let c_end = cur_offset + contour.length
    if c_end <= raw_start + TRIM_EPS {
      cur_offset = c_end
      continue
    }
    if cur_offset >= raw_end - TRIM_EPS {
      break
    }
    let local_start = (raw_start - cur_offset).clamp(
      min=0.0,
      max=contour.length,
    )
    let local_end = (raw_end - cur_offset).clamp(min=0.0, max=contour.length)
    if local_end - local_start > TRIM_EPS {
      let move_first = if first_emit { start_with_move } else { true }
      let drawn = emit_segment(
        contour, local_start, local_end, builder, move_first,
      )
      if drawn > 0.0 {
        first_emit = false
      }
    }
    cur_offset = c_end
  }
}

///|
fn dash_normalized_length(
  value : Double,
  is_pct : Bool,
  total_len : Double,
  wraps : Bool,
) -> Double {
  if !value.is_finite() {
    return 0.0
  }
  let mut p = value
  if wraps {
    let right = if is_pct { 1.0 } else { total_len }
    if right <= TRIM_EPS {
      return 0.0
    }
    p = wrap_mod(p, right)
  }
  let out = if is_pct { p * total_len } else { p }
  if out < 0.0 {
    0.0
  } else {
    out
  }
}

///|
/// Apply DashPath (506) with child Dash (507) stops to a stroked outline,
/// matching rive-runtime PathDasher::applyDash. Zero-length dash patterns return
/// an empty outline without looping.
fn dash_contours(
  paths : Array[Contour],
  offset : Double,
  offset_is_pct : Bool,
  dashes : Array[(Double, Bool)],
) -> Array[Contour] {
  if paths.is_empty() || dashes.is_empty() {
    return []
  }
  let measured : Array[MeasuredContour] = []
  let mut total_len = 0.0
  for path in paths {
    match measure_contour(path) {
      Some(c) => {
        total_len += c.length
        measured.push(c)
      }
      None => ()
    }
  }
  if total_len <= TRIM_EPS {
    return []
  }
  let mut has_valid = false
  for d in dashes {
    if dash_normalized_length(d.0, d.1, total_len, false) > TRIM_EPS {
      has_valid = true
      break
    }
  }
  if !has_valid {
    return []
  }
  let single_closed = measured.length() == 1 && measured[0].closed
  let builder = PathBuilder::new(false)
  let mut distance = dash_normalized_length(
    offset, offset_is_pct, total_len, true,
  )
  let mut dashed = 0.0
  let mut draw = true
  let mut dash_index = 0
  let mut steps = 0
  let n_dashes = dashes.length()
  while dashed < total_len - TRIM_EPS && steps < MAX_DASH_SEGMENTS {
    let d = dashes[dash_index % n_dashes]
    dash_index += 1
    steps += 1
    let mut dash_len = dash_normalized_length(d.0, d.1, total_len, false)
    if dash_len > total_len {
      dash_len = total_len
    }
    let mut end_len = distance + dash_len
    if end_len > total_len {
      end_len -= total_len
      if draw {
        if distance < total_len - TRIM_EPS {
          emit_multi_contour_segment(
            measured, distance, total_len, builder, true,
          )
          emit_multi_contour_segment(
            measured,
            0.0,
            end_len,
            builder,
            !single_closed,
          )
        } else {
          emit_multi_contour_segment(measured, 0.0, end_len, builder, true)
        }
      }
      distance = end_len - dash_len
    } else if draw {
      emit_multi_contour_segment(measured, distance, end_len, builder, true)
    }
    distance += dash_len
    dashed += dash_len
    draw = !draw
  }
  builder.flush()
  builder.out
}
