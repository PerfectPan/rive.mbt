# Behavior search and terminal binding

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-20
- Issue / PR: none

## 1. Background and goals

The existing Lab compares two implementations of one recording. Exploration
merges identical observations, skips numeric inputs and cannot bind a
counterexample to two different assets. The terminal prototype used one
backend and owned the keyboard. Provide reusable operations with a small CLI
on the existing backend and v1 recording interfaces. Keep the web UI and
runtime implementations unchanged.

## 2. Outline

Read authored number conditions and blend positions with the MoonBit decoder.
Derive bounded candidate inputs from both assets. Explore sequences with
fresh instances, including paths whose visible state repeats. Expose reach
and observed coverage as well as two-asset search. Reuse trace validation,
per-step dispatch, observations and reducer. A file change and a backend
change are distinct variables. Default to the same runtime on both sides.

## 3. Detailed design

- Keep the old single-asset SHA guard. Validate the base trace and bind
  separate replayable records to both assets. Fail closed for incompatible
  input signatures. Preserve the first differing operation and observation
  through reduction and recheck a result on fresh instances.
- Cover semantic actions, inputs, grid points and explicit waits. Report the
  actual finite search and limits. Distinguish a goal not found within budget
  from a proof of unreachability. Allow an opt-in pixel observation.
- Provide a portable MoonBit truecolor cell binding and an embeddable host
  for the existing sessions. The terminal owns keyboard, sizing and cleanup.
  Replay on backend changes and keep the prior session if switching fails.
  Offer a one-frame mode for pipelines. Treat labels as untrusted text.
- No additional renderer, upload, native dependency or live customer data.

## 4. Verification and rollout

Reproduce a difference between two assets with identical inputs but different
conditions. Replay the two SHA-bound witnesses. Test same-file controls,
limits, hidden histories, bad selections, cancellation and cleanup. Verify
reach, coverage and terminal interaction against MoonBit, official and AOT
where supported. Check terminal reset with a PTY and test the portable API
on JS, Wasm-GC and native. Run repository checks and npm run verify. Ship
additively, preserve the old CLI and undo by reverting the feature batch.
