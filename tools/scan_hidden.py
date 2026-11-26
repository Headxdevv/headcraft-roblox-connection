"""Sucht unsichtbare/steuernde Unicode-Zeichen und verdächtige Links in Projektdateien.

Unsichtbare Zeichen (Zero-Width, Bidi-Steuerzeichen, BOM mitten im Text) können versteckte
Nachrichten oder "Trojan Source"-Manipulationen enthalten. Aufruf: python tools/scan_hidden.py
Exit-Code 1, wenn etwas gefunden wurde.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SKIP_DIRS = {"dist", "logs", ".git"}
EXTS = {".luau", ".lua", ".md", ".py", ".ps1", ".json"}
HIDDEN = re.compile("[​-‏⁠-⁤‪-‮⁦-⁩﻿­᠎]")
SUSPICIOUS = re.compile(r"discord\.gg|jailbreak|ojail|loadstring|getfenv|setfenv|require\(\s*\d{5,}", re.I)


def main() -> int:
    found = False
    for path in ROOT.rglob("*"):
        if not path.is_file() or path.suffix not in EXTS or SKIP_DIRS & set(path.relative_to(ROOT).parts):
            continue
        if path.name == "scan_hidden.py":
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        rel = path.relative_to(ROOT).as_posix()
        for lineno, line in enumerate(text.splitlines(), 1):
            hidden = HIDDEN.findall(line.lstrip("﻿") if lineno == 1 else line)
            if hidden:
                found = True
                codes = sorted({f"U+{ord(c):04X}" for c in hidden})
                print(f"HIDDEN {rel}:{lineno}  {len(hidden)}x {','.join(codes)}")
            m = SUSPICIOUS.search(line)
            if m:
                found = True
                print(f"SUSPICIOUS {rel}:{lineno}  {m.group(0)!r}: {line.strip()[:120]}")
    if not found:
        print("Keine unsichtbaren Zeichen oder verdächtigen Muster gefunden.")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
