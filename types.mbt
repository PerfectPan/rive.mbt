///|
/// Errors returned while decoding a `.riv` binary stream.
#derive(Eq, Debug)
pub suberror DecodeError {
  InvalidMagic(Bytes)
  UnsupportedMajorVersion(Int32)
  UnexpectedEof(offset~ : Int32, context~ : String)
  VarUintOverflow(offset~ : Int32, context~ : String)
  IntRangeOverflow(offset~ : Int32, value~ : UInt64, context~ : String)
  InvalidLength(
    offset~ : Int32,
    length~ : UInt64,
    remaining~ : Int32,
    context~ : String,
  )
  InvalidUtf8(offset~ : Int32, property~ : Int32)
  UnknownField(offset~ : Int32, object_kind~ : Int32, property~ : Int32)
}

///|
pub impl Show for DecodeError with fn output(self, logger) {
  match self {
    InvalidMagic(got) =>
      logger.write_string("invalid RIVE header magic (len=\{got.length()})")
    UnsupportedMajorVersion(major) =>
      logger.write_string("unsupported RIVE major version \{major}, expected 7")
    UnexpectedEof(offset~, context~) =>
      logger.write_string(
        "unexpected EOF at byte \{offset} while reading \{context}",
      )
    VarUintOverflow(offset~, context~) =>
      logger.write_string(
        "varuint64 overflow at byte \{offset} while reading \{context}",
      )
    IntRangeOverflow(offset~, value~, context~) =>
      logger.write_string(
        "integer range overflow (\{value}) at byte \{offset} while reading \{context}",
      )
    InvalidLength(offset~, length~, remaining~, context~) =>
      logger.write_string(
        "invalid length/count \{length} (allowed \{remaining}) at byte \{offset} while reading \{context}",
      )
    InvalidUtf8(offset~, property~) =>
      logger.write_string(
        "invalid UTF-8 bytes at byte \{offset} for string property \{property} (\{property_name(property)})",
      )
    UnknownField(offset~, object_kind~, property~) =>
      logger.write_string(
        "unknown property \{property} on object kind \{object_kind} (\{type_name(object_kind)}) at byte \{offset}, missing from schema and ToC",
      )
  }
}

///|
/// A decoded Rive property value.
#derive(Eq, Debug)
pub(all) enum RivValue {
  Uint(UInt32)
  Float32(Double)
  Text(String)
  Color(UInt32)
  Blob(Bytes)
  Flag(Bool)
}

///|
/// A raw core object decoded from the `.riv` object stream.
#derive(Eq, Debug)
pub(all) struct RivObject {
  kind : Int32
  props : Map[Int32, RivValue]
}

///|
/// A decoded Rive 7.x file header and flat object stream.
#derive(Eq, Debug)
pub(all) struct RivFile {
  major : Int32
  minor : Int32
  file_id : UInt64
  toc : Map[Int32, Int32]
  objects : Array[RivObject]
}

///|
/// Human-readable type name for a decoded object.
pub fn RivObject::name(self : RivObject) -> String {
  type_name(self.kind)
}

///|
/// Look up a property value on a decoded object by property key.
pub fn RivObject::get(self : RivObject, key : Int32) -> RivValue? {
  self.props.get(key)
}

///|
/// Concise one-line summary of a decoded `.riv` file for inspection.
pub fn RivFile::summary(self : RivFile) -> String {
  "RIVE \{self.major}.\{self.minor} (file_id=\{self.file_id}, toc=\{self.toc.length()}, objects=\{self.objects.length()})"
}
