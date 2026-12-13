# Contributing to rive.mbt

## Development Setup

Work from the root of a Git checkout. Use MoonBit `1.0.0-rc2+ca74ebe6d`,
Node.js 20 or later and a C compiler. Full verification also uses Python 3.9
or later to check the generated wire dictionary. The [CI workflow](.github/workflows/ci.yml)
pins the Linux compiler and core library.

```sh
gh extension install PerfectPan/gh-repo-checks
./scripts/install-git-hooks.sh
npm ci --ignore-scripts
npm run verify
```

Install the GitHub CLI extension once per machine. The first full run obtains
the pinned Rive sources in a separate checkout. See [verification](docs/development/verification.md)
to reuse a local checkout, update reference data or diagnose a failed gate.
Use `npm run build` to rebuild the offline `index.html` after editing the page
or the original examples.

## Contribution Flow

During initial development, the maintainer lands focused, signed commits
directly on `main`. Run the [required checks](#required-checks) first. Verify
each signature locally, push, then confirm that the remote head matches the
tested commit and that GitHub shows **Verified**. Follow the [CI policy](#ci-execution-policy)
for the published revision.

For external contributions and work requiring review, use a short descriptive
branch. Resolve ambiguous requirements in an issue or discussion, check the
[design gate](#change-design-gate), then open or update a pull request or merge
request with the [review evidence](#pull-request-expectations). Keep the scope
focused and preserve unrelated changes.

## Change Design Gate

| Change | Where to record the decision |
| --- | --- |
| Localized feature, fix, refactor, dependency update, test or documentation | Describe the problem, change and checks in the commit or PR/MR. Include a regression case for behavior changes. |
| New subsystem or package, public interface, schema or protocol change, major design tradeoff, or work spanning several PRs or sessions | Resolve the scope and acceptance criteria in one [Plan](docs/plans/) before implementing. |

A fix to the interpretation of an existing Rive record normally needs a
[conformance case](#adding-a-conformance-case). Changing what a caller must
pass to `Movie::play` needs a Plan. Adjustments during implementation or review
belong with the change unless the remaining scope needs renewed alignment.

## Plan Lifecycle And Retirement

Start from the [template](docs/plans/0000-template.md). Keep the applicable
goals, boundaries, tradeoffs, failure and recovery behavior, and acceptance
checks. Mark unknown facts as unconfirmed. Keep the Plan blocked while a
material decision is unresolved.

Review the design before implementation. When the last change lands, follow
[plan retirement](docs/AGENTS.md#4-retiring-a-plan). On a direct landing, put
the retirement table in the commit body. Keep lasting guidance in the docs
or tests and move deferred work to issues. Git history preserves completed
Plans.

## Adding a Conformance Case

1. Identify the failing layer using the [architecture overview](docs/architecture/overview.md).
   For a file from the pinned runtime, find the matching C++ assertion under
   `tests/unit_tests/runtime`. Record the file, board, input order, time steps
   and expected observation. Retain the failing output before changing code.
2. Put a portable algorithm test beside its MoonBit package. For a real file,
   use the `load` argument of a verifier under [test/upstream](test/upstream/)
   and register a new group in [test/official.test.mjs](test/official.test.mjs).
   For a synthetic JS case, use the existing [sample writer](tools/artboards/format.mjs)
   where it supports the required field types. Keep downloaded assets and
   generated files out of the parent repository.
3. Assert what a caller observes. A layout-only export may have no pixels,
   so compare the solved boxes. For visible output, use the [Canvas comparison](test/reference.mjs)
   with matching clocks, inputs and binding state. For a new public API,
   exercise the module boundary in [the downstream test](test/consumer_test.mbt).
4. Rebuild the bridge before running a Node test directly. For example, the
   following command sequence exercises just the upstream view-model group.

```sh
npm run fixtures
npm run build
node --test --test-name-pattern='view models' test/official.test.mjs
```

Run the same failing case after the fix and check adjacent unsupported or
invalid inputs. Keep any change to the [unsupported-machine inventory](docs/development/verification.md#状态机覆盖)
tied to a positive interaction test. A pixel mismatch calls for comparing
the two frames before changing a tolerance.

## Required Checks

- Run `npm run verify:core` to iterate offline. It needs neither npm packages
  nor a Rive checkout. Review and stage intentional interface changes produced
  by `moon info`.
- Run `gh repo-checks repository` and `npm run verify` before pushing. The full
  suite includes the core checks. [Verification](docs/development/verification.md)
  explains the scope of each comparison and when to test in a browser.
- Inspect `git status --short --branch` and `git diff --cached --check`. Keep
  credentials, private configuration, machine-specific paths, logs, generated
  previews, reports and downloaded fixtures out of commits.

### Local Git Hooks

The [pre-commit hook](.githooks/pre-commit) checks staged whitespace and
repository hygiene. If the extension is missing, the hook warns and skips the
repository check. Staging MoonBit code or manifests also triggers a JS type
check of the **working tree** that leaves generated interfaces untouched.
The [installer](scripts/install-git-hooks.sh) preserves a different hooks path.
Use `--force` only after confirming it can be replaced.

## CI Execution Policy

[Review](.github/workflows/review.yml) runs repository checks on pushes to
`main` and on pull requests. [CI](.github/workflows/ci.yml) runs the full suite
on ready pull requests and manual dispatch. After a direct landing, run
`gh workflow run ci.yml --ref main` and confirm the test job passed for the
pushed SHA. A successful Review job alone covers repository hygiene.

Use [gh-repo-checks](https://github.com/PerfectPan/gh-repo-checks) for shared
checks and [.github/repo-checks.conf](.github/repo-checks.conf) for local
requirements. Keep project-specific tests in the repository. Use major tags
for actions and update shared workflow versions with the project template.
Move the CI runtime to each new LTS line in one change. When adding JS lint
or format rules, extend [the shared configs](https://github.com/PerfectPan/lint-config).

## Documentation Standards

Follow [docs/AGENTS.md](docs/AGENTS.md) for document placement and writing.
Update affected behavior, commands, interfaces and architecture in the same
change. Register new pages in the [documentation index](docs/README.md#index).
Keep the [README](README.md) example runnable. The downstream test compiles
its MoonBit code directly.

## Pull Request Expectations

Use concise conventional commit subjects and English `type(scope): summary`
review titles. Check both the title and the final body before opening or
updating a review.

```sh
gh repo-checks pr-title "fix(player): preserve nested clock isolation"
gh repo-checks pr-body /work/review.md
```

Use the actual body file in place of the example path. Follow the
[PR template](.github/pull_request_template.md).

- **Summary** explains what changed and why. Link the issue or Plan if applicable.
- **Validation** names the exact commands and results, including skipped checks
  and their reasons. Attach or link the evidence for visual, performance and
  packaging claims.
- **Risks** describes remaining compatibility or rollout concerns. Omit it
  when there are none.

Refresh the description after substantial revisions, rebases or new validation.
Keep the [MR template](.gitlab/merge_request_templates/default.md) in sync.
Omit tool attribution lines in review descriptions. Bot PRs still require
a valid title and are exempt from the description check.

## Release Notes and License

The repository uses the [MIT license](LICENSE). Keep [third-party notices](THIRD_PARTY_NOTICES.md)
current when importing upstream material. The npm manifest is private and
drives development and the preview build. Use GitHub Releases for release
notes. Check the actual package contents before publishing any artifact.

## Repository Setup

Before switching to required pull requests, audit existing rules and preview
`gh repo-checks protect --repo OWNER/REPO` in dry-run mode. The issue templates
use the `bug`, `enhancement` and `task` labels. Check that they exist when
setting up a new remote.

## Security Reports

Follow [SECURITY.md](SECURITY.md) for private reporting.
