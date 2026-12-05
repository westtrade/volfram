module volfram

// Тесты порта `references/moleculer/src/transporters/amqp.js`
// (volfram/transporters_amqp.v). Покрывают нормализацию опций, имена
// очередей, `_getQueueOptions`, режим send и честную ошибку драйвера.

// AmqpTr6Transit — транзит с фиксированным id узла (для префикса MOL).
struct AmqpTr6Transit {
	node string
}

fn (t AmqpTr6Transit) ref_broker() Dyn {
	return NullValue{}
}

fn (t AmqpTr6Transit) ref_node_id() string {
	return t.node
}

// case: unit/transporters/amqp.spec.js#01-check-constructor-with-string-param
fn test_amqp_defaults_from_string_url() {
	t := new_transporter_amqp(Dyn('amqp://localhost'))
	// JS: string opts → { url: ["amqp://localhost"] }.
	assert t.options.url == ['amqp://localhost']
	assert t.options.prefetch == 1
	assert t.options.event_time_to_live == -1
	assert t.options.heartbeat_time_to_live == -1
	assert t.options.auto_delete_queues == 120000
	assert t.options.queue_options.len == 0
	assert t.options.exchange_options.len == 0
	assert t.options.message_options.len == 0
	assert t.options.consume_options.len == 0
	assert t.has_built_in_balancer
	assert !t.connected
	assert t.bindings.len == 0
	assert t.prefix == ''
}

// case: unit/transporters/amqp.spec.js#02-check-constructor-with-options
fn test_amqp_options_from_map() {
	t := new_transporter_amqp(Dyn(map[string]Dyn{
		'url':                  Dyn('amqp://a;amqp://b')
		'prefetch':             Dyn(3)
		'eventTimeToLive':      Dyn(5000)
		'heartbeatTimeToLive':  Dyn(6000)
		'autoDeleteQueues':     Dyn(31337)
		'queueOptions':         Dyn(map[string]Dyn{'durable': Dyn(true)})
		'exchangeOptions':      Dyn(map[string]Dyn{'type': Dyn('topic')})
		'messageOptions':       Dyn(map[string]Dyn{'persistent': Dyn(true)})
		'consumeOptions':       Dyn(map[string]Dyn{'noLocal': Dyn(true)})
		'someUnknownOption':    Dyn('ignored')
	}))
	assert t.options.url == ['amqp://a', 'amqp://b']
	assert t.options.prefetch == 3
	assert t.options.event_time_to_live == 5000
	assert t.options.heartbeat_time_to_live == 6000
	assert t.options.auto_delete_queues == 31337
	assert as_bool(t.options.queue_options['durable'] or { Dyn(false) })
	assert as_string(t.options.exchange_options['type'] or { Dyn('') }) == 'topic'
	assert as_bool(t.options.message_options['persistent'] or { Dyn(false) })
	assert as_bool(t.options.consume_options['noLocal'] or { Dyn(false) })
}

fn test_amqp_url_parsing() {
	// Строковые opts — это один URL целиком (JS: `opts = { url: [opts] }`).
	t1 := new_transporter_amqp(Dyn('amqp://a;amqp://b;;'))
	assert t1.options.url == ['amqp://a;amqp://b;;']

	// Строка в opts.url режется по `;`, пустые части отбрасываются.
	t1b := new_transporter_amqp(Dyn(map[string]Dyn{
		'url': Dyn('amqp://a;amqp://b;;')
	}))
	assert t1b.options.url == ['amqp://a', 'amqp://b']

	// Массив строк сохраняется как есть.
	mut urls := []Dyn{}
	urls << Dyn('amqp://x')
	urls << Dyn('amqp://y')
	t2 := new_transporter_amqp(Dyn(map[string]Dyn{
		'url': Dyn(urls)
	}))
	assert t2.options.url == ['amqp://x', 'amqp://y']

	// Нет url → [""] (JS: `url: !opts.url ? [""] : ...`).
	t3 := new_transporter_amqp(none)
	assert t3.options.url == ['']
	t4 := new_transporter_amqp(Dyn(map[string]Dyn{}))
	assert t4.options.url == ['']
	t5 := new_transporter_amqp(Dyn(map[string]Dyn{
		'url': Dyn('')
	}))
	assert t5.options.url == ['']
}

fn test_amqp_auto_delete_queues_variants() {
	// true → 120000, false → -1, число → как есть, нет ключа → 120000.
	assert amqp_parse_auto_delete(Dyn(true)) == 120000
	assert amqp_parse_auto_delete(Dyn(false)) == -1
	assert amqp_parse_auto_delete(Dyn(0)) == 0
	assert amqp_parse_auto_delete(Dyn(500)) == 500
	assert amqp_parse_auto_delete(Dyn('nope')) == 120000

	t := new_transporter_amqp(Dyn(map[string]Dyn{
		'autoDeleteQueues': Dyn(false)
	}))
	assert t.options.auto_delete_queues == -1
	// При -1 срок жизни очередей не задаётся.
	opts := t.get_queue_options(packet_type_request, false)
	assert 'expires' !in opts
}

fn test_amqp_get_queue_options() {
	t := new_transporter_amqp(Dyn(map[string]Dyn{
		'url':                 Dyn('amqp://localhost')
		'eventTimeToLive':     Dyn(5000)
		'heartbeatTimeToLive': Dyn(7000)
		'autoDeleteQueues':    Dyn(120000)
	}))

	// REQ: expires только для адресной очереди.
	req := t.get_queue_options(packet_type_request, false)
	assert as_int(req['expires'] or { Dyn(0) }) == 120000
	assert 'messageTtl' !in req
	req_balanced := t.get_queue_options(packet_type_request, true)
	assert 'expires' !in req_balanced

	// RES: expires всегда.
	res := t.get_queue_options(packet_type_response, false)
	assert as_int(res['expires'] or { Dyn(0) }) == 120000

	// EVENT и EVENTLB: expires + messageTtl.
	event := t.get_queue_options(packet_type_event, false)
	assert as_int(event['expires'] or { Dyn(0) }) == 120000
	assert as_int(event['messageTtl'] or { Dyn(0) }) == 5000
	event_lb := t.get_queue_options('EVENTLB', true)
	assert as_int(event_lb['messageTtl'] or { Dyn(0) }) == 5000

	// HEARTBEAT: autoDelete + свой ttl.
	heartbeat := t.get_queue_options(packet_type_heartbeat, false)
	assert as_bool(heartbeat['autoDelete'] or { Dyn(false) })
	assert as_int(heartbeat['messageTtl'] or { Dyn(0) }) == 7000
	assert 'expires' !in heartbeat

	// INFO/DISCOVER/PING/PONG/неизвестный тип: только autoDelete.
	for typ in [packet_type_info, packet_type_discover, packet_type_ping, packet_type_pong, 'UNKNOWN'] {
		opts := t.get_queue_options(typ, false)
		assert as_bool(opts['autoDelete'] or { Dyn(false) })
		assert 'expires' !in opts
		assert 'messageTtl' !in opts
	}

	// queueOptions применяются поверх вычисленных значений.
	t2 := new_transporter_amqp(Dyn(map[string]Dyn{
		'autoDeleteQueues': Dyn(1000)
		'queueOptions':     Dyn(map[string]Dyn{'durable': Dyn(true)})
	}))
	merged := t2.get_queue_options(packet_type_response, false)
	assert as_int(merged['expires'] or { Dyn(0) }) == 1000
	assert as_bool(merged['durable'] or { Dyn(false) })

	// EVENT без eventTimeToLive не получает messageTtl; 0 в JS falsy — тоже.
	t3 := new_transporter_amqp(Dyn('amqp://localhost'))
	event_no_ttl := t3.get_queue_options(packet_type_event, false)
	assert 'messageTtl' !in event_no_ttl
	assert as_int(event_no_ttl['expires'] or { Dyn(0) }) == 120000
	t4 := new_transporter_amqp(Dyn(map[string]Dyn{
		'eventTimeToLive':     Dyn(0)
		'heartbeatTimeToLive': Dyn(0)
	}))
	assert 'messageTtl' !in t4.get_queue_options(packet_type_event, false)
	assert 'messageTtl' !in t4.get_queue_options(packet_type_heartbeat, false)
}

fn test_amqp_queue_names() {
	mut t := new_transporter_amqp(Dyn('amqp://localhost'))
	t.init(Dyn(AmqpTr6Transit{
		node: 'node-1'
	}))
	assert t.prefix == 'MOL'
	assert t.node_id == 'node-1'
	assert t.broadcast_queue(packet_type_info) == 'MOL.INFO.node-1'
	assert t.broadcast_queue(packet_type_event) == 'MOL.EVENT.node-1'
	assert t.balanced_request_queue('users.get') == 'MOL.REQB.users.get'
	assert t.balanced_event_queue('payments', 'user.created') == 'MOL.EVENTB.payments.user.created'
}

fn test_amqp_connect_returns_not_implemented() {
	mut t := new_transporter_amqp(Dyn('amqp://localhost'))
	t.connect(none) or {
		assert err.code() == 500
		assert err.msg().contains('AMQP driver is not connected')
		assert err.msg().contains('amqplib')
	}
	assert !t.connected

	// Тип ошибки проверяем на самой ошибке (IError не отдаёт `typ`).
	e := amqp_driver_not_connected('connect')
	assert e.typ == 'NOT_IMPLEMENTED'
	assert e.error_code == 500
	assert e.message.contains('driver is not connected')
	assert as_string(e.data['method'] or { Dyn('') }) == 'connect'
}

fn test_amqp_subscribe_and_send_errors() {
	mut t := new_transporter_amqp(Dyn('amqp://localhost'))
	t.subscribe('REQ', '') or {
		assert err.msg().contains('driver is not connected')
	}
	t.subscribe_balanced_request('users.get') or {
		assert err.msg().contains('driver is not connected')
	}
	t.subscribe_balanced_event('group', 'user.created') or {
		assert err.msg().contains('driver is not connected')
	}
	meta := Dyn(map[string]Dyn{
		'packet':   Dyn(new_packet('REQ', 'node-2', none))
		'balanced': Dyn(false)
	})
	t.send('MOL.REQ', 'data'.bytes(), meta) or {
		assert err.msg().contains('driver is not connected')
	}
	// Пакет без адресата уходит в exchange — режим виден в журнале.
	meta2 := Dyn(map[string]Dyn{
		'packet': Dyn(new_packet('EVENT', '', none))
	})
	t.send('MOL.EVENT', 'data'.bytes(), meta2) or {}
	assert t.debugs.len == 2
	assert t.debugs[0].contains('via queue')
	assert t.debugs[1].contains('via exchange')

	// disconnect не требует соединения и очищает bindings.
	t.add_binding('MOL.REQ.node-1', 'MOL.REQ', '')
	assert t.bindings.len == 1
	t.disconnect()!
	assert !t.connected
	assert t.bindings.len == 0
}

fn test_amqp_send_mode() {
	p := new_packet('REQ', '', none)
	assert amqp_send_mode(p, false) == 'exchange'
	assert amqp_send_mode(p, true) == 'queue'
	assert amqp_send_mode(new_packet('REQ', 'node-2', none), false) == 'queue'
	assert amqp_send_mode(new_packet('EVENT', 'node-2', none), true) == 'queue'
}

fn test_amqp_bindings_and_url_rotation() {
	mut urls := []Dyn{}
	urls << Dyn('amqp://a')
	urls << Dyn('amqp://b')
	mut t := new_transporter_amqp(Dyn(map[string]Dyn{
		'url': Dyn(urls)
	}))
	t.add_binding('MOL.REQ.node-1', 'MOL.REQ', '')
	t.add_binding('MOL.EVENT.node-1', 'MOL.EVENT', '')
	assert t.bindings.len == 2
	assert t.binding_args(0) == ['MOL.REQ.node-1', 'MOL.REQ', '']
	assert t.binding_args(1) == ['MOL.EVENT.node-1', 'MOL.EVENT', '']
	assert t.binding_args(2).len == 0
	assert t.binding_args(-1).len == 0

	// JS: urls[connectAttempt % urls.length].
	assert t.next_url(0) == 'amqp://a'
	assert t.next_url(1) == 'amqp://b'
	assert t.next_url(2) == 'amqp://a'
}
