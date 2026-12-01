#!/usr/bin/env python3
"""Переименовать интерфейс `Any` в `Dyn` во всём пакете.

Причина: vlib-модуль `encoding.binary` (подтягивается любым `import crypto.*`)
объявляет `type Any = int | ...`, и V 0.5.2 после этого разрешает касты `Any(x)`
в ЧУЖОМ типе (`binary__Any`) — пакет перестаёт компилироваться с
`C error: incompatible type for argument ...`. Имя `Dyn` в vlib не занято.

Использование: python3 scripts/rename_any.py [--check]
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TARGETS = sorted(ROOT.glob("vanadium/**/*.v")) + [
    ROOT / "docs" / "porting-guide.md",
    ROOT / "docs" / "agent-brief.md",
]
PATTERN = re.compile(r"\bAny\b")

def main() -> int:
    check = "--check" in sys.argv
    total = 0
    for path in TARGETS:
        if not path.exists():
            continue
        text = path.read_text(encoding="utf-8")
        new, count = PATTERN.subn("Dyn", text)
        if count:
            total += count
            print(f"{path.relative_to(ROOT)}: {count}")
            if not check:
                path.write_text(new, encoding="utf-8")
    print(f"всего замен: {total}{' (проверка)' if check else ''}")
    return 0

if __name__ == "__main__":
    sys.exit(main())
