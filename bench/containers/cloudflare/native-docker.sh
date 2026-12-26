#!/bin/sh
# wrangler dev always asks Docker for linux/amd64. On Apple Silicon, set
# WRANGLER_DOCKER_BIN to this file to build and run arm64 images instead.
for arg; do
  shift
  [ "$arg" = linux/amd64 ] && arg=linux/arm64
  set -- "$@" "$arg"
done
exec docker "$@"
