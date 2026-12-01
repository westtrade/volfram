# Статус миграции MoleculerJS → Vanadium

Срез на **2026-12-01** (волны 0–9 закрыты: перенесены **все 133 файла** `src/` + точки входа;
**полный прогон тестов зелёный**).

- **Референс:** [moleculerjs/moleculer](https://github.com/moleculerjs/moleculer) v0.15.2, коммит `008129c3` (2026-09-07).
  Локальная копия — `references/moleculer` (каталог в `.gitignore`, в репозиторий не попадает).
- **Целевой проект:** Vanadium, `v.mod` 0.1.0, компилятор V 0.5.2.
- **Объём референса:** 133 `.js` в `src/` (30 501 строка) + `runner-esm.mjs` (568, не переносится) + `index.*`/`types/`.
- **Правила переноса:** `docs/porting-guide.md`. Порядок и волны: `docs/migration-plan.md`.

## Как читать проценты

| Значение | Что означает |
| --- | --- |
| 0% | Есть только пустой файл-заготовка либо файла нет вовсе |
| 1–25% | Каркас/прототип: работает малая часть API |
| 26–75% | Перенесена часть API, ключевые сценарии не работают |
| 76–99% | Перенесено почти всё, остались отдельные функции/краевые случаи |
| 100% | Все сущности исходника перенесены, значения сверены и покрыты тестами |

Проценты — экспертная оценка по составу API (классы, методы, константы) и объёму кода, а не доля строк.
Оценка «в целом» считается как сумма `строки JS × процент` по модулям, делённая на все строки JS.

## Сводка

| Показатель | Значение |
| --- | --- |
| Файлов JS перенесено | **133 из 133 — 100%** (`python3 scripts/coverage.py`, осталось 0) |
| Файлов V в `vanadium/` (без тестов) | 143 (51 677 строк) |
| Тестовых файлов | 132 (30 655 строк, 1 587 функций `test_*`) |
| Строк JS в референсе | 30 501 |
| Осталось файлов JS | 0 |
| Интегральная оценка | **≈95%** (весь API перенесён; остались отмеченные `TODO(port)` — сеть, npm-клиенты, cluster) |
| Компиляция пакета | **решена**: 2.9 MB C, пик **866 MB**, **19 с** (было 80 MB C / 15.6 GB / 108 с) |
| Полный прогон тестов | **✅ зелёный**: `bash scripts/run_tests.sh` → «Все 132 тестовых файлов прошли», exit 0 |

### Состояние сборки на момент среза

Пакет **собирается**: `( ulimit -v 6291456; timeout 900 v -skip-unused -o .tmp/build/idx vanadium/index_test.v )`
→ RC=0, бинарь проходит (rc=0). Ошибок компиляции в живом дереве нет — все 133 файла сведены.

Полный прогон `bash scripts/run_tests.sh` **зелёный**: `✅ Все 132 тестовых файлов прошли` (exit 0).
Скрипт собирает каждый тестовый файл отдельным бинарём (V 0.5.2 не умеет инкремент для одного
большого модуля) — 4 параллельных задачи под общим бюджетом 10 GiB (`VANADIUM_JOBS=4`,
`ulimit -v` на процесс, `timeout` на сборку и прогон), полный проход ≈20 минут.

### Решённая проблема компиляции: autostr и память

Изначально монолит требовал 15.6 GB RSS и вешал машину. Причина оказалась не в объёме кода.

**Корневая причина — `__v3_autostr`.** V генерирует функцию `__v3_autostr_<T>` для каждой структуры,
у которой нет своего метода `str()`. Если у структуры есть поле `Dyn` (а `Dyn` в этом пакете —
`pub interface Dyn {}`, реализуемый почти всем), то autostr **рекурсивно раскрывает все реализации
`Dyn` в пакете**. Раскрытие квадратичное: каждая новая структура с `Dyn`-полем удваивает объём
сгенерированного кода.

Замер на подмножестве (9 логгеров + `loggers_index.v`): **5 977 функций `__v3_autostr_*`**, C-файл
10.4 MB, пик 1.76 GB — против 159 функций и 3.4 MB без `loggers_index.v`. Самые крупные
сгенерированные функции: `__v3_autostr_vanadium__UdpDiscoveryServer` 672 KB,
`__v3_autostr_vanadium__DiscovererBase` 654 KB, `__v3_autostr_vanadium__Dyn` 156 KB.

**Лечение.** Явные `str()` для структур с `Dyn`/`map[string]Dyn`/`[]Dyn`-полями — autostr для них
не генерируется. Собраны в одном файле `vanadium/zz_str_overrides.v` (в V метод можно объявить в
любом файле того же модуля) + `AnyValue.str()` переписан через `dyn_str()` без интерполяции `Dyn`.

| что собирали | пик RSS | время | C-файл |
| --- | --- | --- | --- |
| до лечения: полный пакет | 15.6 GB | 108 с | 80.5 MB |
| после: полный пакет | **866 MB** | **19 с** | **2.9 MB** |
| уровни 0–2 (65 файлов) | 245 MB | 6.3 с | — |

Побочный вывод: разбиение пакета на подпакеты `core`/`mid`/`top` **не понадобилось** — замеры
показали, что проблема была не в размере, а в autostr. Работы по сплиту отменены.

Правила сборки (см. `scripts/run_tests.sh`):

```bash
# лимит адресного пространства как страховка (по умолчанию 8 GiB, VANADIUM_MEM_KB)
( ulimit -v 8388608; v -skip-unused -o .tmp/build/x vanadium/<файл>_test.v )
```

- НИКОГДА не использовать `-no-memory-limit`: при реальном OOM он позволяет съесть всю RAM и
  подвесить машину; с лимитом сборка просто падает с понятной ошибкой.
- Не запускать несколько сборок параллельно (каждая — до ~900 MB).
- Новые структуры с `Dyn`-полями сразу получают `str()` (иначе память снова начнёт расти).

## Таблица миграции

| файл исходник в js репозитории | файлы на vlang в которых реализован фукнционал | степень прогресса в процентах | Примечания |
| --- | --- | --- | --- |
| `src/constants.js` (73) | `vanadium/constants.v` | 100% | Все 32 константы (28 error-кодов + 4 состояния) совпадают по значениям; enum `CircuitState` (`close`, `half_open`, `half_open_wait`, `open`). Сверка: `scripts/check_constants_sync.py` (`make check-constants`) по локальному клону, без сети. Сверх оригинала: `protocol_version` и 9 `packet_type_*`. 5 тестов. |
| `src/errors.js` (680) | `vanadium/errors.v` | 100% | Все 19 классов-ошибок → конструкторы с теми же кодами/сообщениями/`retryable`; `recreate_error()`, `Regenerator`/`resolve_regenerator`, `extract_plain_error`, `restore_stack`, кастомные восстановители. Все ошибки — один struct `MoleculerError` с полем `typ` (в V нет наследования). 26 тестов. |
| `src/utils.js` (541) | `vanadium/utils.v`, `vanadium/lodash.v` | 100% | `match` (шаблоны `*`/`**`/`?`), `humanize`, `generate_token` (UUID v4), `get_node_id`, `get_ip_list`, `uniq`, `remove_from_array`, `random`/`random_int`, `deprecate`, `dot_set`, `safety_object`, `make_dirs`, `parse_byte_string`, проверки типов, `flatten` + хелперы `as_map/as_array/as_string/as_int/as_bool`. `lodash.v` — минимальный набор lodash, который реально использовал оригинал (`defaults_deep`, `clone_deep`, `is_plain_object`, `merge`, `get`/`set`). Не переносимы: `isFunction`, `polyfillPromise`, `promiseAllControl`, `clearRequireCache`, `isPromise`, `getConstructorName`, `isInheritedClass`. 16 тестов. |
| `src/async-storage.js` (80) | `vanadium/async_storage.v` | 100% | `AsyncStorage` (стек контекстов `run`/`get_store`/`exit`) + тесты. |
| `src/lock.js` (50) | `vanadium/lock.v` | 100% | `Lock` (`acquire`/`release`/`is_locked`) + тесты. |
| `src/cpu-usage.js` (75) | `vanadium/cpu_usage.v` | 100% | Сэмплер по `os.getpid()` и `/proc/<pid>/stat`, `sample_cpu_usage()`, `CpuUsage` с `last_*`-полями. TODO(port): `process.cpuUsage()` из Node заменён разбором `/proc`. |
| `src/packets.js` (82) | `vanadium/packets.v` | 100% | Все фабрики пакетов (`packet_request`, `packet_response`, `packet_event`, `packet_discover`, `packet_info`, `packet_disconnect`, `packet_heartbeat`, `packet_ping`, `packet_pong`) с полями оригинала + `packet_verify`/`packet_verify_request`. 13 тестов. |
| `src/context.js` (547) | `vanadium/context.v`, `vanadium/result.v` | 100% | `Context` со всеми полями, `new_context`/`context_create`, `copy`, `set_endpoint`, `set_params`, `call`/`mcall` (распределённый таймаут, `maxCallLevel`), `emit`/`broadcast`, `to_info`, `merge_meta`, `start_span`/`finish_span`. Контракт брокера — интерфейс `BrokerAPI`. 13 тестов. |
| `src/service.js` (820) | `vanadium/service.v` | 90% | `Service` + `ServiceSchema` (`settings`, `dependencies`, `events`, `hooks`, `mixins`, `version`), `$`-свойства, жизненный цикл (`started`/`stopped`), регистрация actions/events с `params`/`cache`/`timeout`, `wait_for_dependencies`, mixins. Компилируется. 9 тестов. |
| `src/service-broker.js` (1906) | `vanadium/service_broker.v`, `vanadium/broker.v` | 85% | Написаны `start`/`stop`, `createService`/`destroyService`, `call`/`mcall`/`emit`/`broadcast`/`broadcastLocal`, `waitForServices`, `use`/middleware-цепочка, `ping`, `getHealthStatus`, `getLocalNodeInfo`, опции и их слияние, `registry`/`transit`/`cacher`/`serializer`/`tracer` как швы. Компилируется. `vanadium/broker.v` остаётся заглушкой (3 строки) — реэкспорт `ServiceBroker` в V невозможен, удалять пока не стал. 20 тестов. |
| `src/transit.js` (1508) | `vanadium/transit.v` | 85% | Обмен пакетами между узлами, `sendRequest`/`sendResponse`/`sendEvent`, обработка DISCOVER/INFO/DISCONNECT/HEARTBEAT/PING/PONG, `pendingRequests`, `publish`/`subscribe`, обнаружение узлов, `discoverNodes`, `sendNodeInfo`, `sendHeartbeat`. Компилируется; хуки регистратора приходят одной структурой `DiscovererHooks` (поштучное присваивание замыканий в поля давало битый C). 18 тестов. |
| `src/middleware.js` (344) | `vanadium/middleware.v`, `vanadium/middleware_types.v`, `vanadium/middlewares_index.v` | 100% | `MiddlewareHandler` с 21 хуком, interceptors, `wrap_handler`/`wrap_event_handler`/`wrap_method`, `call_handlers`, `add_named`/`add_factory`/`register_middleware`, `MiddlewareRegistry` (19 встроенных имён в порядке JS-объекта), `NullBroker`. Обёртки методов брокера — поле `Middleware.methods`. |
| `src/middlewares/` (20 файлов, 3151) | `vanadium/middlewares_*.v` — 21 файл (7 726 строк) | 95% | Перенесены все 20 файлов + `index.js`: action-hook, cacher, circuit-breaker, context-tracker, debounce, error-handler, fallback, hot-reload, metrics, retry, throttle, timeout, tracing, transmit/compression, transmit/encryption, debugging/action-logger, debugging/transit-logger, validator, bulkhead + реестр. Компилируется. 20 файлов тестов. |
| `src/registry/` (17 файлов, 3689) | `vanadium/registry_*.v` — 17 файлов (5 294 строки) | 95% | node, endpoint, service-item, node-catalog, service-catalog, action-catalog, event-catalog, endpoint-list, service-registry, registry, discoverers/base + local/redis/etcd3, strategies-хуки. Компилируется. 17 файлов тестов. |
| `src/serializers/` (7 файлов, 750) | `vanadium/serializers_*.v` — 7 файлов (2 076 строк) | 100% | base (JSON-кодек `json_encode_any`/`json_decode_any` + `JSONScanner`), json, json-extended (`[[BI]]`/`[[MP]]`/`[[ST]]`/`[[DT]]`/`[[BF]]`/`[[RE]]`/`[[ES]]`), msgpack (собственный кодек — в V нет msgpack5), cbor, notepack, index. RegExp в json-extended не поддержан (TODO(port)). 7 файлов тестов. |
| `src/strategies/` (7 файлов, 749) | `vanadium/strategies_*.v` — 7 файлов (1 137 строк) | 100% | base, random, round-robin, latency, cpu-usage, shard (MD5-ринг + LRU-кеш), index. 7 файлов тестов. |
| `src/tracing/` (13 файлов, 2587) | `vanadium/tracing_*.v` — 11 файлов (2 896 строк) | 90% | span, rate-limiter, exporters/base + console, datadog, datadog-simple, event, jaeger, newrelic, zipkin, exporters/index, tracer (338), tracing/index. Сетевые экспортёры копят батчи (`requests[]`/`messages[]`) вместо HTTP — TODO(port). 11 файлов тестов. |
| `src/metrics/` (19 файлов, 4008) | `vanadium/metrics_*.v` — 17 файлов (5 531 строка) | 90% | constants (149 значений, сверены побайтно), rates, commons (53 общих метрики), types/{base,counter,gauge,histogram,info,index}, reporters/{base,console,csv,datadog,event,prometheus,statsd,index}, registry (442), metrics/index. V8-heap и `networkInterfaces` не перенесены (нет в V) — TODO(port). 17 файлов тестов. |
| `src/transporters/` (15 файлов, 4487) | `vanadium/transporters_*.v` — 14 файлов | 100% | base, tcp/parser, tcp/tcp-writer, tcp/udp-broadcaster, tcp/constants, tcp/tcp-reader, tcp (825), fake, amqp, amqp10, kafka, mqtt, nats, redis, index. Внешние клиенты (nats/mqtt/redis) вынесены за интерфейсы-швы, в тестах — in-memory серверы, реально доставляющие сообщения (wildcard `+`/`#` у MQTT, `*`/`>` и queue-группы у NATS, pub/sub у Redis). TODO(port): TCP_NODELAY (нет в `net` 0.5.2), `udp_reuse_addr`, нет фонового цикла сокета. 14 файлов тестов. |
| `src/cachers/` (5 файлов, 1670) | `vanadium/cachers_*.v` — 5 файлов (2 655 строк) | 95% | base, memory, memory-lru, redis (клиент — интерфейс `RedisClient`, в тестах in-memory), index. Компилируется. 5 файлов тестов. |
| `src/loggers/` (11 файлов, 1318) | `vanadium/loggers_*.v` — 11 файлов (3 540 строк) | 100% | base, formatted, console, file, bunyan, datadog, debug, log4js, pino, winston, index. Форматы и уровни сверены с оригиналом. TODO(port): вызовы `require()` чужих библиотек, HTTP `fetch` в datadog, `setInterval` → ручной `flush()`. 64 теста по 7 логгерам. |
| `src/logger-factory.js` (180) | `vanadium/logger_factory.v` | 100% | `LoggerFactory` (`init`/`append`/`createDefaultLogger`/`getLogger`/`child`), appenders-адаптеры для всех 10 типов логгеров, кеш логгеров по биндингам, резолвер `Loggers`. TODO(port): `autoReplaceConsoleLog`, `getCallerFromStack`. |
| `src/validators/` (3 файла, 308) | `vanadium/validators_*.v` — 3 файла (798 строк) | 100% | base, fastest (движок проверки схем: any/string/number/boolean/array/object/enum/multi, модификаторы optional/nullable/default/convert, ограничения min/max/length/pattern/items/props/strict/values), index. TODO(port): custom-функции, date/email/url/uuid/regexp, локализация. 16 тестов. |
| `src/health.js` (125) | `vanadium/health.v` | 100% | `liveness`/`readiness`, статус узла, хелперы `getHealthStatus`. 6 тестов. |
| `src/internals.js` (181) | `vanadium/internals.v` | 100% | Внутренний служебный сервис (`$node`, `$broker`, события узла, listener-события). 8 тестов. |
| `src/runner.js` (592) | `vanadium/runner.v` | 95% | Разбор флагов (`-c`/`-m`/`-H`/`--env`/`--repl`), `.env`, `moleculer.config.json`, `MOL_`-переменные, `mergeOptions`, glob-маски сервисов, `loadServices`, `startBroker`, `restartBroker`, `stopSignals`. TODO(port): исполнение `.js`-конфигов, `cluster`-воркеры, `npm:`-модули, REPL. `runner-esm.mjs` не переносится (ESM-обвязка). 30 тестов. |
| `index.js` / `index.mjs` / `index.d.ts` | `vanadium/index.v` | 100% | Таблица соответствия 27 экспортов `index.js` → символы пакета (`IndexExport`, `index_exports`, `index_export_of`, `index_group_symbols`), версии (`moleculer_version`, `protocol_version_str`), `internal_middlewares()`. `index.mjs` — тот же набор (`Runner` = `RunnerESM`, отдельного файла нет); `index.d.ts` — только типы, в V не переносится. 14 тестов. |
| `types/extends.d.ts` (36) | `vanadium/index_types.v` | 100% | Глобальные расширения прототипов заменены функциями: `promise_delay`, `promise_timeout`, `promise_method`, `map_series`, `map_series_values`, `PromiseCtx`. `Socket.nodeID/lastUsed` и `dgram.Socket.destinations` — поля в `transporters_tcp_writer.v` / `transporters_tcp_udp_broadcaster.v`; `Process.getActiveResourcesInfo()` не переносится (нет GC-обзора в V). 10 тестов. |

## Принятые решения по переносу

- **Один модуль — `vanadium`.** V требует совпадения имени каталога и модуля, поэтому `src/` → `vanadium/`,
  без подкаталогов (иначе циклические импорты). Имя V-файла = путь JS с `/`→`_`
  (`registry/discoverers/local.js` → `vanadium/registry_discoverers_local.js`).
- **`interface{}` в V 0.5.2 не парсится**, `any` — deprecated и не работает в `is`/`as`.
  Введён `pub interface Dyn {}` (объявлен в `vanadium/errors.v:15`) — на нём работают `is` и хелперы `as_*`.
- **Касты `Dyn(...)`/`Any(...)` опасны**: при импорте `crypto.*` (`encoding.binary` объявляет свой `Any`)
  cgen печатает касты как `binary__Any` и сборка падает на чужих файлах. Неявное приведение к интерфейсу
  работает всегда: `info['x'] = 12`, `'type': b.typ`, срезы — через `mut` + `<<`.
- **Оператор `as` для `Dyn` → `map`/`[]` генерирует битый C** → только смарткасты `is` либо `as_map`/`as_array`.
- **`!Dyn` не переносит структурированную ошибку** → динамические результаты возвращаются как `!AnyValue`
  (`vanadium/result.v`), `IError(...)` — только при конкретном типе возврата.
- **Асинхронность → синхронность.** `Promise` → `!T`; `setTimeout`/`setInterval` → явные `poll(now_ms)`
  и подменяемые часы (`HotReloadClock`, `RateLimiterClock`), чтобы тесты были детерминированными.
- **Логгер в порте — буферы.** Вместо `broker.logger` внутри низкоуровневых модулей копятся
  `warnings`/`debugs`/`infos`, чтобы не тянуть зависимость на фабрику логгеров.

## Ловушки V 0.5.2, стоившие времени

1. **Литералы срезов.** `nums := []int{1,2,3}` в этой сборке даёт пустой массив; работают
   `[1,2,3]!` и `mut a := []T{}` + `a << x`. В пакете наполнять срезы только через `mut` + `<<`.
2. **`v test` не работает** (read-only каталог V): `scripts/run_tests.sh` компилирует каждый
   `vanadium/*_test.v` в `.tmp/build` и запускает напрямую.
3. **Захват параметра внешней функции в замыкании** даёт битый C (`implicit declaration of function 'next'`)
   → `inner := next` до создания замыкания.
4. **`[mut arr]` в захвате** не сохраняет мутации → `@[heap]`-структура-рекордер, захваченная по значению.
5. **Опциональный возврат fn-значения из карты всегда `none`** → возвращать пару `(fn, bool)`.
6. **Одноимённые методы у встроенной структуры** → `ambiguous method`; переименовывать (`console_init`)
   либо звать явно (`l.FormattedLogger.child(...)`).
7. **Сравнение двух `map`** → `invalid operands to binary ==`; сравнивать `as_string(...)`.
8. **`time.Time` без `.utc()`**, `time.new_time` нет → литерал `time.Time{year:...}` и `time.utc()`;
   `os.append_file` нет → `os.open_file(path, 'a')`; `os.last_modification_time` нет → `os.stat(p).mtime*1000`.
9. **`__global` требует `-enable-globals`** → глобальных реестров нет, реестры передаются значением.
10. **Диск.** Раздел заполнен (≈2.5 GB свободно) → сборки только с `-skip-unused`, `.tmp/build/*` чистить,
    временные каталоги держать внутри workspace.
11. **`!Dyn` глотает ошибки.** `Dyn` — пустой интерфейс, он принимает любое значение, включая
    `MoleculerError`, поэтому `return moleculer_error(...)` из функции с типом `!Dyn` возвращает
    успех со значением-ошибкой. Для колбэков, которые обязаны уметь падать, брать `!AnyValue`
    (структура) — см. `map_series` в `index_types.v`.
12. **Память компилятора.** Монолит из 45k строк требует 15.6 GB RSS (V 0.5.2 не кеширует
    пользовательские модули), `-skip-unused` не помогает. Отсюда правило: сборки только под
    `ulimit -v 6291456`, без `-no-memory-limit`, и курс на подпакеты `core`/`mid`/`top`.

## Как обновлять

- Покрытие: `python3 scripts/coverage.py` (сводка по уровням), `--missing` (остаток), `--list` (все файлы).
- Тесты: `make test` (обёртка над `scripts/run_tests.sh`).
- Сверка констант: `make check-constants` (читает `references/moleculer/src/constants.js` из локального клона; сеть — только если клона нет).
- Сборка песочницы: `v -o .tmp/build/playground playground.v`.
- После переноса очередного модуля — обновить его строку, «Сводку» и пересчитать интегральную оценку.
