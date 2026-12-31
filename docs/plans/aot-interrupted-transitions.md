# Reversible transitions in standalone controls

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-31
- Issue / PR: none

## 1. Scope

The [coverage report](../development/verification.md#aot-compatibility-report) at 0.1.9 counts 43 of 646 loadable files. On artboard 0, machine 0, both `early_exit_reversal_blend` fixtures stop at property 536. Their rectangle has no paint. The same interaction on a painted control needs a continuous reversal. The painted `early_exit_reversal.riv` uses a root Boolean property to request the direction.

Support a single layer with a reversible pair of states, positive fixed durations, opposite Boolean tests and a direct entry. Cover one ordinary animation paired with a numeric one-dimensional blend that resets its pose, including an optional elastic return curve. Then cover two animations switching on a Boolean property. Keep the existing state-machine API and the interpreter-free output. Leave direct blends, arbitrary transition graphs and general data binding outside this scope.

## 2. Time and rendering

Validate source records, references, ordered thresholds and transition options before emission. Preserve IDs and every existing limit. Follow the [portable blending rules](../../rive/player/blend.mbt) for source order, reset values, contribution weights and the captured live pose at interruption. Advance each player's own clock with the same rounding and easing as the player. Preserve the distinction between reading a frame and taking a zero-time step. Emit support code only for the selected mode.

## 3. Boolean property

Accept a single validated root Boolean with a matching default instance and direct Boolean transition comparisons on the same path. Expose its path and initial value in optional module metadata and support typed writes and reads in the generated player, the [Lab adapter](../../packages/lab/runtime/compiled.mjs) and standalone page. Mirror the portable player's write and advance timing. Keep enum and string controls intact. Refuse other property types, ambiguous models, extra actions, unrelated or malformed bindings and unsupported comparisons.

## 4. Verification and delivery

First verify linear and elastic reversals. Compare the original paintless fixtures to the portable player for inputs, active clips, rates, frames, contributions and zero painted pixels. Require separate painted counterparts in the [renderer tests](../../test/aot.test.mjs) against both renderers. Keep nonempty pixel checks intact. Exercise 15 steps at 60 Hz, reverse and advance 45 more, plus repeated reversals, boundary drivers, zero-time reads and independent instances.

Then verify the painted Boolean-bound fixture with both Boolean values, interrupted playback, typed input errors, direct API calls, offline Lab replay and standalone HTML. Check malformed and disconnected records, previous successes and the full pinned set. Stop or narrow a branch on a mismatch. Revert each batch independently if needed. Retire this plan after full verification and publish the measured scope.
