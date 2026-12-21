///|
fn write_manifest_uint(buf : Array[Byte], value : UInt64) -> Unit {
  let mut v = value
  while true {
    let mut b = (v & 0x7FUL).to_int()
    v = v >> 7
    if v != 0UL {
      b = b | 0x80
    }
    buf.push(b.to_byte())
    if v == 0UL {
      break
    }
  }
}

///|
fn manifest_section(id : UInt64, payload : Array[Byte]) -> Array[Byte] {
  let out : Array[Byte] = []
  write_manifest_uint(out, id)
  write_manifest_uint(out, payload.length().to_uint64())
  for b in payload {
    out.push(b)
  }
  out
}

///|
fn manifest_names_payload(entries : Array[(UInt64, Bytes)]) -> Array[Byte] {
  let out : Array[Byte] = []
  write_manifest_uint(out, entries.length().to_uint64())
  for entry in entries {
    write_manifest_uint(out, entry.0)
    write_manifest_uint(out, entry.1.length().to_uint64())
    for i in 0..<entry.1.length() {
      out.push(entry.1[i])
    }
  }
  out
}

///|
fn manifest_paths_payload(
  entries : Array[(UInt64, Array[UInt64])],
) -> Array[Byte] {
  let out : Array[Byte] = []
  write_manifest_uint(out, entries.length().to_uint64())
  for entry in entries {
    write_manifest_uint(out, entry.0)
    write_manifest_uint(out, entry.1.length().to_uint64())
    for nid in entry.1 {
      write_manifest_uint(out, nid)
    }
  }
  out
}

///|
fn manifest_sections(parts : Array[Array[Byte]]) -> Bytes {
  let out : Array[Byte] = []
  for part in parts {
    for b in part {
      out.push(b)
    }
  }
  Bytes::from_array(out)
}

///|
test "manifest skips unknown >=256 sections, resolves paths before names, and drops over-deep paths without truncating" {
  let utf8_dist = @utf8.encode("距离")
  let deep_ids : Array[UInt64] = Array::make(MAX_MANIFEST_PATH_SEGS + 1, 7UL)
  let raw = manifest_sections([
    manifest_section(256UL, [b'\xFF']),
    manifest_section(
      1UL,
      manifest_paths_payload([(0UL, [7UL]), (1UL, deep_ids), (2UL, [8UL, 7UL])]),
    ),
    manifest_section(
      0UL,
      manifest_names_payload([(7UL, utf8_dist), (8UL, b"sub")]),
    ),
  ])
  let m = decode_manifest(raw)
  assert_eq(m.resolve_path(0), Some(["距离"]))
  // Over-deep path must be dropped whole, never truncated to a valid prefix.
  assert_eq(m.resolve_path(1), None)
  assert_eq(m.resolve_path(2), Some(["sub", "距离"]))
}

///|
test "manifest rejects malformed UTF-8, truncated sections, section size mismatches, and huge counts atomically" {
  let valid_names = manifest_section(
    0UL,
    manifest_names_payload([(7UL, b"ok")]),
  )
  let valid_paths = manifest_section(
    1UL,
    manifest_paths_payload([(0UL, [7UL])]),
  )
  // Invalid UTF-8 (lone continuation byte 0x80)
  let bad_utf8 = manifest_sections([
    manifest_section(
      0UL,
      manifest_names_payload([(7UL, Bytes::from_array([b'\x80']))]),
    ),
    valid_paths,
  ])
  assert_eq(decode_manifest(bad_utf8).resolve_path(0), None)
  // Trailing extra byte inside names section (declared size 1 larger than content)
  let bad_size_payload = manifest_names_payload([(7UL, b"ok")])
  bad_size_payload.push(b'\x00')
  let bad_size = manifest_sections([
    manifest_section(0UL, bad_size_payload),
    valid_paths,
  ])
  assert_eq(decode_manifest(bad_size).resolve_path(0), None)
  // Huge 64-bit count (0x1_FFFF_FFFF) that would wrap if truncated to Int32
  let huge_count = manifest_sections([
    manifest_section(0UL, [b'\xFF', b'\xFF', b'\xFF', b'\xFF', b'\x1F', b'\x00']),
    valid_paths,
  ])
  assert_eq(decode_manifest(huge_count).resolve_path(0), None)
  // Unknown name ID referenced by a path
  let missing_name = manifest_sections([
    valid_names,
    manifest_section(1UL, manifest_paths_payload([(0UL, [6UL])])),
  ])
  assert_eq(decode_manifest(missing_name).resolve_path(0), None)
  // Truncated varuint path blob never yields a partial prefix
  assert_eq(decode_varuint_path(Bytes::from_array([b'\x00', b'\x80'])), [])
}

///|
test "name-based resolve_bind_path never falls back to numeric [vm, prop] and sparse overrides fall through to globals" {
  let objs = [
    wb_obj(23, []),
    wb_obj(435, [(557, @rive.Text("GlobalLabels")), (981, @rive.Uint(2U))]),
    wb_obj(443, [(557, @rive.Text("s1"))]),
    wb_obj(443, [(557, @rive.Text("s2"))]),
    wb_obj(437, [(4, @rive.Text("Default")), (566, @rive.Uint(0U))]),
    wb_obj(433, [(554, @rive.Uint(0U)), (561, @rive.Text("global-s1"))]),
    wb_obj(433, [(554, @rive.Uint(1U)), (561, @rive.Text("global-s2"))]),
  ]
  let catalog = extract_vm_catalog(objs)
  let global_ids = extract_global_vm_ids(objs)
  assert_eq(global_ids, [0])

  let manifest = decode_manifest(
    manifest_sections([
      manifest_section(
        0UL,
        manifest_names_payload([(1UL, b"s1"), (2UL, b"s2")]),
      ),
      manifest_section(
        1UL,
        manifest_paths_payload([(0UL, [1UL]), (1UL, [2UL])]),
      ),
    ]),
  )
  let store = VmStore::new(catalog, global_vm_ids=global_ids, manifest~)
  let globals = store.instantiate_globals()
  assert_eq(globals.length(), 1)
  let g_id = globals[0]

  // Sparse local override only sets property 1 ("s2"), omitting property 0 ("s1").
  let ov_id = store.instantiate_sparse_override(0, [1])
  assert_true(ov_id >= 0)
  store.instances[ov_id].cells[1].text = "override-s2"

  let child_ctx = [ov_id, g_id]
  // "s2" hits sparse override, "s1" falls through to global (both by name and by numeric ID).
  match store.resolve_bind_path(child_ctx, [1], 16) {
    Some((iid, pid)) => {
      assert_eq(iid, ov_id)
      assert_eq(store.instances[iid].cells[pid].text, "override-s2")
    }
    None => fail("expected s2 override")
  }
  match store.resolve_bind_path(child_ctx, [0], 16) {
    Some((iid, pid)) => {
      assert_eq(iid, g_id)
      assert_eq(store.instances[iid].cells[pid].text, "global-s1")
    }
    None => fail("expected s1 fallthrough")
  }
  match store.resolve_id_path(child_ctx, [0, 0]) {
    Some((iid, pid)) => {
      assert_eq(iid, g_id)
      assert_eq(store.instances[iid].cells[pid].text, "global-s1")
    }
    None => fail("expected numeric s1 fallthrough")
  }
  assert_eq(store.resolve_bind_path(child_ctx, [0, 0], 16), None)
  assert_eq(store.resolve_bind_path(child_ctx, [99], 16), None)

  let unrooted = store.instantiate_default(0)
  assert_true(unrooted >= 0)
  store.reclaim_unreachable([g_id, ov_id])
  assert_true(store.get_inst(g_id) is Some(_))
  assert_true(store.get_inst(ov_id) is Some(_))
  assert_true(store.get_inst(unrooted) is None)
  assert_eq(store.live_count, 2)

  while store.live_count < MAX_VM_INSTANCES {
    assert_true(store.instantiate_sparse_override(0, [1]) >= 0)
  }
  assert_eq(store.instantiate_sparse_override(0, [1]), -1)
  assert_eq(store.instantiate_globals(), [])
}

///|
test "only named contexts select the first decoded ID" {
  fn source(kind : Int32, flags : Int32, bytes : Bytes) -> Array[Int32] {
    let record = wb_obj(kind, [(588, @rive.Blob(bytes))])
    data_bind_source_path(record, flags)
  }

  assert_eq(source(447, 16, b"\xac\x02\x04\x03"), [300])
  assert_eq(source(447, 19, b"\x00\x01"), [0])
  assert_eq(source(447, 0, b"\x00\x01"), [0, 1])
  assert_eq(source(446, 16, b"\x00\x01"), [0, 1])
  assert_eq(source(447, 16, b""), [])
  assert_eq(source(447, 16, b"\x00\x80"), [])
  assert_eq(source(447, 16, b"\x00\x80\x80\x80\x80\x08"), [])
}

///|
test "keyed 501 trigger callback (property 1016) increments target pose once without emitting events" {
  let objs = [
    wb_obj(1, [
      (4, @rive.Text("Main")),
      (7, @rive.Float32(100.0)),
      (8, @rive.Float32(100.0)),
    ]),
    wb_obj(92, [(5, @rive.Uint(0U)), (197, @rive.Uint(1U))]),
    wb_obj(437, [(5, @rive.Uint(1U)), (566, @rive.Uint(0U))]),
    wb_obj(501, [(5, @rive.Uint(2U)), (554, @rive.Uint(0U))]),
  ]
  let clip : @rive.Clip = {
    artboard: 0,
    name: "t",
    fps: 60,
    duration: 60,
    loop_mode: 0,
    speed: 1.0,
    start_frame: 0,
    end_frame: 60,
    quantize: false,
    tracks: [],
  }
  let cb : @rive.CallbackTrack = {
    artboard: 0,
    clip: 0,
    target: 3,
    property: 1016,
    frames: [6],
  }
  let board = board_from(objs, [clip], callbacks=[[cb]])
  let frame = board.frame.instantiate()
  let peer_frame = board.frame.instantiate()
  let queue = EventQueue::new()
  let local_pending : Array[EventRecord] = []
  let bubble_out : Array[EventRecord] = []
  let clock = ClipClock::new()

  // Before frame 6 (0.05s = frame 3): no fire.
  advance_clip_clock_callbacks(
    clock,
    board,
    frame,
    [],
    "",
    0,
    0.05,
    1.0,
    Some(queue),
    local_pending,
    bubble_out,
  )
  assert_eq(frame.uint(3, 687, 0U), 0U)
  // Crossing frame 6 (0.05s -> 0.15s): fires exactly once, emits no Event.
  advance_clip_clock_callbacks(
    clock,
    board,
    frame,
    [],
    "",
    0,
    0.1,
    1.0,
    Some(queue),
    local_pending,
    bubble_out,
  )
  assert_eq(frame.uint(3, 687, 0U), 1U)
  assert_true(queue.items.is_empty())
  assert_true(local_pending.is_empty())
  assert_true(bubble_out.is_empty())
  // Further advance after frame 6 does not re-fire, and peer frame stays isolated.
  advance_clip_clock_callbacks(
    clock,
    board,
    frame,
    [],
    "",
    0,
    0.1,
    1.0,
    Some(queue),
    local_pending,
    bubble_out,
  )
  assert_eq(frame.uint(3, 687, 0U), 1U)
  assert_eq(peer_frame.uint(3, 687, 0U), 0U)
}
