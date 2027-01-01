//! Prune old audit snapshots under each skill's `.audits/` directory.
//!
//! Ports `prune-audits.sh`, reconciled to the Rust reporter's on-disk layout.
//! The shell assumed `.context/audits/skill-audit/<date>/` with a `latest`
//! symlink; the Rust reporter (see `reporter::store`) now writes
//! `<skill folder>/.audits/<date>/`, next to the skill it audited.
//! This walks any depth and, for every directory that directly contains
//! date-named snapshot subdirectories, keeps the `keep` most recent and removes
//! the rest. ISO `YYYY-MM-DD` names sort lexicographically in date order, so
//! "most recent" is a reverse name sort.

use std::path::{Path, PathBuf};

/// Default number of snapshots to retain per skill (matches the shell).
pub const DEFAULT_KEEP: usize = 5;

/// A directory of dated snapshots and the prune decision for it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PrunePlan {
    /// The directory holding the dated snapshots (e.g. `skills/d/s/.audits`).
    pub dir: PathBuf,
    /// Snapshot dates retained, most recent first.
    pub kept: Vec<String>,
    /// Snapshot dates marked for removal, most recent first.
    pub removed: Vec<String>,
}

/// True when `s` is an ISO `YYYY-MM-DD` date name.
pub(crate) fn is_date_name(s: &str) -> bool {
    let b = s.as_bytes();
    b.len() == 10
        && b[4] == b'-'
        && b[7] == b'-'
        && b[..4].iter().all(u8::is_ascii_digit)
        && b[5..7].iter().all(u8::is_ascii_digit)
        && b[8..].iter().all(u8::is_ascii_digit)
}

/// Immediate subdirectory names of `dir` (empty when unreadable).
pub(crate) fn subdirs(dir: &Path) -> Vec<(String, PathBuf)> {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return Vec::new();
    };
    let mut out: Vec<(String, PathBuf)> = entries
        .flatten()
        .filter(|e| e.file_type().map(|t| t.is_dir()).unwrap_or(false))
        .map(|e| (e.file_name().to_string_lossy().into_owned(), e.path()))
        .collect();
    out.sort();
    out
}

/// Compute the prune plans under `audits_root` without deleting anything.
///
/// A directory that directly contains one or more date-named subdirectories is
/// a snapshot holder: its dated children are sorted most-recent-first, the
/// first `keep` retained and the remainder marked for removal. Non-date
/// subdirectories are recursed into (so nested `domain/skill/<date>` layouts are
/// found); date subdirectories are treated as leaf snapshots.
///
/// Callers that point this at a directory containing non-audit content (e.g.
/// the whole `skills/` tree) should use [`plan_under_skills_root`] instead —
/// this function has no notion of what an audit directory is and will happily
/// group and prune any date-named subdirectories it finds, audit or not.
pub fn plan(audits_root: &Path, keep: usize) -> Vec<PrunePlan> {
    let mut plans = Vec::new();
    walk(audits_root, keep, &mut plans);
    plans
}

/// Compute prune plans across a `skills/` tree (or similar) that contains more
/// than just audits. Only directories literally named `.audits` are treated as
/// snapshot roots; everything else under `skills_root` — skill content,
/// `references/`, `evals/`, test fixtures, anything else that might coincidentally
/// use a date-named directory — is walked past without being touched.
pub fn plan_under_skills_root(skills_root: &Path, keep: usize) -> Vec<PrunePlan> {
    let mut plans = Vec::new();
    find_audit_dirs(skills_root, keep, &mut plans);
    plans
}

fn find_audit_dirs(dir: &Path, keep: usize, plans: &mut Vec<PrunePlan>) {
    for (name, path) in subdirs(dir) {
        if name == ".audits" {
            walk(&path, keep, plans);
        } else {
            find_audit_dirs(&path, keep, plans);
        }
    }
}

/// Compute prune plans for every skill in the repository: the whole `skills/`
/// tree as [`plan_under_skills_root`] does it, then the `.audits/` beside each
/// `SKILL.md` elsewhere. The rest of a repository can hold an unrelated
/// `.audits/`, so there only a folder next to a `SKILL.md` counts.
pub fn plan_repo(repo_root: &Path, keep: usize) -> Vec<PrunePlan> {
    let skills = repo_root.join("skills");
    let mut plans = plan_under_skills_root(&skills, keep);
    // `skills/` can be a link to, say, `.agents/skills/`. The walk below follows
    // no link, so leave out the real folder or its audits are pruned twice.
    let real_skills = match (skills.canonicalize(), repo_root.canonicalize()) {
        (Ok(real), Ok(root)) => real.strip_prefix(root).ok().map(|rel| repo_root.join(rel)),
        _ => None,
    };
    find_skill_audits(
        repo_root,
        real_skills.as_deref().unwrap_or(&skills),
        keep,
        &mut plans,
    );
    plans
}

/// Other checkouts inside this one (worktrees, submodules) and installed
/// packages are not this repository's to prune.
fn find_skill_audits(dir: &Path, done: &Path, keep: usize, plans: &mut Vec<PrunePlan>) {
    if dir == done {
        return;
    }
    let is_skill = dir.join("SKILL.md").is_file();
    for (name, path) in subdirs(dir) {
        match name.as_str() {
            ".audits" if is_skill => walk(&path, keep, plans),
            ".audits" | ".git" | "node_modules" => {}
            _ if path.join(".git").exists() => {}
            _ => find_skill_audits(&path, done, keep, plans),
        }
    }
}

fn walk(dir: &Path, keep: usize, plans: &mut Vec<PrunePlan>) {
    let children = subdirs(dir);
    let mut dates: Vec<String> = Vec::new();
    for (name, path) in &children {
        if is_date_name(name) {
            dates.push(name.clone());
        } else {
            walk(path, keep, plans);
        }
    }
    if dates.is_empty() {
        return;
    }
    dates.sort_by(|a, b| b.cmp(a)); // most recent first
    let (kept, removed) = if dates.len() > keep {
        let removed = dates.split_off(keep);
        (dates, removed)
    } else {
        (dates, Vec::new())
    };
    plans.push(PrunePlan {
        dir: dir.to_path_buf(),
        kept,
        removed,
    });
}

/// Execute the prune under `audits_root`. When `dry_run` is true the plans are
/// computed but nothing is deleted. Returns the plans (including those with an
/// empty `removed` list, so callers can report what was kept).
///
/// Same audits-only caveat as [`plan`]: prefer [`prune_under_skills_root`] when
/// `audits_root` may contain non-audit content.
pub fn prune(audits_root: &Path, keep: usize, dry_run: bool) -> std::io::Result<Vec<PrunePlan>> {
    apply(plan(audits_root, keep), dry_run)
}

/// Execute the prune across a `skills/` tree, touching only `.audits/`
/// directories. See [`plan_under_skills_root`].
pub fn prune_under_skills_root(
    skills_root: &Path,
    keep: usize,
    dry_run: bool,
) -> std::io::Result<Vec<PrunePlan>> {
    apply(plan_under_skills_root(skills_root, keep), dry_run)
}

/// Execute the prune across a repository. See [`plan_repo`].
pub fn prune_repo(repo_root: &Path, keep: usize, dry_run: bool) -> std::io::Result<Vec<PrunePlan>> {
    apply(plan_repo(repo_root, keep), dry_run)
}

/// Delete each plan's `removed` snapshots unless `dry_run` is set. Returns the
/// plans unchanged so callers can report what was kept/removed either way.
fn apply(plans: Vec<PrunePlan>, dry_run: bool) -> std::io::Result<Vec<PrunePlan>> {
    if !dry_run {
        for p in &plans {
            for date in &p.removed {
                std::fs::remove_dir_all(p.dir.join(date))?;
            }
        }
    }
    Ok(plans)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use tempfile::tempdir;

    fn mk_snapshot(root: &Path, skill: &str, date: &str) {
        let dir = root.join(skill).join(date);
        fs::create_dir_all(&dir).unwrap();
        fs::write(dir.join("audit.json"), "{}").unwrap();
    }

    #[test]
    fn is_date_name_matches_iso_only() {
        assert!(is_date_name("2026-07-22"));
        assert!(!is_date_name("2026-7-22"));
        assert!(!is_date_name("latest"));
        assert!(!is_date_name("2026-07-22x"));
    }

    #[test]
    fn keeps_most_recent_n() {
        let tmp = tempdir().unwrap();
        let root = tmp.path();
        for d in ["2026-01-01", "2026-02-01", "2026-03-01", "2026-04-01"] {
            mk_snapshot(root, "domain/skill", d);
        }
        let plans = plan(root, 2);
        assert_eq!(plans.len(), 1);
        assert_eq!(plans[0].kept, vec!["2026-04-01", "2026-03-01"]);
        assert_eq!(plans[0].removed, vec!["2026-02-01", "2026-01-01"]);
    }

    #[test]
    fn nothing_removed_when_under_limit() {
        let tmp = tempdir().unwrap();
        mk_snapshot(tmp.path(), "domain/skill", "2026-01-01");
        let plans = plan(tmp.path(), 5);
        assert_eq!(plans.len(), 1);
        assert!(plans[0].removed.is_empty());
        assert_eq!(plans[0].kept, vec!["2026-01-01"]);
    }

    #[test]
    fn prunes_multiple_skills_independently() {
        let tmp = tempdir().unwrap();
        let root = tmp.path();
        for d in ["2026-01-01", "2026-02-01", "2026-03-01"] {
            mk_snapshot(root, "a/one", d);
        }
        mk_snapshot(root, "b/two", "2026-01-01");
        let plans = plan(root, 1);
        let by_dir: std::collections::HashMap<_, _> =
            plans.iter().map(|p| (p.dir.clone(), p)).collect();
        assert_eq!(by_dir[&root.join("a/one")].removed.len(), 2);
        assert_eq!(by_dir[&root.join("b/two")].removed.len(), 0);
    }

    #[test]
    fn dry_run_removes_nothing() {
        let tmp = tempdir().unwrap();
        let root = tmp.path();
        for d in ["2026-01-01", "2026-02-01", "2026-03-01"] {
            mk_snapshot(root, "domain/skill", d);
        }
        prune(root, 1, true).unwrap();
        assert!(root.join("domain/skill/2026-01-01").exists());
    }

    #[test]
    fn prune_removes_old_snapshots() {
        let tmp = tempdir().unwrap();
        let root = tmp.path();
        for d in ["2026-01-01", "2026-02-01", "2026-03-01"] {
            mk_snapshot(root, "domain/skill", d);
        }
        prune(root, 1, false).unwrap();
        assert!(!root.join("domain/skill/2026-01-01").exists());
        assert!(!root.join("domain/skill/2026-02-01").exists());
        assert!(root.join("domain/skill/2026-03-01").exists());
    }

    #[test]
    fn plan_under_skills_root_ignores_dates_outside_dot_audits() {
        let tmp = tempdir().unwrap();
        let root = tmp.path();
        // A real audit history, nested under a skill's .audits/.
        for d in ["2026-01-01", "2026-02-01", "2026-03-01"] {
            mk_snapshot(root, "domain/skill/.audits", d);
        }
        // A date-named directory that is NOT an audit snapshot — e.g. a test
        // fixture or versioned asset living directly under the skill.
        fs::create_dir_all(root.join("domain/skill/fixtures/2026-01-01")).unwrap();

        let plans = plan_under_skills_root(root, 1);
        assert_eq!(plans.len(), 1);
        assert_eq!(plans[0].dir, root.join("domain/skill/.audits"));
        assert_eq!(plans[0].removed.len(), 2);
        // The look-alike fixture directory is never considered, so it survives
        // even a real (non-dry-run) prune.
        prune_under_skills_root(root, 1, false).unwrap();
        assert!(root.join("domain/skill/fixtures/2026-01-01").exists());
    }

    const DATES: [&str; 2] = ["2026-01-01", "2026-02-01"];

    /// A skill at `dir` with two snapshots.
    fn mk_skill(root: &Path, dir: &str) {
        for d in DATES {
            mk_snapshot(root, &format!("{dir}/.audits"), d);
        }
        fs::write(root.join(dir).join("SKILL.md"), "").unwrap();
    }

    fn planned(root: &Path) -> Vec<PathBuf> {
        plan_repo(root, 1)
            .into_iter()
            .map(|p| p.dir.strip_prefix(root).unwrap().to_path_buf())
            .collect()
    }

    #[test]
    fn plan_repo_finds_skills_wherever_they_are() {
        let tmp = tempdir().unwrap();
        for dir in ["skills/a/one", ".agents/skills/two", "three", "."] {
            mk_skill(tmp.path(), dir);
        }
        let want = [
            "skills/a/one/.audits",
            ".agents/skills/two/.audits",
            ".audits",
            "three/.audits",
        ];
        let mut got = planned(tmp.path());
        got.sort();
        let mut want: Vec<PathBuf> = want.iter().map(PathBuf::from).collect();
        want.sort();
        assert_eq!(got, want);
    }

    #[test]
    fn plan_repo_leaves_what_is_not_a_skill_of_this_repository() {
        let tmp = tempdir().unwrap();
        let root = tmp.path();
        for d in DATES {
            mk_snapshot(root, "finance/.audits", d); // no SKILL.md beside it
        }
        mk_skill(root, "node_modules/pkg/skill");
        mk_skill(root, ".claude/worktrees/w/skills/one");
        fs::write(root.join(".claude/worktrees/w/.git"), "gitdir: x").unwrap();
        assert!(planned(root).is_empty(), "{:?}", planned(root));
    }

    #[cfg(unix)]
    #[test]
    fn a_linked_skills_folder_is_pruned_once() {
        let tmp = tempdir().unwrap();
        let root = tmp.path();
        mk_skill(root, ".agents/skills/one");
        std::os::unix::fs::symlink(".agents/skills", root.join("skills")).unwrap();
        assert_eq!(prune_repo(root, 1, false).unwrap().len(), 1);
        let audits = root.join(".agents/skills/one/.audits");
        assert!(!audits.join(DATES[0]).exists());
        assert!(audits.join(DATES[1]).exists());
    }

    #[test]
    fn plan_under_skills_root_handles_nested_legacy_subdirs() {
        let tmp = tempdir().unwrap();
        let root = tmp.path();
        for d in ["2026-01-01", "2026-02-01", "2026-03-01"] {
            mk_snapshot(root, "domain/skill/.audits/legacy/sub-skill", d);
        }
        let plans = plan_under_skills_root(root, 1);
        assert_eq!(plans.len(), 1);
        assert_eq!(
            plans[0].dir,
            root.join("domain/skill/.audits/legacy/sub-skill")
        );
        assert_eq!(plans[0].removed.len(), 2);
    }
}
