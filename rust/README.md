# tfstackplan in Rust

`tfstackplan` is a Cargo workspace in this directory. It was ported from Go
subcommand by subcommand, each step replayed byte for byte against the Go
binary, and Go was removed once every subcommand had a Rust implementation. The Go code is in
the git history (the last tree with it is the parent of the commit that removed
it).

Some modules still carry Go names (`gofmt`, `goval`, `gojson`, `goregex`,
`gofs`, `gohttp`, the `flag` copy in `cli-core`): they reproduce the Go library
behaviour the output was recorded with, so output stays byte for byte the same.

| Crate | Package | What it holds |
|---|---|---|
| `tfstackplan/` | `tfstackplan` | The binary: dispatch and each face's shell (flags, files, terraform/terramate, printing). `src/render.rs` is `render`'s shell (`gofs.rs` gives Go's file error text); every face, `render` included, parses flags with `cli-core`'s copy of Go's `flag`. |
| `render-core/` | `tfstackplan-render` | The pure render pipeline, no I/O, clock or async. One module per stage (`plan`, `moveset`, `model`, `classify`, `differ`, `render`, `fit`, `links`, `ansi`, `codes`, `source`, and the render part of `config`), plus `gofmt`, `goval`, `gojson`, `goregex`, `difflib` and `yaml`, which reproduce the Go library behaviour the output depends on. |
| `cli-core/` | `tfstackplan-cli` | The other faces' logic, pure: no I/O, no clock, not async. Go-compatible helpers (`flag`, `filepath.Match`, URL escaping), config parsing, state-move planning and the shim/xmove HCL, uniqueness, catalog. |
| `clients/` | `tfstackplan-clients` | Blocking HTTP clients with connect and total timeouts: the control-plane server, GCS (state lock, objects), Google credentials (ADC, service-account keys, impersonation, the metadata server). |
| `gate-core/` | `tfstackplan-gate` | Serve's pure core: the gate, execution and claim-ledger deciders and the runner wire types. No I/O, clock or async. |
| `store/` | `tfstackplan-store` | Serve's SQLite store: event log, snapshots, projections and migrations (`store/migrations/`); it opens databases the Go server wrote. |
| `server/` | `tfstackplan-server` | `serve`: the axum HTTP layer, auth and the shell around the deciders. |
| `server-clients/` | `tfstackplan-server-clients` | Serve's and ui's async clients for GitHub and Google (ID tokens, JWKS, GCS). |
| `ui/` | `tfstackplan-ui` | `ui`: the SPA server and its API proxy. |
| `casekit/` | `casekit` | What the replay needs to run a case: the hermetic environment and the fake server. |

## Dispatch

`tfstackplan` (crate `tfstackplan/`) looks at the first argument to pick the
subcommand: a leading flag or no arguments means `render`. Subcommands are in
the `SUBCOMMANDS` table in `tfstackplan/src/lib.rs`. An unknown name prints
`tfstackplan: unknown subcommand "<name>"` and the usage line, and exits 2.
Each subcommand parses its own flags with `cli-core`'s copy of Go's `flag`, so
usage text, error messages and exit code 2 are unchanged from Go.

`-version` prints `tfstackplan dev`, or the value of `TFSTACKPLAN_VERSION` at
build time.

## Building locally

You need Rust 1.98.1 (pinned in `rust-toolchain.toml`; rustup installs it on
first use), plus [cargo-nextest](https://nexte.st) and
[cargo-deny](https://github.com/EmbarkStudios/cargo-deny) for the checks below.

```bash
cd rust
cargo build --release
target/release/tfstackplan -version
```

`rust/target/` is gitignored.

## Before you push

Run the same checks as the CI `test (stable)` job, from `rust/`, and confirm each
exits 0:

```bash
cargo fmt --all -- --check
cargo clippy --workspace --all-targets --locked -- -D warnings
RUSTDOCFLAGS='-D warnings' cargo doc --workspace --no-deps --locked
cargo nextest run --profile pr --workspace --locked
cargo test --doc --workspace --locked
cargo deny --locked check advisories bans licenses sources
git diff --exit-code -- replay-report.md   # the replay rewrote it unchanged
```

Unit tests live in a `tests.rs` beside the module (`#[cfg(test)] mod tests;`), not
in an inline `mod tests { … }` block. Fixtures the unit tests share are in
`testdata/`.

## Replay cases

Cases live in `cases/` in [trycmd](https://docs.rs/trycmd) format. Their expected
output was recorded from the Go binary, and is now the contract: change a
case's expectation only for a deliberate change in behaviour, and say so in the
PR.

- `<name>.toml` holds `bin.name`, `args` and the working directory (`fs.cwd`,
  relative to `cases/`). Most cases run from the repo root and point at fixtures
  in place, such as `rust/testdata/config/*.hcl` and `examples/.tfstackplan.hcl`.
- Every case runs with a cleared environment, so its toml carries
  `env.inherit = false`. A case that needs a variable sets it under
  `[env.add]`. The run gets only `PATH` and an empty `HOME` on top.
- `<name>.stdout`, `<name>.stderr` and `status.code` in the toml are the
  expected output. `[..]` matches output that varies between runs.
- Cases that write files (`--output`, `--emit-classification-json`) set
  `fs.sandbox = true` with `fs.base = "fixtures"`; trycmd copies that directory
  to a temp dir, runs there, and compares the files in `<name>.out/`. Base files
  a run deletes are listed in the toml as `deletes`.
- `cases/fixtures/` holds plan trees: `small/`, `big/` and `state-ops/`, and
  `links/` with its source tree `links-src/` (`.tf` files, a local module and
  `.terraform/modules/modules.json`) for resource `{file}#L{line}` links. Beside
  them are `policy.hcl` for the sandboxed cases and `prod-like.hcl`, a policy
  file shaped like a production one with made-up names.

To add a case, write the `.toml` with `bin.name`, `args`, `fs.cwd` and
`env.inherit = false`, run the replay once with `TRYCMD=overwrite` to write its
expected output, and review that output by hand before committing it. A case
must not write into the repository: one that writes files goes in a sandbox.

### Environment, fake servers and tools

On top of the cleared environment, `HOME` is a fresh empty directory per run,
and the variables that point the binary at servers or credentials
(`TFSTACKPLAN_SERVER`, `TFSTACKPLAN_AUDIENCE`, `GOOGLE_APPLICATION_CREDENTIALS`,
`GCE_METADATA_HOST`, … see `casekit::HERMETIC_UNSET`) are set empty, so the binary never sees a developer's real credentials. A case can add a `[harness]` table,
which trycmd ignores:

```toml
[harness]
requires = ["terraform"]                    # skip when not on PATH
env = { TFSTACKPLAN_SERVER = "{fake}" }     # {fake}: fake server URL, {fakehost}: host:port
adc = "authorized_user"                     # ADC file in HOME, token_uri on the fake server

[[harness.route]]                           # the fake server's canned answers
method = "POST"
path = "/api/claims/list"
status = 200
body = '[]'
```

Neither `env.add` nor `[harness] env` may set `HOME`, and they may set a credential variable
(`GOOGLE_APPLICATION_CREDENTIALS`, `GOOGLE_OAUTH_ACCESS_TOKEN`, `CLOUDSDK_CONFIG`,
`GCE_METADATA_HOST`) only to point it at the fake server (`{fake}` or
`{fakehost}` in the value). The replay fails a case that does.

A case with routes or `adc` gets a fake HTTP server on 127.0.0.1 for each run.
Its URL differs per run, so expected output shows it as `[FAKE]` (`[FAKEHOST]` for the
bare host:port). With `adc`, the server also answers `POST /token` with an
access token and an unsigned ID token for `ci-bot@example.com`.

Cases with `requires` are skipped, with a message, when the program is not on
PATH, and the replay lists them under *Skipped* in the report. `state apply` cases need terraform 1.13.3 and the
`catalog` and `run` cases terramate 0.17.x (the versions in `.tool-versions`); CI installs
both. The expected output was recorded on Linux: on macOS a few `run` and
`state apply` cases differ only in the shell path (`/bin/sh`) and the temp dir.

### Replay

```bash
cd rust
cargo nextest run -p tfstackplan --test replay
```

`tests/replay.rs` runs `tfstackplan` against every case through trycmd (stdout,
stderr, exit code, `.out/` contents) and then checks what trycmd does not:

- a sandboxed case leaves exactly its base files, less its `deletes`, plus its
  `.out/` files, so an extra or unexpectedly deleted file fails;
- a case that is not sandboxed leaves the checkout unchanged.

It writes `replay-report.md` with the cases passed. The report is committed, and
CI fails if the run changes it.

### The store and Go's databases

`store/tests/go_compat.rs` opens `store/tests/fixtures/go.db`, a database the Go
server wrote, replays it and compares the projections, so a deployment that
started on Go keeps reading its database. The fixture is fixed now that Go is
gone; keep the test while any deployment may still hold a database Go wrote.

See [DECISIONS.md](DECISIONS.md) for why it is built this way.
