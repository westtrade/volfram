module volfram

// Тесты порта `references/moleculer/src/transporters/amqp10.js`
// (volfram/transporters_amqp10.v). Покрывают нормализацию опций, разбор
// URL в параметры соединения, адреса топиков/приёмников, `_getMessageOptions`
// и честную ошибку отсутствующего драйвера.

// Amqp10Tr6Transit — транзит с фиксированным id узла (для префикса MOL).
struct Amqp10Tr6Transit {
	node string
}

fn (t Amqp10Tr6Transit) ref_broker() Dyn {
	return NullValue{}
}

fn (t Amqp10Tr6Transit) ref_node_id() string {
	return t.node
}

fn amqp10_tr6_serialize(payload map[string]Dyn, typ string) ![]u8 {
	_ = payload
	_ = typ
	return 'frame'.bytes()
}

// case: unit/transporters/amqp10.spec.js#01-check-constructor-with-string-param
fn test_amqp10_defaults() {
	t := new_transporter_amqp10(none)
	// JS defaults: url "amqp10://guest:guest@localhost:5672", prefetch 1,
	// ttl null, topicPrefix "topic://", остальные объекты пустые.
	assert t.options.url == 'amqp10://guest:guest@localhost:5672'
	assert t.options.prefetch == 1
	assert t.options.event_time_to_live == -1
	assert t.options.heartbeat_time_to_live == -1
	assert t.options.topic_prefix == 'topic://'
	assert t.options.connection_options.len == 0
	assert t.options.queue_options.len == 0
	assert t.options.topic_options.len == 0
	assert t.options.message_options.len == 0
	assert t.has_built_in_balancer
	assert !t.connected
}

// case: unit/transporters/amqp10.spec.js#02-check-constructor-with-options
fn test_amqp10_string_and_map_options() {
	// Строковые opts — это url.
	t1 := new_transporter_amqp10(Dyn('amqp10://user:pass@host:1234'))
	assert t1.options.url == 'amqp10://user:pass@host:1234'
	assert t1.options.prefetch == 1

	t2 := new_transporter_amqp10(Dyn(map[string]Dyn{
		'url':                  Dyn('amqp10://u:p@example.com:5673')
		'prefetch':             Dyn(0)
		'eventTimeToLive':      Dyn(4000)
		'heartbeatTimeToLive':  Dyn(9000)
		'topicPrefix':          Dyn('topic2://')
		'connectionOptions':    Dyn(map[string]Dyn{'host': Dyn('override')})
		'queueOptions':         Dyn(map[string]Dyn{'durable': Dyn(true)})
		'topicOptions':         Dyn(map[string]Dyn{'autoDelete': Dyn(false)})
		'messageOptions':       Dyn(map[string]Dyn{'persistent': Dyn(true)})
	}))
	assert t2.options.url == 'amqp10://u:p@example.com:5673'
	assert t2.options.prefetch == 0
	assert t2.options.event_time_to_live == 4000
	assert t2.options.heartbeat_time_to_live == 9000
	assert t2.options.topic_prefix == 'topic2://'
	assert as_string(t2.options.connection_options['host'] or { Dyn('') }) == 'override'
	assert as_bool(t2.options.queue_options['durable'] or { Dyn(false) })
	assert !as_bool(t2.options.topic_options['autoDelete'] or { Dyn(true) })
	assert as_bool(t2.options.message_options['persistent'] or { Dyn(false) })
}

fn test_amqp10_connection_options_parsing() {
	// URL по умолчанию: guest:guest@localhost:5672.
	c1 := parse_amqp10_connection_options('amqp10://guest:guest@localhost:5672')
	assert c1.hostname == 'localhost'
	// JS url.parse: host включает порт, hostname — нет.
	assert c1.host == 'localhost:5672'
	assert c1.username == 'guest'
	assert c1.password == 'guest'
	assert c1.port == 5672

	// Порт из URL.
	c2 := parse_amqp10_connection_options('amqp10://user:pass@example.com:5673')
	assert c2.hostname == 'example.com'
	assert c2.host == 'example.com:5673'
	assert c2.port == 5673
	assert c2.username == 'user'
	assert c2.password == 'pass'

	// Без порта — 5672 (JS: `urlParsed.port || 5672`).
	c3 := parse_amqp10_connection_options('amqp10://host')
	assert c3.host == 'host'
	assert c3.port == 5672
	assert c3.username == ''
	assert c3.password == ''

	// Процентное кодирование логина/пароля декодируется.
	c4 := parse_amqp10_connection_options('amqp10://u%40x:p%40ss@host:5672')
	assert c4.username == 'u@x'
	assert c4.password == 'p@ss'

	// container_id — id узла; connectionOptions переопределяют поля.
	mut t := new_transporter_amqp10(none)
	t.init(Dyn(Amqp10Tr6Transit{
		node: 'node-1'
	}))
	co := t.connection_options()
	assert co.container_id == 'node-1'
	assert co.hostname == 'localhost'

	t2 := new_transporter_amqp10(Dyn(map[string]Dyn{
		'url':               Dyn('amqp10://guest:guest@localhost:5672')
		'connectionOptions': Dyn(map[string]Dyn{
			'host':         Dyn('myhost')
			'port':         Dyn(6000)
			'container_id': Dyn('container-x')
			'username':     Dyn('bob')
		})
	}))
	co2 := t2.connection_options()
	assert co2.host == 'myhost'
	assert co2.port == 6000
	assert co2.container_id == 'container-x'
	assert co2.username == 'bob'
	assert co2.password == 'guest'
}

fn test_amqp10_get_message_options() {
	t := new_transporter_amqp10(Dyn(map[string]Dyn{
		'eventTimeToLive':     Dyn(5000)
		'heartbeatTimeToLive': Dyn(8000)
		'messageOptions':      Dyn(map[string]Dyn{'persistent': Dyn(true)})
	}))

	event := t.get_message_options(packet_type_event)
	assert as_int(event['ttl'] or { Dyn(0) }) == 5000
	assert as_bool(event['persistent'] or { Dyn(false) })

	event_lb := t.get_message_options('EVENTLB')
	assert as_int(event_lb['ttl'] or { Dyn(0) }) == 5000

	heartbeat := t.get_message_options(packet_type_heartbeat)
	assert as_int(heartbeat['ttl'] or { Dyn(0) }) == 8000

	// Остальные типы ttl не получают.
	info := t.get_message_options(packet_type_info)
	assert 'ttl' !in info
	assert as_bool(info['persistent'] or { Dyn(false) })

	// Без ttl в опциях — ключа нет; 0 в JS falsy, поэтому тоже нет.
	t2 := new_transporter_amqp10(none)
	assert 'ttl' !in t2.get_message_options(packet_type_event)
	assert 'ttl' !in t2.get_message_options(packet_type_heartbeat)
	t3 := new_transporter_amqp10(Dyn(map[string]Dyn{
		'eventTimeToLive':     Dyn(0)
		'heartbeatTimeToLive': Dyn(0)
	}))
	assert 'ttl' !in t3.get_message_options(packet_type_event)
	assert 'ttl' !in t3.get_message_options(packet_type_heartbeat)
}

fn test_amqp10_get_queue_options_is_copy() {
	t := new_transporter_amqp10(Dyn(map[string]Dyn{
		'queueOptions': Dyn(map[string]Dyn{
			'durable':    Dyn(true)
			'maxPriority': Dyn(10)
		})
	}))
	opts := t.get_queue_options(packet_type_request)
	assert opts.len == 2
	assert as_bool(opts['durable'] or { Dyn(false) })
	assert as_int(opts['maxPriority'] or { Dyn(0) }) == 10

	// Изменение результата не меняет опции транспорта.
	mut copy := t.get_queue_options(packet_type_request)
	copy['durable'] = Dyn(false)
	assert as_bool(t.options.queue_options['durable'] or { Dyn(false) })

	// Пустые опции — пустая карта.
	t2 := new_transporter_amqp10(none)
	assert t2.get_queue_options(packet_type_request).len == 0
}

fn test_amqp10_addresses() {
	mut t := new_transporter_amqp10(none)
	t.init(Dyn(Amqp10Tr6Transit{
		node: 'node-1'
	}))
	assert t.prefix == 'MOL'

	// Адресный получатель — точная тема.
	assert t.receiver_address(packet_type_request, 'node-2') == 'MOL.REQ.node-2'
	// Broadcast — с префиксом topic://.
	assert t.receiver_address(packet_type_event, '') == 'topic://MOL.EVENT'
	assert t.receiver_address(packet_type_info, '') == 'topic://MOL.INFO'

	// Адрес назначения пакета.
	assert t.topic_address('node-2', 'MOL.REQ.node-2') == 'MOL.REQ.node-2'
	assert t.topic_address('', 'MOL.EVENT') == 'topic://MOL.EVENT'

	// Свой префикс топика.
	t2 := new_transporter_amqp10(Dyn(map[string]Dyn{
		'topicPrefix': Dyn('amq.topic/')
	}))
	assert t2.topic_address('', 'MOL.EVENT') == 'amq.topic/MOL.EVENT'
}

fn test_amqp10_connect_returns_not_implemented() {
	mut t := new_transporter_amqp10(none)
	t.connect(none) or {
		assert err.code() == 500
		assert err.msg().contains('AMQP 1.0 driver is not connected')
		assert err.msg().contains('rhea-promise')
	}
	assert !t.connected

	e := amqp10_driver_not_connected('connect')
	assert e.typ == 'NOT_IMPLEMENTED'
	assert e.error_code == 500
	assert e.message.contains('driver is not connected')
	assert as_string(e.data['method'] or { Dyn('') }) == 'connect'
}

fn test_amqp10_subscribe_and_send_errors() {
	mut t := new_transporter_amqp10(none)
	t.subscribe('REQ', 'node-1') or {
		assert err.msg().contains('driver is not connected')
	}
	t.subscribe_balanced_request('users.get') or {
		assert err.msg().contains('driver is not connected')
	}
	t.subscribe_balanced_event('grp', 'user.created') or {
		assert err.msg().contains('driver is not connected')
	}
	t.send('topic://MOL.EVENT', 'x'.bytes(), Dyn(map[string]Dyn{})) or {
		assert err.msg().contains('driver is not connected')
	}

	// publish сериализует пакет хуком и упирается в тот же драйвер.
	// Без хука сериализации publish честно сообщает об этом.
	t.publish(new_packet('EVENT', '', Dyn({
		'event': Dyn('x')
	}))) or {
		assert err.msg() == "Not implemented method 'serialize'!"
	}
	t.hooks = TransporterHooks{
		serialize: amqp10_tr6_serialize
	}
	t.publish(new_packet('EVENT', '', Dyn({
		'event': Dyn('x')
	}))) or {
		assert err.msg().contains('driver is not connected')
	}
}

fn test_amqp10_disconnect_and_balanced_queue_names() {
	mut t := new_transporter_amqp10(Dyn(map[string]Dyn{
		'url': Dyn('amqp10://u:p@host:5672')
	}))
	t.init(Dyn(Amqp10Tr6Transit{
		node: 'node-1'
	}))
	t.disconnect()!
	assert !t.connected
	assert t.balanced_request_queue('users.get') == 'MOL.REQB.users.get'
	assert t.balanced_event_queue('grp', 'user.created') == 'MOL.EVENTB.grp.user.created'
	assert t.options.url == 'amqp10://u:p@host:5672'
}
