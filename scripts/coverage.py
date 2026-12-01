#!/usr/bin/env python3
"""Покрытие переноса: какие JS-файлы MoleculerJS уже имеют V-аналог.

Имя V-файла = путь JS относительно src/ с заменой '/' на '_' и '.js' на '.v'
(см. docs/porting-guide.md). Файл считается перенесённым, если V-файл существует
и содержит больше одной строки (заглушка-заготовка не считается).

Использование:
    python3 scripts/coverage.py            # сводка + список остатка
    python3 scripts/coverage.py --missing  # только остаток, по уровням
    python3 scripts/coverage.py --list     # все файлы со статусом
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
JS_SRC = ROOT / "references" / "moleculer" / "src"
V_DIR = ROOT / "vanadium"
LEVELS_DOC = ROOT / "docs" / "dependency-levels.md"


def v_name(rel: Path) -> str:
    return str(rel).replace(".js", ".v").replace("/", "_").replace("-", "_")


def js_files() -> list[Path]:
    return sorted(p.relative_to(JS_SRC) for p in JS_SRC.rglob("*.js"))


def v_candidates(rel: Path) -> list[str]:
    """Возможные имена V-файла для JS-пути.

    Основное — `a/b-c.js` → `a_b_c.v`. Дополнительно допускается свёрнутая
    форма для вложенных каталогов с тем же именем: `transporters/tcp/tcp-writer.js`
    → `transporters_tcp_writer.v` (дубль `tcp_tcp` схлопывается).
    """
    primary = v_name(rel)
    parts = primary.split("_")
    alt: list[str] = []
    for i in range(len(parts) - 1):
        if parts[i] == parts[i + 1]:
            alt.append("_".join(parts[: i + 1] + parts[i + 2 :]))
    return [primary, *alt]


def v_lookup(name: str) -> Path | None:
    """Найти V-файл по имени: сначала в корне пакета, затем в подпакетах.

    После разбиения на подпакеты (`vanadium/core`, `vanadium/mid`, `vanadium/top`)
    файлы лежат во вложенных каталогах, поэтому поиск рекурсивный.
    """
    direct = V_DIR / name
    if direct.exists():
        return direct
    matches = sorted(V_DIR.rglob(name))
    return matches[0] if matches else None


def is_done(name: str) -> bool:
    path = v_lookup(name)
    if path is None:
        return False
    try:
        text = path.read_text(encoding="utf-8")
    except OSError:
        return False
    meaningful = [ln for ln in text.splitlines() if ln.strip() and not ln.strip().startswith("//")]
    return len(meaningful) > 1


def levels() -> dict[str, int]:
    """Уровень файла из docs/dependency-levels.md (0, если не найден)."""
    result: dict[str, int] = {}
    if not LEVELS_DOC.exists():
        return result
    current = -1
    for line in LEVELS_DOC.read_text(encoding="utf-8").splitlines():
        m = re.match(r"## Уровень (\d+)", line)
        if m:
            current = int(m.group(1))
            continue
        m = re.match(r"\| `([^`]+\.js)`", line)
        if m and current >= 0:
            result[m.group(1)] = current
    return result


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--missing", action="store_true", help="только остаток")
    ap.add_argument("--list", action="store_true", help="все файлы со статусом")
    args = ap.parse_args()

    if not JS_SRC.exists():
        print(f"нет клона референса: {JS_SRC}", file=sys.stderr)
        print("выполни: git clone https://github.com/moleculerjs/moleculer references/moleculer", file=sys.stderr)
        return 2

    files = js_files()
    lvl = levels()
    done, missing = [], []
    for rel in files:
        (done if any(is_done(c) for c in v_candidates(rel)) else missing).append(rel)

    if args.list:
        for rel in files:
            mark = "✓" if rel in done else "·"
            print(f"{mark} L{lvl.get(str(rel), '?'):>2} {rel}")
    elif args.missing:
        for rel in sorted(missing, key=lambda r: (lvl.get(str(r), 99), str(r))):
            print(f"L{lvl.get(str(rel), '?'):>2} {rel}")
    else:
        total = len(files)
        pct = 100.0 * len(done) / total if total else 0.0
        print(f"JS-файлов: {total}; перенесено: {len(done)} ({pct:.1f}%); осталось: {len(missing)}")
        by_level: dict[int, list[int]] = {}
        for rel in files:
            level = lvl.get(str(rel), 99)
            stat = by_level.setdefault(level, [0, 0])
            stat[0] += 1
            if rel in done:
                stat[1] += 1
        for level in sorted(by_level):
            allc, donec = by_level[level]
            print(f"  уровень {level:>2}: {donec:>3}/{allc:<3} готово")
        if missing:
            print("\nБлижайшие (по уровню):")
            for rel in sorted(missing, key=lambda r: (lvl.get(str(r), 99), str(r)))[:15]:
                print(f"  L{lvl.get(str(rel), '?'):>2} {rel}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
