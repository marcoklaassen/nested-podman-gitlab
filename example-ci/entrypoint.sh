#!/bin/bash
# Entrypoint for rootless Podman as uid=1000 inside OCP user namespace.
# /run is a memory-backed emptyDir — it starts empty every job, so we must
# create Podman's XDG_RUNTIME_DIR before Podman initialises.
set -e

mkdir -p /run/user/1000
export XDG_RUNTIME_DIR=/run/user/1000

# Start Podman socket service so Testcontainers (which uses the Docker API)
# can reach Podman via DOCKER_HOST=unix:///tmp/podman/podman.sock.
# Mirrors the DevSpaces postStart lifecycle hook pattern.
mkdir -p /tmp/podman
nohup podman system service --time=0 unix:///tmp/podman/podman.sock \
  > /tmp/podman/podman.log 2>&1 &
disown

# Wait for socket to accept connections before the CI script starts.
# The service takes ~1 s to initialise; without this wait the first
# Testcontainers call races against the socket and fails with ENOENT.
for i in $(seq 1 20); do
  podman --url unix:///tmp/podman/podman.sock version >/dev/null 2>&1 && break
  sleep 0.5
done

exec "$@"
