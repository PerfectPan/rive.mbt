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
/// Keyframe interpolation mode (`InterpolatingKeyFrameBase::interpolationType`).
/// Official Rive wire values: 0 = hold, 1 = linear, 2 = cubic, 3 = elastic.
#derive(Eq, Debug)
pub(all) enum Interpolation {
  Hold
  Linear
  Cubic
  Elastic
}

///|
/// Resolved keyframe interpolator curve referenced by `interpolatorId`.
#derive(Eq, Debug)
pub(all) enum Interpolator {
  CubicEase(x1~ : Double, y1~ : Double, x2~ : Double, y2~ : Double)
  CubicValue(x1~ : Double, y1~ : Double, x2~ : Double, y2~ : Double)
  Elastic(easing~ : Int32, amplitude~ : Double, period~ : Double)
}

///|
/// A single keyframe on a property animation track.
#derive(Eq, Debug)
pub(all) struct Key {
  frame : Int32
  value : RivValue
  interpolation : Interpolation
  interpolator : Interpolator?
}

///|
/// Keyframes targeting one property of one artboard component.
#derive(Eq, Debug)
pub(all) struct Track {
  target : Int32
  property : Int32
  keys : Array[Key]
}

///|
/// Callback keyframes (such as Event triggers or NestedTrigger fires) on a clip.
#derive(Eq, Debug)
pub(all) struct CallbackTrack {
  artboard : Int32
  clip : Int32
  target : Int32
  property : Int32
  frames : Array[Int32]
}

///|
/// A decoded linear animation timeline bound to a zero-based artboard index.
#derive(Eq, Debug)
pub(all) struct Clip {
  artboard : Int32
  name : String
  fps : Int32
  duration : Int32
  loop_mode : Int32
  speed : Double
  start_frame : Int32
  end_frame : Int32
  quantize : Bool
  tracks : Array[Track]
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

///|
/// Construct a `Key` with optional interpolation metadata (defaults to `Hold`).
pub fn Key::new(
  frame : Int32,
  value : RivValue,
  interpolation~ : Interpolation = Hold,
  interpolator~ : Interpolator? = None,
) -> Key {
  { frame, value, interpolation, interpolator, }
}

///|
/// Duration of the active work area in seconds before any speed multiplier.
pub fn Clip::duration_seconds(self : Clip) -> Double {
  if self.fps <= 0 {
    0.0
  } else {
    (self.end_frame - self.start_frame).to_double() / self.fps.to_double()
  }
}
