module volfram

// Порт `src/transit.js` из MoleculerJS v0.15.2.
//
// Transit — слой обмена пакетами между узлами: он превращает вызовы брокера
// (request/response/event) в пакеты, публикует их через транспорт, а входящие
// пакеты разбирает обратно в контексты и ответы. В оригинале это ~1500 строк
// на промисах, с тремя «ожидающими» таблицами (`pendingRequests`,
// `pendingReqStreams`, `pendingResStreams`) и стримами Node.js.
//
// Разделы порта (в порядке файла):
//   1. Контракты: `TransitBrokerAPI`, `TransitDiscovererHooks`, метрики, опции.
//   2. Потоки: `TransitStream` — замена `stream.Transform`.
//   3. Ожидающие запросы/потоки (`TransitPendingRequest`, `TransitPendingStream`).
//   4. `Transit` и конструктор.
//   5. Жизненный цикл: connect/after_connect/poll/disconnect/ready.
//   6. Подписки и `messageHandler` с диспетчеризацией по типу пакета.
//   7. `eventHandler`, `requestHandler`, `responseHandler` + обработка потоков.
//   8. `request`/`sendEvent` и отправка потоковых чанков.
//   9. Очистка ожидающих запросов.
//  10. Сериализация ошибок в payload и обратно.
//  11. `sendResponse` (+ потоковый вариант).
//  12. discover/info/ping/pong/heartbeat.
//  13. `publish` и логирование.
//
// Отличия от оригинала, неизбежные в V:
//   * Брокера (`service-broker.js`) ещё нет, поэтому всё общение с ним идёт
//     через контракт `TransitBrokerAPI`: nodeID/instanceID, версия протокола,
//     `stopping`, `contextParamsCloning`, `generateUid`, локальный эндпоинт,
//     вызов обработчика действия, `emitLocalServices`, `broadcastLocal`,
//     `fatal`, `isMetricsEnabled`. TODO(port): заменить на `&ServiceBroker`,
//     когда появится `volfram/broker.v`.
//   * `broker.registry.discoverer` в V ещё не связан с транзитом: обнаружение
//     задаётся хуками `TransitDiscovererHooks` (как в
//     `registry_discoverers_local.v`). Адаптеров поверх `DiscovererBase` нет:
//     V запрещает захватывать ссылку на не-`@[heap]` объект в замыкание
//     («cannot be assigned outside `unsafe` blocks»), поэтому хуки заполняет
//     вызывающий (тест/будущий `Registry`).
//   * `broker.ContextFactory` заменён на `new_context(none)` с ручной
//     установкой полей: брокера-владельца контекста нет, `ctx.broker` = none.
//   * `endpoint.action.handler(ctx)` вызывается через
//     `TransitBrokerAPI.call_action_handler(endpoint, mut ctx)`: в V в схеме
//     действия не может лежать функция.
//   * Промисы заменены синхронным API: `request()` возвращает
//     `&TransitPendingRequest`, который `response_handler` заполняет полями
//     `done/success/data/err`; ожидание — это обработка входящих пакетов.
//     `connect()` не «ждёт» соединения: `after_connect` назначает
//     `connect_ready_at`, а `poll(now_ms)` завершает подключение.
//   * Таймеров в V нет. Вместо `Promise.delay(500)`, `setTimeout(5000)` и
//     `setTimeout(1000)` из обработчика `moleculer-timeout-middleware` —
//     явный `poll(now_ms)`, который завершает подключение, переподключается и
//     закрывает просроченные входящие потоки.
//   * Стримов Node.js нет: `TransitStream` — буфер чанков с состоянием
//     `open/ended/destroyed`. Обратного давления, `pause()/resume()` и
//     `setImmediate` нет; пул «опоздавших» чанков разбирается синхронным
//     циклом. Исходящий поток отправляется либо сразу
//     (`request_with_stream`/`send_response_stream`), либо порциями через
//     `request_stream_chunk`/`request_stream_end`/`request_stream_error`.
//     TODO(port): заменить на настоящий поток, когда в V появится аналог
//     `Readable`.
//   * `Buffer`/`objectMode`: чанк хранится как `Dyn`. Бинарный чанк — `[]u8`
//     (JSON-сериализатор кодирует его как `{"type":"Buffer","data":[...]}`),
//     объектный — сам `Dyn`. `readableObjectMode` в V — поле
//     `TransitStream.object_mode`.
//   * Метрик-реестра нет: регистрация складывается в
//     `metric_registrations`, а значения уходят в хуки
//     `metrics_register_fn`/`metrics_set_fn`/`metrics_increment_fn` из
//     `TransitOpts`. TODO(port): подключить `volfram/metrics_*`.
//   * Логгера нет: сообщения складываются в буферы
//     `infos/debugs/warnings/errors`, как в остальных файлах пакета.
//   * `broker.wrapMethod` (обёртки `transitPublish`/`transitMessageHandler` и
//     `transporterSend`/`transporterReceive`) не воспроизводится: в V нет
//     динамического перехвата методов. TODO(port): хуки обёрток из
//     `middlewares_debugging_transit_logger.v`.
//   * `subscribing` — просто флаг: `makeSubscriptions()` синхронный, поэтому
//     откладывать публикации до завершения подписки не нужно.
//   * `errorRegenerator` берётся из `TransitOpts` (в JS —
//     `broker.errorRegenerator`); при отсутствии используется пустой
//     `Regenerator`.
//   * `_createErrFromPayload` восстанавливает ошибку из карты
//     (`error_to_plain_map` из `serializers_base.v` — обратная операция).
//   * `request()` публикует пакет и только потом регистрирует ожидание:
//     в синхронном V ответ не может прийти между этими шагами. В JS — наоборот.
//   * `removePendingRequestByNodeID` отклоняет запросы, записывая ошибку в
//     `TransitPendingRequest`, а не вызывая `reject` промиса.
//   * `broker.fatal()` записывается в `fatal_message` и передаётся брокеру.
//   * `$transit.error`/`$transporter.*`/`$node.pong` дополнительно попадают в
//     локальный буфер `events` — так тесты видят broadcast без брокера.
//   * `sendNodeInfo(info, nodeID)` принимает `map[string]Dyn` (в JS —
//     `NodeRawInfo`): тип `NodeRawInfo` в V не портирован.
//   * `Date.now()` → `now_ms()` с подменяемыми часами `TransitOpts.now_fn`.
//   * `packet.target = null` в JS → пустая строка (конвенция пакета в V).
//   * `payload.data = null` в JS → `Dyn(0)`.
//   * `opts.maxQueueSize`/`maxChunkSize` — обычные `int`; 0 означает «нет
//     ограничения», как `undefined` в JS.
//
// TODO(port):
//   * `&ServiceBroker` вместо `TransitBrokerAPI` и `broker.wrapMethod`.
//   * `registry.discoverer` вместо `TransitDiscovererHooks`.
//   * `MetricsRegistry` вместо хуков метрик.
//   * Настоящие потоки (`Readable`) и обратное давление.
//   * `Promise`-совместимый `request()` (ожидание ответа без ручного poll).
//   * Таймеры через `time`/`poll` брокера, когда появится цикл событий.

import time

// ── 1. Контракты ────────────────────────────────────────────────────────────

// TransitBrokerAPI — то, что транзиту нужно от брокера.
//
// В JS это `ServiceBroker`; здесь — только реально используемые методы.
// Все методы объявлены в `mut:`-блоке, потому что вызываются из
// mut-методов `Transit`.
pub interface TransitBrokerAPI {
mut:
	// node_id_str — JS `broker.nodeID`.
	node_id_str() string
	// instance_id_str — JS `broker.instanceID`.
	instance_id_str() string
	// protocol_version_str — JS `broker.PROTOCOL_VERSION`.
	protocol_version_str() string
	// is_stopping — JS `broker.stopping`.
	is_stopping() bool
	// context_params_cloning — JS `broker.options.contextParamsCloning`.
	context_params_cloning() bool
	// is_metrics_enabled — JS `broker.isMetricsEnabled()`.
	is_metrics_enabled() bool
	// generate_uid — JS `broker.generateUid()`.
	generate_uid() string
	// get_local_action_endpoint — JS `broker._getLocalActionEndpoint(action)`.
	// Возвращает `none`, если действия нет.
	get_local_action_endpoint(action string) ?Dyn
	// call_action_handler — JS `endpoint.action.handler(ctx)`.
	call_action_handler(endpoint Dyn, mut ctx Context) !AnyValue
	// emit_local_services — JS `broker.emitLocalServices(ctx)`.
	emit_local_services(mut ctx Context) !AnyValue
	// broadcast_local — JS `broker.broadcastLocal(event, payload)`.
	broadcast_local(event string, payload map[string]Dyn)
	// fatal — JS `broker.fatal(message)`.
	fatal(message string)
}

// TransitDiscovererHooks — методы обнаружителя, которые вызывает транзит.
//
// В JS это `broker.registry.discoverer`; в V реестр ещё не связан с транзитом,
// поэтому используется набор хуков (тот же приём, что в
// `registry_discoverers_local.v`). Пустой хук — no-op, как отсутствие
// обнаружителя.
pub struct TransitDiscovererHooks {
pub mut:
	send_local_node_info         ?fn (node_id string) !
	discover_all_nodes           ?fn () !
	process_remote_node_info     ?fn (node_id string, payload map[string]Dyn) !
	remote_node_disconnected     ?fn (node_id string, is_unexpected bool) !
	heartbeat_received           ?fn (node_id string, payload map[string]Dyn) !
	local_node_disconnected      ?fn () !
}

// set_discoverer_hooks — подключить обнаружитель реестра (JS `this.discoverer`
// транзит берёт из `broker.registry.discoverer` в конструкторе).
//
// Без этих хуков входящие INFO/HEARTBEAT/DISCOVER молча теряются: узел видит
// соседа по транспортному gossip, но не узнаёт о его сервисах, и вызовы
// падают с `Service 'x.y' is not found.`
pub fn (mut t Transit) set_discoverer_hooks(hooks TransitDiscovererHooks) {
	t.opts.discoverer = hooks
}

// TransitMetricsRegisterFn — хук регистрации метрики (замена `metrics.register`).
pub type TransitMetricsRegisterFn = fn (name string, metric_type string, opts map[string]Dyn)

// TransitMetricsSetFn — хук `metrics.set(name, value, labels)`.
pub type TransitMetricsSetFn = fn (name string, labels map[string]Dyn, value f64)

// TransitMetricsIncrementFn — хук `metrics.increment(name, labels)`.
pub type TransitMetricsIncrementFn = fn (name string, labels map[string]Dyn, value f64)

// TransitOpts — опции транзита (JS `opts` + поля, которых в JS не было).
pub struct TransitOpts {
pub mut:
	// max_queue_size — JS `opts.maxQueueSize`; 0 — без ограничения.
	max_queue_size int
	// max_chunk_size — JS `opts.maxChunkSize`; 0 — не дробить буферы.
	max_chunk_size int
	// disable_reconnect — JS `opts.disableReconnect`.
	disable_reconnect bool
	// disable_version_check — JS `opts.disableVersionCheck`.
	disable_version_check bool
	// connect_delay_ms — замена `Promise.delay(500)` в `afterConnect`.
	connect_delay_ms int = 500
	// reconnect_delay_ms — замена `setTimeout(..., 5000)` в обработчике ошибки.
	reconnect_delay_ms int = 5000
	// stream_timeout_ms — замена `setTimeout(..., 1000)` в обработчике
	// `moleculer-timeout-middleware`.
	stream_timeout_ms int = 1000
	// max_stream_pool_chunks — максимум не по порядку пришедших пакетов
	// в одном входящем потоке; 0 — без ограничения.
	max_stream_pool_chunks int = 1024
	// max_stream_pool_bytes — максимум сериализованных данных таких пакетов
	// в одном входящем потоке; 0 — без ограничения.
	max_stream_pool_bytes int = 1024 * 1024
	// now_fn — подменяемые часы (для тестов); по умолчанию `time.now()`.
	now_fn ?fn () i64
	// error_regenerator — JS `broker.errorRegenerator`.
	error_regenerator ?Regenerator
	// discoverer — методы обнаружителя (JS `broker.registry.discoverer`).
	discoverer TransitDiscovererHooks
	// metrics_register_fn — JS `metrics.register`.
	metrics_register_fn ?TransitMetricsRegisterFn
	// metrics_set_fn — JS `metrics.set`.
	metrics_set_fn ?TransitMetricsSetFn
	// metrics_increment_fn — JS `metrics.increment`.
	metrics_increment_fn ?TransitMetricsIncrementFn
}

// TransitMetricRegistration — запись о зарегистрированной метрике.
pub struct TransitMetricRegistration {
pub mut:
	name        string
	typ         string
	label_names []string
}

// TransitLocalEvent — локальное событие брокера (замена `broadcastLocal`).
pub struct TransitLocalEvent {
pub mut:
	event   string
	payload map[string]Dyn
}

// ── 2. Потоки ───────────────────────────────────────────────────────────────

// TransitStreamState — состояние потока (JS: `readable`/`destroyed`).
pub enum TransitStreamState {
	open
	ended
	destroyed
}

// TransitStream — замена `stream.Transform` из Node.js.
//
// Чанки складываются в буфер; `end()` завершает поток, `destroy()`/`fail()`
// переводят его в состояние ошибки. Потребитель читает `chunks` после того,
// как `poll`/обработчик пакета завершил поток.
@[heap]
pub struct TransitStream {
pub mut:
	// id — requestID, к которому относится поток.
	id string
	// object_mode — JS `readableObjectMode`.
	object_mode bool
	// chunks — принятые/отправленные чанки в порядке следования.
	chunks []Dyn
	// state — состояние потока.
	state TransitStreamState = .open
	// has_error — была ли ошибка (JS: событие "error").
	has_error bool
	// err — ошибка потока.
	err MoleculerError
}

// new_transit_stream — конструктор потока.
pub fn new_transit_stream(id string, object_mode bool) &TransitStream {
	return &TransitStream{
		id:          id
		object_mode: object_mode
	}
}

// write — добавить чанк (JS `stream.write(chunk)`).
pub fn (mut s TransitStream) write(chunk Dyn) {
	if s.state != .open {
		return
	}
	s.chunks << chunk
}

// end — завершить поток (JS `stream.end()`).
pub fn (mut s TransitStream) end() {
	if s.state == .open {
		s.state = .ended
	}
}

// destroy — уничтожить поток с ошибкой (JS `stream.destroy(new Error(msg))`).
pub fn (mut s TransitStream) destroy(message string) {
	s.fail(moleculer_error(message, 500, 'STREAM_DESTROYED', map[string]Dyn{}))
}

// fail — уничтожить поток с готовой ошибкой.
pub fn (mut s TransitStream) fail(err MoleculerError) {
	if s.state == .destroyed {
		return
	}
	s.state = .destroyed
	s.has_error = true
	s.err = err
}

// is_destroyed — JS `stream.destroyed`.
pub fn (s &TransitStream) is_destroyed() bool {
	return s.state == .destroyed
}

// is_ended — поток завершён без ошибки.
pub fn (s &TransitStream) is_ended() bool {
	return s.state == .ended
}

// is_open — поток ещё принимает чанки.
pub fn (s &TransitStream) is_open() bool {
	return s.state == .open
}

// ── 3. Ожидающие запросы и потоки ───────────────────────────────────────────

// TransitPendingRequest — запись `pendingRequests` в JS.
//
// Вместо `resolve/reject` промиса запись хранит готовый ответ: `done`,
// `success`, `data` или `err`. Указатель на неё возвращает `request()`,
// поэтому вызывающий видит результат после `response_handler`.
@[heap]
pub struct TransitPendingRequest {
pub mut:
	id       string
	action   string
	node_id  string
	ctx      Context
	// stream — поток запроса (JS `request.stream`).
	stream &TransitStream = unsafe { nil }
	// stream_seq — последний отправленный `seq` (JS `payload.seq`).
	stream_seq int
	// base_payload — шаблон пакета для чанков (JS `Object.assign({}, payload)`).
	base_payload map[string]Dyn
	// done — ответ получен (или запрос отклонён).
	done bool
	// success — ответ успешный.
	success bool
	// data — данные ответа.
	data Dyn
	// has_error — ответ содержит ошибку.
	has_error bool
	// err — ошибка ответа/отклонения.
	err MoleculerError
}

// TransitPendingStream — запись `pendingReqStreams`/`pendingResStreams` в JS.
@[heap]
pub struct TransitPendingStream {
pub mut:
	// sender — узел-источник потока.
	sender string
	// stream — собираемый поток.
	stream &TransitStream = unsafe { nil }
	// prev_seq — последний принятый `seq` (JS `$prevSeq`).
	prev_seq int = -1
	// pool — «опоздавшие» чанки по `seq` (JS `$pool`).
	pool map[int]map[string]Dyn
	// pool_bytes — сериализованный размер пакетов в `pool`; обновляется за
	// O(размера пакета), без повторного обхода всего пула.
	pool_bytes int
	// timeout_at — момент, когда входящий поток надо закрыть (0 — не закрывать).
	timeout_at i64
}

// new_transit_pending_stream — конструктор записи ожидающего потока.
pub fn new_transit_pending_stream(sender string, stream &TransitStream, timeout_at i64) &TransitPendingStream {
	return &TransitPendingStream{
		sender:     sender
		stream:     stream
		prev_seq:   -1
		pool:       map[int]map[string]Dyn{}
		timeout_at: timeout_at
	}
}

// TransitStreamOutcome — результат `_handleIncomingRequestStream` в JS:
// `false` (не поток), `null` (чанк принят/ожидание) или сам поток.
pub enum TransitStreamOutcome {
	not_stream
	waiting
	ready
}

// ── 4. Transit ──────────────────────────────────────────────────────────────

// Transit — обмен пакетами между узлами (JS `Transit`).
@[heap]
pub struct Transit {
pub mut:
	// broker — контракт брокера (TODO(port): `&ServiceBroker`).
	broker TransitBrokerAPI
	// node_id — ID локального узла (JS `this.nodeID`).
	node_id string
	// instance_id — ID экземпляра брокера (JS `this.instanceID`).
	instance_id string
	// tx — транспорт (JS `this.tx`).
	tx &TransporterBase = unsafe { nil }
	// opts — опции транзита.
	opts TransitOpts
	// error_regenerator — JS `this.errorRegenerator`.
	error_regenerator Regenerator

	// connected — транспорт подключён (JS `this.connected`).
	connected bool
	// disconnecting — идёт отключение (JS `this.disconnecting`).
	disconnecting bool
	// is_ready — узел готов рассылать INFO (JS `this.isReady`).
	is_ready bool
	// subscribing — идёт подписка (JS `this.subscribing`).
	subscribing bool
	// connect_pending — `connect()` ещё не завершён (JS `__connectResolve`).
	connect_pending bool
	// connect_ready_at — момент завершения подключения (замена `delay(500)`).
	connect_ready_at i64
	// reconnect_at — момент переподключения (замена `setTimeout(5000)`).
	reconnect_at i64
	// last_was_reconnect — аргумент `afterConnect` для события `connected`.
	last_was_reconnect bool

	// pending_requests — ожидающие ответа запросы (JS `pendingRequests`).
	pending_requests map[string]&TransitPendingRequest
	// pending_req_streams — входящие потоки запросов (JS `pendingReqStreams`).
	pending_req_streams map[string]&TransitPendingStream
	// pending_res_streams — входящие потоки ответов (JS `pendingResStreams`).
	pending_res_streams map[string]&TransitPendingStream
	// streams — живые потоки по requestID (в JS поток лежит в ctx.stream;
	// в V `ctx.stream` хранит строковый id, а сам поток — здесь).
	streams map[string]&TransitStream

	// metric_registrations — зарегистрированные метрики.
	metric_registrations []TransitMetricRegistration
	// orphan_responses — счётчик ответов без запроса (для тестов).
	orphan_responses int

	// infos — буфер info-сообщений (замена логгера).
	infos []string
	// debugs — буфер debug-сообщений.
	debugs []string
	// warnings — буфер warn-сообщений.
	warnings []string
	// errors — буфер error-сообщений.
	errors []string
	// events — локальные broadcast-события (замена подписки брокера).
	events []TransitLocalEvent
	// fatal_message — сообщение последнего `broker.fatal()`.
	fatal_message string
}

// new_transit — конструктор `new Transit(broker, transporter, opts)`.
//
// `broker` — контракт брокера; `tx` — транспорт; `opts` — опции. Пустой
// `opts.error_regenerator` заменяется пустым регенератором, пустые хуки
// обнаружителя — no-op.
pub fn new_transit(broker TransitBrokerAPI, tx &TransporterBase, opts TransitOpts) &Transit {
	mut b := broker
	mut t := &Transit{
		broker:              b
		node_id:             b.node_id_str()
		instance_id:         b.instance_id_str()
		tx:                  tx
		opts:                opts
		error_regenerator:   resolve_regenerator(opts.error_regenerator)
		pending_requests:    map[string]&TransitPendingRequest{}
		pending_req_streams: map[string]&TransitPendingStream{}
		pending_res_streams: map[string]&TransitPendingStream{}
		streams:             map[string]&TransitStream{}
	}
	if tx != unsafe { nil } {
		tx.set_message_handler(TransitMessageHandlerAdapter{
			transit: t
		})
		tx.set_after_connect(TransitAfterConnectAdapter{
			transit: t
		})
		tx.init(Dyn(t))
	}
	t.register_moleculer_metrics()
	return t
}

// ── адаптеры транспорта ─────────────────────────────────────────────────────

// TransitMessageHandlerAdapter — мост `TransporterMessageHandler` → `Transit`.
@[heap]
struct TransitMessageHandlerAdapter {
	transit &Transit = unsafe { nil }
}

fn (a TransitMessageHandlerAdapter) handle(cmd string, packet Packet) ! {
	mut t := a.transit
	t.message_handler(cmd, packet)
}

// TransitAfterConnectAdapter — мост `TransporterAfterConnect` → `Transit`.
@[heap]
struct TransitAfterConnectAdapter {
	transit &Transit = unsafe { nil }
}

fn (a TransitAfterConnectAdapter) after_connect(was_reconnect bool) ! {
	mut t := a.transit
	t.after_connect(was_reconnect)!
}

// TransitErrorHandlerAdapter — мост `TransporterErrorHandler` → `Transit`.
@[heap]
struct TransitErrorHandlerAdapter {
	transit &Transit = unsafe { nil }
}

fn (a TransitErrorHandlerAdapter) handle_error(err IError) {
	mut t := a.transit
	t.handle_connect_error(err)
}

// ── TransporterTransit для `TransporterBase.init` ───────────────────────────

// broker_ref — JS `transit.broker` (типизированный доступ внутри порта).
pub fn (t &Transit) broker_ref() TransitBrokerAPI {
	return t.broker
}

// ref_broker — брокер транзита как `Dyn` для контракта `TransporterTransit`
// (см. `TransporterBase.init`).
//
// Возвращать здесь `TransitBrokerAPI` нельзя: интерфейсы в V структурные, и
// cgen тогда вставляет `Transit` в dispatch-таблицу `LoggerFactoryRef.ref_broker`
// (там нужен `Dyn`) и падает с
// `incompatible types when returning type 'TransitBrokerAPI' but 'Dyn'`.
// Упаковка интерфейса в пустой `Dyn` компилируется корректно.
pub fn (t &Transit) ref_broker() Dyn {
	return box_transit_broker(t.broker)
}

// box_transit_broker — упаковка интерфейса брокера в пустой `Dyn`.
//
// Обходной путь для дефекта cgen V 0.5.2: если в единице компиляции нет ни
// одного типа, реализующего `TransitBrokerAPI` (а при сборке тестов пакета это
// норма — реализатор живёт в коде приложения), cgen печатает `return b;` без
// упаковки, и cc падает с
// `incompatible types when returning type 'TransitBrokerAPI' but 'Dyn' was expected`.
// Явный каст `Dyn(b)` и generic-обёртка `to_dyn[T](v T) Dyn` печатают то же
// самое. Раскладка всех интерфейсов V одинакова ({void* _object, u32 _typ}),
// поэтому копируем значение побайтово — `_typ` уже содержит id конкретного типа.
fn box_transit_broker(b TransitBrokerAPI) Dyn {
	mut out := Dyn(0)
	unsafe {
		vmemcpy(&out, &b, sizeof(Dyn))
	}
	return out
}

// ref_node_id — JS `transit.nodeID`.
pub fn (t &Transit) ref_node_id() string {
	return t.node_id
}

// ── 5. Жизненный цикл ───────────────────────────────────────────────────────

// now_ms — текущее время в миллисекундах (JS `Date.now()`).
pub fn (t &Transit) now_ms() i64 {
	if f := t.opts.now_fn {
		return f()
	}
	return time.now().unix_milli()
}

// connect — подключение транспорта (JS `connect()`).
//
// В JS возвращает промис, который резолвится после `afterConnect`; здесь
// подключение завершает `after_connect`/`poll`.
pub fn (mut t Transit) connect() ! {
	t.log_info('Connecting to the transporter...')
	t.connect_pending = true
	t.do_connect()
}

// do_connect — JS `doConnect()`: `tx.connect(errorHandler)`.
fn (mut t Transit) do_connect() {
	if t.tx == unsafe { nil } {
		t.handle_connect_error(IError(moleculer_error('Transporter is not set.', 500, 'NO_TRANSPORTER', map[string]Dyn{})))
		return
	}
	t.tx.connect(TransitErrorHandlerAdapter{
		transit: t
	}) or { t.handle_connect_error(err) }
}

// handle_connect_error — JS `errorHandler` из `connect()`.
pub fn (mut t Transit) handle_connect_error(err IError) {
	t.log_warn('Connection is failed.')
	if err.msg() != '' {
		t.log_warn(err.msg())
	} else {
		t.log_warn('Unknown error')
	}
	t.log_debug('Connection error: ${err.msg()}')
	if t.opts.disable_reconnect {
		return
	}
	t.reconnect_at = t.now_ms() + t.opts.reconnect_delay_ms
}

// after_connect — JS `afterConnect(wasReconnect)`.
//
// Синхронный: подписки/INFO выполняются сразу, а завершение подключения
// (в JS — `delay(500)`) откладывается до `poll(now_ms)` либо выполняется
// сразу, если `connect_delay_ms <= 0`.
pub fn (mut t Transit) after_connect(was_reconnect bool) ! {
	t.last_was_reconnect = was_reconnect
	if was_reconnect {
		t.call_discoverer_send_local_node_info('')!
	} else {
		t.make_subscriptions()!
	}
	t.call_discoverer_discover_all_nodes()!
	if t.opts.connect_delay_ms <= 0 {
		t.finish_connected()
	} else {
		t.connect_ready_at = t.now_ms() + t.opts.connect_delay_ms
	}
}

// finish_connected — вторая половина `afterConnect` (после задержки).
fn (mut t Transit) finish_connected() {
	if t.connected {
		return
	}
	t.connected = true
	t.connect_ready_at = 0
	t.metric_set(moleculer_transit_connected, map[string]Dyn{}, 1.0)
	t.broadcast_local('$transporter.connected', {
		'wasReconnect': Dyn(t.last_was_reconnect)
	})
	if t.connect_pending {
		t.is_ready = true
		t.connect_pending = false
	}
}

// poll — обслуживание отложенных действий (замена таймеров JS).
//
//   * завершает подключение, когда истекла `connect_delay_ms`;
//   * переподключается, когда истекла `reconnect_delay_ms`;
//   * закрывает входящие потоки запросов, просроченные по
//     `stream_timeout_ms` (JS `moleculer-timeout-middleware` + `setTimeout`).
pub fn (mut t Transit) poll(now_ms i64) {
	if t.connect_ready_at > 0 && now_ms >= t.connect_ready_at {
		t.finish_connected()
	}
	if t.reconnect_at > 0 && now_ms >= t.reconnect_at {
		t.reconnect_at = 0
		t.log_info('Reconnecting...')
		t.do_connect()
	}
	t.expire_incoming_streams(now_ms)
}

// expire_incoming_streams — закрытие просроченных входящих потоков запросов
// и ответов с очисткой всех индексов.
fn (mut t Transit) expire_incoming_streams(now_ms i64) {
	mut expired_req := []string{}
	for id, ps in t.pending_req_streams {
		if ps.timeout_at > 0 && now_ms >= ps.timeout_at {
			expired_req << id
		}
	}
	mut expired_res := []string{}
	for id, ps in t.pending_res_streams {
		if ps.timeout_at > 0 && now_ms >= ps.timeout_at {
			expired_res << id
		}
	}
	for id in expired_req {
		if ps := t.pending_req_streams[id] {
			message := 'Pending request stream ${id} have been closed by timeout ${t.opts.stream_timeout_ms} ms'
			t.destroy_stream_if_possible(ps.stream, message)
		}
		t.remove_pending_request(id)
	}
	for id in expired_res {
		if ps := t.pending_res_streams[id] {
			message := 'Pending response stream ${id} have been closed by timeout ${t.opts.stream_timeout_ms} ms'
			t.destroy_stream_if_possible(ps.stream, message)
			if mut req := t.pending_requests[id] {
				req.done = true
				req.success = false
				req.has_error = true
				req.err = request_timeout_error({
					'action': Dyn(req.action)
					'nodeID': Dyn(req.node_id)
				})
			}
		}
		t.remove_pending_request(id)
	}
}

// disconnect — отключение транспорта (JS `disconnect()`).
pub fn (mut t Transit) disconnect() ! {
	t.connected = false
	t.is_ready = false
	t.disconnecting = true
	t.metric_set(moleculer_transit_connected, map[string]Dyn{}, 0.0)
	t.broadcast_local('$transporter.disconnected', {
		'graceFul': Dyn(true)
	})

	if t.tx != unsafe { nil } && t.tx.connected {
		t.call_discoverer_local_node_disconnected()!
	}

	if t.tx != unsafe { nil } {
		t.tx.disconnect()!
	}
	t.disconnecting = false
}

// ready — узел готов (JS `ready()`).
pub fn (mut t Transit) ready() {
	if t.connected {
		t.metric_set(moleculer_transit_ready, map[string]Dyn{}, 1.0)
	}
}

// send_disconnect_packet — публикация DISCONNECT (JS `sendDisconnectPacket()`).
pub fn (mut t Transit) send_disconnect_packet() ! {
	packet := new_packet(packet_type_disconnect, '', none)
	t.publish(packet) or { t.log_debug('Unable to send DISCONNECT packet. ${err.msg()}') }
}

// make_subscriptions — подписка на все топики транзита (JS `makeSubscriptions()`).
pub fn (mut t Transit) make_subscriptions() ! {
	if t.tx == unsafe { nil } {
		return
	}
	t.subscribing = true
	t.tx.make_subscriptions([
		TransporterTopic{
			cmd:     packet_type_event
			node_id: t.node_id
		},
		TransporterTopic{
			cmd:     packet_type_request
			node_id: t.node_id
		},
		TransporterTopic{
			cmd:     packet_type_response
			node_id: t.node_id
		},
		TransporterTopic{
			cmd:     packet_type_discover
			node_id: ''
		},
		TransporterTopic{
			cmd:     packet_type_discover
			node_id: t.node_id
		},
		TransporterTopic{
			cmd:     packet_type_info
			node_id: ''
		},
		TransporterTopic{
			cmd:     packet_type_info
			node_id: t.node_id
		},
		TransporterTopic{
			cmd:     packet_type_disconnect
			node_id: ''
		},
		TransporterTopic{
			cmd:     packet_type_heartbeat
			node_id: ''
		},
		TransporterTopic{
			cmd:     packet_type_ping
			node_id: ''
		},
		TransporterTopic{
			cmd:     packet_type_ping
			node_id: t.node_id
		},
		TransporterTopic{
			cmd:     packet_type_pong
			node_id: t.node_id
		},
	])!
	t.subscribing = false
}

// publish — публикация пакета (JS `publish(packet)`).
pub fn (mut t Transit) publish(packet Packet) ! {
	if t.tx == unsafe { nil } {
		return IError(moleculer_error('Transporter is not set.', 500, 'NO_TRANSPORTER', map[string]Dyn{}))
	}
	t.tx.prepublish(packet)!
}

// ── метрики и логи ──────────────────────────────────────────────────────────

// register_moleculer_metrics — JS `registerMoleculerMetrics()`.
pub fn (mut t Transit) register_moleculer_metrics() {
	if !t.broker.is_metrics_enabled() {
		return
	}
	t.metric_register(moleculer_transit_ready, metric_type_gauge, []string{})
	t.metric_set(moleculer_transit_ready, map[string]Dyn{}, 0.0)
	t.metric_register(moleculer_transit_connected, metric_type_gauge, []string{})
	t.metric_set(moleculer_transit_connected, map[string]Dyn{}, 0.0)
	t.metric_register(moleculer_transit_pong_time, metric_type_gauge, ['targetNodeID'])
	t.metric_register(moleculer_transit_pong_systime_diff, metric_type_gauge, ['targetNodeID'])
	t.metric_register(moleculer_transit_orphan_response_total, metric_type_counter, []string{})
}

// metric_register — регистрация метрики (JS `metrics.register`).
fn (mut t Transit) metric_register(name string, typ string, label_names []string) {
	t.metric_registrations << TransitMetricRegistration{
		name:        name
		typ:         typ
		label_names: label_names.clone()
	}
	if f := t.opts.metrics_register_fn {
		f(name, typ, {
			'labelNames': Dyn(label_names)
		})
	}
}

// metric_set — JS `metrics.set(name, value, labels)`.
fn (mut t Transit) metric_set(name string, labels map[string]Dyn, value f64) {
	if f := t.opts.metrics_set_fn {
		f(name, labels, value)
	}
}

// metric_increment — JS `metrics.increment(name, labels)`.
fn (mut t Transit) metric_increment(name string, labels map[string]Dyn) {
	if f := t.opts.metrics_increment_fn {
		f(name, labels, 1.0)
	}
}

// log_info — info-сообщение (в JS `logger.info`).
pub fn (mut t Transit) log_info(message string) {
	t.infos << message
}

// log_debug — debug-сообщение (в JS `logger.debug`).
pub fn (mut t Transit) log_debug(message string) {
	t.debugs << message
}

// log_warn — warn-сообщение (в JS `logger.warn`).
pub fn (mut t Transit) log_warn(message string) {
	t.warnings << message
}

// log_error — error-сообщение (в JS `logger.error`).
pub fn (mut t Transit) log_error(message string) {
	t.errors << message
}

// broadcast_local — JS `broker.broadcastLocal` + локальный буфер событий.
fn (mut t Transit) broadcast_local(event string, payload map[string]Dyn) {
	t.events << TransitLocalEvent{
		event:   event
		payload: payload.clone()
	}
	t.broker.broadcast_local(event, payload)
}

// report_transit_error — логирование ошибки пакета и `$transit.error`.
fn (mut t Transit) report_transit_error(err IError, typ string) {
	mut me := moleculer_error(err.msg(), err.code(), '', map[string]Dyn{})
	if err is MoleculerError {
		me = err
	}
	t.errors << me.message
	t.broadcast_local('$transit.error', {
		'error':  Dyn(me)
		'module': Dyn('transit')
		'type':   Dyn(typ)
	})
}

// publish_catch — публикация с обработкой ошибки (JS `.catch(publishCatch)`).
fn (mut t Transit) publish_catch(packet Packet, message string, typ string) bool {
	t.publish(packet) or {
		t.errors << message
		t.report_transit_error(err, typ)
		return false
	}
	return true
}

// ── хуки обнаружителя ───────────────────────────────────────────────────────

fn (mut t Transit) call_discoverer_send_local_node_info(node_id string) ! {
	if f := t.opts.discoverer.send_local_node_info {
		f(node_id)!
	}
}

fn (mut t Transit) call_discoverer_discover_all_nodes() ! {
	if f := t.opts.discoverer.discover_all_nodes {
		f()!
	}
}

fn (mut t Transit) call_discoverer_process_remote_node_info(node_id string, payload map[string]Dyn) ! {
	if f := t.opts.discoverer.process_remote_node_info {
		f(node_id, payload)!
	}
}

fn (mut t Transit) call_discoverer_remote_node_disconnected(node_id string, is_unexpected bool) ! {
	if f := t.opts.discoverer.remote_node_disconnected {
		f(node_id, is_unexpected)!
	}
}

fn (mut t Transit) call_discoverer_heartbeat_received(node_id string, payload map[string]Dyn) ! {
	if f := t.opts.discoverer.heartbeat_received {
		f(node_id, payload)!
	}
}

fn (mut t Transit) call_discoverer_local_node_disconnected() ! {
	if f := t.opts.discoverer.local_node_disconnected {
		f()!
	}
}

// ── 6. Входящие пакеты ──────────────────────────────────────────────────────

// message_handler — обработчик входящих пакетов (JS `messageHandler(cmd, packet)`).
//
// Возвращает ошибку только на неисправимый пакет (нет payload, несовместимая
// версия протокола): в JS эти ветки бросают исключение, которое ловит внешний
// `.catch` и превращает в `$transit.error`.
pub fn (mut t Transit) message_handler(cmd string, packet Packet) ! {
	payload := as_map(packet.payload)
	if payload.len == 0 {
		err := moleculer_server_error('Missing response payload.', 500, 'MISSING_PAYLOAD',
			map[string]Dyn{})
		t.report_transit_error(IError(err), failed_processing_packet)
		return IError(err)
	}

	ver := str_field(payload, 'ver')
	broker_version := t.broker.protocol_version_str()
	if ver != broker_version && !t.opts.disable_version_check {
		err := protocol_version_mismatch_error({
			'nodeID':   Dyn(str_field(payload, 'sender'))
			'actual':   Dyn(broker_version)
			'received': Dyn(ver)
		})
		t.report_transit_error(IError(err), failed_processing_packet)
		return IError(err)
	}

	sender := str_field(payload, 'sender')
	if sender == t.node_id {
		if cmd == packet_type_info && str_field(payload, 'instanceID') != t.instance_id {
			t.fatal_message = 'ServiceBroker has detected a nodeID conflict, use unique nodeIDs. ServiceBroker stopped.'
			t.log_error(t.fatal_message)
			t.broker.fatal(t.fatal_message)
			return
		}
		if cmd != packet_type_event && cmd != packet_type_request && cmd != packet_type_response {
			return
		}
	}

	t.dispatch_packet(cmd, payload)
}

// dispatch_packet — диспетчеризация по типу пакета (JS `switch (cmd)`).
fn (mut t Transit) dispatch_packet(cmd string, payload map[string]Dyn) {
	match cmd {
		packet_type_request {
			t.request_handler(payload) or {
				t.report_transit_error(err, failed_processing_packet)
			}
		}
		packet_type_response {
			t.response_handler(payload)
		}
		packet_type_event {
			t.event_handler(payload) or { t.report_transit_error(err, failed_processing_packet) }
		}
		packet_type_discover {
			t.call_discoverer_send_local_node_info(str_field(payload, 'sender')) or {
				t.report_transit_error(err, failed_processing_packet)
			}
		}
		packet_type_info {
			t.call_discoverer_process_remote_node_info(str_field(payload, 'sender'), payload) or {
				t.report_transit_error(err, failed_processing_packet)
			}
		}
		packet_type_disconnect {
			t.call_discoverer_remote_node_disconnected(str_field(payload, 'sender'), false) or {
				t.report_transit_error(err, failed_processing_packet)
			}
		}
		packet_type_heartbeat {
			t.call_discoverer_heartbeat_received(str_field(payload, 'sender'), payload) or {
				t.report_transit_error(err, failed_processing_packet)
			}
		}
		packet_type_ping {
			t.send_pong(payload)
		}
		packet_type_pong {
			t.process_pong(payload)
		}
		else {}
	}
}

// event_handler — входящее событие (JS `eventHandler(payload)`).
pub fn (mut t Transit) event_handler(payload map[string]Dyn) ! {
	event_name := str_field(payload, 'event')
	id := str_field(payload, 'id')
	sender := str_field(payload, 'sender')
	t.log_debug("<= Event '${event_name}' received from '${sender}' node.")

	if t.broker.is_stopping() {
		t.log_warn("Incoming '${event_name}' event from '${sender}' node is dropped because broker is stopped.")
		return
	}

	mut ctx := new_context(none, none)
	ctx.id = id
	ctx.event_name = event_name
	ctx.set_params(transit_field(payload, 'data'), t.broker.context_params_cloning())
	ctx.event_groups = as_string_list(transit_field(payload, 'groups'))
	ctx.event_type = if as_bool(transit_field(payload, 'broadcast')) {
		'broadcast'
	} else {
		'emit'
	}
	ctx.meta = transit_field_map(payload, 'meta')
	ctx.headers = transit_field_map(payload, 'headers')
	ctx.level = as_int(transit_field(payload, 'level'))
	ctx.tracing = transit_tracing(transit_field(payload, 'tracing'))
	ctx.parent_id = str_field(payload, 'parentID')
	ctx.request_id = str_field(payload, 'requestID')
	ctx.caller = str_field(payload, 'caller')
	ctx.node_id = sender

	t.broker.emit_local_services(mut ctx) or { t.log_error(err.msg()) }
}

// request_handler — входящий запрос (JS `requestHandler(payload)`).
pub fn (mut t Transit) request_handler(payload map[string]Dyn) ! {
	action := str_field(payload, 'action')
	id := str_field(payload, 'id')
	sender := str_field(payload, 'sender')
	t.log_debug("<= Request '${action}' with requestID '${id}' received from '${sender}' node.")

	if t.broker.is_stopping() {
		t.log_warn("Incoming '${action}' request '${id}' from '${sender}' node is dropped because broker is stopped.")
		t.send_response(sender, id, transit_field_map(payload, 'meta'), map[string]Dyn{},
			Dyn(0), service_not_available_error({
			'action': Dyn(action)
			'nodeID': Dyn(t.node_id)
		}))!
		return
	}

	// Действие проверяется до разбора потока: чужой запрос к несуществующему
	// действию не должен выделять поток и пул ещё до ответа «not found».
	endpoint := t.broker.get_local_action_endpoint(action) or {
		t.send_response(sender, id, transit_field_map(payload, 'meta'), map[string]Dyn{},
			Dyn(0), service_not_found_error({
			'action': Dyn(action)
			'nodeID': Dyn(t.node_id)
		}))!
		return
	}

	mut stream := &TransitStream(unsafe { nil })
	if 'stream' in payload {
		outcome, incoming := t.handle_incoming_request_stream(payload)
		if outcome == .waiting {
			return
		}
		if outcome == .ready {
			stream = incoming
		}
	}

	mut ctx := new_context(none, none)
	ctx.set_endpoint(endpoint)
	ctx.id = id
	ctx.set_params(transit_field(payload, 'params'), t.broker.context_params_cloning())
	if stream != unsafe { nil } {
		ctx.stream = Dyn(stream.id)
	}
	ctx.parent_id = str_field(payload, 'parentID')
	ctx.request_id = str_field(payload, 'requestID')
	ctx.caller = str_field(payload, 'caller')
	ctx.meta = transit_field_map(payload, 'meta')
	ctx.headers = transit_field_map(payload, 'headers')
	ctx.level = as_int(transit_field(payload, 'level'))
	ctx.tracing = transit_tracing(transit_field(payload, 'tracing'))
	ctx.node_id = sender
	if 'timeout' in payload {
		ctx.options.timeout = as_int(transit_field(payload, 'timeout'))
	}

	res := t.broker.call_action_handler(endpoint, mut ctx) or {
		t.send_response(sender, id, ctx.meta, ctx.response_headers, Dyn(0),
			transit_error_to_moleculer(err))!
		return
	}
	t.send_response(sender, id, ctx.meta, ctx.response_headers, res.value, none)!
}

// response_handler — входящий ответ (JS `responseHandler(packet)`).
pub fn (mut t Transit) response_handler(payload map[string]Dyn) {
	id := str_field(payload, 'id')
	sender := str_field(payload, 'sender')
	req := t.pending_requests[id] or {
		t.orphan_responses++
		t.log_debug('Orphan response is received. Maybe the request is timed out earlier. ID: ${id}')
		t.metric_increment(moleculer_transit_orphan_response_total, map[string]Dyn{})
		return
	}
	t.log_debug("<= Response '${req.action}' is received from '${sender}'.")
	mut r := req
	r.ctx.node_id = sender
	mut meta := r.ctx.meta.clone()
	for key, value in transit_field_map(payload, 'meta') {
		meta[key] = value
	}
	r.ctx.meta = meta

	if 'stream' in payload {
		if t.handle_incoming_response_stream(payload, id) {
			return
		}
	}

	t.remove_pending_request(id)
	if !as_bool(transit_field(payload, 'success')) {
		r.done = true
		r.success = false
		r.has_error = true
		r.err = t.create_err_from_payload(transit_field(payload, 'error'), payload)
		return
	}
	r.done = true
	r.success = true
	r.data = transit_field(payload, 'data')
}

// ── 7. Входящие потоки ──────────────────────────────────────────────────────

// pool_incoming_stream_packet — сохранить не по порядку пришедший пакет,
// соблюдая пределы числа и сериализованного размера пакетов в пуле.
// Возвращает false, если поток отклонён и все его индексы уже очищены.
fn (mut t Transit) pool_incoming_stream_packet(id string, ps &TransitPendingStream, seq int, payload map[string]Dyn) bool {
	// V 0.5.2 не передаёт `mut &T` корректно при последующем вызове
	// другого метода; здесь сам объект пула уже выделен на куче.
	mut pending := unsafe { ps }
	packet_bytes := json_encode_any(Dyn(payload)).len
	chunk_count := if seq in pending.pool { pending.pool.len } else { pending.pool.len + 1 }
	replaced_bytes := if seq in pending.pool {
		json_encode_any(Dyn(pending.pool[seq] or { map[string]Dyn{} })).len
	} else {
		0
	}
	pool_bytes := pending.pool_bytes - replaced_bytes + packet_bytes
	too_many_chunks := t.opts.max_stream_pool_chunks > 0
		&& chunk_count > t.opts.max_stream_pool_chunks
	too_many_bytes := t.opts.max_stream_pool_bytes > 0
		&& pool_bytes > t.opts.max_stream_pool_bytes
	if too_many_chunks || too_many_bytes {
		message := 'Pending stream ${id} exceeded the buffered packet limit'
		t.destroy_stream_if_possible(pending.stream, message)
		if mut req := t.pending_requests[id] {
			req.done = true
			req.success = false
			req.has_error = true
			req.err = moleculer_error(message, 500, 'STREAM_POOL_LIMIT', map[string]Dyn{})
		}
		t.remove_pending_request(id)
		return false
	}
	pending.pool[seq] = payload
	pending.pool_bytes = pool_bytes
	return true
}

// handle_incoming_request_stream — сборка входящего потока запроса
// (JS `_handleIncomingRequestStream(payload)`).
fn (mut t Transit) handle_incoming_request_stream(payload map[string]Dyn) (TransitStreamOutcome, &TransitStream) {
	id := str_field(payload, 'id')
	seq := as_int(transit_field(payload, 'seq'))
	mut ps := &TransitPendingStream(unsafe { nil })
	if existing := t.pending_req_streams[id] {
		ps = existing
	}
	if !as_bool(transit_field(payload, 'stream')) && ps == unsafe { nil } && seq == 0 {
		return .not_stream, unsafe { nil }
	}
	if ps == unsafe { nil } {
		headers := transit_field_map(payload, 'headers')
		mut stream := new_transit_stream(id, as_bool(headers['$streamObjectMode']))
		ps = new_transit_pending_stream(str_field(payload, 'sender'), stream,
			t.now_ms() + t.opts.stream_timeout_ms)
		t.pending_req_streams[id] = ps
		t.streams[id] = stream
	}
	stream := ps.stream
	if seq > ps.prev_seq + 1 {
		t.pool_incoming_stream_packet(id, ps, seq, payload)
		return .waiting, unsafe { nil }
	}
	ps.prev_seq = seq
	if ps.prev_seq > 0 {
		if !as_bool(transit_field(payload, 'stream')) {
			headers := transit_field_map(payload, 'headers')
			if '$streamError' in headers {
				stream.fail(t.create_err_from_payload(headers['$streamError'], payload))
			}
			stream.end()
			t.pending_req_streams.delete(id)
			t.streams.delete(id)
			return .waiting, unsafe { nil }
		}
		stream.write(transit_chunk_from_params(transit_field(payload, 'params')))
	}
	t.drain_request_stream_pool(ps)
	if seq == 0 {
		return .ready, stream
	}
	return .waiting, unsafe { nil }
}

// handle_incoming_request_stream_flag — обёртка для дифференциального
// проигрывателя (JS `_handleIncomingRequestStream(payload)`).
//
// Эталон возвращает `false`, когда пакет не относится к потоку, иначе —
// объект `Transform` (на проводе он кодируется как `null`: собственных
// перечислимых полей у него нет). Флаг `true` — «это не пакет потока».
pub fn (mut t Transit) handle_incoming_request_stream_flag(payload map[string]Dyn) bool {
	outcome, _ := t.handle_incoming_request_stream(payload)
	return outcome == .not_stream
}

// drain_request_stream_pool — разбор «опоздавших» чанков запроса
// (JS: `while (stream.$pool.has(nextSeq)) … setImmediate(...)`).
fn (mut t Transit) drain_request_stream_pool(ps &TransitPendingStream) {
	mut pending := unsafe { ps }
	mut guard := 0
	for guard < 1024 {
		next_seq := pending.prev_seq + 1
		if next_seq !in pending.pool {
			return
		}
		next_packet := pending.pool[next_seq] or { return }
		pending.pool_bytes -= json_encode_any(Dyn(next_packet)).len
		pending.pool.delete(next_seq)
		t.request_handler(next_packet) or {
			t.report_transit_error(err, failed_processing_packet)
		}
		guard++
	}
}

// restore_pending_request_for_stream — восстановить запись ожидания,
// которой не хватает для разбора входящего потока.
//
// Нужна проигрывателю паритета: снимок `pendingRequests` эталона держит
// живые `Context`/`Promise`, поэтому провод несёт только идентификаторы.
// Порт заводит по ним запись ожидания, чтобы
// `handle_incoming_response_stream` мог найти её по `payload.id`.
pub fn (mut t Transit) restore_pending_request_for_stream(id string, action string, node_id string) bool {
	if id == '' || action == '' {
		return false
	}
	if id in t.pending_requests {
		return true
	}
	mut ctx := new_context(none, none)
	ctx.action = action
	ctx.id = id
	ctx.node_id = node_id
	req := &TransitPendingRequest{
		id:      id
		action:  action
		node_id: node_id
		ctx:     ctx
	}
	t.pending_requests[id] = req
	return true
}

// handle_incoming_response_stream_pub — обёртка для внешних вызывающих.
pub fn (mut t Transit) handle_incoming_response_stream_pub(payload map[string]Dyn, id string) bool {
	return t.handle_incoming_response_stream(payload, id)
}

// handle_incoming_response_stream — сборка входящего потока ответа
// (JS `_handleIncomingResponseStream(packet, req)`). `true` — пакет потреблён.
fn (mut t Transit) handle_incoming_response_stream(payload map[string]Dyn, id string) bool {
	mut req := t.pending_requests[id] or { return false }
	seq := as_int(transit_field(payload, 'seq'))
	mut ps := &TransitPendingStream(unsafe { nil })
	if existing := t.pending_res_streams[id] {
		ps = existing
	}
	if ps == unsafe { nil } {
		headers := transit_field_map(payload, 'headers')
		mut stream := new_transit_stream(id, as_bool(headers['$streamObjectMode']))
		ps = new_transit_pending_stream(str_field(payload, 'sender'), stream,
			t.now_ms() + t.opts.stream_timeout_ms)
		t.pending_res_streams[id] = ps
		t.streams[id] = stream
	}
	stream := ps.stream
	if seq > ps.prev_seq + 1 {
		t.pool_incoming_stream_packet(id, ps, seq, payload)
		return true
	}
	ps.prev_seq = seq
	if seq == 0 {
		req.done = true
		req.success = true
		req.data = Dyn(stream.id)
	}
	if ps.prev_seq > 0 {
		if !as_bool(transit_field(payload, 'stream')) {
			if !as_bool(transit_field(payload, 'success')) {
				stream.fail(t.create_err_from_payload(transit_field(payload, 'error'), payload))
			}
			stream.end()
			t.remove_pending_request(id)
			return true
		}
		stream.write(transit_chunk_from_params(transit_field(payload, 'data')))
	}
	t.drain_response_stream_pool(ps)
	return true
}

// drain_response_stream_pool — разбор «опоздавших» чанков ответа.
fn (mut t Transit) drain_response_stream_pool(ps &TransitPendingStream) {
	mut pending := unsafe { ps }
	mut guard := 0
	for guard < 1024 {
		next_seq := pending.prev_seq + 1
		if next_seq !in pending.pool {
			return
		}
		next_packet := pending.pool[next_seq] or { return }
		pending.pool_bytes -= json_encode_any(Dyn(next_packet)).len
		pending.pool.delete(next_seq)
		t.response_handler(next_packet)
		guard++
	}
}

// ── вспомогательные разборщики payload ──────────────────────────────────────

// transit_ctx_action_name — имя действия контекста (JS `ctx.action.name`).
//
// В V `ctx.action` хранит строку с именем (см. `context.v`), поэтому
// разыменовывать `.name` не нужно.
fn transit_ctx_action_name(ctx &Context) string {
	if a := ctx.action {
		return as_string(a)
	}
	return ''
}

// transit_field — значение поля payload с проверкой наличия.
fn transit_field(payload map[string]Dyn, key string) Dyn {
	return payload[key] or { Dyn(0) }
}

// transit_field_map — поле payload как карта (JS `payload.x || {}`).
fn transit_field_map(payload map[string]Dyn, key string) map[string]Dyn {
	return as_map(transit_field(payload, key))
}

// transit_tracing — JS `!!payload.tracing`.
fn transit_tracing(value Dyn) ?Dyn {
	if as_bool(value) {
		return Dyn(true)
	}
	return none
}

// transit_chunk_from_params — чанк из `params`/`data`
// (JS `params.type === "Buffer" ? Buffer.from(params.data) : params`).
fn transit_chunk_from_params(value Dyn) Dyn {
	if value is map[string]Dyn {
		if str_field(value, 'type') == 'Buffer' {
			return Dyn(transit_bytes_from_array(value['data'] or { Dyn(0) }))
		}
	}
	return value
}

// transit_bytes_from_array — `{"type":"Buffer","data":[...]}` → `[]u8`.
fn transit_bytes_from_array(value Dyn) []u8 {
	arr := as_array(value)
	mut out := []u8{cap: arr.len}
	for item in arr {
		out << u8(as_int(item))
	}
	return out
}

// transit_error_to_moleculer — `IError` → `MoleculerError`.
fn transit_error_to_moleculer(err IError) MoleculerError {
	if err is MoleculerError {
		return err
	}
	return moleculer_error(err.msg(), err.code(), '', map[string]Dyn{})
}

// create_err_from_payload_map — `_createErrFromPayload` как объект провода.
//
// Эталон (`references/moleculer/src/transit.js:489-501`) зовёт
// `regenerator.restore`, а тот для незнакомого имени класса возвращает
// обычный `Error`: у него нет ни `code`, ни `type`, ни `data`, ни
// `retryable`, поэтому на проводе остаются только ключи источника.
// Для известных классов (`MoleculerError` и родня) `recreateError` ставит
// умолчания, и они попадают в результат.
pub fn (mut t Transit) create_err_from_payload_map(error_value Dyn, payload map[string]Dyn) Dyn {
	mut r := t.error_regenerator
	// `_createErrFromPayload` — это `restore`: по имени класса выбирается
	// конструктор, который ставит УМОЛЧАНИЯ (`MoleculerError` → `code: 500`,
	// `ValidationError` → `type: 'VALIDATION_ERROR'`), затем переносятся
	// внешние поля (`retryable`, `nodeID` отправителя) и стек
	// (`references/moleculer/src/transit.js:674-676`,
	// `references/moleculer/src/errors.js:536-548`).
	sender := str_field(payload, 'sender')
	plain := transit_plain_error_full(error_value)
	restored := r.restore(plain, sender)
	src := as_map(error_value)
	mut out := map[string]Dyn{}
	out['name'] = Dyn(restored.name)
	out['message'] = Dyn(restored.message)
	// `code` есть только у известных классов: `recreateError` ставит умолчание
	// (у `MoleculerError` — 500), а `_createDefaultError` для незнакомого имени
	// строит обычный `Error`, у которого `code` — `undefined`
	// (`references/moleculer/src/errors.js:520-534`).
	if restored.error_code != 0 {
		out['code'] = Dyn(restored.error_code)
	}
	if restored.typ != '' {
		out['type'] = Dyn(restored.typ)
	}
	if restored.data.len > 0 {
		out['data'] = Dyn(restored.data)
	}
	// `retryable` появляется только если он был в исходном плоском объекте:
	// `_restoreExternalFields` копирует его как есть, а `undefined` на проводе
	// не сериализуется (`references/moleculer/src/errors.js:604-611`).
	if 'retryable' in src {
		out['retryable'] = Dyn(restored.retryable)
	}
	if restored.node_id != '' {
		out['nodeID'] = Dyn(restored.node_id)
	}
	if restored.stack != '' {
		out['stack'] = Dyn(restored.stack)
	}
	return Dyn(out)
}

// transit_plain_error_full — полный `plainError` из карты провода: в отличие от
// `transit_plain_error`, сохраняет имя класса, `retryable`, `nodeID` и стек,
// потому что `restore` восстанавливает ошибку именно по ним.
fn transit_plain_error_full(value Dyn) MoleculerError {
	if value is MoleculerError {
		return value
	}
	m := as_map(value)
	mut retryable := false
	if rv := m['retryable'] {
		retryable = rv is bool && rv
	}
	return MoleculerError{
		name:       str_field(m, 'name')
		message:    str_field(m, 'message')
		error_code: as_int(m['code'] or { Dyn(0) })
		typ:        str_field(m, 'type')
		data:       as_map(m['data'] or { Dyn(map[string]Dyn{}) })
		retryable:  retryable
		node_id:    str_field(m, 'nodeID')
		stack:      str_field(m, 'stack')
	}
}

// create_err_from_payload — восстановление ошибки из payload
// (JS `_createErrFromPayload(error, payload)`).
pub fn (mut t Transit) create_err_from_payload(error_value Dyn, payload map[string]Dyn) MoleculerError {
	plain := transit_plain_error(error_value)
	mut r := t.error_regenerator
	return r.restore(plain, str_field(payload, 'sender'))
}

// create_payload_error_field — подготовка ошибки к отправке
// (JS `_createPayloadErrorField(err, payload)`).
pub fn (mut t Transit) create_payload_error_field(err MoleculerError, payload map[string]Dyn) Dyn {
	return t.create_payload_error_field_dyn(Dyn(err), payload)
}

// create_payload_error_field_dyn — то же для ошибки, пришедшей значением
// (плоский объект из payload). Отличие существенно: у обычного `Error`
// в эталоне `code`/`type`/`data` остаются `undefined`, и в карту они
// попадать не должны (`references/moleculer/src/errors.js:559-570`).
pub fn (mut t Transit) create_payload_error_field_dyn(err Dyn, payload map[string]Dyn) Dyn {
	_ = payload
	mut r := t.error_regenerator
	return Dyn(r.extract_plain_error_map(err))
}

// transit_plain_error — карта/ошибка → `MoleculerError` (JS `plainError`).
fn transit_plain_error(value Dyn) MoleculerError {
	if value is MoleculerError {
		return value
	}
	m := as_map(value)
	if m.len == 0 {
		return moleculer_error('Unknown error', 500, 'UNKNOWN_ERROR', map[string]Dyn{})
	}
	return moleculer_error(str_field(m, 'message'), as_int(m['code'] or { Dyn(500) }),
		str_field(m, 'type'), as_map(m['data'] or { Dyn(map[string]Dyn{}) }))
}

// ── 8. Исходящие запросы и события ──────────────────────────────────────────

// request — отправка запроса и регистрация ожидания (JS `request(ctx)`).
//
// Возвращает запись ожидания: `response_handler` заполнит её поля
// `done/success/data/err`. Ошибка возвращается только при переполненной
// очереди (JS `QueueIsFullError`).
pub fn (mut t Transit) request(mut ctx Context) !&TransitPendingRequest {
	if t.opts.max_queue_size > 0 && t.pending_requests.len >= t.opts.max_queue_size {
		return IError(queue_is_full_error({
			'action': Dyn(transit_ctx_action_name(ctx))
			'nodeID': Dyn(t.node_id)
			'size':   Dyn(t.pending_requests.len)
			'limit':  Dyn(t.opts.max_queue_size)
		}))
	}
	return t.send_request(mut ctx)
}

// send_request — JS `_sendRequest(ctx, resolve, reject)`.
fn (mut t Transit) send_request(mut ctx Context) !&TransitPendingRequest {
	action := transit_ctx_action_name(ctx)
	target := ctx.node_id

	mut stream := &TransitStream(unsafe { nil })
	if id := ctx.stream {
		if existing := t.streams[as_string(id)] {
			stream = existing
		}
	}

	mut headers := ctx.headers.clone()
	if stream != unsafe { nil } && stream.object_mode {
		headers['$streamObjectMode'] = Dyn(true)
	}

	payload := map[string]Dyn{
		'id':        Dyn(ctx.id)
		'action':    Dyn(action)
		'params':    ctx.params
		'meta':      Dyn(ctx.meta.clone())
		'headers':   Dyn(headers)
		'timeout':   Dyn(ctx.options.timeout or { i64(0) })
		'level':     Dyn(ctx.level)
		'tracing':   Dyn(ctx.tracing != none)
		'parentID':  Dyn(ctx.parent_id)
		'requestID': Dyn(ctx.request_id)
		'caller':    Dyn(ctx.caller)
		'stream':    Dyn(stream != unsafe { nil })
		'seq':       Dyn(0)
	}

	node_name := if target != '' { "'${target}'" } else { 'someone' }
	t.log_debug("=> Send '${action}' request '${ctx.id}' to ${node_name} node.")

	mut req := &TransitPendingRequest{
		id:           ctx.id
		action:       action
		node_id:      target
		ctx:          ctx
		stream:       stream
		base_payload: payload.clone()
	}
	t.pending_requests[ctx.id] = req

	packet := new_packet(packet_type_request, target, Dyn(payload))
	t.publish(packet) or {
		t.errors << "Unable to send '${action}' request '${ctx.id}' to ${node_name} node."
		t.report_transit_error(err, failed_send_request_packet)
		t.remove_pending_request(ctx.id)
		req.done = true
		req.success = false
		req.has_error = true
		req.err = transit_error_to_moleculer(err)
		return req
	}
	return req
}

// transit_chunk_parts — разбивает Buffer на куски `maxChunkSize`.
// Объектные чанки и строки не дробятся: это соответствует Node.js Stream,
// где ограничение относится к бинарным Buffer-чанкам.
fn transit_chunk_parts(chunk Dyn, max_size int) []Dyn {
	if max_size <= 0 {
		return [chunk]
	}
	if chunk is []u8 {
		data := chunk
		if data.len <= max_size {
			return [chunk]
		}
		mut out := []Dyn{}
		for start := 0; start < data.len; start += max_size {
			end := if start + max_size < data.len { start + max_size } else { data.len }
			out << Dyn(data[start..end])
		}
		return out
	}
	return [chunk]
}

// request_stream_chunk — отправка чанка потока запроса
// (JS: `pass.on("data", chunk => …)`).
pub fn (mut t Transit) request_stream_chunk(req &TransitPendingRequest, chunk Dyn) ! {
	for part in transit_chunk_parts(chunk, t.opts.max_chunk_size) {
		mut r := req
		r.stream_seq++
		mut payload := r.base_payload.clone()
		payload['meta'] = Dyn(map[string]Dyn{})
		payload['seq'] = Dyn(r.stream_seq)
		payload['stream'] = Dyn(true)
		payload['params'] = part
		packet := new_packet(packet_type_request, r.node_id, Dyn(payload))
		t.publish(packet)!
	}
}

// request_stream_chunk_ref — вариант для владельца `&TransitPendingRequest`.
// В V 0.5.2 `mut &T` в публичной сигнатуре требует указателя на указатель;
// этот адаптер сохраняет изменяемость записи, но оставляет вызов обычным.
pub fn (mut t Transit) request_stream_chunk_ref(req &TransitPendingRequest, chunk Dyn) ! {
	t.request_stream_chunk(req, chunk)!
}

// request_stream_end_ref — см. `request_stream_chunk_ref`.
pub fn (mut t Transit) request_stream_end_ref(req &TransitPendingRequest) ! {
	t.request_stream_end(req)!
}

// request_stream_error_ref — см. `request_stream_chunk_ref`.
pub fn (mut t Transit) request_stream_error_ref(req &TransitPendingRequest, err MoleculerError) ! {
	t.request_stream_error(req, err)!
}

// request_stream_end — завершение потока запроса (JS: `pass.on("end", …)`).
pub fn (mut t Transit) request_stream_end(req &TransitPendingRequest) ! {
	mut r := req
	r.stream_seq++
	mut payload := r.base_payload.clone()
	payload['meta'] = Dyn(map[string]Dyn{})
	payload['seq'] = Dyn(r.stream_seq)
	payload['stream'] = Dyn(false)
	payload['params'] = Dyn(0)
	packet := new_packet(packet_type_request, r.node_id, Dyn(payload))
	t.publish(packet)!
	if r.stream != unsafe { nil } {
		r.stream.end()
	}
}

// request_stream_error — ошибка потока запроса (JS: `pass.on("error", …)`).
pub fn (mut t Transit) request_stream_error(req &TransitPendingRequest, err MoleculerError) ! {
	mut r := req
	r.stream_seq++
	mut headers := r.ctx.headers.clone()
	headers['$streamError'] = t.create_payload_error_field(err, r.base_payload)
	mut payload := r.base_payload.clone()
	payload['meta'] = Dyn(map[string]Dyn{})
	payload['headers'] = Dyn(headers)
	payload['seq'] = Dyn(r.stream_seq)
	payload['stream'] = Dyn(false)
	payload['params'] = Dyn(0)
	packet := new_packet(packet_type_request, r.node_id, Dyn(payload))
	t.publish(packet)!
	if r.stream != unsafe { nil } {
		r.stream.fail(err)
	}
}

// request_with_stream — отправка запроса сразу с готовыми чанками
// (JS: подписки `data`/`end`/`error` на потоке запроса).
pub fn (mut t Transit) request_with_stream(mut ctx Context, chunks []Dyn, stream_err ?MoleculerError) !&TransitPendingRequest {
	req := t.request(mut ctx)!
	for chunk in chunks {
		t.request_stream_chunk(req, chunk)!
	}
	if e := stream_err {
		t.request_stream_error(req, e)!
	} else {
		t.request_stream_end(req)!
	}
	return req
}

// send_event — публикация события (JS `sendEvent(ctx)`).
pub fn (mut t Transit) send_event(mut ctx Context) ! {
	event_name := ctx.event_name
	request_id := ctx.request_id
	groups := ctx.event_groups.clone()
	groups_str := groups.join(', ')
	if ctx.node_id != '' && ctx.endpoint != none {
		t.log_debug("=> Send '${event_name}' event '${request_id}' to '${ctx.node_id}' node in '${groups_str}' group(s).")
	} else {
		t.log_debug("=> Send '${event_name}' event '${request_id}' to '${groups_str}' group(s).")
	}

	payload := map[string]Dyn{
		'id':        Dyn(ctx.id)
		'event':     Dyn(event_name)
		'data':      ctx.params
		'groups':    Dyn(groups)
		'broadcast': Dyn(ctx.event_type == 'broadcast')
		'meta':      Dyn(ctx.meta.clone())
		'headers':   Dyn(ctx.headers.clone())
		'level':     Dyn(ctx.level)
		'tracing':   Dyn(ctx.tracing != none)
		'parentID':  Dyn(ctx.parent_id)
		'requestID': Dyn(request_id)
		'caller':    Dyn(ctx.caller)
		'needAck':   Dyn(ctx.need_ack)
	}
	target := if ctx.node_id != '' && ctx.endpoint != none { ctx.node_id } else { '' }
	packet := new_packet(packet_type_event, target, Dyn(payload))
	t.publish(packet) or {
		t.errors << "Unable to send '${event_name}' event '${request_id}' to groups."
		t.report_transit_error(err, failed_send_event_packet)
		return err
	}
}

// ── 9. Очистка ожидающих запросов ───────────────────────────────────────────

// remove_pending_request — удалить запрос из всех таблиц
// (JS `removePendingRequest(id)`).
pub fn (mut t Transit) remove_pending_request(id string) {
	t.pending_req_streams.delete(id)
	t.pending_res_streams.delete(id)
	t.pending_requests.delete(id)
	t.streams.delete(id)
}

// remove_pending_request_by_node_id — отклонить запросы к узлу
// (JS `removePendingRequestByNodeID(nodeID)`).
pub fn (mut t Transit) remove_pending_request_by_node_id(node_id string) {
	t.log_debug("Remove pending requests of '${node_id}' node.")
	mut stream_ids := []string{}
	for id, ps in t.pending_req_streams {
		if ps.sender == node_id {
			stream_ids << id
		}
	}
	for id in stream_ids {
		t.delete_pending_req_stream(id, node_id)
	}

	mut request_ids := []string{}
	for id, req in t.pending_requests {
		if req.node_id == node_id {
			request_ids << id
		}
	}
	for id in request_ids {
		if found := t.pending_requests[id] {
			mut req := found
			t.pending_requests.delete(id)
			req.done = true
			req.success = false
			req.has_error = true
			req.err = request_rejected_error({
				'action': Dyn(req.action)
				'nodeID': Dyn(req.node_id)
			})
			t.delete_pending_req_stream(id, node_id)
			t.delete_pending_res_stream(id, node_id)
		}
	}
}

// delete_pending_req_stream — JS `_deletePendingReqStream(id, origin)`.
pub fn (mut t Transit) delete_pending_req_stream(id string, origin string) {
	if ps := t.pending_req_streams[id] {
		t.pending_req_streams.delete(id)
		t.destroy_stream_if_possible(ps.stream, 'Stream closed by ${origin}')
	}
	t.streams.delete(id)
}

// delete_pending_res_stream — JS `_deletePendingResStream(id, origin)`.
pub fn (mut t Transit) delete_pending_res_stream(id string, origin string) {
	if ps := t.pending_res_streams[id] {
		t.pending_res_streams.delete(id)
		t.destroy_stream_if_possible(ps.stream, 'Stream closed by ${origin}')
	}
	t.streams.delete(id)
}

// destroy_stream_if_possible — JS `_destroyStreamIfPossible(stream, msg)`.
pub fn (mut t Transit) destroy_stream_if_possible(stream &TransitStream, message string) {
	if stream == unsafe { nil } || stream.is_destroyed() {
		return
	}
	mut s := stream
	s.destroy(message)
}

// ── 11. Ответы ──────────────────────────────────────────────────────────────

// send_response — публикация ответа (JS `sendResponse(...)`).
pub fn (mut t Transit) send_response(node_id string, id string, meta map[string]Dyn, headers map[string]Dyn, data Dyn, err ?MoleculerError) ! {
	mut payload := map[string]Dyn{
		'id':      Dyn(id)
		'meta':    Dyn(meta.clone())
		'headers': Dyn(headers.clone())
		'success': Dyn(err == none)
		'data':    data
	}
	if e := err {
		payload['error'] = t.create_payload_error_field(e, payload)
	}
	packet := new_packet(packet_type_response, node_id, Dyn(payload))
	t.publish(packet) or {
		t.errors << "Unable to send '${id}' response to '${node_id}' node."
		t.report_transit_error(err, failed_send_response_packet)
		return
	}
}

// send_response_stream — публикация ответа-потока готовыми чанками
// (JS: ветка `data` — поток в `sendResponse`).
pub fn (mut t Transit) send_response_stream(node_id string, id string, meta map[string]Dyn, headers map[string]Dyn, chunks []Dyn, stream_err ?MoleculerError) ! {
	mut h := headers.clone()
	mut payload := map[string]Dyn{
		'id':      Dyn(id)
		'meta':    Dyn(meta.clone())
		'headers': Dyn(h)
		'success': Dyn(stream_err == none)
		'data':    Dyn(0)
		'stream':  Dyn(true)
		'seq':     Dyn(0)
	}
	packet := new_packet(packet_type_response, node_id, Dyn(payload))
	t.publish_catch(packet, "Unable to send '${id}' response to '${node_id}' node.",
		failed_send_response_packet)

	mut seq := 0
	mut wire_chunks := []Dyn{}
	for chunk in chunks {
		wire_chunks << transit_chunk_parts(chunk, t.opts.max_chunk_size)
	}
	for chunk in wire_chunks {
		seq++
		payload = map[string]Dyn{
			'id':      Dyn(id)
			'meta':    Dyn(map[string]Dyn{})
			'headers': Dyn(h.clone())
			'success': Dyn(true)
			'data':    chunk
			'stream':  Dyn(true)
			'seq':     Dyn(seq)
		}
		chunk_packet := new_packet(packet_type_response, node_id, Dyn(payload))
		t.publish_catch(chunk_packet, "Unable to send '${id}' response to '${node_id}' node.",
			failed_send_response_packet)
	}

	seq++
	mut closing := map[string]Dyn{
		'id':      Dyn(id)
		'meta':    Dyn(map[string]Dyn{})
		'headers': Dyn(h.clone())
		'success': Dyn(stream_err == none)
		'data':    Dyn(0)
		'stream':  Dyn(false)
		'seq':     Dyn(seq)
	}
	if e := stream_err {
		closing['error'] = t.create_payload_error_field(e, payload)
	}
	closing_packet := new_packet(packet_type_response, node_id, Dyn(closing))
	t.publish_catch(closing_packet, "Unable to send '${id}' response to '${node_id}' node.",
		failed_send_response_packet)
}

// ── 12. Обнаружение, ping/pong, heartbeat ───────────────────────────────────

// discover_nodes — запрос списка узлов (JS `discoverNodes()`).
pub fn (mut t Transit) discover_nodes() ! {
	packet := new_packet(packet_type_discover, '', none)
	t.publish(packet) or {
		t.log_debug('Unable to send DISCOVER packet.')
		t.report_transit_error(err, failed_nodes_discovery)
		return err
	}
}

// discover_node — запрос конкретного узла (JS `discoverNode(nodeID)`).
pub fn (mut t Transit) discover_node(node_id string) ! {
	packet := new_packet(packet_type_discover, node_id, none)
	t.publish(packet) or {
		t.log_debug("Unable to send DISCOVER packet to '${node_id}' node.")
		t.report_transit_error(err, failed_node_discovery)
		return err
	}
}

// send_node_info — рассылка INFO (JS `sendNodeInfo(info, nodeID)`).
pub fn (mut t Transit) send_node_info(info map[string]Dyn, node_id string) ! {
	if !t.connected || !t.is_ready {
		return
	}
	payload := map[string]Dyn{
		'services':   info['services'] or { Dyn([]Dyn{}) }
		'ipList':     info['ipList'] or { Dyn([]Dyn{}) }
		'hostname':   info['hostname'] or { Dyn('') }
		'client':     info['client'] or { Dyn(map[string]Dyn{}) }
		'config':     info['config'] or { Dyn(map[string]Dyn{}) }
		'instanceID': Dyn(t.instance_id)
		'metadata':   info['metadata'] or { Dyn(map[string]Dyn{}) }
		'seq':        info['seq'] or { Dyn(0) }
	}
	packet := new_packet(packet_type_info, node_id, Dyn(payload))
	t.publish(packet) or {
		t.log_debug("Unable to send INFO packet to '${node_id}' node.")
		t.report_transit_error(err, failed_send_info_packet)
		return err
	}
}

// send_ping — ping узлу (JS `sendPing(nodeID, id)`).
pub fn (mut t Transit) send_ping(node_id string, id string) ! {
	ping_id := if id != '' { id } else { t.broker.generate_uid() }
	payload := map[string]Dyn{
		'time': Dyn(t.now_ms())
		'id':   Dyn(ping_id)
	}
	packet := new_packet(packet_type_ping, node_id, Dyn(payload))
	t.publish(packet) or {
		t.log_debug("Unable to send PING packet to '${node_id}' node.")
		t.report_transit_error(err, failed_send_ping_packet)
		return err
	}
}

// send_pong — ответ на ping (JS `sendPong(payload)`).
pub fn (mut t Transit) send_pong(payload map[string]Dyn) ! {
	sender := str_field(payload, 'sender')
	pong := map[string]Dyn{
		'time':    transit_field(payload, 'time')
		'id':      transit_field(payload, 'id')
		'arrived': Dyn(t.now_ms())
	}
	packet := new_packet(packet_type_pong, sender, Dyn(pong))
	t.publish(packet) or {
		t.log_debug("Unable to send PONG packet to '${sender}' node.")
		t.report_transit_error(err, failed_send_pong_packet)
		return err
	}
}

// process_pong — обработка pong (JS `processPong(payload)`).
pub fn (mut t Transit) process_pong(payload map[string]Dyn) {
	now := t.now_ms()
	elapsed_time := now - as_int(transit_field(payload, 'time'))
	time_diff := now - as_int(transit_field(payload, 'arrived')) - elapsed_time / 2
	sender := str_field(payload, 'sender')
	t.broadcast_local('$node.pong', {
		'nodeID':      Dyn(sender)
		'elapsedTime': Dyn(elapsed_time)
		'timeDiff':    Dyn(time_diff)
		'id':          transit_field(payload, 'id')
	})
	t.metric_set(moleculer_transit_pong_time, {
		'targetNodeID': Dyn(sender)
	}, f64(elapsed_time))
	t.metric_set(moleculer_transit_pong_systime_diff, {
		'nodeID': Dyn(sender)
	}, f64(time_diff))
}

// send_heartbeat — рассылка heartbeat (JS `sendHeartbeat(localNode)`).
pub fn (mut t Transit) send_heartbeat(local_node &Node) ! {
	payload := map[string]Dyn{
		'cpu': Dyn(local_node.cpu)
	}
	packet := new_packet(packet_type_heartbeat, '', Dyn(payload))
	t.publish(packet) or {
		t.log_debug('Unable to send HEARTBEAT packet.')
		t.report_transit_error(err, failed_send_heartbeat_packet)
		return err
	}
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &TransitLocalEvent) str() string {
	return 'TransitLocalEvent'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &TransitStream) str() string {
	return 'TransitStream'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &TransitPendingRequest) str() string {
	return 'TransitPendingRequest'
}
