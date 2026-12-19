// Why: some engines can decode GC structs but leave the two string
// imports unresolved. Exercise both features without using the bridge
// under test, so a broken build cannot cause its own tests to be skipped.
const probe = Uint8Array.of(
  0, 97, 115, 109, 1, 0, 0, 0,
  1, 8, 2, 0x5f, 0, 0x60, 1, 0x6f, 1, 0x7f, // (struct) and (func (param externref) (result i32))
  2, 32, 2,
  1, 95, 1, 115, 3, 0x6f, 0, // (import "_" "s" (global externref))
  14, ...Buffer.from("wasm:js-string"), 6, ...Buffer.from("length"), 0, 1,
);

export const wasmUnsupported = !WebAssembly.validate(probe)
  ? "WebAssembly GC types unavailable"
  : WebAssembly.Module.imports(new WebAssembly.Module(probe, {
    builtins: ["js-string"], importedStringConstants: "_",
  })).length > 0 && "WebAssembly JS strings or imported string constants unavailable";
