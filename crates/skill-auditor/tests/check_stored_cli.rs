//! End to end: the `check-stored` exit codes and output, on a throwaway repo.
//! Exit 0 = every stored audit is current, 1 = stale or missing, 2 = error.

use std::path::Path;
use std::process::{Command, Output};
use tempfile::tempdir;

const BIN: &str = env!("CARGO_BIN_EXE_pantheon-skill-auditor");

const SKILL: &str = "---\nname: demo\ndescription: A demo skill used by the check-stored tests. Use when testing.\n---\n\n# Demo\n\nShort body.\n";

fn run(root: &Path, args: &[&str]) -> Output {
    Command::new(BIN)
        .args(args)
        .arg("--repo-root")
        .arg(root)
        .output()
        .expect("run auditor")
}

fn code(o: &Output) -> i32 {
    o.status.code().expect("exit code")
}

fn stdout(o: &Output) -> String {
    String::from_utf8_lossy(&o.stdout).into_owned()
}

fn repo_with_skill(body: &str) -> tempfile::TempDir {
    let root = tempdir().unwrap();
    std::fs::create_dir_all(root.path().join(".git")).unwrap();
    let dir = root.path().join("skills/group/demo");
    std::fs::create_dir_all(&dir).unwrap();
    std::fs::write(dir.join("SKILL.md"), body).unwrap();
    root
}

#[test]
fn missing_audit_exits_1_and_names_the_skill() {
    let root = repo_with_skill(SKILL);
    let out = run(root.path(), &["check-stored", "group/demo"]);
    assert_eq!(code(&out), 1);
    assert!(
        stdout(&out).contains("STALE group/demo: no stored audit"),
        "{}",
        stdout(&out)
    );
}

#[test]
fn freshly_stored_audit_exits_0_and_prints_nothing() {
    let root = repo_with_skill(SKILL);
    assert_eq!(
        code(&run(root.path(), &["batch", "group/demo", "--store"])),
        0
    );
    let out = run(root.path(), &["check-stored", "group/demo"]);
    assert_eq!(code(&out), 0, "{}", stdout(&out));
    assert_eq!(stdout(&out), "");
}

#[test]
fn changing_the_skill_after_storing_makes_the_audit_stale() {
    let root = repo_with_skill(SKILL);
    assert_eq!(
        code(&run(root.path(), &["batch", "group/demo", "--store"])),
        0
    );
    let richer = format!(
        "{SKILL}\n## When to Use\n\n- one\n- two\n- three\n\n## When Not to Use\n\n- a\n- b\n- c\n\n## Philosophy\n\n- x\n- y\n- z\n\n```bash\n./run.sh\n```\n\n```bash\n./run.sh two\n```\n\n```bash\n./run.sh three\n```\n\n```bash\n./run.sh four\n```\n\n```bash\n./run.sh five\n```\n\n```bash\n./run.sh six\n```\n"
    );
    std::fs::write(root.path().join("skills/group/demo/SKILL.md"), richer).unwrap();
    let out = run(root.path(), &["check-stored", "group/demo"]);
    assert_eq!(code(&out), 1);
    let text = stdout(&out);
    assert!(text.starts_with("STALE group/demo: "), "{text}");
    assert!(
        text.contains("grade changed")
            || text.contains("score changed")
            || text.contains("dimension changed"),
        "{text}"
    );
}

#[test]
fn unknown_skill_is_an_error_not_stale() {
    let root = repo_with_skill(SKILL);
    let out = run(root.path(), &["check-stored", "group/does-not-exist"]);
    assert_eq!(code(&out), 2);
}

#[test]
fn malformed_stored_audit_is_an_error_not_stale() {
    let root = repo_with_skill(SKILL);
    let dir = root.path().join("skills/group/demo/.audits/2026-10-02");
    std::fs::create_dir_all(&dir).unwrap();
    std::fs::write(dir.join("audit.json"), "{ not json").unwrap();
    let out = run(root.path(), &["check-stored", "group/demo"]);
    assert_eq!(code(&out), 2);
    assert!(String::from_utf8_lossy(&out.stderr).contains("audit.json"));
}

#[test]
fn an_error_wins_over_a_stale_result_in_the_same_run() {
    let root = repo_with_skill(SKILL);
    let out = run(
        root.path(),
        &["check-stored", "group/demo", "group/does-not-exist"],
    );
    assert_eq!(code(&out), 2);
    assert!(
        stdout(&out).contains("STALE group/demo: no stored audit"),
        "{}",
        stdout(&out)
    );
}

#[test]
fn json_output_has_the_contracted_fields() {
    let root = repo_with_skill(SKILL);
    let out = run(root.path(), &["check-stored", "group/demo", "--json"]);
    assert_eq!(code(&out), 1);
    let v: serde_json::Value = serde_json::from_str(&stdout(&out)).expect("json");
    let first = &v.as_array().expect("array")[0];
    for key in [
        "skill",
        "reason",
        "storedGrade",
        "currentGrade",
        "storedTotal",
        "currentTotal",
        "storedAuditorVersion",
        "currentAuditorVersion",
    ] {
        assert!(first.get(key).is_some(), "missing {key} in {first}");
    }
    assert_eq!(first["skill"], "group/demo");
    assert!(first["storedTotal"].is_null());
}

#[test]
fn json_is_an_empty_array_when_everything_is_current() {
    let root = repo_with_skill(SKILL);
    assert_eq!(
        code(&run(root.path(), &["batch", "group/demo", "--store"])),
        0
    );
    let out = run(root.path(), &["check-stored", "group/demo", "--json"]);
    assert_eq!(code(&out), 0);
    assert_eq!(stdout(&out).trim(), "[]");
}

/// Store an audit, then rewrite it as another version with another total.
fn store_as_version(root: &Path, version: Option<&str>) {
    assert_eq!(code(&run(root, &["batch", "group/demo", "--store"])), 0);
    let dated = std::fs::read_dir(root.join("skills/group/demo/.audits"))
        .unwrap()
        .flatten()
        .next()
        .expect("a dated folder")
        .path()
        .join("audit.json");
    let mut audit: serde_json::Value =
        serde_json::from_slice(&std::fs::read(&dated).unwrap()).unwrap();
    assert_eq!(audit["auditorVersion"], env!("CARGO_PKG_VERSION"));
    let fields = audit.as_object_mut().unwrap();
    match version {
        Some(v) => fields.insert("auditorVersion".into(), v.into()),
        None => fields.remove("auditorVersion"),
    };
    fields.insert("total".into(), 1.into());
    std::fs::write(&dated, audit.to_string()).unwrap();
}

#[test]
fn a_stale_audit_from_another_version_names_both() {
    let root = repo_with_skill(SKILL);
    store_as_version(root.path(), Some("0.0.1"));
    let out = run(root.path(), &["check-stored", "group/demo"]);
    assert_eq!(code(&out), 1);
    let want = format!(
        "; stored by auditor 0.0.1, now {}",
        env!("CARGO_PKG_VERSION")
    );
    assert!(stdout(&out).trim_end().ends_with(&want), "{}", stdout(&out));

    let out = run(root.path(), &["check-stored", "group/demo", "--json"]);
    let v: serde_json::Value = serde_json::from_str(&stdout(&out)).expect("json");
    assert_eq!(v[0]["storedAuditorVersion"], "0.0.1");
    assert_eq!(v[0]["currentAuditorVersion"], env!("CARGO_PKG_VERSION"));
}

#[test]
fn a_stored_audit_without_a_version_is_still_compared() {
    let root = repo_with_skill(SKILL);
    store_as_version(root.path(), None);
    let out = run(root.path(), &["check-stored", "group/demo"]);
    assert_eq!(code(&out), 1);
    assert!(
        stdout(&out).contains("stored by auditor version unknown"),
        "{}",
        stdout(&out)
    );
}
