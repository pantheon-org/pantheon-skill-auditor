# pantheon-skill-auditor

Skill quality auditor and offline skill validator for agent skills, as one binary:
`pantheon-skill-auditor`.

| Command | Purpose |
|---|---|
| `evaluate`, `batch` | Score skills against the 9-dimension quality framework (A to F) |
| `check-stored`, `duplication`, `prune-audits`, `plan-aggregation` | Stored audits and corpus-level analysis |
| `validate`, `check` | Offline structure, link, content and artifact validation (exit 0 clean, 1 error, 2 warning, 3 usage) |
| `probes` | Invocation probes: would a skill's description win the requests it should? |
| `analyze` | Content metrics, trigger-phrase drift and the shared skill-listing budget |
| `skill install` | Install the bundled `skill-quality-auditor` skill into detected agents |

The validator's flags work before or after the subcommand, as on the former standalone
`skill-validator-rs` binary, which this repository still builds as a thin wrapper.

## Install

Releases ship a shell installer and tarballs for macOS and Linux (arm64 and x86_64).
Until this repository has its own release, the latest is
[tekhne `tool/pantheon-skill-auditor-v0.3.0`](https://github.com/pantheon-org/tekhne/releases/tag/tool%2Fpantheon-skill-auditor-v0.3.0).

## Use in a workflow

The repository is also a GitHub Action. This workflow audits every skill in a folder on each pull request, and fails
when a skill's grade falls below B, or a new skill starts below it:

```yaml
name: Audit skills
on:
  pull_request:
permissions:
  contents: read
jobs:
  audit:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
        with:
          persist-credentials: false
      - uses: pantheon-org/pantheon-skill-auditor@<commit sha>
        with:
          skills: .agents/skills
```

`contents: read` is the only permission it needs. In a private repository, set `fetch-depth: 0` on `actions/checkout`,
so that the base commit is there to compare with. The job summary shows each skill's grade before and now. The action
runs on Linux and macOS, x86_64 and arm64, and compares with the base of the pull request or the commit a push moved
from.

| Input | Default | What it does |
|---|---|---|
| `skills` | none | The skills to audit, one path a line: a skill, or a folder of skills. Without it, the action only installs the binary |
| `fail-on` | `drop-below-floor` | What fails the step, as listed below |
| `min-grade` | `B` | The lowest accepted grade |
| `allow-dirs` | `evals` | Extra folders a skill may hold, separated by commas |
| `base` | from the event | The commit or branch to compare with |
| `save-audits` | `false` | `true` saves audits through a pull request, as described below |
| `keep-audits` | `5` | How many saved audits to keep for each skill |
| `token` | the workflow's token | The token that opens the audit pull request |
| `report-usage` | `false` | `true` tells us that your repository uses the action, as described below |
| `report-private-repository` | `false` | `true` agrees to name a private repository in that report |
| `version` | the action's own release | The release to install |
| `sha256` | the published digest | The expected digest of the tarball for the runner's platform |

| `fail-on` | Fails when |
|---|---|
| `drop-below-floor` | a grade is below `min-grade`, and it fell or there is no earlier grade |
| `drop` | a grade is lower than on the base commit, wherever it lands |
| `floor` | a grade is below `min-grade`, even if it did not change |
| `none` | never for a skill; it only reports |

A skill with an invalid structure, or one that cannot be graded, fails under every value but `none`. The outputs are
`results` (JSON, one object a skill), `regressed`, `lowest-grade` and `audits-pull-request`; they are set when the step
fails too.

### Save audits over time

With `save-audits: true`, the action keeps a history of each skill's score in your repository. When a score on the
default branch differs from the last saved audit, it saves a new one in `<skill folder>/.audits/<date>/` and opens one
pull request, or updates the one that is open. The pull request lists each changed skill with its old and new score and
its score history, and its title says how many scores fell. When nothing changed, it opens nothing.

```yaml
name: Save skill audits
on:
  push:
    branches: [main]
  schedule:
    - cron: "0 6 * * 1"
permissions: {}
concurrency:
  group: save-skill-audits
jobs:
  save:
    runs-on: ubuntu-latest
    permissions:
      contents: write
      pull-requests: write
    steps:
      - uses: actions/checkout@v7
        with:
          persist-credentials: false
      - uses: pantheon-org/pantheon-skill-auditor@<commit sha>
        with:
          skills: .agents/skills
          fail-on: none
          save-audits: true
```

- It needs version 0.6.0 or later, the two write permissions above, and **Allow GitHub Actions to create and approve pull
  requests** under Settings > Actions > General.
- Keep the pull request workflow above as well. It writes nothing, so it also works for a fork, and it warns when a skill
  scores below its last saved audit.
- Workflows on a pull request opened with the workflow's own token wait for a person's approval. Pass an app's token as
  `token` to avoid that.
- A lower score is called a fall only when the same auditor version gave both scores. Otherwise the pull request names the
  versions.
- The action rewrites its own branch, `skill-audits/<default branch>`, so do not push to it.

### Tell us you use it

With `report-usage: true`, the action sends us a small report, so we know whom a change to the scores affects and which
versions are still in use. It is off by default. **When you turn it on, your repository is named on a public page**, the
pinned [Adoption reports](https://github.com/pantheon-org/pantheon-skill-auditor/issues/147) issue.

```yaml
permissions:
  contents: read
  id-token: write
```

Add `id-token: write` to the permissions the job already has. The job uses it to prove which repository it is, so there
is no secret to set.

| Sent | Never sent |
|---|---|
| The name of the repository | The names of your skills |
| The versions of the action and the auditor | Grades and scores |
| How many skills were audited | The contents of any file |
| `fail-on`, `min-grade`, and whether `save-audits` is on | Commits, authors and every other input |

- The job summary shows the exact report before it is sent. Its fields are listed in
  [usage-report.schema.json](.github/usage-report.schema.json), and a report with any other field is refused.
- It is sent from the default branch only, on a push, a schedule or a run by hand, and never from a pull request. One
  report a day is kept.
- A report that cannot be sent is a warning. It never fails the audit.
- A private or internal repository is refused, unless `report-private-repository: true` agrees to name it.
- To stop, remove the input. To be taken off the page as well, open an issue.

### Run the commands yourself

To run the commands yourself, leave `skills` out. Pin the release with its digest to trust nothing but your own
workflow file:

```yaml
- uses: pantheon-org/pantheon-skill-auditor@<commit sha>
  with:
    version: "0.5.0"
    sha256: "<sha-256 of the tarball for the runner's platform>"
- run: pantheon-skill-auditor validate structure --allow-dirs=evals path/to/skill
```

`validate structure`, `check` and `analyze content` also take a directory of skills. When the path has no
`SKILL.md`, every skill up to six levels below it is checked and the report ends with totals; `--max-depth=N`
changes the depth, and `--max-depth=0` checks the path alone.
Add `-o compact` for one line per skill with only its warnings and errors beneath it.

`validate security <dir>` runs offline security checks over every text file in a skill: prompt-override
phrases, private keys and live-format credentials, reverse shells, downloads piped into a shell, credential
access, persistence, unverified package sources, hidden Unicode and opaque base64. Command rules only look at
code (fenced or indented blocks in Markdown, every line of a script), so prose that describes a technique is
not flagged. `check` runs them too (`--skip-security` leaves them out); they do not affect the audit grade. The rules are curated from
[agent-skills-eval](https://github.com/caohaotiantian/agent-skills-eval) and
[SkillClinic](https://github.com/Dongdarealest/SkillClinic), both MIT licensed.

A finding can be allowed, and stays in the report as an info result. In the skill, a comment such as
`# skill-validator: allow SEC020 -- the vendor's documented installer` on the matching line or the line above it
allows warning-level rules only; a marker for an error-level rule (a prompt override, a key, a reverse shell,
hidden Unicode) has no effect and is reported, so a skill cannot hide its own findings. Whoever runs the check can
allow any rule with `--allow-security-rules=SEC001,SEC020`.

## Stored audits

`evaluate --store` and `batch --store` save each audit beside the skill, in `.audits/<date>/`. `audit.json` records the
auditor version as `auditorVersion`. When a stored audit is stale, `check-stored` names both versions if they differ, so
a score moved by a new release can be told from one moved by the skill:

```text
STALE my-skill: score changed (stored 121, now 123); stored by auditor 0.4.0, now 0.5.0
```

An audit stored before the field existed is still compared, and its version is reported as unknown.

## Shell completion

`pantheon-skill-auditor completion <shell>` prints a completion script for `bash`, `zsh`, `fish`, `powershell` or
`elvish`. The validator commands (`validate`, `check`, `probes`, `analyze`) pass their arguments through to the embedded validator, so completion offers the command names but not their flags.

```bash
pantheon-skill-auditor completion zsh > "${fpath[1]}/_pantheon-skill-auditor"
pantheon-skill-auditor completion bash > /etc/bash_completion.d/pantheon-skill-auditor
```

## Development

```bash
cargo fmt --all --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test --workspace --locked
```

Some golden-corpus tests score live skills from a
[pantheon-org/tekhne](https://github.com/pantheon-org/tekhne) checkout. They skip themselves
unless `TEKHNE_ROOT` points at one; the frozen fixtures always run.

The shared helpers come from
[pantheon-agentic-harness-dev-kit](https://github.com/pantheon-org/pantheon-agentic-harness-dev-kit)
(`pahdk-core`, `pahdk-install`), pinned to a git tag until they are published to crates.io.

## History

Extracted from [pantheon-org/tekhne](https://github.com/pantheon-org/tekhne) with
`git filter-repo` (`crates/skill-validator-rs`, `crates/skill-auditor` and
`skills/agentic-harness/skill-quality-auditor`, now `skills/skill-quality-auditor/`). Commit messages keep
their original `#NNN` references, which point at tekhne pull requests.
