#!/usr/bin/env python3
"""Классификация спеков MoleculerJS: differential / v-native / exempt.

Пишет `docs/test-parity-buckets.json` — по каждому спеку число кейсов,
класс покрытия и причина. Файл — вход `scripts/gen_parity_plan.py`
и `scripts/check_test_parity.py`.

Править руками можно (и нужно, когда класс меняется), но при изменении
набора кейсов перегенерировать: `python3 scripts/classify_specs.py`.
"""

import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOG = os.path.join(ROOT, "docs", "test-cases.json")
OUT = os.path.join(ROOT, "docs", "test-parity-buckets.json")

DIFFERENTIAL = "differential"
V_NATIVE = "v-native"
EXEMPT = "exempt"

# differential — кейс сводится к вызовам с JSON-представимыми аргументами
# и результатами: захватываем вызовы из jest, проигрываем в V, сравниваем.
DIFFERENTIAL_SPECS = [
    "unit/errors.spec.js",
    "unit/utils.spec.js",
    "unit/packets.spec.js",
    "unit/validators/base.spec.js",
    "unit/validators/fastest.spec.js",
    "unit/validators/index.spec.js",
    "unit/serializers/base.spec.js",
    "unit/serializers/cbor.spec.js",
    "unit/serializers/index.spec.js",
    "unit/serializers/json-extended.spec.js",
    "unit/serializers/json.spec.js",
    "unit/serializers/msgpack.spec.js",
    "unit/serializers/notepack.spec.js",
    "unit/strategies/base.spec.js",
    "unit/strategies/cpu-usage.spec.js",
    "unit/strategies/index.spec.js",
    "unit/strategies/latency.spec.js",
    "unit/strategies/random.spec.js",
    "unit/strategies/round-robin.spec.js",
    "unit/strategies/shard.spec.js",
    "unit/metrics/types/base.spec.js",
    "unit/metrics/types/counter.spec.js",
    "unit/metrics/types/gauge.spec.js",
    "unit/metrics/types/histogram.spec.js",
    "unit/metrics/types/index.spec.js",
    "unit/metrics/types/info.spec.js",
    "unit/metrics/rates.spec.js",
    "unit/metrics/registry.spec.js",
    "unit/metrics/reporters/base.spec.js",
    "unit/metrics/reporters/console.spec.js",
    "unit/metrics/reporters/csv.spec.js",
    "unit/metrics/reporters/datadog.spec.js",
    "unit/metrics/reporters/event.spec.js",
    "unit/metrics/reporters/index.spec.js",
    "unit/metrics/reporters/prometheus.spec.js",
    "unit/metrics/reporters/statsd.spec.js",
    "unit/cachers/base.spec.js",
    "unit/cachers/memory.spec.js",
    "unit/cachers/memory-lru.spec.js",
    "unit/cachers/index.spec.js",
    "unit/cachers/lock.spec.js",
    "unit/cachers/redis.spec.js",
    "unit/lock.spec.js",
    "unit/async-storage.spec.js",
    "unit/health.spec.js",
    "unit/context.spec.js",
    "unit/service.spec.js",
    "unit/internals.spec.js",
    "unit/middleware.spec.js",
    "unit/logger-factory.spec.js",
    "unit/registry/node.spec.js",
    "unit/registry/node-catalog.spec.js",
    "unit/registry/action-catalog.spec.js",
    "unit/registry/event-catalog.spec.js",
    "unit/registry/service-catalog.spec.js",
    "unit/registry/service-item.spec.js",
    "unit/registry/endpoint.spec.js",
    "unit/registry/endpoint-action.spec.js",
    "unit/registry/endpoint-event.spec.js",
    "unit/registry/endpoint-list.spec.js",
    "unit/registry/registry.spec.js",
    "unit/registry/discoverers/base.spec.js",
    "unit/registry/discoverers/local.spec.js",
    "unit/registry/discoverers/index.spec.js",
    "unit/tracing/span.spec.js",
    "unit/tracing/rate-limiter.spec.js",
    "unit/loggers/base.spec.js",
    "unit/loggers/formatted.spec.js",
    "unit/loggers/console.spec.js",
    "unit/loggers/bunyan.spec.js",
    "unit/loggers/debug.spec.js",
    "unit/loggers/file.spec.js",
    "unit/loggers/log4js.spec.js",
    "unit/loggers/pino.spec.js",
    "unit/loggers/winston.spec.js",
    "unit/loggers/datadog.spec.js",
    "unit/loggers/index.spec.js",
    "unit/middlewares/action-hook.spec.js",
    "unit/middlewares/bulkhead.spec.js",
    "unit/middlewares/circuit-breaker.spec.js",
    "unit/middlewares/debounce.spec.js",
    "unit/middlewares/error-handler.spec.js",
    "unit/middlewares/fallback.spec.js",
    "unit/middlewares/metrics.spec.js",
    "unit/middlewares/retry.spec.js",
    "unit/middlewares/throttle.spec.js",
    "unit/middlewares/timeout.spec.js",
    "unit/middlewares/transmit/compression.spec.js",
    "unit/middlewares/transmit/encryption.spec.js",
    "unit/transporters/base.spec.js",
    "unit/transporters/fake.spec.js",
    "unit/transporters/index.spec.js",
    "unit/transporters/tcp/parser.spec.js",
    "integration/async-storage.spec.js",
    "integration/validator.spec.js",
    "integration/registry.spec.js",
    "integration/service-deps.spec.js",
    "integration/service-mixins.spec.js",
    "integration/service.lifecycle.spec.js",
    "integration/middlewares.spec.js",
    "integration/retry.spec.js",
    "integration/circuit-breaker.spec.js",
    "integration/event-balancer.spec.js",
    "integration/broker.spec.js",
    "integration/broker-internal.spec.js",
]

V_NATIVE_REASONS = {
    "unit/service-broker.spec.js": "моки jest на шесть модулей и Promise-контракт: вызов не сводится к паре (функция, аргументы)",
    "unit/transit.spec.js": "потоки, сокеты, таймеры, pendingRequests: результат зависит от событий транспорта",
    "unit/transporters/tcp.spec.js": "реальные TCP-сокеты и таймеры gossip",
    "unit/transporters/tcp/tcp-reader.spec.js": "сокеты и разбор кадров из сети",
    "unit/transporters/tcp/tcp-writer.spec.js": "сокеты, переподключение, таймеры",
    "unit/transporters/tcp/udp-broadcaster.spec.js": "UDP-сокеты и широковещание",
    "unit/transporters/amqp.spec.js": "внешний драйвер amqplib, async-очереди",
    "unit/transporters/amqp10.spec.js": "внешний драйвер rhea, async-очереди",
    "unit/transporters/kafka.spec.js": "внешний драйвер @platformatic/kafka",
    "unit/transporters/mqtt.spec.js": "внешний драйвер mqtt",
    "unit/transporters/nats.spec.js": "внешний драйвер nats",
    "unit/transporters/redis.spec.js": "внешний драйвер ioredis",
    "unit/registry/discoverers/redis.spec.js": "внешний клиент redis, интервалы heartbeat",
    "unit/registry/discoverers/etcd3.spec.js": "внешний клиент etcd3, watch-потоки",
    "unit/tracing/tracer.spec.js": "асинхронные экспортёры, батчи, таймеры",
    "unit/tracing/exporters/base.spec.js": "async-очереди и таймеры экспортёра",
    "unit/tracing/exporters/console.spec.js": "вывод в консоль и таймеры",
    "unit/tracing/exporters/datadog.spec.js": "HTTP-батчи (fetch), таймеры",
    "unit/tracing/exporters/event.spec.js": "события брокера, async",
    "unit/tracing/exporters/index.spec.js": "загрузка экспортёров через require",
    "unit/tracing/exporters/jaeger.spec.js": "внешний jaeger-client, UDP-отправка",
    "unit/tracing/exporters/newrelic.spec.js": "HTTP-батчи",
    "unit/tracing/exporters/zipkin.spec.js": "HTTP-батчи",
    "unit/middlewares/context-tracker.spec.js": "отложенное завершение сервиса, таймеры и промисы",
    "unit/middlewares/debugging/action-logger.spec.js": "консольный вывод и внутреннее состояние логгера",
    "unit/middlewares/debugging/transit-logger.spec.js": "консольный вывод и пакеты транспорта",
    "unit/middlewares/tracing.spec.js": "спаны и таймеры трейсера",
    "integration/broker-transit.spec.js": "два брокера и транспорт между ними",
    "integration/stream.spec.js": "потоки Node.js (Readable/PassThrough)",
    "integration/tracing.spec.js": "трейсинг сквозь вызовы, таймеры",
}

EXEMPT_REASONS = {
    "unit/cpu-usage.spec.js": "читает /proc и process.cpuUsage(): значения зависят от машины, сравнивать нечего",
}


def main() -> int:
    catalog = json.load(open(CATALOG, encoding="utf8"))
    per = {}
    for c in catalog["items"]:
        per[c["spec"]] = per.get(c["spec"], 0) + 1

    specs = {}
    for spec, n in sorted(per.items()):
        if spec in DIFFERENTIAL_SPECS:
            specs[spec] = {"cases": n, "bucket": DIFFERENTIAL, "reason": ""}
        elif spec in V_NATIVE_REASONS:
            specs[spec] = {"cases": n, "bucket": V_NATIVE, "reason": V_NATIVE_REASONS[spec]}
        elif spec in EXEMPT_REASONS:
            specs[spec] = {"cases": n, "bucket": EXEMPT, "reason": EXEMPT_REASONS[spec]}
        else:
            print("не классифицирован: %s (%d кейсов)" % (spec, n))
            return 1

    unlisted = [s for s in list(DIFFERENTIAL_SPECS) + list(V_NATIVE_REASONS) + list(EXEMPT_REASONS) if s not in per]
    if unlisted:
        print("в классификации есть отсутствующие спеки: %s" % ", ".join(unlisted))
        return 1

    out = {
        "source": "references/moleculer/test",
        "generated_by": "scripts/classify_specs.py",
        "buckets": {DIFFERENTIAL: 0, V_NATIVE: 0, EXEMPT: 0},
        "specs": specs,
    }
    for v in specs.values():
        out["buckets"][v["bucket"]] += v["cases"]

    with open(OUT, "w", encoding="utf8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
        f.write("\n")

    print("классифицировано %d кейсов в %d спеках: %s" % (
        catalog["cases"], len(specs),
        ", ".join("%s=%d" % (k, v) for k, v in out["buckets"].items())))
    return 0


if __name__ == "__main__":
    sys.exit(main())
