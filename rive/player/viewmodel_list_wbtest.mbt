///|
test "list items track duplicate List Index, reuse slots after removal, and keep shared refs" {
  // Model 0 ("Row"): List Index (564), label (443)
  //   inst 0 ("A"): label="A"
  //   inst 1 ("B"): label="B"
  // Model 1 ("Host"): items (434)
  //   inst 0 ("Default"): items = [(0,0), (0,1), (0,0)] (duplicate reference to A)
  let objects : Array[@rive.RivObject] = [
    rig_obj(435, [(557, @rive.Text("Row"))]),
    rig_obj(564, [(557, @rive.Text("List Index"))]),
    rig_obj(443, [(557, @rive.Text("label"))]),
    rig_obj(437, [(4, @rive.Text("A")), (566, @rive.Uint(0U))]),
    rig_obj(566, [(554, @rive.Uint(0U))]),
    rig_obj(433, [(554, @rive.Uint(1U)), (561, @rive.Text("A"))]),
    rig_obj(437, [(4, @rive.Text("B")), (566, @rive.Uint(0U))]),
    rig_obj(566, [(554, @rive.Uint(0U))]),
    rig_obj(433, [(554, @rive.Uint(1U)), (561, @rive.Text("B"))]),
    rig_obj(435, [(557, @rive.Text("Host"))]),
    rig_obj(434, [(557, @rive.Text("items"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(1U))]),
    rig_obj(441, [(554, @rive.Uint(0U))]),
    rig_obj(427, [(549, @rive.Uint(0U)), (550, @rive.Uint(0U))]),
    rig_obj(427, [(549, @rive.Uint(0U)), (550, @rive.Uint(1U))]),
    rig_obj(427, [(549, @rive.Uint(0U)), (550, @rive.Uint(0U))]),
    rig_obj(1, [
      (4, @rive.Text("Board")),
      (7, @rive.Float32(100.0)),
      (8, @rive.Float32(100.0)),
      (583, @rive.Uint(1U)),
    ]),
  ]
  let movie = load(invalid_encode(objects))
  let player = movie.play(board=0)

  let items0 = player.vm_store.list_items_at(player.vm_root, 0)
  assert_eq(items0.length(), 3)
  assert_eq(items0[0].inst_id, items0[2].inst_id)
  assert_true(items0[0].inst_id != items0[1].inst_id)
  // Shared instance A reports its last occurrence (2), B reports 1.
  assert_eq(player.vm_get("items/0/List Index").unwrap().number, 2.0)
  assert_eq(player.vm_get("items/1/List Index").unwrap().number, 1.0)
  assert_eq(player.vm_get("items/2/List Index").unwrap().number, 2.0)

  // Swap(0, 1) -> [B, A, A]: A still reports last occurrence 2.
  assert_true(player.vm_list_swap("items", 0, 1))
  assert_eq(player.vm_get("items/0/List Index").unwrap().number, 0.0)
  assert_eq(player.vm_get("items/1/List Index").unwrap().number, 2.0)

  // Removing the last occurrence of A (index 2) updates A's List Index back to 1
  // without reclaiming A because row 1 still references it.
  let live_before = player.vm_store.live_count
  assert_true(player.vm_list_remove("items", 2))
  assert_eq(player.vm_store.live_count, live_before)
  assert_eq(player.vm_get("items/1/label").unwrap().text, "A")
  assert_eq(player.vm_get("items/1/List Index").unwrap().number, 1.0)

  // Removing the final occurrence of A reclaims A's slot.
  assert_true(player.vm_list_remove("items", 1))
  assert_eq(player.vm_store.live_count, live_before - 1)

  // Repeated insert+remove well past MAX_VM_INSTANCES (512) must reuse freed slots.
  for _ in 0..<600 {
    assert_true(player.vm_list_insert("items", 1, "Row", instance="A"))
    assert_true(player.vm_list_remove("items", 1))
  }
  assert_eq(player.vm_list_length("items"), Some(1))
  assert_true(player.vm_store.live_count <= 4)
  assert_true(player.vm_store.instances.length() <= 4)
}

///|
test "cyclic 427 template drops back-edge and overlong preset list warns at cap" {
  // Model 0 ("Node"): children (434) with direct self cycle [(0, 0)].
  let cycle_objects : Array[@rive.RivObject] = [
    rig_obj(435, [(557, @rive.Text("Node"))]),
    rig_obj(434, [(557, @rive.Text("children"))]),
    rig_obj(437, [(4, @rive.Text("Self")), (566, @rive.Uint(0U))]),
    rig_obj(441, [(554, @rive.Uint(0U))]),
    rig_obj(427, [(549, @rive.Uint(0U)), (550, @rive.Uint(0U))]),
    rig_obj(1, [
      (4, @rive.Text("CycleBoard")),
      (7, @rive.Float32(100.0)),
      (8, @rive.Float32(100.0)),
      (583, @rive.Uint(0U)),
    ]),
  ]
  let cycle_movie = load(invalid_encode(cycle_objects))
  let cycle_player = cycle_movie.play(board=0)
  assert_eq(cycle_player.vm_store.live_count, 1)
  assert_eq(cycle_player.vm_list_length("children"), Some(1))
  assert_eq(cycle_player.vm_properties(path="children/0").length(), 0)
  assert_eq(cycle_player.vm_list_length("children/0/children"), None)
  let items = cycle_player.vm_store.list_items_at(cycle_player.vm_root, 0)
  assert_eq(items.length(), 1)
  assert_eq(items[0].inst_id, -1)

  // Overlong preset list (> MAX_VM_LIST_ITEMS) caps cleanly and warns.
  let long_objects : Array[@rive.RivObject] = [
    rig_obj(435, [(557, @rive.Text("Leaf"))]),
    rig_obj(437, [(4, @rive.Text("One")), (566, @rive.Uint(0U))]),
    rig_obj(435, [(557, @rive.Text("Root"))]),
    rig_obj(434, [(557, @rive.Text("rows"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(1U))]),
    rig_obj(441, [(554, @rive.Uint(0U))]),
  ]
  for _ in 0..<(MAX_VM_LIST_ITEMS + 5) {
    long_objects.push(
      rig_obj(427, [(549, @rive.Uint(0U)), (550, @rive.Uint(0U))]),
    )
  }
  long_objects.push(
    rig_obj(1, [
      (4, @rive.Text("LongBoard")),
      (7, @rive.Float32(100.0)),
      (8, @rive.Float32(100.0)),
      (583, @rive.Uint(1U)),
    ]),
  )
  let long_movie = load(invalid_encode(long_objects))
  assert_true(long_movie.info.boards[0].warnings.contains("ViewModelListLimit"))
  let long_player = long_movie.play(board=0)
  assert_eq(long_player.vm_list_length("rows"), Some(MAX_VM_LIST_ITEMS))
  // All 1024 preset rows reuse the single memoized Leaf("One") instance!
  assert_eq(long_player.vm_store.live_count, 2)
}

///|
test "atomic insert rejects partial budget exhaustion, depth overflow, and preserves memo reuse at 512" {
  // Model 0 ("Root"): rows (list)
  // Model 1 ("Leaf"): n (number), template "One" (n=7)
  // Model 2 ("Pair"): child -> Leaf (blank, needs 2 slots)
  // Model 3 ("SharedPair"): a -> Leaf, b -> Leaf, template "Shared" pointing both to Leaf("One") (needs 2 slots total!)
  let objects : Array[@rive.RivObject] = [
    rig_obj(435, [(557, @rive.Text("Root"))]),
    rig_obj(434, [(557, @rive.Text("rows"))]),
    rig_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]),
    rig_obj(441, [(554, @rive.Uint(0U))]),
    rig_obj(435, [(557, @rive.Text("Leaf"))]),
    rig_obj(431, [(557, @rive.Text("n"))]),
    rig_obj(437, [(4, @rive.Text("One")), (566, @rive.Uint(1U))]),
    rig_obj(442, [(554, @rive.Uint(0U)), (575, @rive.Float32(7.0))]),
    rig_obj(435, [(557, @rive.Text("Pair"))]),
    rig_obj(436, [(557, @rive.Text("child")), (565, @rive.Uint(1U))]),
    rig_obj(435, [(557, @rive.Text("SharedPair"))]),
    rig_obj(436, [(557, @rive.Text("a")), (565, @rive.Uint(1U))]),
    rig_obj(436, [(557, @rive.Text("b")), (565, @rive.Uint(1U))]),
    rig_obj(437, [(4, @rive.Text("Shared")), (566, @rive.Uint(3U))]),
    rig_obj(444, [(554, @rive.Uint(0U)), (577, @rive.Uint(0U))]),
    rig_obj(444, [(554, @rive.Uint(1U)), (577, @rive.Uint(0U))]),
    rig_obj(1, [
      (4, @rive.Text("BudgetBoard")),
      (7, @rive.Float32(100.0)),
      (8, @rive.Float32(100.0)),
      (583, @rive.Uint(0U)),
    ]),
  ]
  let movie = load(invalid_encode(objects))
  let player = movie.play(board=0)

  // Fill 510 Leaf instances -> live_count = 511 (1 slot left).
  for i in 0..<(MAX_VM_INSTANCES - 2) {
    assert_true(player.vm_list_insert("rows", i, "Leaf"))
  }
  assert_eq(player.vm_store.live_count, MAX_VM_INSTANCES - 1)
  let seq_before = player.vm_store.seq

  // Inserting Pair (needs 2 slots: Pair + Leaf) must atomically fail without
  // publishing a half-built Pair, advancing seq, or leaking the 512th slot.
  let pair_failed = try {
    ignore(player.vm_list_insert("rows", MAX_VM_INSTANCES - 2, "Pair"))
    false
  } catch {
    _ => true
  }
  assert_true(pair_failed)
  assert_eq(player.vm_list_length("rows"), Some(MAX_VM_INSTANCES - 2))
  assert_eq(player.vm_store.seq, seq_before)
  assert_eq(player.vm_store.live_count, MAX_VM_INSTANCES - 1)

  // Free 1 slot so 2 slots remain (510 live), then insert SharedPair (2 slots
  // total: SharedPair + memoized Leaf shared by a and b -> lands on exact 512).
  assert_true(player.vm_list_remove("rows", 0))
  assert_eq(player.vm_store.live_count, MAX_VM_INSTANCES - 2)
  let idx = MAX_VM_INSTANCES - 3
  assert_true(
    player.vm_list_insert("rows", idx, "SharedPair", instance="Shared"),
  )
  assert_eq(player.vm_store.live_count, MAX_VM_INSTANCES)
  assert_eq(
    player.vm_get("rows/" + idx.to_string() + "/a/n").unwrap().number,
    7.0,
  )
  assert_eq(
    player.vm_get("rows/" + idx.to_string() + "/b/n").unwrap().number,
    7.0,
  )
  // Both a and b share the same memoized Leaf instance at budget limit 512.
  player.vm_set_number("rows/" + idx.to_string() + "/a/n", 42.0)
  assert_eq(
    player.vm_get("rows/" + idx.to_string() + "/b/n").unwrap().number,
    42.0,
  )

  // Depth cap: 16 nested Root insertions succeed and stay addressable; 17th fails
  // atomically without publishing an unreachable row or bumping seq.
  player.reset_view_model()
  let mut path = "rows"
  for _ in 0..<MAX_VM_DEPTH {
    assert_true(player.vm_list_insert(path, 0, "Root"))
    path = path + "/0/rows"
    assert_eq(player.vm_list_length(path), Some(0))
  }
  let depth_seq = player.vm_store.seq
  let depth_live = player.vm_store.live_count
  let depth_failed = try {
    ignore(player.vm_list_insert(path, 0, "Root"))
    false
  } catch {
    _ => true
  }
  assert_true(depth_failed)
  assert_eq(player.vm_list_length(path), Some(0))
  assert_eq(player.vm_store.seq, depth_seq)
  assert_eq(player.vm_store.live_count, depth_live)
}

///|
test "shared DAG height memoization handles high-fanout same-depth and mixed-depth reuse" {
  // Build a 16-level 4-way shared chain (L1..L16: 4^15 paths, 16 unique instances!)
  // plus a mixed-depth diamond (MixA -> [B, Wrap -> B], where B -> Leaf:
  // short path length 2, longest path length 3).
  // Models:
  //   0: Root { rows: list }
  //   1..16: L1..L16 { items: list } (each Li template points 4x to L(i+1), L16 has leaf `v`)
  //   17: Leaf { v: number }
  //   18: B { leaf: Leaf } (height 1)
  //   19: Wrap { b: B } (height 2)
  //   20: MixA { direct: B, wrapped: Wrap } (direct visits B first at depth+1, wrapped reuses B at depth+2 => height 3!)
  let objects : Array[@rive.RivObject] = [
    rig_obj(435, [(557, @rive.Text("Root"))]),
    rig_obj(434, [(557, @rive.Text("rows"))]),
    rig_obj(437, [(4, @rive.Text("D")), (566, @rive.Uint(0U))]),
    rig_obj(441, [(554, @rive.Uint(0U))]),
  ]
  for i in 1..<=16 {
    objects.push(rig_obj(435, [(557, @rive.Text("L" + i.to_string()))]))
    if i < 16 {
      objects.push(rig_obj(434, [(557, @rive.Text("items"))]))
      objects.push(
        rig_obj(437, [
          (4, @rive.Text("D")),
          (566, @rive.Uint(i.reinterpret_as_uint())),
        ]),
      )
      objects.push(rig_obj(441, [(554, @rive.Uint(0U))]))
      for _ in 0..<4 {
        objects.push(
          rig_obj(427, [
            (549, @rive.Uint((i + 1).reinterpret_as_uint())),
            (550, @rive.Uint(0U)),
          ]),
        )
      }
    } else {
      objects.push(rig_obj(431, [(557, @rive.Text("v"))]))
      objects.push(
        rig_obj(437, [
          (4, @rive.Text("D")),
          (566, @rive.Uint(i.reinterpret_as_uint())),
        ]),
      )
      objects.push(
        rig_obj(442, [(554, @rive.Uint(0U)), (575, @rive.Float32(5.0))]),
      )
    }
  }
  // 17: Leaf
  objects.push(rig_obj(435, [(557, @rive.Text("Leaf"))]))
  objects.push(rig_obj(431, [(557, @rive.Text("v"))]))
  objects.push(rig_obj(437, [(4, @rive.Text("D")), (566, @rive.Uint(17U))]))
  objects.push(rig_obj(442, [(554, @rive.Uint(0U)), (575, @rive.Float32(9.0))]))
  // 18: B { leaf: Leaf }
  objects.push(rig_obj(435, [(557, @rive.Text("B"))]))
  objects.push(
    rig_obj(436, [(557, @rive.Text("leaf")), (565, @rive.Uint(17U))]),
  )
  objects.push(rig_obj(437, [(4, @rive.Text("D")), (566, @rive.Uint(18U))]))
  objects.push(rig_obj(444, [(554, @rive.Uint(0U)), (577, @rive.Uint(0U))]))
  // 19: Wrap { b: B }
  objects.push(rig_obj(435, [(557, @rive.Text("Wrap"))]))
  objects.push(rig_obj(436, [(557, @rive.Text("b")), (565, @rive.Uint(18U))]))
  objects.push(rig_obj(437, [(4, @rive.Text("D")), (566, @rive.Uint(19U))]))
  objects.push(rig_obj(444, [(554, @rive.Uint(0U)), (577, @rive.Uint(0U))]))
  // 20: MixA { direct: B, wrapped: Wrap }
  objects.push(rig_obj(435, [(557, @rive.Text("MixA"))]))
  objects.push(
    rig_obj(436, [(557, @rive.Text("direct")), (565, @rive.Uint(18U))]),
  )
  objects.push(
    rig_obj(436, [(557, @rive.Text("wrapped")), (565, @rive.Uint(19U))]),
  )
  objects.push(rig_obj(437, [(4, @rive.Text("D")), (566, @rive.Uint(20U))]))
  objects.push(rig_obj(444, [(554, @rive.Uint(0U)), (577, @rive.Uint(0U))]))
  objects.push(rig_obj(444, [(554, @rive.Uint(1U)), (577, @rive.Uint(0U))]))
  // 21: OuterWrap { m: MixA } (height 4)
  objects.push(rig_obj(435, [(557, @rive.Text("OuterWrap"))]))
  objects.push(rig_obj(436, [(557, @rive.Text("m")), (565, @rive.Uint(20U))]))
  objects.push(rig_obj(437, [(4, @rive.Text("D")), (566, @rive.Uint(21U))]))
  objects.push(rig_obj(444, [(554, @rive.Uint(0U)), (577, @rive.Uint(0U))]))
  // 22: Outer { short: MixA, deep: OuterWrap } (reuses MixA at depth+1 and depth+2)
  objects.push(rig_obj(435, [(557, @rive.Text("Outer"))]))
  objects.push(
    rig_obj(436, [(557, @rive.Text("short")), (565, @rive.Uint(20U))]),
  )
  objects.push(
    rig_obj(436, [(557, @rive.Text("deep")), (565, @rive.Uint(21U))]),
  )
  objects.push(rig_obj(437, [(4, @rive.Text("D")), (566, @rive.Uint(22U))]))
  objects.push(rig_obj(444, [(554, @rive.Uint(0U)), (577, @rive.Uint(0U))]))
  objects.push(rig_obj(444, [(554, @rive.Uint(1U)), (577, @rive.Uint(0U))]))
  objects.push(
    rig_obj(1, [
      (4, @rive.Text("DagBoard")),
      (7, @rive.Float32(100.0)),
      (8, @rive.Float32(100.0)),
      (583, @rive.Uint(0U)),
    ]),
  )

  let movie = load(invalid_encode(objects))
  let player = movie.play(board=0)

  // 1) Same-depth 4-way shared chain of 16 models (depth 1..16 = max allowed)
  // allocates only 16 unique instances and reuses shared nodes cleanly.
  assert_true(player.vm_list_insert("rows", 0, "L1"))
  assert_eq(player.vm_store.live_count, 17) // Root + L1..L16
  assert_eq(player.vm_list_length("rows/0/items"), Some(4))
  // L1 inserted at depth 2 would put L16 at depth 17 -> rejected atomically!
  player.reset_view_model()
  assert_true(player.vm_list_insert("rows", 0, "Root"))
  let live_before = player.vm_store.live_count
  let seq_before = player.vm_store.seq
  let deep_dag_failed = try {
    ignore(player.vm_list_insert("rows/0/rows", 0, "L1"))
    false
  } catch {
    _ => true
  }
  assert_true(deep_dag_failed)
  assert_eq(player.vm_list_length("rows/0/rows"), Some(0))
  assert_eq(player.vm_store.live_count, live_before)
  assert_eq(player.vm_store.seq, seq_before)

  // 2) Mixed-depth sharing (MixA height = 3 via wrapped/b/leaf, short direct/leaf = 2):
  // Inserting MixA at start_depth = 13 puts wrapped/b/leaf at depth 16 -> succeeds!
  player.reset_view_model()
  let mut p = "rows"
  for _ in 0..<12 {
    assert_true(player.vm_list_insert(p, 0, "Root"))
    p = p + "/0/rows"
  }
  // p is at list_depth 12 => MixA at start_depth 13 => wrapped/b/leaf at depth 16.
  assert_true(player.vm_list_insert(p, 0, "MixA"))
  assert_eq(player.vm_get(p + "/0/wrapped/b/leaf/v").unwrap().number, 9.0)
  // Direct and wrapped share B and Leaf.
  player.vm_set_number(p + "/0/direct/leaf/v", 33.0)
  assert_eq(player.vm_get(p + "/0/wrapped/b/leaf/v").unwrap().number, 33.0)

  // One level deeper (list_depth 13 => MixA at start_depth 14 => direct/leaf at 16
  // fits, but reused B via wrapped/b/leaf sits at depth 17 > 16) -> rejected atomically!
  assert_true(player.vm_list_insert(p, 1, "Root"))
  let deeper = p + "/1/rows"
  let mix_live = player.vm_store.live_count
  let mix_seq = player.vm_store.seq
  let mix_failed = try {
    ignore(player.vm_list_insert(deeper, 0, "MixA"))
    false
  } catch {
    _ => true
  }
  assert_true(mix_failed)
  assert_eq(player.vm_list_length(deeper), Some(0))
  assert_eq(player.vm_store.live_count, mix_live)
  assert_eq(player.vm_store.seq, mix_seq)

  // Outer at start_depth 12 puts short->MixA at 13 (max 16) and deep->OuterWrap->MixA
  // at 14 (max 14 + 3 = 17 > 16), confirming MixA memoizes longest height 3, not 2.
  player.reset_view_model()
  let mut p2 = "rows"
  for _ in 0..<11 {
    assert_true(player.vm_list_insert(p2, 0, "Root"))
    p2 = p2 + "/0/rows"
  }
  let outer_live = player.vm_store.live_count
  let outer_seq = player.vm_store.seq
  let outer_failed = try {
    ignore(player.vm_list_insert(p2, 0, "Outer"))
    false
  } catch {
    _ => true
  }
  assert_true(outer_failed)
  assert_eq(player.vm_list_length(p2), Some(0))
  assert_eq(player.vm_store.live_count, outer_live)
  assert_eq(player.vm_store.seq, outer_seq)
}
