# Build a static tfstackplan and ship a minimal image whose entrypoint is the
# server. The Go binary is CGO-free (pure-Go SQLite) and embeds its migrations,
# so the runtime image needs no extra files. tfstackplan is the Rust front door
# (static musl); it runs tfstackplan-go for every subcommand not ported yet.
FROM golang:1.26 AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
ARG VERSION=dev
RUN CGO_ENABLED=0 go build -trimpath -ldflags "-s -w -X main.version=${VERSION}" -o /out/tfstackplan-go ./cmd/tfstackplan

FROM rust:1.100.1-slim-trixie AS rust
# The crates bundle C code (aws-lc, SQLite), and a musl target compiles it with
# musl-gcc, which the slim image does not carry.
RUN apt-get update \
  && apt-get install -y --no-install-recommends musl-tools \
  && rm -rf /var/lib/apt/lists/*
# Same layout as the repository: the store crate embeds the SQL migrations and the
# ui crate embeds the SPA, both by relative path from internal/.
WORKDIR /src
COPY internal/store/migrations ./internal/store/migrations
COPY internal/ui/dist ./internal/ui/dist
COPY rust ./rust
WORKDIR /src/rust
# Compiled in: render runs in Rust, so `tfstackplan -version` prints it.
ARG VERSION=dev
ARG GIT_SHA=unknown
ENV TFSTACKPLAN_VERSION=${VERSION} TFSTACKPLAN_GIT_SHA=${GIT_SHA}
RUN target="$(uname -m)-unknown-linux-musl" \
  && rustup target add "$target" \
  && cargo build --release --locked -p tfstackplan --target "$target" \
  && cp "target/${target}/release/tfstackplan" /tfstackplan

# gcr.io/distroless/static-debian12:nonroot, pinned by digest
FROM gcr.io/distroless/static-debian12:nonroot@sha256:afa5c872c891853ca7fcf1f12c3edb23f7eeef36189728842dd51042ff57f7ab
COPY --from=rust /tfstackplan /usr/local/bin/tfstackplan
COPY --from=build /out/tfstackplan-go /usr/local/bin/tfstackplan-go
EXPOSE 8080
ENTRYPOINT ["tfstackplan", "serve"]
