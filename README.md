# 会员空间平台 · 回滚脚本（S2-INFRA 系列 · Rollback Script）

`ops/deploy/rollback.sh` — 会员空间平台镜像版本回退 + 数据库迁移回退守卫。

- **镜像回退**：`deploy.yml` 失败处理 / `workflow_dispatch` 手动 → `rollback.sh --env <X> [--target-tag <T>]`
- **数据库回退**：默认永远**不做** `alembic downgrade`；例外审批 + 四闸齐备才会显式降级（见 `docs/MIGRATION_COMPATIBILITY.md`）
- **配置回退**：凭据版本阶段指回部署前；环境变量文件从快照恢复
- **验证**：回滚后跑与部署完全一致的冒烟套件，通知运维群（环境 / 前后版本 / 结果 / 耗时）

全部使用虚构数据。不出现任何客户名、平台项目名、真实凭据。配置只从环境变量读。

## 目录布局

```
ops/deploy/
├── rollback.sh                  # ★ 交付主体（订单点名 ops/deploy/rollback.sh）
├── deploy-yml.sh                # deploy.yml 的脚本形演示（与 rollback.sh 共用 common.sh）
├── common.sh                    # 共享函数原（smoke/notify/per-node 流程；两边对齐、防漂移）
├── migration_lint.py            # Alembic 只加不删 CI 护栏
└── migration_exceptions.txt     # 例外白名单（例外审批单的执行产物）

.github/workflows/rollback.yml   # workflow_dispatch 手动触发配置（订单点名）
docs/MIGRATION_COMPATIBILITY.md  # ★ 迁移兼容约定（AC4 / 订单【本单范围】③点名）
state/test.json                  # 环境状态（current/previous/migration_reversible/...）
state/snapshots/                 # 部署前环境快照（config 回退来源）

app/server.py                    # 演示后端：GET /readyz 按 version.json 返 200/500
app/versions/<tag>/version.json  # 镜像桩（v1.2.3/v1.2.4/v1.3.0/v1.3.1-broken）
drill/run_drill.sh               # ★ 演练链编排（/readyz-500 全自动回滚生成 AC1 证据）
drill/nodes/<n>/node.conf        # 每个节点的端口配置（桩）
tests/fixtures/migrations_{clean,dirty}/  # lint 正反夹具

evidence/                        # ★ 真实运行证据（AC1/AC2/AC3/AC4 + 范围句③）
verification_log.md              # 验证命令实录（环境 + 原始输出 + AC 映射）
verify_gates.py                  # 机械闸 G1-G4：把 4 条 AC 转为 exit code
README.md                        # 本文
```

## 运行前提

- **bash + curl + Python 3.11+**；Windows MINGW64 / macOS / Linux 均可
- 无外部服务依赖：JDK/Docker/真实 K8s 不需要
- 可选：`OPS_WEBHOOK_URL`（通知 webhook，缺省只写日志）、`PGHOST`/`PGUSER`/`PGPASSWORD`（如设了，备份用真实 `pg_dump -Fc`）
- 生产部署时把 `drill/nodes/<n>/current` 换成真实镜像根目录；`app/versions` 换成真实 registry

## running tests

```bash
# lint 正反夹具（不依赖外部）
python ops/deploy/migration_lint.py tests/fixtures/migrations_clean     # rc=0
python ops/deploy/migration_lint.py tests/fixtures/migrations_dirty     # rc=1

# 演练（/readyz 500 故障版本全自动回滚，生成 evidence/drill_log_*.md）
bash drill/run_drill.sh evidence/drill_log_$(date -u +%Y-%m-%d).md

# 机械闸验收（把 AC1-4 收敛为退出码）
python verify_gates.py
```

## 演练（订单点名"test 环境 /readyz 500 故障版本"）

`drill/run_drill.sh` 做完整链路并落原始日志到 `evidence/drill_log_<日期>.md`：

1. 把 `state/test.json` 重置回基线（current=v1.2.4 / previous=v1.2.3）
2. 把两个节点切到 v1.2.4（基线绿）
3. 跑 `deploy-yml.sh --env test --tag v1.2.4` 基线部署 → 成功
4. 跑 `deploy-yml.sh --env test --tag v1.3.1-broken` → /readyz 持续 500 → deploy FAILED → **自动调用 rollback.sh**
5. rollback.sh 把节点从 v1.3.1-broken 回滚到 previous_tag = v1.2.4
6. 跑与部署完全一致的冒烟套件 → ALL PASS
7. 更新 state.json（current=v1.2.4 / previous=v1.3.1-broken）并打运维通知

演练日志示例（真实运行，2026-12-03）：
- 节点 1 回滚耗时：12 秒（drain → switch → reattach → health check OK）
- 节点 2 回滚耗时：13 秒
- 全程远低于 ≤ 3 分钟/节点（**AC3 合规**）

## 凭据与环境变量的处理

一切配置从环境变量读（订单【统一技术约定】），本仓只有**虚构占位**：

| 变量 | 用途 | 缺省行为 |
|---|---|---|
| `OPS_WEBHOOK_URL` | 运维通知 webhook | 仅打日志行，不发请求 |
| `PGHOST`/`PGUSER`/`PGPASSWORD` | 备份时真实 `pg_dump` | 缺省时落 manifest 占位（命令仍打印使审计可见） |
| `MIGRATION_LINT_EXCEPTIONS` | 自定义例外白名单路径 | 默认 `ops/deploy/migration_exceptions.txt` |

**禁止**把真实凭据/客户名写进代码或 state。`state/test.json` 中的 `pre_deploy_cred_stage`/`alembic_revision` 全是虚构字符串，没接任何真实 secret manager。

## 已知限制

- 演练的"节点"用本地 Python `http.server` 起停模拟（订单【依赖】"可先用接口桩或 mock"）；切到真实 K8s 集群时替换 `common.sh` 里的 `node_start/node_drain/node_switch_image/node_health_check` 四个函数，**`rollback.sh` 主流程不改一行**
- `migration_lint.py` 只看 `upgrade()` 体；`downgrade()` 函数自身允许含 DROP（降级本来就是用来删的，"只加不删"约束的是**向前迁移**）
- DB 显式降级（四闸路径）需要真实 Alembic 仓与 PG 连接；本仓演示 stop 在未触碰真实 DB 之前的"闸门被忽略"路径（见 `evidence/run_with_flag_but_not_reversible.md`）
- 演练日志耗时**以本机（Windows MINGW64+cygwin）实测为准**；生产环境实际会更低

## 交付与验证入口

- 验证实录：`verification_log.md`
- AC 证据汇总：`evidence/`
- 机械闸：`verify_gates.py`
- 迁移约定：`docs/MIGRATION_COMPATIBILITY.md`
