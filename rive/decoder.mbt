///|
// Defensive decoding caps to prevent small crafted files from expanding into
// unbounded object/property allocations.
const MAX_TOC_ENTRIES : Int32 = 65_536

///|
const MAX_OBJECTS : Int32 = 200_000

///|
const MAX_TOTAL_PROPERTIES : Int32 = 1_000_000

///|
priv struct Reader {
  data : Bytes
  mut pos : Int32
}

///|
fn Reader::read_byte(self : Reader, ctx : String) -> Byte raise DecodeError {
  guard self.data.get(self.pos) is Some(b) else {
    raise UnexpectedEof(offset=self.pos, context=ctx)
  }
  self.pos += 1
  b
}

///|
fn Reader::read_u32_le(self : Reader, ctx : String) -> UInt32 raise DecodeError {
  guard self.data[self.pos:] is [u32le(value), ..] else {
    raise UnexpectedEof(offset=self.pos, context=ctx)
  }
  self.pos += 4
  value
}

///|
fn Reader::read_f32_le(self : Reader, ctx : String) -> Double raise DecodeError {
  let bits = self.read_u32_le(ctx)
  Float::reinterpret_from_uint(bits).to_double()
}

///|
/// All integer fields use unsigned LEB128. Keep the start offset for a
/// narrower field's range error and the offending byte for a wire overflow.
fn Reader::read_varuint64(
  self : Reader,
  ctx : String,
  limit~ : UInt64 = 0xFFFF_FFFF_FFFF_FFFFUL,
) -> UInt64 raise DecodeError {
  let offset = self.pos
  let mut value = 0UL
  let mut shift = 0
  while true {
    let b = self.read_byte(ctx).to_int()
    if shift == 63 && b > 1 {
      raise VarUintOverflow(offset=self.pos - 1, context=ctx)
    }
    value = value | ((b & 0x7F).to_uint64() << shift)
    if b < 0x80 {
      break
    }
    shift += 7
  }
  if value > limit {
    raise IntRangeOverflow(offset~, value~, context=ctx)
  }
  value
}

///|
fn Reader::read_varuint_int(
  self : Reader,
  ctx : String,
) -> Int32 raise DecodeError {
  self.read_varuint64(ctx, limit=0x7FFF_FFFFUL).to_int()
}

///|
fn Reader::read_bytes_prefixed(
  self : Reader,
  ctx : String,
) -> Bytes raise DecodeError {
  let len_offset = self.pos
  let len_u64 = self.read_varuint64(ctx)
  let rem = self.data.length() - self.pos
  // Compare at full 64-bit width so a huge length never truncates on 32-bit Int.
  if len_u64 > rem.to_uint64() {
    raise InvalidLength(
      offset=len_offset,
      length=len_u64,
      remaining=rem,
      context=ctx,
    )
  }
  let len = len_u64.to_int()
  let start = self.pos
  let end = start + len
  self.pos = end
  self.data[start:end].to_owned()
}

///|
fn read_property_value(
  reader : Reader,
  toc : Map[Int32, Int32],
  object_kind : Int32,
  prop_key : Int32,
  prop_offset : Int32,
) -> RivValue raise DecodeError {
  let known = field_kind(prop_key)
  let from_toc = known < 0
  let kind = if from_toc { toc.get(prop_key).unwrap_or(-1) } else { known }
  match kind {
    0 => {
      let ctx = if from_toc { "toc.uint" } else { "property.uint" }
      Uint(reader.read_varuint64(ctx, limit=0xFFFF_FFFFUL).to_uint())
    }
    1 => {
      // CoreStringType and CoreBytesType share ToC backing type 1. Only
      // those entries may fall back to a blob when the text is not UTF-8.
      let offset = reader.pos
      let ctx = if from_toc { "toc.string_or_bytes" } else { "property.string" }
      let raw = reader.read_bytes_prefixed(ctx)
      try @utf8.decode(raw[:]) catch {
        _ =>
          if from_toc {
            Blob(raw)
          } else {
            raise InvalidUtf8(offset~, property=prop_key)
          }
      } noraise {
        text => Text(text)
      }
    }
    2 => {
      let ctx = if from_toc { "toc.float32" } else { "property.float32" }
      Float32(reader.read_f32_le(ctx))
    }
    3 => {
      let ctx = if from_toc { "toc.color" } else { "property.color" }
      Color(reader.read_u32_le(ctx))
    }
    4 => Flag(reader.read_byte("property.bool") == b'\x01')
    5 => Blob(reader.read_bytes_prefixed("property.bytes"))
    _ => raise UnknownField(offset=prop_offset, object_kind~, property=prop_key)
  }
}

///|
fn limit(
  offset : Int32,
  count : Int32,
  max : Int32,
  context : String,
) -> Unit raise DecodeError {
  if count >= max {
    raise InvalidLength(
      offset~,
      length=count.to_uint64() + 1UL,
      remaining=max,
      context~,
    )
  }
}

///|
fn decode_bounded(
  data : Bytes,
  max_toc : Int32,
  max_objects : Int32,
  max_total_props : Int32,
  locations? : (Int32, Map[(Int32, Int32), Int32]),
) -> RivFile raise DecodeError {
  guard data.has_prefix(b"RIVE") else {
    raise InvalidMagic(data[:data.length().min(4)].to_owned())
  }
  let reader : Reader = { data, pos: 4, }
  let major = reader.read_varuint_int("header.major")
  if major != 7 {
    raise UnsupportedMajorVersion(major)
  }
  let minor = reader.read_varuint_int("header.minor")
  let file_id = reader.read_varuint64("header.file_id")

  // Read ToC property key list terminated by 0.
  let toc_keys : Array[Int32] = []
  while true {
    let key_offset = reader.pos
    let key = reader.read_varuint_int("header.toc.key")
    if key == 0 {
      break
    }
    limit(key_offset, toc_keys.length(), max_toc, "header.toc entry limit")
    toc_keys.push(key)
  }

  // Official RuntimeHeader::read packs 4 x 2-bit field types into the low byte
  // of each 4-byte little-endian uint32 (currentBit resets at 8, not 32).
  let toc : Map[Int32, Int32] = Map([])
  let mut types = 0U
  for i, key in toc_keys {
    if i % 4 == 0 {
      types = reader.read_u32_le("header.toc.field_types")
    }
    toc[key] = (types & 3U).reinterpret_as_int()
    types = types >> 2
  }

  let objects : Array[RivObject] = []
  let mut total_props = 0
  while reader.pos < data.length() {
    let obj_offset = reader.pos
    limit(obj_offset, objects.length(), max_objects, "object count limit")
    let kind = reader.read_varuint_int("object.kind")
    let props : Map[Int32, RivValue] = Map([])
    while true {
      let prop_offset = reader.pos
      let prop_key = reader.read_varuint_int("object.property_key")
      if prop_key == 0 {
        break
      }
      limit(
        prop_offset, total_props, max_total_props, "total property count limit",
      )
      total_props += 1
      if locations is Some((wanted, positions)) && kind == wanted {
        positions[(objects.length(), prop_key)] = reader.pos
      }
      let value = read_property_value(reader, toc, kind, prop_key, prop_offset)
      props[prop_key] = value
    }
    objects.push({ kind, props, })
  }

  { major, minor, file_id, toc, objects, }
}

///|
/// Decode a Rive 7.x `.riv` binary buffer into a `RivFile`.
pub fn decode(data : Bytes) -> RivFile raise DecodeError {
  decode_bounded(data, MAX_TOC_ENTRIES, MAX_OBJECTS, MAX_TOTAL_PROPERTIES)
}

///|
/// Decode a file and locate each stored property on objects of the given type.
/// Keys are (zero-based file object index, property key). Offsets point to the
/// value's first byte in this input. A repeated property keeps its last value.
pub fn decode_with_offsets(
  data : Bytes,
  kind~ : Int32,
) -> (RivFile, Map[(Int32, Int32), Int32]) raise DecodeError {
  let positions = Map([])
  let file = decode_bounded(
    data,
    MAX_TOC_ENTRIES,
    MAX_OBJECTS,
    MAX_TOTAL_PROPERTIES,
    locations=(kind, positions),
  )
  (file, positions)
}
