# -*- coding: utf-8 -*-
"""tests/test_exec_selftest.py — AC1/AC3 核心回滚流程的离线可执行自测。

不是读日志断言，而是**真实执行**：bash 驱动 common.sh 的 node_start/drain/
switch/reattach/health_check，对真实 Python HTTPServer 进程完成一次
"摘除→切换镜像→挂回→健康检查(真实 GET /readyz)"，断言最终探活 200。
跑一次约 10-20 秒（真实进程启动+健康检查）。
"""
from __future__ import annotations

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "tests" / "run_exec_selftest.sh"


def test_rollback_core_flow_executes_and_recovers() -> None:
    assert SCRIPT.is_file(), f"missing {SCRIPT}"
    proc = subprocess.run(
        ["bash", str(SCRIPT)],
        capture_output=True,
        text=True,
        timeout=180,
        cwd=str(ROOT),
    )
    out = (proc.stdout or "") + (proc.stderr or "")
    # transcript sanity: the real flow ran through all four stages
    assert "drained (process stopped, weight 0)" in out, out[-2000:]
    assert "image -> v1.2.4" in out, out[-2000:]
    assert "re-attached (process up, weight 1)" in out, out[-2000:]
    assert "health check OK (GET /readyz 200)" in out, out[-2000:]
    assert "selftest PASS" in out, out[-2000:]
    assert proc.returncode == 0, f"rc={proc.returncode}\n{out[-2000:]}"


if __name__ == "__main__":
    sys.exit(0 if test_rollback_core_flow_executes_and_recovers() is None else 1)
