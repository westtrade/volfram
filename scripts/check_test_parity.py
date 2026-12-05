#!/usr/bin/env python3
"""Сверка каталога JS-кейсов с маркерами в V-тестах (обратное направление).

Прямое направление (JS → V) проверяется дифференциальным проигрывателем:
вызовы JS-функций проигрываются против порта и сравниваются. Обратное
направление (V → JS) устроено иначе: кейс JS-спеки, который нельзя выразить
JSON-вызовом (`v-native` — сокеты, таймеры, промисы, внешние драйверы),
помечается в V-тесте комментарием

    // case: unit/context.spec.js#01-test-with-empty-opts

Скрипт проверяет, что:
  1. каждый v-native кейс каталога имеет маркер;
  2. каждый маркер ссылается на существующий кейс;
  3. маркер не стоит на differential-кейсе (там работает проигрыватель, и
     дублирование скрывает расхождение);
  4. в одном V-файле нет двух маркеров одного кейса.

Использование:
    python3 scripts/check_test_parity.py [--coverage .tmp/case_cov31.json]
                                         [--strict] [--json out.json]

    --coverage  покрытие из `scripts/parity/case_coverage.py`. Кейс, у которого
                есть вызовы и все они совпали (`covered`), уже проверен
                дифференциальным проигрывателем — маркер ему не нужен, даже
                если спек помечен `v-native`: классификация поспека, а
                проверяется покейсово.
    --strict    код возврата 1, если есть пропущенные маркеры (по умолчанию
                скрипт только печатает отчёт и всегда выходит с 0)
"""
import argparse
import json
import re
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CASES = ROOT / "docs" / "test-cases.json"
BUCKETS = ROOT / "docs" / "test-parity-buckets.json"
TESTS_GLOB = "volfram/*_test.v"

MARKER = re.compile(r"//\s*case:\s*(\S+)")


def load_json(path):
    if not path.exists():
        sys.exit(f"нет файла {path.relative_to(ROOT)}")
    with path.open(encoding="utf-8") as f:
        return json.load(f)


def collect_markers():
    """path -> [(line, case_id)] по всем V-тестам."""
    found = {}
    for path in sorted(ROOT.glob(TESTS_GLOB)):
        hits = []
        with path.open(encoding="utf-8", errors="replace") as f:
            for lineno, line in enumerate(f, 1):
                m = MARKER.search(line)
                if m:
                    hits.append((lineno, m.group(1)))
        if hits:
            found[path.relative_to(ROOT).as_posix()] = hits
    return found


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--coverage", default="", help="покрытие case_coverage.py (JSON)")
    ap.add_argument("--strict", action="store_true")
    ap.add_argument("--json", dest="json_out")
    args = ap.parse_args()

    catalog = load_json(CASES)
    buckets = load_json(BUCKETS)
    items = catalog["items"]
    spec_bucket = buckets["specs"]

    by_id = {it["id"]: it for it in items}
    markers = collect_markers()

    # Кейсы, которые уже проверены проигрывателем: их не требуем помечать.
    covered = set()
    if args.coverage:
        cov = load_json(Path(args.coverage))
        for cid, value in (cov.get("cases") or {}).items():
            status = value["status"] if isinstance(value, dict) else value
            if status in ("covered", "covered-exempt"):
                covered.add(cid)

    # case_id -> [(file, line)]
    marked = defaultdict(list)
    for file, hits in markers.items():
        for line, cid in hits:
            marked[cid].append((file, line))

    unknown = sorted(cid for cid in marked if cid not in by_id)
    duplicated = {
        cid: places
        for cid, places in marked.items()
        if len({p[0] for p in places}) > 0 and len(places) > 1
    }

    def bucket_of(cid):
        spec = by_id[cid]["spec"]
        return spec_bucket.get(spec, {}).get("bucket", "?")

    on_differential = sorted(cid for cid in marked if cid in by_id and bucket_of(cid) == "differential")

    v_native = [it for it in items if bucket_of(it["id"]) == "v-native"]
    missing = [it for it in v_native if it["id"] not in marked and it["id"] not in covered]
    covered_v_native = sum(1 for it in v_native if it["id"] in covered)

    per_spec = defaultdict(lambda: {"v_native": 0, "marked": 0, "covered": 0})
    for it in v_native:
        row = per_spec[it["spec"]]
        row["v_native"] += 1
        if it["id"] in marked:
            row["marked"] += 1
        elif it["id"] in covered:
            row["covered"] += 1

    report = {
        "v_native_total": len(v_native),
        "v_native_covered": covered_v_native,
        "v_native_marked": len(v_native) - len(missing) - covered_v_native,
        "unknown_markers": unknown,
        "duplicated_markers": {k: v for k, v in duplicated.items()},
        "marker_on_differential": on_differential,
        "missing": [{"id": it["id"], "spec": it["spec"], "title": it["title"]} for it in missing],
        "per_spec": dict(sorted(per_spec.items())),
        "marker_files": {f: len(h) for f, h in markers.items()},
    }

    if args.json_out:
        Path(args.json_out).write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    print(
        f"v-native кейсов: {len(v_native)}, закрыто проигрывателем: {covered_v_native}, "
        f"с маркером: {report['v_native_marked']}, без маркера: {len(missing)}"
    )
    if unknown:
        print(f"\nмаркеры на несуществующие кейсы ({len(unknown)}):")
        for cid in unknown[:20]:
            print(f"  {cid}  -> {marked[cid][0][0]}:{marked[cid][0][1]}")
    if duplicated:
        print(f"\nдубли маркеров ({len(duplicated)}):")
        for cid, places in list(duplicated.items())[:20]:
            print(f"  {cid}: " + ", ".join(f"{f}:{l}" for f, l in places))
    if on_differential:
        print(f"\nмаркер стоит на differential-кейсе ({len(on_differential)}):")
        for cid in on_differential[:20]:
            print(f"  {cid}")
    if missing:
        print("\nбез маркера по спекам (маркер/проигрыватель/всего):")
        for spec, row in sorted(
            per_spec.items(),
            key=lambda kv: kv[1]["v_native"] - kv[1]["marked"] - kv[1]["covered"],
            reverse=True,
        ):
            gap = row["v_native"] - row["marked"] - row["covered"]
            if gap:
                print(f"  {gap:4d}  {spec}  ({row['marked']}/{row['covered']}/{row['v_native']})")

    problems = bool(unknown or duplicated or on_differential or missing)
    if args.strict and problems:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
