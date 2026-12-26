FROM debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends curl ca-certificates && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY setup.sh rproj.toml rproj.lock ./
RUN bash setup.sh && chmod 755 /root
COPY . .
CMD ["rig", "run", "make"]
