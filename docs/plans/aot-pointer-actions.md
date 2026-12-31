# Pointer actions in compiled controls

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-31
- Issue / PR: follow-up to [#14](https://github.com/PerfectPan/rive.mbt/issues/14)

## 1. Scope

The [compiled player](../../packages/aot/player.mjs) handles a limited set of pointer actions. At 0.1.13, compiling board 0 and machine 0 of `pointer_events.riv` stops at Shape property 129. On that board, entering the top right rectangle toggles a Boolean. Pressing and releasing the top left rectangle writes it. A down event in either bottom rectangle toggles it. Comparing still images misses these changes.

Support validated Boolean actions on these independent shape targets. Also investigate the moving path choices of `hit_test_solos.riv` as a separate extension. Promote it only after verifying the animated shape, active geometry, hover state and machine output together. Keep any unverified structure explicitly unsupported.

## 2. Selection and runtime behavior

Use the decoded object graph and authored order. Check target and input IDs, action kinds, supported button flags, transforms, geometry and visibility before emitting code. An opaque target can be admitted only when the planner can establish that dispatch ordering cannot hide another target. Preserve explicit refusal for uncertain occlusion, other flag combinations, nested routing, unsupported masks, draw rules and mixed actions. The host and the generated program must draw and hit-test the same geometry.

Each player keeps its own hover and press state. Process repeated moves, entering, leaving, press, release and pointer exit as the MoonBit player does. Compare dispatch results to that player and state changes to both it and the official runtime. Keep pointer dispatch, reading a frame and advancing by zero separate. Do not change existing button, click, event or replay semantics.

## 3. Acceptance and delivery

Replay the four quadrants, interior, outside and boundary positions, repeated moves and releases on other shapes. For path choices, test at the start, after 1.5 seconds and after another second, including inactive options and pointer exit. Check pixels, inputs, events, independent players, disposal, malformed inputs and retained refusals. Use the same verified fixtures, SDK preflight and [compatibility checks](../development/verification.md) as the previous release.

Compare old and new selections across all pinned files. Check real Lab and CLI exports, both host backends and the offline kit, run full verification, record supported limits and retire this plan with the measured results.
