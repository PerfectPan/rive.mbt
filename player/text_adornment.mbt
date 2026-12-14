///|
/// The background of a text style (TextStyleBackground, 1069): one rectangle
/// per glyph of every run using the style. Touching rectangles join into one
/// outline, which `cornerRadius` rounds.
#derive(ToJson)
pub struct TextBackgroundDraw {
  /// Corner radius in the text's local units. Zero keeps square corners.
  corner_radius : Double
  /// Fill and stroke in child order, under the draw's transform, opacity and
  /// masks.
  paints : Array[Paint]
}

///|
/// An underline or strikethrough of a text style (TextStyleDecoration, 207):
/// one bar per line under or through the glyphs of every run using the style.
#derive(ToJson)
pub struct TextDecorationDraw {
  /// 0 is an underline and paints behind the glyphs, 1 a strikethrough and
  /// paints over them.
  kind : Int32
  /// Bar height in the text's local units. A negative value uses the thickness
  /// the run's font reports.
  thickness : Double
  /// Distance added below the position the run's font reports. Positive moves
  /// down, toward the next line.
  offset : Double
  /// Fill and stroke in child order, under the draw's transform, opacity and
  /// masks.
  paints : Array[Paint]
}

///|
// Why: a child paint with no explicit blend mode inherits from the text.
fn Frame::adornment_paints(
  f : Frame,
  id : Int32,
  owner : Int32,
) -> Array[Paint] {
  let paints : Array[Paint] = []
  for child in f.children[id] {
    let kind = f.objects[child].kind
    if kind == 20 || kind == 24 {
      if f.paint(child, owner, []) is Some(paint) {
        paints.push(paint)
      }
    }
  }
  paints
}

///|
fn Frame::text_background(
  f : Frame,
  id : Int32,
  owner : Int32,
) -> TextBackgroundDraw? {
  let paints = f.adornment_paints(id, owner)
  if paints.is_empty() {
    None
  } else {
    Some({ corner_radius: f.num(id, 1071, 0.0).max(0.0), paints, })
  }
}

///|
fn Frame::text_decoration(
  f : Frame,
  id : Int32,
  owner : Int32,
) -> TextDecorationDraw? {
  let thickness = f.num(id, 1150, -1.0)
  // Why: thickness == 0 draws nothing in TextStyleDecoration::addGlyph, whereas
  // negative values select the font's own underline/strikeout thickness.
  if thickness == 0.0 {
    return None
  }
  let paints = f.adornment_paints(id, owner)
  if paints.is_empty() {
    None
  } else {
    let raw_kind = f.num(id, 1149, 0.0).to_int()
    Some({
      kind: if raw_kind == 1 {
        1
      } else {
        0
      },
      thickness,
      offset: f.num(id, 1151, 0.0),
      paints,
    })
  }
}

///|
fn text_style_draws(style : TextStyleDraw) -> Bool {
  !(style.paints.is_empty() &&
  style.background is None &&
  style.decorations.is_empty())
}

///|
// Why: a trim on a glyph paint needs the glyph outlines, which only the host's
// shaper has. The text still draws, with whole glyphs, and the warning stays.
fn validate_text_glyph_effect_warnings(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  warnings : Set[String],
) -> Unit {
  for i in 1..<objects.length() {
    if !is_text_style_kind(objects[i].kind) {
      continue
    }
    for paint in children[i] {
      let kind = objects[paint].kind
      if kind != 20 && kind != 24 {
        continue
      }
      for effect in children[paint] {
        if objects[effect].kind == 47 {
          warnings.insert("TrimPath")
        }
      }
    }
  }
}

///|
// Why: trim and dash effects need the glyph edges available only after host layout.
fn validate_text_adornment_warnings(
  objects : Array[@rive.RivObject],
  children : Array[Array[Int32]],
  warnings : Set[String],
) -> Unit {
  for i in 1..<objects.length() {
    let kind = objects[i].kind
    if kind != 1069 && kind != 207 {
      continue
    }
    let parent = int_field(objects[i], 5, 0)
    if !(objects.get(parent) is Some(p) && p.kind == 137) {
      warnings.insert(@rive.type_name(kind))
      continue
    }
    if kind == 207 {
      match objects[i].props.get(1149) {
        None | Some(@rive.Uint(0U)) | Some(@rive.Uint(1U)) => ()
        _ => warnings.insert("TextStyleDecoration")
      }
    }
    for paint in children[i] {
      let pk = objects[paint].kind
      if pk == 20 || pk == 24 {
        for effect in children[paint] {
          let ek = objects[effect].kind
          if ek == 47 || ek == 506 {
            warnings.insert(@rive.type_name(ek))
          }
        }
      }
    }
  }
}
