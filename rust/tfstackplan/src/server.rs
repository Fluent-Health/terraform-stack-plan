//! Building the control-plane client the way Go's `runner.ClientForEnvironment`
//! does: `$TFSTACKPLAN_SERVER`, else the discovered `.tfstackplan.hcl`'s server
//! for the environment, with Google ID tokens for the audience when ADC has them.

use std::path::Path;

use tfstackplan_clients::server::Client;
use tfstackplan_clients::{TokenFn, google};

use crate::faces::err;
use crate::fsx;

/// A non-empty environment variable.
pub fn env(key: &str) -> String {
    std::env::var(key).unwrap_or_default()
}

/// The configured server URL for an environment: `$TFSTACKPLAN_SERVER`, else the
/// discovered config's matching (or default) server. A config that is found but
/// does not load is an error naming the file: Go reads that as "no server", which
/// leaves the apply gate open, and this port parses HCL with its own decoder.
fn base_for(environment: &str) -> Result<String, (String, String)> {
    let base = env("TFSTACKPLAN_SERVER");
    if !base.is_empty() {
        return Ok(base);
    }
    discovered_base(Path::new("."), environment)
}

/// The server URL from the config discovered from `dir`: empty when there is no
/// config, an error (file, reason) when there is one and it does not load.
fn discovered_base(dir: &Path, environment: &str) -> Result<String, (String, String)> {
    let Some(path) = fsx::discover_config(dir) else {
        return Ok(String::new());
    };
    match fsx::load_config(&path) {
        Ok(cfg) => Ok(cfg.server_url_for(environment)),
        Err(e) => Err((path.to_string_lossy().into_owned(), e.to_string())),
    }
}

/// `runner.APITokenFunc`: ID tokens for a non-empty audience.
pub fn api_token(audience: &str) -> Result<Option<TokenFn>, String> {
    if audience.is_empty() {
        return Ok(None);
    }
    google::id_token_source(audience).map(Some)
}

/// `runner.ClientForEnvironment(environment)`.
pub fn client_for_environment(environment: &str) -> Client {
    let base = match base_for(environment) {
        Ok(base) => base,
        Err((path, e)) => {
            // Enabled but unusable, so the apply gate fails closed instead of
            // reading a broken config as "no gate".
            let msg = format!("load {path}: {e}");
            err(&format!("tfstackplan: {msg}\n"));
            return Client::unbuildable(&path, msg);
        }
    };
    if base.is_empty() {
        return disabled();
    }
    let aud_env = env("TFSTACKPLAN_AUDIENCE");
    let aud = if aud_env.is_empty() {
        base.clone()
    } else {
        aud_env.clone()
    };
    let tok = match api_token(&aud) {
        Ok(t) => t,
        Err(e) => {
            if !aud_env.is_empty() {
                err(&format!(
                    "tfstackplan: OIDC audience is set but Google ADC is unavailable ({e}) — reporting unauthenticated\n"
                ));
            }
            None
        }
    };
    match Client::new(&base, tok) {
        Ok(mut c) => {
            c.set_audience(&aud);
            c
        }
        Err(e) => {
            // Go always has a client here; keep this one enabled so every call
            // fails as a transport error does and the apply gate fails closed.
            err(&format!("tfstackplan: {e}\n"));
            let mut c = Client::unbuildable(&base, e);
            c.set_audience(&aud);
            c
        }
    }
}

/// `runner.ClientFromEnv()`: the client for `$TFSTACKPLAN_ENVIRONMENT`.
pub fn client_from_env() -> Client {
    client_for_environment(&env("TFSTACKPLAN_ENVIRONMENT"))
}

fn disabled() -> Client {
    #[expect(
        clippy::expect_used,
        reason = "a disabled client builds no HTTP client and cannot fail"
    )]
    Client::new("", None).expect("disabled client")
}

#[cfg(test)]
mod tests;
