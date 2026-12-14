#!/usr/bin/env bash
# Sourced by tools/test/*.sh: relay container start/stop. Needs the caller's cwd to be the repo root.
# relay_start <host_port> [relay args] builds and starts the container RELAY_NAME and waits until it listens; relay_stop
# removes it.

RELAY_NAME=w3c-relay-test-$$
RELAY_HARDENING=(--cap-drop=ALL --read-only --security-opt=no-new-privileges --memory=64m --pids-limit=16
    --log-driver local --log-opt max-size=10m --log-opt max-file=3 --log-opt mode=non-blocking)

relay_start() {
    local port=$1
    docker build -q -f server/Dockerfile -t witcher3-coop-relay out >/dev/null
    # the deploy hardening (CLAUDE.md, "Toolchain and commands"): tests run the relay as it runs in public
    docker run -d --name "$RELAY_NAME" -p "127.0.0.1:$port:40100/udp" "${RELAY_HARDENING[@]}" \
        witcher3-coop-relay "${@:2}" >/dev/null
    local _
    for _ in $(seq 50); do
        docker logs "$RELAY_NAME" 2>&1 | grep -q '^listening' && break
        sleep 0.2
    done
    docker logs "$RELAY_NAME" 2>&1 | grep -q '^listening' || { echo "relay did not start" >&2; docker logs "$RELAY_NAME" >&2; return 1; }
}

relay_stop() {
    docker rm -f "$RELAY_NAME" >/dev/null 2>&1 || true
}
