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
  /// Follow-path modifiers in child order, absent for ordinary groups.
  /// A path replaces the group's translation even when the path is empty.
  follow : Array[TextFollowPathDraw]?
  /// Axis targets in child order, including repeated tags. Interpolate from
  /// the style coordinate by the range coverage before measuring the text.
  /// Absent when the group has no variation modifiers.
  variations : Array[TextAxis]?
}

///|
/// Modifiers of a text that can change its characters in the current frame.
/// Variation modifiers affect glyph advances inside the original layout box.
#derive(ToJson)
pub struct TextModifiersDraw {
  groups : Array[TextModifierGroupDraw]
  /// Line and paragraph separators before each explicit line, in order. A host
  /// adds them to its own character count to index characters as the ranges do.
  line_breaks : Array[Int32]
}

///|
/// The axes the variation modifiers of these groups change.
fn TextModifiersDraw::varied_axes(self : TextModifiersDraw) -> Set[String] {
  let tags : Set[String] = Set([])
  for group in self.groups {
    if group.variations is Some(variations) {
      for axis in variations {
        tags.insert(axis.tag)
      }
    }
  }
  tags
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
// Count only descendants that belong to this shape, stopping at nested shapes.
fn followed_path_count(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  id : Int32,
) -> Int32 {
  let mut count = 0
  for child in children[id] {
    let kind = objects[child].kind
    if is_path_kind(kind) {
      count += 1
    } else if kind is (2 | 40 | 41 | 147 | 508) {
      count += followed_path_count(objects, children, child)
    }
  }
  count
}

///|
fn index_text_modifiers(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  warnings : Set[String],
) -> TextPathTargets {
  let plan = TextPathTargets::new()
  let counts : Map[Int32, Int32] = Map([])
  for i in 1..<objects.length() {
    let kind = objects[i].kind
    let parent_kind = match kind {
      159 => 134
      158 | 162 | 547 => 159
      _ => continue
    }
    let parent = int_field(objects[i], 5, 0)
    if !(objects.get(parent) is Some(p) && p.kind == parent_kind) {
      warnings.insert(@rive.type_name(kind))
      continue
    }
    match kind {
      158 => {
        let run = int_field(objects[i], 378, -1)
        if run >= 0 && !(objects.get(run) is Some(r) && r.kind == 135) {
          warnings.insert("TextModifierRange")
        }
      }
      547 => {
        let target = int_field(objects[i], 778, -1)
        guard objects.get(target) is Some(obj) &&
          plan.by_modifier.length() < MAX_TEXT_PATH_MODIFIERS else {
          warnings.insert("TextFollowPathModifier")
          continue
        }
        if obj.kind == 3 {
          let count = counts.get_or_init(target, () => {
            followed_path_count(objects, children, target)
          })
          if count > TEXT_PATH_SAMPLE_BUDGET / 2 {
            warnings.insert("TextFollowPathModifier")
            continue
          }
        } else if is_path_kind(obj.kind) {
          plan.direct.insert(target)
        } else {
          warnings.insert("TextFollowPathModifier")
          continue
        }
        plan.by_modifier[i] = target
      }
      162 =>
        if !(objects[i].props.get(320) is Some(@rive.Uint(tag)) &&
          is_text_axis_tag(tag)) {
          warnings.insert("TextVariationModifier")
        }
      _ => ()
    }
  }
  plan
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
// Why: a bare TextShapeModifier leaves the whole group unsupported.
fn Frame::has_unsupported_text_modifier(f : Frame, group : Int32) -> Bool {
  f.children[group].exists(child => f.objects[child].kind == 161)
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
/// the current frame. Animation and bindings are already applied. The paths of
/// the follow-path modifiers are read in `text_world`, the space of the text.
fn Frame::text_modifiers(
  f : Frame,
  id : Int32,
  runs : Array[(Int32, Int32, String)],
  scalars : TextScalarMap,
  text_world : Matrix,
  overrides : Map[Int32, Matrix],
  path_sizes? : Map[Int32, (Double, Double)],
) -> TextModifiersDraw? {
  let run_spans : Map[Int32, (Int32, Int32)] = Map([])
  for j in 0..<runs.length() {
    let run_id = runs[j].0
    if !run_spans.contains(run_id) {
      run_spans[run_id] = scalars.runs[j]
    }
  }
  let groups : Array[TextModifierGroupDraw] = []
  // Why: the modifiers of a text that follow one target read its path once.
  let paths : Map[Int32, TextFollowGeometry?] = Map([])
  for group in f.children[id] {
    if f.objects[group].kind != 159 || f.has_unsupported_text_modifier(group) {
      continue
    }
    let follow : Array[TextFollowPathDraw] = []
    let variations : Array[TextAxis] = []
    for child in f.children[group] {
      let kind = f.objects[child].kind
      if kind == 547 {
        follow.push(
          f.text_follow_path(child, text_world, overrides, paths, path_sizes?),
        )
      } else if kind == 162 {
        let tag = f.uint(child, 320, 0U)
        if is_text_axis_tag(tag) {
          variations.push({
            tag: decode_tag(tag),
            value: f.num(child, 321, 0.0),
          })
        }
      }
    }
    let flags = f.choice(group, 335)
    // Why: path and font modifiers apply independently of the transform flags.
    if flags == 0 && follow.is_empty() && variations.is_empty() {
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
      follow: if follow.is_empty() {
        None
      } else {
        Some(follow)
      },
      variations: if variations.is_empty() {
        None
      } else {
        Some(variations)
      },
    })
  }
  if groups.is_empty() {
    None
  } else {
    Some({ groups, line_breaks: scalars.line_breaks, })
  }
}
