# pantheon-skill-auditor

Rust command line tool (`pantheon-skill-auditor`) that scores agent skills on a 9-dimension quality framework and
validates them offline, plus the bundled `skill-quality-auditor` agent skill. See `README.md` for what it does and
how it is installed.

## Layout

- `crates/skill-validator-rs/`: the offline validator (structure, content, links, triggers, probes, listing budget).
  The auditor consumes it, and the repository still builds it as a thin wrapper binary.
- `crates/skill-auditor/`: the scorer, reporters and CLI. `src/lib.rs` documents the scoring path;
  `src/scorer/` has one module per dimension (`d1_` to `d9_`). `tests/` holds the integration tests and
  `tests/golden-corpus/`.
- `skills/skill-quality-auditor/`: the skill (`SKILL.md`, `AGENTS.md`, `references/`, `evals/`, `assets/`).
  `crates/skill-auditor/build.rs` embeds it in the binary, except `.audits/`, so a change here changes the binary.
  `crates/skill-auditor/tests/bundled_skill_docs.rs` fails when its docs name a command, flag, reference or grade that the
  binary does not have.
- `action.yml`: composite action that installs a released binary, verified against a SHA-256, and audits the skills a
  workflow names, can save the audits through a pull request and can report its use. Its logic is in
  `.github/scripts/action-install.sh`, `.github/scripts/action-audit.sh`, `.github/scripts/action-save.sh` and
  `.github/scripts/action-report.sh`, which must work on bash 3.2.
  `.github/workflows/ci-action.yml` runs the first two on Linux and macOS.
- `.github/workflows/`: CI. `.github/workflows/ci-testing.yml` is the source of truth for what must pass.
  `.github/workflows/ci-audit-skill.yml` audits the skill with a released binary, installed through `action.yml`. All but
  `.github/workflows/release.yml`, `.github/workflows/ci-action.yml`, `.github/workflows/repo-save-audits.yml` and
  `.github/workflows/repo-usage-reports.yml` are rendered by the scaffold (see "Rendered files").
  `.github/workflows/repo-save-audits.yml` saves the skill's audits in `.audits/` through a pull request; do not write
  them by hand.
- Usage reports: a repository that sets `report-usage` sends the fields of `.github/usage-report.schema.json` to the
  verifier in `pantheon-org/pantheon-scaffold`, which comments on the pinned "Adoption reports" issue here.
  `.github/workflows/repo-usage-reports.yml` and `.github/scripts/usage-page.sh` keep them on the `adoption-data` branch
  and rewrite that issue. Never edit, rename or close it. A new field goes in the schema first.
- `.scaffold/config.pkl`: the pantheon-scaffold configuration. `.scaffold/manifest.json` records what it rendered.
- `.context/`: gitignored working state. Never commit it.

## Rendered files

The CI, tooling and lint files are rendered from the `pantheon-scaffold` package by `.scaffold/config.pkl`, and
`Scaffold check` fails when one drifts. Change `.scaffold/config.pkl` (for example `toolchain`) and run
`pantheon-scaffold render` instead of editing a rendered file by hand, or move to a newer package with
`pantheon-scaffold upgrade <version>`. Kept by hand: `hk.pkl`, `mise.toml`, the release-please files, `SECURITY.md`
and the cargo-dist `.github/workflows/release.yml`. `.github/scripts/tag-release.sh` also relabels the merged release PR.
Renovate skips the rendered workflows, so their action pins move with `upgrade`. It also ignores
`actions/upload-artifact` and `actions/download-artifact`: set their commits in `dist-workspace.toml`, then run
`dist generate`. `hk.pkl` takes the shared hook steps from `.github/hk.shared.pkl`.
The linter exceptions of `.github/workflows/repo-usage-reports.yml` come from `.scaffold/presets/usage-reports.pkl`.

Before adding CI, tooling or scripts, follow this rule:

@.agents/rules/scaffold-first.md

## Commands

Tools are pinned in `.mise.toml`, which the scaffold renders; a tool of this repository alone goes in `mise.toml`.
`mise.lock` records every tool with its checksum. `mise install --include-lazy` sets them up and installs the git
hooks.

```bash
cargo fmt --all --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo build --workspace --locked
cargo test --workspace --locked
mise run lint        # markdown, via rumdl
mise run check       # every hk check, the same steps as the git hooks
mise run lint:shell  # shellcheck, and a bats test for each local script
mise run test:shell  # the bats tests in tests/shell/
```

Run `cargo` with `--locked`: CI does. When checking test results, require `0 failed` on every suite; do not add up
the "passed" counts.

## Golden-corpus tests

- `crates/skill-auditor/tests/golden-corpus/goldens.json` is the regression baseline for grades and dimension scores.
  A change that moves a score fails `grade_parity`.
- Regenerate it only when the scoring change is intended, and review the diff before committing:

```bash
BLESS_GOLDENS=1 cargo test -p pantheon-skill-auditor --test grade_parity
```

- Some live-skill entries are skipped unless `TEKHNE_ROOT` points at a `pantheon-org/tekhne` checkout. The frozen
  fixtures always run.
- A new scorer can change grades in consuming repositories, so say so in the PR and expect them to refresh their
  stored audits when they bump the pin.

## Conventions

- Branch off `main`, never commit to it. Conventional commits with a scope, for example `fix(scorer): count an empty
  section once`; the squash-merge subject ends in the PR number.
- PR bodies use the three headings in `.github/pull_request_template.md`: What, Why, Notes.
- A PR title is `type(scope): lowercase summary`, checked by the Conventional Commit Title workflow. PRs are
  squash-merged, so the title is the commit message release-please reads. The allowed types are release-please's
  defaults, listed in `.github/commit-types.txt`; the title workflow holds a copy in its regex, and
  `.github/scripts/check-commit-types.sh` fails if the two drift.
- Git hooks run through `hk` (`hk.pkl`): rustfmt, rumdl, yamllint, shellcheck and actionlint on commit; clippy and
  tests on push. Do not skip them.
- `.github/workflows/release.yml` is generated by cargo-dist: never edit it by hand. Its known zizmor and actionlint
  findings are listed in `.github/zizmor.yml` (matched by line and column) and `.github/actionlint.yaml`. After
  `dist generate`, re-run both linters and update the line numbers if they moved.
- Markdown is linted by rumdl with `.rumdl.toml`. Shell scripts must pass shellcheck.
- A script in `.github/scripts/` that the scaffold does not render needs a bats test, `tests/shell/<name>.bats`. The
  `CI: Shell scripts` workflow (`shellScripts` in `.scaffold/config.pkl`) lints every shell file outside the golden
  corpus, fails a local script with no test, and runs the tests.
- The Rust toolchain version is set in `rust-toolchain.toml` (the source of truth) and `toolchain` in
  `.scaffold/config.pkl`, with `rust-version` in `Cargo.toml` as its major.minor. `.mise.toml`,
  `.github/workflows/ci-testing.yml` and `.github/workflows/scan-cargo-deny.yml` follow the render. Change them
  together: `.github/scripts/check-toolchain-version.sh` runs in `.github/workflows/ci-testing.yml` and fails if they
  differ.
- The `pahdk-*` dependencies are pinned in the root `Cargo.toml`, to a git tag. Both must share one pin.
- A workflow `run:` block holds at most 15 lines of code; longer logic goes in a script under `.github/scripts/`.
- `validate` and `check` exit 0 clean, 1 error, 2 warnings only, 3 usage error. Keep those codes; workflows depend
  on them.
- The scoring path is a pure function of on-disk content: no LLM and no network access.
- The pinned `Backlog` issue is written by `.github/workflows/repo-backlog-issue.yml` (`backlogIssue` in
  `.scaffold/config.pkl`). Never edit it: set the type, `Priority` and `Effort` on the issues it lists instead.
- `.github/workflows/repo-evaluated-projects.yml` runs every January, April, July and October and lists, in one issue, the
  outside projects that changed since we evaluated them. An "Evaluate" issue records each review as a new last row of its
  `## Reviewed` table (Source, Commit, Version, Date, Outcome); an outcome starting `stop tracking:` drops the project.
- A workflow, script or action of our own needs an entry with its reason in `localFiles` in `.scaffold/config.pkl`, or
  `Scaffold check` fails.
- State is stored under `$XDG_DATA_HOME/tekhne/skill-auditor` (or `~/.local/share/tekhne/skill-auditor`). Keep that
  path.
- This repository audits its own skill with a released binary. Until it has its own release, `ci-audit-skill.yml` uses
  the bootstrap binary from the tekhne `v0.3.0` tool release.
