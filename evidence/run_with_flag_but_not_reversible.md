# with_db_downgrade IGNORED when migration_reversible=false（AC 范围句 ③ 证据）

命令：bash ops/deploy/rollback.sh --env test --auto --with-db-downgrade

[2026-12-03T08:42:23.446Z] === rollback start env=test dry=0 auto=1 ===
[2026-12-03T08:42:24.907Z] step1 state: current=v1.3.1-broken previous=v1.2.4 target=v1.2.4
[2026-12-03T08:42:25.807Z] step2 nodes: node-1 node-2
[2026-12-03T08:42:26.098Z] node=node-1 rollback step start 2026-12-03T08:42:25.983Z
[2026-12-03T08:42:27.360Z]   node=node-1 drained (process stopped, weight 0)
[2026-12-03T08:42:27.567Z]   node=node-1 image -> v1.2.4
[2026-12-03T08:42:29.174Z]   node=node-1 re-attached (process up, weight 1)
[2026-12-03T08:42:30.219Z]   node=node-1 health check OK (GET /readyz 200)
[2026-12-03T08:42:30.537Z] node=node-1 rollback step end 2026-12-03T08:42:30.443Z duration=5s result=OK
[2026-12-03T08:42:30.862Z] node=node-2 rollback step start 2026-12-03T08:42:30.748Z
[2026-12-03T08:42:32.330Z]   node=node-2 drained (process stopped, weight 0)
[2026-12-03T08:42:32.753Z]   node=node-2 image -> v1.2.4
[2026-12-03T08:42:34.227Z]   node=node-2 re-attached (process up, weight 1)
[2026-12-03T08:42:37.265Z]   node=node-2 health check OK (GET /readyz 200)
[2026-12-03T08:42:39.166Z] node=node-2 rollback step end 2026-12-03T08:42:38.510Z duration=8s result=OK
[2026-12-03T08:42:42.311Z] step3 db: --with-db-downgrade IGNORED — state.migration_reversible=false (add-only policy; exception approval required)
[2026-12-03T08:42:42.624Z] step4 config rollback:
[2026-12-03T08:42:44.544Z]   config: credential version stage re-pointed to pre-deploy stage (pre-deploy)
[2026-12-03T08:42:47.035Z]   config: env file restored from snapshot state/snapshots/test.20261203T083421Z.env
[2026-12-03T08:42:47.533Z] smoke tests start (env=test) — identical suite for deploy and rollback
[2026-12-03T08:42:49.838Z]   smoke PASS node=node-1 GET /readyz -> 200
[2026-12-03T08:42:51.569Z]   smoke PASS node=node-1 GET / -> 200
[2026-12-03T08:42:56.101Z]   smoke PASS node=node-2 GET /readyz -> 200
[2026-12-03T08:43:01.554Z]   smoke PASS node=node-2 GET / -> 200
[2026-12-03T08:43:02.384Z] smoke tests result: ALL PASS (env=test)
[2026-12-03T08:43:08.010Z] state/test.json updated: current=v1.2.4 previous=v1.3.1-broken (history appended)
[2026-12-03T08:43:10.598Z] notify ops-group: [rollback] env=test from=v1.3.1-broken to=v1.2.4 result=success duration=46s
[2026-12-03T08:43:11.335Z] === rollback end env=test result=success duration=46s ===
