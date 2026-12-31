# Inspect fixed layouts in standalone controls

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-31
- Issue / PR: follow-up to [#14](https://github.com/PerfectPan/rive.mbt/issues/14)

## 1. Scope

The [pinned comparison](../development/verification.md#aot-compatibility-report) counts 50 of 646 loadable files at 0.1.11. Fixed layout has no runtime inputs of its own. On artboard 0 the compiler currently rejects the painted percentage-margin example at property 655, and the minimum-content grid at property 196. The grid and stack geometry fixtures also exercise boxes without any paint. Their useful result is the resolved position and size of each box.

Extend the existing fixed layout path to validated nested boxes, stacking, flex, grid tracks and explicit item placement, then static layout participants on vector shapes and groups. Cover selected independent layout-only boards when the whole file validates. Keep mixed dependencies, responsive reflow, animated layout, data-bound sizes, scroll physics, text, image and script records outside this path. Preserve all existing resource limits, diagnostics for malformed files and the old fixed-layout fixtures. Never accept a feature merely by ignoring its records.

## 2. Eligibility and geometry

Verify record properties, typed values, ownership, component indices, parent ordering and acyclicity, per-board style references, participant and grid placement cardinality, item and track limits, and finite coordinates. Validate all boards before emitting any selected result. Keep the previous single-board checks for ordinary fixed boxes. In particular, a previously invalid empty or unpainted direct child without authored layout semantics stays invalid. Reject unsupported records in unselected modes and do not widen unrelated component families.

Require a contiguous subtree of drawable components for each nested box. In an authored six-cell grid, placing all six boxes before all their child shapes makes SDK clipping and paint order differ from the portable player. With each shape inside its own box’s subtree, both renderers match across all 16 color and placement variants. Refuse disjoint drawable ranges for this extension.

Use the portable player's static placement results in artboard coordinates. Keep the renderer independent from the SDK and the source bytes. A painted box clips itself and its descendants when its clip flag is set. Check that the projected masks match their ancestors, even when their bounds overlap. Preserve the existing contour budget. CSS resizing still scales the whole artboard.

## 3. Public output

Expose optional, frozen `info.layouts` on supported layout controls. Each box has the same `id`, `name`, `x`, `y`, `width` and `height` as `Movie.picture().layouts`. List the boxes in player order, including occupied cells inside zero-size parents. Keep coordinates distinct from later artwork transforms. Other programs retain their old output. The HTML control should provide a way to inspect box positions and dimensions without changing the actual drawing or capturing input. Never add paint to a geometry-only source to simulate support.

If the plan has layout boxes and no draws, expose `info.layoutOnly` as true. The standalone page starts with its inspection overlay visible and Lab explains that the canvas is transparent. The overlay must be dismissible, and the player must still produce a transparent frame. Painted controls omit the field and start with outlines hidden.

## 4. Verification and delivery

Test [grid and stack positions](../../test/upstream/layout.mjs) and [participant boxes](../../test/upstream/participants.mjs) against explicit expected coordinates and the portable player. Require frozen values across calls and fresh instances. For paintless fixtures, verify transparent output directly and include painted equivalents with distinct child colors and visible geometry. Compare real painted examples and these equivalents against both renderers with unchanged thresholds. Test clipping at the boundary and invalid parents, references, mixed scenes and modes. Keep the source, clip, machine and every previously passing sample.

Run both backends, the full pinned report, old/exported module parity, the standalone page, offline Lab and the full suite. Report geometry-only additions separately from painted content. Revert or narrow any extension on mismatched output. Retire the plan after documenting measured results.
