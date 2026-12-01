# План переноса MoleculerJS → Vanadium

Файлов в `src/` референса: **133**; компонент сильной связности: **133**.

Уровень 0 — файлы, не зависящие ни от одного другого файла репозитория (только от внешних пакетов и `node:*`).

Каждый следующий уровень зависит только от предыдущих. Переносим строго по уровням.


## Уровень 0 — 20 файл(ов)

| файл | строк | зависит от (внутри src/) | используется в |
| --- | --- | --- | --- |
| `async-storage.js` | 80 | — | `service-broker.js`, `tracing/tracer.js` |
| `constants.js` | 73 | — | `cachers/redis.js`, `middlewares/circuit-breaker.js`, `registry/discoverers/etcd3.js`, `registry/discoverers/redis.js`, `service-broker.js`, `transit.js`, `transporters/amqp.js`, `transporters/amqp10.js`, `transporters/kafka.js`, `transporters/mqtt.js`, `transporters/nats.js`, `transporters/redis.js… |
| `cpu-usage.js` | 75 | — | `metrics/commons.js`, `service-broker.js` |
| `errors.js` | 680 | — | `cachers/index.js`, `cachers/redis.js`, `context.js`, `internals.js`, `loggers/datadog.js`, `loggers/index.js`, `metrics/reporters/datadog.js`, `metrics/reporters/index.js`, `metrics/reporters/prometheus.js`, `metrics/types/index.js`, `middleware.js`, `middlewares/bulkhead.js`, `middlewares/context-… |
| `lock.js` | 50 | — | `cachers/memory-lru.js`, `cachers/memory.js` |
| `metrics/constants.js` | 244 | — | `metrics/commons.js`, `metrics/index.js`, `metrics/registry.js`, `metrics/reporters/console.js`, `metrics/reporters/csv.js`, `metrics/reporters/datadog.js`, `metrics/reporters/prometheus.js`, `metrics/reporters/statsd.js`, `metrics/types/counter.js`, `metrics/types/gauge.js`, `metrics/types/histogra… |
| `metrics/rates.js` | 79 | — | `metrics/types/gauge.js`, `metrics/types/histogram.js` |
| `metrics/types/base.js` | 187 | — | `metrics/index.js`, `metrics/types/gauge.js`, `metrics/types/histogram.js`, `metrics/types/index.js`, `metrics/types/info.js` |
| `middlewares/cacher.js` | 11 | — | `middlewares/index.js` |
| `middlewares/debounce.js` | 33 | — | `middlewares/index.js` |
| `middlewares/throttle.js` | 31 | — | `middlewares/index.js` |
| `middlewares/transmit/encryption.js` | 66 | — | `middlewares/index.js` |
| `packets.js` | 82 | — | `registry/discoverers/etcd3.js`, `registry/discoverers/redis.js`, `serializers/base.js`, `transit.js`, `transporters/amqp.js`, `transporters/amqp10.js`, `transporters/base.js`, `transporters/nats.js`, `transporters/tcp.js`, `transporters/tcp/constants.js` |
| `registry/discoverers/base.js` | 312 | — | `registry/discoverers/etcd3.js`, `registry/discoverers/index.js`, `registry/discoverers/local.js`, `registry/discoverers/redis.js` |
| `registry/endpoint.js` | 58 | — | `registry/endpoint-action.js`, `registry/endpoint-event.js` |
| `registry/node.js` | 137 | — | `registry/node-catalog.js`, `transporters/tcp.js` |
| `registry/service-item.js` | 93 | — | `registry/service-catalog.js` |
| `strategies/base.js` | 54 | — | `strategies/cpu-usage.js`, `strategies/index.js`, `strategies/latency.js`, `strategies/random.js`, `strategies/round-robin.js`, `strategies/shard.js` |
| `tracing/rate-limiter.js` | 56 | — | `tracing/tracer.js` |
| `tracing/span.js` | 234 | — | `tracing/index.js`, `tracing/tracer.js` |

## Уровень 1 — 18 файл(ов)

| файл | строк | зависит от (внутри src/) | используется в |
| --- | --- | --- | --- |
| `context.js` | 547 | `errors.js` | `service-broker.js` |
| `metrics/commons.js` | 524 | `cpu-usage.js`, `metrics/constants.js` | `metrics/registry.js` |
| `metrics/types/gauge.js` | 166 | `metrics/constants.js`, `metrics/rates.js`, `metrics/types/base.js` | `metrics/index.js`, `metrics/types/counter.js`, `metrics/types/index.js` |
| `metrics/types/info.js` | 119 | `metrics/constants.js`, `metrics/types/base.js` | `metrics/index.js`, `metrics/types/index.js` |
| `middlewares/context-tracker.js` | 139 | `errors.js` | `middlewares/index.js` |
| `middlewares/error-handler.js` | 81 | `errors.js` | `middlewares/index.js` |
| `registry/discoverers/local.js` | 86 | `registry/discoverers/base.js` | `registry/discoverers/index.js` |
| `registry/endpoint-action.js` | 59 | `registry/endpoint.js` | `registry/action-catalog.js`, `registry/registry.js` |
| `registry/endpoint-event.js` | 57 | `registry/endpoint.js` | `registry/event-catalog.js` |
| `registry/endpoint-list.js` | 286 | `errors.js` | `registry/action-catalog.js`, `registry/event-catalog.js` |
| `serializers/base.js` | 223 | `packets.js` | `serializers/cbor.js`, `serializers/index.js`, `serializers/json-extended.js`, `serializers/json.js`, `serializers/msgpack.js`, `serializers/notepack.js` |
| `strategies/cpu-usage.js` | 109 | `strategies/base.js` | `strategies/index.js` |
| `strategies/latency.js` | 260 | `strategies/base.js` | `strategies/index.js` |
| `strategies/random.js` | 40 | `strategies/base.js` | `strategies/index.js` |
| `strategies/round-robin.js` | 49 | `strategies/base.js` | `strategies/index.js` |
| `transporters/tcp/constants.js` | 79 | `packets.js` | `transporters/tcp.js`, `transporters/tcp/parser.js`, `transporters/tcp/tcp-writer.js` |
| `utils.js` | 541 | `errors.js` | `cachers/base.js`, `cachers/index.js`, `cachers/memory-lru.js`, `cachers/memory.js`, `health.js`, `internals.js`, `logger-factory.js`, `loggers/base.js`, `loggers/bunyan.js`, `loggers/datadog.js`, `loggers/debug.js`, `loggers/file.js`, `loggers/formatted.js`, `loggers/index.js`, `loggers/log4js.js`,… |
| `validators/base.js` | 160 | `errors.js` | `validators/fastest.js`, `validators/index.js` |

## Уровень 2 — 28 файл(ов)

| файл | строк | зависит от (внутри src/) | используется в |
| --- | --- | --- | --- |
| `health.js` | 125 | `utils.js` | `service-broker.js` |
| `internals.js` | 181 | `errors.js`, `utils.js` | `service-broker.js` |
| `loggers/base.js` | 96 | `utils.js` | `loggers/bunyan.js`, `loggers/datadog.js`, `loggers/debug.js`, `loggers/formatted.js`, `loggers/index.js`, `loggers/log4js.js`, `loggers/pino.js`, `loggers/winston.js` |
| `metrics/reporters/base.js` | 135 | `utils.js` | `metrics/reporters/console.js`, `metrics/reporters/csv.js`, `metrics/reporters/datadog.js`, `metrics/reporters/event.js`, `metrics/reporters/index.js`, `metrics/reporters/prometheus.js`, `metrics/reporters/statsd.js` |
| `metrics/types/counter.js` | 49 | `metrics/constants.js`, `metrics/types/gauge.js` | `metrics/index.js`, `metrics/types/index.js` |
| `metrics/types/histogram.js` | 430 | `metrics/constants.js`, `metrics/rates.js`, `metrics/types/base.js`, `utils.js` | `metrics/index.js`, `metrics/types/index.js` |
| `middlewares/action-hook.js` | 217 | `utils.js` | `middlewares/index.js` |
| `middlewares/debugging/action-logger.js` | 184 | `utils.js` | `middlewares/index.js` |
| `middlewares/debugging/transit-logger.js` | 143 | `utils.js` | `middlewares/index.js` |
| `middlewares/hot-reload.js` | 406 | `utils.js` | `middlewares/index.js` |
| `middlewares/tracing.js` | 266 | `utils.js` | `middlewares/index.js` |
| `middlewares/transmit/compression.js` | 109 | `utils.js` | `middlewares/index.js` |
| `middlewares/validator.js` | 17 | `utils.js` | `middlewares/index.js` |
| `registry/node-catalog.js` | 244 | `registry/node.js`, `utils.js` | `registry/registry.js` |
| `registry/service-catalog.js` | 271 | `registry/service-item.js`, `utils.js` | `registry/registry.js` |
| `serializers/cbor.js` | 94 | `serializers/base.js` | `serializers/index.js` |
| `serializers/json-extended.js` | 170 | `serializers/base.js`, `utils.js` | `serializers/index.js` |
| `serializers/json.js` | 58 | `serializers/base.js` | `serializers/index.js` |
| `serializers/msgpack.js` | 75 | `serializers/base.js` | `serializers/index.js` |
| `serializers/notepack.js` | 71 | `serializers/base.js` | `serializers/index.js` |
| `service.js` | 820 | `errors.js`, `utils.js` | `service-broker.js` |
| `strategies/shard.js` | 179 | `strategies/base.js`, `utils.js` | `strategies/index.js` |
| `tracing/exporters/base.js` | 136 | `utils.js` | `tracing/exporters/console.js`, `tracing/exporters/datadog-simple.js`, `tracing/exporters/datadog.js`, `tracing/exporters/event.js`, `tracing/exporters/index.js`, `tracing/exporters/jaeger.js`, `tracing/exporters/newrelic.js`, `tracing/exporters/zipkin.js` |
| `transporters/base.js` | 395 | `errors.js`, `packets.js`, `utils.js` | `transporters/amqp.js`, `transporters/amqp10.js`, `transporters/fake.js`, `transporters/index.js`, `transporters/kafka.js`, `transporters/mqtt.js`, `transporters/nats.js`, `transporters/redis.js`, `transporters/tcp.js` |
| `transporters/tcp/parser.js` | 101 | `transporters/tcp/constants.js` | `transporters/tcp/tcp-reader.js` |
| `transporters/tcp/tcp-writer.js` | 223 | `errors.js`, `transporters/tcp/constants.js` | `transporters/tcp.js` |
| `transporters/tcp/udp-broadcaster.js` | 330 | `utils.js` | `transporters/tcp.js` |
| `validators/fastest.js` | 86 | `errors.js`, `validators/base.js` | `validators/index.js` |

## Уровень 3 — 32 файл(ов)

| файл | строк | зависит от (внутри src/) | используется в |
| --- | --- | --- | --- |
| `loggers/bunyan.js` | 83 | `loggers/base.js`, `utils.js` | `loggers/index.js` |
| `loggers/datadog.js` | 197 | `errors.js`, `loggers/base.js`, `utils.js` | `loggers/index.js` |
| `loggers/debug.js` | 88 | `loggers/base.js`, `utils.js` | `loggers/index.js` |
| `loggers/formatted.js` | 244 | `loggers/base.js`, `utils.js` | `loggers/console.js`, `loggers/file.js`, `loggers/index.js` |
| `loggers/log4js.js` | 97 | `loggers/base.js`, `utils.js` | `loggers/index.js` |
| `loggers/pino.js` | 91 | `loggers/base.js`, `utils.js` | `loggers/index.js` |
| `loggers/winston.js` | 110 | `loggers/base.js`, `utils.js` | `loggers/index.js` |
| `metrics/reporters/console.js` | 235 | `metrics/constants.js`, `metrics/reporters/base.js`, `utils.js` | `metrics/reporters/index.js` |
| `metrics/reporters/csv.js` | 259 | `metrics/constants.js`, `metrics/reporters/base.js`, `utils.js` | `metrics/reporters/index.js` |
| `metrics/reporters/datadog.js` | 333 | `errors.js`, `metrics/constants.js`, `metrics/reporters/base.js`, `utils.js` | `metrics/reporters/index.js` |
| `metrics/reporters/event.js` | 107 | `metrics/reporters/base.js` | `metrics/reporters/index.js` |
| `metrics/reporters/prometheus.js` | 318 | `errors.js`, `metrics/constants.js`, `metrics/reporters/base.js`, `utils.js` | `metrics/reporters/index.js` |
| `metrics/reporters/statsd.js` | 228 | `metrics/constants.js`, `metrics/reporters/base.js` | `metrics/reporters/index.js` |
| `metrics/types/index.js` | 62 | `errors.js`, `metrics/types/base.js`, `metrics/types/counter.js`, `metrics/types/gauge.js`, `metrics/types/histogram.js`, `metrics/types/info.js` | `metrics/registry.js` |
| `serializers/index.js` | 59 | `errors.js`, `serializers/base.js`, `serializers/cbor.js`, `serializers/json-extended.js`, `serializers/json.js`, `serializers/msgpack.js`, `serializers/notepack.js`, `utils.js` | `cachers/redis.js`, `registry/discoverers/etcd3.js`, `registry/discoverers/redis.js`, `service-broker.js` |
| `strategies/index.js` | 58 | `errors.js`, `strategies/base.js`, `strategies/cpu-usage.js`, `strategies/latency.js`, `strategies/random.js`, `strategies/round-robin.js`, `strategies/shard.js`, `utils.js` | `registry/action-catalog.js`, `registry/event-catalog.js`, `registry/registry.js` |
| `tracing/exporters/console.js` | 321 | `tracing/exporters/base.js`, `utils.js` | `tracing/exporters/index.js` |
| `tracing/exporters/datadog-simple.js` | 165 | `tracing/exporters/base.js`, `utils.js` | `tracing/exporters/index.js` |
| `tracing/exporters/datadog.js` | 308 | `tracing/exporters/base.js`, `utils.js` | `tracing/exporters/index.js` |
| `tracing/exporters/event.js` | 157 | `tracing/exporters/base.js`, `utils.js` | `tracing/exporters/index.js` |
| `tracing/exporters/jaeger.js` | 332 | `tracing/exporters/base.js`, `utils.js` | `tracing/exporters/index.js` |
| `tracing/exporters/newrelic.js` | 239 | `tracing/exporters/base.js`, `utils.js` | `tracing/exporters/index.js` |
| `tracing/exporters/zipkin.js` | 227 | `tracing/exporters/base.js`, `utils.js` | `tracing/exporters/index.js` |
| `transporters/amqp.js` | 502 | `constants.js`, `packets.js`, `transporters/base.js`, `utils.js` | `transporters/index.js` |
| `transporters/amqp10.js` | 626 | `constants.js`, `packets.js`, `transporters/base.js`, `utils.js` | `transporters/index.js` |
| `transporters/fake.js` | 120 | `transporters/base.js` | `transporters/index.js` |
| `transporters/kafka.js` | 398 | `constants.js`, `transporters/base.js` | `transporters/index.js` |
| `transporters/mqtt.js` | 211 | `constants.js`, `transporters/base.js` | `transporters/index.js` |
| `transporters/nats.js` | 230 | `constants.js`, `packets.js`, `transporters/base.js` | `transporters/index.js` |
| `transporters/redis.js` | 221 | `constants.js`, `errors.js`, `transporters/base.js`, `utils.js` | `transporters/index.js` |
| `transporters/tcp/tcp-reader.js` | 151 | `transporters/tcp/parser.js` | `transporters/tcp.js` |
| `validators/index.js` | 62 | `errors.js`, `utils.js`, `validators/base.js`, `validators/fastest.js` | `service-broker.js` |

## Уровень 4 — 7 файл(ов)

| файл | строк | зависит от (внутри src/) | используется в |
| --- | --- | --- | --- |
| `loggers/console.js` | 82 | `loggers/formatted.js` | `loggers/index.js` |
| `loggers/file.js` | 165 | `loggers/formatted.js`, `utils.js` | `loggers/index.js` |
| `metrics/reporters/index.js` | 59 | `errors.js`, `metrics/reporters/base.js`, `metrics/reporters/console.js`, `metrics/reporters/csv.js`, `metrics/reporters/datadog.js`, `metrics/reporters/event.js`, `metrics/reporters/prometheus.js`, `metrics/reporters/statsd.js`, `utils.js` | `metrics/index.js`, `metrics/registry.js` |
| `registry/action-catalog.js` | 193 | `registry/endpoint-action.js`, `registry/endpoint-list.js`, `strategies/index.js` | `registry/registry.js` |
| `registry/event-catalog.js` | 313 | `registry/endpoint-event.js`, `registry/endpoint-list.js`, `strategies/index.js`, `utils.js` | `registry/registry.js` |
| `tracing/exporters/index.js` | 61 | `errors.js`, `tracing/exporters/base.js`, `tracing/exporters/console.js`, `tracing/exporters/datadog-simple.js`, `tracing/exporters/datadog.js`, `tracing/exporters/event.js`, `tracing/exporters/jaeger.js`, `tracing/exporters/newrelic.js`, `tracing/exporters/zipkin.js`, `utils.js` | `tracing/index.js`, `tracing/tracer.js` |
| `transporters/tcp.js` | 825 | `errors.js`, `packets.js`, `registry/node.js`, `transporters/base.js`, `transporters/tcp/constants.js`, `transporters/tcp/tcp-reader.js`, `transporters/tcp/tcp-writer.js`, `transporters/tcp/udp-broadcaster.js`, `utils.js` | `transporters/index.js` |

## Уровень 5 — 4 файл(ов)

| файл | строк | зависит от (внутри src/) | используется в |
| --- | --- | --- | --- |
| `loggers/index.js` | 65 | `errors.js`, `loggers/base.js`, `loggers/bunyan.js`, `loggers/console.js`, `loggers/datadog.js`, `loggers/debug.js`, `loggers/file.js`, `loggers/formatted.js`, `loggers/log4js.js`, `loggers/pino.js`, `loggers/winston.js`, `utils.js` | `logger-factory.js` |
| `metrics/registry.js` | 442 | `metrics/commons.js`, `metrics/constants.js`, `metrics/reporters/index.js`, `metrics/types/index.js`, `utils.js` | `metrics/index.js` |
| `tracing/tracer.js` | 338 | `async-storage.js`, `tracing/exporters/index.js`, `tracing/rate-limiter.js`, `tracing/span.js`, `utils.js` | `tracing/index.js` |
| `transporters/index.js` | 75 | `errors.js`, `transporters/amqp.js`, `transporters/amqp10.js`, `transporters/base.js`, `transporters/fake.js`, `transporters/kafka.js`, `transporters/mqtt.js`, `transporters/nats.js`, `transporters/redis.js`, `transporters/tcp.js`, `utils.js` | `service-broker.js` |

## Уровень 6 — 3 файл(ов)

| файл | строк | зависит от (внутри src/) | используется в |
| --- | --- | --- | --- |
| `logger-factory.js` | 180 | `loggers/index.js`, `utils.js` | `service-broker.js` |
| `metrics/index.js` | 32 | `metrics/constants.js`, `metrics/registry.js`, `metrics/reporters/index.js`, `metrics/types/base.js`, `metrics/types/counter.js`, `metrics/types/gauge.js`, `metrics/types/histogram.js`, `metrics/types/info.js` | `cachers/base.js`, `cachers/memory-lru.js`, `cachers/memory.js`, `cachers/redis.js`, `middlewares/bulkhead.js`, `middlewares/circuit-breaker.js`, `middlewares/fallback.js`, `middlewares/metrics.js`, `middlewares/retry.js`, `middlewares/timeout.js`, `registry/discoverers/etcd3.js`, `registry/discover… |
| `tracing/index.js` | 13 | `tracing/exporters/index.js`, `tracing/span.js`, `tracing/tracer.js` | `service-broker.js` |

## Уровень 7 — 10 файл(ов)

| файл | строк | зависит от (внутри src/) | используется в |
| --- | --- | --- | --- |
| `cachers/base.js` | 535 | `metrics/index.js`, `utils.js` | `cachers/index.js`, `cachers/memory-lru.js`, `cachers/memory.js`, `cachers/redis.js` |
| `middlewares/bulkhead.js` | 304 | `errors.js`, `metrics/index.js` | `middlewares/index.js` |
| `middlewares/circuit-breaker.js` | 375 | `constants.js`, `metrics/index.js` | `middlewares/index.js` |
| `middlewares/fallback.js` | 98 | `errors.js`, `metrics/index.js`, `utils.js` | `middlewares/index.js` |
| `middlewares/metrics.js` | 447 | `metrics/index.js` | `middlewares/index.js` |
| `middlewares/retry.js` | 101 | `metrics/index.js` | `middlewares/index.js` |
| `middlewares/timeout.js` | 80 | `errors.js`, `metrics/index.js` | `middlewares/index.js` |
| `registry/discoverers/etcd3.js` | 415 | `constants.js`, `metrics/index.js`, `packets.js`, `registry/discoverers/base.js`, `serializers/index.js`, `utils.js` | `registry/discoverers/index.js` |
| `registry/discoverers/redis.js` | 478 | `constants.js`, `errors.js`, `metrics/index.js`, `packets.js`, `registry/discoverers/base.js`, `serializers/index.js`, `utils.js` | `registry/discoverers/index.js` |
| `transit.js` | 1508 | `constants.js`, `errors.js`, `metrics/index.js`, `packets.js` | `service-broker.js` |

## Уровень 8 — 5 файл(ов)

| файл | строк | зависит от (внутри src/) | используется в |
| --- | --- | --- | --- |
| `cachers/memory-lru.js` | 281 | `cachers/base.js`, `lock.js`, `metrics/index.js`, `utils.js` | `cachers/index.js` |
| `cachers/memory.js` | 292 | `cachers/base.js`, `lock.js`, `metrics/index.js`, `utils.js` | `cachers/index.js` |
| `cachers/redis.js` | 503 | `cachers/base.js`, `constants.js`, `errors.js`, `metrics/index.js`, `serializers/index.js` | `cachers/index.js` |
| `middlewares/index.js` | 43 | `middlewares/action-hook.js`, `middlewares/bulkhead.js`, `middlewares/cacher.js`, `middlewares/circuit-breaker.js`, `middlewares/context-tracker.js`, `middlewares/debounce.js`, `middlewares/debugging/action-logger.js`, `middlewares/debugging/transit-logger.js`, `middlewares/error-handler.js`, `middl… | `middleware.js` |
| `registry/discoverers/index.js` | 62 | `errors.js`, `registry/discoverers/base.js`, `registry/discoverers/etcd3.js`, `registry/discoverers/local.js`, `registry/discoverers/redis.js`, `utils.js` | `registry/registry.js` |

## Уровень 9 — 3 файл(ов)

| файл | строк | зависит от (внутри src/) | используется в |
| --- | --- | --- | --- |
| `cachers/index.js` | 59 | `cachers/base.js`, `cachers/memory-lru.js`, `cachers/memory.js`, `cachers/redis.js`, `errors.js`, `utils.js` | `service-broker.js` |
| `middleware.js` | 344 | `errors.js`, `middlewares/index.js`, `utils.js` | `service-broker.js` |
| `registry/registry.js` | 614 | `metrics/index.js`, `registry/action-catalog.js`, `registry/discoverers/index.js`, `registry/endpoint-action.js`, `registry/event-catalog.js`, `registry/node-catalog.js`, `registry/service-catalog.js`, `strategies/index.js`, `utils.js` | `registry/index.js` |

## Уровень 10 — 1 файл(ов)

| файл | строк | зависит от (внутри src/) | используется в |
| --- | --- | --- | --- |
| `registry/index.js` | 11 | `registry/registry.js` | `service-broker.js` |

## Уровень 11 — 1 файл(ов)

| файл | строк | зависит от (внутри src/) | используется в |
| --- | --- | --- | --- |
| `service-broker.js` | 1906 | `async-storage.js`, `cachers/index.js`, `constants.js`, `context.js`, `cpu-usage.js`, `errors.js`, `health.js`, `internals.js`, `logger-factory.js`, `metrics/index.js`, `middleware.js`, `registry/index.js`, `serializers/index.js`, `service.js`, `tracing/index.js`, `transit.js`, `transporters/index.j… | `runner.js` |

## Уровень 12 — 1 файл(ов)

| файл | строк | зависит от (внутри src/) | используется в |
| --- | --- | --- | --- |
| `runner.js` | 592 | `service-broker.js`, `utils.js` | — |
