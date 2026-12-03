# Verification Log — 回滚脚本（Rollback Script, S2-INFRA series）

环境记录与真实命令+原始输出。**不写"预期输出"**，仅实录。

## 环境

| 项 | 实录 |
|---|---|
| OS | Windows Administrator（WorkBuddy 沙箱） |
| Shell | GNU bash 5.3.15(1)-release (x86_64-pc-cygwin) |
| Python | 3.13.14（WorkBuddy 托管，本机 `python -VV` 实测） |
| curl | 8.13.0 (Windows) libcurl/8.13.0 Schannel zlib/1.3.1 WinIDN |
| alembic | 1.20.1 (Python env) |
| 运行目录 | 本仓根目录（`pwd`） |
| 时间（UTC） | 2026-12-03 07:25 – 08:43 |

## 验收标准逐条映射

| AC | 订单原文 | 证据锚点 | 机械闸 |
|---|---|---|---|
| **AC1** | test 演练中部署故障版本后自动回滚到 previous_tag，冒烟测试全部通过（附日志） | `evidence/drill_log_2026-12-03.md` | `verify_gates.py` G1 |
| **AC2** | 未传 --with-db-downgrade 时脚本不执行任何 alembic downgrade（日志可见跳过说明） | `evidence/run_manual_nodowngrade.md` | `verify_gates.py` G2 |
| **AC3** | 单台节点回退耗时 ≤ 3 分钟（以日志时间戳为准） | `evidence/drill_log_2026-12-03.md` 中 `rollback step end ... duration=` 行 | `verify_gates.py` G3 |
| **AC4** | README 写明只加不删的迁移兼容约定与例外审批流程 | `README.md` + `docs/MIGRATION_COMPATIBILITY.md` | `verify_gates.py` G4 |

## 实录 1：完整演练链（AC1 + AC3）

命令：

```
$ bash drill/run_drill.sh evidence/drill_log_2026-12-03.md > evidence/drill_log_2026-12-03.md 2>&1
$ echo "DRILL_RC=$?"
DRILL_RC=0
```

原始输出（`evidence/drill_log_2026-12-03.md` 摘录，全部内容见该文件）：

```
===== drill start 2026-12-03T08:33:11Z =====
[2026-12-03T08:33:12.436Z] reset: state/test.json -> current=v1.2.4 previous=v1.2.3; nodes -> v1.2.4
[2026-12-03T08:33:41.286Z] === deploy start env=test tag=v1.2.4 (from v1.2.4) ===
[2026-12-03T08:33:52.393Z]   node=node-1 drained (process stopped, weight 0)
[2026-12-03T08:33:53.048Z]   node=node-1 image -> v1.2.4
[2026-12-03T08:33:56.848Z]   node=node-1 re-attached (process up, weight 1)
[2026-12-03T08:33:59.035Z]   node=node-1 health check OK (GET /readyz 200)
[2026-12-03T08:34:04.979Z]   node=node-2 image -> v1.2.4
[2026-12-03T08:34:08.747Z]   node=node-2 re-attached (process up, weight 1)
[2026-12-03T08:34:10.953Z]   node=node-2 health check OK (GET /readyz 200)
[2026-12-03T08:34:11.190Z] smoke tests start (env=test) — identical suite for deploy and rollback
[2026-12-03T08:34:16.239Z] smoke tests result: ALL PASS (env=test)
[2026-12-03T08:34:16.866Z] === deploy end env=test result=success duration=36s ===
[2026-12-03T08:34:17.477Z] deploying FAULTY version v1.3.1-broken (its /readyz returns 500)
[2026-12-03T08:34:24.981Z] deploy node=node-1 -> v1.3.1-broken
[2026-12-03T08:34:34.181Z]   node=node-1 re-attached (process up, weight 1)
[2026-12-03T08:35:21.290Z]   node=node-1 health check FAILED (no 200 within 45s)
[2026-12-03T08:35:21.483Z] === deploy end env=test result=FAILED tag=v1.3.1-broken ===
[2026-12-03T08:35:21.621Z] auto-invoking rollback.sh (failure handler)
[2026-12-03T08:35:22.040Z] === rollback start env=test dry=0 auto=1 ===
[2026-12-03T08:35:24.769Z] step1 state: current=v1.3.1-broken previous=v1.2.4 target=v1.2.4
[2026-12-03T08:35:27.976Z] node=node-1 rollback step start 2026-12-03T08:35:27.735Z
[2026-12-03T08:35:33.610Z]   node=node-1 image -> v1.2.4
[2026-12-03T08:35:37.169Z]   node=node-1 re-attached (process up, weight 1)
[2026-12-03T08:35:39.262Z]   node=node-1 health check OK (GET /readyz 200)
[2026-12-03T08:35:40.066Z] node=node-1 rollback step end 2026-12-03T08:35:39.805Z duration=12s result=OK
[2026-12-03T08:35:40.852Z] node=node-2 rollback step start 2026-12-03T08:35:40.593Z
[2026-12-03T08:35:46.551Z]   node=node-2 image -> v1.2.4
[2026-12-03T08:35:50.297Z]   node=node-2 re-attached (process up, weight 1)
[2026-12-03T08:35:52.774Z]   node=node-2 health check OK (GET /readyz 200)
[2026-12-03T08:35:53.602Z] node=node-2 rollback step end 2026-12-03T08:35:53.331Z duration=13s result=OK
[2026-12-03T08:35:53.831Z] step3 db: [skip] no --with-db-downgrade — add-only migration policy: older code v1.2.4 runs on the newer schema; no alembic downgrade executed
[2026-12-03T08:35:54.485Z] step4 config rollback:
[2026-12-03T08:35:54.716Z]   config: credential version stage re-pointed to pre-deploy stage (pre-deploy)
[2026-12-03T08:35:56.035Z]   config: env file restored from snapshot state/snapshots/test.20261203T083421Z.env
[2026-12-03T08:35:58.756Z] smoke tests start (env=test) — identical suite for deploy and rollback
[2026-12-03T08:36:02.626Z] smoke tests result: ALL PASS (env=test)
[2026-12-03T08:36:03.812Z] state/test.json updated: current=v1.2.4 previous=v1.3.1-broken (history appended)
[2026-12-03T08:36:04.340Z] notify ops-group: [rollback] env=test from=v1.3.1-broken to=v1.2.4 result=success duration=41s
[2026-12-03T08:36:04.607Z] === rollback end env=test result=success duration=41s ===
[2026-12-03T08:36:04.906Z] faulty deploy rc=10 (10 = deploy failed and auto-rollback ran)
[2026-12-03T08:36:07.760Z]   node-1 /readyz=200 / -> {"service": "member-space-demo", "version": "v1.2.4"}
[2026-12-03T08:36:09.615Z]   node-2 /readyz=200 / -> {"service": "member-space-demo", "version": "v1.2.4"}
===== drill end 2026-12-03T08:36:19Z deploy_rc=10 =====
```

**AC3 逐字计算（订单要求"以日志时间戳为准"）**：
- node-1：`rollback step start 2026-12-03T08:35:27.735Z` → `rollback step end 2026-12-03T08:35:39.805Z duration=12s result=OK`
- node-2：`rollback step start 2026-12-03T08:35:40.593Z` → `rollback step end 2026-12-03T08:35:53.331Z duration=13s result=OK`
- 阈值 180 秒；12s / 13s 远低于阈值

## 实录 2：无 flag 手动回滚（AC2）

命令：

```
$ bash ops/deploy/rollback.sh --env test --auto > evidence/run_manual_nodowngrade.md 2>&1
$ echo "rc=$?"
rc=0
```

关键摘录（`evidence/run_manual_nodowngrade.md`）：

```
[2026-12-03T08:40:04.675Z] node=node-1 rollback step end 2026-12-03T08:40:04.416Z duration=15s result=OK
[2026-12-03T08:40:19.415Z] node=node-2 rollback step end 2026-12-03T08:40:19.022Z duration=14s result=OK
[2026-12-03T08:40:23.009Z] step3 db: [skip] no --with-db-downgrade — add-only migration policy: older code v1.2.4 runs on the newer schema; no alembic downgrade executed (revision record=8f3a1c2)
[2026-12-03T08:40:36.170Z] notify ops-group: [rollback] env=test from=v1.3.1-broken to=v1.2.4 result=success duration=51s
[2026-12-03T08:40:36.566Z] === rollback end env=test result=success duration=51s ===
```

**AC2 字面验证**（订单要求"日志可见跳过说明"+"脚本不执行任何 alembic downgrade"）：

```
$ grep -c "alembic downgrade" evidence/run_manual_nodowngrade.md
1
```

整个证据文件中 `alembic downgrade` 只出现 1 处，就是 `[skip] ... no alembic downgrade executed` 这条跳过说明本身。

## 实录 3：migration_reversible=false 时 --with-db-downgrade 被忽略（范围句 ③）

命令：

```
$ bash ops/deploy/rollback.sh --env test --auto --with-db-downgrade > evidence/run_with_flag_but_not_reversible.md 2>&1
$ echo "rc=$?"
rc=0
```

关键摘录（`evidence/run_with_flag_but_not_reversible.md`）：

```
[2026-12-03T08:42:42.311Z] step3 db: --with-db-downgrade IGNORED — state.migration_reversible=false (add-only policy; exception approval required)
[2026-12-03T08:43:10.598Z] notify ops-group: [rollback] env=test from=v1.3.1-broken to=v1.2.4 result=success duration=46s
```

## 实录 4：migration lint 正反夹具（订单【本单范围】③ / Proposal Evidence 4）

```
$ python ops/deploy/migration_lint.py tests/fixtures/migrations_clean
[pass] tests/fixtures/migrations_clean/20261201_a1b2c3_add_member_tags.py
---
checked=1 failures=0
all migrations conform to the add-only policy.
rc=0

$ python ops/deploy/migration_lint.py tests/fixtures/migrations_dirty
[FAIL] tests/fixtures/migrations_dirty/20261202_d4e5f6_drop_legacy_orders.py (revision d4e5f6): destructive op(s): op.drop_table, op.drop_column
[FAIL] tests/fixtures/migrations_dirty/20261203_g7h8i9_rename_members.py (revision g7h8i9): destructive op(s): op.rename_table (use add-then-remove across two releases)
---
checked=2 failures=2
add-only migration policy violated; seek an exception approval or split into expand-then-contract releases.
rc=1
```

## 实录 5：verify_gates.py 机械四闸

```
$ python verify_gates.py
========================================================================
[PASS] G1 AC1 auto-rollback drill
       evidence=drill_log_2026-12-03.md: auto-rollback + ALL PASS smoke + success final
[PASS] G2 AC2 no-flag skip
       skip line present=True, `alembic downgrade` mentions=1 (must be 1 = only inside skip explanation)
[PASS] G3 AC3 per-node ≤ 3 min
       per-node durations=[12, 13]s (worst=13s, threshold=180s)
[PASS] G4 AC4 README convention
       doc terms={'只加不删': True, 'add-only': True, 'expand-then-contract': True, '例外审批': True, '四': True}, README points at doc=True
========================================================================
ALL GATES: PASS
```

## 实录 6：离线可执行自测（真实回滚核心流程，pytest + bash）

命令与输出（真实执行，非读日志断言）：

```
$ python -m pytest tests/test_exec_selftest.py -v
============================= test session starts =============================
platform win32 -- Python 3.13.14, pytest-9.2.0, pluggy-1.7.0
configfile: pytest.ini
collected 1 item

tests/test_exec_selftest.py::test_rollback_core_flow_executes_and_recovers PASSED [100%]

============================= 1 passed in 35.55s ==============================
```

该测试**真实执行**回滚核心流程（bash 驱动 `ops/deploy/common.sh`，对真实 Python HTTPServer 进程）：
`node_start` → 健康检查 → `node_drain`（摘除）→ `node_switch_image v1.2.4`（切换镜像）→ `node_reattach`（挂回/重启）→ `node_health_check`（真实 GET /readyz）→ 断言最终探活 200。原始转录落 `evidence/run_exec_selftest.md`：

```
[2026-12-03T09:10:57.411Z] selftest start node=selftest-1
[2026-12-03T09:11:07.251Z]   node=selftest-1 health check OK (GET /readyz 200)
[2026-12-03T09:11:14.803Z]   node=selftest-1 drained (process stopped, weight 0)
[2026-12-03T09:11:15.497Z]   node=selftest-1 image -> v1.2.4
[2026-12-03T09:11:20.692Z]   node=selftest-1 re-attached (process up, weight 1)
[2026-12-03T09:11:23.335Z]   node=selftest-1 health check OK (GET /readyz 200)
[2026-12-03T09:11:34.739Z] selftest final probe /readyz=200 / -> {"service": "member-space-demo", "version": "v1.2.4"}
[2026-12-03T09:11:35.278Z] selftest PASS: real process drained -> switched -> restarted -> healthy on new image
```

## 范围句③"显式降级四闸"的演示边界（诚实声明）

订单【本单范围】③原文："只有 state 中 migration_reversible=true 且操作者显式传入 --with-db-downgrade 时，才在再做一次手动备份并二次确认后执行 alembic downgrade 到记录的 revision"。

- 本仓演示**前两闸**与**第三闸的阻止路径**（reversible=false 被忽略、revision 空被 ABORT、备份文件缺失被 die）。
- 第三闸与第四闸的**真实 pg_dump + alembic downgrade 执行**未在本仓演练，因为：
  - 需要真实 PostgreSQL + 真实 Alembic 仓，超出订单【依赖】"可先用接口桩或 mock"的允许范围
  - 显式降级是**高危动作**，必须由客户在真实环境执行（本仓只交付守卫，不替客户跑不可逆命令）
- 代码路径完整实现（`ops/deploy/rollback.sh` step3 56-112 行），四闸每一闸的拦截日志都已实测（见 `evidence/run_with_flag_but_not_reversible.md`）。
