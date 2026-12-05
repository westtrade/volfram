#!/usr/bin/env python3
"""Покрытие кейсов JS-тестов по результатам дифференциального проигрывания.

Сопоставляет вызовы из захвата (`spec` + `test` в записи) с каталогом
`docs/test-cases.json` и отчётом проигрывателя (`mod/op` → match/differ).

Кейс считается:
  * `covered`   — все его вызовы совпали (и их не меньше одного);
  * `differ`    — есть хотя бы один несовпавший вызов;
  * `no-calls`  — вызовов нет: кейс проверяет то, что не выражается
                  JSON-вызовами (сокеты, таймеры, промисы, моки);
  * `untested`  — кейс не выполнялся (skip/only/failed до запуска).

Запуск:
    python3 scripts/parity/case_coverage.py \
        --calls .tmp/calls_full.jsonl \
        --report .tmp/parity_dev.tsv \
        --out .tmp/case_coverage.json
"""
import argparse
import json
import os
import sys
from collections import defaultdict


def load_cases(path):
    with open(path, encoding="utf-8") as f:
        doc = json.load(f)
    items = doc.get("items") or []
    cases = {}
    for item in items:
        # jest склеивает describe-блоки и название пробелами.
        name = " ".join(item["describe"] + [item["title"]])
        cases[item["id"]] = {
            "id": item["id"],
            "spec": item["spec"],
            "line": item["line"],
            "name": name,
            "flags": item.get("flags") or [],
        }
    return cases


def load_exemptions(path):
    """(mod, op) → {max_differ, reason}; потолок расхождений по операции."""
    if not path or not os.path.exists(path):
        return {}
    doc = json.load(open(path, encoding="utf-8"))
    out = {}
    for item in doc.get("exemptions", []):
        out[(item["mod"], item["op"])] = item
    return out


def check_exemptions(exempt, report):
    """Исключение — потолок, а не выключатель: превышение ломает прогон."""
    over = []
    for (mod, op), item in exempt.items():
        row = report.get((mod, op))
        if not row:
            continue
        if row[2] > item["max_differ"]:
            over.append(f"{mod}|{op}: расхождений {row[2]}, потолок {item['max_differ']}")
    if over:
        print("исключения превышены:", file=sys.stderr)
        for line in over:
            print("  " + line, file=sys.stderr)
        sys.exit(2)


def load_report(path):
    """mod/op → (total, match, differ, no_impl, nondet)."""
    report = {}
    if not path or not os.path.exists(path):
        return report
    with open(path, encoding="utf-8") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) < 6 or parts[0] == "mod":
                continue
            mod, op = parts[0], parts[1]
            try:
                total, match, differ, no_impl, nondet = (int(x) for x in parts[2:7])
            except ValueError:
                continue
            report[(mod, op)] = (total, match, differ, no_impl, nondet)
    return report


def load_cases_report(path):
    """spec/test → (total, match, differ, no_impl, nondet).

    Побочный отчёт `replay` (`.cases.tsv`): те же счётчики, что и по
    операциям, но сгруппированные по кейсу спеки. Без него статус кейса
    приходится выводить из отчёта по операциям, а там счётчик расхождений
    общий на операцию — один расходящийся вызов делает «расходящимися» все
    кейсы, которые вызывают тот же метод.
    """
    report = {}
    if not path or not os.path.exists(path):
        return report
    with open(path, encoding="utf-8") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) < 7:
                continue
            spec, test = parts[0], parts[1]
            try:
                total, match, differ, no_impl, nondet = (int(x) for x in parts[2:7])
            except ValueError:
                continue
            report[(spec, test)] = (total, match, differ, no_impl, nondet)
    return report


def find_case_row(per_case, case, by_test):
    """Строка побочного отчёта для кейса; `it.each` даёт шаблонные заголовки."""
    key = (case["spec"], case["name"])
    if key in per_case:
        return per_case[key]
    for (spec, test), row in per_case.items():
        if spec == case["spec"] and test and case["name"].startswith(test):
            return row
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--calls", default=".tmp/calls_full.jsonl")
    ap.add_argument("--cases", default="docs/test-cases.json")
    ap.add_argument("--report", default=".tmp/parity_dev.tsv")
    ap.add_argument("--exemptions", default="docs/test-parity-exemptions.json")
    ap.add_argument("--out", default=".tmp/case_coverage.json")
    ap.add_argument(
        "--cases-report",
        default="",
        help="побочный отчёт replay (рядом с .tsv: *.cases.tsv) — точные счётчики по кейсам",
    )
    args = ap.parse_args()

    cases = load_cases(args.cases)
    report = load_report(args.report)
    per_case = load_cases_report(args.cases_report)
    exempt = load_exemptions(args.exemptions)
    check_exemptions(exempt, report)

    # (spec, test) → {(mod, op): count}
    by_test = defaultdict(lambda: defaultdict(int))
    # (spec, test) → сколько вызовов реально записано (без `skip`)
    encodable = defaultdict(int)
    unknown_tests = set()
    total_calls = 0
    with open(args.calls, encoding="utf-8") as f:
        for line in f:
            total_calls += 1
            rec = json.loads(line)
            spec = rec.get("spec")
            test = rec.get("test")
            if not spec:
                continue
            by_test[(spec, test)][(rec["mod"], rec["op"])] += 1
            if not rec.get("skip"):
                encodable[(spec, test)] += 1

    by_name = {(c["spec"], c["name"]): cid for cid, c in cases.items()}

    result = {}
    stats = defaultdict(int)
    for cid, case in cases.items():
        key = (case["spec"], case["name"])
        calls = by_test.get(key)
        if calls is None:
            # Название могло не совпасть из-за шаблонизированных заголовков
            # (`it.each`) — ищем по спекe и префиксу названия.
            status = "no-calls"
            for (spec, test), cand in by_test.items():
                if spec == case["spec"] and test and case["name"].startswith(test):
                    calls = cand
                    break
        if not calls:
            result[cid] = {"status": "no-calls", "calls": 0, "differ": 0}
            stats["no-calls"] += 1
            continue
        if not encodable.get(key, 0) and not any(
            encodable.get((case["spec"], test), 0)
            for (spec, test) in by_test
            if spec == case["spec"] and test and case["name"].startswith(test)
        ):
            # Вызовы есть, но все записаны маркером `skip`: аргумент или
            # результат не выражается проводом (класс-инстанс, функция,
            # сокет). Такой кейс не проверен — но и не «пустой»: видно, что
            # инструментированный код вызывался.
            result[cid] = {
                "status": "skipped",
                "calls": sum(calls.values()),
                "differ": 0,
            }
            stats["skipped"] += 1
            continue
        differ = 0
        no_impl = 0
        exempt_differ = 0
        exact = find_case_row(per_case, case, by_test) if per_case else None
        for (mod, op) in calls:
            row = report.get((mod, op))
            if not row:
                continue
            no_impl += row[3]
            if (mod, op) in exempt:
                exempt_differ += row[2]
            else:
                differ += row[2]
        if exact is not None:
            # Точные счётчики: расхождение приписывается только тому кейсу,
            # в котором действительно был расходящийся вызов.
            differ = exact[2]
            no_impl = exact[3]
        # Кейс покрыт, только если ВСЕ его вызовы совпали: непроигранный
        # вызов (`no_impl`) — это не проверка, а пробел в порте.
        if differ:
            status = "differ"
        elif no_impl:
            status = "no-impl"
        elif exempt_differ:
            # Расхождение только в задокументированных местах: кейс проверен,
            # но его эталон расходится по структурной причине.
            status = "covered-exempt"
        else:
            status = "covered"
        result[cid] = {
            "status": status,
            "calls": sum(calls.values()),
            "differ": differ,
            "exempt_differ": exempt_differ,
            "no_impl": no_impl,
        }
        stats[status] += 1

    # Кейсы, которые выполнялись, но каталогу неизвестны (например `.each`).
    for (spec, test) in by_test:
        if test and (spec, test) not in by_name:
            unknown_tests.add((spec, test))

    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(
            {
                "source": "scripts/parity/case_coverage.py",
                "calls_file": args.calls,
                "report_file": args.report,
                "total_calls": total_calls,
                "stats": dict(stats),
                "exemptions": args.exemptions,
                "unknown_tests": sorted([f"{s} :: {t}" for s, t in unknown_tests])[:50],
                "cases": result,
            },
            f,
            ensure_ascii=False,
            indent=1,
        )

    print(f"кейсов: {len(cases)}, вызовов: {total_calls}")
    for k in ("covered", "covered-exempt", "differ", "no-impl", "skipped", "no-calls"):
        print(f"  {k}: {stats[k]}")
    if unknown_tests:
        print(f"  тестов вне каталога: {len(unknown_tests)}")
    print(f"отчёт: {args.out}")


if __name__ == "__main__":
    sys.exit(main())
