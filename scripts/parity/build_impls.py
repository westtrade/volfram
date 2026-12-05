#!/usr/bin/env python3
"""Собирает реестр реализованных операций для дифференциального проигрывателя.

Каждый файл `scripts/parity/replay/ops_<группа>.v` объявляет:
    const group_<группа>_mods = ['utils.js', ...]
    fn op_<группа>(op string, args []volfram.Dyn) !volfram.Dyn { ... }
и маркирует реализованные пары строками `// impl: <модуль>|<операция>`
непосредственно перед соответствующей веткой `match`.

Скрипт пишет `impl_registry.v` с константой `impl_list` и функцией `dispatch`,
поэтому группы можно добавлять параллельно, не правя общий файл.
"""

import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
# Каталог и файл можно переопределить: во время параллельной работы группы
# удобно собрать проигрыватель из копии в .tmp, не трогая общий каталог.
REPLAY = os.environ.get("REPLAY_DIR") or os.path.join(ROOT, "scripts", "parity", "replay")
OUT = os.environ.get("REPLAY_OUT") or os.path.join(REPLAY, "impl_registry.v")

IMPL_RE = re.compile(r"^//\s*impl:\s*(\S+\|\S+)\s*$")
GROUP_RE = re.compile(r"^const\s+group_(\w+)_mods\s*=\s*\[(.*?)\]\s*$")
FN_RE = re.compile(r"^fn\s+op_(\w+)\(")


def main() -> int:
    impls = []
    groups = []  # (group, [mods])
    nondet = []  # группы, объявившие свой предикат недетерминизма
    nondet_state = []
    nondet_result = []  # группы, объявившие предикат с доступом к `self`
    nondet_wire = []  # группы, объявившие предикат по несжатому снимку получателя
    nondet_after = []  # группы, объявившие предикат по снимку ПОСЛЕ вызова
    for path in sorted(glob.glob(os.path.join(REPLAY, "ops_*.v"))):
        group = None
        mods = []
        src = open(path, encoding="utf8").read()
        with open(path, encoding="utf8") as f:
            for line in f:
                line = line.rstrip("\n")
                m = GROUP_RE.match(line.strip())
                if m:
                    group = m.group(1)
                    mods = [x.strip().strip("'\"") for x in m.group(2).split(",") if x.strip()]
                    continue
                m = IMPL_RE.match(line.strip())
                if m:
                    impls.append(m.group(1))
        if group is None:
            print("в %s нет объявления group_<группа>_mods" % os.path.basename(path))
            return 1
        fn_name = "op_" + group
        groups.append((group, fn_name, mods))
        # Группа может объявить свой предикат недетерминизма, которому нужны
        # аргументы вызова (например, CpuUsageStrategy#select случаен только
        # при длинном списке эндпоинтов). Наличие функции — единственная
        # декларация, отдельный маркер не нужен.
        if ("fn is_nondeterministic_" + group + "(") in src:
            nondet.append((group, mods))
        # Второй предикат — с доступом к состоянию получателя (например,
        # LatencyStrategy#select случаен только при пустой карте задержек).
        # Он независим от первого: группа может объявить любой из двух.
        if ("fn is_nondeterministic_state_" + group + "(") in src:
            nondet_state.append((group, mods))
        # Третий предикат — с доступом к результату эталона (например, метод
        # подменён моком в спеке и вернул `undefined`, а порт обязан вернуть
        # настоящее значение).
        if ("fn is_nondeterministic_result_" + group + "(") in src:
            nondet_result.append((group, mods))
        # Четвёртый предикат — по НЕсжатому снимку получателя: нужен там, где
        # признак недетерминизма (например, функция в `opts`) живёт только в
        # списке `o`, а `strip_omitted` его уже выбросил.
        if ("fn is_nondeterministic_wire_" + group + "(") in src:
            nondet_wire.append((group, mods))
        # Пятый предикат — по снимку получателя ПОСЛЕ вызова: подмена может
        # не проявляться ни в аргументах, ни в получателе, но видна в
        # состоянии после вызова (например, спека подменяет функцию модуля).
        if ("fn is_nondeterministic_after_" + group + "(") in src:
            nondet_after.append((group, mods))

    # Дубликаты пар означают, что две группы претендуют на один модуль.
    seen = {}
    for imp in impls:
        mod = imp.split("|")[0]
        if imp in seen:
            print("пара %s объявлена дважды (%s и %s)" % (imp, seen[imp], imp))
            return 1
        seen[imp] = imp

    mod_owner = {}
    for group, fn_name, mods in groups:
        for mod in mods:
            if mod in mod_owner:
                print("модуль %s объявлен в группах %s и %s" % (mod, mod_owner[mod], group))
                return 1
            mod_owner[mod] = group

    lines = [
        "// Сгенерировано scripts/parity/build_impls.py — не править руками.",
        "module main",
        "",
        "const impl_list = [",
    ]
    for imp in sorted(impls):
        lines.append("\t'" + imp + "',")
    lines += ["]", "", "fn has_impl(mod string, op string) bool {", "\treturn '${mod}|${op}' in impl_list", "}", "",
              "fn dispatch(mod string, op string, args []volfram.Dyn, self volfram.Dyn) !volfram.Dyn {"]
    lines.append("\tmatch mod {")
    for group, fn_name, mods in groups:
        for mod in mods:
            lines.append("\t\t'" + mod + "' { return " + fn_name + "(op, args, self) }")
    lines += ["\t\telse { return error('нет модуля') }", "\t}", "}", ""]

    lines += ["// Предикаты недетерминизма с доступом к аргументам вызова.",
              "fn is_nondeterministic_args(mod string, op string, args []volfram.Dyn) bool {",
              "\tmatch mod {"]
    for group, mods in nondet:
        for mod in mods:
            lines.append("\t\t'" + mod + "' { return is_nondeterministic_" + group + "(mod, op, args) }")
    lines += ["\t\telse { return false }", "\t}", "}", ""]

    # Пустой `match` в V не компилируется, поэтому блок печатается только
    # когда хотя бы одна группа объявила предикат состояния.
    if nondet_state:
        lines += ["// Предикаты недетерминизма с доступом к состоянию получателя.",
                  "fn is_nondeterministic_state(mod string, op string, self volfram.Dyn) bool {",
                  "\tmatch mod {"]
        for group, mods in nondet_state:
            for mod in mods:
                lines.append("\t\t'" + mod + "' { return is_nondeterministic_state_" + group + "(mod, op, self) }")
        lines += ["\t\telse { return false }", "\t}", "}", ""]
    else:
        lines += ["// Предикаты недетерминизма с доступом к состоянию получателя.",
                  "fn is_nondeterministic_state(mod string, op string, self volfram.Dyn) bool {",
                  "\t_ = mod",
                  "\t_ = op",
                  "\t_ = self",
                  "\treturn false",
                  "}", ""]

    if nondet_result:
        lines += ["// Предикаты недетерминизма с доступом к результату эталона.",
                  "fn is_nondeterministic_result(mod string, op string, args []volfram.Dyn, want volfram.Dyn) bool {",
                  "\tmatch mod {"]
        for group, mods in nondet_result:
            for mod in mods:
                lines.append("\t\t'" + mod + "' { return is_nondeterministic_result_" + group + "(mod, op, args, want) }")
        lines += ["\t\telse { return false }", "\t}", "}", ""]
    else:
        lines += ["// Предикаты недетерминизма с доступом к результату эталона.",
                  "fn is_nondeterministic_result(mod string, op string, args []volfram.Dyn, want volfram.Dyn) bool {",
                  "\t_ = mod",
                  "\t_ = op",
                  "\t_ = args",
                  "\t_ = want",
                  "\treturn false",
                  "}", ""]

    if nondet_wire:
        lines += ["// Предикаты недетерминизма по НЕсжатому снимку получателя.",
                  "fn is_nondeterministic_wire(mod string, op string, self volfram.Dyn) bool {",
                  "\tmatch mod {"]
        for group, mods in nondet_wire:
            for mod in mods:
                lines.append("\t\t'" + mod + "' { return is_nondeterministic_wire_" + group + "(mod, op, self) }")
        lines += ["\t\telse { return false }", "\t}", "}", ""]
    else:
        lines += ["// Предикаты недетерминизма по НЕсжатому снимку получателя.",
                  "fn is_nondeterministic_wire(mod string, op string, self volfram.Dyn) bool {",
                  "\t_ = mod",
                  "\t_ = op",
                  "\t_ = self",
                  "\treturn false",
                  "}", ""]

    lines += ["// Предикаты недетерминизма по снимку получателя ПОСЛЕ вызова.",
              "fn is_nondeterministic_after(mod string, op string, after volfram.Dyn) bool {",
              "\tmatch mod {"]
    for group, mods in nondet_after:
        for mod in mods:
            lines.append("\t\t'" + mod + "' { return is_nondeterministic_after_" + group + "(mod, op, after) }")
    lines += ["\t\telse { return false }", "\t}", "}", ""]

    with open(OUT, "w", encoding="utf8") as f:
        f.write("\n".join(lines))

    print("операций: %d, модулей: %d, групп: %d" % (len(impls), len(mod_owner), len(groups)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
