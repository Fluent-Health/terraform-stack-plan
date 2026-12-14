use super::*;

fn args(a: &[&str]) -> Vec<OsString> {
    a.iter().map(OsString::from).collect()
}

#[test]
fn subcommand_matches_go_dispatch() {
    assert_eq!(subcommand(&args(&[])), "render");
    assert_eq!(subcommand(&args(&["-version"])), "render");
    assert_eq!(subcommand(&args(&["--plans-dir", "x"])), "render");
    assert_eq!(subcommand(&args(&["render", "--help"])), "render");
    assert_eq!(subcommand(&args(&["serve"])), "serve");
    assert_eq!(subcommand(&args(&["bogus"])), "bogus");
}

#[test]
fn every_subcommand_has_a_handler() {
    let find = |a: &[&str]| handler(&subcommand(&args(a)), &args(a)).map(|(_, skip)| skip);
    assert_eq!(find(&["state", "list"]), Some(1));
    assert_eq!(find(&["whoami"]), Some(1));
    assert_eq!(find(&["run", "wrap", "--", "true"]), Some(1));
    assert_eq!(find(&["run", "claims", "list"]), Some(1));
    assert_eq!(find(&["run", "status", "x"]), Some(1));
    assert_eq!(find(&["run", "plan"]), Some(1));
    assert_eq!(find(&["run", "bogus"]), Some(1));
    assert_eq!(find(&["run"]), Some(1));
    assert_eq!(find(&["render"]), Some(1));
    assert_eq!(find(&["serve"]), Some(1));
    assert_eq!(find(&["ui"]), Some(1));
    assert_eq!(find(&["executor"]), None);
    assert_eq!(find(&["--plans-dir", "x"]), Some(0));
    assert_eq!(find(&[]), Some(0));
}
