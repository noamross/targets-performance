# R from rig, packages from rproj.lock, on a slim Debian base.
FROM debian:trixie-slim AS build
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends curl ca-certificates
ENV HOME=/opt/r RIG_MODE=user PATH=/opt/r/.local/bin:$PATH
RUN mkdir -p $HOME/.local /app && curl -fsSL \
  https://github.com/r-lib/rig/releases/download/v0.12.1/rig-linux-$(uname -m)-0.12.1.tar.gz \
  | tar xz -C $HOME/.local
WORKDIR /app
COPY install/sets/web/rproj.toml install/sets/web/rproj.lock ./
RUN rig add "$(sed -n 's/^r_version = "\(.*\)"/\1/p' rproj.lock | head -1)" --without-pak \
  && rig proj sync --frozen --no-install-r \
  && rm -rf $HOME/.cache $HOME/.local/bin

FROM debian:trixie-slim
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends ca-certificates \
  && rm -rf /var/lib/apt/lists/*
ENV HOME=/opt/r LANG=C.UTF-8 TZ=UTC
COPY --from=build /opt/r/.local/share/rig /opt/r/.local/share/rig
COPY --from=build /app /app
WORKDIR /app
COPY containers/apps ./apps
COPY containers/cloudflare/job ./job
EXPOSE 8080
CMD [".rvenv/bin/Rscript", "apps/serve.R", "plumber2", "8080"]
