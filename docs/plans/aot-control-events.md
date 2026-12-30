# Export controls with timeline events and mouse buttons

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-30
- Issue / PR: none

## 1. Goal and scope

The [pinned report](../development/verification.md#aot-compatibility-report) counts 39 successful default exports out of 646 loadable files at 0.1.8. On board 0, machine 0, the compiler refuses a callback key in `timeline_event_test.riv`, event coordinates in `looping_timeline_events.riv`, a button input in `pointer_buttons.riv` and a backboard flag in `pointer_button_secondary.riv`. These controls need observable event batches and input writes. Drawing their first frame alone loses behavior.

Export those four defaults as standalone modules. Preserve all previously supported default exports and existing limits. Keep callback dispatch and button dispatch independent. No new source format, runtime dependency, fallback interpreter or trace operation.

## 2. Timeline reports

Validate callback keys in the original record stream, including inactive tracks. Keep property 395 on an artboard event separate from pose samples. Allow a missing event name only for a verified callback target and preserve the empty string. Keep the checks for named clicks and state actions. Accept only finite, bounded editor coordinates on these events.

Support a direct forward timeline or a single layer entering one such animation without transitions. Restrict this path to one artboard, a positive span and speed, one-shot or looping playback and validated callback ordering. Reuse the generated clock. Compare seconds at single precision and report the same ranges as the [portable clock](../../rive/player/clip_clock.mbt), including exact boundaries and wrapped tails. A large advance must take bounded work. Each player retains at most the first 256 names in the current batch. Reads and draws leave it intact. A zero advance clears the batch without firing again. Keep callback code out of unrelated exports.

## 3. Button listeners

Validate modern listener groups and individual input records on every affected board. Compile down, up and click on supported filled shapes. Ordinary listener input means primary. An explicit button uses the Rive index for primary, secondary or middle. Preserve typed Boolean writes, including toggles, and named click reports on the same listener. Use the drawn transform and fill rule for hits. Keep per-player, per-target and per-button press state. Release, cancellation and misses must agree with the portable player. Validate the independent Hop board and its transition separately.

Limit the explicit zero backboard flag to scenes without nested hosts, where deferred creation cannot apply. Leave unsupported flags, ambiguous targets, nested dispatch and other actions rejected. The selected machine alone supplies input bindings. Keep existing legacy controls, semantic actions and group click rules unchanged.

Expose optional button support to the standalone page and compiled Lab driver only when needed. Map browser right and middle presses to Rive 1 and 2 at the DOM boundary. Preserve primary-only pages, touch panning, cancellation and ordinary browser behavior outside these controls. Replay recorded button numbers unchanged.

## 4. Failures and delivery

Check malformed references, key order, unsupported callback properties, invalid button codes, mismatched actions, unused boards and resource limits before emitting a module. Preserve the caller's choice of fallback and the official SDK preflight. Each feature can be reverted independently. Keep the current public APIs usable by existing clients and document any additional metadata.

## 5. Execution and verification

1. Implement timeline reports. Compare the Half event, animated geometry and loop totals with [the pinned cases](../../test/upstream/events.mjs), including direct clips, machine playback, repeated reads, separate players and caps. Use the official runtime only where preflight permits it.
2. Implement button listeners. Compare all three buttons, a mixed event and input, missed or mismatched releases, interleaved presses and the Hop transition with the portable player and the official runtime. Check actual browser dispatch and replay.
3. Check the full pin and built-in examples on both host backends. Compare the same board, mode, inputs and time steps against 0.1.8. Test CLI modules, standalone HTML and offline Lab. Run the repository checks, document the measured scope and retire the plan.
