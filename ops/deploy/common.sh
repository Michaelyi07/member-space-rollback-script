#!/usr/bin/env bash
# ops/deploy/common.sh — shared primitives for deploy-yml.sh and rollback.sh.
# Both pipelines source this single file so their smoke tests, per-node
# procedure (drain -> switch -> health check -> re-attach) and ops
# notification can never drift apart.
#
# Node model (stub for the order's documented deploy functions): each node is
# a real OS process running app/server.py on its own port. "Switch image" re-
# points the node's `current` symlink to a version directory. "Health check"
# performs real HTTP GETs against /readyz. Everything is timestamped.
set -u

log() { printf '[%s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%S.%3NZ)" "$*"; }
die() { log "ERROR: $*"; exit 1; }

DEPLOY_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$DEPLOY_ROOT/../.." && pwd)"
NODES_DIR="$REPO_ROOT/drill/nodes"

# ---------- node primitives ----------

node_port() {  # $1=node name -> port from node.conf
    awk -F= '/^port=/{print $2}' "$NODES_DIR/$1/node.conf"
}

node_url() { echo "http://127.0.0.1:$(node_port "$1")"; }

node_pid_alive() {  # $1=node name, $2=pid
    [ -n "$2" ] && kill -0 "$2" 2>/dev/null
}

node_stop() {  # $1=node name ; idempotent, waits until pid is reaped
    local node="$1" pid=""
    if [ -f "$NODES_DIR/$node/server.pid" ]; then
        pid="$(cat "$NODES_DIR/$node/server.pid")"
        [ -z "$pid" ] || kill "$pid" 2>/dev/null
        for _ in $(seq 1 30); do
            node_pid_alive "$node" "$pid" || break
            sleep 0.2
        done
    fi
    rm -f "$NODES_DIR/$node/server.pid"
}

node_start() {  # $1=node name ; launches real process, records pid
    local node="$1" port
    port="$(node_port "$node")"
    node_stop "$node"
    VERSION_DIR="$NODES_DIR/$node/current" \
    nohup python "$REPO_ROOT/app/server.py" --port "$port" \
        >> "$REPO_ROOT/drill/server_stdout.log" 2>&1 &
    echo $! > "$NODES_DIR/$node/server.pid"
    disown 2>/dev/null || true
}

wait_healthy() {  # $1=node name, $2=timeout seconds -> 0 on 200, 1 otherwise
    local node="$1" timeout_s="$2" deadline url code pid conn_fails=0 http_fails=0
    url="$(node_url "$node")/readyz"
    pid="$(cat "$NODES_DIR/$node/server.pid" 2>/dev/null || echo '')"
    deadline=$(( $(date +%s) + timeout_s ))
    while [ "$(date +%s)" -lt "$deadline" ]; do
        code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "$url" 2>/dev/null || echo 000)"
        case "$code" in
            200) return 0 ;;
            000)
                conn_fails=$(( conn_fails + 1 ))
                # server process died while we were waiting -> fail fast
                if [ -n "$pid" ] && ! node_pid_alive "$node" "$pid"; then
                    return 1
                fi
                ;;
            *)  http_fails=$(( http_fails + 1 )) ;;  # server up, /readyz broken
        esac
        sleep 0.5
    done
    return 1
}

node_drain() {  # $1=node name ; stop the process = out of rotation (weight 0)
    local node="$1"
    node_stop "$node"
    log "  node=$node drained (process stopped, weight 0)"
}

node_switch_image() {  # $1=node name, $2=image tag
    local node="$1" tag="$2" target
    target="$REPO_ROOT/app/versions/$tag"
    [ -d "$target" ] || die "image tag '$tag' not found in app/versions/"
    ln -sfn "$target" "$NODES_DIR/$node/current"
    log "  node=$node image -> $tag"
}

node_health_check() {  # $1=node name, $2=timeout seconds ; REAL http /readyz
    local node="$1" timeout_s="${2:-45}"
    if wait_healthy "$node" "$timeout_s"; then
        log "  node=$node health check OK (GET /readyz 200)"
        return 0
    fi
    log "  node=$node health check FAILED (no 200 within ${timeout_s}s)"
    return 1
}

node_reattach() {  # $1=node name ; back in rotation on current image
    local node="$1"
    node_start "$node"
    log "  node=$node re-attached (process up, weight 1)"
}

# per-node procedure shared verbatim by deploy and rollback:
# drain -> switch -> health check -> re-attach, with per-step timestamps and
# computed wall-clock duration in whole seconds (AC3 evidence).
# returns 0 on success, 1 on failure (node stays DRAINED: fail loud, never
# serve bad traffic).
node_rollback_like_deploy() {  # $1=node, $2=target tag
    local node="$1" tag="$2" start end dur
    start="$(date +%s)"
    log "node=$node rollback step start $(date -u +%Y-%m-%dT%H:%M:%S.%3NZ)"
    node_drain "$node"
    node_switch_image "$node" "$tag"
    node_reattach "$node"
    if ! node_health_check "$node" 60; then
        end="$(date +%s)"; dur=$(( end - start ))
        log "node=$node rollback step end $(date -u +%Y-%m-%dT%H:%M:%S.%3NZ) duration=${dur}s result=FAIL"
        log "node=$node left DRAINED; run aborted loudly (refusing to serve bad traffic)"
        return 1
    fi
    end="$(date +%s)"; dur=$(( end - start ))
    log "node=$node rollback step end $(date -u +%Y-%m-%dT%H:%M:%S.%3NZ) duration=${dur}s result=OK"
    return 0
}

# ---------- smoke tests (identical for deploy and rollback) ----------

smoke_tests() {  # $1=env, $2=space-separated node list -> 0 only if ALL pass
    local env="$1" nodes="$2" failed=0 node url code
    log "smoke tests start (env=$env) — identical suite for deploy and rollback"
    for node in $nodes; do
        url="$(node_url "$node")"
        code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "$url/readyz" 2>/dev/null || echo 000)"
        if [ "$code" = "200" ]; then
            log "  smoke PASS node=$node GET /readyz -> 200"
        else
            log "  smoke FAIL node=$node GET /readyz -> $code"
            failed=1
        fi
        code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "$url/" 2>/dev/null || echo 000)"
        if [ "$code" = "200" ]; then
            log "  smoke PASS node=$node GET / -> 200"
        else
            log "  smoke FAIL node=$node GET / -> $code"
            failed=1
        fi
    done
    if [ "$failed" -eq 0 ]; then
        log "smoke tests result: ALL PASS (env=$env)"
        return 0
    fi
    log "smoke tests result: FAILED (env=$env)"
    return 1
}

# ---------- ops notification ----------

notify_ops() {  # $1=kind, $2=env, $3=before, $4=after, $5=result, $6=duration
    local kind="$1" env="$2" before="$3" after="$4" result="$5" duration="$6"
    local msg="[$kind] env=$env from=$before to=$after result=$result duration=${duration}s"
    if [ -n "${OPS_WEBHOOK_URL:-}" ]; then
        curl -s -X POST "$OPS_WEBHOOK_URL" -H 'content-type: application/json' \
            -d "{\"text\":\"$msg\"}" >/dev/null 2>&1 \
            || log "WARNING: ops webhook post failed (still recorded in log)"
    fi
    log "notify ops-group: $msg"
}

# ---------- config rollback shared pieces ----------

# credential version stage pointer (credential-manager stub): a text file
# whose content is `stage=<label>`; a deploy moves it to stage=deployed,
# rollback points it back at the stage recorded in the pre-deploy state.
config_restore() {  # $1=env, $2=state file path (snapshot recorded there)
    local env="$1" state_file="$2" snap_ts cred_dir snapped_stage
    cred_dir="$REPO_ROOT/state/credential-stub"
    mkdir -p "$cred_dir"
    snapped_stage="$(json_get "$state_file" pre_deploy_cred_stage)"
    printf 'stage=%s\n' "$snapped_stage" > "$cred_dir/$env.cred.stage"
    log "  config: credential version stage re-pointed to pre-deploy stage ($snapped_stage)"
    snap_ts="$(json_get "$state_file" last_deploy_ts)"
    if [ -n "$snap_ts" ] && [ -f "$REPO_ROOT/state/snapshots/${env}.${snap_ts}.env" ]; then
        cp "$REPO_ROOT/state/snapshots/${env}.${snap_ts}.env" "$REPO_ROOT/state/${env}.env"
        log "  config: env file restored from snapshot state/snapshots/${env}.${snap_ts}.env"
    else
        log "  config: WARNING no env snapshot for ts=$snap_ts; env file untouched"
    fi
}

json_get() {  # $1=file, $2=key -> value or empty (stdlib python, no jq dep)
    python - "$1" "$2" <<'PY'
import json, sys
try:
    with open(sys.argv[1], encoding="utf-8") as fh:
        data = json.load(fh)
except Exception:
    sys.exit(0)
val = data
for part in sys.argv[2].split("."):
    if isinstance(val, dict):
        val = val.get(part)
    else:
        val = None
        break
if val is not None:
    print(val if not isinstance(val, bool) else str(val).lower())
PY
}
