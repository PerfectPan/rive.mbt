///|
priv struct KeyFrameBindSpec {
  kf_kind : Int32
  flags : Int32
  converter_id : Int32
  source_path : Array[Int32]
}

///|
priv struct ClipKeyBinds {
  binds : Map[(Int32, Int32), KeyFrameBindSpec]
  has_unsupported : Bool
  converter_ids : Array[Int32]
}

///|
fn keyframe_value_prop_key(kind : Int32) -> Int32 {
  match kind {
    30 => 70
    37 => 88
    84 => 181
    142 => 280
    _ => -1
  }
}

///|
/// Attach trailing `DataBind` (446) / `DataBindContext` (447) records to each
/// surviving keyframe using the exact `RivFile.objects` indices produced by
/// `@rive.animations_with_key_sources`. Keeps keyframe bindings locked to the
/// single canonical track parse, invalid-object truncation, and stable sort.
fn extract_clip_key_binds(
  objects : Array[@rive.RivObject],
  track_sources : Array[Array[Int32]],
  manifest~ : Manifest = empty_manifest(),
) -> ClipKeyBinds {
  let binds : Map[(Int32, Int32), KeyFrameBindSpec] = Map([])
  let mut has_unsupported = false
  let converter_ids : Array[Int32] = []
  let total = objects.length()
  for ti, key_sources in track_sources {
    for ki, rec_idx in key_sources {
      if rec_idx < 0 || rec_idx >= total {
        continue
      }
      let kf_kind = objects[rec_idx].kind
      let expected_prop = keyframe_value_prop_key(kf_kind)
      let mut at = rec_idx + 1
      while at < total {
        let obj = objects[at]
        if obj.kind != 446 && obj.kind != 447 {
          break
        }
        let prop = int_field(obj, 586, -1)
        let flags = int_field(obj, 587, 0)
        let converter_id = int_field(obj, 660, -1)
        let source_path = data_bind_source_path(obj, flags)
        let to_target = (flags & 1) == 0 || (flags & 2) != 0
        if expected_prop >= 0 &&
          prop == expected_prop &&
          is_valid_bind_source_path(manifest, source_path, flags) &&
          to_target {
          // First valid bind on a keyframe wins, matching LinearAnimation::addKeyFrameBind.
          if !binds.contains((ti, ki)) {
            binds[(ti, ki)] = { kf_kind, flags, converter_id, source_path, }
            if converter_id >= 0 {
              converter_ids.push(converter_id)
            }
          }
        } else {
          has_unsupported = true
        }
        at += 1
      }
    }
  }
  { binds, has_unsupported, converter_ids, }
}

///|
/// The scope of bound keyframe `key` of `track`, with the interpolator site the
/// animation instance `eases` keeps for it. A bound keyframe is read where the
/// animation applies, ahead of that frame's advance, so it shows its value as of
/// the last step.
fn key_ease_scope(
  store : VmStore,
  eases : KeyEases,
  conv_id : Int32,
  track : Int32,
  key : Int32,
  source : (Int32, Int32),
) -> ConverterScope? {
  guard conv_id >= 0 &&
    store.catalog.converters.get(conv_id) is Some(conv) &&
    conv.reaches_ease else {
    return None
  }
  let site = eases.site(track, key, source)
  Some({
    once: None,
    site: -1,
    budget: MAX_CONVERTER_WORK,
    path: [],
    inputs: None,
    ease: Some({
      node: site.root,
      site: Some(site),
      clock: store.ease_clock,
      order: EASE_KEYFRAME,
      to_source: false,
    }),
  })
}

///|
fn eval_keyframe_bind(
  spec : KeyFrameBindSpec,
  fallback : @rive.RivValue,
  store : VmStore,
  vm_context : Array[Int32],
  track~ : Int32,
  key~ : Int32,
  eases~ : KeyEases? = None,
) -> @rive.RivValue {
  if vm_context.is_empty() || spec.source_path.is_empty() {
    return fallback
  }
  guard store.resolve_bind_path(vm_context, spec.source_path, spec.flags)
    is Some((inst_id, prop_idx)) else {
    if eases is Some(k) {
      k.forget(track, key)
    }
    return fallback
  }
  let cell = store.instances[inst_id].cells[prop_idx]
  let raw = read_cell_data_val(cell, inst_id, prop_idx)
  let scope : ConverterScope? = match eases {
    Some(k) =>
      key_ease_scope(
        store,
        k,
        spec.converter_id,
        track,
        key,
        (inst_id, prop_idx),
      )
    None => None
  }
  let converted = apply_converter(
    store,
    vm_context,
    spec.converter_id,
    raw,
    spec.flags,
    0,
    scope~,
  )
  match (spec.kf_kind, converted) {
    (30, Number(v)) if v.is_finite() => @rive.Float32(v)
    (30, UintVal(u)) => @rive.Float32(u.to_double())
    (37, Color(c)) => @rive.Color(c)
    (84, Boolean(b)) => @rive.Flag(b)
    (142, Text(s)) => @rive.Text(s)
    _ => fallback
  }
}

///|
fn resolve_track_key_value(
  key_binds : ClipKeyBinds?,
  track_idx : Int32,
  key_idx : Int32,
  fallback : @rive.RivValue,
  store : VmStore?,
  vm_context : Array[Int32],
  eases~ : KeyEases? = None,
) -> @rive.RivValue {
  match (key_binds, store) {
    (Some(kb), Some(st)) =>
      match kb.binds.get((track_idx, key_idx)) {
        Some(spec) =>
          eval_keyframe_bind(
            spec,
            fallback,
            st,
            vm_context,
            track=track_idx,
            key=key_idx,
            eases~,
          )
        None => fallback
      }
    _ => fallback
  }
}

///|
/// Why: a linear numeric track rounds the key times, fraction, product
/// and sum separately. Frame-based sampling remains available for seeks
/// and for the interpolation modes with their own curve math.
fn ClipPosition::linear_sample(
  self : ClipPosition,
  track : @rive.Track,
  resolve : (Int32, @rive.RivValue) -> @rive.RivValue,
) -> @rive.RivValue? {
  let keys = track.keys
  guard keys.length() > 1 && keys[0].value is @rive.Float32(_) else {
    return None
  }
  let index = match
    keys.binary_search_by(key => {
      (Float::from_int(key.frame) / self.fps).compare(self.seconds)
    }) {
    Ok(i) => return Some(resolve(i, keys[i].value))
    Err(i) => i
  }
  if index == 0 || index == keys.length() {
    return None
  }
  let from = keys[index - 1]
  let to = keys[index]
  guard from.interpolation is @rive.Linear &&
    from.interpolator is None &&
    from.value is @rive.Float32(_) &&
    to.value is @rive.Float32(_) else {
    return None
  }
  let start = Float::from_int(from.frame) / self.fps
  let end = Float::from_int(to.frame) / self.fps
  guard end > start &&
    resolve(index - 1, from.value) is @rive.Float32(x) &&
    resolve(index, to.value) is @rive.Float32(y) else {
    return None
  }
  let t = (self.seconds - start) / (end - start)
  let a = Float::from_double(x)
  let value = a + (Float::from_double(y) - a) * t
  if value.is_finite() {
    Some(@rive.Float32(value.to_double()))
  } else {
    // Why: opposite finite endpoints can overflow their Float difference.
    // Preserve the resolved values without stepping their bindings again.
    let fraction = t.to_double()
    Some(@rive.Float32(x * (1.0 - fraction) + y * fraction))
  }
}

///|
fn sample_track_bound(
  track : @rive.Track,
  track_idx : Int32,
  frame : Double,
  key_binds : ClipKeyBinds?,
  store : VmStore?,
  vm_context : Array[Int32],
  eases~ : KeyEases? = None,
  position? : ClipPosition,
) -> @rive.RivValue? {
  fn resolve(index : Int32, fallback : @rive.RivValue) -> @rive.RivValue {
    resolve_track_key_value(
      key_binds,
      track_idx,
      index,
      fallback,
      store,
      vm_context,
      eases~,
    )
  }
  if position is Some(p) && p.linear_sample(track, resolve) is Some(value) {
    return Some(value)
  }
  if key_binds is Some(kb) && !kb.binds.is_empty() && store is Some(_) {
    @rive.sample_with(track, frame, resolve)
  } else {
    @rive.sample(track, frame)
  }
}
