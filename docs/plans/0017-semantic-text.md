# Compare authored semantic values and hints

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-22
- Issue / PR: none

## 1. Problem and acceptance

At 5944253, adding only SemanticData.value (984) or hint (985) to Dawn in the generated sky control changes the official SDK snapshot. An official-to-official comparison at depth zero still reports no difference. MoonBit omits both properties and the tab compiler rejects them.

For each change, the existing diff command must exit 1 with the changed node field and a replayable result. Identical inputs must remain equal on supported backends. Check that the three backends preserve non-ASCII text, explicit empty strings and selection independently of labels. Do not infer text from visible controls, add a new runtime, change the trace format, or start a DOM overlay.

## 2. Interface and boundaries

Expose value and hint as strings on the MoonBit semantic node and corresponding JS snapshots. Read authored properties from the same frame and instance as the role and label. Empty is a valid string. Keep text exactly as supplied, independent of label inference or whitespace normalization. Forward the fields through the existing MoonBit adapter. The official adapter already reads them.

Only extend the compiler's supported enum-tab subset for static strings. Preserve rejection of unsupported binding, animation and geometry. Keep selection, node identity and instance isolation unchanged.

Compare these strings when both sides supply them, at existing semantic checkpoints and in the existing field order after identity and flags. Preserve earliest event differences, target addresses, optional bounds, reduction and matching source digests. Never treat an unreported field in an older adapter as an authored empty string. Explain that semantic text may appear in reports. Never synthesize values from a password or text buffer.

## 3. Execution and verification

- Verify the failure on two real binary controls and compare the raw SDK output. Cover snapshots and exact field changes, with identical-input controls.
- Add MoonBit fields with generated interfaces and host tests. Extend tab compilation only for the verified properties. Run each relevant suite before integration.
- Verify saved records replay against their own assets. Run the full repository checks, including translated documentation, JS and Wasm-GC host tests, MoonBit tests on JS, Wasm-GC and Native, corpus and downstream consumers. Verify generated API changes explicitly.
- Revert the related changes together if semantic identity or cross-backend compatibility breaks. No persisted data migration is needed. Retire this plan in the final delivery commit per [the documentation rules](../AGENTS.md#4-retiring-a-plan).
