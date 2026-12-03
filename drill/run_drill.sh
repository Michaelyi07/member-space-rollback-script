#!/usr/bin/env bash
# drill/run_drill.sh — the /readyz-500 drill (AC1-AC3 evidence generator).
#
# Flow:
#   0. reset test-env state (nodes on v1.2.4, state/test.json baseline)
#   1. baseline smoke on v1.2.4 (green)
#   2. deploy-yml.sh --env test --tag v1.3.1-broken   (its /readyz returns 500)
#      -> deploy pipeline marks FAILED -> auto-invokes rollback.sh
#   3. rollback.sh rolls both nodes back to previous_tag (timestamps per step)
#   4. smoke suite (identical to deploy's) must be ALL PASS
#
# Everything is tee'd into the log file passed as $1 so the raw transcript
# lands in evidence/ verbatim.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
LOG_FILE="$1"
mkdir -p "$(dirname "$LOG_FILE")"
: > "$LOG_FILE"

# shellcheck source=../ops/deploy/common.sh
. "$ROOT/ops/deploy/common.sh"

echo "===== drill start $(date -u +%Y-%m-%dT%H:%M:%SZ) ====="

# --- 0. reset -----------------------------------------------------------------
log "reset: state/test.json -> current=v1.2.4 previous=v1.2.3; nodes -> v1.2.4"
cat > "$ROOT/state/test.json" <<'JSON'
{
  "env": "test",
  "current_tag": "v1.2.4",
  "previous_tag": "v1.2.3",
  "nodes_csv": "node-1,node-2",
  "migration_reversible": true,
  "alembic_revision": "8f3a1c2",
  "last_deploy_ts": "",
  "pre_deploy_cred_stage": "pre-deploy",
  "tag_history": [
    {"from": "v1.2.3", "to": "v1.2.4"}
  ]
}
JSON
rm -f "$ROOT/state/test.deploy_ok"
for n in node-1 node-2; do
    node_switch_image "$n" v1.2.4
    node_reattach "$n"
done
wait_healthy node-1 20 && wait_healthy node-2 20 || die "baseline nodes not healthy"

# --- 1. baseline smoke ----------------------------------------------------------
log "baseline deploy of v1.2.4 (healthy) — deploy pipeline, auto-rollback armed"
"$ROOT/ops/deploy/deploy-yml.sh" --env test --tag v1.2.4
BASE_RC=$?
log "baseline deploy rc=$BASE_RC"

# --- 2. faulty deploy -> auto rollback ------------------------------------------
log "deploying FAULTY version v1.3.1-broken (its /readyz returns 500)"
"$ROOT/ops/deploy/deploy-yml.sh" --env test --tag v1.3.1-broken
DEPLOY_RC=$?
log "faulty deploy rc=$DEPLOY_RC (10 = deploy failed and auto-rollback ran)"

# --- 3. post-state --------------------------------------------------------------
log "state after drill:"
cat "$ROOT/state/test.json"
echo
log "final /readyz probe:"
for n in node-1 node-2; do
    code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "$(node_url "$n")/readyz" || echo 000)"
    body="$(curl -s --max-time 3 "$(node_url "$n")/" || echo '?')"
    log "  $n /readyz=$code / -> $body"
done

# --- 4. teardown ------------------------------------------------------------------
for n in node-1 node-2; do node_stop "$n"; done

echo "===== drill end $(date -u +%Y-%m-%dT%H:%M:%SZ) deploy_rc=$DEPLOY_RC ====="
# drill succeeds iff the faulty deploy reported its auto-rollback path (rc 10)
[ "$DEPLOY_RC" = "10" ]
