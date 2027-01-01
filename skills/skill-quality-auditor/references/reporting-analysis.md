---
category: reporting
priority: MEDIUM
source: skill audit analysis
---

# Reading and Tracking Audits

What a stored audit holds, and how to compare it with an earlier one.

## What an Audit Holds

`evaluate --store` and `batch --store` write three files to `<skill folder>/.audits/<date>/`:

| File | Read it for |
|------|-------------|
| `audit.json` | `total`, `grade`, `dimensions`, `warningDetails` and the `auditorVersion` that gave them |
| `Analysis.md` | The same scores as a table, with the diagnostics |
| `Remediation.md` | The gaps, most points available first, each with a likely cause and a fix |

A second audit on the same day replaces the first.

## Acting on a Score

| Score | Grade | Action |
|-------|-------|--------|
| 126+ | A, A+ | Keep, and re-audit after each change |
| 112-125 | B, B+ | Fix the two dimensions with the most points available |
| 98-111 | C, C+ | Work through `Remediation.md` from the top |
| <98 | D, F | Restructure from `skill-template.md` |

## Comparing with an Earlier Score

Against a git ref, without storing anything:

```bash
pantheon-skill-auditor evaluate <skill> --repo-root . --base origin/main
```

Against the last stored audit:

```bash
# Exits 1 when a stored audit no longer matches the skill, or is missing
pantheon-skill-auditor check-stored <skill>
```

Compare scores only when `auditorVersion` is the same in both. A new release can move a score with no change to the
skill; re-audit the old commit with the new version to tell the two apart.

## Score History

```bash
# date, total, grade and version of each stored audit, oldest first
for audit in <skill-folder>/.audits/*/audit.json; do
  date=$(basename "$(dirname "$audit")")
  jq -r --arg date "$date" '[$date, .total, .grade, .auditorVersion // "unknown"] | @tsv' "$audit"
done
```

To collect history without running it by hand, turn on `save-audits` in the GitHub Action (see
`scripts-ci-integration.md`).

| Change since the last audit | Response |
|-----------------------------|----------|
| Grade fell, same version | Find the commit with `--base`, then fix or revert it |
| Score fell within the grade | Read which dimension moved before the next change |
| Score moved, version differs | Re-audit to set a new baseline |

## Pruning Old Audits

```bash
# Keep the newest 5 audits of each skill; drop --dry-run to delete
pantheon-skill-auditor prune-audits --keep 5 --dry-run
```

## See Also

- `scripts-audit-workflow.md` - Every command and its flags
- `remediation-planning.md` - Acting on `Remediation.md`
