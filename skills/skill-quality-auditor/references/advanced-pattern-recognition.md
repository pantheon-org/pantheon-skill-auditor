---
category: patterns
priority: HIGH
source: skill evaluation analysis
---

# Pattern Recognition: Triggers and Similarity

How to write a description that triggers, and how to read the commands that compare skills.

## Activation Triggers (D7)

A description needs three kinds of words, so that it matches the different ways a user states the same need:

- Domain keywords: "BDD", "Gherkin", "Cucumber"
- Process verbs: "audit", "validate", "analyze", "review"
- Context: "skills", "quality", "standards"

```markdown
# BAD: one activation pattern
skill-quality-auditor: "audit skills"

# GOOD: several ways of asking
skill-quality-auditor: "audit skills", "check quality", "validate standards",
"find duplicate skills", "analyze skill quality"
```

Keep it a sentence about what the skill does and when to use it. A bare keyword list gets a warning from
`pantheon-skill-auditor check`.

### Testing Triggers with Probes

A probe file lists requests that should and should not trigger a skill. Scoring is lexical: it estimates whether the
description would win the request, and no model is run.

```bash
pantheon-skill-auditor probes validate <probe-dir>
pantheon-skill-auditor probes score <probe-dir> > after.json
pantheon-skill-auditor probes compare before.json after.json
```

To see which trigger phrases an edit removed, compare with a checkout of the base commit:

```bash
pantheon-skill-auditor analyze triggers <skill-folder> --base <same-folder-at-base>
```

## Comparing Skills

| Command | Compares | Bands |
|---------|----------|-------|
| `pantheon-skill-auditor duplication skills` | Shared lines | Reports pairs at 20% or more |
| `pantheon-skill-auditor duplication skills --enhanced` | 40% semantic, 35% structural, 25% lexical | Critical 50%, high 30%, moderate 20% |
| `pantheon-skill-auditor semantic-analysis skills` | Concepts, vocabulary, topic and intent | High 60%, moderate 35%, low 20%; lists pairs at 25% or more |
| `pantheon-skill-auditor quality-signals skills` | Nothing: scores each skill on structure, content and quality markers | Excellent 90%, good 75%, fair 60% |
| `pantheon-skill-auditor pattern-analysis skills` | Runs the three analyses and adds a health score | |

All are deterministic text heuristics. Treat a high score as a reason to read both skills, not as proof of overlap.
`quality-signals` is separate from the 9-dimension grade: do not use one in place of the other.

## Low-Score Patterns

- Total stuck in the C range: too little expert content (D1) and no failure modes (D3)
- Low D1: generic guidance the model already has
- Low D5: everything in `SKILL.md`, nothing in `references/`
- Low D3: prohibitions with no WHY, or no BAD and GOOD contrast

## See Also

- `framework-dimensions.md` - Dimension definitions
- `duplication-remediation.md` - Acting on overlap
