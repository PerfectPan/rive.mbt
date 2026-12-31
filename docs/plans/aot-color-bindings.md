# Color and number bindings for standalone controls

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-31
- Issue / PR: none

## 1. Scope

The [pinned report](../development/verification.md#aot-compatibility-report) counts 47 of 646 loadable files at 0.1.10. On artboard 0 with machine 0, `scripted_color.riv` binds a root color to a painted artboard and `collapsable_data_binding.riv` binds a color to two fills and a numeric index to a Solo. Both stop at the model definition. Neither needs scripts. Start with these direct one-way bindings. Add the time-based number and color converter from `data_converter_interpolator_reset.riv` only if its intermediate frames and retargets match.

Keep one artboard, one root model with a default instance, one color and at most one number. Limit bindings to validated target kinds and properties with unambiguous paths, indices, flags and compatible types. Preserve component indices around binding directives. Explicitly refuse unsupported converters, writes back into the model, multiple roots, unhandled animation tracks, scripts, listeners, nested data and unsupported modes. Retain existing structural and size limits.

## 2. Generated modules

Use optional typed metadata, `vmGet`, `vmSetColor` and `vmSetNumber`. Match the [host](../../packages/host/runtime.mjs) unsigned ARGB representation. Reject invalid values and paths. Preserve the player's input precision, the order of writes, visible frame timing, Solo selection and per-instance disposal. A read must not consume a pending write. Use the existing vector renderer and generated slots. Keep scalar support out of unrelated exports.

For a Solo index accept only whole numbers from 0 to 2147483647. Both backends keep the current selection on an out-of-range positive index. On the pinned Solo sample, set 1 then -1 and advance by zero after each write. The Web SDK selects child 0, while the portable player keeps child 1. A value just below 0.5 can also cross the boundary when the SDK rounds it to Float32. Reject these ambiguous inputs without changing the model. This limit applies only to Solo indices.

## 3. Interaction records

Extend version 1 [records](../reference/interaction-records.md#file-format) with an optional color kind. Use lowercase CSS `#rrggbbaa` strings in recordings and observations for exact byte comparisons. Existing number comparisons round to Float32 and would lose neighboring low bits in an unsigned color. Keep the public module API numeric. Validate records before dispatch. Support watch, set, expect, replay and switching between MoonBit, AOT and the official SDK where available. Keep the SDK preflight and offline preview unchanged. Expose editable fields for supported compiled properties in the standalone page and Lab. Preserve alpha, keyboard editing, focus and reduced motion.

## 4. Interpolated values

Model the default time converter separately from direct bindings. Validate declared converter IDs and compatible number and color targets. Preserve per-binding progress, the first frame, zero-time reads, interruptions and final values at Float32 precision. Do not ship this extension if it disagrees with either renderer. Document any remaining refusal.

## 5. Verification and delivery

Use the original assets and distinct painted equivalents. Compare inputs, typed reads, frames and pixels before and after writes, zero-time advances, multiple changes before a tick, invalid indices, transparent colors, retargets and independent instances. Check malformed records and wrong modes with explicit refusal. Run the [compatibility checks](../development/verification.md) for JS and Wasm-GC, all prior defaults and Lab examples, then the full suite. Verify the offline CLI, exported pages and Lab replay. Keep the direct and timed changes independently reversible. Record measured output and retire this plan.
