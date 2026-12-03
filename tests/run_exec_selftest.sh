#!/usr/bin/env bash
# tests/run_exec_selftest.sh — offline-runnable execution self-test.
#
# Actually performs the rollback core flow against a REAL process:
#   start (v1.2.3) -> drain -> switch to v1.2.4 -> re-attach(start) ->
#   health check (real HTTP GET /readyz) -> assert 200
# Prints a timestamped transcript on stdout; exits 0 iff the final probe is 200.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
# shellcheck source=../ops/deploy/common.sh
. "$ROOT/ops/deploy/common.sh"

NODE="selftest-1"
NODE_DIR="$NODES_DIR/$NODE"
mkdir -p "$NODE_DIR"
printf 'port=18099\n' > "$NODE_DIR/node.conf"
ln -sfn "$REPO_ROOT/app/versions/v1.2.3" "$NODE_DIR/current"

cleanup() { node_stop "$NODE" 2>/dev/null; }
trap cleanup EXIT

log "selftest start node=$NODE"
node_start "$NODE"
node_health_check "$NODE" 45 || { log "selftest FAIL baseline start"; exit 1; }

node_drain "$NODE"
node_switch_image "$NODE" v1.2.4
node_reattach "$NODE"
node_health_check "$NODE" 45 || { log "selftest FAIL post-switch health"; exit 1; }

code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "$(node_url "$NODE")/readyz" 2>/dev/null || echo 000)"
body="$(curl -s --max-time 3 "$(node_url "$NODE")/" 2>/dev/null || echo '?')"
log "selftest final probe /readyz=$code / -> $body"
[ "$code" = "200" ] || exit 1
log "selftest PASS: real process drained -> switched -> restarted -> healthy on new image"
exit 0
