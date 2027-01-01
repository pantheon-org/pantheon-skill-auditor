//! The bundled skill tells people which commands to run. These tests fail when
//! a command, flag, file or grade it names no longer matches this binary, so
//! the skill cannot go stale without anyone noticing.

use regex::Regex;
use skill_auditor::scorer::{attainable_max, grade, score_with_date};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::process::Command;

const BIN: &str = env!("CARGO_BIN_EXE_pantheon-skill-auditor");

fn skill_dir() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../skills/skill-quality-auditor")
}

fn read(path: &Path) -> String {
    std::fs::read_to_string(path).unwrap_or_else(|e| panic!("{}: {e}", path.display()))
}

/// `SKILL.md`, `AGENTS.md` and every reference, as (path in the skill, text).
fn docs() -> Vec<(String, String)> {
    let root = skill_dir();
    let mut docs: Vec<_> = ["SKILL.md", "AGENTS.md"]
        .iter()
        .map(|f| (f.to_string(), read(&root.join(f))))
        .collect();
    for name in references() {
        let text = read(&root.join("references").join(&name));
        docs.push((format!("references/{name}"), text));
    }
    docs
}

fn references() -> Vec<String> {
    let mut names: Vec<_> = std::fs::read_dir(skill_dir().join("references"))
        .expect("references/")
        .map(|e| e.expect("entry").file_name().to_string_lossy().into_owned())
        .filter(|n| n.ends_with(".md"))
        .collect();
    names.sort();
    names
}

/// The help of a command, or `None` when the binary does not know it.
fn help(args: &[&str]) -> Option<String> {
    let out = Command::new(BIN)
        .args(args)
        .arg("--help")
        .output()
        .expect("run auditor");
    out.status
        .success()
        .then(|| String::from_utf8_lossy(&out.stdout).into_owned())
}

/// Whether `help` lists `name` under its `Commands:` heading.
fn lists_command(help: &str, name: &str) -> bool {
    help.lines()
        .skip_while(|l| !l.starts_with("Commands:"))
        .skip(1)
        .take_while(|l| !l.is_empty())
        .any(|l| l.split_whitespace().next() == Some(name))
}

/// Problems with one documented command line, given the text after the binary.
fn command_problems(rest: &str, helps: &mut BTreeMap<String, Option<String>>) -> Vec<String> {
    let mut help_of = |args: &[&str]| {
        helps
            .entry(args.join(" "))
            .or_insert_with(|| help(args))
            .clone()
    };
    let words: Vec<&str> = rest
        .split(|c: char| c.is_whitespace() || "[]".contains(c))
        .filter(|w| !w.is_empty())
        .collect();
    let Some(&command) = words.first().filter(|w| !w.starts_with('-')) else {
        return Vec::new();
    };
    let top = help_of(&[]).expect("top-level help");
    if !lists_command(&top, command) {
        return vec![format!("unknown command `{command}`")];
    }
    let mut text = help_of(&[command]).expect("help of a listed command");
    let mut problems = Vec::new();
    if text.lines().any(|l| l.starts_with("Commands:")) {
        if let Some(&sub) = words.get(1).filter(|w| !w.starts_with(['-', '<'])) {
            if lists_command(&text, sub) {
                text = help_of(&[command, sub]).expect("help of a listed subcommand");
            } else {
                problems.push(format!("unknown command `{command} {sub}`"));
            }
        }
    }
    let flag = Regex::new(r"^--[a-z][a-z-]*").expect("valid regex");
    for word in &words {
        if let Some(found) = flag.find(word) {
            let known = text.split(|c: char| !(c.is_ascii_alphanumeric() || c == '-'));
            if !known.into_iter().any(|t| t == found.as_str()) {
                problems.push(format!("`{command}` has no flag `{}`", found.as_str()));
            }
        }
    }
    problems
}

/// Each command line in `text`, as the part after the binary's name.
fn commands(text: &str) -> Vec<String> {
    let joined = text.replace("\\\n", " ");
    let call = Regex::new(
        r"(?m)(?:^[ \t]*(?:- )?(?:script: )?|`|\$\()pantheon-skill-auditor[ \t]+([^`\n|>;)#&]*)",
    )
    .expect("valid regex");
    call.captures_iter(&joined)
        .map(|c| c[1].to_string())
        .collect()
}

#[test]
fn documented_commands_and_flags_exist() {
    let mut helps = BTreeMap::new();
    let mut seen = 0;
    let mut problems = Vec::new();
    for (file, text) in docs() {
        for rest in commands(&text) {
            seen += 1;
            for problem in command_problems(&rest, &mut helps) {
                problems.push(format!("{file}: {problem}"));
            }
        }
    }
    assert!(
        seen > 30,
        "found only {seen} commands; is the pattern right?"
    );
    assert!(problems.is_empty(), "{}", problems.join("\n"));
}

#[test]
fn the_command_check_catches_mistakes() {
    let mut helps = BTreeMap::new();
    let mut problems = |line: &str| command_problems(&commands(line)[0], &mut helps);
    assert!(problems("pantheon-skill-auditor evaluate x --json --store").is_empty());
    assert!(problems("pantheon-skill-auditor validate security x").is_empty());
    assert!(!problems("pantheon-skill-auditor trend x").is_empty());
    assert!(!problems("pantheon-skill-auditor validate nothing x").is_empty());
    assert!(!problems("pantheon-skill-auditor evaluate x --jsonn").is_empty());
}

#[test]
fn retired_names_are_gone() {
    // The old binary name on its own, and the build script of the old repository.
    let old = Regex::new(
        r"(?m)(?:^|[^\w/-])skill-auditor (?:evaluate|batch|duplication)|build:skill-auditor",
    )
    .expect("valid regex");
    let found: Vec<_> = docs()
        .iter()
        .filter(|(_, text)| old.is_match(text))
        .map(|(file, _)| file.clone())
        .collect();
    assert!(found.is_empty(), "retired command in {found:?}");
}

#[test]
fn skill_md_links_every_reference_and_no_missing_one() {
    let hub = read(&skill_dir().join("SKILL.md"));
    let link = Regex::new(r"\(references/([a-z0-9-]+\.md)\)").expect("valid regex");
    let mut linked: Vec<_> = link.captures_iter(&hub).map(|c| c[1].to_string()).collect();
    linked.sort();
    linked.dedup();
    assert_eq!(linked, references());
}

#[test]
fn see_also_lists_name_existing_references() {
    let known = references();
    let entry = Regex::new(r"(?m)^- `([a-z0-9-]+\.md)`").expect("valid regex");
    for (file, text) in docs() {
        let Some((_, list)) = text.rsplit_once("## See Also") else {
            continue;
        };
        for c in entry.captures_iter(list) {
            assert!(known.contains(&c[1].to_string()), "{file} names {}", &c[1]);
        }
    }
}

#[test]
fn documented_grades_match_the_scorer() {
    let score = Regex::new(r"(\d{1,3})/140\*{0,2} \(([A-F]\+?)\)").expect("valid regex");
    let mut texts = docs();
    for entry in std::fs::read_dir(skill_dir().join("evals")).expect("evals/") {
        let task = entry.expect("entry").path().join("task.md");
        if task.is_file() {
            texts.push((task.display().to_string(), read(&task)));
        }
    }
    let mut seen = 0;
    for (file, text) in texts {
        for c in score.captures_iter(&text) {
            seen += 1;
            let total: i32 = c[1].parse().expect("number");
            assert_eq!(grade(total), c[2], "{file}: {}", &c[0]);
        }
    }
    assert!(seen > 3, "found only {seen} graded scores");
}

/// The `(weight, real maximum)` the rubric states for each dimension, D1 first.
fn documented_maximums() -> Vec<(i32, i32)> {
    let rubric = read(&skill_dir().join("references/framework-scoring-rubric.md"));
    let row = Regex::new(r"(?m)^\| D[1-9] [^|]+\| (\d+) \| (\d+) \|$").expect("valid regex");
    row.captures_iter(&rubric)
        .map(|c| (c[1].parse().expect("weight"), c[2].parse().expect("max")))
        .collect()
}

#[test]
fn the_rubric_states_each_real_maximum() {
    let rows = documented_maximums();
    assert_eq!(rows.len(), 9);
    for (i, key) in [(2, "antiPatternQuality"), (8, "evalValidation")] {
        let (weight, max) = rows[i];
        assert_eq!(max, attainable_max(key, weight), "{key}");
    }
    assert_eq!(rows.iter().map(|r| r.0).sum::<i32>(), 140);
}

#[test]
fn documented_targets_for_an_a_are_reachable() {
    let maximums = documented_maximums();
    let standards = read(&skill_dir().join("references/framework-quality-standards.md"));
    let target = Regex::new(r"(?m)^### D([1-9]): .+ \((?:≥|>=)?(\d+)/\d+\)$").expect("valid regex");
    let mut seen = 0;
    let mut sum = 0;
    for c in target.captures_iter(&standards) {
        let dimension: usize = c[1].parse().expect("dimension");
        let points: i32 = c[2].parse().expect("points");
        assert!(points <= maximums[dimension - 1].1, "{}", &c[0]);
        seen += 1;
        sum += points;
    }
    assert_eq!(seen, 9);
    assert!(standards.contains(&format!("add up to {sum}")), "sum {sum}");
    assert!(maximums.iter().map(|r| r.1).sum::<i32>() >= 126);
}

#[test]
fn the_skill_follows_the_rules_it_documents() {
    let result = score_with_date(&skill_dir().join("SKILL.md"), "2026-07-22").expect("score");
    assert!(result.reference_section_compliant);
    let repo_root_dir = Regex::new(r"\.(context|agents)/").expect("valid regex");
    for (file, text) in docs() {
        assert!(!repo_root_dir.is_match(&text), "{file} loses a D4 point");
    }
}
