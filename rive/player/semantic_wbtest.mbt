///|
test "normalize_semantic_label trims and collapses ASCII whitespace" {
  assert_eq(normalize_semantic_label("  Hello   world \t\n "), "Hello world")
  assert_eq(normalize_semantic_label("   "), "")
  assert_eq(normalize_semantic_label("Homer  Simpson"), "Homer Simpson")
}

///|
test "resolve_semantic_state_flags merges bit overrides and tri-state check field without clobbering neighbors" {
  let obj : @rive.RivObject = {
    kind: 668,
    props: Map([
      (5, @rive.Uint(0U)),
      (988, @rive.Uint(2U | 16U)), // Selected | Toggled
    ]),
  }
  let frame = {
    ..Frame::new([{ kind: 1, props: Map([]), }, obj], [[1], []]),
    pose: Map([
      ((1, 998), @rive.Uint(2U)), // isChecked = Mixed (2 -> bits 2..3 = 8)
      ((1, 996), @rive.Flag(true)), // isExpanded = true (bit 0)
    ]),
  }
  let flags = resolve_semantic_state_flags(frame, 1)
  assert_eq(flags, 1U | 2U | 8U | 16U)
  // Narrowing isChecked to 1 clears the high bit of the 2-bit field while preserving Selected/Toggled.
  frame.pose[(1, 998)] = @rive.Uint(1U)
  frame.pose[(1, 997)] = @rive.Flag(false) // clear Selected
  let flags2 = resolve_semantic_state_flags(frame, 1)
  assert_eq(flags2, 1U | 4U | 16U)
}

///|
test "semantic focus requires an exposed key and an eligible FocusData sibling" {
  let p = load(
    invalid_rect_file(extra=[
      rig_obj(653, [(5, @rive.Uint(1U))]),
      rig_obj(668, [
        (5, @rive.Uint(1U)),
        (982, @rive.Uint(1U)),
        (983, @rive.Text("Open")),
      ]),
      rig_obj(2, [(5, @rive.Uint(1U))]),
      rig_obj(653, [(5, @rive.Uint(7U))]),
      rig_obj(668, [
        (5, @rive.Uint(7U)),
        (982, @rive.Uint(7U)),
        (983, @rive.Text("Caption")),
      ]),
    ]),
  ).play()
  guard p.semantic_nodes() is [button, caption] else { fail("missing nodes") }
  p.frame.pose[(6, 983)] = @rive.Text("")
  assert_eq(p.semantic_nodes().map(n => n.label), ["Caption"])
  assert_false(p.focus_semantic(caption.key))
  p.frame.pose[(6, 1004)] = @rive.Flag(true)
  assert_true(p.semantic_nodes().is_empty())
  assert_false(p.focus_semantic(button.key))
  assert_false(p.has_focus())
  p.frame.pose[(6, 1004)] = @rive.Flag(false)
  p.frame.pose[(5, 953)] = @rive.Flag(false)
  assert_false(p.focus_semantic(button.key))
  assert_false(p.has_focus())
  p.frame.pose[(5, 953)] = @rive.Flag(true)
  assert_true(p.focus_semantic(button.key))
  assert_eq(p.semantic_nodes()[0].state_flags & 128U, 128U)
}

///|
test "semantic_nodes report authored value, hint and heading level and never derive them from labels" {
  // An unnamed button owns a text node and a labelled button.
  let movie = load(
    invalid_rect_file(extra=[
      rig_obj(2, [(5, @rive.Uint(1U))]),
      rig_obj(668, [(5, @rive.Uint(5U)), (982, @rive.Uint(1U))]),
      rig_obj(2, [(5, @rive.Uint(5U))]),
      rig_obj(668, [
        (5, @rive.Uint(7U)),
        (982, @rive.Uint(7U)),
        (983, @rive.Text("Dusk")),
        (984, @rive.Text("75")),
        (985, @rive.Text("Drag")),
      ]),
      rig_obj(2, [(5, @rive.Uint(5U))]),
      rig_obj(668, [
        (5, @rive.Uint(9U)),
        (982, @rive.Uint(1U)),
        (983, @rive.Text("Inner")),
      ]),
      rig_obj(668, [
        (5, @rive.Uint(1U)),
        (982, @rive.Uint(1U)),
        (983, @rive.Text("Dawn")),
        (984, @rive.Text("25%")),
        (985, @rive.Text("Select dawn")),
        (986, @rive.Uint(3U)),
      ]),
    ]),
  )
  let p = movie.play()
  let by_label = fn(label : String) -> Array[SemanticNode] {
    p.semantic_nodes().filter(n => n.label == label)
  }
  guard by_label("Dawn") is [dawn] else { fail("missing Dawn") }
  assert_eq(
    (dawn.value, dawn.hint, dawn.heading_level),
    ("25%", "Select dawn", 3U),
  )

  // Only the label of the text child is borrowed.
  guard by_label("Dusk") is [parent] else { fail("missing Dusk") }
  assert_eq((parent.value, parent.hint, parent.heading_level), ("", "", 0U))
  // The node carrying the borrowed label is the parent of the remaining child.
  guard by_label("Inner") is [inner] else { fail("missing Inner") }
  assert_eq(inner.parent_key, parent.key)

  // Pose text keeps its whitespace, Unicode and newlines exactly.
  p.frame.pose[(11, 984)] = @rive.Text("  花🌙  50 %  ")
  p.frame.pose[(11, 985)] = @rive.Text("装饰\n音量  ")
  guard by_label("Dawn") is [exact] else { fail("missing Dawn") }
  assert_eq(
    (exact.value, exact.hint),
    ("  花🌙  50 %  ", "装饰\n音量  "),
  )
}

///|
test "keyed semantic text and heading level follow each player's timeline" {
  let movie = load(
    invalid_rect_file(extra=[
      rig_obj(668, [
        (5, @rive.Uint(1U)),
        (982, @rive.Uint(1U)),
        (983, @rive.Text("Dawn")),
        (984, @rive.Text("25%")),
      ]),
      rig_obj(31, [(56, @rive.Uint(60U)), (57, @rive.Uint(60U))]),
      rig_obj(25, [(51, @rive.Uint(5U))]),
      rig_obj(26, [(53, @rive.Uint(984U))]),
      rig_obj(142, [(67, @rive.Uint(0U)), (280, @rive.Text("50"))]),
      rig_obj(142, [(67, @rive.Uint(30U)), (280, @rive.Text("75"))]),
      rig_obj(26, [(53, @rive.Uint(985U))]),
      rig_obj(142, [(67, @rive.Uint(0U)), (280, @rive.Text("Select dawn"))]),
      rig_obj(142, [(67, @rive.Uint(30U)), (280, @rive.Text("Drag to adjust"))]),
      rig_obj(26, [(53, @rive.Uint(986U))]),
      rig_obj(450, [(67, @rive.Uint(0U)), (631, @rive.Uint(3U))]),
      rig_obj(450, [(67, @rive.Uint(30U)), (631, @rive.Uint(2U))]),
    ]),
  )
  let keyed = movie.play(clip=0)
  let authored = movie.play_static()
  let text = fn(p : Player) -> (String, String, UInt32) {
    guard p.semantic_nodes() is [n] else { abort("expected one node") }
    (n.value, n.hint, n.heading_level)
  }
  keyed.advance(1.0 / 60.0)
  assert_eq(text(keyed), ("50", "Select dawn", 3U))
  assert_eq(text(authored), ("25%", "", 0U))
  keyed.advance(29.0 / 60.0)
  assert_eq(text(keyed), ("75", "Drag to adjust", 2U))
  assert_eq(text(authored), ("25%", "", 0U))
}

///|
test "sort_semantic_children orders by top-to-bottom left-to-right and preserves tie order" {
  let mk = fn(
    key : String,
    valid : Bool,
    min_x : Double,
    min_y : Double,
  ) -> RawSemanticNode {
    {
      key,
      is_boundary: false,
      hidden: false,
      focus_scope_id: 0,
      owner_id: 0,
      sd_id: 1,
      host_path: [],
      role: 7,
      label: key,
      state_flags: 0U,
      trait_flags: 0U,
      value: "",
      hint: "",
      heading_level: 0U,
      bounds: {
        valid,
        min_x,
        min_y,
        max_x: if valid {
          min_x + 10.0
        } else {
          min_x
        },
        max_y: if valid {
          min_y + 10.0
        } else {
          min_y
        },
      },
      actions: [],
      children: [],
    }
  }
  let arena = [
    mk("empty1", false, 0.0, 0.0),
    mk("bottom", true, 0.0, 200.0),
    mk("tieA", true, 10.0, 50.0),
    mk("tieB", true, 10.0, 50.0),
    mk("topLeft", true, 0.0, 50.0),
    mk("empty2", false, 0.0, 0.0),
  ]
  let roots = [0, 1, 2, 3, 4, 5]
  sort_semantic_children(arena, roots, 0)
  assert_eq(roots.map(i => arena[i].key), [
    "topLeft", "tieA", "tieB", "bottom", "empty1", "empty2",
  ])
}

///|
test "derive_labels_visit derives text over image, excludes textField, and keeps explicit labels" {
  let mk = fn(
    key : String,
    role : Int32,
    label : String,
    children : Array[Int32],
  ) -> RawSemanticNode {
    {
      key,
      is_boundary: false,
      hidden: false,
      focus_scope_id: 0,
      owner_id: 0,
      sd_id: 1,
      host_path: [],
      role,
      label,
      state_flags: 0U,
      trait_flags: 0U,
      value: "",
      hint: "",
      heading_level: 0U,
      bounds: empty_semantic_bounds(),
      actions: [],
      children,
    }
  }
  let arena = [
    mk("btn", 1, "", [1, 2]),
    mk("img", 8, "Icon", []),
    mk("txt", 7, "  Play  ", []),
    mk("tf", 6, "", [4]),
    mk("tf_txt", 7, "Search", []),
    mk("explicit_btn", 1, "Explicit", [6]),
    mk("explicit_child", 7, "Child", []),
  ]
  let derived : Map[Int32, String] = Map([])
  let excluded : Set[Int32] = Set([])
  for r in [0, 3, 5] {
    derive_labels_visit(arena, r, derived, excluded, 0)
  }
  assert_eq(derived.get(0), Some("Play"))
  assert_true(excluded.contains(1))
  assert_true(excluded.contains(2))
  assert_eq(derived.get(3), None)
  assert_false(excluded.contains(4))
  assert_eq(derived.get(5), None)
  assert_false(excluded.contains(6))
}

///|
test "Unicode label remains valid at the bound" {
  let prefix = "x".repeat(4095)
  let sample = "🐬中文"
  let normalized = normalize_semantic_label(prefix + sample)
  assert_eq(normalized.length(), 4095)
  assert_eq(normalize_semantic_label(sample), sample)
  // Exact fit at 4094 + 2 = 4096 keeps the full supplementary code point.
  let exact = normalize_semantic_label("x".repeat(4094) + "🐬tail")
  assert_eq(exact.length(), 4096)
  assert_eq(exact, "x".repeat(4094) + "🐬")
  // Trailing whitespace before a truncated character must not emit a trailing space.
  assert_eq(normalize_semantic_label(prefix + "   a").length(), 4095)
  assert_eq(normalize_semantic_label(prefix + "   🐬").length(), 4095)
}

///|
test "infer_text_semantic_label truncates at full code points across runs" {
  let frame = Frame::new(
    [
      { kind: 1, props: Map([]), },
      { kind: 134, props: Map([(5, @rive.Uint(0U))]), },
      {
        kind: 135,
        props: Map([(5, @rive.Uint(1U)), (268, @rive.Text("x".repeat(4095)))]),
      },
      {
        kind: 135,
        props: Map([(5, @rive.Uint(1U)), (268, @rive.Text("🐬中文"))]),
      },
      {
        kind: 135,
        props: Map([(5, @rive.Uint(1U)), (268, @rive.Text("tail"))]),
      },
    ],
    [[1], [2, 3, 4], [], [], []],
  )
  let inferred = infer_text_semantic_label(frame, 1)
  assert_eq(inferred.length(), 4095)
  assert_eq(inferred, "x".repeat(4095))
  // Single overlong run stops before splitting the supplementary code point.
  let single = Frame::new(
    [
      { kind: 1, props: Map([]), },
      { kind: 134, props: Map([(5, @rive.Uint(0U))]), },
      {
        kind: 135,
        props: Map([
          (5, @rive.Uint(1U)),
          (268, @rive.Text("x".repeat(4095) + "🐬" + "y".repeat(2000))),
        ]),
      },
    ],
    [[1], [2], []],
  )
  assert_eq(infer_text_semantic_label(single, 1), "x".repeat(4095))
}

///|
test "derive_labels_visit handles Unicode and overlong child text without splitting surrogates" {
  let mk = fn(
    key : String,
    role : Int32,
    label : String,
    children : Array[Int32],
  ) -> RawSemanticNode {
    {
      key,
      is_boundary: false,
      hidden: false,
      focus_scope_id: 0,
      owner_id: 0,
      sd_id: 1,
      host_path: [],
      role,
      label,
      state_flags: 0U,
      trait_flags: 0U,
      value: "",
      hint: "",
      heading_level: 0U,
      bounds: empty_semantic_bounds(),
      actions: [],
      children,
    }
  }
  let arena = [
    mk("btn", 1, "", [1, 2, 3]),
    mk("t1", 7, "x".repeat(4094), []),
    mk("t2", 7, "🐬中文", []),
    mk("t3", 7, "after", []),
    mk("btn2", 1, "", [5, 6]),
    mk("u1", 7, "  🐬  ", []),
    mk("u2", 7, "  中文  ", []),
    mk("btn3", 1, "", [8, 9]),
    mk("f1", 7, "x".repeat(4093), []),
    mk("f2", 7, "🐬tail", []),
    mk("btn4", 1, "", [11]),
    mk("huge", 7, "   " + "x".repeat(4095) + "🐬" + "z".repeat(4000), []),
  ]
  let derived : Map[Int32, String] = Map([])
  let excluded : Set[Int32] = Set([])
  for r in [0, 4, 7, 10] {
    derive_labels_visit(arena, r, derived, excluded, 0)
  }
  // 4094 'x' + 1 space + 2-unit '🐬' = 4097 > 4096 -> stops at 4094 without trailing space or 'after'.
  assert_eq(derived.get(0), Some("x".repeat(4094)))
  assert_true(excluded.contains(1))
  assert_true(excluded.contains(2))
  assert_true(excluded.contains(3))
  assert_eq(derived.get(4), Some("🐬 中文"))
  assert_true(excluded.contains(5))
  assert_true(excluded.contains(6))
  // 4093 'x' + 1 space + 2-unit '🐬' = 4096 -> exact fit preserves full '🐬'.
  assert_eq(derived.get(7), Some("x".repeat(4093) + " 🐬"))
  // Overlong single child with leading whitespace truncates cleanly at 4095 before '🐬'.
  assert_eq(derived.get(10), Some("x".repeat(4095)))
}
