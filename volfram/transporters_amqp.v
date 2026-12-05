module volfram

// Порт `references/moleculer/src/transporters/amqp.js` (MoleculerJS).
//
// AMQP 0-9-1 транспорт (RabbitMQ). В оригинале соединение держит пакет
// `amqplib`; в V этого пакета нет и внешних зависимостей проект не тянет,
// поэтому портирован весь публичный контракт транспорта:
// - разбор и нормализация опций (`url`, `prefetch`, `eventTimeToLive`,
//   `heartbeatTimeToLive`, `queueOptions`, `exchangeOptions`, `messageOptions`,
//   `consumeOptions`, `autoDeleteQueues`);
// - имена очередей (`balancedRequestQueue`, `balancedEventQueue`, broadcast);
// - вычисление `_getQueueOptions` и режима `send` (`queue` или `exchange`);
// - учёт bindings (`bindings`, `addBinding`).
//
// Отличия от оригинала:
// - `connect`/`disconnect`/`subscribe`/`send` делегируются драйверу, который
//   возвращает `NOT_IMPLEMENTED` «AMQP driver is not connected» (в JS эти
//   методы работают через `amqplib`). Никакой имитации API `amqplib` нет.
// - `disconnect()` не требует соединения и просто очищает состояние.
// - `this.opts` нормализуется в типизированную структуру `options`; исходные
//   опции доступны через `opts_map()` базового класса.
// - Очереди в JS объявляются лениво при `subscribe`; здесь `subscribe`
//   возвращает ошибку драйвера, а имена очередей доступны отдельными
//   функциями (`broadcast_queue`, `balanced_*_queue`) и покрыты тестами.
// - `_getQueueOptions` в JS пишет `expires: autoDeleteQueues` для EVENT даже
//   при `-1`; поведение сохранено.
// - Колбэки `consume`/`channel` (ack/nack, восстановление после
//   переподключения) не переносятся: для них нужен настоящий канал AMQP.

//
// TODO(port):
// - подключение через `amqplib`: connection/channel, `channel.prefetch`,
//   assertQueue/assertExchange/bindQueue, `consume` с ack/nack.
// - `_consumeCB`: подтверждение (`ack`) для REQ и balanced-очередей.
// - переподключение: выбор URL по `connectAttempt % urls.length` (см.
//   `next_url`), восстановление подписок при `connectionCount > 1`.
// - `disconnect()`: `unbindQueue`/`cancel`/`close` для всех bindings.

// AmqpBinding — запись о привязке очереди к exchange (JS: `this.bindings`).
pub struct AmqpBinding {
pub:
	queue       string
	exchange    string
	routing_key string
}

// args — аргументы `bindQueue(queue, exchange, routingKey)`.
pub fn (b AmqpBinding) args() []string {
	return [b.queue, b.exchange, b.routing_key]
}

// AmqpTransporterOptions — нормализованные опции (JS: `this.opts`).
//
// `event_time_to_live`/`heartbeat_time_to_live` = -1 означают `null`.
// `auto_delete_queues` = -1 означает `false`, остальные значения — миллисекунды.
pub struct AmqpTransporterOptions {
pub mut:
	url                    []string
	prefetch               int = 1
	event_time_to_live     int = -1
	heartbeat_time_to_live int = -1
	queue_options          map[string]Dyn
	exchange_options       map[string]Dyn
	message_options        map[string]Dyn
	consume_options        map[string]Dyn
	auto_delete_queues     int = 120000
}

// amqp_default_auto_delete_queues — JS: `2 * 60 * 1000`.
pub const amqp_default_auto_delete_queues = 2 * 60 * 1000

// amqp_parse_urls — JS: строка → `[url]`, массив → массив, `url.split(";")`
// с отбрасыванием пустых частей.
fn amqp_parse_urls(value Dyn) []string {
	mut out := []string{}
	if value is string {
		for part in value.split(';') {
			if part != '' {
				out << part
			}
		}
		return out
	}
	if value is []Dyn {
		for item in value {
			if item is string {
				out << item
			}
		}
		return out
	}
	if value is []string {
		return value.clone()
	}
	return out
}

// amqp_parse_auto_delete — JS: `true` → 120000, число → как есть, `false` → -1.
fn amqp_parse_auto_delete(value Dyn) int {
	if value is bool {
		if value {
			return amqp_default_auto_delete_queues
		}
		return -1
	}
	if value is int {
		return value
	}
	if value is f64 {
		return int(value)
	}
	if value is i64 {
		return int(value)
	}
	return amqp_default_auto_delete_queues
}

// amqp_options_from_map — разобрать опции-карту, остальные ключи игнорируются.
fn amqp_options_from_map(m map[string]Dyn) AmqpTransporterOptions {
	mut o := AmqpTransporterOptions{
		queue_options:    map[string]Dyn{}
		exchange_options: map[string]Dyn{}
		message_options:  map[string]Dyn{}
		consume_options:  map[string]Dyn{}
	}
	if v := m['url'] {
		o.url = amqp_parse_urls(v)
	}
	if v := m['prefetch'] {
		o.prefetch = as_int(v)
	}
	if v := m['eventTimeToLive'] {
		o.event_time_to_live = as_int(v)
	}
	if v := m['heartbeatTimeToLive'] {
		o.heartbeat_time_to_live = as_int(v)
	}
	if v := m['autoDeleteQueues'] {
		o.auto_delete_queues = amqp_parse_auto_delete(v)
	}
	o.queue_options = as_map(m['queueOptions'] or { Dyn(map[string]Dyn{}) })
	o.exchange_options = as_map(m['exchangeOptions'] or { Dyn(map[string]Dyn{}) })
	o.message_options = as_map(m['messageOptions'] or { Dyn(map[string]Dyn{}) })
	o.consume_options = as_map(m['consumeOptions'] or { Dyn(map[string]Dyn{}) })
	return o
}

// amqp_parse_options — JS `if (_.isString(opts)) opts = { url: [opts] }` + defaults.
fn amqp_parse_options(opts ?Dyn) AmqpTransporterOptions {
	mut o := AmqpTransporterOptions{
		queue_options:    map[string]Dyn{}
		exchange_options: map[string]Dyn{}
		message_options:  map[string]Dyn{}
		consume_options:  map[string]Dyn{}
	}
	if x := opts {
		if x is string {
			o.url = [x]
		} else if x is map[string]Dyn {
			o = amqp_options_from_map(x)
		}
	}
	if o.url.len == 0 {
		// JS: `url: !opts.url ? [""] : ...`
		o.url = ['']
	}
	return o
}

// amqp_driver_not_connected — честная ошибка отсутствующего драйвера
// (JS: `broker.fatal("The 'amqplib' package is missing...")`).
pub fn amqp_driver_not_connected(method string) MoleculerError {
	return moleculer_error('AMQP driver is not connected: the "amqplib" package is unavailable in V (method: ${method})',
		500, 'NOT_IMPLEMENTED', map[string]Dyn{
		'method': Dyn(method)
	})
}

// amqp_send_mode — JS `send`: адресный пакет или balanced → очередь, иначе
// публикация в exchange по теме.
pub fn amqp_send_mode(packet Packet, balanced bool) string {
	if packet.target != '' || balanced {
		return 'queue'
	}
	return 'exchange'
}

// AmqpDriver — реализация абстрактных методов транспорта.
struct AmqpDriver {
mut:
	t &TransporterAMQP
}

fn (mut d AmqpDriver) connect(error_handler ?TransporterErrorHandler) ! {
	_ = error_handler
	return IError(amqp_driver_not_connected('connect'))
}

fn (mut d AmqpDriver) disconnect() ! {
	d.t.connected = false
	d.t.bindings = []AmqpBinding{}
}

fn (mut d AmqpDriver) subscribe(cmd string, node_id string) ! {
	_ = cmd
	_ = node_id
	return IError(amqp_driver_not_connected('subscribe'))
}

fn (mut d AmqpDriver) subscribe_balanced_request(action string) ! {
	_ = action
	return IError(amqp_driver_not_connected('subscribe_balanced_request'))
}

fn (mut d AmqpDriver) subscribe_balanced_event(event string, group string) ! {
	_ = event
	_ = group
	return IError(amqp_driver_not_connected('subscribe_balanced_event'))
}

fn (mut d AmqpDriver) send(topic string, data []u8, meta Dyn) ! {
	m := as_map(meta)
	mut packet := new_packet('', '', none)
	if p := m['packet'] {
		if p is Packet {
			packet = p
		}
	}
	balanced := as_bool(m['balanced'] or { Dyn(false) })
	mode := amqp_send_mode(packet, balanced)
	d.t.log_debug('AMQP send ${topic} (${data.len} bytes) via ${mode}, driver is not connected')
	return IError(amqp_driver_not_connected('send'))
}

fn (mut d AmqpDriver) publish(packet Packet) ! {
	d.t.publish(packet)!
}

// TransporterAMQP — AMQP 0-9-1 транспорт (порт `class AmqpTransporter`).
@[heap]
pub struct TransporterAMQP {
	TransporterBase
pub mut:
	// options — нормализованные опции (JS: `this.opts`).
	options AmqpTransporterOptions
	// bindings — привязки очередей к exchange (JS: `this.bindings`).
	bindings []AmqpBinding
}

// new_transporter_amqp — конструктор (JS: `new AmqpTransporter(opts)`).
//
// `hasBuiltInBalancer = true`, `connected = false`, `bindings = []`.
pub fn new_transporter_amqp(opts ?Dyn) &TransporterAMQP {
	mut t := &TransporterAMQP{
		TransporterBase: *new_transporter_base(opts)
		options:         amqp_parse_options(opts)
	}
	t.has_built_in_balancer = true
	t.TransporterBase.driver = &AmqpDriver{
		t: t
	}
	return t
}

// next_url — URL для попытки подключения (JS: `urls[connectAttempt % urls.length]`).
pub fn (t &TransporterAMQP) next_url(attempt int) string {
	if t.options.url.len == 0 {
		return ''
	}
	idx := attempt % t.options.url.len
	return t.options.url[idx]
}

// get_queue_options — JS `_getQueueOptions(packetType, balancedQueue)`.
pub fn (t &TransporterAMQP) get_queue_options(packet_type string, balanced_queue bool) map[string]Dyn {
	mut packet_options := map[string]Dyn{}
	if packet_type == packet_type_request {
		// У balanced-запроса очередь общая — срок жизни не задаётся.
		if t.options.auto_delete_queues >= 0 && !balanced_queue {
			packet_options['expires'] = Dyn(t.options.auto_delete_queues)
		}
	} else if packet_type == packet_type_response {
		if t.options.auto_delete_queues >= 0 {
			packet_options['expires'] = Dyn(t.options.auto_delete_queues)
		}
	} else if packet_type == packet_type_event || packet_type == 'EVENTLB' {
		packet_options['expires'] = Dyn(t.options.auto_delete_queues)
		// JS: `if (this.opts.eventTimeToLive)` — 0 и null отключают ttl.
		if t.options.event_time_to_live > 0 {
			packet_options['messageTtl'] = Dyn(t.options.event_time_to_live)
		}
	} else if packet_type == packet_type_heartbeat {
		packet_options['autoDelete'] = Dyn(true)
		if t.options.heartbeat_time_to_live > 0 {
			packet_options['messageTtl'] = Dyn(t.options.heartbeat_time_to_live)
		}
	} else {
		// DISCOVER, DISCONNECT, UNKNOWN, INFO, PING, PONG.
		packet_options['autoDelete'] = Dyn(true)
	}
	for k, v in t.options.queue_options {
		packet_options[k] = v
	}
	return packet_options
}

// broadcast_queue — имя широковещательной очереди узла
// (JS: `${prefix}.${cmd}.${nodeID}`).
pub fn (t &TransporterAMQP) broadcast_queue(cmd string) string {
	return '${t.prefix}.${cmd}.${t.node_id}'
}

// balanced_request_queue — JS: `${prefix}.REQB.${action}`.
pub fn (t &TransporterAMQP) balanced_request_queue(action string) string {
	return '${t.prefix}.REQB.${action}'
}

// balanced_event_queue — JS: `${prefix}.EVENTB.${group}.${event}`.
pub fn (t &TransporterAMQP) balanced_event_queue(group string, event string) string {
	return '${t.prefix}.EVENTB.${group}.${event}'
}

// add_binding — JS: `this.bindings.push({ queue, exchange, routingKey })`.
pub fn (mut t TransporterAMQP) add_binding(queue string, exchange string, routing_key string) {
	t.bindings << AmqpBinding{
		queue:       queue
		exchange:    exchange
		routing_key: routing_key
	}
}

// binding_args — аргументы `bindQueue` для записи по индексу.
pub fn (t &TransporterAMQP) binding_args(index int) []string {
	if index < 0 || index >= t.bindings.len {
		return []string{}
	}
	return t.bindings[index].args()
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &AmqpTransporterOptions) str() string {
	return 'AmqpTransporterOptions'
}
