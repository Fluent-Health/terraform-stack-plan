# Decisions

## Dispatch on the first argument only

The front door reads the first argument and nothing else. A leading flag or no
arguments counts as `render`, as in Go's `dispatch`. A ported subcommand runs in
Rust; everything else goes to Go untouched. Parsing flags in the front door would
mean keeping two copies of every flag set in sync, and Go already gets them right.
A subcommand's flags move to Rust together with that subcommand.

## exec on unix, spawn elsewhere

On unix the front door replaces itself with the Go binary through
`CommandExt::exec`. Go then owns the pid, the controlling tty (the `wrap` face
runs under a pty), signal delivery and the exit code, so nothing has to be
forwarded and a fallback behaves exactly like running Go directly. Windows has
no exec, so there the front door spawns Go with inherited stdio, waits, and
exits with Go's code. That path does not forward signals. On Windows, Ctrl-C
reaches both processes in the console; the front door does not handle it, so it
may exit before Go finishes cleaning up. This is left as is until the front door
ships on Windows in earnest.

## Where the Go binary is found

`TFSTACKPLAN_GO_BIN` wins, so tests, CI and unusual installs can point anywhere.
Otherwise the front door looks for `tfstackplan-go` in its own directory, which
is how a release would ship the two binaries side by side. There is no `PATH`
search: finding some other `tfstackplan` on `PATH` could be the front door
itself and loop. For the same reason `TFSTACKPLAN_GO_BIN` must be a path, not a
bare name (exec would search `PATH` for a name the front door had checked against
the working directory), and the front door execs exactly the path it checked and
refuses one that resolves to itself. The default lookup resolves symlinks to the
front door first, so a `tfstackplan` linked onto `PATH` (macOS does not resolve
`current_exe` for us) still finds the `tfstackplan-go` installed beside it.
Failures use the shell's codes: 127 not found, 126 not runnable.

## Replay cases use trycmd

trycmd cases are plain files (`.toml` for args, `.stdout`/`.stderr` for output,
`.in`/`.out` directories for files), so a recording is easy to review in a diff
and easy to regenerate. trycmd already handles sandboxes, exit codes and `[..]`
wildcards, which is all render needs. Our own recorder fills the files from the
Go binary rather than from the Rust binary (trycmd's own overwrite mode), so the
recording is always Go's behavior and Rust has to match it.

The replay adds the checks trycmd lacks (fallback log per case, exact sandbox
file set, untouched checkout), and both the recorder and the replay run with a
cleared environment, so a variable on a developer's machine cannot change a
recording or let a case pass. Wildcards are opt-in per case and capped in length,
and the recorder takes three samples, so `[..]` cannot quietly cover a real
difference.

## Conventions follow the organisation's other Rust services

The toolchain (1.98.1), the workspace lint baseline, `clippy.toml`, `deny.toml`, the build
profiles and the nextest `pr` profile are the same as in the organisation's other Rust services.
One toolchain and one lint and dependency policy means a reviewer who knows one of those
services can read this one, and a toolchain or lint bump moves all of them together. The lint
baseline denies `unsafe`, `unwrap` and leftover `dbg!`/`todo!`, and every lint silenced in code
says why with `#[expect(..., reason = "...")]`. `deny.toml` allows only rustls for TLS, so the
binary keeps running on a distroless image with no libssl. CI runs on GitHub Actions because
this repository is public, with the same commands the other services run.

## Crate layout

Ported code is split by how often it changes and whether it does I/O. The first port, `render`,
goes in a core library crate that does no I/O, reads no clock and is not async: plans in,
markdown out. That keeps it testable case by case against the Go binary. Code that talks to
GitHub, GCS or terraform goes in a separate clients crate. The `tfstackplan` binary stays the
thin shell that parses arguments, reads files and wires the two together.


## Render: one pure core crate, Go's behaviour reproduced in small modules

`render` is ported into `render-core` (package `tfstackplan-render`) as plain functions over
bytes and strings; the binary does every read and write and calls it in Go's order, so the
first error is the one Go reports. Where the output depends on Go library behaviour, a small
module reproduces it instead of reaching for a crate that is close but not equal:
`gofmt` (strconv float layout and `%q` quoting, using Go's own `IsPrint` tables), `goval` and
`gojson` (what `encoding/json` decodes into `any`, how it encodes with HTML escaping, and its
exact syntax error messages), `goregex` (Go's ASCII-only `\d`, `\w`, `\s`, `\b` on top of
`regex`, and Go's error wording), `difflib` (the go-difflib port of Python's SequenceMatcher)
and `yaml` (yaml.v3's scalar resolution and its libyaml emitter). There is no `terraform-json`
crate, so plan JSON is read through `serde_json` into those Go-shaped values.

## HCL is parsed with hcl-rs

`hcl-rs` (pinned) parses the policy file and `.tf` sources; its re-exported `hcl-edit` keeps
byte spans, which give hcl's `file:line,col-col: Summary; Detail` diagnostics for decode
errors (unsupported or missing arguments, wrong labels, unsuitable value types). It accepts
every config in `internal/config/testdata` and `examples/`. YAML syntax is parsed by
`yaml-rust2`, a libyaml-style parser like the one inside yaml.v3; resolution and decoding on
top of its events follow v3.

## Fit keeps Go's choices but not its cost

Go's fit degrades one attribute at a time and re-renders the whole report after every step,
which is quadratic (Go's fit is fixed separately, PR #262). The port makes the same choices in
the same order (largest selected variant first, earliest on ties) but keeps the size current
incrementally: a step changes one resource row, and a row's share of the document depends only on its own text. A test-only
port of the Go loop and a property test check the two give identical reports, and the Go
parity test covers it end to end. On a 20-stack by 50-resource plan set with the default
budget, the unfixed Go loop takes about 11 s and the port about 70 ms.

## Go quirks kept on purpose

These are Go's behaviour, kept so output stays byte-identical:

- yaml.v3 output never folds long lines, and escapes every character above U+FFFF (emoji
  included) in double quotes, because libyaml's printable check only knows 1 to 3 byte UTF-8.
- An unquoted YAML date such as `2024-01-31` decodes to a timestamp and prints as
  `2024-01-31T00:00:00Z`; `0777` is octal; `08` is the float 8.
- The diff filter drops any diff line starting with `---` or `+++`, including a content line
  such as a removed `--` YAML separator.
- `difflib.SplitLines` adds a final empty line, so a structural diff ends with a lone ` `
  context line.
- Map key order in YAML output is yaml.v3's natural order (`a2` before `a10`); in JSON output
  it is plain byte order.

## A closed stdout exits 141

Go's runtime dies of SIGPIPE when a write to a closed stdout fails, so a shell sees 141. Rust
ignores SIGPIPE and returns the write error instead, and putting the default handler back
needs unsafe code, which the crate forbids. So `render` (including `-version`) exits with 141
itself on a broken stdout pipe and writes nothing else: the same status for a shell or
`set -o pipefail`, but a parent calling `waitpid` sees a normal exit, not a signal. Other
stdout errors are ignored, as `fmt.Print` ignores them.

## Parity is with Go on linux/amd64

The recordings and the parity test run the Go binary built for linux/amd64, and that is the
behaviour the port copies where Go depends on the platform. The one known case: Go's
`int64(f)` for a float at or above 2^63 (such as the JSON number 9223372036854775807) gives
the minimum int64 on amd64 but saturates on arm64, so Go prints that number as
`9.223372036854776e+18` on amd64 and as an integer on arm64. The port prints the amd64 form.

## Known differences

Inputs real Terraform plans do not produce can still diverge: HCL syntax error messages
(hcl-rs words them differently), invalid UTF-8 in a plan (Go replaces each bad byte with
U+FFFD, the port replaces each bad sequence), JSON nested deeper than 128 levels or holding
lone `\u` surrogates (`serde_json` refuses them), regex syntax only Go accepts (`\Q…\E`, `[`
literal inside a class), YAML documents libyaml and yaml-rust2 disagree on, and some Go type
error texts for wrongly typed plan fields. The `server`, `serve`, `ui` and `env_uniqueness`
blocks of a policy file are accepted without checking their contents; Go's render would
reject an invalid one.

## The serve core: `tfstackplan-gate` and `tfstackplan-store`

Serve's state moves in two crates. `tfstackplan-gate` (`gate-core/`) is the pure core: the
gate (`reconcile`), execution and claim-ledger deciders, the runner wire types and their
codecs. No I/O, no clock (a claim's `now` is an argument), no async. `tfstackplan-store`
(`store/`) is SQLite: the event log, snapshots, the projections and one decide, fold, persist
and project round per aggregate. The HTTP layer, the approval backend and the actions that
call GitHub or the executor will sit on top and hold a key's `KeyedLocks` lock across a round
and its actions, as Go's shell holds its per-(pr, environment) mutex.

The deciders keep Go's shape and names: `decide`, `evolve`, `react`, and the same event,
signal and action names, so the two can be read side by side. Each event is an enum variant
wrapping a struct of the same name, which is what the codec serializes, and the struct's JSON
field names are Go's (`ExecutionID`, `ByPR`, and so on). Go's nil slices and maps arrive as
`null` and read as empty. A grant state outside the normalised set, which Go's PAM backend
passes through unchanged, reads as `GrantState::Other` and is written back as it came: closed,
ranked with the terminal states, and never a block.

## SQLite through rusqlite with the bundled library

`rusqlite` with `bundled` compiles SQLite into the binary, so there is no system library to
match and every build runs the same SQLite. It needs a C compiler at build time (the
`rust:*-slim` images have gcc). It is pinned exactly because a rusqlite release moves the
bundled SQLite with it. The store holds one connection behind a mutex: serve is one process,
so writers in that process queue on the mutex.

Two settings keep Rust and Go writing the same database the same way:

- Every write is an explicit `BEGIN IMMEDIATE` transaction, Go's `_txlock=immediate` fix for
  stack ticks lost to `SQLITE_BUSY`. A busy handler polls the lock every millisecond for up to
  five seconds. Go's `busy_timeout(5000)` has the same limit, but SQLite's own timeout backs off
  to 100 ms between tries, and under contention a waiting connection starved past it.
- Foreign keys are off. The bundled SQLite turns them on by default; Go's driver does not, and
  the schema's references were never enforced.

## Migrations and goose's version table

The store embeds `internal/store/migrations/*.sql` (the same files Go embeds) and applies the
`-- +goose Up` part of each one newer than the database's version, in its own transaction
together with a `goose_db_version` row, the way goose does. It creates and reads that table as
goose does, so a database either binary migrated opens in the other without re-running
anything. A test fails if a migration file is added without being listed, or if one uses a
goose annotation this runner does not implement.

## Compatibility with the Go database

`store/tests/go_compat.rs` opens a database Go's shell wrote (`fixtures/go.db`, regenerated by
the Go test `TestWriteRustCompatDB`, which emits every event kind). Every stored event and
snapshot decodes and re-encodes to the same JSON, every stream replays to the state Go
snapshotted, and rebuilding the projections into empty tables gives Go's rows. The rebuild
replays each stream one event at a time and projects after each, as the rounds did, because
some of what a round writes is not in the final fold: a progress label a later phase leaves
alone, the last overlay of a released gate. One value is exempt: a serve-started execution
whose start failed and that a later supersede re-projected, because which of the two streams
moved last is in neither log. CI regenerates the database from the Go code under review before the
tests run, so the committed copy is only the fallback for local runs.

Timestamps are the one place the bytes differ. Go writes a `time.Time` in JSON with
the offset it was created with (`+05:30`, or `Z` for UTC); jiff always writes UTC
with `Z`. Both read either form, and the instant is the same. In SQLite, a claim's
`expires_at` is compared as text, so the store writes Go's `time.String()` form for
UTC there, never jiff's.

## Static musl on Linux, built with cargo-zigbuild

Release archives and both images ship the front door and `tfstackplan-go` side
by side. On Linux the front door targets `*-unknown-linux-musl`, so it is a
static binary and runs on `gcr.io/distroless/static-debian12`, the same base the
static Go binary already uses. The alternative was a glibc build on
`distroless/cc`, which adds libc and libgcc to the image and gives Cloud Run and
the runner image a second base to track, for no gain while the front door has
no C dependencies. musl's allocator is slower than glibc's; that matters only
once a hot path is ported, and a Rust allocator crate fixes it then.

The release workflow builds every target on one Linux runner with
cargo-zigbuild, using zig as the linker. Pure Rust needs zig only to link, but
bundled SQLite (rusqlite with `bundled`) compiles C, and a musl or macOS target
then needs a C cross toolchain. zig is that toolchain, so a port that adds
SQLite keeps the same build, without musl-gcc or a macOS SDK.
