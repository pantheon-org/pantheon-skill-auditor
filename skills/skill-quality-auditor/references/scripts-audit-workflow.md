---
category: scripts
priority: MEDIUM
source: skill audit automation
---

# Audit Commands and Workflow

The commands of `pantheon-skill-auditor`, and the order to run them in over a whole collection.

## Prerequisites

- `pantheon-skill-auditor` on `PATH` (see Prerequisites in `SKILL.md` to install it)
- Write access to the skill folders: `--store` writes to `.audits/` in each one

## Audit Commands

### Single skill evaluation

```bash
pantheon-skill-auditor evaluate <domain/skill-name> --json
```

**Options:**

- `--json` - Machine-readable JSON output
- `--store` - Write results to `<skill folder>/.audits/YYYY-MM-DD/`
- `--repo-root` - Explicit repo root (auto-detected if omitted)
- `--base <ref>` - Also score the skill as it was at a git ref and report the delta (see [Audit against a git ref](#audit-against-a-git-ref))

**Output:** JSON score report

### Batch audit

```bash
pantheon-skill-auditor batch <skill1> <skill2> [skill3...]
```

**Options:**

- `--json` - Machine-readable JSON array output
- `--store` - Write each result to `<skill folder>/.audits/YYYY-MM-DD/`
- `--fail-below <grade>` - Exit 1 if any skill scores below this grade (e.g. `B+`)
- `--base <ref>` - Also score each skill at a git ref and report the delta (see [Audit against a git ref](#audit-against-a-git-ref))

**Features:**

- Sequential evaluation with per-skill error isolation
- Failure tracking and summary table
- Audit results stored in `<skill folder>/.audits/YYYY-MM-DD/`
- Exit code reflects failures (0 = all passed, 1 = some failed)

**Output:** Summary table or JSON array

**Use when:** Auditing multiple skills in phases or batches with consolidated tracking

### Audit against a git ref

```bash
pantheon-skill-auditor evaluate <domain/skill-name> --repo-root <checkout> --base origin/main
pantheon-skill-auditor batch <skill1> <skill2> --repo-root <checkout> --base origin/main --json
```

`--base <ref>` reads the whole skill folder (`SKILL.md`, `references/`, `evals/`, `assets/`) at the ref with `git show` into a temporary folder, scores it, scores the current tree, and reports the delta. The working tree is not touched, and `--store` still stores only the current result.

- **Needs a checkout:** `--repo-root` must point at a git checkout. An installed copy of the skills is not a repository.
- **Anywhere in the repository:** name a skill under `skills/` by its key, and any other by a path that starts with `./`, `../` or `/`, such as `./.agents/skills/demo`. Results name it by its path from the repository root.
- **New skills:** a skill that does not exist at the ref is reported as `new` with no baseline. It is not an error.
- **Bad refs:** a ref that does not resolve fails the whole run with a clear message. A ref that starts with `-` is rejected before it reaches git.
- **Shallow clones:** the ref must be in the clone's history. In CI, fetch enough depth (`fetch-depth: 0`, or `git fetch --deepen=<n>`) before using `--base`.
- **Output:** with `--json`, `evaluate` prints one comparison record and `batch` an array. Each record has `schema_version` (1), `base` (`ref`, `sha`), `skill`, `status` (`new`, `changed` or `unchanged`), `baseline`, `current`, `delta` and `dimension_deltas`. Without `--base` the output is unchanged.
- **Grades:** `--base` never changes a score. `--fail-below` still gates the current result.

### Prune stored audits

```bash
pantheon-skill-auditor prune-audits [--keep <n>] [--dry-run]
```

Keeps the newest `--keep` audits (default: 5) of every skill in the repository, wherever it is. `--audits-dir <dir>` prunes one folder only. Worktrees, submodules and `node_modules` outside `skills/` are left alone.

### Duplication detection

```bash
pantheon-skill-auditor duplication [skills-dir] [--enhanced] [--threshold <percent>] [--json]
```

**Arguments:**

- `skills-dir` - Skills directory (default: `skills`)
- `--enhanced` - Composite semantic, structural and lexical similarity instead of line overlap
- `--threshold` - Only report pairs at or above this similarity (default: 20)

**Output:** a Markdown report on stdout, or JSON with `--json`. Redirect it to keep it.

### Aggregation planning

```bash
pantheon-skill-auditor plan-aggregation --family <prefix> [--skills-dir <dir>]
```

**Options:**

- `--family` - Skill family prefix (e.g., `bdd`, `typescript`)

**Output:** Aggregation plan with recommendations

### Validation without scoring

```bash
# Structure, links, content and security of one skill, or of every skill under a folder
pantheon-skill-auditor check <dir> [--allow-dirs=evals] [--strict] [-o compact]

# One group alone
pantheon-skill-auditor validate structure <dir>
pantheon-skill-auditor validate security <dir>
pantheon-skill-auditor validate artifacts [paths]
```

`check` and `validate` exit 0 clean, 1 error, 2 warnings only, 3 usage error. The security group looks for prompt
overrides, secrets, reverse shells, downloads piped into a shell, credential access and hidden Unicode. It runs offline
and does not change the audit grade.

### Trigger probes

```bash
pantheon-skill-auditor probes validate <probe-dir>
pantheon-skill-auditor probes score <probe-dir>
pantheon-skill-auditor probes compare <baseline.json> <treatment.json>
```

Estimates whether a description wins the requests it should. See `advanced-pattern-recognition.md`.

### Stored audits

```bash
pantheon-skill-auditor check-stored <skill1> <skill2>
```

Exits 1 when a stored audit is stale or missing. See `reporting-analysis.md` for history and pruning.

## Complete Audit Workflow

### Phase 1: Inventory

```bash
# Count skills
find skills -name "SKILL.md" -not -path "*/.deprecated/*" | wc -l

# List by category
ls -1 skills/ | cut -d- -f1 | sort | uniq -c | sort -rn

# Identify families
ls -1 skills/ | grep -E "^[a-z]+-" | cut -d- -f1 | sort -u
```

### Phase 2: Quality Evaluation

```bash
# Run full batch audit
pantheon-skill-auditor batch $(find skills -name "SKILL.md" | sed 's|skills/||;s|/SKILL.md||') --store

# Review stored results
find skills -path "*/.audits/$(date +%Y-%m-%d)/audit.json" -exec jq '.grade' {} +
```

### Phase 3: Duplication Analysis

```bash
# Detect duplication, and keep the report
pantheon-skill-auditor duplication skills > duplication-report.md
```

### Phase 4: Aggregation Planning

```bash
# Plan aggregation for each family with overlap
pantheon-skill-auditor plan-aggregation --family bdd
```

### Phase 5: Remediation

Work through the `Remediation.md` of each skill below the target grade, lowest score first. See
`remediation-planning.md`.

## Automating It

See `scripts-ci-integration.md` for the GitHub Action and other CI systems.

## Stored Audit Output

`evaluate --store` and `batch --store` write each audit next to the skill it scored, in
`<skill folder>/.audits/<date>/`:

- `audit.json`: the scores, grade and findings, for tools and `check-stored`
- `Analysis.md`: the dimension-by-dimension write-up
- `Remediation.md`: the plan to raise the grade

There is no separate review-report format to follow or validate.

## See Also

- `scripts-ci-integration.md` - CI/CD setup
- `reporting-analysis.md` - Interpreting results
