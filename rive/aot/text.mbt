///|
/// Why: an independent text-only sibling can be omitted only when its local
/// static label graph is fully understood without fonts, assets or animation.
/// Selected or reachable text remains unsupported.
fn text_component_kind(kind : Int32) -> Bool {
  kind is (134 | 135 | 137)
}

///|
fn validate_text_sibling(
  objects : Array[@rive.RivObject],
  start : Int32,
  stop : Int32,
) -> Unit raise {
  let mut comp_stop = stop
  for i = start + 1; i < stop; i = i + 1 {
    if objects[i].kind is (31 | 53) {
      comp_stop = i
      break
    }
  }
  guard comp_stop == stop else {
    fail("unsupported text sibling animation or machine")
  }
  let n = comp_stop - start
  guard n > 1 else { fail("invalid text sibling") }
  let children : Array[Array[Int32]] = Array::makei(n, fn(_) { [] })
  for i in 1..<n {
    let obj = objects[start + i]
    guard obj.kind is (134 | 135 | 137 | 20 | 18) else {
      fail("unsupported record \{obj.kind} " + @rive.type_name(obj.kind))
    }
    let parent = component_parent_id(obj, n)
    guard parent >= 0 && parent < n else { fail("invalid text parent") }
    children[parent].push(i)
    match obj.kind {
      134 =>
        if objects[start + parent].kind != 1 {
          fail("invalid text parent")
        }
      137 => {
        if objects[start + parent].kind != 134 {
          fail("invalid text style parent")
        }
        match obj.get(274) {
          Some(@rive.Float32(v)) =>
            if !v.is_finite() || v <= 0.0 {
              fail("invalid text style size")
            }
          _ => fail("invalid text style size")
        }
      }
      135 => {
        if objects[start + parent].kind != 134 {
          fail("invalid text run parent")
        }
        match obj.get(268) {
          Some(@rive.Text(s)) =>
            if s.is_empty() {
              fail("invalid text run content")
            }
          _ => fail("invalid text run content")
        }
        let style_ref = match obj.get(272) {
          Some(@rive.Uint(v)) if v > 0U && v <= 8192U => v.reinterpret_as_int()
          _ => fail("invalid text run style")
        }
        if style_ref >= n {
          fail("invalid text run style")
        }
        let style = objects[start + style_ref]
        if style.kind != 137 {
          fail("invalid text run style type")
        }
        if component_parent_id(style, n) != parent {
          fail("invalid text run style owner")
        }
      }
      20 => {
        if objects[start + parent].kind != 137 {
          fail("invalid text fill parent")
        }
        for k, _ in obj.props {
          if k != 5 {
            if k is (40 | 41 | 747) {
              fail("unsupported text fill rule or blend")
            }
            fail("unsupported text fill property \{k}")
          }
        }
      }
      _ => {
        if objects[start + parent].kind != 20 {
          fail("invalid text solid parent")
        }
        for k, _ in obj.props {
          if k != 5 && k != 37 {
            fail("unsupported text solid property \{k}")
          }
        }
        if !(obj.get(37) is Some(@rive.Color(_))) {
          fail("invalid text solid color")
        }
      }
    }
  }
  let mut texts = 0
  for i in 1..<n {
    let obj = objects[start + i]
    if obj.kind != 134 {
      continue
    }
    texts += 1
    let mut styles = 0
    let mut runs = 0
    for child in children[i] {
      if objects[start + child].kind == 137 {
        styles += 1
      } else if objects[start + child].kind == 135 {
        runs += 1
      } else {
        fail("unsupported text child")
      }
    }
    guard styles > 0 && runs > 0 else {
      fail("text label requires a style and a text run")
    }
    for child in children[i] {
      if objects[start + child].kind != 137 {
        continue
      }
      let fills = children[child]
      guard fills.length() == 1 && objects[start + fills[0]].kind == 20 else {
        fail("text style requires one fill")
      }
      let solid = children[fills[0]]
      guard solid.length() == 1 &&
        objects[start + solid[0]].kind == 18 &&
        children[solid[0]].is_empty() else {
        fail("text fill requires one solid color")
      }
    }
  }
  guard texts > 0 else { fail("invalid text sibling") }
}
