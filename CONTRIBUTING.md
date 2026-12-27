# Contributing to rive.mbt

## Development Setup

Use a Git checkout, [the MoonBit toolchain pinned by CI](.github/workflows/ci.yml), Node.js 26, a C compiler and Python 3.9 or newer. The preview and host support Node.js 20 and newer. Install the [GitHub CLI extension](https://github.com/PerfectPan/gh-repo-checks) once per machine, then run these commands at the repository root.

```sh
gh extension install PerfectPan/gh-repo-checks
./scripts/install-git-hooks.sh
npm ci --ignore-scripts
npm run verify
```

The first full run may fetch external fixtures. See [verification](docs/development/verification.md) for local checkouts and offline checks.

## Contribution Flow

During initial development, the maintainer lands focused, signed commits directly on `main`. Run the [required checks](#required-checks) first, verify each signature locally, push, then confirm that the remote head matches the tested commit and GitHub shows **Verified**. Follow the [CI policy](#ci-execution-policy) for the published revision.

For external contributions and work requiring review, use a short descriptive branch. Resolve ambiguous requirements in an issue or discussion, check the [design gate](#change-design-gate), then open or update a pull request or merge request with the [review evidence](#pull-request-expectations). Keep the scope focused and preserve unrelated changes.

## Change Design Gate

| Change | Where to record the decision |
| --- | --- |
| Localized feature, fix, refactor, dependency update, test or documentation | Describe the problem, change and checks in the commit or PR/MR. Include a regression case for behavior changes. |
| New subsystem or package, public interface, schema or protocol change, major design tradeoff, or work spanning several PRs or sessions | Resolve the scope and acceptance criteria in one [Plan](docs/plans/) before implementing. |

A fix to the interpretation of an existing Rive record normally needs a [conformance case](#adding-a-conformance-case). Changing what a caller must pass to `Movie::play` needs a Plan. Adjustments during implementation or review belong with the change unless the remaining scope needs renewed alignment.

## Plan Lifecycle And Retirement

Start from the [template](docs/plans/0000-template.md). Keep the applicable goals, boundaries, tradeoffs, failure and recovery behavior, and acceptance checks. Mark unknown facts as unconfirmed. Keep the Plan blocked while a material decision is unresolved.

Review the design before implementation. When the last change lands, follow [plan retirement](docs/AGENTS.md#4-retiring-a-plan). On a direct landing, put the retirement table in the commit body. Keep lasting guidance in the docs or tests and move deferred work to issues. Git history preserves completed Plans.

## Adding a Conformance Case

1. Identify the [owning layer](docs/architecture/overview.md). Record the failing asset, artboard, input order, time steps and expected observation. For upstream files, locate the corresponding C++ assertion under `tests/unit_tests/runtime`.
2. Keep portable algorithm tests beside the MoonBit package. For upstream behavior, use the verifier’s `load` argument in [test/upstream](test/upstream/) and register the group in [the official runner](test/official.test.mjs). Prefer the [sample writer](tools/artboards/format.mjs) for synthetic cases. Keep downloaded and generated assets out of Git.
3. Assert observable behavior. Compare layout boxes for invisible exports and [Canvas frames](test/reference.mjs) with matching clocks, inputs and bindings for visible output. Exercise new public APIs from [the downstream test](test/consumer_test.mbt).
4. Rebuild before running Node tests. Reproduce the failure before and after the fix, then cover nearby invalid inputs. Check [unsupported state machines](docs/development/verification.md#unsupported-state-machines) before changing the inventory. Compare the frames before adjusting any tolerance.

## Required Checks

- Run `npm run verify:core` for offline changes and `npm run check:docs` for documentation pairs. Review and stage intentional generated interface changes with their sources.
- Before pushing, run `gh repo-checks repository` and `npm run verify`. Use the [check matrix](docs/development/verification.md#check-matrix) for focused runs and manual browser checks.
- Inspect `git status --short --branch` and `git diff --cached --check`. Keep credentials, private configuration, machine-specific paths, logs, generated previews, reports and downloaded fixtures out of commits.

### Local Git Hooks

The [installer](scripts/install-git-hooks.sh) preserves a different hooks path. Confirm it can be replaced before using `--force`. The [pre-commit hook](.githooks/pre-commit) reads the working tree for documentation and MoonBit checks. It can skip the repository check if the extension is missing, so run the required checks independently.

## CI Execution Policy

[Review](.github/workflows/review.yml) runs repository checks on pushes to `main` and on pull requests. [CI](.github/workflows/ci.yml) runs the full suite on ready pull requests and manual dispatch. After a direct landing, run `gh workflow run ci.yml --ref main` and confirm the test job passed for the pushed SHA. A successful Review job alone covers repository hygiene.

Use [gh-repo-checks](https://github.com/PerfectPan/gh-repo-checks) for shared checks and [.github/repo-checks.conf](.github/repo-checks.conf) for local requirements. Keep project-specific tests in the repository. Use major tags for actions and update shared workflow versions with the project template. Move the CI runtime to each new LTS line in one change. When adding JS lint or format rules, extend [the shared configs](https://github.com/PerfectPan/lint-config).

## Documentation Standards

Follow [docs/AGENTS.md](docs/AGENTS.md) and register new pages in the [index](docs/README.md#index). English is canonical. Pair the root and module READMEs and pages under guides, reference, development and architecture with adjacent `.zh-CN.md` translations. Keep the language switch, localized links, headings, tables, lists and code blocks aligned. The index is bilingual. Contributor guides, agent rules and plan templates stay in English.

Update affected docs in the same change. The [consumer check](tools/check-consumer.mjs) compiles the examples in both READMEs and the host input and terminal guides. Verify public API docs with `moon -C rive doc`.

## Pull Request Expectations

Use concise conventional commit subjects and English `type(scope): summary` review titles. Check both the title and final body before opening or updating a review.

```sh
gh repo-checks pr-title "fix(player): preserve nested clock isolation"
gh repo-checks pr-body /work/review.md
```

Use the actual body file in place of the example path. Follow the [PR template](.github/pull_request_template.md).

- **Summary** explains what changed and why, and links the issue or Plan if applicable.
- **Validation** names exact commands and results, including skipped checks and reasons, with evidence for visual, performance and packaging claims.
- **Risks** describes remaining compatibility or rollout concerns, or is omitted when none remain.

Refresh the description after substantial revisions, rebases or new validation. Keep the [MR template](.gitlab/merge_request_templates/default.md) in sync. Omit tool attribution lines in review descriptions. Bot PRs still need a valid title and are exempt from the description check.

## Release Notes and License

Follow [the release guide](docs/development/release.md) and use GitHub Releases for release notes. Respect the [MIT license](LICENSE) and update [third-party notices](THIRD_PARTY_NOTICES.md) when importing upstream material.

## Repository Setup

Before switching to required pull requests, audit existing rules and preview `gh repo-checks protect --repo OWNER/REPO` in dry-run mode. The issue templates use the `bug`, `enhancement` and `task` labels. Check that they exist when setting up a new remote.

## Security Reports

Follow [SECURITY.md](SECURITY.md) for private reporting.
