use super::*;

#[test]
fn a_config_that_does_not_load_is_an_error_not_no_server() {
    let dir = tempfile::tempdir().unwrap();
    // No config anywhere up the tree from a fresh temp dir: no server, no error.
    assert_eq!(discovered_base(dir.path(), "dev"), Ok(String::new()));

    let cfg = dir.path().join(tfstackplan_cli::config::DEFAULT_FILENAME);
    std::fs::write(&cfg, "server {\n  url = \"https://serve.example\"\n}\n").unwrap();
    assert_eq!(
        discovered_base(dir.path(), "dev"),
        Ok("https://serve.example".to_string())
    );

    std::fs::write(&cfg, "server {\n  url = \n").unwrap();
    let (path, _) = discovered_base(dir.path(), "dev").unwrap_err();
    assert_eq!(path, cfg.to_string_lossy());
}

#[test]
fn an_unbuildable_client_never_satisfies_the_gate() {
    let c = Client::unbuildable("/repo/.tfstackplan.hcl", "load failed".to_string());
    assert!(c.enabled());
    let verdict = c.gate_check(&tfstackplan_cli::run::GateKey::default());
    assert_ne!(verdict.kind, tfstackplan_cli::run::VerdictKind::Satisfied);
}
