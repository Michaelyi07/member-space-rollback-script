# manual run: rollback WITHOUT --with-db-downgrade (AC2 证据）

命令：bash ops/deploy/rollback.sh --env test --auto

[2026-12-03T08:39:44.621Z] === rollback start env=test dry=0 auto=1 ===
[2026-12-03T08:39:46.979Z] step1 state: current=v1.3.1-broken previous=v1.2.4 target=v1.2.4
[2026-12-03T08:39:48.880Z] step2 nodes: node-1 node-2
[2026-12-03T08:39:49.957Z] node=node-1 rollback step start 2026-12-03T08:39:49.591Z
[2026-12-03T08:39:55.903Z]   node=node-1 drained (process stopped, weight 0)
[2026-12-03T08:39:57.124Z]   node=node-1 image -> v1.2.4
[2026-12-03T08:40:00.729Z]   node=node-1 re-attached (process up, weight 1)
[2026-12-03T08:40:03.693Z]   node=node-1 health check OK (GET /readyz 200)
[2026-12-03T08:40:04.675Z] node=node-1 rollback step end 2026-12-03T08:40:04.416Z duration=15s result=OK
[2026-12-03T08:40:05.719Z] node=node-2 rollback step start 2026-12-03T08:40:05.361Z
[2026-12-03T08:40:08.896Z]   node=node-2 drained (process stopped, weight 0)
[2026-12-03T08:40:09.455Z]   node=node-2 image -> v1.2.4
[2026-12-03T08:40:13.516Z]   node=node-2 re-attached (process up, weight 1)
[2026-12-03T08:40:17.985Z]   node=node-2 health check OK (GET /readyz 200)
[2026-12-03T08:40:19.415Z] node=node-2 rollback step end 2026-12-03T08:40:19.022Z duration=14s result=OK
[2026-12-03T08:40:23.009Z] step3 db: [skip] no --with-db-downgrade — add-only migration policy: older code v1.2.4 runs on the newer schema; no alembic downgrade executed (revision record=8f3a1c2)
[2026-12-03T08:40:23.358Z] step4 config rollback:
[2026-12-03T08:40:25.238Z]   config: credential version stage re-pointed to pre-deploy stage (pre-deploy)
[2026-12-03T08:40:27.078Z]   config: env file restored from snapshot state/snapshots/test.20261203T083421Z.env
[2026-12-03T08:40:27.435Z] smoke tests start (env=test) — identical suite for deploy and rollback
[2026-12-03T08:40:29.449Z]   smoke PASS node=node-1 GET /readyz -> 200
[2026-12-03T08:40:31.348Z]   smoke PASS node=node-1 GET / -> 200
[2026-12-03T08:40:33.039Z]   smoke PASS node=node-2 GET /readyz -> 200
[2026-12-03T08:40:33.988Z]   smoke PASS node=node-2 GET / -> 200
[2026-12-03T08:40:34.591Z] smoke tests result: ALL PASS (env=test)
[2026-12-03T08:40:35.592Z] state/test.json updated: current=v1.2.4 previous=v1.3.1-broken (history appended)
[2026-12-03T08:40:36.170Z] notify ops-group: [rollback] env=test from=v1.3.1-broken to=v1.2.4 result=success duration=51s
[2026-12-03T08:40:36.566Z] === rollback end env=test result=success duration=51s ===
