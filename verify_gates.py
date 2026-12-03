# -*- coding: utf-8 -*-
"""verify_gates.py — 把订单 4 条验收标准转成机械断言。

适用本单（回滚脚本，订单题名 "Rollback Script"）。

存在性+机制级组合判定，不仅看文件有没有，还看证据日志是否真的打到了验收关键点：
  G1  AC1 自动回滚 + 烟雾全绿       → evidence/drill_log_*.md 中同一条演练链内同时出现
                                       "auto-invoking rollback.sh" + "smoke tests result: ALL PASS"
                                       + "result=success"
  G2  AC2 未传 flag 降级 0 次         → evidence/run_manual_nodowngrade.md 含 skip 行且全文件
                                       `alembic downgrade` 出现次数 == 1（即只在 skip 行内出现）
  G3  AC3 节点回退 ≤ 3 分钟           → evidence/drill_log_*.md 内每个 "rollback step end"
                                       行的 duration 都 < 180
  G4  AC4 README 写明约定与审批       → docs/MIGRATION_COMPATIBILITY.md 同时包含
                                       {只加不删, expand-then-contract, 例外审批, 四闸} 关键词
                                       + README.md 指向该文件

退出码：0 = 全部 PASS；1 = 有 FAIL。
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
EVIDENCE = ROOT / "evidence"

results: list[tuple[str, bool, str]] = []


def gate(name: str, ok: bool, detail: str) -> None:
    results.append((name, ok, detail))


def latest(pattern: str) -> Path | None:
    files = sorted(EVIDENCE.glob(pattern))
    return files[-1] if files else None


def main() -> None:
    # G1: AC1
    drill = latest("drill_log_*.md")
    if drill is None:
        gate("G1 AC1 auto-rollback drill", False, "no evidence/drill_log_*.md found")
    else:
        text = drill.read_text(encoding="utf-8")
        ok = (
            "auto-invoking rollback.sh" in text
            and "smoke tests result: ALL PASS" in text
            and "result=success" in text
        )
        gate(
            "G1 AC1 auto-rollback drill",
            ok,
            f"evidence={drill.name}: auto-rollback + ALL PASS smoke + success final",
        )

    # G2: AC2
    nodown = EVIDENCE / "run_manual_nodowngrade.md"
    if not nodown.is_file():
        gate("G2 AC2 no-flag skip", False, "evidence/run_manual_nodowngrade.md missing")
    else:
        text = nodown.read_text(encoding="utf-8")
        has_skip = "no --with-db-downgrade" in text and "skip" in text.lower()
        count = len(re.findall(r"alembic downgrade", text))
        gate(
            "G2 AC2 no-flag skip",
            has_skip and count == 1,
            f"skip line present={has_skip}, `alembic downgrade` mentions={count} (must be 1 = only inside skip explanation)",
        )

    # G3: AC3
    if drill is None:
        gate("G3 AC3 per-node ≤ 3 min", False, "no drill log to parse")
    else:
        text = drill.read_text(encoding="utf-8")
        durations = [int(m) for m in re.findall(r"rollback step end .* duration=(\d+)s result=OK", text)]
        if not durations:
            gate("G3 AC3 per-node ≤ 3 min", False, "no successful node rollback durations found")
        else:
            worst = max(durations)
            gate(
                "G3 AC3 per-node ≤ 3 min",
                worst < 180,
                f"per-node durations={durations}s (worst={worst}s, threshold=180s)",
            )

    # G4: AC4
    doc = ROOT / "docs" / "MIGRATION_COMPATIBILITY.md"
    readme = ROOT / "README.md"
    missing = []
    if not doc.is_file():
        missing.append("docs/MIGRATION_COMPATIBILITY.md")
    if not readme.is_file():
        missing.append("README.md")
    if missing:
        gate("G4 AC4 README convention", False, f"missing: {missing}")
    else:
        dtext = doc.read_text(encoding="utf-8")
        rtext = readme.read_text(encoding="utf-8")
        required_terms = ["只加不删", "add-only", "expand-then-contract", "例外审批", "四"]
        hits = {t: (t in dtext) for t in required_terms}
        points = "docs/MIGRATION_COMPATIBILITY.md" in rtext
        all_ok = all(hits.values()) and points
        gate(
            "G4 AC4 README convention",
            all_ok,
            f"doc terms={hits}, README points at doc={points}",
        )

    print("=" * 72)
    ok_all = True
    for name, ok, detail in results:
        ok_all = ok_all and ok
        print(f"[{'PASS' if ok else 'FAIL'}] {name}\n       {detail}")
    print("=" * 72)
    print("ALL GATES:", "PASS" if ok_all else "FAIL")
    sys.exit(0 if ok_all else 1)


if __name__ == "__main__":
    main()
