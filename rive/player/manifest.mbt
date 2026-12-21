///|
/// Why: one binary property can contain both tables. Bound their entry counts
/// separately because they do not count toward the decoder's object limit.
const MAX_MANIFEST_NAMES : Int32 = 200_000

///|
const MAX_MANIFEST_PATHS : Int32 = 200_000

///|
/// Path depth matches `MAX_VM_DEPTH + 1` (max nested hops + leaf property).
const MAX_MANIFEST_PATH_SEGS : Int32 = MAX_VM_DEPTH + 1

///|
/// Why: short encoded IDs can expand to millions of references in memory.
const MAX_MANIFEST_TOTAL_SEGS : Int32 = 1_000_000

///|
/// File-level `ManifestAsset (642)` name paths, resolved once at load.
priv struct Manifest {
  paths : Map[Int32, Array[String]]
}

///|
fn empty_manifest() -> Manifest {
  { paths: Map([]), }
}

///|
fn Manifest::resolve_path(self : Manifest, path_id : Int32) -> Array[String]? {
  if path_id < 0 {
    return None
  }
  self.paths.get(path_id)
}

///|
/// Whether a DataBind source path can bind at all. A name-based path carries a
/// single manifest path ID; any other length or an unknown ID leaves the bind
/// unbound instead of falling back to a numeric `[viewModel, property]` pair.
fn is_valid_bind_source_path(
  manifest : Manifest,
  source_path : Array[Int32],
  flags : Int32,
) -> Bool {
  if (flags & 16) != 0 {
    source_path.length() == 1 &&
    manifest.resolve_path(source_path[0]) is Some(_)
  } else {
    !source_path.is_empty()
  }
}

///|
/// Read section boundaries before resolving references between tables.
priv struct ManifestDecoder {
  data : Bytes
  mut pos : Int32
  names : Map[Int32, String]
  /// Flat `(path id, segments start, segments end)` triples. Segments stay
  /// raw bytes until every section is read, because `paths` may precede
  /// `names`; nothing is materialized twice.
  pending : Array[Int32]
  mut name_count : Int32
  mut path_count : Int32
  mut segment_count : Int32
}

///|
fn ManifestDecoder::new(data : Bytes) -> ManifestDecoder {
  {
    data,
    pos: 0,
    names: Map([]),
    pending: [],
    name_count: 0,
    path_count: 0,
    segment_count: 0,
  }
}

///|
/// Read an unsigned LEB128 integer in `[pos, limit)` without overflowing
/// 64 bits. A dangling continuation or a tenth byte above 1 is malformed.
fn ManifestDecoder::varuint(self : ManifestDecoder, limit : Int32) -> UInt64? {
  let mut result : UInt64 = 0UL
  let mut shift = 0
  while self.pos < limit {
    let b = self.data[self.pos].to_int()
    self.pos += 1
    if shift == 63 {
      if b > 1 {
        return None
      }
      return Some(result | (b.to_uint64() << 63))
    }
    result = result | ((b & 0x7F).to_uint64() << shift)
    if (b & 0x80) == 0 {
      return Some(result)
    }
    shift += 7
  }
  None
}

///|
fn ManifestDecoder::section_end(self : ManifestDecoder, len : Int32) -> Int32? {
  guard self.varuint(len) is Some(size) else { return None }
  if size > (len - self.pos).to_uint64() {
    return None
  }
  Some(self.pos + size.to_int())
}

///|
fn ManifestDecoder::names_section(self : ManifestDecoder, end : Int32) -> Bool {
  guard self.varuint(end) is Some(count) else { return false }
  // Every entry is at least an ID byte and a length byte.
  if count > (end - self.pos).to_uint64() / 2UL ||
    count > (MAX_MANIFEST_NAMES - self.name_count).to_uint64() {
    return false
  }
  let n = count.to_int()
  for _ in 0..<n {
    guard self.varuint(end) is Some(id) else { return false }
    guard self.varuint(end) is Some(len) else { return false }
    if id > 0x7FFF_FFFFUL || len > (end - self.pos).to_uint64() {
      return false
    }
    let str_end = self.pos + len.to_int()
    let name = @utf8.decode(self.data[self.pos:str_end]) catch {
      _ => return false
    }
    self.pos = str_end
    self.names[id.to_int()] = name
  }
  self.name_count += n
  self.pos == end
}

///|
fn ManifestDecoder::paths_section(self : ManifestDecoder, end : Int32) -> Bool {
  guard self.varuint(end) is Some(count) else { return false }
  if count > (end - self.pos).to_uint64() / 2UL ||
    count > (MAX_MANIFEST_PATHS - self.path_count).to_uint64() {
    return false
  }
  let n = count.to_int()
  for _ in 0..<n {
    guard self.varuint(end) is Some(id) else { return false }
    guard self.varuint(end) is Some(len) else { return false }
    if id > 0x7FFF_FFFFUL || len > (end - self.pos).to_uint64() {
      return false
    }
    let seg_count = len.to_int()
    let start = self.pos
    // Every segment is read here so a later failure still leaves the section
    // framing exact; depth and name lookups are deferred to `finish`.
    for _ in 0..<seg_count {
      guard self.varuint(end) is Some(_) else { return false }
    }
    self.path_count += 1
    // Why: an empty path or one deeper than any resolvable model can never
    // bind. It is still recorded so a later duplicate ID does not revive an
    // earlier valid entry, and it costs no segment budget.
    if seg_count == 0 || seg_count > MAX_MANIFEST_PATH_SEGS {
      self.pending.push(id.to_int())
      self.pending.push(0)
      self.pending.push(-1)
      continue
    }
    if seg_count > MAX_MANIFEST_TOTAL_SEGS - self.segment_count {
      return false
    }
    self.segment_count += seg_count
    self.pending.push(id.to_int())
    self.pending.push(start)
    self.pending.push(self.pos)
  }
  self.pos == end
}

///|
/// Resolve every retained path against the names table. A path naming an
/// unknown or empty name is dropped whole, never shortened to a valid prefix.
fn ManifestDecoder::finish(self : ManifestDecoder) -> Manifest {
  let paths : Map[Int32, Array[String]] = Map([])
  let mut i = 0
  while i < self.pending.length() {
    let id = self.pending[i]
    let start = self.pending[i + 1]
    let end = self.pending[i + 2]
    i += 3
    if end < 0 {
      paths.remove(id)
      continue
    }
    self.pos = start
    let resolved : Array[String] = []
    let mut ok = true
    while self.pos < end {
      match self.varuint(end) {
        Some(nid) if nid <= 0x7FFF_FFFFUL =>
          match self.names.get(nid.to_int()) {
            Some(name) if name != "" => resolved.push(name)
            _ => {
              ok = false
              break
            }
          }
        _ => {
          ok = false
          break
        }
      }
    }
    if ok {
      paths[id] = resolved
    } else {
      paths.remove(id)
    }
  }
  { paths, }
}

///|
/// `ManifestAsset::decode` and `ManifestSections`: compare the full 64-bit
/// section ID so 256 cannot alias `names (0)` or 257 `paths (1)`, require known
/// sections to consume exactly their size, skip any other section by its size,
/// and reject a malformed table atomically (nothing decoded so far survives).
fn decode_manifest(bytes : Bytes) -> Manifest {
  let len = bytes.length()
  if len == 0 {
    return empty_manifest()
  }
  let d = ManifestDecoder::new(bytes)
  while d.pos < len {
    guard d.varuint(len) is Some(section) else { return empty_manifest() }
    guard d.section_end(len) is Some(end) else { return empty_manifest() }
    let ok = if section == 0UL {
      d.names_section(end)
    } else if section == 1UL {
      d.paths_section(end)
    } else {
      // Watermark (2) and sections from a newer exporter.
      d.pos = end
      true
    }
    if !ok {
      return empty_manifest()
    }
  }
  d.finish()
}

///|
/// Extract the file-level `ManifestAsset (642)` payload from the
/// `FileAssetContents (106)` written after it. The manifest joins no asset slot.
fn extract_manifest(objects : Array[@rive.RivObject]) -> Manifest {
  let mut after_manifest = false
  let mut raw = b""
  for obj in objects {
    match obj.kind {
      642 => {
        after_manifest = true
        raw = b""
      }
      106 =>
        if after_manifest {
          match obj.props.get(212) {
            Some(@rive.Blob(data)) => raw = data
            _ => ()
          }
          after_manifest = false
        }
      1 | 23 | 31 | 53 | 105 | 141 | 406 | 529 | 649 | 970 | 1071 =>
        after_manifest = false
      _ => ()
    }
  }
  decode_manifest(raw)
}
