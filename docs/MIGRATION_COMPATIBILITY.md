# 迁移兼容约定（Add-only Migration Covenant）

适用：`ops/deploy/rollback.sh` 的 DB 章节；本会员空间平台全部 Alembic 向后迁移（仓内 `alembic/versions/*.py`，下单后按工单【依赖】由客户仓归位）。

## 1. 原则：默认不降级

回滚脚本 `rollback.sh` **默认不执行任何 `alembic downgrade`**。理由：新一代 schema 是旧代码的**超集**，回滚代码版本不影响已提交的表结构。这是"_expand-and-contract_"（先扩张、后收缩）发布模式的标准实践。

```
rollback.sh 默认路径（无 --with-db-downgrade）
  → 打印 skip 行：
    [skip] no --with-db-downgrade — add-only migration policy: older code <tag> runs on the newer schema
    → alembic downgrade 调用次数 = 0
```

证据：`evidence/run_manual_nodowngrade.md`（手动回滚中 step3 的 skip 行，`alembic downgrade` 全文件只出现 1 处，就是这句 skip 日志）。

## 2. 只加不删的写法约束

所有新迁移只能做以下**加性**操作：

| 允许 | 说明 |
|---|---|
| `op.create_table()` | 新增表 |
| `op.add_column()` 带 `nullable=True` 或 `server_default` | 新增列，**禁 NOT NULL 无默认值**（会强制重写全表） |
| `op.create_index()` | 新增索引（并发方式按基线） |
| 类型**加宽**（如 `String(50) → String(200)`）且列类型无关联索引前缀 | 加宽不加锁 |
| `op.execute()` 内含上述加性 DDL | 允许 |

**禁止**（CI lint 拦截，见 §4）：
- `op.drop_table()` / `op.drop_column()` / `op.drop_index()`
- `op.rename_table()` / `op.rename_column()`
- 原生 `ALTER COLUMN ... TYPE` 到更窄类型或强制重写
- `op.execute()` 内出现 `DROP TABLE/COLUMN/INDEX`

## 3. 改名策略：两发布先加后删（expand-then-contract）

任何"重命名"必须拆两次发布：

- **Release N**（扩张）：新增目标列/表，应用同时写旧 + 新字段，读新字段；旧字段保留
- **Release N+1**（收缩）：确认无消费者后，从应用删除旧字段引用；删除性迁移仅在此时提交

**禁止**在同一迁移里 drop 旧列 add 新列 = 改名。这违反只加不删，并对未滚动完成的旧版本造成立刻的服务中断。

## 4. CI 护栏：migration_lint.py

`ops/deploy/migration_lint.py <alembic_versions_dir>` 检查新迁移的 `upgrade()` 体：

- 只匹配 `def upgrade()` 起、`def downgrade()` 止的段落（`downgrade()` 函数体不参与判定——`downgrade()` 本身就是用来 drop 的）
- 命中禁止操作 → `[FAIL]`，输出按迁移文件名+revision 清单返回 1
- 全通过 → 0

提供**例外白名单** `ops/deploy/migration_exceptions.txt`（每行一个仓内相对路径）。列入即记 `[allowed-by-exception]`，必须配套例外审批（见 §5）。

夹具证明：`tests/fixtures/migrations_clean/`（1 个加性迁移 → 过）、`tests/fixtures/migrations_dirty/`（drop_table/drop_column/rename_table → 全 FAIL）。运行实录：

```
python ops/deploy/migration_lint.py tests/fixtures/migrations_clean
[pass] tests/fixtures/migrations_clean/20261201_a1b2c3_add_member_tags.py
---
checked=1 failures=0
all migrations conform to the add-only policy.
rc=0

python ops/deploy/migration_lint.py tests/fixtures/migrations_dirty
[FAIL] tests/fixtures/migrations_dirty/20261202_d4e5f6_drop_legacy_orders.py (revision d4e5f6): destructive op(s): op.drop_table, op.drop_column
[FAIL] tests/fixtures/migrations_dirty/20261203_g7h8i9_rename_members.py (revision g7h8i9): destructive op(s): op.rename_table (use add-then-remove across two releases)
---
checked=2 failures=2
add-only migration policy violated; seek an exception approval or split into expand-then-contract releases.
rc=1
```

## 5. 例外审批流程

破坏性变更/真降级需求**只能在例外审批单齐备时执行**。审批模板：

| 字段 | 必填说明 |
|---|---|
| 迁移 revision + 路径 | 例：`d4e5f6` `alembic/versions/20261202_d4e5f6_xxx.py` |
| 业务动机 | 为什么必须 drop/rename，为什么 expand-then-contract 不够 |
| 影响评估 | 仍在读旧结构的服务列表、回滚预案 |
| 回滚数据兜底 | 手动备份快照路径 + 恢复时长估计 |
| 审批人 | 平台核心团队**签字**（工单评论或审批链接） |
| 执行窗口 | 预期执行 UTC 时间窗 |

**例外白名单更新**：审批通过后，把迁移仓内相对路径加进 `ops/deploy/migration_exceptions.txt` 并提交 CI。lint 输出 `[allowed-by-exception]` 即视为保留审计痕迹。

## 6. rollback.sh 的"显式降级"四闸

即使例外审批通过，`rollback.sh` 仍把降级当作**高危动作**，四道闸**全部**通过才会执行 `alembic downgrade`：

```
闸门 1  migration_reversible=true      （state/{env}.json 中由迁移作者声明，如被改造者 destroy 的列回不来，migrate 作者应置 false）
闸门 2  操作者显式 --with-db-downgrade     （CLI flag，默认关闭）
闸门 3  fresh manual backup            （PGHOST 设定→真实 pg_dump；未设定→manifest 占位文件仍带 revision/ts 留痕；备份不存在/为空 → die）
闸门 4  second confirmation            （交互模式：输入 env 名；workflow 模式（--auto）记录被跳过到日志）
```

任一闸门不过：

- `reversible=false` 且传 flag → `IGNORED` 行打日志（证据见 `evidence/run_with_flag_but_not_reversible.md`），rc=0
- 迁移 revision 字段空 → `ABORT` 行 + `ROLLBACK_FAILED=1`，rc=1
- 备份文件不存在/为空 → 直接 `die`（绝不先 downgrade 后备份）

## 7. 证据锚点（本仓）

| AC / 范围句 | 证据文件 |
|---|---|
| AC2 未传 flag 降级 0 次 | `evidence/run_manual_nodowngrade.md` |
| 范围句 ③ 显式 flag + 非可逆被忽略 | `evidence/run_with_flag_but_not_reversible.md` |
| Lint 行为 | `ops/deploy/migration_lint.py` + `tests/fixtures/migrations_{clean,dirty}/` |
| 本约定本身 | `docs/MIGRATION_COMPATIBILITY.md` |
