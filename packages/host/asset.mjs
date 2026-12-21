export const MAX_FILE_BYTES = 16 * 1024 * 1024;

// Typed-array slices may share storage (notably Node buffers). The bytes a
// session replays must be the same bytes that were inspected and identified.
export function copyAsset(bytes) {
  if (!(bytes instanceof Uint8Array) || !bytes.length || bytes.byteLength > MAX_FILE_BYTES) {
    throw RangeError("Expected a non-empty .riv up to 16 MiB");
  }
  return new Uint8Array(bytes);
}

export function decodeBase64(text) {
  if (typeof Buffer === "function") {
    return new Uint8Array(Buffer.from(text, "base64"));
  }
  const binary = atob(text);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

export function encodeBase64(data) {
  const chunks = [];
  for (let i = 0; i < data.length; i += 32768) {
    chunks.push(String.fromCharCode(...data.subarray(i, i + 32768)));
  }
  return btoa(chunks.join(""));
}
