# Export vector masks and animated paths

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-30
- Issue / PR: none

## 1. Goal and scope

The [generation report](../development/verification.md#aot-compatibility-report) at 0.1.6 counts 36 successes on 646 loadable upstream files. The default modes of `circle_clips.riv` (clip 0), `svg_clip_test.riv` (machine 0) and `juice.riv` (clip 0) on board 0 stop at a clipping shape, an empty model declaration and animated handle coordinates respectively. The portable player and official renderer agree on visible frames at the existing thresholds. Support the measured vector behaviors in the standalone compiler. Preserve the API, file limits, existing controls, original IDs and rejection of unverified input.

## 2. Rendering and ownership

Use the existing portable projection for fixed source outlines. Check the source, owner and parent paths before expanding any mask. Bound both contour counts and repeated projections. Keep disabled source paint separate from the contour. Apply intersecting masks in authored order with their fill rules, preserve canvas state and leave the existing enum and string paths intact. Accept only an empty model with a complete validated declaration and matching references where it has no bindings or machine behavior.

For unskinned animated point paths, retain the association between authored vertices, paths, shapes and draws. Compute changed endpoints and control points from the same pose as the shape transform. Reuse the existing clock, interpolation and property slots. Leave unaffected contours constant. Reconstructing paths from the first frame or a fixed set of sampled pictures loses handle data and interpolation. Keep state local to each player. No fallback to an embedded SDK or interpreter.

## 3. Refusals and recovery

Refuse ambiguous, cyclic, malformed, excessive or unsafe data before rendering. Reject projected geometry whose mask, rig, trim, layout, clipping, animation or input semantics cannot be proved. Check all tracks and references even when the requested view would hide them. An unsupported click area must never silently turn into a rectangular hit target. Preserve explicit diagnostics and the caller's choice of fallback. Each rendering change can be reverted independently.

## 4. Delivery and verification

Start with the fixed masks and verify a real intersection, a clipped group, visible unclipped neighbors, and negative cases. Then verify changing point geometry across multiple times and independent instances. Use [the renderer harness](../../test/reference.mjs) and compare the module to the portable player at matching steps, including zero, and to the pinned official runtime. Exercise CLI ESM, standalone HTML and Lab, including reduced-motion presentation. Review previous successes and failures on both host backends. Run the full repository checks before delivering.
