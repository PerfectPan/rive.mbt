# Hit-edge sampling and bounded click compilation

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-21
- Issue: https://github.com/PerfectPan/rive.mbt/issues/5

## 1. Background, goals and acceptance

On the pinned runtime, `click_event.riv` board 0 has no named state machine
inputs or semantics. A grid-only Lab diff with 16×16 samples, depth 1 and
budget 512 returns no difference after 256 attempts, yet a primary click at
(200.5, 50) produces `ev` on MoonBit and none on the official Web SDK. The
difference narrows to a pointerDown and pointerUp sequence. Both runtimes
yield one `ev` on either child, in the overlap and across siblings; clicks
outside, cancelled clicks and other buttons yield none. Preserve existing
stroke-aware MoonBit hit testing. AOT targets the observed official path hit
behavior on its supported shapes and records the known difference rather than
claiming full parity.

Goals and acceptance:

- P0: opt-in `--hit-edges` on Lab diff, reach and coverage finds the real edge
  difference under bounded deterministic search and reduces it to a
  repeatable, source-bound recording. Grid behavior and defaults remain
  unchanged when the flag is off.
- P0: the standalone compiler supports a bounded named primary click (114,
  168, property 389 pointing to a local 128 Event) on a simple filled shape or
  a group of eligible children. It compiles the first artboard of
  `click_event.riv` without special-casing its name or coordinates, keeps
  instance isolation and once-only dispatch, and rejects unsupported listener
  events or scopes.
- P1: document the supported subset, stroke-edge differences, sampling limits,
  the regression example and failure behavior, keeping unsupported actions
  explicit.

## 2. Design, tradeoffs and limits

Add opt-in hit-edge candidates to Lab diff, reach and coverage. Deterministic
bounded samples sit just inside and outside transformed vector outline extents
from both files. MoonBit geometry is only a hint source; true observations
always come from the selected runtimes. Preserve v1, the original defaults,
limits, preflight, SHA checks, stable rechecks and explicit coverage and cuts.
Candidate extents are approximations of transformed paths, not exact curves;
edge sampling can still miss a thin or degenerate boundary, while denser grids
remain unable to guarantee finding one. Manual pointer traces stay useful for
confirming an individual difference. No overlay, UI or runtime changes.

The compiler emits only the bounded subset above, rejecting unsupported
listener events, scopes and target geometry before emission. It does not
attempt general state-machine or action parity.

## 3. Error behavior

Malformed files, failed preflight or digest checks, and unsupported targets or
listener events or scopes fail explicitly before emission and produce no
partial module. Bounded sampling stops at its work limit and reports the actual
coverage and cuts instead of presenting an incomplete search as proof of no
difference. A sampled edge candidate is only a hint until replayed against the
selected runtimes.

## 4. Verification and rollback

Use the existing full and upstream gates, including real rendering and pointer
proof, plus the same-file control, the 16×16 grid, the generated witness and
its replay. Cover real and independently constructed assets, transformed
shapes, a gap, malformed or unsupported targets, and independent render, event
and terminal regression checks. No package publication.

The compiler subset and edge sampling can be reverted independently. Hit-edge
sampling is opt-in and off by default, so removing the flag restores previous
search behavior without data migration; v1 recordings remain readable. Retire
this plan in the final delivery change per `docs/AGENTS.md` §4.
