---
category: scripts
priority: MEDIUM
source: CI/CD integration experience
---

# CI/CD Integration for Skill Quality

Audit skills on every pull request, and keep a history of their scores.

## GitHub Actions

The repository that publishes `pantheon-skill-auditor` is also a GitHub Action. It installs a verified release, checks
the structure of each skill, grades it, and compares the grade with the base commit. It runs on Linux and macOS.

### Quality Gate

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
          fetch-depth: 0
      - uses: pantheon-org/pantheon-skill-auditor@<commit sha>
        with:
          skills: skills
          min-grade: B
```

`skills` takes one path a line: a skill, or a folder of skills. `fail-on` sets what fails the step:

| `fail-on` | Fails when |
|---|---|
| `drop-below-floor` (default) | a grade is below `min-grade`, and it fell or there is no earlier grade |
| `drop` | a grade is lower than on the base commit, wherever it lands |
| `floor` | a grade is below `min-grade`, even if it did not change |
| `none` | never for a skill; it only reports |

Start with the default on an existing collection: it does not block a pull request for a skill that was already below
the floor. Move to `floor` once every skill is above it.

### Score History

```yaml
name: Save skill audits
on:
  push:
    branches: [main]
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
          skills: skills
          fail-on: none
          save-audits: true
```

When a score changes on the default branch, the action saves the audit in `<skill folder>/.audits/<date>/` through one
pull request that it opens or updates. It needs version 0.6.0 or later, and the repository setting **Allow GitHub
Actions to create and approve pull requests**. `keep-audits` sets how many audits stay for each skill (default 5).

## Any Other CI

Install a pinned release, then run `batch` with a grade floor:

```bash
version=0.6.0
curl -LsSf -o installer.sh \
  "https://github.com/pantheon-org/pantheon-skill-auditor/releases/download/v$version/pantheon-skill-auditor-installer.sh"
PANTHEON_SKILL_AUDITOR_INSTALL_DIR="$PWD/.auditor" sh installer.sh
export PATH="$PWD/.auditor:$PWD/.auditor/bin:$PATH"

pantheon-skill-auditor check skills --allow-dirs=evals || [ $? -eq 2 ]  # 2 means warnings only
pantheon-skill-auditor batch \
  $(find skills -name SKILL.md | sed 's|^skills/||;s|/SKILL.md$||') --fail-below B
```

### GitLab CI

Save the commands above as `ci/audit-skills.sh`, then:

```yaml
skill-quality:
  stage: test
  image: debian:stable-slim
  rules:
    - if: $CI_PIPELINE_SOURCE == "merge_request_event"
      changes:
        - skills/**/*
  before_script:
    - apt-get update && apt-get install -y curl ca-certificates git xz-utils
  script:
    - sh ci/audit-skills.sh
```

## Checks That Never Fail the Build

- `pantheon-skill-auditor duplication skills` prints a report and exits 0 whatever it finds. Use `--json` to gate on it.
- `pantheon-skill-auditor probes score <dir>` and the `analyze` commands are advisory.

## See Also

- `quality-thresholds-scoring.md` - Choosing a floor
- `scripts-audit-workflow.md` - Every command and its flags
- `reporting-analysis.md` - Reading stored audits
