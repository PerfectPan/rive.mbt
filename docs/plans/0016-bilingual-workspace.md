# Bilingual documentation and source layering

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-21
- Issue / PR: none

## 1. Scope

Separate source layers while preserving the public module, and provide English and Simplified Chinese documentation pairs that cannot drift silently.

Acceptance criteria:

- A root `moon.work` lists `./rive` as its member. The MoonBit module remains `PerfectPan/rive` with the same package paths such as `PerfectPan/rive/player`. MoonBit sources, manifests, tests and generated `.mbti` files move under `rive/`, including `player/`, `bridge/`, `inspection/`, `tui/` and the MoonBit files of `aot/`. Root `LICENSE` and `THIRD_PARTY_NOTICES.md` stay in place.
- `app/preview` contains `web/app.mjs`, `index.html`, `style.css`, `preview-input.mjs` and `semantic-panel.mjs`. `app/lab` contains the existing `lab/ui`. Reusable JavaScript lives in `packages/host` for the remaining `web/` files including `preview-logic.mjs`, `packages/lab` for the remaining `lab/` files, and `packages/aot` for `aot/*.mjs`. `tools/lab.mjs`, `tools/compile.mjs`, `tools/upgrade.mjs`, the remaining tools, `test/`, `examples/`, `vendor/`, `docs/` and npm files stay at the repository root.
- `README.md` and the guides, reference, development and architecture Markdown stay at their current paths as English sources. Each has an adjacent Simplified Chinese `<basename>.zh-CN.md`, including `README.zh-CN.md`, at the same depth. Each pair links directly to the other and has a language toggle at the top.
- `docs/README.md` remains one compact bilingual routing page. Its `## Index` table links both language versions where a translation exists and keeps one area for ephemeral plans rather than a duplicate plan translation pair.
- Commands, generated `index.html`, `_build/lab` and example locations keep their current public usage. There is no website project, new package manager, empty workspace, broad alias, duplicate source or behavior change.

Existing issues #1 (Safari fallback) and #2 (frame transport) stay open. This work does not assume either is resolved.

Non-goals: translating contributor policy, `AGENTS.md` or plan files, adding a changelog, repeating directory inventories, claiming unverified portability or retaining obsolete history.

## 2. Choices and boundaries

Layering follows `svgo.mbt`'s physical separation without inventing workspace applications. The module keeps its `PerfectPan/rive` name and subpackage names so imports, tests and downstream callers do not change. MoonBit, tests and generated interfaces move together under `rive/`. Application shells contain only entry pages, while reusable host, lab and AOT code belongs to packages. Build, test, hook and packaging paths are updated rather than wrapped by aliases or duplicate copies. Local source path changes, including the workspace path a downstream project must use, are called out in the docs and consumer check.

English Markdown is the source of truth. Chinese pages use idiomatic Simplified Chinese and plain English sources keep concise, current behavior plus the code recipes, constraints, failure modes and useful verification evidence a caller needs. Stale measurements and lengthy restatements are removed without dropping supported behavior. Contributor policy, agent rules and planning templates remain English-only.

Translation checks use the shared agent-kit contract: `@perfectpan/lint-config/doc-translations` version 0.10.0 through `runDocTranslations`, with no source stamp. Each source and translation pair must have matching heading count, levels and order, identical code blocks including comments and language, and corresponding tables, lists, indentation and links. Links in the Chinese page target the paired Chinese page and translated heading where one exists. Links to nonlocalized files and external URLs keep the same destination. Code blocks are written once and copied byte-for-byte.

## 3. Failure modes

- A moved MoonBit or JavaScript file leaves an import, build input, generated interface path or hook lookup stale. Keep each layer move atomic and run the build, MoonBit and host checks before the next batch.
- A downstream project still mounts the repository at the old workspace path. Document the newer workspace layout and exercise the consumer check against the moved package.
- Moving output locations changes public entry points. Preserve `index.html`, `_build/lab` and example paths and fail review on any relocation.
- A translation is missing, a source edit changes code or structure without updating Chinese, a link points to the English page instead of its translation, or the top toggle disappears. The shared checker fails these cases. Fix both files in the same change rather than relying on historical counts.
- Editing for brevity removes a supported behavior, limit or failure mode or introduces an unverified claim. Review each page against source, tests and current commands, keeping the automated and manual verification boundary explicit.
- A real build or consumer conflict with the target layout cannot be solved cleanly. Report it and keep the change scoped rather than adding a compatibility alias or duplicate tree.

## 4. Checks and rollback

Run checks in staged batches so each batch remains reviewable and buildable.

| Area | Check | Expected result |
| --- | --- | --- |
| Workspace and packages | `npm ci --ignore-scripts`, `npm run build`, `npm run lab`, `npm test`, `npm run test:consumer` | Bridges, preview, lab, host tests and downstream MoonBit compilation work from moved paths |
| Full repository | `npm run verify` and `gh repo-checks repository` | Existing core, host, upstream, corpus and consumer gates pass with no new behavior delta |
| Documentation | The repository script that calls `runDocTranslations`, plus link and index review | Every required English source has one passing Chinese pair, no orphan translation is reported and all headings, blocks, tables, lists and links match |
| Public behavior | Review the generated `.mbti` diff and existing test results | Only expected path relocation appears, with preserved commands, outputs and example locations |

Rollback is per batch with no persisted data or release-order dependency. Revert the documentation batch to restore the previous documentation and checker wiring independently of source movement. Revert a layer-move batch as one unit so sources, imports, build paths and docs return to a consistent tree. The temporary link to this plan near the top of `docs/README.md` is removed with the plan during retirement under [`docs/AGENTS.md` §4](../AGENTS.md#4-retiring-a-plan).
