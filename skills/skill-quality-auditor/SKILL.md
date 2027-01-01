---
name: skill-quality-auditor
description: "Evaluate, score, and remediate agent skill collections using a 9-dimension quality framework (Knowledge Delta, Mindset, Anti-Patterns, Specification Compliance, Progressive Disclosure, Freedom Calibration, Pattern Recognition, Practical Usability, Eval Validation). Performs duplication detection, generates remediation plans, enforces CI quality gates, validates artifact conventions, runs offline security checks, tracks score trends. Use when evaluating skill quality, auditing SKILL.md files, scoring agent skills, generating remediation plans, detecting duplicate skills, validating skill format, enforcing quality gates, optimizing for A-grade publication, comparing audit baselines, batch skill assessments. Triggers: 'check my skills', 'skill audit', 'improve my SKILL.md', 'quality check', 'A-grade scoring', 'quality gates', 'eval validation', 'audit all skills', 'remediation plan', 'skill judge', 'dimension scoring'."
---

# Skill Quality Auditor

Navigation hub for evaluating, maintaining, and improving skill quality with 9-dimension framework scoring.

## Prerequisites

Every command below runs the `pantheon-skill-auditor` CLI, which ships this skill. Confirm it is on `PATH`:

```bash
pantheon-skill-auditor --version
```

If it is missing, install the latest release (macOS and Linux). There is no fallback without it.

```bash
curl -LsSf -o installer.sh https://github.com/pantheon-org/pantheon-skill-auditor/releases/latest/download/pantheon-skill-auditor-installer.sh
sh installer.sh
```

## Quick Start

`<skill>` is a path such as `./path/to/skill`, or the part after `skills/`.

Score one skill and save the audit beside it:

```bash
pantheon-skill-auditor evaluate <skill> --json --store
```

Gate several skills on a grade:

```bash
pantheon-skill-auditor batch <skill1> <skill2> --fail-below B
```

Check structure, links and security without scoring:

```bash
pantheon-skill-auditor check <skill-folder> --allow-dirs=evals
```

Find skills that overlap:

```bash
pantheon-skill-auditor duplication skills
```

## When to Use

- Evaluate skills before merge or publication using 9-dimension scoring
- Generate remediation plans, detect duplication (>20% threshold), or enforce CI quality gates
- Validate eval scenario coverage and artifact conventions

## When Not to Use

- Write the skill first — do not audit an unfinished draft
- Avoid using this as a substitute for peer review of logic or domain accuracy

## Workflow

1. Run `pantheon-skill-auditor evaluate <skill> --json --store`
2. Read `Remediation.md` in `<skill folder>/.audits/<date>/` for per-dimension gaps and fixes
3. Fix the dimension with the most points available
4. Run the auditor again to verify improvement, and stop at the target grade (A is 126/140)

## Mindset

- Use scores as directional signals, not absolute truth.
- Apply deterministic, reproducible checks over manual review.
- Use threshold-based evaluation rather than relative comparisons.
- Keep audit rules strict for safety and consistency; stay flexible elsewhere.

## Anti-Patterns (Summary)

- NEVER skip baseline comparison in recurring audits — WHY: score regressions go undetected without a prior audit.json
- NEVER compare scores from different auditor versions — WHY: a release can move a score when the skill did not change
- NEVER ignore Knowledge Delta below 15/20 — WHY: low D1 means the skill adds no value over LLM baseline
- NEVER apply subjective scoring — WHY: scores drift between evaluators and cannot be automated in CI
- NEVER create kitchen-sink skills covering unrelated tasks — WHY: broad scope kills D7 and prevents correct triggering
- NEVER use harness-specific paths in skill content — WHY: absolute paths break when installed in a different repo
- NEVER list references without "When to Use" conditions — WHY: unconditional loading bloats context and penalises D5

[Detailed Anti-Patterns](references/detailed-anti-patterns.md) has the BAD and GOOD form of each.

## References

Load only the rows that match the task.

### Framework

| Topic | Reference | When to Use |
| --- | --- | --- |
| Per-dimension criteria | [Dimensions](references/framework-dimensions.md) | Explaining one dimension's score |
| How points add up | [Scoring Rubric](references/framework-scoring-rubric.md) | Scoring by hand |
| Weights and grade bands | [Quick Rubric](references/scoring-rubric.md) | Turning a total into a grade |
| A-grade checklist | [Quality Standards](references/framework-quality-standards.md) | Targeting an A |
| Grade gates | [Thresholds](references/quality-thresholds-scoring.md) | Choosing a pass mark |
| Trigger keywords | [Pattern Recognition](references/advanced-pattern-recognition.md) | Improving a description (D7) |
| SKILL.md structure | [Template](references/skill-template.md) | Writing or refactoring a skill |
| Eval layout | [Eval Format](references/eval-format.md) | Adding scenarios (D9) |
| Domain folders | [Taxonomy](references/skill-taxonomy.md) | Filing a skill under a domain |

### Operations

| Topic | Reference | When to Use |
| --- | --- | --- |
| Every command and its flags | [Commands](references/scripts-audit-workflow.md) | Running anything beyond Quick Start |
| Worked examples | [Examples](references/examples-audit-workflows.md) | Checking what output looks like |
| GitHub Action, other CI | [CI Integration](references/scripts-ci-integration.md) | Auditing in a pipeline |
| Stored audits and trends | [Reading Audits](references/reporting-analysis.md) | Comparing with an earlier score |
| Fixing gaps | [Remediation](references/remediation-planning.md) | Acting on `Remediation.md` |
| Write-up layout | [Dimension Template](references/dimension-analysis-template.md) | Reporting findings to a person |
| Finding overlap | [Duplication](references/duplication-detection-algorithm.md) | Reading a duplication report |
| Removing overlap | [Deduplication](references/duplication-remediation.md) | Choosing to merge, extract or delete |
| Hub and references design | [Aggregation](references/aggregation-pattern.md) | Deciding whether to merge a family |
| Merge steps | [Aggregation Steps](references/aggregation-implementation.md) | Carrying out a merge |
