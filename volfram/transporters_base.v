module volfram

// Порт `references/moleculer/src/transporters/base.js` (MoleculerJS).
//
// Базовый класс транспорта: общая логика публикации/приёма пакетов, базовая
// балансировка и точки подключения к транспорту-наследнику (TCP, NATS, ...).
//
// Отличия от оригинала:
// - Нет наследования: `TransporterBase` — структура, а абстрактные методы
//   (`connect/disconnect/subscribe/subscribeBalancedRequest/subscribeBalancedEvent/
//   send`) вынесены в интерфейс `TransporterDriver`. Конкретный транспорт
//   встраивает `TransporterBase` и присваивает `driver = &self`; все вызовы
//   идут через `driver`, а не через виртуальные методы.
// - `transit`/`broker` хранятся как `Dyn` (Transit и ServiceBroker ещё не
//   портированы). При инициализации `transit` распознаётся по интерфейсу
//   `TransporterTransit` (broker + nodeID), чтобы заполнить `broker`/`node_id`.
// - Логгер заменён буферами `infos/warnings/debugs`: сообщения складываются
//   в строки, как в `volfram/registry_discoverers_base.v`. Это позволяет
//   тестировать логику без порта логгеров.
// - `serialize/deserialize` делегируются хукам `TransporterHooks` (fn-поля),
//   потому что `broker.serializer` ещё не портирован; по умолчанию — ошибка
//   `NOT_IMPLEMENTED`, как у остальных базовых классов пакета.
// - `getLocalNodeInfo()` заменён хуком `get_local_node_info` (возвращает
//   `map[string]Dyn`), `broker.PROTOCOL_VERSION` — константой
//   `protocol_version` из `volfram/constants.v`.
// - Promise-цепочки заменены последовательными `!`-вызовами; методы
//   `unsubscribeFromBalancedCommands` и `makeBalancedSubscriptions` в V
//   возвращают `!`, а не Promise.
// - `makeSubscriptions` принимает `[]TransporterTopic` вместо массива объектов
//   `{ cmd, nodeID }` (порядок сохранён).
// - Список сервисов и ключи `actions`/`events` в V неупорядочены, поэтому
//   ключи сортируются — результат детерминирован (порядок подписок в JS
//   зависел от порядка вставки и на семантику не влияет).
// - В `prepublish` группы копируются в новый payload (в JS — `cloneDeep`),
//   чтобы не мутировать исходный пакет.
// - `onConnected` вызывает `after_connect` синхронно через `!`.

// TransporterMessageHandler — обработчик входящих пакетов
// (JS: `messageHandler(cmd, packet)` в `init`).
pub interface TransporterMessageHandler {
	handle(cmd string, packet Packet) !
}

// TransporterAfterConnect — колбэк после установки соединения
// (JS: `afterConnect(wasReconnect)` в `init`).
pub interface TransporterAfterConnect {
	after_connect(was_reconnect bool) !
}

// TransporterErrorHandler — обработчик ошибок транспорта
// (JS: необязательный `errorHandler` в `connect`).
pub interface TransporterErrorHandler {
	handle_error(err IError)
}

// TransporterDriver — абстрактные методы транспорта-наследника
// (в JS это методы базового класса, бросающие "Not implemented!").
pub interface TransporterDriver {
	connect(error_handler ?TransporterErrorHandler) !
	disconnect() !
	subscribe(cmd string, node_id string) !
	subscribe_balanced_request(action string) !
	subscribe_balanced_event(event string, group string) !
	send(topic string, data []u8, meta Dyn) !
}

// TransporterTransit — минимальный контракт Transit, нужный базе при `init`.
pub interface TransporterTransit {
	ref_broker() Dyn
	ref_node_id() string
}

// TransporterTopic — тема подписки (JS: `{ cmd, nodeID }`).
pub struct TransporterTopic {
pub:
	cmd     string
	node_id string
}

// TransporterHooks — точки подключения к ещё не портированным частям фреймворка.
//
// `?fn`-поля, а не интерфейс: хуков немного, и они не обязательны. Вызов
// проверяется через `if f := t.hooks.x`.
pub struct TransporterHooks {
pub mut:
	// namespace — JS `broker.namespace` ('' или null → без суффикса префикса).
	namespace ?fn () string
	// protocol_version — JS `broker.PROTOCOL_VERSION`; по умолчанию константа.
	protocol_version ?fn () string
	// serialize — JS `broker.serializer.serialize(payload, type)`.
	serialize ?fn (payload map[string]Dyn, typ string) ![]u8
	// deserialize — JS `broker.serializer.deserialize(buf, type)`.
	deserialize ?fn (buf []u8, typ string) !map[string]Dyn
	// get_local_node_info — JS `broker.getLocalNodeInfo()`.
	get_local_node_info ?fn () map[string]Dyn
}

// NoopMessageHandler — обработчик по умолчанию (ничего не делает).
pub struct NoopMessageHandler {}

pub fn (h NoopMessageHandler) handle(cmd string, packet Packet) ! {
	_ = cmd
	_ = packet
}

// NoopAfterConnect — afterConnect по умолчанию (ничего не делает).
pub struct NoopAfterConnect {}

pub fn (h NoopAfterConnect) after_connect(was_reconnect bool) ! {
	_ = was_reconnect
}

// NoopTransporterDriver — драйвер по умолчанию: любой вызов — NOT_IMPLEMENTED.
pub struct NoopTransporterDriver {}

pub fn (d NoopTransporterDriver) connect(error_handler ?TransporterErrorHandler) ! {
	_ = error_handler
	return IError(transporter_not_implemented('connect'))
}

pub fn (d NoopTransporterDriver) disconnect() ! {
	return IError(transporter_not_implemented('disconnect'))
}

pub fn (d NoopTransporterDriver) subscribe(cmd string, node_id string) ! {
	_ = cmd
	_ = node_id
	return IError(transporter_not_implemented('subscribe'))
}

pub fn (d NoopTransporterDriver) subscribe_balanced_request(action string) ! {
	_ = action
	return IError(transporter_not_implemented('subscribeBalancedRequest'))
}

pub fn (d NoopTransporterDriver) subscribe_balanced_event(event string, group string) ! {
	_ = event
	_ = group
	return IError(transporter_not_implemented('subscribeBalancedEvent'))
}

pub fn (d NoopTransporterDriver) send(topic string, data []u8, meta Dyn) ! {
	_ = topic
	_ = data
	_ = meta
	return IError(transporter_not_implemented('send'))
}

// transporter_not_implemented — ошибка "Not implemented!" как в остальных
// базовых классах порта.
pub fn transporter_not_implemented(method string) MoleculerError {
	return moleculer_error("Not implemented method '${method}'!", 500, 'NOT_IMPLEMENTED',
		map[string]Dyn{})
}

// transporter_error_event — JS: `"$transporter.error"`. Имя события, которое
// транспорт шлёт в брокер при ошибке клиента (NATS/Redis/MQTT).
pub const transporter_error_event = '\$transporter.error'

// TransporterBase — общая часть всех транспортов.
@[heap]
pub struct TransporterBase {
pub mut:
	opts                  Dyn // JS: произвольный объект опций
	connected             bool
	has_built_in_balancer bool // JS: hasBuiltInBalancer
	transit               Dyn
	broker                Dyn
	node_id               string // JS: nodeID
	logger                Dyn
	prefix                string
	// topic_separator — разделитель частей топика. В JS у MQTT это опция
	// `topicSeparator` (по умолчанию '.'); остальные транспорты строят
	// топики тем же способом, поэтому поле общее.
	topic_separator       string = '.'
	message_handler       TransporterMessageHandler
	after_connect         TransporterAfterConnect
	driver                TransporterDriver
	hooks                 TransporterHooks
	// Журналы вместо логгера (см. шапку файла).
	infos    []string
	warnings []string
	debugs   []string
}

// new_transporter_base — конструктор (JS: `new BaseTransporter(opts)`).
pub fn new_transporter_base(opts ?Dyn) &TransporterBase {
	mut t := &TransporterBase{
		opts:            Dyn(map[string]Dyn{})
		message_handler: NoopMessageHandler{}
		after_connect:   NoopAfterConnect{}
		driver:          NoopTransporterDriver{}
	}
	if o := opts {
		t.opts = o
	}
	return t
}

// init — инициализация связью Transit (JS: `init(transit, ...)`).
//
// Как и в JS, всё выполняется только при наличии `transit`. Обработчик и
// колбэк задаются отдельно (`set_message_handler`/`set_after_connect`) или
// сразу через `init_with`: в V нельзя передать указатель в необязательный
// параметр-интерфейс.
pub fn (mut t TransporterBase) init(transit Dyn) {
	t.transit = transit
	if transit is TransporterTransit {
		t.broker = transit.ref_broker()
		t.node_id = transit.ref_node_id()
		t.prefix = 'MOL'
		ns := t.namespace()
		if ns != '' {
			t.prefix = '${t.prefix}-${ns}'
		}
	}
}

// init_with — `init` + установка обработчика и колбэка после соединения
// (JS: `init(transit, messageHandler, afterConnect)`).
pub fn (mut t TransporterBase) init_with(transit Dyn, message_handler TransporterMessageHandler, after_connect TransporterAfterConnect) {
	t.init(transit)
	t.message_handler = message_handler
	t.after_connect = after_connect
}

// set_message_handler — задать обработчик входящих пакетов.
pub fn (mut t TransporterBase) set_message_handler(handler TransporterMessageHandler) {
	t.message_handler = handler
}

// set_after_connect — задать колбэк после установки соединения.
pub fn (mut t TransporterBase) set_after_connect(after_connect TransporterAfterConnect) {
	t.after_connect = after_connect
}

// namespace — namespace брокера (JS: `this.broker.namespace`).
pub fn (t &TransporterBase) namespace() string {
	if f := t.hooks.namespace {
		return f()
	}
	return ''
}

// get_protocol_version — версия протокола брокера (JS: `broker.PROTOCOL_VERSION`).
pub fn (t &TransporterBase) get_protocol_version() string {
	if f := t.hooks.protocol_version {
		return f()
	}
	return protocol_version
}

// opts_map — опции как карта (удобно наследникам).
pub fn (t &TransporterBase) opts_map() map[string]Dyn {
	return as_map(t.opts)
}

// log_info / log_warn / log_debug — накопление журнала вместо логгера.
pub fn (mut t TransporterBase) log_info(msg string) {
	t.infos << msg
}

pub fn (mut t TransporterBase) log_warn(msg string) {
	t.warnings << msg
}

pub fn (mut t TransporterBase) log_debug(msg string) {
	t.debugs << msg
}

// connect — подключение транспорта (JS: абстрактный `connect(errorHandler)`).
pub fn (mut t TransporterBase) connect(error_handler ?TransporterErrorHandler) ! {
	t.driver.connect(error_handler)!
}

// disconnect — отключение транспорта.
pub fn (mut t TransporterBase) disconnect() ! {
	t.driver.disconnect()!
}

// subscribe — подписка на тему (JS: `subscribe(cmd, nodeID)`).
pub fn (mut t TransporterBase) subscribe(cmd string, node_id string) ! {
	t.driver.subscribe(cmd, node_id)!
}

// subscribe_balanced_request — подписка на балансируемый action.
pub fn (mut t TransporterBase) subscribe_balanced_request(action string) ! {
	t.driver.subscribe_balanced_request(action)!
}

// subscribe_balanced_event — подписка на балансируемое событие.
pub fn (mut t TransporterBase) subscribe_balanced_event(event string, group string) ! {
	t.driver.subscribe_balanced_event(event, group)!
}

// send — отправка сырых данных (JS: абстрактный `send(topic, data, meta)`).
pub fn (mut t TransporterBase) send(topic string, data []u8, meta Dyn) ! {
	t.driver.send(topic, data, meta)!
}

// on_connected — соединение установлено (JS: `onConnected(wasReconnect)`).
pub fn (mut t TransporterBase) on_connected(was_reconnect bool) ! {
	t.connected = true
	t.after_connect.after_connect(was_reconnect)!
}

// make_subscriptions — подписаться на список тем (JS: `makeSubscriptions(topics)`).
pub fn (mut t TransporterBase) make_subscriptions(topics []TransporterTopic) ! {
	for topic in topics {
		t.subscribe(topic.cmd, topic.node_id)!
	}
}

// incoming_message — разобрать и передать входящий пакет обработчику
// (JS: `incomingMessage(cmd, msg)`).
pub fn (mut t TransporterBase) incoming_message(cmd string, msg []u8) ! {
	if msg.len == 0 {
		return
	}
	packet := t.deserialize(cmd, msg) or {
		t.log_warn('Invalid incoming packet. Type: ${cmd}')
		t.log_debug('Content: ${msg.bytestr()}')
		return
	}
	t.message_handler.handle(cmd, packet) or {
		t.log_warn('Invalid incoming packet. Type: ${cmd}')
		t.log_debug('Content: ${msg.bytestr()}')
	}
}

// receive — алиас `incomingMessage` (JS: `receive(cmd, data)`).
pub fn (mut t TransporterBase) receive(cmd string, data []u8) ! {
	t.incoming_message(cmd, data)!
}

// unsubscribe_from_balanced_commands — в JS просто `Promise.resolve()`.
pub fn (mut t TransporterBase) unsubscribe_from_balanced_commands() ! {
}

// publish — опубликовать пакет по его типу и адресату (JS: `publish(packet)`).
//
// Это базовая реализация: сериализовать и отдать драйверу. Конкретный
// транспорт может переопределить её (TCP отбрасывает INFO/DISCOVER/HEARTBEAT),
// но `prepublish` базы зовёт именно базу — у V нет виртуальных вызовов, поэтому
// фильтрация непубликуемых типов продублирована в `TcpTransporter.send_packet`.
pub fn (mut t TransporterBase) publish(packet Packet) ! {
	topic := t.get_topic_name(packet.typ, packet.target)
	mut p := packet
	data := t.serialize(mut p)!
	return t.send(topic, data, Dyn(map[string]Dyn{
		'packet': Dyn(p)
	}))
}

// publish_balanced_event — пакет события в конкретную группу
// (JS: `publishBalancedEvent(packet, group)`).
pub fn (mut t TransporterBase) publish_balanced_event(packet Packet, group string) ! {
	payload := packet.payload_map()
	event := as_string(payload['event'])
	topic := '${t.prefix}${t.topic_separator}${packet_type_event}B${t.topic_separator}${group}${t.topic_separator}${event}'
	mut p := packet
	data := t.serialize(mut p)!
	return t.send(topic, data, Dyn(map[string]Dyn{
		'packet':   Dyn(p)
		'balanced': Dyn(true)
	}))
}

// publish_balanced_request — пакет запроса с балансировкой
// (JS: `publishBalancedRequest(packet)`).
pub fn (mut t TransporterBase) publish_balanced_request(packet Packet) ! {
	payload := packet.payload_map()
	action := as_string(payload['action'])
	topic := '${t.prefix}${t.topic_separator}${packet_type_request}B${t.topic_separator}${action}'
	mut p := packet
	data := t.serialize(mut p)!
	return t.send(topic, data, Dyn(map[string]Dyn{
		'packet':   Dyn(p)
		'balanced': Dyn(true)
	}))
}

// get_topic_name — имя темы для пакета (JS: `getTopicName(cmd, nodeID)`).
pub fn (t &TransporterBase) get_topic_name(cmd string, node_id string) string {
	mut topic_name := '${t.prefix}${t.topic_separator}${cmd}'
	if node_id != '' {
		topic_name += '${t.topic_separator}${node_id}'
	}
	return topic_name
}

// make_balanced_subscriptions — подписки для встроенного балансировщика
// (JS: `makeBalancedSubscriptions()`).
pub fn (mut t TransporterBase) make_balanced_subscriptions() ! {
	if !t.has_built_in_balancer {
		return
	}
	t.unsubscribe_from_balanced_commands()!
	for service in t.local_node_services() {
		service_name := as_string(service['name'])
		mut actions := as_map(service['actions']).keys()
		actions.sort()
		for action in actions {
			t.subscribe_balanced_request(action)!
		}
		events_map := as_map(service['events'])
		mut events := events_map.keys()
		events.sort()
		for event in events {
			event_obj := as_map(events_map[event])
			mut group := as_string(event_obj['group'])
			if group == '' {
				group = service_name
			}
			t.subscribe_balanced_event(event, group)!
		}
	}
}

// local_node_services — сервисы локального узла (JS: `broker.getLocalNodeInfo().services`).
fn (t &TransporterBase) local_node_services() []map[string]Dyn {
	mut out := []map[string]Dyn{}
	if f := t.hooks.get_local_node_info {
		info := f()
		services := info['services']
		if services is []map[string]Dyn {
			return services
		}
		for item in as_array(services) {
			out << as_map(item)
		}
	}
	return out
}

// prepublish — проверка состояния и выбор способа публикации
// (JS: `prepublish(packet)`).
pub fn (mut t TransporterBase) prepublish(packet Packet) ! {
	if !t.connected {
		if packet.typ == packet_type_request || packet.typ == packet_type_event
			|| packet.typ == packet_type_ping {
			return IError(transporter_broker_disconnected('Broker is disconnected!'))
		}
		return
	}

	if packet.typ == packet_type_event && packet.target == '' {
		payload := packet.payload_map()
		groups := as_string_list(payload['groups'])
		if groups.len > 0 {
			for group in groups {
				mut group_packet := packet
				mut new_payload := map[string]Dyn{}
				for k, v in payload {
					new_payload[k] = v
				}
				mut group_list := []string{}
				group_list << group
				new_payload['groups'] = Dyn(group_list)
				group_packet.payload = Dyn(new_payload)
				t.publish_balanced_event(group_packet, group)!
			}
			return
		}
	} else if packet.typ == packet_type_request && packet.target == '' {
		return t.publish_balanced_request(packet)
	}
	return t.publish(packet)
}

// serialize — сериализовать пакет (JS: `serialize(packet)`).
//
// Добавляет `ver` и `sender` в payload, как оригинал, и возвращает байты.
pub fn (mut t TransporterBase) serialize(mut packet Packet) ![]u8 {
	mut payload := map[string]Dyn{}
	for k, v in packet.payload_map() {
		payload[k] = v
	}
	payload['ver'] = Dyn(t.get_protocol_version())
	payload['sender'] = Dyn(t.node_id)
	packet.payload = Dyn(payload)
	if f := t.hooks.serialize {
		return f(payload, packet.typ)!
	}
	return IError(transporter_not_implemented('serialize'))
}

// deserialize — разобрать входящие байты в пакет (JS: `deserialize(type, buf)`).
//
// Пустой буфер в JS трактуется как `null`; в V `Packet` не бывает null,
// поэтому возвращается ошибка — вызывающий (`incoming_message`) её логирует.
pub fn (t &TransporterBase) deserialize(typ string, buf []u8) !Packet {
	if buf.len == 0 {
		return IError(moleculer_error('Cannot deserialize an empty buffer!', 500,
			'TRANSPORT_ERROR', map[string]Dyn{}))
	}
	if f := t.hooks.deserialize {
		payload := f(buf, typ)!
		return new_packet(typ, '', Dyn(payload))
	}
	return IError(transporter_not_implemented('deserialize'))
}

// transporter_broker_disconnected — JS `BrokerDisconnectedError('Broker is disconnected!')`
// из `prepublish`. Отличается текстом от `broker_disconnected_error()` в
// `volfram/errors.v` (там текст из транзита), поэтому создаётся отдельно.
fn transporter_broker_disconnected(message string) MoleculerError {
	return MoleculerError{
		name:       'BrokerDisconnectedError'
		message:    message
		error_code: 502
		typ:        'BAD_GATEWAY'
		data:       map[string]Dyn{}
		retryable:  true
	}
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &TransporterBase) str() string {
	return 'TransporterBase'
}
