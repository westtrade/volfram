#!/usr/bin/env python3
"""Генерирует `docs/test-parity-plan.md` — план покрытия кейсов JS-тестов.

Источники:
  docs/test-cases.json       — каталог кейсов (что именно проверяется);
  docs/test-parity-buckets.json — класс каждого спека (differential/v-native/exempt);
  .tmp/parity_report.tsv     — текущий результат дифференциального проигрывателя;
  .tmp/case_coverage.json    — покрытие кейсов (scripts/parity/case_coverage.py)
                               (если прогон уже был).
"""

import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CASES = os.path.join(ROOT, "docs", "test-cases.json")
BUCKETS = os.path.join(ROOT, "docs", "test-parity-buckets.json")
REPORT = os.environ.get("PARITY_REPORT", os.path.join(ROOT, ".tmp", "parity_report.tsv"))
COVERAGE = os.environ.get("PARITY_COVERAGE", os.path.join(ROOT, ".tmp", "case_coverage.json"))
OUT = os.path.join(ROOT, "docs", "test-parity-plan.md")

# Порядок работ: сначала то, что целиком выражается данными, затем то,
# что требует живого брокера и сокетов.
PHASES = [
    (
        "Фаза 1. Чистые функции",
        [
            "unit/utils.spec.js",
            "unit/errors.spec.js",
            "unit/packets.spec.js",
            "unit/validators/fastest.spec.js",
            "unit/validators/base.spec.js",
            "unit/serializers/base.spec.js",
            "unit/serializers/json.spec.js",
            "unit/serializers/json-extended.spec.js",
            "unit/serializers/cbor.spec.js",
            "unit/serializers/msgpack.spec.js",
            "unit/serializers/notepack.spec.js",
        ],
        "Вход и выход — JSON-значения, живое окружение не нужно: кейс можно "
        "проиграть в обе стороны (JS-эталон → V, V → JS-эталон).",
    ),
    (
        "Фаза 2. Каталоги и реестр",
        [
            "unit/registry/endpoint.spec.js",
            "unit/registry/endpoint-list.spec.js",
            "unit/registry/node.spec.js",
            "unit/registry/node-catalog.spec.js",
            "unit/registry/service-catalog.spec.js",
            "unit/registry/service-item.spec.js",
            "unit/registry/action-catalog.spec.js",
            "unit/registry/event-catalog.spec.js",
            "unit/registry/registry.spec.js",
            "unit/strategies/base.spec.js",
            "unit/strategies/random.spec.js",
            "unit/strategies/round-robin.spec.js",
            "unit/strategies/shard.spec.js",
            "unit/strategies/latency.spec.js",
            "unit/strategies/cpu-usage.spec.js",
        ],
        "Состояние — обычные структуры, но методы принимают живые endpoint-объекты; "
        "проигрыватель работает по снимкам аргументов.",
    ),
    (
        "Фаза 3. Метрики, кэшеры, логгеры",
        [
            "unit/metrics/registry.spec.js",
            "unit/metrics/types/base.spec.js",
            "unit/metrics/types/counter.spec.js",
            "unit/metrics/types/gauge.spec.js",
            "unit/metrics/types/histogram.spec.js",
            "unit/metrics/types/info.spec.js",
            "unit/metrics/rates.spec.js",
            "unit/metrics/reporters/base.spec.js",
            "unit/metrics/reporters/console.spec.js",
            "unit/metrics/reporters/csv.spec.js",
            "unit/metrics/reporters/datadog.spec.js",
            "unit/metrics/reporters/event.spec.js",
            "unit/metrics/reporters/prometheus.spec.js",
            "unit/metrics/reporters/statsd.spec.js",
            "unit/cachers/base.spec.js",
            "unit/cachers/index.spec.js",
            "unit/cachers/memory.spec.js",
            "unit/cachers/memory-lru.spec.js",
            "unit/cachers/lock.spec.js",
            "unit/loggers/base.spec.js",
            "unit/loggers/console.spec.js",
            "unit/loggers/formatted.spec.js",
            "unit/loggers/file.spec.js",
            "unit/loggers/datadog.spec.js",
            "unit/logger-factory.spec.js",
        ],
        "Значения считаются в памяти, но часть методов пишет в stdout/файлы — "
        "для них сверяется только возвращаемое значение и побочные вызовы.",
    ),
    (
        "Фаза 4. Контекст, сервис, middleware",
        [
            "unit/context.spec.js",
            "unit/service.spec.js",
            "unit/middleware.spec.js",
            "unit/middlewares/metrics.spec.js",
            "unit/middlewares/tracing.spec.js",
            "unit/service-broker.spec.js",
            "unit/internals.spec.js",
            "unit/health.spec.js",
            "unit/async-storage.spec.js",
            "unit/lock.spec.js",
        ],
        "Методы принимают объекты брокера и промисы: в V-проигрывателе они "
        "вызываются с восстановленным состоянием, промисы заменяются на "
        "синхронный результат.",
    ),
    (
        "Фаза 5. Транспорт, transit, трейсинг",
        [
            "unit/transit.spec.js",
            "unit/transporters/base.spec.js",
            "unit/transporters/index.spec.js",
            "unit/transporters/fake.spec.js",
            "unit/transporters/tcp.spec.js",
            "unit/transporters/tcp/tcp-reader.spec.js",
            "unit/transporters/tcp/tcp-writer.spec.js",
            "unit/transporters/tcp/udp-broadcaster.spec.js",
            "unit/transporters/redis.spec.js",
            "unit/transporters/nats.spec.js",
            "unit/transporters/mqtt.spec.js",
            "unit/transporters/amqp.spec.js",
            "unit/transporters/amqp10.spec.js",
            "unit/transporters/kafka.spec.js",
            "unit/tracing/tracer.spec.js",
            "unit/tracing/span.spec.js",
            "unit/tracing/rate-limiter.spec.js",
            "unit/tracing/exporters/base.spec.js",
            "unit/tracing/exporters/console.spec.js",
            "unit/tracing/exporters/datadog.spec.js",
            "unit/tracing/exporters/event.spec.js",
            "unit/tracing/exporters/jaeger.spec.js",
            "unit/tracing/exporters/newrelic.spec.js",
            "unit/tracing/exporters/zipkin.spec.js",
        ],
        "Нужны сокеты, таймеры и фейковые драйверы: кейс проигрывается "
        "дифференциально только там, где удаётся снять аргументы; остальное "
        "покрывается родными V-тестами по тому же сценарию.",
    ),
    (
        "Фаза 6. Интеграция",
        [
            "integration/async-storage.spec.js",
            "integration/broker.spec.js",
            "integration/broker-internal.spec.js",
            "integration/broker-transit.spec.js",
            "integration/circuit-breaker.spec.js",
            "integration/event-balancer.spec.js",
            "integration/middlewares.spec.js",
            "integration/registry.spec.js",
            "integration/retry.spec.js",
            "integration/service-deps.spec.js",
            "integration/service-mixins.spec.js",
            "integration/service.lifecycle.spec.js",
            "integration/stream.spec.js",
            "integration/tracing.spec.js",
            "integration/validator.spec.js",
        ],
        "Сценарии с несколькими брокерами: сверяется итоговое состояние, "
        "а не каждый промежуточный вызов.",
    ),
]


def load_report():
    """Читает отчёт проигрывателя: {(mod, op): (total, match, differ, no_impl, nondet)}."""
    if not os.path.exists(REPORT):
        return {}
    out = {}
    with open(REPORT, encoding="utf8") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) != 6:
                continue
            mod, op = parts[0], parts[1]
            out[(mod, op)] = tuple(int(x) for x in parts[2:])
    return out


def load_coverage():
    """Читает покрытие кейсов: {id: {status, calls, differ, no_impl}}."""
    if not os.path.exists(COVERAGE):
        return {}
    doc = json.load(open(COVERAGE, encoding="utf8"))
    return doc.get("cases", {})


def coverage_by_spec(coverage, by_spec):
    """Сводка покрытия по спекам: {spec: {status: count}}."""
    out = {}
    for spec, spec_cases in by_spec.items():
        row = {}
        for case in spec_cases:
            info = coverage.get(case["id"])
            status = info["status"] if info else "untested"
            row[status] = row.get(status, 0) + 1
        out[spec] = row
    return out


def main() -> int:
    catalog = json.load(open(CASES, encoding="utf8"))
    cases = catalog.get("items", catalog) if isinstance(catalog, dict) else catalog
    buckets = json.load(open(BUCKETS, encoding="utf8"))
    specs = buckets["specs"]
    report = load_report()
    coverage = load_coverage()

    by_spec = {}
    for case in cases:
        by_spec.setdefault(case["spec"], []).append(case)

    total = len(cases)
    diff = sum(s["cases"] for s in specs.values() if s["bucket"] == "differential")
    vnat = sum(s["cases"] for s in specs.values() if s["bucket"] == "v-native")
    exempt = sum(s["cases"] for s in specs.values() if s["bucket"] == "exempt")

    lines = []
    lines.append("# План покрытия тестов MoleculerJS в V-порте `volfram`")
    lines.append("")
    lines.append("Сгенерировано `scripts/gen_parity_plan.py`; правится через план-скрипт, "
                 "а не руками.")
    lines.append("")
    lines.append("## Что считается «покрытым»")
    lines.append("")
    lines.append("Каждый кейс из `references/moleculer/test` получает одну из двух судеб:")
    lines.append("")
    lines.append("1. **Дифференциальный кейс** (`differential`). Кейс сводится к вызовам с "
                 "JSON-представимыми аргументами и результатами. Вызовы снимаются "
                 "инструментированным прогоном JS-тестов "
                 "(`scripts/parity/capture.js` → `.capture/calls.jsonl`), затем "
                 "повторяются на V-реализации (`scripts/parity/replay/`) и сравниваются "
                 "с эталоном. Кейс покрыт, когда все его вызовы дают совпадение.")
    lines.append("2. **Родной кейс** (`v-native`). Кейс требует сокетов, таймеров, "
                 "промисов или внешних драйверов и дифференциально не проигрывается. "
                 "Он покрыт, когда в V-тестах есть тест с маркером "
                 "`// case: <id>` и тот же сценарий.")
    lines.append("")
    lines.append("Исключение (`exempt`) — кейс, который в принципе не относится к порту "
                 "(например, чтение `/proc` в `unit/cpu-usage.spec.js`).")
    lines.append("")
    lines.append("## Объём")
    lines.append("")
    lines.append("| класс | кейсов |")
    lines.append("| --- | ---: |")
    lines.append(f"| differential | {diff} |")
    lines.append(f"| v-native | {vnat} |")
    lines.append(f"| exempt | {exempt} |")
    lines.append(f"| **всего** | **{total}** |")
    lines.append("")

    # Текущее состояние проигрывателя.
    if report:
        calls = sum(v[0] for v in report.values())
        matched = sum(v[1] for v in report.values())
        differ = sum(v[2] for v in report.values())
        noimpl = sum(v[3] for v in report.values())
        checked = matched + differ
        rate = (matched * 100.0 / checked) if checked else 0.0
        lines.append("## Состояние проигрывателя")
        lines.append("")
        lines.append(f"Снято вызовов: **{calls}**, операций: **{len(report)}**.")
        lines.append("")
        lines.append("| исход | вызовов |")
        lines.append("| --- | ---: |")
        lines.append(f"| совпало | {matched} |")
        lines.append(f"| расхождение | {differ} |")
        lines.append(f"| нет V-реализации | {noimpl} |")
        lines.append("")
        lines.append(f"Доля совпадений среди сверенных: **{rate:.2f}%**.")
        lines.append("")
        lines.append("Подробности — `.tmp/parity_report.tsv` (по операциям) и "
                     "`.tmp/parity_report.diff.md` (примеры расхождений).")
        lines.append("")

    if coverage:
        cov_specs = coverage_by_spec(coverage, by_spec)
        tot_cov = {}
        for row in cov_specs.values():
            for k, v in row.items():
                tot_cov[k] = tot_cov.get(k, 0) + v
        lines.append("## Покрытие кейсов")
        lines.append("")
        lines.append("Кейс покрыт, когда **все** его вызовы совпали с эталоном. "
                     "`нет реализации` — в порте нет операции (это пробел, а не "
                     "проверка); `без вызовов` — кейс не выражается JSON-вызовами "
                     "(сокеты, таймеры, промисы, моки); `вызов не выразился` — "
                     "вызов был, но аргумент или результат не кодируется проводом "
                     "(класс-инстанс, функция, сокет).")
        lines.append("")
        lines.append("| исход | кейсов |")
        lines.append("| --- | ---: |")
        names = [
            ("covered", "покрыто"),
            ("differ", "расхождения"),
            ("no-impl", "нет реализации"),
            ("skipped", "вызов не выразился"),
            ("no-calls", "без вызовов"),
            ("untested", "не выполнялся"),
        ]
        for key, label in names:
            if tot_cov.get(key):
                lines.append(f"| {label} | {tot_cov[key]} |")
        lines.append(f"| **всего** | **{sum(tot_cov.values())}** |")
        lines.append("")

    lines.append("## Порядок работ")
    lines.append("")
    for title, spec_list, why in PHASES:
        lines.append(f"### {title}")
        lines.append("")
        lines.append(why)
        lines.append("")
        lines.append("| спек | кейсов | класс | статус | покрытие |")
        lines.append("| --- | ---: | --- | --- | --- |")
        for spec in spec_list:
            info = specs.get(spec)
            if not info:
                lines.append(f"| `{spec}` | — | — | нет в каталоге |")
                continue
            cov = cov_specs.get(spec, {}) if coverage else {}
            lines.append(f"| `{spec}` | {info['cases']} | {info['bucket']} | "
                         f"{status_of(info['bucket'])} | {cov_line(cov)} |")
        lines.append("")

    lines.append("## Все спеки")
    lines.append("")
    lines.append("| спек | кейсов | класс |")
    lines.append("| --- | ---: | --- |")
    for spec in sorted(specs):
        info = specs[spec]
        lines.append(f"| `{spec}` | {info['cases']} | {info['bucket']} |")
    lines.append("")
    lines.append("## Каталог кейсов")
    lines.append("")
    lines.append("Полный список с идентификаторами — `docs/test-cases.md` "
                 f"({total} кейсов). Идентификатор кейса — "
                 "`<спек>#<номер>-<слаг заголовка>`; именно его ставят маркером "
                 "`// case: <id>` в V-тестах.")
    lines.append("")

    with open(OUT, "w", encoding="utf8") as f:
        f.write("\n".join(lines))
    print(f"записано {OUT}: {total} кейсов, differential={diff}, v-native={vnat}")
    return 0


def cov_line(cov):
    """Короткая строка покрытия спека для таблицы."""
    if not cov:
        return "—"
    parts = []
    for key, short in (
        ("covered", "✅"),
        ("differ", "≠"),
        ("no-impl", "∅"),
        ("skipped", "~"),
        ("no-calls", "·"),
    ):
        if cov.get(key):
            parts.append(f"{short}{cov[key]}")
    return " ".join(parts) if parts else "—"


def status_of(bucket):
    return {
        "differential": "проигрывается",
        "v-native": "родной V-тест",
        "exempt": "исключён",
    }.get(bucket, "—")


if __name__ == "__main__":
    sys.exit(main())
