# Reduce duplicated source and test setup

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-22
- Issue / PR: none

## 1. Goal and measurement

The request is to halve the handwritten nonblank lines while keeping functionality. Revision fd10d7a has 126,181 such lines. Split on LF to match Git, preserving Unicode separators inside test strings. The target is at most 63,090. Count source, tests, build scripts, CLI, application HTML and CSS, including retained comments. Exclude Markdown, manifests, data, downloads, generated interfaces and the generated wire dictionary. Count added files under the same rules. Record implementation and test changes separately. Cross-check source bytes and the amount of duplication removed.

## 2. Constraints

Remove repeated implementations, dead paths proven unreachable and redundant setup. Prefer an existing owner and parameterized tests when inputs vary but the obligation is identical. Keep independent assertions for each distinct input, failure or lifecycle, and keep the runner discovering each case. A line target cannot justify minification, collapsed statements, deleted coverage, hidden data, weaker validation, changed tolerances, outsourced code or replacing the runtime. Preserve public interfaces, dependency direction, file formats, commands, artifacts and the offline build.

## 3. Work and verification

Start from a clean worktree and run the baseline gates. Keep MoonBit runtime, MoonBit tests, JS host and application code, and JS tests in separate worktrees. Review each batch against the original sources, verify the old cases against changed production code and measure the net reduction. Keep a change only if it simplifies maintenance and preserves behavior. Revert a failing batch independently. No stored data or release migration is needed.

Check generated interfaces and example assets byte for byte. Rerun npm run verify and gh repo-checks repository, including the bilingual checker, compiled controls, PTY, two bridges, three MoonBit targets, upstream pixels, corpus and standalone consumer. Check removal of a shared behavior in disposable copies where consolidation could mask regressions. Report the actual residual rather than inferring success from a smaller diff.
