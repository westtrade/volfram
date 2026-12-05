#!/usr/bin/env python3
"""Классифицирует операции без V-реализации (no_impl) по причине.

Отчёт проигрывателя говорит «нет в V», но не говорит почему. Причин три:

1. `resolver-missing` — функция в порте ЕСТЬ, просто в `ops_*.v` для неё не
   написан резолвер и не поставлен маркер `// impl:`. Работа механическая.
2. `port-missing` — функции в порте нет; её надо написать (или сделать
   публичной: часть методов существует приватными).
3. `external-package` — модуль целиком опирается на npm-пакет, которого в
   порте нет по замыслу (только офлайн-заглушка с `TODO(port)`).

Чтобы отличить 3 от 2, недостаточно «файл не найден»: заглушки транспортов
существуют. Поэтому признак внешнего пакета берётся из явного списка EXTERNAL
(по модулю), а не из текста файла.

Поиск функции идёт по ВСЕМ файлам пакета: имя метода в V пишется с получателем
(`fn (e &ConsoleTraceExporter) draw_line(`), и плоский `^fn name(` его не видит.

Запуск:
    python3 scripts/parity/classify_noimpl.py [report.tsv] [out.json]
"""

import collections
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PKG = os.path.join(ROOT, "volfram")

# Модули Moleculer, чья работа опирается на внешний npm-пакет, которого в
# порте нет по замыслу. В порте для них — офлайн-заглушка и `TODO(port)`.
EXTERNAL = {
    "transporters/redis.js": "ioredis",
    "transporters/nats.js": "nats",
    "transporters/mqtt.js": "mqtt",
    "transporters/amqp.js": "amqplib",
    "transporters/amqp10.js": "rhea-promise",
    "transporters/kafka.js": "@platformatic/kafka",
    "cachers/redis.js": "ioredis + redlock",
    "registry/discoverers/redis.js": "ioredis",
    "registry/discoverers/etcd3.js": "etcd3",
    "tracing/exporters/jaeger.js": "jaeger-client",
    "tracing/exporters/datadog.js": "dd-trace",
    "loggers/winston.js": "winston",
    "loggers/pino.js": "pino",
    "loggers/bunyan.js": "bunyan",
    "loggers/log4js.js": "log4js",
    "loggers/debug.js": "debug",
    "loggers/datadog.js": "dd-trace",
}

# Реэкспортные модули Moleculer: реализация живёт в базовом файле.
REEXPORT = {
    "metrics/index.js": "metrics/registry.js",
    "metrics/types/index.js": "metrics/types/base.js",
    "metrics/reporters/index.js": "metrics/reporters/base.js",
    "loggers/index.js": "logger-factory.js",
    "tracing/exporters/index.js": "tracing/exporters/base.js",
    "tracing/index.js": "tracing/tracer.js",
    "transporters/index.js": "transporters/base.js",
    "cachers/index.js": "cachers/base.js",
    "serializers/index.js": "serializers/base.js",
    "validators/index.js": "validators/base.js",
    "strategies/index.js": "strategies/base.js",
    "registry/index.js": "registry/registry.js",
    "registry/discoverers/index.js": "registry/discoverers/base.js",
}

FN_RE = re.compile(r"^\s*(?:pub\s+)?fn\s+(?:\([^)]*\)\s*)?([a-z_0-9]+)\s*\(", re.M)


def snake(name: str) -> str:
    return re.sub(r"(?<!^)(?=[A-Z])", "_", name).lower()


def op_fn_name(op: str) -> str:
    return snake(op.split("#", 1)[1] if "#" in op else op)


def module_files(mod: str, index: dict) -> set:
    """Файлы пакета, которые могут содержать реализацию модуля."""
    base = mod[:-3] if mod.endswith(".js") else mod
    base = base.replace("-", "_")
    parts = base.split("/")
    candidates = set()
    for stem in ("_".join(parts), parts[-1], "_".join(parts[:-1])):
        if stem:
            candidates.add(stem + ".v")
    alias = REEXPORT.get(mod)
    if alias:
        candidates |= module_files(alias, index)
    return {f for f in candidates if f in index}


def main() -> int:
    report = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, ".tmp", "parity_all.tsv")
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, ".tmp", "noimpl_classes.json")

    index = {}
    for name in sorted(os.listdir(PKG)):
        if not name.endswith(".v"):
            continue
        src = open(os.path.join(PKG, name), encoding="utf8", errors="replace").read()
        index[name] = set(FN_RE.findall(src))

    noimpl = collections.Counter()
    for line in open(report, encoding="utf8"):
        p = line.rstrip("\n").split("\t")
        if len(p) < 7:
            continue
        if int(p[5]):
            noimpl[(p[0], p[1])] += int(p[5])

    rows = []
    for (mod, op), count in noimpl.items():
        fn = op_fn_name(op)
        files = module_files(mod, index)
        owner = next((f for f in sorted(files) if fn in index[f]), None)
        if owner:
            kind, note = "resolver-missing", owner
        elif any(fn in names for names in index.values()):
            kind, note = "resolver-missing", "иной файл"
        elif mod in EXTERNAL:
            kind, note = "external-package", EXTERNAL[mod]
        else:
            kind, note = "port-missing", ""
        rows.append({"mod": mod, "op": op, "count": count, "kind": kind, "fn": fn, "note": note})

    by_kind = collections.Counter()
    for r in rows:
        by_kind[r["kind"]] += r["count"]
    total = sum(by_kind.values())
    print("всего no_impl: %d" % total)
    for kind, count in by_kind.most_common():
        print("  %-18s %6d  (%.1f%%)" % (kind, count, 100.0 * count / total))

    for kind, title in (
        ("external-package", "внешний пакет (заглушка в порте)"),
        ("resolver-missing", "функция есть, нет резолвера"),
        ("port-missing", "функции нет"),
    ):
        agg = collections.Counter()
        for r in rows:
            if r["kind"] == kind:
                agg[r["mod"]] += r["count"]
        if not agg:
            continue
        print("\n== %s" % title)
        for mod, count in agg.most_common(12):
            print("  %-38s %5d" % (mod, count))

    json.dump(
        {
            "source": "scripts/parity/classify_noimpl.py",
            "total": total,
            "by_kind": dict(by_kind),
            "rows": sorted(rows, key=lambda r: -r["count"]),
        },
        open(out, "w", encoding="utf8"),
        ensure_ascii=False,
        indent=1,
    )
    print("\nотчёт: %s" % out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
