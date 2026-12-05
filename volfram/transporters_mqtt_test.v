module volfram

// Тесты порта `references/moleculer/src/transporters/mqtt.js`
// (volfram/transporters_mqtt.v).
//
// Пакета `mqtt` в V нет, поэтому клиент подменён `FakeMqttClient`: он
// реализует шов `TransporterMqttClient` и доставляет сообщения через общую
// шину `FakeMqttBroker` в памяти процесса. Подписки поддерживают wildcard
// `+`/`#`, как настоящий MQTT, поэтому сквозные тесты публикации и приёма
// проверяют реальную доставку, а не запись вызовов.
//
// Запуск (v test сломан):
//   cd .tmp/agents/p1 &&
//   ( ulimit -v 6291456; v -skip-unused -o ../build/mqtt volfram/transporters_mqtt_test.v ) &&
//   ../build/mqtt

// MqttTestTransit — транзит с фиксированным id узла (даёт префикс MOL).
struct MqttTestTransit {
	node string
}

fn (t MqttTestTransit) ref_broker() Dyn {
	return Dyn('broker')
}

fn (t MqttTestTransit) ref_node_id() string {
	return t.node
}

// MqttFakeSub — подписка на шине (JS: `client.subscribe`).
struct MqttFakeSub {
	topic   string
	handler MqttMessageHandler
}

// MqttFakePublished — запись о публикации (для проверок).
pub struct MqttFakePublished {
pub:
	topic string
	data  []u8
	qos   int
}

// FakeMqttBroker — брокер MQTT в памяти: доставляет сообщения подписчикам.
@[heap]
struct FakeMqttBroker {
mut:
	subs      []MqttFakeSub
	published []MqttFakePublished
}

fn new_fake_mqtt_broker() &FakeMqttBroker {
	return &FakeMqttBroker{}
}

fn (mut b FakeMqttBroker) subscribe(topic string, handler MqttMessageHandler) {
	b.subs << MqttFakeSub{
		topic:   topic
		handler: handler
	}
}

// publish — доставить данные всем подходящим подписчикам, вернуть их число.
fn (mut b FakeMqttBroker) publish(topic string, data []u8, qos int) int {
	b.published << MqttFakePublished{
		topic: topic
		data:  data.clone()
		qos:   qos
	}
	mut targets := []MqttMessageHandler{}
	for sub in b.subs {
		if mqtt_fake_topic_matches(sub.topic, topic) {
			targets << sub.handler
		}
	}
	for mut handler in targets {
		handler.handle_message(topic, data)
	}
	return targets.len
}

// mqtt_fake_topic_matches — сопоставление темы с фильтром MQTT (`+` и `#`).
fn mqtt_fake_topic_matches(filter string, topic string) bool {
	if filter == topic {
		return true
	}
	f := filter.split('.')
	t := topic.split('.')
	mut i := 0
	for i < f.len {
		if f[i] == '#' {
			return true
		}
		if i >= t.len {
			return false
		}
		if f[i] != '+' && f[i] != t[i] {
			return false
		}
		i++
	}
	return i == t.len
}

// FakeMqttClient — клиент `mqtt` в памяти (реализация шва).
@[heap]
struct FakeMqttClient {
mut:
	broker       &FakeMqttBroker = unsafe { nil }
	listener     MqttClientListener
	opts         map[string]Dyn
	connected    bool
	ended        bool
	force        bool
	fail_connect bool
	subs         []string
}

fn new_fake_mqtt_client(broker &FakeMqttBroker) &FakeMqttClient {
	return &FakeMqttClient{
		broker: broker
	}
}

fn (mut c FakeMqttClient) connect(opts map[string]Dyn, listener MqttClientListener) ! {
	c.opts = opts.clone()
	c.listener = listener
	if c.fail_connect {
		// JS: `client.on("error")` до установки соединения → `reject(e)`.
		c.listener.on_mqtt_error('connection refused')
		return
	}
	c.connected = true
	c.listener.on_mqtt_connect()
}

fn (mut c FakeMqttClient) disconnect(force bool) ! {
	c.force = force
	c.ended = true
	c.connected = false
	c.listener.on_mqtt_close()
}

fn (mut c FakeMqttClient) subscribe(topic string, qos int, handler MqttMessageHandler) ! {
	c.subs << '${topic}|${qos}'
	c.broker.subscribe(topic, handler)
}

fn (mut c FakeMqttClient) publish(topic string, data []u8, qos int) ! {
	if !c.connected {
		return error('fake mqtt client is not connected')
	}
	c.broker.publish(topic, data, qos)
}

fn (mut c FakeMqttClient) is_connected() bool {
	return c.connected
}

// MqttTestHandler — обработчик входящих пакетов (JS: `messageHandler`).
struct MqttTestHandler {
mut:
	calls []string
}

fn (mut h MqttTestHandler) handle(cmd string, packet Packet) ! {
	h.calls << '${cmd}:${as_string(packet.payload_map()['raw'])}'
}

// mqtt_test_transporter — транспорт с транзитом и фабрикой fake-клиента.
fn mqtt_test_transporter(broker &FakeMqttBroker, node string) &TransporterMQTT {
	mut t := new_transporter_mqtt(none)
	t.init(Dyn(MqttTestTransit{
		node: node
	}))
	// Замыкание не должно ссылаться на параметр внешней функции напрямую.
	inner := broker
	t.set_client_factory(fn [inner] () TransporterMqttClient {
		return new_fake_mqtt_client(inner)
	})
	return t
}

// case: unit/transporters/mqtt.spec.js#01-check-constructor
fn test_mqtt_defaults() {
	t := new_transporter_mqtt(none)
	assert t.options.qos == 0
	assert t.options.topic_separator == '.'
	assert t.options.client_opts.len == 0
	assert t.topic_separator == '.'
	assert !t.has_client
	assert !t.connected
	assert !t.has_built_in_balancer
	assert t.prefix == ''
	assert t.errors.len == 0
	assert t.broadcasts.len == 0
}

// case: unit/transporters/mqtt.spec.js#03-check-constructor-with-options
fn test_mqtt_options_extracted_from_map() {
	t := new_transporter_mqtt(Dyn(map[string]Dyn{
		'qos':            Dyn(1)
		'topicSeparator': Dyn('/')
		'host':           Dyn('broker.local')
		'clientId':       Dyn('node-1')
	}))
	assert t.options.qos == 1
	assert t.options.topic_separator == '/'
	// JS: `delete this.opts.qos` / `delete this.opts.topicSeparator`.
	assert 'qos' !in t.options.client_opts
	assert 'topicSeparator' !in t.options.client_opts
	assert as_string(t.options.client_opts['host'] or { Dyn('') }) == 'broker.local'
	assert as_string(t.options.client_opts['clientId'] or { Dyn('') }) == 'node-1'
	// Разделитель попадает в базовый класс (JS: переопределённый getTopicName).
	assert t.topic_separator == '/'
}

// case: unit/transporters/mqtt.spec.js#02-check-constructor-with-string-param
fn test_mqtt_string_options_become_url() {
	t := new_transporter_mqtt(Dyn('mqtt://localhost:1883'))
	assert t.options.qos == 0
	assert t.options.topic_separator == '.'
	assert as_string(t.options.client_opts['url'] or { Dyn('') }) == 'mqtt://localhost:1883'
}

fn test_mqtt_topic_names() {
	mut t := new_transporter_mqtt(none)
	t.init(Dyn(MqttTestTransit{
		node: 'node-1'
	}))
	assert t.prefix == 'MOL'
	assert t.node_id == 'node-1'
	assert t.get_topic_name('EVENT', '') == 'MOL.EVENT'
	assert t.get_topic_name('EVENT', 'node-1') == 'MOL.EVENT.node-1'
	assert t.get_topic_name('REQ', 'node-2') == 'MOL.REQ.node-2'

	// Кастомный разделитель меняет имена топиков (JS: `topicSeparator`).
	mut t2 := new_transporter_mqtt(Dyn(map[string]Dyn{
		'topicSeparator': Dyn('/')
	}))
	t2.init(Dyn(MqttTestTransit{
		node: 'node-1'
	}))
	assert t2.get_topic_name('EVENT', '') == 'MOL/EVENT'
	assert t2.get_topic_name('EVENT', 'node-1') == 'MOL/EVENT/node-1'
}

fn test_mqtt_connect_without_package() {
	mut t := new_transporter_mqtt(none)
	t.init(Dyn(MqttTestTransit{
		node: 'node-1'
	}))
	mut failed := false
	t.connect(none) or {
		failed = true
		assert err is MoleculerError
		if err is MoleculerError {
			assert err.error_code == 500
			assert err.typ == 'NOT_IMPLEMENTED'
			assert err.message.contains("'mqtt' package is missing")
		}
	}
	assert failed
	assert !t.connected
	assert !t.has_client
}

fn test_mqtt_connect_with_fake_client() {
	broker := new_fake_mqtt_broker()
	mut t := mqtt_test_transporter(broker, 'node-1')
	t.connect(none)!
	assert t.connected
	assert t.has_client
	assert t.infos.contains('MQTT client is connected.')
	// Клиент получил опции, из которых вынуты qos/topicSeparator.
	assert t.client.is_connected()
}

fn test_mqtt_connect_passes_client_options() {
	broker := new_fake_mqtt_broker()
	mut t := new_transporter_mqtt(Dyn(map[string]Dyn{
		'qos':            Dyn(2)
		'topicSeparator': Dyn('.')
		'host':           Dyn('broker.local')
	}))
	t.init(Dyn(MqttTestTransit{
		node: 'node-1'
	}))
	inner := broker
	t.set_client_factory(fn [inner] () TransporterMqttClient {
		return new_fake_mqtt_client(inner)
	})
	t.connect(none)!
	mut fake := t.pending_client as FakeMqttClient
	assert as_string(fake.opts['host'] or { Dyn('') }) == 'broker.local'
	assert 'qos' !in fake.opts
	assert t.options.qos == 2
}

fn test_mqtt_subscribe_uses_topic_and_qos() {
	broker := new_fake_mqtt_broker()
	mut t := mqtt_test_transporter(broker, 'node-1')
	t.connect(none)!
	t.subscribe('EVENT', 'node-1')!
	mut fake := t.client as FakeMqttClient
	assert fake.subs == ['MOL.EVENT.node-1|0']
	assert t.debugs.contains('MQTT server granted MOL.EVENT.node-1')

	// QoS из опций уходит в подписку.
	mut t2 := new_transporter_mqtt(Dyn(map[string]Dyn{
		'qos': Dyn(1)
	}))
	t2.init(Dyn(MqttTestTransit{
		node: 'node-1'
	}))
	inner := broker
	t2.set_client_factory(fn [inner] () TransporterMqttClient {
		return new_fake_mqtt_client(inner)
	})
	t2.connect(none)!
	t2.subscribe('EVENT', '')!
	mut fake2 := t2.client as FakeMqttClient
	assert fake2.subs == ['MOL.EVENT|1']
}

fn test_mqtt_publish_delivers_between_transports() {
	broker := new_fake_mqtt_broker()
	mut t1 := mqtt_test_transporter(broker, 'node-1')
	mut t2 := mqtt_test_transporter(broker, 'node-2')
	t1.connect(none)!
	t2.connect(none)!

	// t1 принимает REQ, t2 отправляет пакет на node-1.
	mut handler := &MqttTestHandler{}
	t1.set_message_handler(handler)
	t1.hooks.deserialize = fn (buf []u8, typ string) !map[string]Dyn {
		return {
			'raw': Dyn(buf.bytestr())
		}
	}
	t2.hooks.serialize = fn (payload map[string]Dyn, typ string) ![]u8 {
		_ = payload
		return '${typ}-body'.bytes()
	}
	t1.subscribe(packet_type_request, 'node-1')!

	p := new_packet(packet_type_request, 'node-1', Dyn(map[string]Dyn{
		'action': Dyn('math.add')
	}))
	t2.publish(p)!
	assert handler.calls == ['REQ:REQ-body']
	assert broker.published.len == 1
	assert broker.published[0].topic == 'MOL.REQ.node-1'
	assert broker.published[0].qos == 0
}

fn test_mqtt_handle_message_strips_prefix() {
	broker := new_fake_mqtt_broker()
	mut t := mqtt_test_transporter(broker, 'node-1')
	mut handler := &MqttTestHandler{}
	t.set_message_handler(handler)
	t.hooks.deserialize = fn (buf []u8, typ string) !map[string]Dyn {
		return {
			'raw': Dyn(buf.bytestr())
		}
	}
	t.handle_message('MOL.EVENT.node-1', 'hello'.bytes())
	assert handler.calls == ['EVENT:hello']

	// Тема короче префикса — предупреждение, без падения.
	t.handle_message('MOL', 'x'.bytes())
	assert t.warnings.len == 1
	assert t.warnings[0].contains('Invalid MQTT topic')
}

fn test_mqtt_send_without_client_is_silent() {
	broker := new_fake_mqtt_broker()
	mut t := mqtt_test_transporter(broker, 'node-1')
	t.hooks.serialize = fn (payload map[string]Dyn, typ string) ![]u8 {
		_ = payload
		return 'x'.bytes()
	}
	// JS: `if (!this.client) return;` — ошибки нет, доставки нет.
	t.publish(new_packet(packet_type_ping, 'node-1', Dyn(map[string]Dyn{})))!
	assert broker.published.len == 0
	assert t.warnings.len == 0
}

fn test_mqtt_subscribe_without_client_errors() {
	mut t := new_transporter_mqtt(none)
	t.init(Dyn(MqttTestTransit{
		node: 'node-1'
	}))
	mut failed := false
	t.subscribe('EVENT', '') or {
		failed = true
		assert err is MoleculerError
		if err is MoleculerError {
			assert err.retryable
			assert err.message.contains('not connected')
		}
	}
	assert failed
}

fn test_mqtt_disconnect_closes_client() {
	broker := new_fake_mqtt_broker()
	// Клиент держим снаружи: `t.client as FakeMqttClient` даёт копию структуры,
	// и мутации после `disconnect()` в ней не видны.
	client := new_fake_mqtt_client(broker)
	mut t := new_transporter_mqtt(none)
	t.init(Dyn(MqttTestTransit{
		node: 'node-1'
	}))
	inner := client
	t.set_client_factory(fn [inner] () TransporterMqttClient {
		return inner
	})
	t.connect(none)!
	t.disconnect()!
	assert client.ended
	// JS: `client.end(false, resolve)` — принудительное закрытие не запрошено.
	assert !client.force
	assert !t.has_client
	// `connected = false` выставляет событие 'close', как в оригинале.
	assert !t.connected
	assert t.warnings.contains('MQTT client is disconnected.')
}

fn test_mqtt_error_before_connect_rejects() {
	broker := new_fake_mqtt_broker()
	mut t := new_transporter_mqtt(none)
	t.init(Dyn(MqttTestTransit{
		node: 'node-1'
	}))
	inner := broker
	t.set_client_factory(fn [inner] () TransporterMqttClient {
		mut c := new_fake_mqtt_client(inner)
		c.fail_connect = true
		return c
	})
	mut failed := false
	t.connect(none) or {
		failed = true
		assert err is MoleculerError
		if err is MoleculerError {
			assert err.message.contains('MQTT error. connection refused')
			assert err.retryable
		}
	}
	assert failed
	assert !t.connected
	assert t.errors.contains('MQTT error. connection refused')
	assert t.broadcasts.len == 1
	assert t.broadcasts[0].typ == client_error
	assert t.broadcasts[0].module == 'transporter'
	assert t.broadcasts[0].event == transporter_error_event
}

fn test_mqtt_reconnect_and_close_events() {
	broker := new_fake_mqtt_broker()
	mut t := mqtt_test_transporter(broker, 'node-1')
	t.connect(none)!
	t.on_mqtt_reconnect()
	assert t.warnings.contains('MQTT client is reconnecting...')
	t.on_mqtt_close()
	assert !t.connected
}

fn test_mqtt_balanced_subscriptions_are_noop() {
	broker := new_fake_mqtt_broker()
	mut t := mqtt_test_transporter(broker, 'node-1')
	t.connect(none)!
	t.subscribe_balanced_request('math.add')!
	t.subscribe_balanced_event('user.created', 'group')!
	mut fake := t.client as FakeMqttClient
	assert fake.subs.len == 0
}

// str — обязателен: без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn (взрыв памяти компилятора).
fn (x &FakeMqttClient) str() string {
	return 'FakeMqttClient'
}
