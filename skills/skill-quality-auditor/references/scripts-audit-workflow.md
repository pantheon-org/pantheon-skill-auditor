---
category: scripts
priority: MEDIUM
source: skill audit automation
---

# Audit Workflow Automation

Complete workflow for running automated skill quality audits. Covers setup, execution, and maintenance of audit processes.

## Workflow Overview

**Purpose**: Automate skill quality evaluation on schedule and on-demand  
**Outputs**: Quality reports, duplication analysis, aggregation recommendations  
**Schedule**: Weekly automated + on-demand for new skills

## Prerequisites

- Go 1.21+ (for building the binary)
- Bun runtime (for TypeScript aggregation scripts)
- Write access to the skill folders: `--store` writes to `.audits/` in each one

Build the binary once from the repo root:

```bash
bun run build:skill-auditor
```

## Audit Commands

### Single skill evaluation

```bash
skill-auditor evaluate <domain/skill-name> --json
```

**Options:**

- `--json` - Machine-readable JSON output
- `--store` - Write results to `<skill folder>/.audits/YYYY-MM-DD/`
- `--repo-root` - Explicit repo root (auto-detected if omitted)
- `--base <ref>` - Also score the skill as it was at a git ref and report the delta (see [Audit against a git ref](#audit-against-a-git-ref))

**Output:** JSON score report

### Batch audit

```bash
skill-auditor batch <skill1> <skill2> [skill3...]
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
skill-auditor batch $(find skills -name "SKILL.md" | sed 's|skills/||;s|/SKILL.md||') --store

# Review stored results
find skills -path "*/.audits/$(date +%Y-%m-%d)/audit.json" -exec jq '.grade' {} +
```

### Phase 3: Duplication Analysis

```bash
# Detect duplication
mkdir -p .context/analysis
pantheon-skill-auditor duplication skills > .context/analysis/duplication-report.md

# Review high-priority pairs
grep -A5 "High" .context/analysis/duplication-report.md
```

### Phase 4: Aggregation Planning

```bash
# Plan aggregation for each family
pantheon-skill-auditor plan-aggregation --family bdd
pantheon-skill-auditor plan-aggregation --family typescript
pantheon-skill-auditor plan-aggregation --family bun
```

### Phase 5: Generate Summary

```bash
# Create summary report
cat > .context/analysis/audit-summary-$(date +%Y-%m-%d).md <<EOF
# Audit Summary - $(date +%Y-%m-%d)

## Statistics
- Total skills: $(find skills -name "SKILL.md" -not -path "*/.deprecated/*" | wc -l)
- A-grade: X
- B-grade: Y
- C-grade: Z

## Duplication
- High-priority pairs: X
- Critical (>35%): Y

## Recommendations
1. [From aggregation plans]
2. [From duplication report]
EOF
```

## Scheduled Audits

### Weekly Automated Audit

Add to CI/CD pipeline:

```yaml
# .github/workflows/skill-audit.yml
name: Skill Audit
on:
  schedule:
    - cron: '0 0 * * 0'  # Weekly on Sunday
  workflow_dispatch:

jobs:
  audit:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: oven-sh/setup-bun@v1
      - name: Build skill-auditor
        run: bun run build:skill-auditor
      - name: Run full batch audit
        run: |
          skills=$(find skills -name "SKILL.md" | sed 's|skills/||;s|/SKILL.md||' | tr '\n' ' ')
          skill-auditor batch $skills --store
      - run: pantheon-skill-auditor duplication skills
      - uses: actions/upload-artifact@v4
        with:
          name: audit-reports
          path: skills/**/.audits/
          include-hidden-files: true
```

### Pre-Merge Quality Gate

Block PRs with C-grade skills:

```yaml
# .github/workflows/skill-quality-gate.yml
name: Skill Quality Gate
on: pull_request

jobs:
  quality-check:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: oven-sh/setup-bun@v1
      - name: Build skill-auditor
        run: bun run build:skill-auditor
      - name: Check changed skills
        run: |
          for skill in $(git diff --name-only origin/main | grep "skills/.*/SKILL.md" | sed 's|skills/||;s|/SKILL.md||'); do
            skill-auditor evaluate "$skill" --json --store
          done
          skill-auditor batch $(git diff --name-only origin/main | grep "skills/.*/SKILL.md" | sed 's|skills/||;s|/SKILL.md||' | tr '\n' ' ') --fail-below B
```

## Stored Audit Output

`evaluate --store` and `batch --store` write each audit next to the skill it scored, in
`<skill folder>/.audits/<date>/`:

- `audit.json`: the scores, grade and findings, for tools and `check-stored`
- `Analysis.md`: the dimension-by-dimension write-up
- `Remediation.md`: the plan to raise the grade

There is no separate review-report format to follow or validate.

## Report Interpretation

### Quality Report

```markdown
| Skill | Score | Grade | Lines |
|-------|-------|-------|-------|
| bdd-testing | 98/120 | A | 64 |
```

**Actions:**

- Score <90: Review and improve
- Score <80: Critical issues
- Lines >300: Consider progressive disclosure

### Duplication Report

```markdown
| Skill Pair | Similarity | Action |
|------------|------------|--------|
| bdd-gherkin ↔ cucumber | 42% | Aggregate |
```

**Actions:**
>
- >35%: Immediate aggregation
- 20-35%: Plan aggregation
- <20%: Monitor

## Maintenance

### Weekly Tasks

- [ ] Review automated audit reports
- [ ] Check for new duplication
- [ ] Update baseline metrics
- [ ] Address C-grade skills

### Monthly Tasks

- [ ] Full collection evaluation
- [ ] Update aggregation plans
- [ ] Review deprecated skills
- [ ] Archive old reports

### Quarterly Tasks

- [ ] Complete audit cycle
- [ ] Major consolidation if needed
- [ ] Update documentation
- [ ] Team review of metrics

## See Also

- `scripts-ci-integration.md` - CI/CD setup
- `reporting-analysis.md` - Interpreting results
- `reporting-dashboards.md` - Visualization
