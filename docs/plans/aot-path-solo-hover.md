# Hit testing an animated Solo of paths

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-31
- Issue / PR: follow-up to [#14](https://github.com/PerfectPan/rive.mbt/issues/14)

## 1. Target and limits

At 0.1.14 the [compiled control](../reference/compiled-modules.md) can respond to pointer movement over independent fixed shapes. Board 0, machine 0 of `hit_test_solos.riv` stops at `unsupported Solo feature StateMachineBool`. Each rectangle in this file is a path in the same Shape, selected by a Solo. The group has enter and leave actions. Two layers control path choice and color.

Support a verified hierarchy of static rectangular path options, an ID timeline and compatible Boolean actions. Keep other unsupported Solo structures, nested routing, masks on listeners, unsupported constraints, indeterminate hit order and malformed selectors explicitly rejected. Keep earlier Shape options, blend and nested controls compatible.

## 2. Playback

Use the same active path for painting and hit testing. Preserve the existing clock, including the exact key boundaries, looping and reads without a step. Store each instance's selection, input, hover and blend state separately. Moving the same pointer after a path switch must use the new path. Do not synthesize a pointer event from elapsed time alone. Record movement and release in the [Lab](../../app/lab/app.mjs) and [offline control page](../../packages/aot/page.mjs) through their existing handlers.

## 3. Verification and delivery

Compare the pinned [interaction](../../test/upstream/hit-layout.mjs) at y = 100, 300 and 400 with x = 200 at the start, 1.5 seconds and a further second. Include inactive paths, stationary pointers, boundaries around frames 61, 121 and 180, repeated loops, rapid changes, cancellation, two players and all available playback modes.

The Web SDK records the exit input immediately and can begin its color blend on the next advance. The MoonBit player already performs a zero-time update on a handled pointer operation. Compare both direct dispatch and an explicit zero-time step after input. Retain any observed timing difference as a separate result, without relaxing picture checks.

Require matching public behavior with the MoonBit player, compare synchronized frames to the preflighted official runtime, check the old corpus and new [compatibility report](../development/verification.md), run full verification, and retire the plan with tested capabilities and remaining limits.

## 4. Interactive example

Use an original, compact [Lab sample](../../tools/build-lab.mjs) with different coordinates, timing, colors and option order from the reference file. Show how the visible window and the interactive target move together. Include it only if it passes the same default compilation, state, offline export, browser and pixel checks as the other examples. Keep user-selected hover recording settings intact and verify that the example works without a network connection.
