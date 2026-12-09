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

`serve --config` checks the whole file, as Go's `config.Load` does: every block goes through
the decoder of the command that owns it (render, the CLI's `env_uniqueness`, ui), and the
`serve` block's own check rejects an argument or block its schema does not name, a missing
or extra block label, and a second copy of a block that allows one. Messages from the
`serve`, `env_uniqueness`, `server` and `ui` checks have gohcl's words but no source position
and no "Did you mean" hint. A number where serve wants a string fails in Rust; Go converts it.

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

## The CLI faces: crates and seams

`state`, `claims`, `catalog`, `uniqueness`, `whoami`, `admin` and `run wrap` are ported
together because none needs the renderer. Their logic is in `cli-core` (package
`tfstackplan-cli`): it reads no files, runs no processes, reads no clock and is not async,
so each Go unit test ports to a plain Rust test. The binary's face modules are the shell:
they parse flags, walk directories, run terraform and terramate with `std::process`, call
the clients and print. `state apply`'s executor talks to terraform through a `Runner`
trait, so the Go tests that fake terraform port unchanged. `run wrap`, `run claims` and
`run whoami` are routed to Rust through a second table, `PORTED_RUN`; the rest of `run`
stays in Go.

## Byte-for-byte output needs Go's formatting rules

Usage text, error messages, HCL shims and JSON are compared byte for byte with Go's, so
`cli-core` carries small copies of the Go behaviour they depend on: the `flag` package
(parsing rules, messages, `PrintDefaults` layout), `strconv.Quote` (`%q`), the `%v` form of
a float64, `encoding/json`'s HTML-safe escapes, float format and `MarshalIndent` layout,
`filepath.Match`, and `url.QueryEscape`/`PathEscape`. Go regexps compile on the `regex`
crate after rewriting `\d`, `\w`, `\s` and `\b` to their ASCII forms, because Go's are
ASCII-only. Where Go's output depends on random map iteration (component order in
`catalog`, `state move` printing several stacks, environments discovered from terramate or
the config in `claims list`), Rust sorts; replay cases avoid those paths.

## HCL and YAML in the CLI faces

HCL is parsed with `hcl-rs` (built on `hcl-edit`), evaluated with no variables in scope like
Go's `expr.Value(nil)`. A small decoder in `cli-core` rejects unknown arguments and blocks
the way `gohcl` does. Go's HCL diagnostics carry a file position and Rust's do not, so a
malformed file fails in the same cases with a different message; replay cases only cover
the errors tfstackplan itself words. The shims and xmove manifests are built as strings,
as Go builds them. YAML (uniqueness manifests) is parsed with `yaml-rust2` and converted to
the values Go's yaml.v3 yields for `map[string]any`; a YAML syntax error is worded by
`yaml-rust2`. Manifest values are decoded with `render-core`'s yaml.v3 decoder, so merge
keys (`<<`) merge as they do in yaml.v3.

## HTTP clients are blocking

The CLI runs one request at a time, so `clients` uses reqwest's blocking client rather than
an async runtime, each with a connect timeout and a total timeout (Go's lock client had
none). TLS is rustls with aws-lc-rs only: the front door installs that provider before a
ported face runs, so rustls never has to choose between providers at runtime.
Service-account keys are signed with aws-lc-rs, which rustls already links. Google
credentials follow Go's lookup order (`GOOGLE_APPLICATION_CREDENTIALS`, the gcloud
well-known file, the metadata server when on Google Cloud) and Go's ID-token strategies,
including the Cloud Build fallback to `generateIdToken`. `external_account` credentials are
not supported. Tokens are reused until shortly before they expire, with each Go library's
margin: 10 s for access tokens, 225 s for ID tokens (a service-account key's ID token takes
its expiry from its own `exp` claim, as the reply has no `expires_in`) and 5 min for the
metadata server's. Metadata server calls use their own client with no proxy, as Go's
metadata client does, so `HTTP_PROXY` on a runner cannot send them elsewhere. Error text
matches Go's where the CLI prints it (ADC discovery, oauth2
token errors, server responses); transport errors carry reqwest's wording.

## Replay cases run hermetically, with fake servers

Faces that call the control plane, Google or GCS are recorded against a fake server, not
real ones: the recorder and the replay both start it per run, from routes in the case's
`[harness]` table, and point both binaries at it through `TFSTACKPLAN_SERVER`,
`TFSTACKPLAN_GCS_URL`, an ADC file whose `token_uri` is on the fake server, or
`GCE_METADATA_HOST`. The server is a few dozen lines of std networking in `casekit`, shared
by the recorder and the replay so both answer identically; wiremock stays in the clients'
unit tests, where requests are asserted. Every case runs with an empty `HOME` and the
credential and server variables cleared, so a developer's own credentials never reach a
recording. Cases that need terraform or terramate say so and are skipped, with a message,
when the program is missing.

## `run wrap` uses portable-pty

`run wrap --tty` needs a pty that becomes the command's controlling terminal. Doing that
with `std::process` needs `pre_exec`, which is unsafe, and every crate here forbids unsafe
code, so the pty comes from `portable-pty`. Like Go's `creack/pty` it starts the command in
a new session with the pty as its controlling terminal and nothing written to its input.
Two differences: portable-pty sets `SHELL` in the command's environment and resets the
command's signal dispositions to the default. Neither wrapper installs signal handlers, so
Ctrl-C and the exit code behave as in Go; a command killed by a signal exits the wrapper
with 255, as Go's `os.Exit(-1)` does.

## `state apply` runs terraform the way terraform-exec does

The Go code drives terraform through terraform-exec v0.25.1. The Rust runner builds the same
argv for each call (`init`, `state pull`, `state push`, `show -json`, `state mv`) and the
same environment (`TF_IN_AUTOMATION=1`, the `TF_LOG*` variables cleared, the user agent
suffix, `TF_WORKSPACE` removed), so terraform behaves the same under either binary. It skips
terraform-exec's version probe.

terraform-exec also starts terraform in its own process group with a parent-death signal
(SIGKILL), so terraform dies with its parent. The parent-death signal needs an unsafe
`pre_exec`, which no crate here allows, and a separate process group without it would let
terraform outlive a cancelled CI job and keep pushing state with nobody watching. So the
Rust runner leaves terraform in our process group: the signal that stops the job reaches
both. The replay runs `state apply` against real terraform with a local backend and
the builtin `terraform_data` resource, so no provider is downloaded. `--lock` is covered by
the clients' wiremock tests only: terraform itself cannot talk to the fake GCS.

## The serve clients: `tfstackplan-server-clients`

Every client serve and ui use to reach GitHub or Google lives in `server-clients/`. It is
separate from `clients/`, the CLI faces' blocking clients: serve and ui are async.

One crypto library does everything: aws-lc-rs signs the GitHub App JWT and the
service-account JWT-bearer assertion, verifies Google ID tokens, and computes the webhook
HMAC. The JWTs are built by hand, as Go builds them, so there is no JWT crate whose defaults
could drift (algorithm lists, leeway, skipped claims). rustls is built with only its aws-lc-rs
provider, and `http::install_crypto_provider` installs it. `ring` is never compiled: it is in
`Cargo.lock` only as an optional dependency of rustls-webpki and quinn-proto that no enabled
feature pulls in, and `deny.toml` bans it so that stays true.

The GitHub client caches its installation token until five minutes before GitHub's expiry, and
drops it on any 401 so a revoked or rotated token is replaced on the next call. Client error
strings name the endpoint and status but leave the response body out, since errors are logged:
GitHub errors keep only the JSON `message` (cut at 200 characters), token-endpoint errors only
the RFC 6749 `error` code, GCS uploads only the status. A JWKS fetch that fails is logged as a
warning (never the token), because every ID token is then rejected and callers only see 401s.

ID-token verification copies Go's `idtoken.Validate` check by check: three segments,
`now > exp` rejects with no clock-skew allowance, an RS256 signature against Google's JWKS, and
the JWKS cached for `max-age` minus `Age`. It is stricter in three ways, each of which only
rejects tokens Go accepts: the issuer must be Google's, only RS256 is taken (idtoken's ES256
path is for IAP tokens, which carry IAP's issuer), and RSA keys must be 2048 to 8192 bits. An
unknown key id refetches the JWKS at most once a minute.

Environment inputs (`GOOGLE_APPLICATION_CREDENTIALS`, `GCE_METADATA_HOST`, the IAM Credentials
base) go through `gcpcreds::Env` instead of being read inside the flows. Tests build an `Env`
pointing at local fakes, since Rust tests cannot set environment variables safely.

## The serve HTTP layer: `tfstackplan-server`

`server/` is axum. The `/api` operations are a table (`routes::API_ROUTES`: method, path,
accepted scopes) that a test checks against `api/openapi.yaml`, so the spec stays the contract
without a code generator. One handler binds parameters before auth, as oapi-codegen's wrappers
do, then authorizes and dispatches. Unmatched paths and wrong methods answer exactly like Go's
`http.ServeMux` (`404 page not found`, `405 Method Not Allowed` with `Allow`).

The shell holds a tokio mutex per (pr, environment) across decide, persist and the React
actions, looping on their feedback signals up to 16 times, as Go's `Shell.Handle` does. The
store's own `KeyedLocks` are std mutexes and cannot be held across an await, so the server keeps
its own async lock maps (gate, execution, environment) with Go's one-directional nesting. Every
store call runs on the blocking pool (`App::db`): the busy handler sleeps.

Wire compatibility is byte-level. `gojson` reproduces what the handlers depend on in Go's
`encoding/json`: the encoder's HTML escaping and trailing newline, and the decoder's behaviour
(first value only, case-insensitive keys, nulls skipped, the first type error reported with
Go's text, `EOF`/`unexpected EOF`/scanner syntax errors). Request shapes are data
(`gojson::shape`) rather than reflection. Response structs list fields in the order Go's types
declare them. Go's committed wire goldens (`internal/server/testdata/wire`) are read in place by
`server/src/tests.rs` and pass unchanged.

Known differences, all outside the wire goldens: `/plan` fragments are rendered by comrak, not
goldmark (both CommonMark plus GFM; the diff-fence colouring is the same); Go's
`json.Unmarshal` of webhook payloads matches keys case-insensitively and this does not; Go
ranges over maps in random order where this uses a stable order (inspect claims, catalog
components, merge-group environments). `/healthz` (version and git SHA) exists only here; Go
answers 404 there. Like Go's `ServeMux` on Go 1.26, a middleware ahead of the router answers
307 for a path that is not clean (`//ready`, `/api/../ready`) and for `/logs/<id>` or
`/plan/<id>` (to the path with a trailing slash), and 405 for those two paths with another
method. It reuses the ui's `gohttp` helpers, which reproduce the same redirects.

`serve` reads only the HCL blocks it needs (`serve`, the unlabeled `server`, `class`,
`progress`) and accepts the render blocks without validating them; the render port owns those.
On SIGTERM it keeps accepting for two seconds, then stops and gives in-flight requests seven
more, inside Cloud Run's ten-second grace. It serves HTTP/1.1 through hyper-util, like the ui,
so request headers must arrive within ten seconds (Go's `ReadHeaderTimeout`).

Go reads request bodies without a limit. Here Pub/Sub pushes and the GitHub webhook are capped
at 2 MiB and `/api` bodies at 32 MiB, Cloud Run's HTTP/1 request limit, since `/api/logs`
carries whatever log output piled up since the runner's last post. Past the cap the answer is
413; a body that cannot be read is 400 instead of being handled as empty.

`server/tests/replay.rs` runs Go's `serve` and the Rust `serve` side by side from fresh
databases and the same config, against one fake GitHub each, and compares every case's
status, headers, body, GitHub calls and a dump of every table (timestamps masked). Auth is off
in the replay: Go's verifier fetches Google's real certificate URL and cannot be pointed at a
fake issuer, so the OIDC paths are covered by the ported tests instead.

## The ui service: `tfstackplan-ui`

Two checks go beyond Go's ui. `GET /auth/approve` starts a PAM approval with only the
SameSite=Lax session cookie behind it, which a top-level link from any site also carries, so
it is refused with 403 unless `Sec-Fetch-Site` is `same-origin`. Without that header an
`Origin`, else a `Referer`, must have exactly `public_base_url`'s scheme, host and port. The
SPA opens the approval popup with `window.open` on a relative URL, and browsers send
`Sec-Fetch-Site: same-origin` on that navigation. The ui replay
(`ui/tests/replay/replay.py`) adds that header to its approve-start requests; Go ignores it.

The stream proxies (`/api/tiers/{tier}/logs|plan/{exec}/{stack...}` and the events route)
answer 400 when the decoded execution id or any stack segment is empty (a wholly empty stack,
`.../logs/e1/`, included), `.` or `..`, or holds
`?`, `#` or `\`, and escape each stack segment. URL parsing resolves `..` even when it arrives
as `%2e%2e`, so such a path would otherwise reach any route of the tier with the ui's own
identity. Go's ui answers the empty stack with the same 400 once its own fix
merges. The Go binary the ui replay builds from this branch predates that fix, so the replay
leaves the case out and the crate's proxy tests check it. (The approve-start change could
stay in the replay because Go ignores the added header.) `/api/tiers/{tier}/executions/{id}` refuses the same ids with the router's 400.

## Static musl on Linux, built with cargo-zigbuild

Release archives and both images ship the front door and `tfstackplan-go` side
by side. On Linux the front door targets `*-unknown-linux-musl`, so it is a
static binary and runs on `gcr.io/distroless/static-debian12`, the same base the
static Go binary already uses. The alternative was a glibc build on
`distroless/cc`, which adds libc and libgcc to the image and gives Cloud Run and
the runner image a second base to track, for no gain: the C code the crates
bundle compiles for musl too (see below). musl's allocator is slower than glibc's; that matters only
once a hot path is ported, and a Rust allocator crate fixes it then.

The release workflow builds the linux targets on a Linux runner with cargo-zigbuild.
Pure Rust needs zig only to link, but the crates bundle C (aws-lc for TLS and signing,
SQLite through rusqlite's `bundled`), and a musl target then needs a C cross compiler. zig
is that compiler, so there is no musl-gcc to install. The darwin targets build with plain
cargo on a macOS runner: the binary links Apple's Security and CoreFoundation frameworks,
and those come with the macOS SDK, which a Linux runner does not have. Windows gets no Rust
build: the ported faces use Unix-only APIs (file modes, `exec`, signals), so the windows
archives keep shipping the Go binary alone until someone needs more there.
