#!/usr/bin/env python3
"""Каталог тестовых кейсов MoleculerJS → задача паритета Volfram.

Разбирает `references/moleculer/test/{unit,integration}/**/*.spec.js` и выдаёт
машиночитаемый каталог всех кейсов (`describe`/`it`) с устойчивыми id.

Использование:
    python3 scripts/gen_test_catalog.py            # перегенерировать docs/test-cases.json/.md
    python3 scripts/gen_test_catalog.py --check    # упасть, если каталог устарел

Каталог — вход для scripts/check_test_parity.py: каждый кейс должен быть либо
покрыт V-тестом с маркером `// case: <id>`, либо внесён в
docs/test-parity-exemptions.json с причиной.
"""

import bisect
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REF = os.path.join(ROOT, "references", "moleculer", "test")
OUT_JSON = os.path.join(ROOT, "docs", "test-cases.json")
OUT_MD = os.path.join(ROOT, "docs", "test-cases.md")

GROUPS = ["unit", "integration"]

# `describe(`, `it(`, `test(` и модификаторы `.each/.skip/.only/.todo/.concurrent`
CALL_RE = re.compile(
    r"(?<![\w$.])(describe|it|test)\s*(?:\.\s*(each|skip|only|todo|concurrent|failing)\b[^()]*)?\s*\("
)


def mask_js(src: str) -> str:
    """Заменяет содержимое строк/шаблонов/комментариев пробелами, сохраняя позиции."""
    out = list(src)
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        if c == "/" and i + 1 < n and src[i + 1] == "/":
            j = src.find("\n", i)
            j = n if j < 0 else j
            for k in range(i, j):
                out[k] = " "
            i = j
        elif c == "/" and i + 1 < n and src[i + 1] == "*":
            j = src.find("*/", i + 2)
            j = n if j < 0 else j + 2
            for k in range(i, j):
                if out[k] != "\n":
                    out[k] = " "
            i = j
        elif c in "'\"`":
            q = c
            j = i + 1
            while j < n:
                if src[j] == "\\":
                    j += 2
                    continue
                if src[j] == q:
                    j += 1
                    break
                j += 1
            for k in range(i + 1, max(i + 1, j - 1)):
                if out[k] != "\n":
                    out[k] = " "
            i = j
        else:
            i += 1
    return "".join(out)


def slug(text: str) -> str:
    text = text.lower()
    text = re.sub(r"[^a-z0-9]+", "-", text)
    return text.strip("-")[:60] or "case"


def read_string(src: str, pos: int) -> str:
    """Читает строковый литерал, начиная с кавычки в позиции pos."""
    q = src[pos]
    i = pos + 1
    buf = []
    while i < len(src):
        c = src[i]
        if c == "\\" and i + 1 < len(src):
            buf.append(src[i + 1])
            i += 2
            continue
        if c == q:
            break
        buf.append(c)
        i += 1
    return "".join(buf)


def matching_paren(masked: str, open_pos: int) -> int:
    depth = 0
    for i in range(open_pos, len(masked)):
        c = masked[i]
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return i
    return -1


def parse_file(path: str, rel: str) -> list:
    src = open(path, encoding="utf8", errors="replace").read()
    masked = mask_js(src)

    # Глубина фигурных скобок в каждой позиции (по masked-тексту).
    depth = [0] * (len(masked) + 1)
    d = 0
    for i, c in enumerate(masked):
        depth[i] = d
        if c == "{":
            d += 1
        elif c == "}":
            d = max(0, d - 1)
    depth[len(masked)] = d

    newlines = [i for i, c in enumerate(src) if c == "\n"]

    def line_of(pos: int) -> int:
        return bisect.bisect_right(newlines, pos) + 1

    cases = []
    stack = []  # (depth_at_open, title)
    idx = 0
    pos = 0
    while True:
        m = CALL_RE.search(masked, pos)
        if not m:
            break
        pos = m.end()
        kind, flag = m.group(1), m.group(2)
        open_pos = m.end() - 1

        # `it.each([...])("title", fn)` — реальный вызов начинается после `.each(...)`.
        if flag:
            close = matching_paren(masked, open_pos)
            if close < 0:
                continue
            nxt = close + 1
            while nxt < len(masked) and masked[nxt].isspace():
                nxt += 1
            if nxt >= len(masked) or masked[nxt] != "(":
                continue
            open_pos = nxt

        # Первый аргумент должен быть строкой/шаблоном, иначе это не тест
        # (например, метод `test() {` в объекте-сервисе).
        a = open_pos + 1
        while a < len(masked) and masked[a].isspace():
            a += 1
        if a >= len(masked) or src[a] not in "'\"`":
            continue
        title = " ".join(read_string(src, a).split())

        here = depth[open_pos]
        while stack and here <= stack[-1][0]:
            stack.pop()

        if kind == "describe":
            stack.append((here, title))
            continue

        idx += 1
        cases.append({
            "id": "%s#%02d-%s" % (rel, idx, slug(title)),
            "spec": rel,
            "index": idx,
            "line": line_of(open_pos),
            "describe": [t for (_, t) in stack],
            "title": title,
            "flags": [flag] if flag else [],
        })
    return cases


def main() -> int:
    cases = []
    files = []
    for group in GROUPS:
        base = os.path.join(REF, group)
        for dirpath, _dirnames, filenames in os.walk(base):
            for fn in sorted(filenames):
                if not fn.endswith(".spec.js"):
                    continue
                full = os.path.join(dirpath, fn)
                rel = os.path.relpath(full, REF).replace(os.sep, "/")
                got = parse_file(full, rel)
                files.append({"spec": rel, "cases": len(got)})
                cases.extend(got)

    catalog = {
        "source": "references/moleculer/test",
        "generated_by": "scripts/gen_test_catalog.py",
        "groups": GROUPS,
        "files": len(files),
        "cases": len(cases),
        "specs": sorted(files, key=lambda f: f["spec"]),
        "items": cases,
    }

    if "--check" in sys.argv:
        if not os.path.exists(OUT_JSON):
            print("каталог отсутствует: %s" % OUT_JSON)
            return 1
        old = json.load(open(OUT_JSON, encoding="utf8"))
        if old.get("items") != catalog["items"]:
            print("каталог устарел: перегенерируйте scripts/gen_test_catalog.py")
            return 1
        print("каталог актуален: %d кейсов в %d спеках" % (catalog["cases"], catalog["files"]))
        return 0

    with open(OUT_JSON, "w", encoding="utf8") as f:
        json.dump(catalog, f, ensure_ascii=False, indent=1)
        f.write("\n")

    with open(OUT_MD, "w", encoding="utf8") as f:
        f.write("# Каталог тестовых кейсов MoleculerJS\n\n")
        f.write("Сгенерировано `scripts/gen_test_catalog.py`; вручную не править.\n\n")
        f.write("Кейсов: **%d** в **%d** спеках (`unit` + `integration`).\n\n" % (catalog["cases"], catalog["files"]))
        f.write("| кейсов | спек |\n| ---: | --- |\n")
        for s in catalog["specs"]:
            f.write("| %d | `%s` |\n" % (s["cases"], s["spec"]))
        f.write("\n## Кейсы\n\n")
        cur = None
        for c in cases:
            if c["spec"] != cur:
                cur = c["spec"]
                f.write("\n### `%s`\n\n" % cur)
            desc = " › ".join(c["describe"] + [c["title"]])
            flags = (" [" + ",".join(c["flags"]) + "]") if c["flags"] else ""
            f.write("- `%s`%s %s\n" % (c["id"], flags, desc))

    print("каталог: %d кейсов, %d спеков → %s" % (catalog["cases"], catalog["files"], OUT_JSON))
    return 0


if __name__ == "__main__":
    sys.exit(main())
