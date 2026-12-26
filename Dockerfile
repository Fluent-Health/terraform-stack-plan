# Build a static (musl) tfstackplan and ship a minimal image whose entrypoint is
# the server. SQLite is compiled in and the migrations and SPA are embedded, so the
# runtime image needs no extra files.
FROM rust:1.100.0-slim-trixie AS rust
# The crates bundle C code (aws-lc, SQLite), and a musl target compiles it with
# musl-gcc, which the slim image does not carry.
RUN apt-get update \
  && apt-get install -y --no-install-recommends musl-tools \
  && rm -rf /var/lib/apt/lists/*
# The store crate embeds rust/store/migrations and the ui crate rust/ui/dist.
WORKDIR /src
COPY rust ./rust
WORKDIR /src/rust
# Compiled in: `tfstackplan -version` prints it.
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
EXPOSE 8080
ENTRYPOINT ["tfstackplan", "serve"]
