#!/usr/bin/env bash
# ops/deploy/deploy-yml.sh — demo deploy pipeline (deploy.yml in script form).
#
# It shares ops/deploy/common.sh with rollback.sh (same per-node procedure,
# same smoke suite, same notifier). On failure it AUTO-INVOKES rollback.sh —
# this is the automatic path exercised by the drill. `--no-auto-rollback`
# disables the auto call for negative testing.
#
# deploy.yml --env <name> --tag <image tag> [--no-auto-rollback]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

ENV=""
TAG=""
AUTO_ROLLBACK=1
while [ $# -gt 0 ]; do
    case "$1" in
        --env) ENV="$2"; shift 2 ;;
        --tag) TAG="$2"; shift 2 ;;
        --no-auto-rollback) AUTO_ROLLBACK=0; shift ;;
        *) die "unknown argument: $1" ;;
    esac
done

[ -n "$ENV" ] && [ -n "$TAG" ] || die "--env and --tag are required"
STATE_FILE="$REPO_ROOT/state/${ENV}.json"
[ -f "$STATE_FILE" ] || die "state file not found: $STATE_FILE"
[ -d "$REPO_ROOT/app/versions/$TAG" ] || die "image tag '$TAG' missing"

RUN_START="$(date +%s)"
PREV_CURRENT="$(json_get "$STATE_FILE" current_tag)"
log "=== deploy start env=$ENV tag=$TAG (from $PREV_CURRENT) ==="

# pre-deploy config moves: credential stage -> deployed, env file snapshot taken
CRED_DIR="$REPO_ROOT/state/credential-stub"
mkdir -p "$CRED_DIR" "$REPO_ROOT/state/snapshots"
SNAP_TS="$(date -u +%Y%m%dT%H%M%SZ)"
printf 'stage=deployed\n' > "$CRED_DIR/$ENV.cred.stage"
printf '# deployed env snapshot %s tag=%s\nDEMO_FLAG=deployed\n' "$SNAP_TS" "$TAG" \
    > "$REPO_ROOT/state/snapshots/${ENV}.${SNAP_TS}.env"
printf 'stage=pre-deploy\nDEMO_FLAG=pre-deploy\n' > "$REPO_ROOT/state/${ENV}.env"
log "config: credential stage -> deployed; env snapshot ${ENV}.${SNAP_TS}.env recorded; env file mutated"

# record deploy intent in state (revision of the new release, if supplied)
python - "$STATE_FILE" "$TAG" "$PREV_CURRENT" "$SNAP_TS" <<'PY'
import json, sys
path, tag, prev, ts = sys.argv[1:5]
with open(path, encoding="utf-8") as fh:
    state = json.load(fh)
state["previous_tag"] = prev
state["current_tag"] = tag
state["last_deploy_ts"] = ts
with open(path, "w", encoding="utf-8") as fh:
    json.dump(state, fh, ensure_ascii=False, indent=2)
PY

NODES="$(json_get "$STATE_FILE" nodes_csv || true)"
[ -n "$NODES" ] || NODES="node-1,node-2"
NODE_LIST="$(printf '%s' "$NODES" | tr ',' ' ')"
FAILED=0
for node in $NODE_LIST; do
    log "deploy node=$node -> $TAG"
    node_drain "$node"
    node_switch_image "$node" "$TAG"
    node_reattach "$node"
    if ! node_health_check "$node" 45; then
        FAILED=1
        break
    fi
done

if [ "$FAILED" = "0" ]; then
    smoke_tests "$ENV" "$NODE_LIST" || FAILED=1
fi

if [ "$FAILED" = "0" ]; then
    printf '%s\n' "$TAG" > "$REPO_ROOT/state/${ENV}.deploy_ok"
    log "=== deploy end env=$ENV result=success duration=$(( $(date +%s) - RUN_START ))s ==="
    exit 0
fi

log "=== deploy end env=$ENV result=FAILED tag=$TAG ==="
if [ "$AUTO_ROLLBACK" = "1" ]; then
    log "auto-invoking rollback.sh (failure handler)"
    "$SCRIPT_DIR/rollback.sh" --env "$ENV" --auto
    exit 10  # deploy failed; rollback outcome is in its own log
fi
log "auto rollback disabled (--no-auto-rollback)"
exit 1
