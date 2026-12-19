export const MAX_FILE_BYTES = 16 * 1024 * 1024;

// Typed-array slices may share storage (notably Node buffers). The bytes a
// session replays must be the same bytes that were inspected and identified.
export function copyAsset(bytes) {
  if (!(bytes instanceof Uint8Array) || !bytes.length || bytes.byteLength > MAX_FILE_BYTES) {
    throw RangeError("Expected a non-empty .riv up to 16 MiB");
  }
  return new Uint8Array(bytes);
}
