# Audit Workflow Examples

## Single Skill Audit

```bash
pantheon-skill-auditor evaluate infrastructure/terraform-generator --json --store
```

Output (shortened):

```json
{
  "skill": "infrastructure/terraform-generator",
  "auditorVersion": "0.6.0",
  "dimensions": {
    "antiPatternQuality": 9,
    "evalValidation": 17,
    "freedomCalibration": 15,
    "knowledgeDelta": 18,
    "mindsetProcedures": 13,
    "patternRecognition": 8,
    "practicalUsability": 14,
    "progressiveDisclosure": 13,
    "specificationCompliance": 13
  },
  "total": 120,
  "maxTotal": 140,
  "grade": "B+"
}
```

Next steps based on output:

- `patternRecognition` at 8/10 -> add more trigger keywords to the `description`
- `antiPatternQuality` at 9/15 -> add NEVER statements with a WHY and a BAD and GOOD example

## Batch Audit of a Collection

```bash
pantheon-skill-auditor batch \
  $(find skills -name SKILL.md | sed 's|^skills/||;s|/SKILL.md$||') \
  --store
```

Output:

```text
ci-cd/github-actions-generator            A  (127/140)
infrastructure/terraform-generator        B+ (120/140)
────────────────────────────────────────────────────────────
Total: 2 skill(s)  Average: 123/140
```

`batch` needs at least one skill. In a script, skip the call when the list is empty.

## Comparing with a Branch

```bash
pantheon-skill-auditor batch <skill1> <skill2> --repo-root . --base origin/main
```

## Remediation Workflow

```bash
pantheon-skill-auditor evaluate documentation/markdown-authoring --json --store
# Score: 98/140 (C)

cat skills/documentation/markdown-authoring/.audits/$(date +%Y-%m-%d)/Remediation.md
# Lists the gaps, most points available first, each with what happened, a likely cause and a fix

# After applying fixes:
pantheon-skill-auditor evaluate documentation/markdown-authoring --json --store
# Score: 128/140 (A)
```

## Structure and Security Checks

```bash
# Structure, links, content and security; exits 0 clean, 1 error, 2 warnings only, 3 usage error
pantheon-skill-auditor check skills/documentation/markdown-authoring --allow-dirs=evals

# Security alone
pantheon-skill-auditor validate security skills/documentation/markdown-authoring
```
