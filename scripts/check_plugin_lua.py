#!/usr/bin/env python3
"""Static checks for knittingchart.koplugin Lua sources (no KOReader runtime)."""

from __future__ import annotations

import re
import sys
from pathlib import Path

PLUGIN = Path(__file__).resolve().parent.parent / "knittingchart.koplugin"

FORBIDDEN = [
    (re.compile(r">>"), "C-style shift >> (use bit.rshift)"),
    (re.compile(r"&\s*1\b"), "C-style & (use bit.band)"),
    (re.compile(r"Widget\.init\s*\("), "Widget.init does not exist in KOReader"),
]


def check_file(path: Path) -> list[str]:
    text = path.read_text(encoding="utf-8")
    issues: list[str] = []
    for rx, msg in FORBIDDEN:
        for m in rx.finditer(text):
            line = text.count("\n", 0, m.start()) + 1
            issues.append(f"{path.name}:{line}: {msg}")
    lines = text.splitlines()
    for i, line in enumerate(lines, start=1):
        stripped = line.strip()
        if stripped == "}," and i > 1:
            prev = lines[i - 2].strip()
            if prev.startswith("self:") or prev.startswith("fn()") or prev == "fn()":
                issues.append(
                    f"{path.name}:{i}: suspicious '}},' after function body (use 'end,')"
                )
    return issues


def main() -> int:
    issues: list[str] = []
    for path in sorted(PLUGIN.glob("*.lua")):
        issues.extend(check_file(path))
    if issues:
        print("Plugin Lua check failed:")
        for item in issues:
            print(f"  - {item}")
        return 1
    print("Plugin Lua check OK:", len(list(PLUGIN.glob("*.lua"))), "files")
    return 0


if __name__ == "__main__":
    sys.exit(main())
