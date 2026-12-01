module vanadium

// Тесты `middlewares_debugging_transit_logger.v`
// (порт `src/middlewares/debugging/transit-logger.js`).

// ---- запись логов и файлов ----

@[heap]
struct TransitRecorder {
mut:
	levels   []string
	messages []string
	data     []string
	files    map[string]string
}

fn (mut r TransitRecorder) on_log(level string, message string, data ?Dyn) {
	r.levels << level
	r.messages << message
	if d := data {
		r.data << json_encode_any(safety_object(d))
	} else {
		r.data << '<none>'
	}
}

fn (mut r TransitRecorder) on_write(path string, data string) {
	r.files[path.all_after_last('/')] = data
}

fn (r &TransitRecorder) last() string {
	if r.messages.len == 0 {
		return ''
	}
	return r.messages[r.messages.len - 1]
}

// fixed_clock — подменяемые часы: время совпадает с ожидаемым в имени файла.
fn fixed_clock() MwClock {
	return fn () i64 {
		return 1700000000000
	}
}

fn transit_opts(rec &TransitRecorder) TransitLoggerOptions {
	mut o := TransitLoggerOptions{}
	o.logger = fn [rec] (level string, message string, data ?Dyn) {
		unsafe {
			rec.on_log(level, message, data)
		}
	}
	o.writer = fn [rec] (path string, data string) {
		unsafe {
			rec.on_write(path, data)
		}
	}
	o.clock = fixed_clock()
	return o
}

fn transit_payload() Dyn {
	mut m := map[string]Dyn{}
	m['sender'] = Dyn('node-1')
	m['action'] = Dyn('math.add')
	m['params'] = Dyn(map[string]Dyn{'id': Dyn(1)})
	return Dyn(m)
}

fn transit_next(packet Packet) !AnyValue {
	return any_value(Dyn('sent'))
}

fn transit_next_msg(cmd string, packet Packet) !AnyValue {
	return any_value(Dyn('handled'))
}

// ---- тесты ----

fn test_transit_logger_logs_send() {
	mut rec := &TransitRecorder{}
	l := new_transit_logger(transit_opts(rec))
	publish := l.wrap_publish(transit_next)

	pkt := new_packet(packet_type_request, 'node-2', transit_payload())
	res := publish(pkt) or {
		panic(err)
		return
	}
	assert res.value as string == 'sent'
	assert rec.messages.len == 1
	assert rec.messages[0] == "=> Send REQ packet to 'node-2' (action: 'math.add')"
	assert rec.levels == ['info']
}

fn test_transit_logger_send_to_all_nodes() {
	mut rec := &TransitRecorder{}
	l := new_transit_logger(transit_opts(rec))
	publish := l.wrap_publish(transit_next)

	pkt := new_packet(packet_type_event, '', Dyn(map[string]Dyn{}))
	publish(pkt) or { panic(err) }
	assert rec.messages[0] == "=> Send EVENT packet to '<all nodes>'"
}

fn test_transit_logger_logs_receive() {
	mut rec := &TransitRecorder{}
	l := new_transit_logger(transit_opts(rec))
	handle := l.wrap_message_handler(transit_next_msg)

	pkt := new_packet(packet_type_request, '', transit_payload())
	res := handle(packet_type_request, pkt) or {
		panic(err)
		return
	}
	assert res.value as string == 'handled'
	assert rec.messages[0] == "<= Receive REQ packet from 'node-1' (action: 'math.add')"
}

fn test_transit_logger_packet_filter() {
	mut rec := &TransitRecorder{}
	l := new_transit_logger(transit_opts(rec))
	publish := l.wrap_publish(transit_next)

	pkt := new_packet(packet_type_heartbeat, '', Dyn(map[string]Dyn{}))
	publish(pkt) or { panic(err) }
	assert rec.messages.len == 0

	// Свой фильтр: HEARTBEAT пропускается, REQ — нет.
	mut opts := transit_opts(rec)
	opts.packet_filter = []string{}
	l2 := new_transit_logger(opts)
	publish2 := l2.wrap_publish(transit_next)
	publish2(pkt) or { panic(err) }
	assert rec.messages.len == 1
}

fn test_transit_logger_logs_packet_data() {
	mut rec := &TransitRecorder{}
	mut opts := transit_opts(rec)
	opts.log_packet_data = true
	l := new_transit_logger(opts)
	publish := l.wrap_publish(transit_next)

	publish(new_packet(packet_type_request, 'node-2', transit_payload())) or { panic(err) }
	assert rec.messages.len == 1
	// payload передан вторым аргументом sink'а
	assert rec.data[0].contains('"action":"math.add"')
	assert rec.data[0].contains('"sender":"node-1"')
}

fn test_transit_logger_truncates_long_payload() {
	mut rec := &TransitRecorder{}
	mut opts := transit_opts(rec)
	opts.log_packet_data = true
	opts.max_payload_length = 20
	l := new_transit_logger(opts)
	publish := l.wrap_publish(transit_next)

	mut big := map[string]Dyn{}
	big['text'] = Dyn('x'.repeat(200))
	publish(new_packet(packet_type_request, 'node-2', Dyn(big))) or { panic(err) }
	assert rec.data[0].contains('…(truncated,')
	assert rec.data[0].len < 120
}

fn test_transit_logger_writes_files() {
	mut rec := &TransitRecorder{}
	mut opts := transit_opts(rec)
	opts.folder = '/tmp/transit-logs'
	l := new_transit_logger(opts)
	l.created(Dyn(map[string]Dyn{'nodeID': Dyn('node-1')}))
	assert l.target_folder == '/tmp/transit-logs/node-1'

	publish := l.wrap_publish(transit_next)
	publish(new_packet(packet_type_request, 'node-2', transit_payload())) or { panic(err) }

	assert '1700000000000-send-REQ-to-node-2.json' in rec.files
	assert rec.files['1700000000000-send-REQ-to-node-2.json'].contains('"action":"math.add"')

	handle := l.wrap_message_handler(transit_next_msg)
	handle(packet_type_event, new_packet(packet_type_event, '', transit_payload())) or {
		panic(err)
	}
	assert '1700000000000-receive-EVENT-from-node-1.json' in rec.files
}

fn test_transit_logger_send_to_all_file_name() {
	mut rec := &TransitRecorder{}
	mut opts := transit_opts(rec)
	opts.folder = '/tmp/transit-logs'
	l := new_transit_logger(opts)
	l.created(Dyn(map[string]Dyn{'nodeID': Dyn('n1')}))
	publish := l.wrap_publish(transit_next)
	publish(new_packet(packet_type_event, '', Dyn(map[string]Dyn{}))) or { panic(err) }
	assert '1700000000000-send-EVENT-to-all.json' in rec.files
}

fn test_transit_logger_created_sets_node_and_folder() {
	mut rec := &TransitRecorder{}
	mut opts := transit_opts(rec)
	opts.folder = '/tmp/transit-logs-created'
	m := transit_logger_middleware(opts)
	m.created(Dyn(map[string]Dyn{'node_id': Dyn('abc')}))
	assert m.inner.node_id == 'abc'
	assert m.inner.target_folder == '/tmp/transit-logs-created/abc'
}

fn test_transit_logger_colors() {
	mut rec := &TransitRecorder{}
	mut opts := transit_opts(rec)
	opts.colors_enabled = true
	opts.send_color = 'yellow'
	opts.receive_color = 'cyan'
	l := new_transit_logger(opts)
	l.wrap_publish(transit_next)(new_packet(packet_type_request, 'node-2',
		Dyn(map[string]Dyn{}))) or { panic(err) }
	assert rec.messages[0].starts_with('\x1b[33m=> Send REQ')
	assert rec.messages[0].ends_with('\x1b[0m')

	l.wrap_message_handler(transit_next_msg)(packet_type_request, new_packet(packet_type_request,
		'', transit_payload())) or { panic(err) }
	assert rec.messages[1].starts_with('\x1b[36m<= Receive REQ')
}

@[heap]
struct CallCounter {
mut:
	n int
}

fn test_transit_logger_next_always_called() {
	// next вызывается и при фильтре, и при выключенном логгере, и при ошибке.
	mut rec := &TransitRecorder{}
	mut opts := transit_opts(rec)
	opts.log_level = ''
	l := new_transit_logger(opts)
	counter := &CallCounter{}
	next := fn [counter] (packet Packet) !AnyValue {
		unsafe {
			counter.n++
		}
		return any_value(Dyn('ok'))
	}
	res := l.wrap_publish(next)(new_packet(packet_type_request, 'n2',
		Dyn(map[string]Dyn{}))) or { panic(err) }
	assert res.value as string == 'ok'
	assert counter.n == 1
	assert rec.messages.len == 0

	failing := fn (packet Packet) !AnyValue {
		return error('transport down')
	}
	l.wrap_publish(failing)(new_packet(packet_type_request, 'n2', Dyn(map[string]Dyn{}))) or {
		assert err.msg() == 'transport down'
		return
	}
	assert false
}

fn test_transit_logger_hooks_and_helpers() {
	hooks := transit_logger_hooks(TransitLoggerOptions{})
	assert hooks.name == 'TransitLogger'
	assert hooks.created != none
	assert hooks.local_action == none

	l := new_transit_logger(TransitLoggerOptions{})
	assert l.is_filtered('HEARTBEAT')
	assert !l.is_filtered('REQ')
	assert transit_logger_slug('<all nodes>') == 'all'
	assert transit_logger_slug('node-1') == 'node-1'
	assert transit_logger_sender(transit_payload()) == 'node-1'
	assert transit_logger_action(transit_payload()) or { '' } == 'math.add'
	assert transit_logger_json(Dyn(map[string]Dyn{'a': Dyn(1)})) == '{"a":1}'
}
