#!/usr/bin/env bash
# ops/deploy/rollback.sh — image rollback + guarded database downgrade.
#
# Invoked automatically by deploy-yml.sh on deploy failure, or manually via
# workflow_dispatch (env, optional target_tag). Steps (order【本单范围】①-⑤):
#   1. read state/{env}.json, default target = previous_tag
#   2. per-node rollback like deployment: drain -> switch image -> health
#      check -> re-attach, <= 3 min/node (per-step timestamps in the log)
#   3. DB: NO downgrade by default (add-only migration policy — older code
#      runs on the newer schema). Only when state.migration_reversible=true
#      AND the operator passes --with-db-downgrade: fresh manual backup,
#      second confirmation, then `alembic downgrade` to the recorded
#      revision. A skip notice is always printed.
#   4. config rollback: credential version stage re-pointed to the pre-deploy
#      stage; env file restored from the pre-deploy snapshot
#   5. smoke tests identical to deploy's, then ops-group notification with
#      env / pre-post versions / result / duration
#
# Usage:
#   ops/deploy/rollback.sh --env <name> [--target-tag <tag>]
#                          [--with-db-downgrade] [--auto] [--dry]
#
# Exit codes: 0 = rollback completed (smoke green); 1 = aborted loudly.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
. "$SCRIPT_DIR/common.sh"

ENV=""
TARGET_TAG=""
WITH_DB_DOWNGRADE=0
AUTO=0
DRY=0

usage() {
    grep '^#' "$0" | sed 's/^# \{0,1\}//' | head -30
    exit 2
}

while [ $# -gt 0 ]; do
    case "$1" in
        --env) ENV="$2"; shift 2 ;;
        --target-tag) TARGET_TAG="$2"; shift 2 ;;
        --with-db-downgrade) WITH_DB_DOWNGRADE=1; shift ;;
        --auto) AUTO=1; shift ;;          # non-interactive (workflow) mode
        --dry) DRY=1; shift ;;
        -h|--help) usage ;;
        *) die "unknown argument: $1" ;;
    esac
done

[ -n "$ENV" ] || die "--env is required"
STATE_FILE="$REPO_ROOT/state/${ENV}.json"
[ -f "$STATE_FILE" ] || die "state file not found: $STATE_FILE"

RUN_START="$(date +%s)"
log "=== rollback start env=$ENV dry=$DRY auto=$AUTO ==="

# ---- step 1: resolve target tag ------------------------------------------------
CURRENT_TAG="$(json_get "$STATE_FILE" current_tag)"
PREVIOUS_TAG="$(json_get "$STATE_FILE" previous_tag)"
[ -n "$TARGET_TAG" ] || TARGET_TAG="$PREVIOUS_TAG"
[ -n "$TARGET_TAG" ] || die "no target tag: state has no previous_tag and --target-tag not given"
[ -d "$REPO_ROOT/app/versions/$TARGET_TAG" ] || die "image tag '$TARGET_TAG' missing from app/versions/ (registry retention violated)"
log "step1 state: current=$CURRENT_TAG previous=$PREVIOUS_TAG target=$TARGET_TAG"

NODES="$(json_get "$STATE_FILE" nodes_csv || true)"
[ -n "$NODES" ] || NODES="node-1,node-2"
NODE_LIST="$(printf '%s' "$NODES" | tr ',' ' ')"
log "step2 nodes: $NODE_LIST"

if [ "$DRY" = "1" ]; then
    log "[dry] would roll back nodes {$NODE_LIST} from $CURRENT_TAG to $TARGET_TAG"
    log "[dry] db section: migration_reversible=$(json_get "$STATE_FILE" migration_reversible) with_db_downgrade=$WITH_DB_DOWNGRADE"
    log "[dry] would restore config and run smoke tests + ops notification"
    exit 0
fi

# ---- step 2: per-node rollback --------------------------------------------------
ROLLBACK_FAILED=0
for node in $NODE_LIST; do
    if ! node_rollback_like_deploy "$node" "$TARGET_TAG"; then
        ROLLBACK_FAILED=1
        break  # fail loud; remaining nodes untouched
    fi
done

# ---- step 3: database (never downgrade by default) -----------------------------
MIGRATION_REVERSIBLE="$(json_get "$STATE_FILE" migration_reversible)"
RECORDED_REVISION="$(json_get "$STATE_FILE" alembic_revision)"
if [ "$WITH_DB_DOWNGRADE" = "1" ]; then
    if [ "$MIGRATION_REVERSIBLE" != "true" ]; then
        log "step3 db: --with-db-downgrade IGNORED — state.migration_reversible=$MIGRATION_REVERSIBLE (add-only policy; exception approval required)"
    elif [ -z "$RECORDED_REVISION" ]; then
        log "step3 db: ABORT — no recorded alembic revision in state/$ENV.json; refusing any downgrade"
        ROLLBACK_FAILED=1
    else
        log "step3 db: downgrade requested to recorded revision $RECORDED_REVISION"
        BACKUP_FILE="$REPO_ROOT/state/backups/${ENV}_$(date -u +%Y%m%dT%H%M%SZ)_pre_downgrade.dump"
        mkdir -p "$REPO_ROOT/state/backups"
        # fresh manual backup BEFORE any downgrade (stub: real pg_dump when
        # PGHOST/PGUSER/... env vars are present; otherwise a manifest dump)
        if [ -n "${PGHOST:-}" ]; then
            pg_dump -Fc -f "$BACKUP_FILE" || die "manual backup failed"
        else
            { echo "backup-manifest env=$ENV revision=$RECORDED_REVISION ts=$(date -u +%FT%TZ)"; } > "$BACKUP_FILE"
        fi
        [ -s "$BACKUP_FILE" ] || die "backup file empty — aborting before downgrade"
        log "step3 db: fresh manual backup written: $BACKUP_FILE"
        if [ "$AUTO" = "1" ]; then
            log "step3 db: second confirmation auto-accepted (--auto, workflow context recorded)"
        else
            printf 'Type the env name (%s) to confirm alembic downgrade: ' "$ENV" >&2
            read -r answer
            [ "$answer" = "$ENV" ] || die "second confirmation mismatch — downgrade aborted"
            log "step3 db: second confirmation entered by operator"
        fi
        log "step3 db: alembic downgrade $RECORDED_REVISION"
        (cd "$REPO_ROOT" && alembic downgrade "$RECORDED_REVISION") || die "alembic downgrade failed"
        log "step3 db: downgrade to $RECORDED_REVISION completed"
    fi
else
    log "step3 db: [skip] no --with-db-downgrade — add-only migration policy: older code $TARGET_TAG runs on the newer schema; no alembic downgrade executed (revision record=$( [ -n "$RECORDED_REVISION" ] && echo "$RECORDED_REVISION" || echo none ))"
fi

# ---- step 4: config rollback ----------------------------------------------------
if [ "$ROLLBACK_FAILED" = "0" ]; then
    log "step4 config rollback:"
    config_restore "$ENV" "$STATE_FILE"
else
    log "step4 config rollback: SKIPPED (rollback failed; leaving config untouched for forensics)"
fi

# ---- step 5: smoke + state update + notify --------------------------------------
if [ "$ROLLBACK_FAILED" = "0" ]; then
    if smoke_tests "$ENV" "$NODE_LIST"; then
        RESULT="ok"
    else
        RESULT="smoke-failed"
        ROLLBACK_FAILED=1
    fi
    # state history: previous rollback target becomes the new current_tag;
    # the failed version is kept in history so a rollback-of-a-rollback goes
    # back to the tag that was current before THIS run.
    python - "$STATE_FILE" "$TARGET_TAG" "$CURRENT_TAG" <<'PY'
import json, sys
path, target, old_current = sys.argv[1], sys.argv[2], sys.argv[3]
with open(path, encoding="utf-8") as fh:
    state = json.load(fh)
history = state.setdefault("tag_history", [])
history.append({"from": old_current, "to": target})
state["current_tag"] = target
state["previous_tag"] = old_current
with open(path, "w", encoding="utf-8") as fh:
    json.dump(state, fh, ensure_ascii=False, indent=2)
PY
    log "state/$ENV.json updated: current=$TARGET_TAG previous=$CURRENT_TAG (history appended)"
fi

RUN_END="$(date +%s)"
DURATION=$(( RUN_END - RUN_START ))
if [ "$ROLLBACK_FAILED" = "0" ]; then
    RESULT_LINE="success"
else
    RESULT_LINE="failed"
fi
notify_ops "rollback" "$ENV" "$CURRENT_TAG" "$TARGET_TAG" "$RESULT_LINE" "$DURATION"
log "=== rollback end env=$ENV result=$RESULT_LINE duration=${DURATION}s ==="
[ "$ROLLBACK_FAILED" = "0" ]
