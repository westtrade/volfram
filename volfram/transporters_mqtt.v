module volfram

// Порт `src/transporters/mqtt.js` из MoleculerJS v0.15.2
//
// MQTT-транспорт: публикация пакетов в топики `<prefix><sep><cmd>[<sep><nodeID>]`,
// подписка на широковещательные топики, QoS и разделитель топиков из опций.
//
// Отличия от оригинала:
// - В V нет пакета `mqtt`, поэтому внешний клиент вынесен за шов
//   `TransporterMqttClient` (методы `connect/disconnect/subscribe/publish/
//   is_connected`). Клиент создаёт фабрика `client_factory`; если она не
//   задана, `connect()` возвращает `mqtt_package_missing()` — аналог
//   `broker.fatal("The 'mqtt' package is missing. ...")`. В тестах фабрика
//   возвращает `FakeMqttClient` с общей шиной в памяти, поэтому доставка
//   сообщений настоящая, внутри процесса.
// - `EventEmitter` заменён интерфейсами: `MqttClientListener` (события
//   'connect' | 'error' | 'reconnect' | 'close' → `on_mqtt_connect` /
//   `on_mqtt_error` / `on_mqtt_reconnect` / `on_mqtt_close`) и
//   `MqttMessageHandler` (событие 'message' → `handle_message`). Клиент
//   вызывает их сам; в JS это делали слушатели `client.on(...)`.
// - Promise-цепочки заменены `!`-вызовами. `reject(e)` из обработчика 'error'
//   смоделирован полем `connect_error`: `connect()` возвращает эту ошибку,
//   если клиент сообщил о сбое синхронно. Асинхронный сбой (после успешного
//   connect) остаётся в `errors` и в записи `broadcasts`.
// - `connect()` дополнительно требует, чтобы клиент действительно сообщил о
//   соединении: в JS Promise просто остался бы висеть, здесь возвращается
//   `mqtt_client_not_connected('connect')`.
// - `broker.broadcastLocal("$transporter.error", ...)` заменён записью в
//   `broadcasts` (`MqttBroadcast`): брокер ещё не портирован.
// - Логгер заменён буферами `infos/warnings/debugs/errors`, как в
//   `transporters_base.v`; `logger.error` пишет в `errors`, `logger.debug` —
//   в `debugs`, `logger.warn` — в `warnings`.
// - `qos` и `topicSeparator` вынимаются из опций в типизированные поля
//   `options` (в JS — `delete this.opts.qos` / `delete this.opts.topicSeparator`).
//   Остальные опции остаются в `options.client_opts` и уходят клиенту.
// - Строковые опции (URL) в JS передаются в `mqtt.connect` как есть; здесь они
//   нормализуются в `{'url': <строка>}`, потому что шов принимает карту.
// - `getTopicName` не переопределяется: разделитель вынесен в поле
//   `TransporterBase.topic_separator`, поэтому базовые `publish`/`prepublish`
//   строят топики MQTT так же, как виртуальный `this.getTopicName` в JS.
// - `send` без клиента молча ничего не делает (как `if (!this.client) return;`
//   в JS). `subscribe` без клиента возвращает `mqtt_client_not_connected`, а
//   не падает с TypeError, как в JS.
// - `disconnect()` вызывает `client.disconnect(false)` (JS: `end(false, resolve)`)
//   и очищает `client`; `connected = false` выставляет событие `on_mqtt_close`,
//   как и в оригинале (сам `disconnect` его не трогает).
// - Таймеров в оригинале нет, поэтому `poll(now_ms)` не нужен: все события
//   клиента приходят явными вызовами методов.
//
// TODO(port):
// - TLS/WebSocket-опции `mqtt` (`protocol`, `key`, `cert`, `ca`, `wsOptions`)
//   не разбираются и не проверяются: они передаются клиенту как есть в
//   `options.client_opts`.
// - `granted` из колбэка `subscribe` не сохраняется (в JS он только пишется в
//   debug-лог); в журнал попадает тема.
// - Переподключение (`reconnectPeriod`, `mqtt.js` переподключается сам) —
//   целиком на стороне клиента; транспорт только логирует
//   `on_mqtt_reconnect`.
// - `client.connected` из JS заменён `client.is_connected()`: шов не даёт
//   доступа к полю.

// mqtt_default_qos — QoS по умолчанию (JS: `this.qos = 0`).
pub const mqtt_default_qos = 0
// mqtt_default_topic_separator — разделитель топиков по умолчанию
// (JS: `this.topicSeparator = "."`).
pub const mqtt_default_topic_separator = '.'

// MqttMessageHandler — получатель входящих сообщений клиента
// (JS: `client.on("message", (rawTopic, buf) => ...)`).
pub interface MqttMessageHandler {
	handle_message(raw_topic string, payload []u8)
}

// MqttClientListener — события клиента MQTT.
//
// JS: `client.on("connect" | "error" | "reconnect" | "close", ...)`.
pub interface MqttClientListener {
	on_mqtt_connect()
	on_mqtt_error(message string)
	on_mqtt_reconnect()
	on_mqtt_close()
}

// TransporterMqttClient — шов внешнего пакета `mqtt`.
//
// Методы повторяют то, что транспорт вызывает у клиента `mqtt`:
// `mqtt.connect(opts)` → `connect`, `client.end(force, cb)` → `disconnect`,
// `client.subscribe(topic, {qos}, cb)` → `subscribe`,
// `client.publish(topic, data, {qos}, cb)` → `publish`.
pub interface TransporterMqttClient {
mut:
	connect(opts map[string]Dyn, listener MqttClientListener) !
	disconnect(force bool) !
	subscribe(topic string, qos int, handler MqttMessageHandler) !
	publish(topic string, data []u8, qos int) !
	is_connected() bool
}

// NoopMqttClient — клиент по умолчанию: любой вызов — ошибка пакета.
pub struct NoopMqttClient {}

pub fn (mut c NoopMqttClient) connect(opts map[string]Dyn, listener MqttClientListener) ! {
	_ = opts
	_ = listener
	return IError(mqtt_package_missing())
}

pub fn (mut c NoopMqttClient) disconnect(force bool) ! {
	_ = force
}

pub fn (mut c NoopMqttClient) subscribe(topic string, qos int, handler MqttMessageHandler) ! {
	_ = topic
	_ = qos
	_ = handler
	return IError(mqtt_package_missing())
}

pub fn (mut c NoopMqttClient) publish(topic string, data []u8, qos int) ! {
	_ = topic
	_ = data
	_ = qos
	return IError(mqtt_package_missing())
}

pub fn (mut c NoopMqttClient) is_connected() bool {
	return false
}

// MqttBroadcast — запись `broker.broadcastLocal("$transporter.error", payload)`.
pub struct MqttBroadcast {
pub:
	event   string
	message string
	module  string
	typ     string
}

// MqttTransporterOptions — нормализованные опции (JS: `this.opts` после
// извлечения `qos`/`topicSeparator`).
pub struct MqttTransporterOptions {
pub mut:
	qos             int = 0
	topic_separator string = '.'
	// client_opts — опции, которые уходят в `mqtt.connect` (в JS — сам
	// `this.opts` уже без `qos`/`topicSeparator`).
	client_opts map[string]Dyn
}

// mqtt_parse_options — разбор опций конструктора.
//
// JS: строка → она же передаётся в `mqtt.connect`; объект → `qos` и
// `topicSeparator` вынимаются, остальное остаётся.
fn mqtt_parse_options(raw Dyn) MqttTransporterOptions {
	mut o := MqttTransporterOptions{
		qos:             mqtt_default_qos
		topic_separator: mqtt_default_topic_separator
		client_opts:     map[string]Dyn{}
	}
	if raw is string {
		// JS: `mqtt.connect("mqtt://...")` — строка как URL.
		o.client_opts['url'] = Dyn(raw)
		return o
	}
	if raw is map[string]Dyn {
		for key, value in raw {
			match key {
				'qos' {
					o.qos = as_int(value)
				}
				'topicSeparator' {
					if value is string {
						o.topic_separator = value
					}
				}
				else {
					o.client_opts[key] = value
				}
			}
		}
	}
	return o
}

// mqtt_package_missing — JS: `broker.fatal("The 'mqtt' package is missing. ...")`.
pub fn mqtt_package_missing() MoleculerError {
	return moleculer_error("The 'mqtt' package is missing. Please install it with 'npm install mqtt --save' command.",
		500, 'NOT_IMPLEMENTED', map[string]Dyn{
		'package': Dyn('mqtt')
	})
}

// mqtt_client_not_connected — вызов метода клиента, которого ещё нет.
pub fn mqtt_client_not_connected(method string) MoleculerError {
	return moleculer_retryable_error('MQTT client is not connected (method: ${method})', 502,
		'TRANSPORT_ERROR', map[string]Dyn{
		'method': Dyn(method)
	})
}

// mqtt_client_error — сбой клиента, из-за которого `connect` не состоялся
// (JS: `reject(e)` в обработчике 'error').
pub fn mqtt_client_error(message string) MoleculerError {
	return moleculer_retryable_error('MQTT error. ${message}', 502, 'TRANSPORT_ERROR',
		map[string]Dyn{
		'message': Dyn(message)
	})
}

// MqttDriver — реализация абстрактных методов транспорта.
struct MqttDriver {
mut:
	t &TransporterMQTT
}

fn (mut d MqttDriver) connect(error_handler ?TransporterErrorHandler) ! {
	// JS: `connect()` не использует errorHandler базового класса.
	_ = error_handler
	if factory := d.t.client_factory {
		mut client := factory()
		d.t.pending_client = client
		client.connect(d.t.options.client_opts, d.t)!
		if d.t.connect_error != '' {
			message := d.t.connect_error
			d.t.connect_error = ''
			return IError(mqtt_client_error(message))
		}
		if !d.t.connected {
			return IError(mqtt_client_not_connected('connect'))
		}
		return
	}
	return IError(mqtt_package_missing())
}

fn (mut d MqttDriver) disconnect() ! {
	if !d.t.has_client {
		return
	}
	d.t.client.disconnect(false)!
	d.t.client = NoopMqttClient{}
	d.t.pending_client = NoopMqttClient{}
	d.t.has_client = false
}

fn (mut d MqttDriver) subscribe(cmd string, node_id string) ! {
	if !d.t.has_client {
		return IError(mqtt_client_not_connected('subscribe'))
	}
	topic := d.t.get_topic_name(cmd, node_id)
	d.t.client.subscribe(topic, d.t.options.qos, d.t)!
	// JS: `logger.debug("MQTT server granted", granted)` — в V шов не
	// возвращает `granted`, поэтому в журнал пишется тема подписки.
	d.t.log_debug('MQTT server granted ${topic}')
}

fn (mut d MqttDriver) subscribe_balanced_request(action string) ! {
	// JS: `subscribeBalancedRequest` возвращает `Promise.resolve()`.
	_ = action
}

fn (mut d MqttDriver) subscribe_balanced_event(event string, group string) ! {
	// JS: `subscribeBalancedEvent` возвращает `Promise.resolve()`.
	_ = event
	_ = group
}

fn (mut d MqttDriver) send(topic string, data []u8, meta Dyn) ! {
	// JS: `if (!this.client) return;`
	_ = meta
	if !d.t.has_client {
		return
	}
	d.t.client.publish(topic, data, d.t.options.qos)!
}

fn (mut d MqttDriver) publish(packet Packet) ! {
	d.t.publish(packet)!
}

// TransporterMQTT — MQTT-транспорт (порт `class MqttTransporter`).
@[heap]
pub struct TransporterMQTT {
	TransporterBase
pub mut:
	// options — нормализованные опции (JS: `this.opts` + `this.qos` +
	// `this.topicSeparator`).
	options MqttTransporterOptions
	// client — подключённый клиент (JS: `this.client`).
	client TransporterMqttClient
	// has_client — замена проверки `if (this.client)`.
	has_client bool
	// pending_client — клиент до события 'connect' (JS: `this._client`).
	pending_client TransporterMqttClient
	// client_factory — создание клиента (JS: `require("mqtt")` + `mqtt.connect`).
	client_factory ?fn () TransporterMqttClient
	// connect_error — сбой клиента до установки соединения (JS: `reject(e)`).
	connect_error string
	// errors — журнал `logger.error` (у базового класса такого буфера нет).
	errors []string
	// broadcasts — история `broadcastLocal("$transporter.error", ...)`.
	broadcasts []MqttBroadcast
}

// new_transporter_mqtt — конструктор (JS: `new MqttTransporter(opts)`).
//
// Встроенного балансировщика у MQTT нет (`hasBuiltInBalancer` не включается).
pub fn new_transporter_mqtt(opts ?Dyn) &TransporterMQTT {
	mut raw := Dyn(map[string]Dyn{})
	if o := opts {
		raw = o
	}
	mut t := &TransporterMQTT{
		TransporterBase: *new_transporter_base(raw)
		options:         mqtt_parse_options(raw)
		client:          NoopMqttClient{}
		pending_client:  NoopMqttClient{}
	}
	// JS: `this.topicSeparator` переопределяет базовый '.'.
	t.topic_separator = t.options.topic_separator
	t.TransporterBase.driver = &MqttDriver{
		t: t
	}
	return t
}

// log_error — `logger.error` (буфера ошибок у `TransporterBase` нет).
pub fn (mut t TransporterMQTT) log_error(msg string) {
	t.errors << msg
}

// on_mqtt_connect — JS: `client.on("connect", ...)`.
//
// Клиент становится текущим, пишется info и вызывается `onConnected()`.
pub fn (mut t TransporterMQTT) on_mqtt_connect() {
	t.client = t.pending_client
	t.has_client = true
	t.log_info('MQTT client is connected.')
	t.on_connected(false) or { t.log_warn('afterConnect failed: ${err.msg()}') }
}

// on_mqtt_error — JS: `client.on("error", e => ...)`.
//
// Ошибка попадает в `errors`, в broadcast и (если соединения ещё нет) в
// `connect_error`, который вернёт `connect()`.
pub fn (mut t TransporterMQTT) on_mqtt_error(message string) {
	t.log_error('MQTT error. ${message}')
	t.log_debug(message)
	t.broadcasts << MqttBroadcast{
		event:   transporter_error_event
		message: message
		module:  'transporter'
		typ:     client_error
	}
	if !t.pending_client.is_connected() {
		t.connect_error = message
	}
}

// on_mqtt_reconnect — JS: `client.on("reconnect", ...)`.
pub fn (mut t TransporterMQTT) on_mqtt_reconnect() {
	t.log_warn('MQTT client is reconnecting...')
}

// on_mqtt_close — JS: `client.on("close", ...)`.
pub fn (mut t TransporterMQTT) on_mqtt_close() {
	t.connected = false
	t.log_warn('MQTT client is disconnected.')
}

// handle_message — JS: `client.on("message", (rawTopic, buf) => ...)`.
//
// Из темы срезается `<prefix><sep>`, команда — первая часть остатка.
pub fn (mut t TransporterMQTT) handle_message(raw_topic string, payload []u8) {
	start := t.prefix.len + t.topic_separator.len
	if raw_topic.len < start {
		t.log_warn('Invalid MQTT topic: ${raw_topic}')
		return
	}
	topic := raw_topic[start..]
	if topic == '' {
		t.log_warn('Invalid MQTT topic: ${raw_topic}')
		return
	}
	cmd := topic.split(t.topic_separator)[0]
	t.receive(cmd, payload) or { t.log_warn('MQTT receive error: ${err.msg()}') }
}

// set_client_factory — задать фабрику клиента (JS: `require("mqtt")`).
pub fn (mut t TransporterMQTT) set_client_factory(factory fn () TransporterMqttClient) {
	t.client_factory = factory
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MqttTransporterOptions) str() string {
	return 'MqttTransporterOptions'
}
