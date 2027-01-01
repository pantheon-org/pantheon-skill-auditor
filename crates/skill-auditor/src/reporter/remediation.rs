//! Markdown remediation plan (Go `reporter.Remediation`). Output strings,
//! including the emoji prefixes and heading punctuation, are reproduced
//! verbatim from the Go source for downstream parity.

use super::DIMENSION_ORDER;
use crate::scorer::{attainable_max, Diagnostic, Result};
use std::collections::HashMap;
use std::fmt::Write;

/// Generic per-dimension improvement advice, keyed by camelCase dimension name
/// (Go `dimensionAdvice`).
fn dimension_advice(key: &str) -> Option<&'static str> {
    match key {
        "knowledgeDelta" => Some("Add expert-signal keywords: NEVER, ALWAYS, production, gotcha, pitfall, anti-pattern. Remove beginner-oriented patterns (npm install, getting started, hello world)."),
        "mindsetProcedures" => Some("Add a `## Mindset` or `## Philosophy` section. Use numbered procedure lists. Add `## When to Use` and `## When NOT to Use` sections."),
        "antiPatternQuality" => Some("Add NEVER statements paired with `WHY:` explanations, more than 8 strong directives (NEVER, ALWAYS, MUST) in all. Include BAD/GOOD contrast examples. List at least 5 of the anti-patterns in `evals/instructions.json`."),
        "specificationCompliance" => Some("Expand the `description` frontmatter to >200 characters. Ensure no harness-specific paths, agent references, or `../` escapes outside code blocks. End `SKILL.md` with a `## References` table: Topic, Reference (a link), When to Use."),
        "progressiveDisclosure" => Some("Add a `references/` directory with focused deep-dive `.md` files. Keep `SKILL.md` under 150 lines to maximise the score."),
        "freedomCalibration" => Some("Balance prescriptive language (NEVER/ALWAYS) with permissive alternatives (consider, optionally, may)."),
        "patternRecognition" => Some("Expand the `description` frontmatter field to more than 15 qualifying words (words longer than 3 characters)."),
        "practicalUsability" => Some("Add more fenced code blocks (aim for >5 pairs). Include `./` or `bun run` commands. Use language-tagged fences (```bash, ```typescript)."),
        "evalValidation" => Some("Create an `evals/` directory with `instructions.json`, `summary.json`, and at least 3 scenario subdirectories each containing `task.md`, `criteria.json` (checklist summing to 100), and `capability.txt`."),
        _ => None,
    }
}

/// Likely cause per dimension, keyed like [`dimension_advice`]. States what the
/// scorer looks for and so what a shortfall usually means; it is a prompt for
/// the author, not a diagnosis.
fn likely_cause(key: &str) -> Option<&'static str> {
    match key {
        "knowledgeDelta" => Some("The text reads as generic or beginner material: few expert signals (NEVER, ALWAYS, production, gotcha, pitfall) and some tutorial phrasing the scorer penalises."),
        "mindsetProcedures" => Some("There is no Mindset or Philosophy section, few numbered procedures, or the When to Use and When NOT to Use sections are missing."),
        "antiPatternQuality" => Some("Anti-patterns are missing, or they are stated without a WHY or a BAD/GOOD contrast."),
        "specificationCompliance" => Some("The `description` is short or keyword-stuffed, or the skill names harness-specific paths, agents, or `../` links outside code blocks, or the References section is not the last section or has no links."),
        "progressiveDisclosure" => Some("Detail sits inline in `SKILL.md` instead of `references/`, or `SKILL.md` is long."),
        "freedomCalibration" => Some("`SKILL.md` has too few directive markers (NEVER, ALWAYS, MUST) next to its permissive wording, so instruction specificity scores low."),
        "patternRecognition" => Some("The `description` frontmatter is short, so it carries few trigger words for a model to match a request against."),
        "practicalUsability" => Some("There are few fenced code blocks, some lack a language tag, or no runnable command appears."),
        "evalValidation" => Some("`evals/` is missing or incomplete: no `instructions.json` or `summary.json`, coverage under 80%, or fewer than 3 valid scenarios."),
        _ => None,
    }
}

/// Map a dimension display label to its D-code for diagnostic lookup (Go
/// `dimLabelToCode`).
fn dim_label_to_code(label: &str) -> &'static str {
    match label {
        "Knowledge Delta" => "D1",
        "Mindset + Procedures" => "D2",
        "Anti-Pattern Quality" => "D3",
        "Specification Compliance" => "D4",
        "Progressive Disclosure" => "D5",
        "Freedom Calibration" => "D6",
        "Pattern Recognition" => "D7",
        "Practical Usability" => "D8",
        "Eval Validation" => "D9",
        _ => "",
    }
}

pub(super) struct Gap {
    pub(super) key: &'static str,
    pub(super) label: &'static str,
    pub(super) score: i32,
    pub(super) max: i32,
    /// Points the scorer can still give, which may be fewer than `max - score`.
    pub(super) available: i32,
}

/// The dimensions of `r` that can still gain points, most points available
/// first. Built in dimension order and sorted stably, so ties keep that order.
pub(super) fn gaps(r: &Result) -> Vec<Gap> {
    let mut gaps: Vec<Gap> = Vec::new();
    for (key, label, max) in DIMENSION_ORDER {
        let Some(&score) = r.dimensions.get(*key) else {
            continue;
        };
        let available = attainable_max(key, *max) - score;
        if available > 0 {
            gaps.push(Gap {
                key,
                label,
                score,
                max: *max,
                available,
            });
        }
    }
    gaps.sort_by_key(|g| std::cmp::Reverse(g.available));
    gaps
}

/// Return a markdown prioritised action plan derived from a [`Result`] (Go
/// `Remediation`).
pub fn remediation(r: &Result) -> String {
    let mut sb = String::new();

    let _ = write!(sb, "# Remediation Plan \u{2014} {}\n\n", r.skill);
    let _ = write!(
        sb,
        "**Current Grade:** {} ({}/{})\n\n",
        r.grade, r.total, r.max_total
    );

    let gaps = gaps(r);

    if gaps.is_empty() {
        let _ = writeln!(
            sb,
            "All dimensions are at the highest score the auditor can give. Nothing to remediate."
        );
        push_unscored(&mut sb, r, &gaps);
        return sb;
    }

    let _ = write!(sb, "## Priority Actions\n\n");

    // Collect diagnostics keyed by D-code.
    let mut diags_by_dim: HashMap<&str, Vec<&Diagnostic>> = HashMap::new();
    for d in r.error_details.iter().chain(r.warning_details.iter()) {
        diags_by_dim
            .entry(d.dimension.as_str())
            .or_default()
            .push(d);
    }

    for g in &gaps {
        let available = g.available;
        let _ = write!(
            sb,
            "### {} ({}/{}) \u{2014} {} pt{} available\n\n",
            g.label,
            g.score,
            g.max,
            available,
            plural(available)
        );

        let dim_key = dim_label_to_code(g.label);
        if let Some(diags) = diags_by_dim.get(dim_key) {
            for d in diags {
                let prefix = if d.severity() == "error" {
                    "\u{1f534}"
                } else {
                    "\u{26a0}\u{fe0f}"
                };
                let _ = write!(sb, "{} {}\n\n", prefix, d.message);
            }
        }

        let _ = writeln!(
            sb,
            "- **What happened:** scored {} of {}, {} pt{} short{}.",
            g.score,
            g.max,
            available,
            plural(available),
            if g.score + available < g.max {
                format!(" of the {} the auditor can give", g.score + available)
            } else {
                String::new()
            }
        );
        if let Some(cause) = likely_cause(g.key) {
            let _ = writeln!(sb, "- **Likely cause:** {cause}");
        }
        if let Some(advice) = dimension_advice(g.key) {
            let _ = writeln!(sb, "- **Fix:** {advice}");
        }
        sb.push('\n');
    }

    push_unscored(&mut sb, r, &gaps);
    sb
}

/// List the diagnostics of dimensions with no points left to gain, which have no
/// section of their own in the plan.
fn push_unscored(sb: &mut String, r: &Result, gaps: &[Gap]) {
    let rest: Vec<&Diagnostic> = r
        .error_details
        .iter()
        .chain(r.warning_details.iter())
        .filter(|d| {
            !gaps
                .iter()
                .any(|g| dim_label_to_code(g.label) == d.dimension)
        })
        .collect();
    if rest.is_empty() {
        return;
    }
    if gaps.is_empty() {
        sb.push('\n');
    }
    let _ = write!(sb, "## Findings With No Points Available\n\n");
    for d in rest {
        let _ = writeln!(sb, "- **{}** {}", d.dimension, d.message);
    }
}

fn plural(n: i32) -> &'static str {
    if n == 1 {
        ""
    } else {
        "s"
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeMap;

    fn fixture() -> Result {
        Result {
            skill: "ci-cd/example/generator".to_string(),
            date: String::new(),
            auditor_version: None,
            total: 115,
            max_total: 140,
            grade: "B".to_string(),
            lines: 249,
            has_references: true,
            reference_count: 3,
            reference_section_compliant: false,
            dimensions: BTreeMap::from([
                ("knowledgeDelta".to_string(), 20),
                ("mindsetProcedures".to_string(), 11),
                ("antiPatternQuality".to_string(), 9),
                ("specificationCompliance".to_string(), 14),
                ("progressiveDisclosure".to_string(), 10),
                ("freedomCalibration".to_string(), 13),
                ("patternRecognition".to_string(), 10),
                ("practicalUsability".to_string(), 11),
                ("evalValidation".to_string(), 17),
            ]),
            errors: 1,
            warnings: 1,
            error_details: vec![Diagnostic {
                dimension: "D3".to_string(),
                message: "missing WHY".to_string(),
                severity: "error".to_string(),
            }],
            warning_details: vec![Diagnostic {
                dimension: "D5".to_string(),
                message: "no references".to_string(),
                severity: "warning".to_string(),
            }],
        }
    }

    #[test]
    fn every_scored_dimension_has_a_likely_cause_and_a_fix() {
        for (key, _, _) in DIMENSION_ORDER {
            assert!(likely_cause(key).is_some(), "no likely cause for {key}");
            assert!(dimension_advice(key).is_some(), "no fix for {key}");
        }
    }

    #[test]
    fn a_dimension_at_its_attainable_maximum_offers_no_points() {
        let mut r = fixture();
        r.dimensions.insert("antiPatternQuality".to_string(), 11);
        r.dimensions.insert("evalValidation".to_string(), 17);
        let out = remediation(&r);
        assert!(!out.contains("### Anti-Pattern Quality"));
        assert!(!out.contains("### Eval Validation"));
        assert!(
            out.ends_with("## Findings With No Points Available\n\n- **D3** missing WHY\n"),
            "{out}"
        );
    }

    #[test]
    fn a_skill_at_every_attainable_maximum_has_nothing_to_remediate() {
        let mut r = fixture();
        r.error_details.clear();
        r.warning_details.clear();
        for (key, _, max) in DIMENSION_ORDER {
            r.dimensions
                .insert(key.to_string(), attainable_max(key, *max));
        }
        assert!(remediation(&r).ends_with("Nothing to remediate.\n"));
    }

    #[test]
    fn each_gap_carries_what_happened_likely_cause_and_fix_in_order() {
        let out = remediation(&fixture());
        let section = out
            .split("### Anti-Pattern Quality")
            .nth(1)
            .and_then(|rest| rest.split("###").next())
            .expect("anti-pattern section");
        let what = section.find(
            "- **What happened:** scored 9 of 15, 2 pts short of the 11 the auditor can give.",
        );
        let cause = section.find("- **Likely cause:**");
        let fix = section.find("- **Fix:**");
        assert!(
            what.is_some() && cause.is_some() && fix.is_some(),
            "{section}"
        );
        assert!(what < cause && cause < fix);
    }

    #[test]
    fn diagnostics_stay_above_the_three_lines_unchanged() {
        let out = remediation(&fixture());
        assert!(out.contains("\u{1f534} missing WHY\n\n- **What happened:**"));
    }

    /// Pins the exact output so the gap/advice code can be shared with other
    /// renderers without changing what `remediation` prints. `{D}`, `{R}` and
    /// `{W}` stand for the em dash, red circle and warning sign, which the
    /// source writes as escapes.
    #[test]
    fn remediation_output_is_pinned() {
        let expected = r####"# Remediation Plan {D} ci-cd/example/generator

**Current Grade:** B (115/140)

## Priority Actions

### Progressive Disclosure (10/15) {D} 5 pts available

{W} no references

- **What happened:** scored 10 of 15, 5 pts short.
- **Likely cause:** Detail sits inline in `SKILL.md` instead of `references/`, or `SKILL.md` is long.
- **Fix:** Add a `references/` directory with focused deep-dive `.md` files. Keep `SKILL.md` under 150 lines to maximise the score.

### Mindset + Procedures (11/15) {D} 4 pts available

- **What happened:** scored 11 of 15, 4 pts short.
- **Likely cause:** There is no Mindset or Philosophy section, few numbered procedures, or the When to Use and When NOT to Use sections are missing.
- **Fix:** Add a `## Mindset` or `## Philosophy` section. Use numbered procedure lists. Add `## When to Use` and `## When NOT to Use` sections.

### Practical Usability (11/15) {D} 4 pts available

- **What happened:** scored 11 of 15, 4 pts short.
- **Likely cause:** There are few fenced code blocks, some lack a language tag, or no runnable command appears.
- **Fix:** Add more fenced code blocks (aim for >5 pairs). Include `./` or `bun run` commands. Use language-tagged fences (```bash, ```typescript).

### Anti-Pattern Quality (9/15) {D} 2 pts available

{R} missing WHY

- **What happened:** scored 9 of 15, 2 pts short of the 11 the auditor can give.
- **Likely cause:** Anti-patterns are missing, or they are stated without a WHY or a BAD/GOOD contrast.
- **Fix:** Add NEVER statements paired with `WHY:` explanations, more than 8 strong directives (NEVER, ALWAYS, MUST) in all. Include BAD/GOOD contrast examples. List at least 5 of the anti-patterns in `evals/instructions.json`.

### Freedom Calibration (13/15) {D} 2 pts available

- **What happened:** scored 13 of 15, 2 pts short.
- **Likely cause:** `SKILL.md` has too few directive markers (NEVER, ALWAYS, MUST) next to its permissive wording, so instruction specificity scores low.
- **Fix:** Balance prescriptive language (NEVER/ALWAYS) with permissive alternatives (consider, optionally, may).

### Specification Compliance (14/15) {D} 1 pt available

- **What happened:** scored 14 of 15, 1 pt short.
- **Likely cause:** The `description` is short or keyword-stuffed, or the skill names harness-specific paths, agents, or `../` links outside code blocks, or the References section is not the last section or has no links.
- **Fix:** Expand the `description` frontmatter to >200 characters. Ensure no harness-specific paths, agent references, or `../` escapes outside code blocks. End `SKILL.md` with a `## References` table: Topic, Reference (a link), When to Use.

"####
        .replace("{D}", "\u{2014}")
        .replace("{R}", "\u{1f534}")
        .replace("{W}", "\u{26a0}\u{fe0f}");
        assert_eq!(remediation(&fixture()), expected);
    }
}
