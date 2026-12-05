# Правила порта MoleculerJS → Volfram

**Целевая версия референса: MoleculerJS `0.15.2`** (коммит `008129c3`, 2026-09-07).
Версия обязательна в шапке каждого файла порта, в сообщении каждого коммита и в
комментариях к отклонениям: «порт MoleculerJS 0.15.2». При смене референса —
сначала обновить константы `broker_moleculer_version` / `broker_protocol_version`
в `volfram/service_broker.v`, затем этот документ.

Документ обязателен для каждого, кто переносит очередной файл. Отклонения — только с записью в
`docs/migration-status.md`, раздел «Принятые решения».

## 0. Совместимость с MoleculerJS

Порт сохраняет внешние контракты MoleculerJS, даже если пакет называется иначе:

- переменные окружения — префиксы **`MOL_`** (родной, приоритетный) и **`MOLECULER_`**
  (полное имя), см. `runner_env_prefixes` в `volfram/runner.v`;
- имена метрик, события, коды ошибок и `PROTOCOL_VERSION` — без изменений;
- имена опций брокера (`logLevel`, `transporter`, `retryPolicy`, …) — как в JS.

## 1. Раскладка пакета

Весь порт — **один V-пакет `volfram`** в каталоге `volfram/`. Подкаталогов нет: V запрещает
циклические импорты между пакетами, а в MoleculerJS почти всё ссылается друг на друга
(`registry` ↔ `service` ↔ `broker`).

Имя V-файла = путь JS-файла внутри `src/`, где `/` заменён на `_`:

| JS | V |
| --- | --- |
| `src/utils.js` | `volfram/utils.v` |
| `volfram/packets.js` | `volfram/packets.v` |
| `src/registry/endpoint.js` | `volfram/registry_endpoint.v` |
| `src/registry/discoverers/local.js` | `volfram/registry_discoverers_local.v` |
| `src/serializers/json-extended.js` | `volfram/serializers_json_extended.v` |
| `src/transporters/tcp/parser.js` | `volfram/transporters_tcp_parser.v` |
| `src/middlewares/transmit/compression.js` | `volfram/middlewares_transmit_compression.v` |
| `src/metrics/reporters/prometheus.js` | `volfram/metrics_reporters_prometheus.v` |
| `src/service-broker.js` | `volfram/service_broker.v` |

Один JS-файл → один V-файл. Тест: `<то же имя>_test.v`.

## 2. Имена

V не имеет пространств имён, все типы пакета видны сразу, поэтому имена префиксуются по подсистеме:

| JS-каталог | Префикс типов | Пример |
| --- | --- | --- |
| корень `src/` | без префикса | `Context`, `Service`, `ServiceBroker`, `Packet` |
| `serializers/` | `Serializer` | `SerializerBase`, `SerializerJSON` |
| `transporters/` | `Transporter` | `TransporterBase`, `TransporterTCP`, `TCPParser` |
| `cachers/` | `Cacher` | `CacherBase`, `MemoryCacher`, `RedisCacher` |
| `strategies/` | `Strategy` | `StrategyBase`, `RandomStrategy`, `LatencyStrategy` |
| `loggers/` | `Logger` | `LoggerBase`, `ConsoleLogger`, `PinoLogger` |
| `metrics/` | `Metric` / `Reporter` | `MetricRegistry`, `MetricBase`, `ConsoleReporter` |
| `tracing/` | `Tracer` / `Exporter` | `Tracer`, `Span`, `ConsoleExporter` |
| `validators/` | `Validator` | `ValidatorBase`, `FastestValidator` |
| `middlewares/` | функция `*_middleware` | `timeout_middleware`, `retry_middleware` |
| `registry/discoverers/` | `Discoverer` | `DiscovererBase`, `LocalDiscoverer` |

Функции и поля — `snake_case` (`local_action`, `node_id`), потому что V требует этого для публичного API.
Если поле конфликтует с методом (`code`), поле остаётся `code`, метод получает `_`-суффикс (`code_()`).

## 3. Модель значений

Единственный «динамический» тип — `pub interface Dyn {}` (объявлен в `volfram/errors.v`).

```v
data := map[string]Dyn{'level': Dyn(10), 'nodeID': Dyn('node-1')}   // касты ОБЯЗАТЕЛЬНЫ на всех значениях
v := data['level'] or { return 0 }
if v is int { n := v as int }
```

Ловушки V 0.5.2:

- `interface{}` не парсится вообще; `any` deprecated и не работает в `is`/`as` → только `Dyn`.
- Смешанный литерал карты выводит тип из **первого** значения → без `Dyn(...)` будет
  `invalid map value: expected int, not string`.
- Функция, возвращающая `?map[string]Dyn` и делающая внутри `v as map[string]Dyn`, генерирует битый C
  (`error: invalid initializer`). Возвращайте обычную карту и проверяйте `.len > 0`.

## 4. Асинхронность

В V нет `async`/`await`/Promise. Правила:

- Публичный API — **синхронный**, ошибки через `!` (`pub fn (mut b ServiceBroker) call(...) !Dyn`).
- `Promise.all` → последовательные вызовы; где важна параллельность — `sync.WaitGroup` + `go`.
- Таймауты — `time.channel()`/`select` или `sync.Mutex` + дедлайн; НЕ `setTimeout`.
- Транспорты, UDP-broadcaster, heartbeat — отдельные `go`-потоки и `chan`.
- Колбэки (`done(err)`) → возвращаемое значение + `!`.

## 5. Внешние зависимости → стандартная библиотека V

| Node / npm | V |
| --- | --- |
| `os`, `path`, `fs` | `os`, `os.cmd`, `os.exists` |
| `util.inherits`, `EventEmitter` | встраивание структур + `pub fn (mut x X) on(...)` |
| `crypto` | `crypto.md5`, `crypto.sha256`, `crypto.rand` |
| `lodash` (cloneDeep, isFunction, ...) | ручные хелперы в `utils.v` |
| `perf_hooks` | `time.now()`, `time.ticks()` |
| `net`, `dgram` | `net`, `net.socket`, `net.udp` |
| `stream` | `io.Reader`/`io.Writer` или `[]u8` |
| `zlib` | `compress.zlib` |
| `glob` | `os.ls` + `fnmatch` |
| `kleur` | ANSI-коды в `utils.v` |
| `fastest-validator` | `validators_fastest.v` (собственная реализация) |
| `msgpack5`, `cbor-x`, `notepack.io` | собственные кодеки в `serializers_*.v` |
| `ioredis`, `nats`, `mqtt`, `kafka`, `amqplib` | внешние V-модули; если их нет — заглушка с `!` ошибкой и пометкой в docs |
| `winston`, `pino`, `bunyan`, `log4js`, `debug` | биндинги-обёртки над `LoggerBase` (пишут в тот же sink) |

Внешний V-модуль подключается только если без него нельзя; решение фиксируется в docs.

## 6. Ошибки

`MoleculerError` (`volfram/errors.v`) — единственный тип ошибки. Конструкторы — функции.
Новый код возвращает `!T`, а внутри `return IError(moleculer_error(...))`.

**Важно:** `IError(err)` работает только при конкретном `T` (`!string`, `!int`, `!Node`).
Для `!Dyn` ошибка молча упаковывается в `Dyn` как значение — используй `!AnyValue`
(`volfram/result.v`, `any_value(v)`, результат читается как `.value`).

## 7. Проверка

```bash
v -check-syntax volfram/<файл>.v     # синтаксис (работает без main)
bash scripts/run_tests.sh             # все тесты (v test сломан в этом окружении)
v -o .tmp/build/probe .tmp/probe/main.v   # сборка пакета снаружи
```

`make test`, `make check`, `make check-constants` — агрегаты.

`make coverage` (`scripts/coverage.py`) сверяет `references/moleculer/src/**/*.js` с каталогом
`volfram/`: файл считается перенесённым, если одноимённый `.v` существует и содержит больше одной
содержательной строки (заглушка не считается). `--missing` печатает остаток по уровням, `--list` —
все файлы со статусом.

## 8. Готовность файла

1. Перенесены все экспортируемые сущности JS-файла (класс/функции/константы) — сверить по `module.exports`.
2. Публичные методы имеют V-сигнатуры; недоделанное помечено `// TODO(port): …` с указанием, чего нет.
3. Есть `_test.v` с проверкой поведения (не только «компилируется»).
4. `bash scripts/run_tests.sh` зелёный, `v -check-syntax` без ошибок.
5. Строка файла в `docs/migration-status.md` обновлена (путь, процент, примечания).

## 9. Жёсткие ограничения V 0.5.2 (проверено сборкой)

Это не стилистика — каждый пункт ломал компиляцию или поведение.

| # | Ограничение | Как писать |
|---|---|---|
| 1 | `!Dyn` не несёт структурированную ошибку (`IError` упаковывается в `Dyn` как значение) | `!AnyValue` + `any_value(v)`; `.value` у результата |
| 2 | `x as map[string]Dyn` / `x as []Dyn` → битый C (`invalid initializer`) | только `if x is map[string]Dyn { … }` (смарткаст) или `as_map/as_array/as_string/as_int/as_bool` |
| 3 | копирование карты запрещено | `child = existing.clone()` |
| 4 | `__global` требует `-enable-globals` | никакого глобального состояния |
| 5 | `regex.new(pattern)` не принимает аргументов | `mut re := regex.regex_opt(p) or { … }` + `re.matches_string(text)` |
| 6 | `os.hostname()` → `!string`, `string.last_index()` → `?int` | `or { … }` / `or { -1 }` |
| 7 | `&T` требует `mut`-переменную у вызывающего | `mut parent := …; opts{parent_ctx: &parent}` |
| 8 | в `map[string]Dyn` литерале тип берётся из первого значения | `Dyn(...)` у каждого значения |
| 9 | `IError(x)` возможен только если у `x` есть `msg() string` и `code() int` | `MoleculerError` уже реализует оба |
| 10 | `interface{}` не парсится, `any` deprecated и ломает `is`/`as` | `pub interface Dyn {}` |
| 11 | `v test` не работает (read-only vlib) | `bash scripts/run_tests.sh` |
| 12 | при ошибке V печатает шум `running make v1 now... mkdir: Read-only file system` | искать настоящую ошибку ниже |
| 13 | **`[]T{a, b}` (явный тип элемента + элементы) молча даёт ПУСТОЙ массив** — проверено на `[]int{1,2}`, `[]string{'a','b'}`, `[]Dyn{...}`, `[]map[string]Dyn{...}` | писать `[a, b]` (тип выводится) либо `mut x := []T{}` + `x << …`; `[]T{cap: n}` и `[]T{}` безопасны |
| 14 | `println(x)`, где `x` имеет тип `Dyn`, **вешает компилятор** (не ошибка, а бесконечное ожидание) | печатать через интерполяцию `println('${x}')` или хелпер форматирования |
| 15 | `v` может зависнуть и без сообщения — всегда запускать сборку под `timeout` | `timeout 120 v -o …` |
| 16 | смарткаст `if x is map[string]Dyn` на значении, полученном индексированием карты (`m['k'] is …` в условии) может дать битый C | сначала положить в переменную: `v := m['k'] or { … }`, затем `if v is map[string]Dyn` |
| 17 | изменяемый захват замыкания (`fn [mut x]`, `fn [x]` + `unsafe`) **не пишет обратно** в исходную переменную | состояние — через `chan`, через указатель в структуре или через возвращаемое значение; для проверки порядка — по первой ошибке |
| 18 | `or {}` на **опциональном поле структуры** генерирует битый C (`invalid initializer`) | не держать изменяемое состояние в `?T`-полях; хранить в отдельной карте/поле-флаге |
| 19 | возврат `b.values[hash]` напрямую из функции `?T` теряет `none` (индекс карты разворачивается в нулевое значение) | `if k in m { return m[k] } return none` |
| 20 | `f64.trunc()/abs()` линкуются в несуществующие C-символы | `math.trunc`, `math.abs` |
| 21 | `v fmt` не работает (read-only VROOT) | форматировать вручную |
| 22 | **упаковка интерфейса в пустой `Dyn` не генерируется**, если в единице компиляции нет ни одного реализатора этого интерфейса: cgen печатает `return b;` без упаковки, и cc падает с `incompatible types when returning type 'X' but 'Dyn' was expected` (проявляется только при сборке тестов пакета — реализатор живёт в коде приложения) | копировать побайтово: `mut out := Dyn(0); unsafe { vmemcpy(&out, &b, sizeof(Dyn)) }` — раскладка всех интерфейсов V одинакова (`{void* _object, u32 _typ}`), `_typ` уже содержит id конкретного типа; см. `box_transit_broker` в `volfram/transit.v` |
| 23 | `x.clone()` на смарткасте immutable-значения (`if item is map[string]Dyn { item.clone() }`) даёт `aliases mutable data from an immutable value` | копировать вручную циклом `for k, v in item { m[k] = v }` |
| 24 | у базового класса нет виртуальных вызовов: метод базы, вызванный из другого метода базы (`prepublish` → `publish`), всегда попадает в реализацию БАЗЫ, а не наследника | нужный наследнику фильтр дублировать в шве драйвера (`TcpTransporter.send_packet`), либо выносить в поле-функцию |
| 25 | `Dyn`-поле, в которое упакован базовый указатель (`[]&Endpoint` → `Dyn(ep)`), помнит СТАТИЧЕСКИЙ тип бокса: `Dyn(&EventEndpoint)` доезжает как `&Endpoint`, и поля наследника теряются | обрабатывать базовый тип явно: `if ep is Endpoint { return ep.id }` в `endpoint_id` (`volfram/context.v`) |

Полезные хелперы, уже готовые в `volfram/utils.v`: `as_map`, `as_array`, `as_string`,
`as_int`, `as_bool`, `match`, `humanize`, `generate_token`, `uniq`, `dot_set`, `safety_object`.
