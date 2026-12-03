#!/usr/bin/env python3
"""ops/deploy/migration_lint.py — CI lint for the add-only migration policy.

Any NEW migration file whose upgrade() performs a destructive operation
(forbidden tokens below) fails the lint, unless that file is listed in the
exception file (path given by MIGRATION_LINT_EXCEPTIONS, default
ops/deploy/migration_exceptions.txt — one relative path per line, '#'
comments allowed), which represents a granted exception approval.

Usage:
  python ops/deploy/migration_lint.py <alembic_versions_dir>
Exit 0 = all new migrations conform; 1 = violations found.
"""
from __future__ import annotations

import os
import re
import sys
from pathlib import Path

FORBIDDEN = [
    (re.compile(r"\bop\.drop_table\s*\(", re.I), "op.drop_table"),
    (re.compile(r"\bop\.drop_column\s*\(", re.I), "op.drop_column"),
    (re.compile(r"\bop\.drop_index\s*\(", re.I), "op.drop_index"),
    (re.compile(r"\bop\.rename_table\s*\(", re.I), "op.rename_table (use add-then-remove across two releases)"),
    (re.compile(r"\bALTER\s+COLUMN\b[^;]*\bTYPE\b", re.I | re.S), "raw ALTER COLUMN ... TYPE (type narrowing/data rewrite)"),
    (re.compile(r"\bDROP\s+(TABLE|COLUMN|INDEX)\b", re.I), "raw DROP in op.execute"),
]

REVISION_RE = re.compile(r"^revision\s*=\s*['\"]([^'\"]+)['\"]", re.M)
DOWN_RE = re.compile(r"^down_revision\s*=\s*['\"]([^'\"]+)['\"]", re.M)

MARKER_UPGRADE = re.compile(r"def\s+upgrade\s*\(")
MARKER_DOWNGRADE = re.compile(r"def\s+downgrade\s*\(")


def _upgrade_section(text: str) -> str:
    up = MARKER_UPGRADE.search(text)
    if not up:
        return ""
    down = MARKER_DOWNGRADE.search(text, up.end())
    return text[up.start(): down.start() if down else len(text)]


def load_exceptions(repo_root: Path) -> set[str]:
    path = Path(os.environ.get("MIGRATION_LINT_EXCEPTIONS", repo_root / "ops/deploy/migration_exceptions.txt"))
    if not path.is_file():
        return set()
    out = set()
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            out.add(line)
    return out


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    versions = Path(sys.argv[1])
    if not versions.is_dir():
        print(f"error: not a directory: {versions}")
        return 2

    repo_root = Path(__file__).resolve().parents[2]
    exceptions = load_exceptions(repo_root)
    failures = 0
    checked = 0

    for mig in sorted(versions.glob("*.py")):
        checked += 1
        text = mig.read_text(encoding="utf-8")
        body = _upgrade_section(text)
        hits = [(name, pat) for pat, name in FORBIDDEN if pat.search(body)]
        mig = mig.resolve()
        try:
            rel = mig.relative_to(repo_root).as_posix()
        except ValueError:
            # outside the repo (test fixtures): rank by parent dir then name
            rel = f"{mig.parent.name}/{mig.name}"
        if hits and rel in exceptions:
            print(f"[allowed-by-exception] {rel}: {', '.join(n for n, _ in hits)}")
            continue
        if hits:
            failures += 1
            rev = (REVISION_RE.search(text) or [None, "?"])[1]
            print(f"[FAIL] {rel} (revision {rev}): destructive op(s): {', '.join(n for n, _ in hits)}")
        else:
            print(f"[pass] {rel}")

    print(f"---\nchecked={checked} failures={failures}")
    if failures:
        print("add-only migration policy violated; seek an exception approval or split into expand-then-contract releases.")
        return 1
    print("all migrations conform to the add-only policy.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
