#!/usr/bin/env python3
"""Строит граф зависимостей src/ референса MoleculerJS и упорядочивает файлы
от наименее связанных к наиболее связанным.

Выход: docs/dependency-levels.md — таблица уровней (tiers).
"""
import re
import sys
from pathlib import Path

REF = Path("references/moleculer/src")
OUT = Path("docs/dependency-levels.md")

REQ = re.compile(r"""require\(\s*['"]([^'"]+)['"]\s*\)""")
IMPORT = re.compile(r"""^\s*import\s+(?:[\w{},*\s]+\s+from\s+)?['"]([^'"]+)['"]""", re.M)


def js_files():
    return sorted(p for p in REF.rglob("*.js"))


def resolve(src: Path, spec: str):
    if not spec.startswith("."):
        return None  # внешний пакет
    base = (src.parent / spec).resolve()
    for cand in (base.with_suffix(".js"), base / "index.js", base):
        if cand.suffix == ".js" and cand.is_file():
            return cand
    return None


def main():
    files = js_files()
    rel = {f.resolve(): f.relative_to(REF).as_posix() for f in files}
    deps = {}
    rdeps = {rel[f.resolve()]: set() for f in files}
    for f in files:
        name = rel[f.resolve()]
        text = f.read_text(errors="replace")
        specs = REQ.findall(text) + IMPORT.findall(text)
        d = set()
        for s in specs:
            t = resolve(f, s)
            if t and t.resolve() in rel:
                d.add(rel[t.resolve()])
        deps[name] = d
        for t in d:
            rdeps[t].add(name)

    # SCC (Тарьян)
    index = {}
    low = {}
    stack = []
    onstack = set()
    sccs = []
    counter = [0]

    def strong(v):
        index[v] = low[v] = counter[0]
        counter[0] += 1
        stack.append(v)
        onstack.add(v)
        for w in deps[v]:
            if w not in index:
                strong(w)
                low[v] = min(low[v], low[w])
            elif w in onstack:
                low[v] = min(low[v], index[w])
        if low[v] == index[v]:
            comp = []
            while True:
                w = stack.pop()
                onstack.discard(w)
                comp.append(w)
                if w == v:
                    break
            sccs.append(sorted(comp))

    sys.setrecursionlimit(10000)
    for v in sorted(deps):
        if v not in index:
            strong(v)

    comp_of = {}
    for i, c in enumerate(sccs):
        for v in c:
            comp_of[v] = i
    cdeps = {i: set() for i in range(len(sccs))}
    for v, ds in deps.items():
        for d in ds:
            if comp_of[v] != comp_of[d]:
                cdeps[comp_of[v]].add(comp_of[d])

    # Уровни: лист = 0, иначе 1 + max(уровень зависимостей)
    level = {}

    def lvl(i, seen=()):
        if i in level:
            return level[i]
        if i in seen:
            return 0
        if not cdeps[i]:
            level[i] = 0
        else:
            level[i] = 1 + max(lvl(d, seen + (i,)) for d in cdeps[i])
        return level[i]

    for i in range(len(sccs)):
        lvl(i)

    tiers = {}
    for v in deps:
        tiers.setdefault(level[comp_of[v]], []).append(v)

    lines = []
    total = sum(1 for _ in files)
    lines.append("# План переноса MoleculerJS → Vanadium\n")
    lines.append(f"Файлов в `src/` референса: **{total}**; компонент сильной связности: **{len(sccs)}**.\n")
    lines.append("Уровень 0 — файлы, не зависящие ни от одного другого файла репозитория (только от внешних пакетов и `node:*`).\n")
    lines.append("Каждый следующий уровень зависит только от предыдущих. Переносим строго по уровням.\n")
    for t in sorted(tiers):
        names = tiers[t]
        lines.append(f"\n## Уровень {t} — {len(names)} файл(ов)\n")
        lines.append("| файл | строк | зависит от (внутри src/) | используется в |")
        lines.append("| --- | --- | --- | --- |")
        for n in sorted(names):
            f = REF / n
            nlines = len(f.read_text(errors="replace").splitlines())
            d = ", ".join(f"`{x}`" for x in sorted(deps[n])) or "—"
            r = ", ".join(f"`{x}`" for x in sorted(rdeps[n])) or "—"
            if len(d) > 300:
                d = d[:300] + "…"
            if len(r) > 300:
                r = r[:300] + "…"
            lines.append(f"| `{n}` | {nlines} | {d} | {r} |")
        cyc = [c for c in sccs if len(c) > 1 and level[comp_of[c[0]]] == t]
        if cyc:
            lines.append("\nЦиклы на этом уровне: " + "; ".join(" ↔ ".join(f"`{x}`" for x in c) for c in cyc))
    OUT.parent.mkdir(exist_ok=True)
    OUT.write_text("\n".join(lines) + "\n")
    print(f"OK: {OUT} ({len(tiers)} уровней)")
    for t in sorted(tiers):
        print(f"  уровень {t}: {len(tiers[t])} файлов")


if __name__ == "__main__":
    main()
