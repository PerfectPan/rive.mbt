// JS passes handles and bytes directly.

///|
type HostHandle = Handle

///|
#inline
fn resolve_handle(h : HostHandle) -> Handle {
  h
}

///|
/// Create a handle without selecting an artboard. Loading errors stay on the
/// handle so `describe` can return them to the host.
#export_name("loadRive")
pub fn load_rive(data : Bytes) -> Handle {
  create_handle(data)
}

///|
/// Return raw in-band bytes for an image asset once at load time (empty when
/// absent or non-image) so hosts decode binary directly without per-frame Base64.
#export_name("assetBytesRive")
pub fn asset_bytes(h : Handle, index : Int32) -> Bytes {
  h.asset_bytes(index)
}

///|
/// Fetch raw embedded font bytes once by global FileAsset index.
/// Returns empty bytes when the index does not reference an embedded FontAsset.
#export_name("fontBytesRive")
pub fn font_bytes(h : Handle, index : Int32) -> Bytes {
  h.font_bytes(index)
}

///|
/// Submit a little-endian v2 gamepad batch buffer. Validates the entire batch
/// before mutating tracked devices or dispatching listeners; returns `false`
/// with no state changes on malformed, out-of-range, or unknown-device input.
#export_name("submitGamepadsRive")
pub fn submit_gamepads(h : Handle, data : Bytes) -> Bool {
  h.submit_gamepads(data)
}
