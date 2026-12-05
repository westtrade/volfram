module volfram

// Тесты `middlewares_debugging_action_logger.v`
// (порт `src/middlewares/debugging/action-logger.js`).

// ---- запись логов и файлов ----

@[heap]
struct LogRecorder {
mut:
	levels   []string
	messages []string
	data     []string
	files    map[string]string
}

fn (mut r LogRecorder) on_log(level string, message string, data ?Dyn) {
	r.levels << level
	r.messages << message
	if d := data {
		r.data << json_encode_any(safety_object(d))
	} else {
		r.data << '<none>'
	}
}

fn (mut r LogRecorder) on_write(path string, data string) {
	r.files[path.all_after_last('/')] = data
}

fn (r &LogRecorder) last() string {
	if r.messages.len == 0 {
		return ''
	}
	return r.messages[r.messages.len - 1]
}

fn (r &LogRecorder) data_at(i int) string {
	if i >= r.data.len {
		return ''
	}
	return r.data[i]
}

// fixed_clock — подменяемые часы: время совпадает с ожидаемым в имени файла.
fn fixed_clock() MwClock {
	return fn () i64 {
		return 1700000000000
	}
}

fn ok_action(_ Dyn, _ ?Dyn, _ Dyn) !AnyValue {
	return any_value(Dyn('ok'))
}

fn fail_action(_ Dyn, _ ?Dyn, _ Dyn) !AnyValue {
	return IError(moleculer_error('Something went wrong', 500, 'TEST_ERROR',
		map[string]Dyn{}))
}

fn params_of(opts ActionLoggerOptions, rec &LogRecorder) ActionLoggerOptions {
	mut o := opts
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

fn test_action_logger_logs_request_and_response() {
	mut rec := &LogRecorder{}
	opts := params_of(ActionLoggerOptions{}, rec)
	l := new_action_logger(opts)
	call := l.wrap_call(ok_action)

	res := call(Dyn('test.ok'), Dyn(map[string]Dyn{}), Dyn(map[string]Dyn{})) or {
		panic(err)
	}

	// JS: "Calling 'test.ok'." и "Response for 'test.ok' is received."
	assert rec.messages.len == 2
	assert rec.messages[0] == "Calling 'test.ok'."
	assert rec.messages[1] == "Response for 'test.ok' is received."
	assert rec.levels == ['info', 'info']
	assert res.value as string == 'ok'
	// Данные ответа не логируются, пока не включён `log_response`.
	assert rec.data_at(1) == '<none>'
}

fn test_action_logger_logs_params_and_response() {
	mut rec := &LogRecorder{}
	opts := params_of(ActionLoggerOptions{
		log_params:   true
		log_response: true
	}, rec)
	l := new_action_logger(opts)
	call := l.wrap_call(ok_action)

	params := map[string]Dyn{
		'id':   Dyn(5)
		'name': Dyn('John')
	}
	call(Dyn('test.ok'), Dyn(params), Dyn(map[string]Dyn{})) or { panic(err) }

	assert rec.messages[0] == "Calling 'test.ok' with params:"
	assert rec.data_at(0) == '{"id":5,"name":"John"}'
	assert rec.messages[1] == "Response for 'test.ok' is received:"
	assert rec.data_at(1) == '"ok"'
}

fn test_action_logger_logs_meta() {
	mut rec := &LogRecorder{}
	opts := params_of(ActionLoggerOptions{
		log_meta: true
	}, rec)
	l := new_action_logger(opts)
	call := l.wrap_call(ok_action)

	mut opts_map := map[string]Dyn{}
	opts_map['meta'] = Dyn(map[string]Dyn{
		'user': Dyn('bob')
	})
	call(Dyn('test.ok'), none, Dyn(opts_map)) or { panic(err) }

	assert rec.messages.len == 3
	assert rec.messages[1] == 'Meta:'
	assert rec.data_at(1) == '{"user":"bob"}'
}

fn test_action_logger_logs_error() {
	mut rec := &LogRecorder{}
	opts := params_of(ActionLoggerOptions{}, rec)
	l := new_action_logger(opts)
	call := l.wrap_call(fail_action)

	call(Dyn('test.fail'), none, Dyn(map[string]Dyn{})) or {
		// JS: ошибка пробрасывается дальше после логирования.
		assert err.msg() == 'Something went wrong'
		// JS сначала логирует запрос, затем ошибку — два сообщения.
		assert rec.messages.len == 2
		assert rec.messages[0] == "Calling 'test.fail'."
		assert rec.messages[1] == "Error for 'test.fail' is received:"
		assert rec.data_at(1).contains('"code":500')
		return
	}
	assert false
}

fn test_action_logger_whitelist_filters_calls() {
	mut rec := &LogRecorder{}
	opts := params_of(ActionLoggerOptions{
		whitelist: ['$node.*']
	}, rec)
	l := new_action_logger(opts)
	call := l.wrap_call(ok_action)

	call(Dyn('test.ok'), none, Dyn(map[string]Dyn{})) or { panic(err) }
	assert rec.messages.len == 0

	call(Dyn('$node.health'), none, Dyn(map[string]Dyn{})) or { panic(err) }
	assert rec.messages.len == 2
	assert rec.messages[0] == "Calling '$node.health'."
}

fn test_action_logger_empty_whitelist_logs_nothing() {
	mut rec := &LogRecorder{}
	opts := params_of(ActionLoggerOptions{
		whitelist: []string{}
	}, rec)
	l := new_action_logger(opts)

	assert l.is_whitelisted('any.action') == false
	assert action_logger_middleware(ActionLoggerOptions{
		whitelist: []
	}).logger.is_whitelisted('any.action') == false
}

fn test_action_logger_writes_files() {
	mut rec := &LogRecorder{}
	mut o := ActionLoggerOptions{
		log_params:   true
		log_response: true
		folder:       '/tmp/volfram_action_logger'
	}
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
	mut l := new_action_logger(o)
	l.node_id = 'node-1'
	l.target_folder = '/tmp/volfram_action_logger/node-1'

	call := l.wrap_call(ok_action)
	call(Dyn('test.ok'), Dyn(map[string]Dyn{
		'id': Dyn(5)
	}), Dyn(map[string]Dyn{})) or { panic(err) }

	// JS: `<Date.now()>-call-<name>-request|response.json`.
	assert '1700000000000-call-test.ok-request.json' in rec.files
	assert '1700000000000-call-test.ok-response.json' in rec.files
	assert rec.files['1700000000000-call-test.ok-request.json'] == '{"id":5}'
	assert rec.files['1700000000000-call-test.ok-response.json'] == '"ok"'
}

fn test_action_logger_created_sets_node_and_folder() {
	mut o := ActionLoggerOptions{
		folder: '/tmp/volfram_action_logger_created'
	}
	mut l := new_action_logger(o)
	l.created(Dyn(map[string]Dyn{
		'nodeID': Dyn('node-7')
	}))

	assert l.node_id == 'node-7'
	// JS: `opts.folder + "/" + nodeID`.
	assert l.target_folder == '/tmp/volfram_action_logger_created/node-7'

	// Строка как nodeID тоже принимается (упрощение порта).
	mut l2 := new_action_logger(o)
	l2.created(Dyn('node-8'))
	assert l2.node_id == 'node-8'
}

fn test_action_logger_colors() {
	mut rec := &LogRecorder{}
	opts := params_of(ActionLoggerOptions{
		colors_enabled: true
	}, rec)
	l := new_action_logger(opts)
	call := l.wrap_call(ok_action)
	call(Dyn('test.ok'), none, Dyn(map[string]Dyn{})) or { panic(err) }

	// kleur: `yellow("Calling…")`, `cyan("Response…")`.
	assert rec.messages[0] == "\x1b[33mCalling 'test.ok'.\x1b[0m"
	assert rec.messages[1] == "\x1b[36mResponse for 'test.ok' is received.\x1b[0m"

	mut plain := &LogRecorder{}
	opts2 := params_of(ActionLoggerOptions{
		colors_enabled: false
	}, plain)
	l2 := new_action_logger(opts2)
	call2 := l2.wrap_call(ok_action)
	call2(Dyn('test.ok'), none, Dyn(map[string]Dyn{})) or { panic(err) }
	assert plain.messages[0] == "Calling 'test.ok'."
}

fn test_action_logger_json_and_name_helpers() {
	// JS: `JSON.stringify(undefined)` в шаблоне даёт `undefined`.
	assert action_logger_json(none) == '<undefined>'
	assert action_logger_json(Dyn('x')) == '"x"'
	assert action_logger_json(Dyn(7)) == '7'

	// JS: `isObject(actionName) ? actionName.action.name : actionName`.
	assert action_logger_name(Dyn('svc.act')) == 'svc.act'
	assert action_logger_name(Dyn(map[string]Dyn{
		'name': Dyn('svc.act')
	})) == 'svc.act'
	assert action_logger_name(Dyn(map[string]Dyn{
		'action': Dyn(map[string]Dyn{
			'name': Dyn('svc.inner')
		})
	})) == 'svc.inner'
	assert action_logger_name(Dyn(0)) == ''
}

fn test_action_logger_duration_and_request_id() {
	mut rec := &LogRecorder{}
	opts := params_of(ActionLoggerOptions{
		log_duration:   true
		log_request_id: true
	}, rec)
	l := new_action_logger(opts)
	call := l.wrap_call(ok_action)

	call(Dyn('test.ok'), none, Dyn(map[string]Dyn{
		'requestID': Dyn('req-1')
	})) or { panic(err) }

	assert rec.messages[0] == "Calling 'test.ok'."
	assert rec.messages[1] == 'RequestID: req-1'
	assert rec.messages[2].starts_with("Response for 'test.ok' is received. Duration: ")
	assert rec.messages[2].ends_with(' ms')
}
// case: unit/middlewares/debugging/action-logger.spec.js#01-should-register-hooks
fn test_action_logger_registers_created_and_call_hooks() {
	hooks := action_logger_hooks(ActionLoggerOptions{})
	assert hooks.created != none
	// JS: `call` — функция; в V это интерфейсный `wrap_call`.
	mw := action_logger_middleware(ActionLoggerOptions{})
	next := fn (action_name Dyn, params ?Dyn, opts Dyn) !AnyValue {
		return any_value(action_name)
	}
	wrapped := mw.wrap_call(next)
	assert wrapped != unsafe { nil }
}
