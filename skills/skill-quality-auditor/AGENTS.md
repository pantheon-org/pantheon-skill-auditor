# Skill Quality Auditor - Navigation Guide

This skill evaluates and maintains a skill collection with the 9-dimension quality framework. `SKILL.md` lists every
reference with the condition for loading it; this file gives the order to load them in for each task.

## Usage Instructions

1. Read `SKILL.md`, the navigation hub.
2. Find your task below.
3. Load only the references listed for that task. Do not load them all upfront.
4. Run the `pantheon-skill-auditor` CLI for every score. The skill bundles no scripts.

## Navigation Workflow

### For Quality Evaluation

1. Run `pantheon-skill-auditor evaluate <skill> --json --store`
2. Load `framework-dimensions.md` for the dimensions that lost points
3. Load `framework-quality-standards.md` when the target is an A
4. Load `framework-scoring-rubric.md` only to explain how points add up, or `scoring-rubric.md` for grade bands alone

### For Remediation

1. Read `Remediation.md` in `<skill folder>/.audits/<date>/`, beside `Analysis.md` and `audit.json`
2. Load `remediation-planning.md` for the common fix patterns, fix, then re-audit
3. Load `detailed-anti-patterns.md` for D3, `advanced-pattern-recognition.md` for D7
4. Load `dimension-analysis-template.md` when a person wants the findings written up

### For Duplication

1. Run `pantheon-skill-auditor duplication skills`
2. Load `duplication-detection-algorithm.md` to read the report
3. Load `duplication-remediation.md` to choose a fix

### For Aggregation

1. Load `aggregation-pattern.md` to decide whether to merge
2. Run `pantheon-skill-auditor plan-aggregation --family <prefix>` for a first draft
3. Follow `aggregation-implementation.md`

### For Eval Validation (D9)

1. Load `eval-format.md`
2. Write at least 3 scenarios in `evals/`, and list the instructions they cover
3. Run each scenario with your agent and compare its output against `criteria.json`
4. Re-run `pantheon-skill-auditor evaluate <skill> --json` to confirm the D9 score

### For Automation

1. Load `scripts-ci-integration.md` for the GitHub Action or another CI system
2. Load `quality-thresholds-scoring.md` to choose the pass mark
3. Load `scripts-audit-workflow.md` for a command's flags

### For History and Trends

1. Load `reporting-analysis.md`

### For Writing a Skill

1. Load `skill-template.md`
2. Load `skill-taxonomy.md` only when the collection is organised in domain folders

## Success Criteria

- Every skill in scope has a stored audit from the current auditor version
- Every skill below its target grade has been remediated and re-audited
- Each pair above 20% similarity has a decision: merge, extract or keep separate
- CI fails a pull request that lowers a grade below the chosen floor
