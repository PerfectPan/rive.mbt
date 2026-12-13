# Contributing

## Development Setup

Use MoonBit `1.0.0-rc2+ca74ebe6d`, Node.js 20 or later, Git, and a C compiler. The full suite also needs Python 3.9 or later for the wire dictionary. The [CI workflow](.github/workflows/ci.yml) pins the Linux toolchain.

```sh
npm ci --ignore-scripts
./scripts/install-git-hooks.sh
npm run verify
```

Open the generated `index.html` in a browser. Run `npm run build` after changing the preview or the examples. The [README](README.md) explains how to reuse a local upstream checkout.

## Contribution Flow

During initial development the maintainer lands focused, signed commits directly on `main`. Run the checks below first. Verify the remote head and the signature after pushing. External contributions and changes that need a review use the pull request steps below.

1. Open an issue or discussion for ambiguous work.
2. Check the [Change Design Gate](#change-design-gate). Write an implementation plan only when the change meets the gate; bugfixes and routine changes go straight to implementation and PR/MR summary.
3. Create a focused branch with a short descriptive name.
4. Install local Git hooks with `./scripts/install-git-hooks.sh` if this checkout has not already done so.
5. Identify the affected domain concepts, layer boundaries, data flow, and tests before changing code.
6. Implement the change, keeping responsibilities separated and using existing project patterns.
7. Add or update tests for behavior changes.
8. Update `README.md`, `docs/`, `AGENTS.md`, `CONTRIBUTING.md`, or the active Plan when user-facing behavior, architecture, development workflow, or project policy changes.
9. Run repository checks, title checks, and project-specific format, lint, test, build, and package checks.
10. Review [repository setup](#repository-setup) when changing the branch policy.
11. Open a pull request or merge request with a conventional title, a summary of what changed and why, validation with skipped gates, and any risks.
12. Keep the PR/MR description current after review feedback, rebases, validation reruns, or scope changes.

## Required Checks

Use `npm run verify:core` for an offline iteration on the MoonBit packages. Run `npm run verify` before pushing. It includes the core checks, generated dictionary, JS host, downstream workspace and upstream comparisons. See [verification](docs/development/verification.md) for focused checks and how to read their results.

Install the `PerfectPan/gh-repo-checks` GitHub CLI extension to run `gh repo-checks repository`. The local pre-commit hook checks the staged diff. For a pull request, use `gh repo-checks pr-title` and `gh repo-checks pr-body` to validate the title and description.

## CI Execution Policy

The [Review workflow](.github/workflows/review.yml) runs repository checks on pushes to `main` and validates pull request metadata. [CI](.github/workflows/ci.yml) runs the full suite for ready pull requests and on manual dispatch. For an early direct landing, run the full suite locally, then use `gh workflow run ci.yml --ref main` to verify the published revision on Linux. Check the run's head SHA and the result of the test job before reporting success.

## Plan Lifecycle And Retirement

1. Draft a plan from [`docs/plans/0000-template.md`](docs/plans/0000-template.md) only when triggered by the [Change Design Gate](#change-design-gate). Keep `Status: blocked` while a material scope, interface, data, or rollout decision is unresolved.
2. Review the goals, boundaries, and key decisions before implementing; update an active plan mid-flight only when remaining multi-PR or multi-session work still needs re-alignment.
3. Implement within that scope, adding tests and updating current-state `docs/` in the same change.
4. Retire the plan in its final delivery PR/MR as soon as its code scope lands on the default branch; move deferred manual checks and future polish to issues rather than keeping the plan open. Follow [`docs/AGENTS.md` §4](docs/AGENTS.md#4-retiring-a-plan).

## Change Design Gate

Most changes need only a clear PR/MR description (`## Summary` and `## Validation`), not a separate document. Write a Plan only when upfront alignment with a human is needed before implementing. Do not write a Plan for adjustments requested during implementation or review—reflect those directly in code, durable docs, and the PR/MR description.

| Change scope | Required artifact |
| --- | --- |
| Bugfix, localized feature/refactor, tests, dependencies, or docs | PR/MR description explaining what changed, why, and how it was verified |
| New subsystem or package, public contract/schema/protocol change, major design tradeoffs, or multi-PR/multi-session work | One Plan in [`docs/plans/`](docs/plans/) |

## Implementation Plans

[`docs/plans/`](docs/plans/) holds active Plans only while non-trivial work is in flight. Copy [`0000-template.md`](docs/plans/0000-template.md) and keep only the sections that apply. State the problem, goals, non-goals, boundaries, rejected alternatives, failure/rollback behavior, and verification; a file list alone is not a design.

Keep unknown owners, dates, and interfaces marked "unconfirmed". A plan may make feature-specific technical decisions, but it cannot silently override current architecture. Follow [Plan Lifecycle And Retirement](#plan-lifecycle-and-retirement) when the code lands.

## Repository Architecture

Maintain the repository around real responsibilities:

- Domain rules describe business or product concepts and should not depend on UI, CLI, persistence, network, or framework adapters.
- Application services coordinate use cases and data flow without owning infrastructure details.
- Infrastructure adapters isolate external systems such as filesystems, databases, HTTP clients, queues, build tools, and hosted services.
- UI, CLI, or API entrypoints translate user or protocol input into application calls.
- Test fixtures and helpers belong near the tests or in clearly named test-support areas.

For JavaScript or TypeScript projects, take shared lint, format, and `tsconfig` rules from the `PerfectPan/lint-config` repository instead of copying them; see its README. Other stacks choose their own tooling.

Avoid splitting code only to satisfy a mechanical one-export rule. Split when a file mixes responsibilities, a component or service needs independent testing, a boundary becomes reusable, or a change would otherwise make review harder. When adding a top-level directory or durable module boundary, document the reason in the PR/MR and record the technical choice in a Plan when the structure affects long-term integration.

## Documentation Standards

Keep each documentation surface focused:

- Use `README.md` for orientation, quick start, and current user-facing behavior.
- Use `CONTRIBUTING.md` for contribution workflow, review expectations, and repository policy.
- Use `AGENTS.md` for AI-agent instructions.
- Use `docs/plans/` for active implementation plans while non-trivial work is in flight; retire them when code lands.
- Use `docs/` (`guides/`, `reference/`, `architecture/`, `development/`) for durable current-state knowledge that code alone cannot express.

Follow [`docs/AGENTS.md`](docs/AGENTS.md) for category placement, writing standards, and retiring plans into durable docs, and list new documents in [`docs/README.md`](docs/README.md). Update docs in the same change as behavior, configuration, command, API, deployment, architecture, or operational changes.

## Pull Request Expectations

The PR/MR template has three sections:

- **Summary**: what changed and why, with links to the issue or Plan when there is one.
- **Validation**: the commands you ran and their results, evidence for behavior or packaging claims, and skipped gates with reasons.
- **Risks** (optional): compatibility, rollout, rollback, or follow-up risks. Delete it when there are none.

Use a conventional title:

```text
type(scope): summary
```

Allowed types: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`, `revert`.

Titles are English; `gh repo-checks pr-title` rejects CJK characters. Bot-generated PRs follow the same rule, so configure release and dependency bots to emit titles such as `chore(release): version packages` or `chore(deps): bump <package> to <version>`.

Summary and Validation must be present and contain real content, not template placeholders; other sections are optional. Do not include agent attribution lines such as "Generated with <tool>"; the author is accountable for the content. `gh repo-checks pr-body` enforces these rules, and the `PR description` job runs it on every pull request event, including description edits. PRs opened by bot accounts skip the description check, because dependency and release bots write their own bodies; they still must pass the title check. A skipped job still satisfies the required status check.

Update the description when review feedback, rebases, or follow-up commits change the scope or validation result. Reviewers should be able to understand the final state from the PR/MR without reconstructing it from comments.

## Release Notes

Release notes come from the release tool. Packages released with changesets or Rush record each user-facing change as a change file (`pnpm changeset` or `rush change`) in the same PR, and the tool writes each package's `CHANGELOG.md` at release time. Do not edit generated changelogs or keep a hand-written root `CHANGELOG.md` beside them. A project without a release tool publishes its notes in GitHub Releases.

## License

Choose the license by project type when the repository is created:

- Applications (services, desktop or web apps, agents) use GPL-3.0-only, so distributed modifications stay open source. Replace `LICENSE` with the GPL text (`gh api licenses/gpl-3.0 --jq .body > LICENSE`) and set package metadata to `GPL-3.0-only`.
- Tools and libraries (CLIs, packages, configs, templates) use MIT, which this template ships in `LICENSE`. Package metadata uses `MIT`.

Record the choice in the README. Change it later only as a deliberate project decision, and keep third-party notices for code or data copied from other projects.

## Repository Checks

Do not commit private tokens, local config, generated workspaces, internal hostnames, or personal filesystem paths.

Keep package or deploy contents intentional. If a file should ship, verify it appears in the package or deployment dry-run.

The review checks come from [`PerfectPan/gh-repo-checks`](https://github.com/PerfectPan/gh-repo-checks): CI runs them through its GitHub Action (`uses: PerfectPan/gh-repo-checks@v1`), and locally they run as a GitHub CLI extension (`gh extension install PerfectPan/gh-repo-checks`). Do not copy the check scripts into this repository; change them upstream. Repository-specific additions, such as extra required files or forbidden patterns, go in `.github/repo-checks.conf`, and repository-specific scripts run as extra steps after the shared check.

Run `gh repo-checks repository` locally before opening review. This generic check does not replace stack-specific tests, but it catches missing template files, tracked local artifacts, obvious secrets, private paths, and drift in review templates.

Workflows reference actions by their latest major version tag, such as `actions/checkout@v7`, not by commit SHA. Runtimes in CI and version files follow the current LTS line of the language, such as the Node.js Active LTS major, and move to the next LTS line in one change when it starts. Workflow files copied from this template take action upgrades from the template rather than local edits.

## Local Git Hooks

Install local hooks after cloning or creating a repository from this template:

```bash
./scripts/install-git-hooks.sh
```

The [pre-commit hook](.githooks/pre-commit) checks whitespace and repository hygiene on the staged changes. If the extension is missing, the hook warns and skips the repository check. Staging MoonBit code or manifests also triggers a JS type check of the working tree. It leaves generated interfaces untouched. Run the full suite separately before pushing.

If `core.hooksPath` is already set to another path, `scripts/install-git-hooks.sh` fails instead of overwriting it. Re-run with `--force` only after confirming the existing hooks can be replaced or moved into `.githooks`.

## Repository Setup

Direct pushes to `main` are part of the initial workflow. When the maintainer switches to required pull requests, audit existing rules and run `gh repo-checks protect --repo OWNER/REPO` in dry-run mode before proposing any settings changes.

Labels are not copied either. GitHub's defaults include `bug` and `enhancement` but not `task`, and an issue template's label only applies when the label exists, so create it once:

```bash
gh label create task --repo OWNER/REPO --color 0E8A16 --description "Maintenance, refactoring, dependency, or tooling work"
```

## Security Reports

Use `SECURITY.md` for vulnerability reporting guidance. Do not include secrets, exploit details, or private infrastructure in public issues or pull requests.
