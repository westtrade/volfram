# План покрытия тестов MoleculerJS в V-порте `volfram`

Сгенерировано `scripts/gen_parity_plan.py`; правится через план-скрипт, а не руками.

## Что считается «покрытым»

Каждый кейс из `references/moleculer/test` получает одну из двух судеб:

1. **Дифференциальный кейс** (`differential`). Кейс сводится к вызовам с JSON-представимыми аргументами и результатами. Вызовы снимаются инструментированным прогоном JS-тестов (`scripts/parity/capture.js` → `.capture/calls.jsonl`), затем повторяются на V-реализации (`scripts/parity/replay/`) и сравниваются с эталоном. Кейс покрыт, когда все его вызовы дают совпадение.
2. **Родной кейс** (`v-native`). Кейс требует сокетов, таймеров, промисов или внешних драйверов и дифференциально не проигрывается. Он покрыт, когда в V-тестах есть тест с маркером `// case: <id>` и тот же сценарий.

Исключение (`exempt`) — кейс, который в принципе не относится к порту (например, чтение `/proc` в `unit/cpu-usage.spec.js`).

## Объём

| класс | кейсов |
| --- | ---: |
| differential | 1522 |
| v-native | 801 |
| exempt | 2 |
| **всего** | **2325** |

## Покрытие кейсов

Кейс покрыт, когда **все** его вызовы совпали с эталоном. `нет реализации` — в порте нет операции (это пробел, а не проверка); `без вызовов` — кейс не выражается JSON-вызовами (сокеты, таймеры, промисы, моки); `вызов не выразился` — вызов был, но аргумент или результат не кодируется проводом (класс-инстанс, функция, сокет).

| исход | кейсов |
| --- | ---: |
| покрыто | 1659 |
| вызов не выразился | 219 |
| без вызовов | 447 |
| **всего** | **2325** |

## Порядок работ

### Фаза 1. Чистые функции

Вход и выход — JSON-значения, живое окружение не нужно: кейс можно проиграть в обе стороны (JS-эталон → V, V → JS-эталон).

| спек | кейсов | класс | статус | покрытие |
| --- | ---: | --- | --- | --- |
| `unit/utils.spec.js` | 41 | differential | проигрывается | ✅27 ·14 |
| `unit/errors.spec.js` | 51 | differential | проигрывается | ✅47 ~2 ·2 |
| `unit/packets.spec.js` | 3 | differential | проигрывается | ·3 |
| `unit/validators/fastest.spec.js` | 9 | differential | проигрывается | ✅7 ·2 |
| `unit/validators/base.spec.js` | 19 | differential | проигрывается | ✅11 ~6 ·2 |
| `unit/serializers/base.spec.js` | 26 | differential | проигрывается | ✅25 ·1 |
| `unit/serializers/json.spec.js` | 2 | differential | проигрывается | ✅1 ·1 |
| `unit/serializers/json-extended.spec.js` | 12 | differential | проигрывается | ✅10 ·2 |
| `unit/serializers/cbor.spec.js` | 10 | differential | проигрывается | ✅9 ·1 |
| `unit/serializers/msgpack.spec.js` | 6 | differential | проигрывается | ✅5 ·1 |
| `unit/serializers/notepack.spec.js` | 6 | differential | проигрывается | ✅5 ·1 |

### Фаза 2. Каталоги и реестр

Состояние — обычные структуры, но методы принимают живые endpoint-объекты; проигрыватель работает по снимкам аргументов.

| спек | кейсов | класс | статус | покрытие |
| --- | ---: | --- | --- | --- |
| `unit/registry/endpoint.spec.js` | 3 | differential | проигрывается | ·3 |
| `unit/registry/endpoint-list.spec.js` | 33 | differential | проигрывается | ✅28 ~3 ·2 |
| `unit/registry/node.spec.js` | 8 | differential | проигрывается | ✅6 ~1 ·1 |
| `unit/registry/node-catalog.spec.js` | 13 | differential | проигрывается | ✅9 ~3 ·1 |
| `unit/registry/service-catalog.spec.js` | 11 | differential | проигрывается | ✅9 ~1 ·1 |
| `unit/registry/service-item.spec.js` | 8 | differential | проигрывается | ✅6 ·2 |
| `unit/registry/action-catalog.spec.js` | 9 | differential | проигрывается | ✅7 ~1 ·1 |
| `unit/registry/event-catalog.spec.js` | 23 | differential | проигрывается | ✅19 ~3 ·1 |
| `unit/registry/registry.spec.js` | 41 | differential | проигрывается | ✅40 ·1 |
| `unit/strategies/base.spec.js` | 2 | differential | проигрывается | ·2 |
| `unit/strategies/random.spec.js` | 1 | differential | проигрывается | ✅1 |
| `unit/strategies/round-robin.spec.js` | 1 | differential | проигрывается | ✅1 |
| `unit/strategies/shard.spec.js` | 21 | differential | проигрывается | ✅15 ~3 ·3 |
| `unit/strategies/latency.spec.js` | 20 | differential | проигрывается | ✅20 |
| `unit/strategies/cpu-usage.spec.js` | 4 | differential | проигрывается | ✅4 |

### Фаза 3. Метрики, кэшеры, логгеры

Значения считаются в памяти, но часть методов пишет в stdout/файлы — для них сверяется только возвращаемое значение и побочные вызовы.

| спек | кейсов | класс | статус | покрытие |
| --- | ---: | --- | --- | --- |
| `unit/metrics/registry.spec.js` | 51 | differential | проигрывается | ✅46 ~5 |
| `unit/metrics/types/base.spec.js` | 12 | differential | проигрывается | ✅10 ·2 |
| `unit/metrics/types/counter.spec.js` | 9 | differential | проигрывается | ✅8 ·1 |
| `unit/metrics/types/gauge.spec.js` | 10 | differential | проигрывается | ✅8 ·2 |
| `unit/metrics/types/histogram.spec.js` | 35 | differential | проигрывается | ✅25 ·10 |
| `unit/metrics/types/info.spec.js` | 7 | differential | проигрывается | ✅6 ·1 |
| `unit/metrics/rates.spec.js` | 8 | differential | проигрывается | ✅6 ·2 |
| `unit/metrics/reporters/base.spec.js` | 12 | differential | проигрывается | ✅12 |
| `unit/metrics/reporters/console.spec.js` | 7 | differential | проигрывается | ✅7 |
| `unit/metrics/reporters/csv.spec.js` | 12 | differential | проигрывается | ✅12 |
| `unit/metrics/reporters/datadog.spec.js` | 9 | differential | проигрывается | ✅9 |
| `unit/metrics/reporters/event.spec.js` | 8 | differential | проигрывается | ✅8 |
| `unit/metrics/reporters/prometheus.spec.js` | 10 | differential | проигрывается | ✅10 |
| `unit/metrics/reporters/statsd.spec.js` | 14 | differential | проигрывается | ✅12 ·2 |
| `unit/cachers/base.spec.js` | 28 | differential | проигрывается | ✅25 ·3 |
| `unit/cachers/index.spec.js` | 15 | differential | проигрывается | ✅14 ~1 |
| `unit/cachers/memory.spec.js` | 34 | differential | проигрывается | ✅31 ~2 ·1 |
| `unit/cachers/memory-lru.spec.js` | 31 | differential | проигрывается | ✅28 ·3 |
| `unit/cachers/lock.spec.js` | 5 | differential | проигрывается | ✅3 ~2 |
| `unit/loggers/base.spec.js` | 8 | differential | проигрывается | ✅3 ~2 ·3 |
| `unit/loggers/console.spec.js` | 6 | differential | проигрывается | ✅4 ·2 |
| `unit/loggers/formatted.spec.js` | 19 | differential | проигрывается | ✅8 ~2 ·9 |
| `unit/loggers/file.spec.js` | 14 | differential | проигрывается | ✅12 ~2 |
| `unit/loggers/datadog.spec.js` | 16 | differential | проигрывается | ✅10 ~4 ·2 |
| `unit/logger-factory.spec.js` | 16 | differential | проигрывается | ✅14 ~1 ·1 |

### Фаза 4. Контекст, сервис, middleware

Методы принимают объекты брокера и промисы: в V-проигрывателе они вызываются с восстановленным состоянием, промисы заменяются на синхронный результат.

| спек | кейсов | класс | статус | покрытие |
| --- | ---: | --- | --- | --- |
| `unit/context.spec.js` | 47 | differential | проигрывается | ✅47 |
| `unit/service.spec.js` | 79 | differential | проигрывается | ✅74 ~5 |
| `unit/middleware.spec.js` | 15 | differential | проигрывается | ✅9 ~5 ·1 |
| `unit/middlewares/metrics.spec.js` | 25 | differential | проигрывается | ✅16 ·9 |
| `unit/middlewares/tracing.spec.js` | 38 | v-native | родной V-тест | ✅38 |
| `unit/service-broker.spec.js` | 155 | v-native | родной V-тест | ✅127 ~27 ·1 |
| `unit/internals.spec.js` | 8 | differential | проигрывается | ✅8 |
| `unit/health.spec.js` | 1 | differential | проигрывается | ✅1 |
| `unit/async-storage.spec.js` | 14 | differential | проигрывается | ✅13 ·1 |
| `unit/lock.spec.js` | 3 | differential | проигрывается | ✅3 |

### Фаза 5. Транспорт, transit, трейсинг

Нужны сокеты, таймеры и фейковые драйверы: кейс проигрывается дифференциально только там, где удаётся снять аргументы; остальное покрывается родными V-тестами по тому же сценарию.

| спек | кейсов | класс | статус | покрытие |
| --- | ---: | --- | --- | --- |
| `unit/transit.spec.js` | 113 | v-native | родной V-тест | ✅62 ~42 ·9 |
| `unit/transporters/base.spec.js` | 37 | differential | проигрывается | ✅14 ~21 ·2 |
| `unit/transporters/index.spec.js` | 26 | differential | проигрывается | ✅25 ~1 |
| `unit/transporters/fake.spec.js` | 5 | differential | проигрывается | ✅4 ·1 |
| `unit/transporters/tcp.spec.js` | 54 | v-native | родной V-тест | ·54 |
| `unit/transporters/tcp/tcp-reader.spec.js` | 10 | v-native | родной V-тест | ✅7 ~2 ·1 |
| `unit/transporters/tcp/tcp-writer.spec.js` | 18 | v-native | родной V-тест | ✅11 ~6 ·1 |
| `unit/transporters/tcp/udp-broadcaster.spec.js` | 19 | v-native | родной V-тест | ✅14 ~4 ·1 |
| `unit/transporters/redis.spec.js` | 12 | v-native | родной V-тест | ✅4 ·8 |
| `unit/transporters/nats.spec.js` | 19 | v-native | родной V-тест | ✅14 ·5 |
| `unit/transporters/mqtt.spec.js` | 17 | v-native | родной V-тест | ✅14 ·3 |
| `unit/transporters/amqp.spec.js` | 23 | v-native | родной V-тест | ✅20 ·3 |
| `unit/transporters/amqp10.spec.js` | 21 | v-native | родной V-тест | ✅18 ·3 |
| `unit/transporters/kafka.spec.js` | 22 | v-native | родной V-тест | ✅18 ·4 |
| `unit/tracing/tracer.spec.js` | 24 | v-native | родной V-тест | ✅24 |
| `unit/tracing/span.spec.js` | 16 | differential | проигрывается | ✅8 ~8 |
| `unit/tracing/rate-limiter.spec.js` | 7 | differential | проигрывается | ✅4 ·3 |
| `unit/tracing/exporters/base.spec.js` | 11 | v-native | родной V-тест | ✅9 ·2 |
| `unit/tracing/exporters/console.spec.js` | 12 | v-native | родной V-тест | ✅10 ·2 |
| `unit/tracing/exporters/datadog.spec.js` | 22 | v-native | родной V-тест | ✅20 ·2 |
| `unit/tracing/exporters/event.spec.js` | 22 | v-native | родной V-тест | ✅20 ~2 |
| `unit/tracing/exporters/jaeger.spec.js` | 29 | v-native | родной V-тест | ✅26 ~1 ·2 |
| `unit/tracing/exporters/newrelic.spec.js` | 15 | v-native | родной V-тест | ✅13 ·2 |
| `unit/tracing/exporters/zipkin.spec.js` | 15 | v-native | родной V-тест | ✅13 ·2 |

### Фаза 6. Интеграция

Сценарии с несколькими брокерами: сверяется итоговое состояние, а не каждый промежуточный вызов.

| спек | кейсов | класс | статус | покрытие |
| --- | ---: | --- | --- | --- |
| `integration/async-storage.spec.js` | 2 | differential | проигрывается | ·2 |
| `integration/broker.spec.js` | 14 | differential | проигрывается | ·14 |
| `integration/broker-internal.spec.js` | 10 | differential | проигрывается | ·10 |
| `integration/broker-transit.spec.js` | 7 | v-native | родной V-тест | ·7 |
| `integration/circuit-breaker.spec.js` | 4 | differential | проигрывается | ·4 |
| `integration/event-balancer.spec.js` | 31 | differential | проигрывается | ·31 |
| `integration/middlewares.spec.js` | 22 | differential | проигрывается | ·22 |
| `integration/registry.spec.js` | 10 | differential | проигрывается | ·10 |
| `integration/retry.spec.js` | 3 | differential | проигрывается | ·3 |
| `integration/service-deps.spec.js` | 4 | differential | проигрывается | ·4 |
| `integration/service-mixins.spec.js` | 30 | differential | проигрывается | ·30 |
| `integration/service.lifecycle.spec.js` | 11 | differential | проигрывается | ·11 |
| `integration/stream.spec.js` | 12 | v-native | родной V-тест | ·12 |
| `integration/tracing.spec.js` | 2 | v-native | родной V-тест | ·2 |
| `integration/validator.spec.js` | 3 | differential | проигрывается | ·3 |

## Все спеки

| спек | кейсов | класс |
| --- | ---: | --- |
| `integration/async-storage.spec.js` | 2 | differential |
| `integration/broker-internal.spec.js` | 10 | differential |
| `integration/broker-transit.spec.js` | 7 | v-native |
| `integration/broker.spec.js` | 14 | differential |
| `integration/circuit-breaker.spec.js` | 4 | differential |
| `integration/event-balancer.spec.js` | 31 | differential |
| `integration/middlewares.spec.js` | 22 | differential |
| `integration/registry.spec.js` | 10 | differential |
| `integration/retry.spec.js` | 3 | differential |
| `integration/service-deps.spec.js` | 4 | differential |
| `integration/service-mixins.spec.js` | 30 | differential |
| `integration/service.lifecycle.spec.js` | 11 | differential |
| `integration/stream.spec.js` | 12 | v-native |
| `integration/tracing.spec.js` | 2 | v-native |
| `integration/validator.spec.js` | 3 | differential |
| `unit/async-storage.spec.js` | 14 | differential |
| `unit/cachers/base.spec.js` | 28 | differential |
| `unit/cachers/index.spec.js` | 15 | differential |
| `unit/cachers/lock.spec.js` | 5 | differential |
| `unit/cachers/memory-lru.spec.js` | 31 | differential |
| `unit/cachers/memory.spec.js` | 34 | differential |
| `unit/cachers/redis.spec.js` | 47 | differential |
| `unit/context.spec.js` | 47 | differential |
| `unit/cpu-usage.spec.js` | 2 | exempt |
| `unit/errors.spec.js` | 51 | differential |
| `unit/health.spec.js` | 1 | differential |
| `unit/internals.spec.js` | 8 | differential |
| `unit/lock.spec.js` | 3 | differential |
| `unit/logger-factory.spec.js` | 16 | differential |
| `unit/loggers/base.spec.js` | 8 | differential |
| `unit/loggers/bunyan.spec.js` | 8 | differential |
| `unit/loggers/console.spec.js` | 6 | differential |
| `unit/loggers/datadog.spec.js` | 16 | differential |
| `unit/loggers/debug.spec.js` | 7 | differential |
| `unit/loggers/file.spec.js` | 14 | differential |
| `unit/loggers/formatted.spec.js` | 19 | differential |
| `unit/loggers/index.spec.js` | 21 | differential |
| `unit/loggers/log4js.spec.js` | 9 | differential |
| `unit/loggers/pino.spec.js` | 8 | differential |
| `unit/loggers/winston.spec.js` | 9 | differential |
| `unit/metrics/rates.spec.js` | 8 | differential |
| `unit/metrics/registry.spec.js` | 51 | differential |
| `unit/metrics/reporters/base.spec.js` | 12 | differential |
| `unit/metrics/reporters/console.spec.js` | 7 | differential |
| `unit/metrics/reporters/csv.spec.js` | 12 | differential |
| `unit/metrics/reporters/datadog.spec.js` | 9 | differential |
| `unit/metrics/reporters/event.spec.js` | 8 | differential |
| `unit/metrics/reporters/index.spec.js` | 16 | differential |
| `unit/metrics/reporters/prometheus.spec.js` | 10 | differential |
| `unit/metrics/reporters/statsd.spec.js` | 14 | differential |
| `unit/metrics/types/base.spec.js` | 12 | differential |
| `unit/metrics/types/counter.spec.js` | 9 | differential |
| `unit/metrics/types/gauge.spec.js` | 10 | differential |
| `unit/metrics/types/histogram.spec.js` | 35 | differential |
| `unit/metrics/types/index.spec.js` | 5 | differential |
| `unit/metrics/types/info.spec.js` | 7 | differential |
| `unit/middleware.spec.js` | 15 | differential |
| `unit/middlewares/action-hook.spec.js` | 12 | differential |
| `unit/middlewares/bulkhead.spec.js` | 15 | differential |
| `unit/middlewares/circuit-breaker.spec.js` | 12 | differential |
| `unit/middlewares/context-tracker.spec.js` | 11 | v-native |
| `unit/middlewares/debounce.spec.js` | 4 | differential |
| `unit/middlewares/debugging/action-logger.spec.js` | 14 | v-native |
| `unit/middlewares/debugging/transit-logger.spec.js` | 10 | v-native |
| `unit/middlewares/error-handler.spec.js` | 7 | differential |
| `unit/middlewares/fallback.spec.js` | 7 | differential |
| `unit/middlewares/metrics.spec.js` | 25 | differential |
| `unit/middlewares/retry.spec.js` | 9 | differential |
| `unit/middlewares/throttle.spec.js` | 4 | differential |
| `unit/middlewares/timeout.spec.js` | 8 | differential |
| `unit/middlewares/tracing.spec.js` | 38 | v-native |
| `unit/middlewares/transmit/compression.spec.js` | 11 | differential |
| `unit/middlewares/transmit/encryption.spec.js` | 3 | differential |
| `unit/packets.spec.js` | 3 | differential |
| `unit/registry/action-catalog.spec.js` | 9 | differential |
| `unit/registry/discoverers/base.spec.js` | 35 | differential |
| `unit/registry/discoverers/etcd3.spec.js` | 26 | v-native |
| `unit/registry/discoverers/index.spec.js` | 17 | differential |
| `unit/registry/discoverers/local.spec.js` | 7 | differential |
| `unit/registry/discoverers/redis.spec.js` | 34 | v-native |
| `unit/registry/endpoint-action.spec.js` | 2 | differential |
| `unit/registry/endpoint-event.spec.js` | 2 | differential |
| `unit/registry/endpoint-list.spec.js` | 33 | differential |
| `unit/registry/endpoint.spec.js` | 3 | differential |
| `unit/registry/event-catalog.spec.js` | 23 | differential |
| `unit/registry/node-catalog.spec.js` | 13 | differential |
| `unit/registry/node.spec.js` | 8 | differential |
| `unit/registry/registry.spec.js` | 41 | differential |
| `unit/registry/service-catalog.spec.js` | 11 | differential |
| `unit/registry/service-item.spec.js` | 8 | differential |
| `unit/serializers/base.spec.js` | 26 | differential |
| `unit/serializers/cbor.spec.js` | 10 | differential |
| `unit/serializers/index.spec.js` | 7 | differential |
| `unit/serializers/json-extended.spec.js` | 12 | differential |
| `unit/serializers/json.spec.js` | 2 | differential |
| `unit/serializers/msgpack.spec.js` | 6 | differential |
| `unit/serializers/notepack.spec.js` | 6 | differential |
| `unit/service-broker.spec.js` | 155 | v-native |
| `unit/service.spec.js` | 79 | differential |
| `unit/strategies/base.spec.js` | 2 | differential |
| `unit/strategies/cpu-usage.spec.js` | 4 | differential |
| `unit/strategies/index.spec.js` | 8 | differential |
| `unit/strategies/latency.spec.js` | 20 | differential |
| `unit/strategies/random.spec.js` | 1 | differential |
| `unit/strategies/round-robin.spec.js` | 1 | differential |
| `unit/strategies/shard.spec.js` | 21 | differential |
| `unit/tracing/exporters/base.spec.js` | 11 | v-native |
| `unit/tracing/exporters/console.spec.js` | 12 | v-native |
| `unit/tracing/exporters/datadog.spec.js` | 22 | v-native |
| `unit/tracing/exporters/event.spec.js` | 22 | v-native |
| `unit/tracing/exporters/index.spec.js` | 14 | v-native |
| `unit/tracing/exporters/jaeger.spec.js` | 29 | v-native |
| `unit/tracing/exporters/newrelic.spec.js` | 15 | v-native |
| `unit/tracing/exporters/zipkin.spec.js` | 15 | v-native |
| `unit/tracing/rate-limiter.spec.js` | 7 | differential |
| `unit/tracing/span.spec.js` | 16 | differential |
| `unit/tracing/tracer.spec.js` | 24 | v-native |
| `unit/transit.spec.js` | 113 | v-native |
| `unit/transporters/amqp.spec.js` | 23 | v-native |
| `unit/transporters/amqp10.spec.js` | 21 | v-native |
| `unit/transporters/base.spec.js` | 37 | differential |
| `unit/transporters/fake.spec.js` | 5 | differential |
| `unit/transporters/index.spec.js` | 26 | differential |
| `unit/transporters/kafka.spec.js` | 22 | v-native |
| `unit/transporters/mqtt.spec.js` | 17 | v-native |
| `unit/transporters/nats.spec.js` | 19 | v-native |
| `unit/transporters/redis.spec.js` | 12 | v-native |
| `unit/transporters/tcp.spec.js` | 54 | v-native |
| `unit/transporters/tcp/parser.spec.js` | 8 | differential |
| `unit/transporters/tcp/tcp-reader.spec.js` | 10 | v-native |
| `unit/transporters/tcp/tcp-writer.spec.js` | 18 | v-native |
| `unit/transporters/tcp/udp-broadcaster.spec.js` | 19 | v-native |
| `unit/utils.spec.js` | 41 | differential |
| `unit/validators/base.spec.js` | 19 | differential |
| `unit/validators/fastest.spec.js` | 9 | differential |
| `unit/validators/index.spec.js` | 8 | differential |

## Каталог кейсов

Полный список с идентификаторами — `docs/test-cases.md` (2325 кейсов). Идентификатор кейса — `<спек>#<номер>-<слаг заголовка>`; именно его ставят маркером `// case: <id>` в V-тестах.
