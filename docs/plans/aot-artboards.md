# Select an independent artboard for standalone export

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-30
- Issue: [#6](https://github.com/PerfectPan/rive.mbt/issues/6)

## 1. Goal and scope

In the 0.1.5 toolkit both boards in `before.riv` and `after.riv` fail with `unsupported event outside selected artboard`. Each [control](../../tools/artboards/gate.mjs) works on its own. Export either one with the existing board index and mode. Keep invalid files, unsafe resources, unsupported reachable features and oversize graphs on the refusal path. An independent static text label should be eligible for omission when its structure and local references can be checked without a font loader. This change does not add text rendering, script execution, runtime fallback or a new CLI option.

## 2. Design

Keep decoded objects in their original order. Validate file framing, resource limits and graph integrity across all artboards. Determine reachability from the requested artboard via nested hosts before deciding whether to emit a feature. Reuse the same bounded closure to lower each referenced definition once. Keep per-instance clocks, transforms and events separate. Use a deterministic predecessor chain for dependency diagnostics.

A disconnected event control must be validated without exporting its code, events or names. Allow only understood, independently checkable sibling structures. Keep unrecognized records, executable content, external or unproven shared resources, invalid component and animation references, cycles, and unsupported combinations as explicit failures. Filtering raw bytes or renumbering components before validation would risk changing IDs and hiding malformed data. The portable player remains unchanged.

Dependencies point from a host to its child. A parent outside the selected graph may use a nested machine or remap animation to drive the selected board. Validate its host, controller, timeline and machine references before omitting it. Check the local axis and selection IDs in the two measured parent families. Keep refusing the same unsupported controller when the export reaches it. The pinned `joystick_nested_remap.riv` child and both `solos_with_nested_artboards.riv` children provide independent playback references.

## 3. Failure and recovery

A problem in a reachable dependency identifies the selected board, the path of board indices and the specific reason. Retain the original diagnostic where there is no dependency path. Report a normal compile refusal without creating partial files or replacing the current Lab view. A caller may use the full player or export separate boards. Preserve the original single-board public API and standalone output.

## 4. Delivery and verification

1. Reproduce both release fixtures and compare each board with its separate export using identical inputs, pointer down/up, zero and nonzero advances, events, frames and pixels. Exercise reordered boards and content changes in a disconnected sibling.
2. Check a shared leaf, repeated instances, transitive failures, invalid sibling references, unsafe content and size limits. Keep the SDK guard, pinned corpus and tolerance checks. Test JS, Wasm-GC, CLI, Lab and HTML. Confirm no SDK, source file or disconnected content in generated outputs.
3. Compare raw and gzip sizes for separate and combined source inputs, independent generated modules and pages. Count a shared SDK once on a cold load and zero times on a warm load. Rerun the generation report on the same 647 files. Run the repository and full verification checks before delivery.

Land the compiler and tests together, then retire this plan into the module guide, verification notes and regression tests. Reverting this feature restores the earlier refusal for independent boards.
