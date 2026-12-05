module volfram

// Тесты порта `references/moleculer/src/transporters/kafka.js`
// (volfram/transporters_kafka.v). Покрывают нормализацию опций, имена
// топиков, `cmdFromTopic`, no-op подписки и честную ошибку драйвера.

// KafkaTr6Transit — транзит с фиксированным id узла (для префикса MOL).
struct KafkaTr6Transit {
	node string
}

fn (t KafkaTr6Transit) ref_broker() Dyn {
	return NullValue{}
}

fn (t KafkaTr6Transit) ref_node_id() string {
	return t.node
}

fn kafka_tr6_serialize(payload map[string]Dyn, typ string) ![]u8 {
	_ = payload
	_ = typ
	return 'frame'.bytes()
}

// case: unit/transporters/kafka.spec.js#01-check-constructor
fn test_kafka_defaults() {
	t := new_transporter_kafka(none)
	// JS defaults: clientId "moleculer-kafka", bootstrapBrokers null,
	// producer/consumer/admin/publish {}, publishMessage { partition: 0 }.
	assert t.options.client_id == 'moleculer-kafka'
	assert t.options.bootstrap_brokers.len == 0
	assert t.options.producer.len == 0
	assert t.options.consumer.len == 0
	assert t.options.admin.len == 0
	assert t.options.publish.len == 0
	assert t.options.publish_message.len == 1
	assert as_int(t.options.publish_message['partition'] or { Dyn(-1) }) == 0
	// Kafka-транспорт не включает встроенный балансировщик (как в JS).
	assert !t.has_built_in_balancer
	assert !t.connected
	assert t.prefix == ''
}

// case: unit/transporters/kafka.spec.js#02-check-constructor-with-string-param
fn test_kafka_string_options() {
	// JS: `opts.replace("kafka://", "")` и оборачивание в массив.
	t1 := new_transporter_kafka(Dyn('kafka://localhost:9092'))
	assert t1.options.bootstrap_brokers == ['localhost:9092']
	assert t1.options.client_id == 'moleculer-kafka'

	t2 := new_transporter_kafka(Dyn('localhost:9093'))
	assert t2.options.bootstrap_brokers == ['localhost:9093']

	// Префикс снимается только в начале строки.
	assert kafka_strip_protocol('kafka://a:1') == 'a:1'
	assert kafka_strip_protocol('a:1') == 'a:1'
	assert kafka_strip_protocol('kafka://kafka://x') == 'kafka://x'
}

// case: unit/transporters/kafka.spec.js#03-check-constructor-with-options
// case: unit/transporters/kafka.spec.js#04-check-constructor-with-string-bootstrapbrokers-option
fn test_kafka_map_options() {
	t := new_transporter_kafka(Dyn(map[string]Dyn{
		'clientId':         Dyn('my-client')
		'bootstrapBrokers': Dyn('kafka://broker1:9092')
		'producer':         Dyn(map[string]Dyn{'retries': Dyn(3)})
		'consumer':         Dyn(map[string]Dyn{'groupId': Dyn('g1')})
		'admin':            Dyn(map[string]Dyn{'timeout': Dyn(5000)})
		'publish':          Dyn(map[string]Dyn{'acks': Dyn(-1)})
		'publishMessage':   Dyn(map[string]Dyn{'key': Dyn('k')})
	}))
	assert t.options.client_id == 'my-client'
	assert t.options.bootstrap_brokers == ['broker1:9092']
	assert as_int(t.options.producer['retries'] or { Dyn(0) }) == 3
	assert as_string(t.options.consumer['groupId'] or { Dyn('') }) == 'g1'
	assert as_int(t.options.admin['timeout'] or { Dyn(0) }) == 5000
	assert as_int(t.options.publish['acks'] or { Dyn(0) }) == -1
	assert as_string(t.options.publish_message['key'] or { Dyn('') }) == 'k'
	// publishMessage без partition получает значение по умолчанию.
	assert as_int(t.options.publish_message['partition'] or { Dyn(-1) }) == 0

	// Массив брокеров сохраняется как есть.
	mut brokers := []Dyn{}
	brokers << Dyn('b1:9092')
	brokers << Dyn('b2:9092')
	t2 := new_transporter_kafka(Dyn(map[string]Dyn{
		'bootstrapBrokers': Dyn(brokers)
	}))
	assert t2.options.bootstrap_brokers == ['b1:9092', 'b2:9092']

	// Явный partition не перетирается.
	t3 := new_transporter_kafka(Dyn(map[string]Dyn{
		'publishMessage': Dyn(map[string]Dyn{'partition': Dyn(5)})
	}))
	assert as_int(t3.options.publish_message['partition'] or { Dyn(-1) }) == 5

	// Пустая карта опций — значения по умолчанию.
	t4 := new_transporter_kafka(Dyn(map[string]Dyn{}))
	assert t4.options.client_id == 'moleculer-kafka'
	assert t4.options.bootstrap_brokers.len == 0
}

fn test_kafka_options_are_copied() {
	// Пользовательская карта не должна менять состояние транспорта после
	// конструирования (JS `defaultsDeep` создаёт новые объекты).
	mut user_producer := map[string]Dyn{
		'retries': Dyn(1)
	}
	t := new_transporter_kafka(Dyn(map[string]Dyn{
		'producer': Dyn(user_producer)
	}))
	assert as_int(t.options.producer['retries'] or { Dyn(0) }) == 1
	user_producer['retries'] = Dyn(99)
	assert as_int(t.options.producer['retries'] or { Dyn(0) }) == 1
}

fn test_kafka_topic_names() {
	mut t := new_transporter_kafka(Dyn('localhost:9092'))
	t.init(Dyn(KafkaTr6Transit{
		node: 'node-1'
	}))
	assert t.prefix == 'MOL'

	mut topics := []TransporterTopic{}
	topics << TransporterTopic{
		cmd:     packet_type_request
		node_id: 'node-2'
	}
	topics << TransporterTopic{
		cmd:     packet_type_event
		node_id: ''
	}
	topics << TransporterTopic{
		cmd:     packet_type_info
		node_id: ''
	}
	assert t.topic_names(topics) == ['MOL.REQ.node-2', 'MOL.EVENT', 'MOL.INFO']
	assert t.topic_names([]TransporterTopic{}).len == 0
}

fn test_kafka_cmd_from_topic() {
	t := new_transporter_kafka(none)
	// JS: `topic.split(".")[1]`.
	assert t.cmd_from_topic('MOL.REQ.node-1') == 'REQ'
	assert t.cmd_from_topic('MOL.EVENT') == 'EVENT'
	assert t.cmd_from_topic('MOL.INFO.node-2') == 'INFO'
	assert t.cmd_from_topic('bogus') == ''
	assert t.cmd_from_topic('') == ''
}

fn test_kafka_connect_returns_not_implemented() {
	mut t := new_transporter_kafka(Dyn('localhost:9092'))
	t.connect(none) or {
		assert err.code() == 500
		assert err.msg().contains('Kafka driver is not connected')
		assert err.msg().contains('@platformatic/kafka')
	}
	assert !t.connected

	e := kafka_driver_not_connected('connect')
	assert e.typ == 'NOT_IMPLEMENTED'
	assert e.error_code == 500
	assert e.message.contains('driver is not connected')
	assert as_string(e.data['method'] or { Dyn('') }) == 'connect'
}

fn test_kafka_make_subscriptions_and_wait() {
	mut t := new_transporter_kafka(Dyn('localhost:9092'))
	t.init(Dyn(KafkaTr6Transit{
		node: 'node-1'
	}))
	mut topics := []TransporterTopic{}
	topics << TransporterTopic{
		cmd:     packet_type_event
		node_id: ''
	}
	// Имена топиков вычисляются до обращения к драйверу.
	t.make_subscriptions(topics) or {
		assert err.msg().contains('driver is not connected')
	}
	assert t.debugs.len == 1
	assert t.debugs[0].contains('MOL.EVENT')

	t.wait_for_topics_ready(['MOL.EVENT'], 10000) or {
		assert err.msg().contains('driver is not connected')
	}
}

fn test_kafka_subscribe_is_noop_and_send_errors() {
	mut t := new_transporter_kafka(Dyn('localhost:9092'))
	// JS: subscribe/subscribeBalanced* — `Promise.resolve()`.
	t.subscribe('REQ', 'node-1')!
	t.subscribe_balanced_request('users.get')!
	t.subscribe_balanced_event('grp', 'user.created')!
	assert t.connected == false

	t.send('MOL.REQ.node-1', 'x'.bytes(), Dyn(map[string]Dyn{})) or {
		assert err.msg().contains('driver is not connected')
	}

	// publish сериализует пакет и упирается в драйвер; без хука сообщает о нём.
	t.publish(new_packet(packet_type_event, '', Dyn({
		'event': Dyn('x')
	}))) or {
		assert err.msg() == "Not implemented method 'serialize'!"
	}
	t.hooks = TransporterHooks{
		serialize: kafka_tr6_serialize
	}
	t.publish(new_packet(packet_type_event, '', Dyn({
		'event': Dyn('x')
	}))) or {
		assert err.msg().contains('driver is not connected')
	}

	// disconnect не требует соединения.
	t.disconnect()!
	assert !t.connected
}
