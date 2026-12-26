# A small stand-in for the VMs of coding agents in the cloud: Ubuntu 24.04 with the
# preinstalled tools that matter to R projects.
# https://code.claude.com/docs/en/cloud-environments#installed-tools
FROM ubuntu:24.04
# More packages, for an environment that has them: "packages" in environments.json
ARG PACKAGES
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends \
    build-essential bzip2 ca-certificates clang cmake curl git jq ninja-build \
    python3 python3-pip ripgrep xz-utils unzip $PACKAGES >/dev/null \
  && rm -rf /var/lib/apt/lists/*
# Where sudo is installed, what it starts must still find the proxy.
RUN [ ! -d /etc/sudoers.d ] || echo 'Defaults env_keep += "HTTP_PROXY HTTPS_PROXY NO_PROXY http_proxy https_proxy no_proxy"' \
  >/etc/sudoers.d/proxy
COPY --from=node:22-slim /usr/local/bin/node /usr/local/bin/node
COPY --from=node:22-slim /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
  && ln -s ../lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx
