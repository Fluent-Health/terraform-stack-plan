//! `tfstackplan`: the first argument picks the subcommand, as Go's dispatch did. See
//! `rust/README.md`.

#![forbid(unsafe_code)]

use std::ffi::OsString;
use std::process::ExitCode;

mod faces;
mod fsx;
mod proc;
mod server;

mod gofs;
mod render;
mod run;

/// A ported subcommand: gets the arguments after the subcommand name.
type Handler = fn(&[OsString]) -> ExitCode;

/// Go reads arguments as strings; the faces do too, with a non-UTF-8 byte as U+FFFD.
/// (`render` takes the raw arguments: its paths may not be UTF-8.)
fn strings(args: &[OsString]) -> Vec<String> {
    args.iter()
        .map(|a| a.to_string_lossy().into_owned())
        .collect()
}

/// Every subcommand.
const SUBCOMMANDS: &[(&str, Handler)] = &[
    ("render", render::run),
    ("state", |a| faces::state::run(&strings(a))),
    ("claims", |a| faces::claims::run(&strings(a))),
    ("catalog", |a| faces::catalog::run(&strings(a))),
    ("uniqueness", |a| faces::uniqueness::run(&strings(a))),
    ("whoami", |a| faces::whoami::run(&strings(a))),
    ("admin", |a| faces::admin::run(&strings(a))),
    ("run", run_verb),
    ("serve", serve),
    ("ui", ui),
];

/// `run` and every verb under it (`run::run` answers an unknown verb as Go does).
fn run_verb(args: &[OsString]) -> ExitCode {
    run::run(&strings(args))
}

/// `tfstackplan serve` in Rust (`tfstackplan-server`).
fn serve(args: &[OsString]) -> ExitCode {
    block_on("serve", tfstackplan_server::serve::run(strings(args)))
}

/// `tfstackplan ui` in Rust (`tfstackplan-ui`).
fn ui(args: &[OsString]) -> ExitCode {
    block_on("ui", tfstackplan_ui::run(strings(args)))
}

/// Runs a subcommand's future on a multi-threaded runtime.
fn block_on(name: &str, fut: impl Future<Output = ExitCode>) -> ExitCode {
    match tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .build()
    {
        Ok(rt) => rt.block_on(fut),
        Err(e) => {
            eprintln!("tfstackplan {name}: start runtime: {e}");
            ExitCode::FAILURE
        }
    }
}

/// The usage line printed for an unknown subcommand.
const USAGE: &str =
    "usage: tfstackplan [render|serve|ui|run|state|claims|admin|catalog|whoami|uniqueness] [flags]";

/// Runs the subcommand the arguments name. The `tfstackplan` binary is only this call.
pub fn main() -> ExitCode {
    let args: Vec<OsString> = std::env::args_os().skip(1).collect();
    let name = subcommand(&args);
    let Some((handler, skip)) = handler(&name, &args) else {
        eprintln!(
            "tfstackplan: unknown subcommand {}",
            tfstackplan_render::gofmt::quote(&name)
        );
        eprintln!("{USAGE}");
        return ExitCode::from(2);
    };
    // One rustls provider for every HTTP client the faces build.
    tfstackplan_clients::install_crypto_provider();
    handler(&args[skip..])
}

/// The handler for this call, and how many leading arguments name it. Go's
/// dispatch treats a leading flag (or no args) as `render` with every argument as
/// a render flag, so only a named subcommand is stripped.
fn handler(name: &str, args: &[OsString]) -> Option<(Handler, usize)> {
    let named = args.first().is_some_and(|a| a == name);
    let (_, handler) = SUBCOMMANDS.iter().find(|(n, _)| *n == name)?;
    Some((*handler, usize::from(named)))
}

/// The subcommand Go would dispatch to: the first argument, or `render` when
/// there are no arguments or the first one is a flag.
pub fn subcommand(args: &[OsString]) -> String {
    match args.first() {
        Some(a) if !a.to_string_lossy().starts_with('-') => a.to_string_lossy().into_owned(),
        _ => "render".to_string(),
    }
}

#[cfg(test)]
mod tests;
