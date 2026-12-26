# R and the packages are installed in one stage and copied into a clean one.
FROM debian:trixie-slim AS build
RUN apt-get update && apt-get install -y --no-install-recommends curl ca-certificates
ENV HOME=/opt/r
WORKDIR /app
COPY setup.sh rproj.toml rproj.lock ./
RUN bash setup.sh && rm -rf "$HOME/.cache" setup.sh

FROM debian:trixie-slim
# R as the first process of a container ignores SIGTERM, so tini is first.
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates tini \
  && rm -rf /var/lib/apt/lists/*
ENV HOME=/opt/r LANG=C.UTF-8
COPY --from=build /opt/r/.local/share/rig /opt/r/.local/share/rig
COPY --from=build /app /app
WORKDIR /app
COPY .Renviron serve.R api.R app.R ./
COPY .rvenvlib .rvenvlib
COPY R R
USER nobody
EXPOSE 8080
ENTRYPOINT ["tini", "--", ".rvenv/bin/Rscript", "serve.R"]
