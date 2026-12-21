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
fn Reader::new(data : Bytes) -> Reader {
  { data, pos: 0, }
}

///|
fn Reader::remaining(self : Reader) -> Int32 {
  self.data.length() - self.pos
}

///|
fn Reader::at_end(self : Reader) -> Bool {
  self.pos >= self.data.length()
}

///|
fn Reader::read_byte(self : Reader, ctx : String) -> Byte raise DecodeError {
  if self.pos >= self.data.length() {
    raise UnexpectedEof(offset=self.pos, context=ctx)
  }
  let b = self.data[self.pos]
  self.pos += 1
  b
}

///|
fn Reader::read_u32_le(self : Reader, ctx : String) -> UInt32 raise DecodeError {
  if self.remaining() < 4 {
    raise UnexpectedEof(offset=self.pos, context=ctx)
  }
  let p = self.pos
  let b0 = self.data[p].to_uint()
  let b1 = self.data[p + 1].to_uint()
  let b2 = self.data[p + 2].to_uint()
  let b3 = self.data[p + 3].to_uint()
  self.pos = p + 4
  b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
}

///|
fn Reader::read_f32_le(self : Reader, ctx : String) -> Double raise DecodeError {
  let bits = self.read_u32_le(ctx)
  Float::reinterpret_from_uint(bits).to_double()
}

///|
/// Decode an unsigned LEB128 64-bit integer without overflowing.
fn Reader::read_varuint64(
  self : Reader,
  ctx : String,
) -> UInt64 raise DecodeError {
  let mut result : UInt64 = 0UL
  let mut shift = 0
  while true {
    let start = self.pos
    let b = self.read_byte(ctx).to_int()
    if shift == 63 {
      // 10th byte: only bit 0 fits into 64 bits and continuation bit must be 0.
      if b > 1 {
        raise VarUintOverflow(offset=start, context=ctx)
      }
      result = result | (b.to_uint64() << 63)
      return result
    }
    let low = (b & 0x7F).to_uint64()
    result = result | (low << shift)
    if (b & 0x80) == 0 {
      return result
    }
    shift += 7
  }
  result
}

///|
fn Reader::read_varuint_u32(
  self : Reader,
  ctx : String,
) -> UInt32 raise DecodeError {
  let start = self.pos
  let value = self.read_varuint64(ctx)
  if value > 0xFFFF_FFFFUL {
    raise IntRangeOverflow(offset=start, value~, context=ctx)
  }
  value.to_uint()
}

///|
fn Reader::read_varuint_int(
  self : Reader,
  ctx : String,
) -> Int32 raise DecodeError {
  let start = self.pos
  let value = self.read_varuint64(ctx)
  if value > 0x7FFF_FFFFUL {
    raise IntRangeOverflow(offset=start, value~, context=ctx)
  }
  value.to_int()
}

///|
fn Reader::read_bytes_prefixed(
  self : Reader,
  ctx : String,
) -> Bytes raise DecodeError {
  let len_offset = self.pos
  let len_u64 = self.read_varuint64(ctx)
  let rem = self.remaining()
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
  match field_kind(prop_key) {
    0 => Uint(reader.read_varuint_u32("property.uint"))
    1 => {
      let raw_offset = reader.pos
      let raw = reader.read_bytes_prefixed("property.string")
      let text = @utf8.decode(raw[:]) catch {
        _ => raise InvalidUtf8(offset=raw_offset, property=prop_key)
      }
      Text(text)
    }
    2 => Float32(reader.read_f32_le("property.float32"))
    3 => Color(reader.read_u32_le("property.color"))
    4 => Flag(reader.read_byte("property.bool") == b'\x01')
    5 => Blob(reader.read_bytes_prefixed("property.bytes"))
    _ =>
      match toc.get(prop_key) {
        Some(0) => Uint(reader.read_varuint_u32("toc.uint"))
        Some(1) => {
          // CoreStringType and CoreBytesType share ToC backing type 1; preserve
          // valid UTF-8 as Text and fall back to raw Blob for binary payloads.
          let raw = reader.read_bytes_prefixed("toc.string_or_bytes")
          try @utf8.decode(raw[:]) catch {
            _ => Blob(raw)
          } noraise {
            text => Text(text)
          }
        }
        Some(2) => Float32(reader.read_f32_le("toc.float32"))
        Some(3) => Color(reader.read_u32_le("toc.color"))
        _ =>
          raise UnknownField(
            offset=prop_offset,
            object_kind~,
            property=prop_key,
          )
      }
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
  if data.length() < 4 ||
    data[0] != b'R' ||
    data[1] != b'I' ||
    data[2] != b'V' ||
    data[3] != b'E' {
    let prefix_len = if data.length() < 4 { data.length() } else { 4 }
    raise InvalidMagic(data[0:prefix_len].to_owned())
  }
  let reader = Reader::new(data)
  reader.pos = 4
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
    if toc_keys.length() >= max_toc {
      raise InvalidLength(
        offset=key_offset,
        length=(toc_keys.length() + 1).to_uint64(),
        remaining=max_toc,
        context="header.toc entry limit",
      )
    }
    toc_keys.push(key)
  }

  // Official RuntimeHeader::read packs 4 x 2-bit field types into the low byte
  // of each 4-byte little-endian uint32 (currentBit resets at 8, not 32).
  let toc : Map[Int32, Int32] = Map([])
  let mut current_int : UInt32 = 0U
  let mut current_bit = 8
  for key in toc_keys {
    if current_bit == 8 {
      current_int = reader.read_u32_le("header.toc.field_types")
      current_bit = 0
    }
    let field_index = ((current_int >> current_bit) & 3U).reinterpret_as_int()
    toc[key] = field_index
    current_bit += 2
  }

  // Read flat object stream until EOF.
  let objects : Array[RivObject] = []
  let mut total_props = 0
  while !reader.at_end() {
    let obj_offset = reader.pos
    if objects.length() >= max_objects {
      raise InvalidLength(
        offset=obj_offset,
        length=(objects.length() + 1).to_uint64(),
        remaining=max_objects,
        context="object count limit",
      )
    }
    let kind = reader.read_varuint_int("object.kind")
    let props : Map[Int32, RivValue] = Map([])
    while true {
      let prop_offset = reader.pos
      let prop_key = reader.read_varuint_int("object.property_key")
      if prop_key == 0 {
        break
      }
      if total_props >= max_total_props {
        raise InvalidLength(
          offset=prop_offset,
          length=(total_props + 1).to_uint64(),
          remaining=max_total_props,
          context="total property count limit",
        )
      }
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
