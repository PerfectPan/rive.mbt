///|
/// One TextModifierRange (158) of a text's modifier group: where the group
/// applies, with its values for the current frame.
#derive(ToJson)
pub struct TextModifierRangeDraw {
  /// 0 counts characters and keeps a combined sequence as one, 1 counts them
  /// skipping whitespace, 2 words, 3 lines.
  units : Int32
  /// 0 spans a fraction of the units, 1 addresses units by index.
  measure : Int32
  /// How the range combines with the ranges before it: 0 add, 1 subtract,
  /// 2 multiply, 3 min, 4 max, 5 difference.
  mode : Int32
  clamp : Bool
  modify_from : Double
  modify_to : Double
  falloff_from : Double
  falloff_to : Double
  strength : Double
  offset : Double
  /// `[start, end)` limits the range to these Unicode scalars, counted over
  /// every run of the text with its line and paragraph separators, as the
  /// upstream runtime counts them. Empty selects the whole text.
  run : Array[Int32]
  /// `[x1, y1, x2, y2]` eases both falloffs. Empty is linear.
  ease : Array[Double]
}

///|
/// A TextModifierGroup (159) of a text: what it does to the characters its
/// ranges select, with its values for the current frame.
#derive(ToJson)
pub struct TextModifierGroupDraw {
  id : Int32
  /// Bit set: 1 moves the origin, 4 translates, 8 rotates, 16 scales, 32 sets
  /// the opacity and 64 applies that opacity outside the ranges instead of
  /// inside them.
  flags : Int32
  x : Double
  y : Double
  /// Radians.
  rotation : Double
  scale_x : Double
  scale_y : Double
  origin_x : Double
  origin_y : Double
  opacity : Double
  ranges : Array[TextModifierRangeDraw]
}

///|
/// Modifiers of a text that can change its characters in the current frame.
/// Layout never depends on them.
#derive(ToJson)
pub struct TextModifiersDraw {
  groups : Array[TextModifierGroupDraw]
  /// Line and paragraph separators before each explicit line, in order. A host
  /// adds them to its own character count to index characters as the ranges do.
  line_breaks : Array[Int32]
}

///|
/// Where the upstream runtime finds every character of a text: the runs in
/// order, separators included.
priv struct TextScalarMap {
  /// `[start, end)` of each run.
  runs : Array[(Int32, Int32)]
  /// Line and paragraph separators before each explicit line, in order.
  line_breaks : Array[Int32]
}

///|
// Why: upstream refuses the file when a group or a range hangs off another
// parent, or when a range names something other than a TextValueRun. The host
// keeps drawing the text and reports what it left out.
fn validate_text_modifier_warnings(
  objects : Array[@rive.RivObject],
  warnings : Set[String],
) -> Unit {
  for i in 1..<objects.length() {
    let kind = objects[i].kind
    if kind != 159 && kind != 158 {
      continue
    }
    let parent = int_field(objects[i], 5, 0)
    let parent_kind = if kind == 159 { 134 } else { 159 }
    if !(objects.get(parent) is Some(p) && p.kind == parent_kind) {
      warnings.insert(@rive.type_name(kind))
      continue
    }
    if kind == 158 {
      let run = int_field(objects[i], 378, -1)
      if run >= 0 && !(objects.get(run) is Some(r) && r.kind == 135) {
        warnings.insert("TextModifierRange")
      }
    }
  }
}

///|
/// An enumerated or bit-set property. A value outside Int32 has no bits the
/// host could test, so it counts as unset.
fn Frame::choice(f : Frame, id : Int32, key : Int32) -> Int32 {
  let value = f.num(id, key, 0.0)
  if value >= 0.0 && value <= 2147483647.0 {
    value.to_int()
  } else {
    0
  }
}

///|
// Why: a shape or follow-path modifier reshapes or repaths the glyphs, which
// only a shaper can do. Its group draws unmodified; its warning stays.
fn Frame::has_unsupported_text_modifier(f : Frame, group : Int32) -> Bool {
  for child in f.children[group] {
    let kind = f.objects[child].kind
    if kind == 161 || kind == 162 || kind == 547 {
      return true
    }
  }
  false
}

///|
// Why: one lookup per range keeps a text with many ranges and runs linear.
fn Frame::text_modifier_range(
  f : Frame,
  id : Int32,
  run_spans : Map[Int32, (Int32, Int32)],
) -> TextModifierRangeDraw {
  let ease : Array[Double] = []
  let run : Array[Int32] = []
  // The last cubic interpolator child is the one in use.
  for child in f.children[id] {
    if f.objects[child].kind == 163 {
      ease.clear()
      ease.push(f.num(child, 337, 0.42))
      ease.push(f.num(child, 338, 0.0))
      ease.push(f.num(child, 339, 0.58))
      ease.push(f.num(child, 340, 1.0))
    }
  }
  let raw_run = f.uint(id, 378, 0xFFFF_FFFFU)
  if raw_run <= 2147483647U {
    match run_spans.get(raw_run.reinterpret_as_int()) {
      Some((start, end)) => {
        run.push(start)
        run.push(end)
      }
      None => ()
    }
  }
  {
    units: f.choice(id, 316),
    measure: f.choice(id, 325),
    mode: f.choice(id, 326),
    clamp: f.num(id, 333, 0.0) != 0.0,
    modify_from: f.num(id, 327, 0.0),
    modify_to: f.num(id, 336, 1.0),
    falloff_from: f.num(id, 317, 0.0),
    falloff_to: f.num(id, 318, 1.0),
    strength: f.num(id, 334, 1.0),
    offset: f.num(id, 319, 0.0),
    run,
    ease,
  }
}

///|
/// The modifier groups (159) under a Text (134) that can change a character in
/// the current frame. Animation and bindings are already applied.
fn Frame::text_modifiers(
  f : Frame,
  id : Int32,
  runs : Array[(Int32, Int32, String)],
  scalars : TextScalarMap,
) -> TextModifiersDraw? {
  let run_spans : Map[Int32, (Int32, Int32)] = Map([])
  for j in 0..<runs.length() {
    let run_id = runs[j].0
    if !run_spans.contains(run_id) {
      run_spans[run_id] = scalars.runs[j]
    }
  }
  let groups : Array[TextModifierGroupDraw] = []
  for group in f.children[id] {
    let flags = f.choice(group, 335)
    if f.objects[group].kind != 159 ||
      f.has_unsupported_text_modifier(group) ||
      flags == 0 {
      continue
    }
    let ranges : Array[TextModifierRangeDraw] = []
    for range in f.children[group] {
      if f.objects[range].kind == 158 {
        ranges.push(f.text_modifier_range(range, run_spans))
      }
    }
    groups.push({
      id: group,
      flags,
      x: f.num(group, 322, 0.0),
      y: f.num(group, 323, 0.0),
      rotation: f.num(group, 332, 0.0),
      scale_x: f.num(group, 330, 1.0),
      scale_y: f.num(group, 331, 1.0),
      origin_x: f.num(group, 328, 0.0),
      origin_y: f.num(group, 329, 0.0),
      opacity: f.num(group, 324, 1.0),
      ranges,
    })
  }
  if groups.is_empty() {
    None
  } else {
    Some({ groups, line_breaks: scalars.line_breaks, })
  }
}
