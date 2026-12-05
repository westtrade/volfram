# Что останется за пределами паритета и почему

Документ фиксирует границу возможного: какие расхождения и «нет в V» нельзя закрыть
в принципе, чем именно они ограничены и как это проверяется. Всё остальное из
`docs/test-parity-remaining.md` — закрываемая работа.

Обновлён: 2026-12-02. Источник цифр — `.tmp/parity_all.tsv` (166 243 сверенных вызова)
и `.tmp/noimpl_classes.json` (`scripts/parity/classify_noimpl.py`).

## 1. Классификация остатка no_impl

`no_impl` в отчёте значит только «резолвер не ответил». Причина у него может быть
принципиально разной, и скрипт `scripts/parity/classify_noimpl.py` разделяет их,
проверяя наличие соответствующей функции в исходниках пакета:

| класс | вызовов | доля | что значит |
|---|---|---|---|
| `resolver-missing` | 13 678 | 93.9 % | функция в порте есть, резолвер не написан — **закрываемо** |
| `port-missing` | 830 | 5.7 % | функции в порте нет — **закрываемо** (написать) |
| `external-package` | 53 | 0.4 % | модуль живёт внешним npm-пакетом — **не закрывается** |

То есть «навсегда» относится не ко всему `no_impl`, а к 53 вызовам из 14 561.
Предыдущая оценка («транспорты и логгеры останутся навсегда») была неверной: она
исходила из того, что заглушка файла означает отсутствие функции, — а в порте
функции есть, включая `get_topic_name` (`volfram/transporters_base.v:379`),
`get_logger` (`volfram/logger_factory.v:879`), `register_middlewares`
(`volfram/service_broker.v`) и `draw_line` (`volfram/tracing_exporters_console.v:159`).

## 2. Границы, которые не обходятся

### 2.1. Внешние npm-пакеты (53 вызова)

Порт не тянет npm-зависимости: у `v.mod` `dependencies: []`, у Moleculer же 18
peer-зависимостей (`references/moleculer/package.json`): `ioredis`, `redlock`, `nats`,
`mqtt`, `amqplib`, `rhea-promise`, `@platformatic/kafka`, `etcd3`, `jaeger-client`,
`dd-trace`, `winston`, `pino`, `bunyan`, `log4js`, `debug`, `cbor-x`, `msgpack5`,
`notepack.io`.

| модуль | пакет | что остаётся `no_impl` |
|---|---|---|
| `transporters/redis.js` | ioredis | `getRedisClient` 29 |
| `transporters/amqp10.js` | rhea-promise | `_getQueueOptions` 10, `_getMessageOptions` 4 |
| `transporters/amqp.js` | amqplib | `_getQueueOptions` 10 |

Остальные модули из этого списка (`nats`, `mqtt`, `kafka`, `etcd3`, `cachers/redis`,
`loggers/winston|pino|bunyan|log4js|debug`, `tracing/exporters/jaeger|datadog`)
попали в другие классы: их операции либо уже резолвятся (офлайн-заглушка даёт
воспроизводимый результат), либо ждут резолвера. Отдельно стоят методы, которым нужен
живой клиент (`Jaeger#getSampler` 6, `getTracer` 2, `getReporter` 2) — они станут
`external-package` после написания резолверов, потому что `jaeger-client` в V не
портируется.

Итог: **эти 53 вызова не будут сверены никогда** — в V нет и не будет объекта
внешнего клиента. Они не «сломаны», они вне области паритета, и это должно быть
записано в исключениях (`kind: external-package`), а не молча висеть в `no_impl`.

### 2.2. Провод не передаёт часть данных (wire-limit)

Захват пишет JSON, поэтому теряется то, что в JSON не выражается:

- имя JS-класса: `getConstructorName` 67 расхождений (из 1 360) — на проводе
  остаётся `{"t":"obj","v":{…}}`, класс неотличим от `Object`;
- функции и замыкания: обработчики, `opts.keygen`, пользовательские restorer'ы
  ошибок, `params.rules` в схемах валидации — помечаются `o: [...]` и не передаются;
- ссылочная идентичность: `removeFromArray` сравнивает по ссылке, а на проводе
  значения уже скопированы;
- граф с циклами: помечается `{t:"circular"}`; сравнение считает цикл совпавшим
  с любым значением (иначе `action.service`, `service.metadata` расходятся вечно);
- `Map`/`Set` с нестроковыми ключами и класс-инстансы в массивах
  (`EndpointList.endpoints`, каталоги реестра) — снимаются через `toObject()` либо
  остаются расхождением;
- порядок ключей объекта: V-карта неупорядочена, поэтому побайтовое сравнение
  `serialize` заменено на семантическое (`same_after_roundtrip`).

Это ограничение **инструмента**, а не порта: оно не значит, что поведение V
отличается, — значит, что сравнить нечем. Список фиксируется в
`docs/test-parity-exemptions.json` с потолком `max_differ`: превышение потолка
валит `case_coverage.py`, поэтому новая регрессия в той же операции не спрячется.

### 2.3. Различия моделей типов (type-limit)

- `null` против `undefined`: в JS это два разных значения (`pick` из lodash
  сохраняет `null`, но выбрасывает `undefined`); в V `string`/`int` не имеют
  состояния «не задано». `Context#toJSON` — 5 расхождений;
- число против строки: `service.version`, `parentID` в JS бывают числом, в V —
  строкой (JSON-поле без типа);
- 64-битные целые: JS `number` точен до 2^53, `i64` в V — нет; уже поймано
  переполнение `int` (32 бита) в `canon`.

Закрывается либо приведением типа в порте, либо исключением с обоснованием.

### 2.4. Промисы (async-limit)

`Context#call/mcall/emit/broadcast`, `Lock#acquire/isLocked`, `Tracer#startSpan`,
`Span#start/finish` возвращают промисы. Сравнивать результат нельзя — в V его
представляет другая структура. Для них остаётся режим «сверяем только состояние»
(`self_after`), который сейчас работает для мутаторов.

### 2.5. Недетерминизм (14 561 → 7 645 исключённых)

Время (`Date.now()` в метриках), случайность (`Crypto.randomBytes` в
`generateToken`, `randomInt`, `CpuUsageStrategy`), идентификаторы (`instanceID`,
`nodeID`), порядок обхода. Покрыто тремя механизмами: `is_nondeterministic(mod, op)`,
`is_nondeterministic_args(...)`, `is_nondeterministic_state(...)`, плюс точечное
игнорирование `timestamp` там, где вызывающий время не передавал.

## 3. Шум захвата (отдельная категория)

`ServiceBroker#isMetricsEnabled` — 189 расхождений из 11 523. Причина: в спеке
брокер создаётся с одними опциями, а снимок `self` в момент вызова содержит уже
пересобранные `metrics.opts`; резолвер восстанавливает брокера из снимка и получает
другой флаг. Это не баг порта и не ограничение провода, а **артефакт способа
восстановления получателя**.

Как проверять такие случаи: сравнить `self` в записи с тем, что восстановил
резолвер (`REPLAY_TRACE=1` + отладочный вывод), и убедиться, что расхождение целиком
объясняется восстановлением. Если да — исключение с `kind: capture-noise` и
пояснением; если нет — это реальный дефект.

## 4. Что это значит для приёмки

1. Целевой показатель — не 100 % по `no_impl`, а **100 % по сверяемым операциям**:
   `differ` должен уйти в ноль, кроме записей из
   `docs/test-parity-exemptions.json` (каждая с обоснованием класса и потолком).
2. `no_impl` должен сократиться с 14 561 до ≈53 (`external-package`) плюс тех
   методов, что требуют живого клиента.
3. Обратное направление (801 кейс `v-native`) в этот документ не входит — там
   своя работа: маркеры `// case:` и недостающие V-тесты.

## 5. Проверка утверждений этого документа

```bash
# классификация остатка
python3 scripts/parity/classify_noimpl.py

# потолки исключений (падает, если стало хуже)
python3 scripts/parity/case_coverage.py --calls .tmp/calls_full.jsonl \
  --cases docs/test-cases.json --report .tmp/parity_all.tsv \
  --exemptions docs/test-parity-exemptions.json --out .tmp/case_coverage.json

# наличие функции по имени (пример)
grep -n "pub fn (t &TransporterBase) get_topic_name" volfram/transporters_base.v
grep -n "pub fn (mut f LoggerFactory) get_logger" volfram/logger_factory.v
```
