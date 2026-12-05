module volfram

import net.urllib

// Порт `references/moleculer/src/transporters/amqp10.js` (MoleculerJS).
//
// AMQP 1.0 транспорт (Azure Service Bus, ActiveMQ Artemis, Qpid). В оригинале
// соединение держит пакет `rhea-promise`; в V его нет, поэтому портирован
// публичный контракт транспорта:
// - разбор опций (`url`, `prefetch`, `eventTimeToLive`, `heartbeatTimeToLive`,
//   `connectionOptions`, `queueOptions`, `topicOptions`, `messageOptions`,
//   `topicPrefix`);
// - разбор URL в параметры соединения (`host`, `hostname`, `username`,
//   `password`, `port` по умолчанию 5672, `container_id` = id узла);
// - адреса получателей и топиков (`topic://`-префикс для broadcast);
// - `_getMessageOptions` (ttl для EVENT/HEARTBEAT) и `_getQueueOptions`.
//
// Отличия от оригинала:
// - `connect`/`subscribe`/`send` возвращают `NOT_IMPLEMENTED`
//   «AMQP 1.0 driver is not connected» (в JS работают через `rhea-promise`).
//   Имитации API `rhea`/`rhea-promise` нет.
// - `publish()` базового класса сериализует пакет и упирается в тот же
//   драйвер; отдельный `publish` с адресацией очередей (как в JS) не
//   переносится — для него нужен настоящий sender AMQP 1.0.
// - `receivers` в JS — массив живых приёмников; здесь приёмники не создаются,
//   поэтому состояние не хранится. `disconnect()` очищает соединение.
// - `_getQueueOptions` в JS — TODO (возвращает `opts.queueOptions` как есть);
//   поведение сохранено, но копией карты, чтобы вызывающий не менял опции.
// - Пустой `url` в опциях заменяется значением по умолчанию (в JS
//   `_.defaultsDeep` не трогает пустую строку).

//
// TODO(port):
// - подключение через `rhea-promise`: `Connection`/`Container`/`Receiver`,
//   `credit_window`, `addCredit(prefetch)`, `autoaccept`.
// - `publish`: sender на `packet.target ? topic : topicPrefix + topic`
//   и адресация balanced-очередей (`MOL.REQB.*`, `MOL.EVENTB.*`).
// - `disconnect`: `close()` всех receivers, затем connection.
// - `_getQueueOptions`: в JS TODO (auto-delete не реализован).

// Amqp10ConnectionOptions — параметры соединения (JS: `connectionOptions`).
pub struct Amqp10ConnectionOptions {
pub mut:
	host         string
	hostname     string
	username     string
	password     string
	port         int = 5672
	container_id string
}

// Amqp10TransporterOptions — нормализованные опции (JS: `this.opts`).
pub struct Amqp10TransporterOptions {
pub mut:
	url                    string = 'amqp10://guest:guest@localhost:5672'
	prefetch               int    = 1
	event_time_to_live     int    = -1
	heartbeat_time_to_live int    = -1
	connection_options     map[string]Dyn
	queue_options          map[string]Dyn
	topic_options          map[string]Dyn
	message_options        map[string]Dyn
	topic_prefix           string = 'topic://'
}

// amqp10_default_url — значение по умолчанию из JS.
pub const amqp10_default_url = 'amqp10://guest:guest@localhost:5672'

// amqp10_options_from_map — разобрать опции-карту.
fn amqp10_options_from_map(m map[string]Dyn) Amqp10TransporterOptions {
	mut o := Amqp10TransporterOptions{
		connection_options: map[string]Dyn{}
		queue_options:      map[string]Dyn{}
		topic_options:      map[string]Dyn{}
		message_options:    map[string]Dyn{}
	}
	if v := m['url'] {
		s := as_string(v)
		if s != '' {
			o.url = s
		}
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
	if v := m['topicPrefix'] {
		o.topic_prefix = as_string(v)
	}
	o.connection_options = as_map(m['connectionOptions'] or { Dyn(map[string]Dyn{}) })
	o.queue_options = as_map(m['queueOptions'] or { Dyn(map[string]Dyn{}) })
	o.topic_options = as_map(m['topicOptions'] or { Dyn(map[string]Dyn{}) })
	o.message_options = as_map(m['messageOptions'] or { Dyn(map[string]Dyn{}) })
	return o
}

// amqp10_parse_options — JS: строковые opts — это `url`.
fn amqp10_parse_options(opts ?Dyn) Amqp10TransporterOptions {
	mut o := Amqp10TransporterOptions{
		connection_options: map[string]Dyn{}
		queue_options:      map[string]Dyn{}
		topic_options:      map[string]Dyn{}
		message_options:    map[string]Dyn{}
	}
	if x := opts {
		if x is string {
			if x != '' {
				o.url = x
			}
		} else if x is map[string]Dyn {
			o = amqp10_options_from_map(x)
		}
	}
	return o
}

// amqp10_driver_not_connected — честная ошибка отсутствующего драйвера
// (JS: `broker.fatal("The 'rhea-promise' package is missing...")`).
pub fn amqp10_driver_not_connected(method string) MoleculerError {
	return moleculer_error('AMQP 1.0 driver is not connected: the "rhea-promise" package is unavailable in V (method: ${method})',
		500, 'NOT_IMPLEMENTED', map[string]Dyn{
		'method': Dyn(method)
	})
}

// parse_amqp10_connection_options — JS `parseUrl(this.opts.url)`.
//
// `port` по умолчанию 5672; пароль/логин декодируются urllib (как `url.parse`).
pub fn parse_amqp10_connection_options(raw_url string) Amqp10ConnectionOptions {
	mut o := Amqp10ConnectionOptions{}
	u := urllib.parse(raw_url) or { return o }
	// Node `url.parse`: `host` включает порт, `hostname` — нет.
	o.host = u.host
	o.hostname = u.hostname()
	if ui := u.user {
		o.username = ui.username
		o.password = ui.password
	}
	port := u.port()
	if port != '' {
		o.port = port.int()
	}
	return o
}

// Amqp10Driver — реализация абстрактных методов транспорта.
struct Amqp10Driver {
mut:
	t &TransporterAMQP10
}

fn (mut d Amqp10Driver) connect(error_handler ?TransporterErrorHandler) ! {
	_ = error_handler
	return IError(amqp10_driver_not_connected('connect'))
}

fn (mut d Amqp10Driver) disconnect() ! {
	d.t.connected = false
}

fn (mut d Amqp10Driver) subscribe(cmd string, node_id string) ! {
	_ = cmd
	_ = node_id
	return IError(amqp10_driver_not_connected('subscribe'))
}

fn (mut d Amqp10Driver) subscribe_balanced_request(action string) ! {
	_ = action
	return IError(amqp10_driver_not_connected('subscribe_balanced_request'))
}

fn (mut d Amqp10Driver) subscribe_balanced_event(event string, group string) ! {
	_ = event
	_ = group
	return IError(amqp10_driver_not_connected('subscribe_balanced_event'))
}

fn (mut d Amqp10Driver) send(topic string, data []u8, meta Dyn) ! {
	_ = topic
	_ = data
	_ = meta
	return IError(amqp10_driver_not_connected('send'))
}

fn (mut d Amqp10Driver) publish(packet Packet) ! {
	d.t.publish(packet)!
}

// TransporterAMQP10 — AMQP 1.0 транспорт (порт `class Amqp10Transporter`).
@[heap]
pub struct TransporterAMQP10 {
	TransporterBase
pub mut:
	// options — нормализованные опции (JS: `this.opts`).
	options Amqp10TransporterOptions
}

// new_transporter_amqp10 — конструктор (JS: `new Amqp10Transporter(opts)`).
pub fn new_transporter_amqp10(opts ?Dyn) &TransporterAMQP10 {
	mut t := &TransporterAMQP10{
		TransporterBase: *new_transporter_base(opts)
		options:         amqp10_parse_options(opts)
	}
	t.has_built_in_balancer = true
	t.TransporterBase.driver = &Amqp10Driver{
		t: t
	}
	return t
}

// connection_options — параметры соединения из URL + пользовательские
// переопределения (JS: `{ host, hostname, username, password, port, container_id,
// ...this.opts.connectionOptions }`).
pub fn (t &TransporterAMQP10) connection_options() Amqp10ConnectionOptions {
	mut o := parse_amqp10_connection_options(t.options.url)
	o.container_id = t.node_id
	if v := t.options.connection_options['host'] {
		o.host = as_string(v)
	}
	if v := t.options.connection_options['hostname'] {
		o.hostname = as_string(v)
	}
	if v := t.options.connection_options['username'] {
		o.username = as_string(v)
	}
	if v := t.options.connection_options['password'] {
		o.password = as_string(v)
	}
	if v := t.options.connection_options['port'] {
		o.port = as_int(v)
	}
	if v := t.options.connection_options['container_id'] {
		o.container_id = as_string(v)
	}
	return o
}

// get_queue_options — JS `_getQueueOptions(packetType)`: в оригинале TODO,
// возвращает `opts.queueOptions`. Возвращается копия карты.
pub fn (t &TransporterAMQP10) get_queue_options(packet_type string) map[string]Dyn {
	_ = packet_type
	mut out := map[string]Dyn{}
	for k, v in t.options.queue_options {
		out[k] = v
	}
	return out
}

// get_message_options — JS `_getMessageOptions(packetType)`: ttl для
// EVENT/EVENTLB и HEARTBEAT, затем `messageOptions` поверх.
pub fn (t &TransporterAMQP10) get_message_options(packet_type string) map[string]Dyn {
	mut message_options := map[string]Dyn{}
	if packet_type == packet_type_event || packet_type == 'EVENTLB' {
		// JS: `if (this.opts.eventTimeToLive)` — 0 и null отключают ttl.
		if t.options.event_time_to_live > 0 {
			message_options['ttl'] = Dyn(t.options.event_time_to_live)
		}
	} else if packet_type == packet_type_heartbeat {
		if t.options.heartbeat_time_to_live > 0 {
			message_options['ttl'] = Dyn(t.options.heartbeat_time_to_live)
		}
	}
	for k, v in t.options.message_options {
		message_options[k] = v
	}
	return message_options
}

// topic_address — адрес назначения (JS: `packet.target ? topic : topicPrefix + topic`).
pub fn (t &TransporterAMQP10) topic_address(target string, topic string) string {
	if target != '' {
		return topic
	}
	return '${t.options.topic_prefix}${topic}'
}

// receiver_address — адрес приёмника: адресный узел получает точную тему,
// broadcast — с префиксом `topic://` (JS: `nodeID ? topic : topicName`).
pub fn (t &TransporterAMQP10) receiver_address(cmd string, node_id string) string {
	topic := t.get_topic_name(cmd, node_id)
	if node_id != '' {
		return topic
	}
	return '${t.options.topic_prefix}${topic}'
}

// balanced_request_queue — JS: `${prefix}.REQB.${action}`.
pub fn (t &TransporterAMQP10) balanced_request_queue(action string) string {
	return '${t.prefix}.REQB.${action}'
}

// balanced_event_queue — JS: `${prefix}.EVENTB.${group}.${event}`.
pub fn (t &TransporterAMQP10) balanced_event_queue(group string, event string) string {
	return '${t.prefix}.EVENTB.${group}.${event}'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &Amqp10TransporterOptions) str() string {
	return 'Amqp10TransporterOptions'
}
