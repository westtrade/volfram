# Сквозные тесты Volfram ↔ Moleculer

Сквозной тест поднимает **настоящий JS-брокер Moleculer 0.15.2** (`references/moleculer/src`)
и **V-брокер `volfram`** в одном namespace и проверяет обмен по TCP-транспорту в обе
стороны. Это не паритет по вызовам функций (см. `docs/test-parity-plan.md`), а проверка
того, что две реализации одного протокола действительно разговаривают друг с другом.

## Запуск

```bash
# нужен npm install в references/moleculer (без node_modules тест печатает SKIP)
make interop
# или
bash scripts/interop/run.sh              # соберёт V-ноду и прогонит
bash scripts/interop/run.sh --no-build   # взять готовый .tmp/interop/v_node
INTEROP_JS_LOG=debug bash scripts/interop/run.sh
```

Код возврата `0` — все проверки прошли. Логи при падении остаются в
`.tmp/interop/v_node.log` и `.tmp/interop/js_node.log`; при успехе удаляются
(`INTEROP_KEEP=1` оставляет их).

## Что проверяется

| Направление | Проверка |
|---|---|
| JS → V | `math.add` возвращает `42` |
| JS → V | `math.echo` возвращает параметры без искажений (`{"hello":"from-js"}`) |
| JS → V | `math.fail` доносит ошибку целиком: `message`, `code`, `type`, `data` |
| JS → V | событие `from.js` доходит до обработчика V-ноды |
| V → JS | `jsmath.mul` возвращает `42` |
| V → JS | `jsmath.whoami` возвращает `"js-node"` |
| V → JS | событие `from.v` доходит до обработчика JS-ноды |
| обе | обе ноды видят друг друга (`js.nodes=2`), JS получает INFO с сервисами V |
| V | локальный вызов `math.slow` работает при подключённом транзите |
| V | нода штатно останавливается, транзит без warnings/errors |

## Как устроено

`scripts/interop/v_node.v` — V-нода:

* `BrokerAdapter` реализует `volfram.TransitBrokerAPI` (мост «транзит → брокер»);
* `TransitAdapter` реализует `volfram.TransitAPI` (мост «брокер → транзит»), в том числе
  `send_event(mut ctx)` — им пользуются `broker.emit`/`broadcast`;
* TCP-транспорт поднимается с `host=127.0.0.1`, `udpDiscovery=false`, `gossipPeriod=1`,
  в `TransporterHooks` ставится JSON-сериализатор порта;
* `new_transit(broker_adapter, &transporter.TransporterBase, opts)` с
  `opts.connect_delay_ms = 0` вызывается **до** `broker.start()`, затем
  `broker.transit = TransitAPI(transit_adapter)`;
* в конце цикла явно крутятся `transporter.poll(now)` и `transit.poll(now)` — у V-порта
  нет собственного event loop.

`scripts/interop/js_node.cjs` — JS-нода на `references/moleculer/src`:

* `src/*.js` — CommonJS и экспортируют класс напрямую (`module.exports = ServiceBroker`),
  поэтому `require(...)` без деструктуризации;
* URL транспорта обязан быть в форме `<host>:<port>/<nodeID>` — иначе `loadUrls()`
  пишет `WARN ... Missing nodeID` и молча не подключается;
* опция уровня лога — `logLevel`, а не `logger` (`logger: "info"` даёт
  `BrokerOptionsError: Invalid logger configuration`).

`scripts/interop/run.sh` выбирает свободный порт, поднимает JS-ноду, через 1.5 с —
V-ноду, затем грепает `INTEROP`-строки из обоих логов.

## Ожидание готовности (важно)

Узел появляется в реестре по `HELLO` **раньше**, чем приходит `INFO` с сервисами.
Поэтому обе стороны ждут не время, а каталог:

* V-нода — пока `registry.actions.get('jsmath.mul') != none` и
  `registry.events.all_endpoints('from.v', []).len > 0` (до 15 с);
* JS-нода — пока `registry.getServiceList()` не содержит `math` (до 15 с).

Без этого вызов падает с `Service 'math.add' is not found`, хотя `nodes.list()` уже
показывает вторую ноду.

## Найденные и исправленные расхождения протокола

Сквозной тест нашёл четыре бага, которые паритет по вызовам функций не видел:

1. **`endpoint_id` терял адрес.** `EventCatalog` хранит `[]&Endpoint`, а `ctx.copy(ep)`
   упаковывает базовый указатель в `Dyn`; V запоминает статический тип бокса, поэтому
   `Dyn(&EventEndpoint)` доезжал как `&Endpoint`, и `endpoint_id(ep)` возвращал `''`
   (событие уходило с `Missing node info for ''`). Исправлено ветвью
   `if ep is Endpoint` в `volfram/context.v`.
2. **Типизированные срезы в JSON.** `json_encode_any` знал только `[]Dyn`, поэтому
   `Dyn([]string)` уходил в fallback и печатался строкой (`groups: "Dyn(['jsmath'])"`),
   из-за чего JS-транзит падал на `payload.groups.join`. Добавлены ветки
   `[]string`/`[]int`/`[]i64`/`[]f64`/`[]bool` через общий `json_encode_list`.
3. **Путь события в брокере.** Порт собирал пакет события сам
   (`send_to_event_groups` + `TransitAPI.send('event', packet)`), а эталон зовёт
   `transit.sendEvent(ctx)` на каждый удалённый эндпоинт и группирует `groups` по узлу.
   `TransitAPI` получил `send_event(mut ctx)`, старая ветка удалена.
4. **Регистрация сервисов.** `register_local_service`/`add_local_service` брали сервис из
   `b.building_service`, а в JS сервис передаёт себя (`broker.addLocalService(this)`);
   плюс `seq` локального INFO не увеличивался при изменении сервисов, поэтому удалённый
   узел отбрасывал INFO (`node.seq < info.seq`).

## Границы

* Проверяется обмен по TCP с JSON-сериализатором; остальные транспорты (Redis, NATS,
  MQTT, AMQP, Kafka) в порте — заглушки с `TODO(port)`, их interop невозможен без
  внешних пакетов (см. `docs/test-parity-limits.md`).
* Связывание `transit` с брокером — ответственность приложения: в порте нет
  «собери всё сам», адаптеры `TransitBrokerAPI`/`TransitAPI` пишет пользователь
  (в тесте это `scripts/interop/v_node.v`). Это осознанное решение: у V нет
  динамических объектов, а интерфейсные адаптеры держат границу явной.
* Event loop тоже у приложения: `transporter.poll()`/`transit.poll()` вызываются вручную.
