//! Runs the built binary for what only the dispatch answers.

use std::process::Command;

const FRONT_DOOR: &str = env!("CARGO_BIN_EXE_tfstackplan");

/// An unknown subcommand gets Go's message, usage line and exit code 2.
#[test]
fn unknown_subcommand_is_a_usage_error() {
    let out = Command::new(FRONT_DOOR)
        .args(["bogus", "--x", "y"])
        .env_clear()
        .output()
        .unwrap();
    assert_eq!(out.status.code(), Some(2));
    assert_eq!(String::from_utf8(out.stdout).unwrap(), "");
    assert_eq!(
        String::from_utf8(out.stderr).unwrap(),
        "tfstackplan: unknown subcommand \"bogus\"\n\
         usage: tfstackplan [render|serve|ui|run|state|claims|admin|catalog|whoami|uniqueness] [flags]\n"
    );
}
