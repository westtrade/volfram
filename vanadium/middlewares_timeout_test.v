module vanadium

// Тесты порта `src/middlewares/timeout.js`:
//   * вызов без таймаута проходит насквозь;
//   * `action.timeout` попадает в `ctx.options.timeout`;
//   * при истечении дедлайна возвращается `RequestTimeoutError` (+ лог и
//     метрика), а не исходный результат;
//   * `poll(now)` помечает просроченный вызов, и обёртка отдаёт ошибку даже
//     если обработчик успел вернуть значение;
//   * `TimeoutError` изнутри превращается в `RequestTimeoutError`, прочие
//     ошибки не подменяются;
//   * `timeout <= 0` отключает таймер, значение брокера используется, когда у
//     действия таймаута нет;
//   * `created()` помечает регистрацию метрики, описание метрики — как в JS.

@[heap]
struct TimeoutTestClock {
mut:
	now i64
}

fn (c &TimeoutTestClock) now_ms() i64 {
	return c.now
}

// timeout_test_advance — сдвиг тестовых часов (мутация через `unsafe`: у
// `&`-параметра V 0.5.2 в составе пакета запрещает присваивание полям).
fn timeout_test_advance(c &TimeoutTestClock, ms i64) {
	unsafe {
		c.now += ms
	}
}

// TimeoutTestRecorder — записывает лог и инкременты метрик.
@[heap]
struct TimeoutTestRecorder {
mut:
	logs    []string
	metas   []map[string]Dyn
	metrics []string
}

fn (r &TimeoutTestRecorder) log(message string, meta map[string]Dyn) {
	unsafe {
		r.logs << message
		r.metas << meta.clone()
	}
}

fn (r &TimeoutTestRecorder) metric(name string, labels map[string]Dyn, value f64) {
	_ = labels
	_ = value
	unsafe {
		r.metrics << name
	}
}

// timeout_test_state — состояние middleware с хуками и часами.
fn timeout_test_state(r &TimeoutTestRecorder, clock MwClock, default_timeout i64) &TimeoutMiddleware {
	return &TimeoutMiddleware{
		default_timeout: default_timeout
		clock:           clock
		logger:          r.log
		metrics:         r.metric
	}
}

fn timeout_test_ctx(timeout ?i64) &Context {
	mut opts := CallingOptions{}
	opts.timeout = timeout
	return &Context{
		id:         'ctx-1'
		node_id:    'node-1'
		request_id: 'req-1'
		params:     Dyn(0)
		options:    opts
	}
}

fn timeout_test_action(timeout i64, has_timeout bool) Dyn {
	mut m := map[string]Dyn{}
	m['name'] = Dyn('posts.find')
	m['service'] = Dyn(map[string]Dyn{'fullName': Dyn('posts')})
	if has_timeout {
		m['timeout'] = Dyn(timeout)
	}
	return Dyn(m)
}

fn timeout_test_ok() ActionHandler {
	return fn (ctx &Context) !AnyValue {
		return any_value(Dyn('ok'))
	}
}

// timeout_test_slow — обработчик «работал дольше таймаута»: сдвигает часы.
fn timeout_test_slow(c &TimeoutTestClock, ms i64) ActionHandler {
	return fn [c, ms] (ctx &Context) !AnyValue {
		timeout_test_advance(c, ms)
		return any_value(Dyn('late'))
	}
}

// timeout_test_polling — обработчик сам «тикает» таймером, пока выполняется.
fn timeout_test_polling(c &TimeoutTestClock, state &TimeoutMiddleware, ms i64) ActionHandler {
	return fn [c, state, ms] (ctx &Context) !AnyValue {
		timeout_test_advance(c, ms)
		state.poll(c.now)
		return any_value(Dyn('late'))
	}
}

fn test_timeout_fast_call_passes_through() {
	c := &TimeoutTestClock{}
	r := &TimeoutTestRecorder{}
	state := timeout_test_state(r, c.now_ms, 1000)
	mw := timeout_middleware_from(state)
	handler := mw.wrap_local_action(timeout_test_ok(), timeout_test_action(500, true))
	ctx := timeout_test_ctx(none)
	res := handler(ctx) or {
		assert false, 'unexpected error: ${err}'
		return
	}
	assert as_string(res.value) == 'ok'
	assert state.pending() == 0
}

fn test_timeout_action_timeout_goes_to_context() {
	c := &TimeoutTestClock{}
	r := &TimeoutTestRecorder{}
	state := timeout_test_state(r, c.now_ms, 1000)
	mw := timeout_middleware_from(state)
	handler := mw.wrap_local_action(timeout_test_ok(), timeout_test_action(250, true))
	ctx := timeout_test_ctx(none)
	handler(ctx) or { assert false, 'unexpected error: ${err}' }
	assert ctx.options.timeout? == 250
	assert ctx.start_hr_time == 0 || ctx.start_hr_time > 0
}

fn test_timeout_expires_by_clock() {
	c := &TimeoutTestClock{}
	r := &TimeoutTestRecorder{}
	state := timeout_test_state(r, c.now_ms, 1000)
	mw := timeout_middleware_from(state)
	handler := mw.wrap_local_action(timeout_test_slow(c, 150), timeout_test_action(100, true))
	ctx := timeout_test_ctx(none)
	handler(ctx) or {
		assert err is MoleculerError
		e := err as MoleculerError
		assert e.name == 'RequestTimeoutError'
		assert e.error_code == 504
		assert e.typ == 'REQUEST_TIMEOUT'
		assert e.message.contains("posts.find")
		assert state.pending() == 0
		assert r.logs.len == 1
		assert r.metrics.len == 1
		assert r.metrics[0] == moleculer_request_timeout_total
		assert as_int(r.metas[0]['timeout'] or { Dyn(0) }) == 100
		return
	}
	assert false, 'expected RequestTimeoutError'
}

fn test_timeout_poll_marks_expired_call() {
	c := &TimeoutTestClock{}
	r := &TimeoutTestRecorder{}
	state := timeout_test_state(r, c.now_ms, 1000)
	mw := timeout_middleware_from(state)
	handler := mw.wrap_local_action(timeout_test_polling(c, state, 200), timeout_test_action(100, true))
	ctx := timeout_test_ctx(none)
	handler(ctx) or {
		assert err is MoleculerError
		e := err as MoleculerError
		assert e.name == 'RequestTimeoutError'
		assert state.pending() == 0
		return
	}
	assert false, 'expected RequestTimeoutError after poll'
}

fn test_timeout_poll_returns_expired_once() {
	c := &TimeoutTestClock{}
	r := &TimeoutTestRecorder{}
	state := timeout_test_state(r, c.now_ms, 1000)
	key := state.begin(timeout_test_ctx(none), timeout_test_action(100, true), 100)
	assert key == 0
	expired := state.poll(c.now + 150)
	assert expired.len == 1
	assert expired[0].action == 'posts.find'
	assert expired[0].service == 'posts'
	assert state.expired_count() == 1
	again := state.poll(c.now + 200)
	assert again.len == 0
}

fn test_timeout_converts_inner_timeout_error() {
	c := &TimeoutTestClock{}
	r := &TimeoutTestRecorder{}
	state := timeout_test_state(r, c.now_ms, 1000)
	mw := timeout_middleware_from(state)
	inner := fn (ctx &Context) !AnyValue {
		return IError(timeout_error('inner timeout'))
	}
	handler := mw.wrap_local_action(inner, timeout_test_action(100, true))
	ctx := timeout_test_ctx(none)
	handler(ctx) or {
		assert err is MoleculerError
		e := err as MoleculerError
		assert e.name == 'RequestTimeoutError'
		return
	}
	assert false, 'expected RequestTimeoutError'
}

fn test_timeout_keeps_other_errors() {
	c := &TimeoutTestClock{}
	r := &TimeoutTestRecorder{}
	state := timeout_test_state(r, c.now_ms, 1000)
	mw := timeout_middleware_from(state)
	inner := fn (ctx &Context) !AnyValue {
		return IError(moleculer_error('boom', 400, 'BAD_REQUEST', map[string]Dyn{}))
	}
	handler := mw.wrap_local_action(inner, timeout_test_action(100, true))
	ctx := timeout_test_ctx(none)
	handler(ctx) or {
		assert err is MoleculerError
		e := err as MoleculerError
		assert e.name == 'MoleculerError'
		assert e.error_code == 400
		assert r.logs.len == 0
		assert r.metrics.len == 0
		return
	}
	assert false, 'expected original error'
}

fn test_timeout_zero_disables_timer() {
	c := &TimeoutTestClock{}
	r := &TimeoutTestRecorder{}
	state := timeout_test_state(r, c.now_ms, 1000)
	mw := timeout_middleware_from(state)
	handler := mw.wrap_local_action(timeout_test_ok(), timeout_test_action(0, true))
	ctx := timeout_test_ctx(none)
	handler(ctx) or { assert false, 'unexpected error: ${err}' }
	assert state.pending() == 0
	assert ctx.options.timeout? == 0
}

fn test_timeout_uses_default_when_action_has_none() {
	c := &TimeoutTestClock{}
	r := &TimeoutTestRecorder{}
	state := timeout_test_state(r, c.now_ms, 100)
	mw := timeout_middleware_from(state)
	handler := mw.wrap_local_action(timeout_test_slow(c, 150), timeout_test_action(0, false))
	ctx := timeout_test_ctx(none)
	handler(ctx) or {
		assert err is MoleculerError
		assert (err as MoleculerError).name == 'RequestTimeoutError'
		return
	}
	assert false, 'expected RequestTimeoutError from default timeout'
}

fn test_timeout_remote_action_wraps_too() {
	c := &TimeoutTestClock{}
	r := &TimeoutTestRecorder{}
	state := timeout_test_state(r, c.now_ms, 100)
	mw := timeout_middleware_from(state)
	handler := mw.wrap_remote_action(timeout_test_slow(c, 150), timeout_test_action(0, false))
	ctx := timeout_test_ctx(none)
	handler(ctx) or {
		assert err is MoleculerError
		assert (err as MoleculerError).name == 'RequestTimeoutError'
		return
	}
	assert false, 'expected RequestTimeoutError from remote action'
}

fn test_timeout_created_marks_registration() {
	c := &TimeoutTestClock{}
	r := &TimeoutTestRecorder{}
	state := timeout_test_state(r, c.now_ms, 0)
	mw := timeout_middleware_from(state)
	assert !state.registration()
	mw.created(Dyn(0)) or { assert false, 'created failed: ${err}' }
	assert state.registration()
	reg := timeout_metric_registration()
	assert reg.name == moleculer_request_timeout_total
	assert reg.typ == 'counter'
	assert reg.label_names.len == 2
	assert reg.label_names[0] == 'service'
	assert reg.label_names[1] == 'action'
	assert reg.description == 'Number of timed out requests'
}
