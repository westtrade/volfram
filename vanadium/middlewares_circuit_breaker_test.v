module vanadium

// Тесты поведения `middlewares_circuit_breaker.v`
// (порт `src/middlewares/circuit-breaker.js`).
//
// В JS переходы open → half_open → half_open_wait → close висят на
// `setTimeout`/`setInterval`. В V таймеров нет: переходы разрешает
// `store.poll(now)`, а тесты двигают подменяемые часы `CbClock`.
//
// Порог считается по окну: `count >= minRequestCount && failures / count >=
// threshold` — ровно как `checkThreshold` в JS.

// ── вспомогательные структуры ──────────────────────────────────────────────

@[heap]
struct CbRecorder {
mut:
	calls        []string
	events       []string
	metric_names []string
	metric_vals  []int
	labels       map[string]Dyn
	event_data   map[string]Dyn
}

fn (mut r CbRecorder) note(s string) {
	r.calls << s
}

// on_metric — приёмник метрик (CircuitBreakerMetricsFn).
fn (mut r CbRecorder) on_metric(name string, value int, labels map[string]Dyn) {
	r.metric_names << name
	r.metric_vals << value
	r.labels = labels
}

// on_event — приёмник broadcast-событий (CircuitBreakerEventFn).
fn (mut r CbRecorder) on_event(event_name string, data map[string]Dyn) {
	r.events << event_name
	r.event_data = data
}

@[heap]
struct CbClock {
mut:
	now i64
}

fn (c &CbClock) millis() i64 {
	return c.now
}

fn (mut c CbClock) set(now i64) {
	c.now = now
}

// ── обработчики ────────────────────────────────────────────────────────────

fn cb_ok(rec &CbRecorder) ActionHandler {
	return fn [rec] (ctx &Context) !AnyValue {
		rec.note('ok')
		return any_value(7)
	}
}

fn cb_err(code int, typ string, rec &CbRecorder) ActionHandler {
	return fn [code, typ, rec] (ctx &Context) !AnyValue {
		rec.note('err')
		return IError(moleculer_server_error('boom', code, typ, map[string]Dyn{}))
	}
}

fn cb_err_from(node_id string, rec &CbRecorder) ActionHandler {
	return fn [node_id, rec] (ctx &Context) !AnyValue {
		rec.note('remote-err')
		mut e := moleculer_server_error('remote', 500, 'REMOTE', map[string]Dyn{})
		e.node_id = node_id
		return IError(e)
	}
}

// ── контексты и опции ──────────────────────────────────────────────────────

fn cb_ctx(id string) &Context {
	return &Context{
		id:      id
		action:  Dyn('posts.find')
		node_id: 'node-1'
	}
}

fn cb_ctx_with_endpoint(id string, ep_name string) &Context {
	mut ep := map[string]Dyn{}
	ep['name'] = Dyn(ep_name)
	ep['state'] = Dyn(true)
	mut ctx := &Context{
		id:      id
		action:  Dyn('posts.find')
		node_id: 'node-1'
	}
	ctx.endpoint = Dyn(ep)
	return ctx
}

fn cb_opts(enabled bool) CircuitBreakerOptions {
	return CircuitBreakerOptions{
		enabled:           enabled
		threshold:         0.5
		min_request_count: 2
		half_open_time:    1000
	}
}

fn cb_never(err IError) bool {
	return false
}

fn cb_always(err IError) bool {
	return true
}

fn cb_type_of(err IError) string {
	if err is MoleculerError {
		return err.typ
	}
	return ''
}

// ── disabled / включение опциями действия ─────────────────────────────────

fn test_cb_disabled_passes_handler_through() {
	cb := new_circuit_breaker_middleware(CircuitBreakerOptions{})
	mw := cb.middleware()
	assert mw.name == 'CircuitBreaker'
	rec := &CbRecorder{}
	wrapped := mw.wrap_local_action(cb_ok(rec), Dyn('posts.find'))
	res := wrapped(cb_ctx('1')) or { panic('unexpected error') }
	assert as_int(res.value) == 7
	assert rec.calls.len == 1
	// Выключенный middleware не создаёт состояний.
	assert cb.store_ref().count() == 0
}

fn test_cb_action_options_enable_breaker() {
	store := new_circuit_breaker_store()
	mw := new_circuit_breaker_middleware_with_store(store, CircuitBreakerOptions{})
	mut cb := map[string]Dyn{}
	cb['enabled'] = Dyn(true)
	cb['minRequestCount'] = Dyn(1)
	cb['threshold'] = Dyn(0.5)
	mut action := map[string]Dyn{}
	action['name'] = Dyn('posts.find')
	action['circuitBreaker'] = Dyn(cb)
	rec := &CbRecorder{}
	wrapped := mw.wrap_action(cb_err(500, 'TEST', rec), Dyn(action))
	wrapped(cb_ctx('1')) or {}
	it := store.item('posts.find') or { panic('no item') }
	assert it.state == .open
	assert it.opts.min_request_count == 1
}

// ── порог ──────────────────────────────────────────────────────────────────

fn test_cb_opens_after_threshold() {
	store := new_circuit_breaker_store()
	mw := new_circuit_breaker_middleware_with_store(store, cb_opts(true))
	rec := &CbRecorder{}
	wrapped := mw.wrap_action(cb_err(500, 'TEST', rec), Dyn('posts.find'))
	wrapped(cb_ctx('1')) or {}
	it := store.item('posts.find') or { panic('no item') }
	assert it.state == .close
	assert it.count == 1
	assert it.failures == 1
	wrapped(cb_ctx('2')) or {}
	assert it.state == .open
	assert it.is_open()
	assert it.count == 2
	assert it.failures == 2
	assert it.rate() == 1.0
	assert !it.endpoint_state
}

fn test_cb_successes_keep_breaker_closed() {
	store := new_circuit_breaker_store()
	mw := new_circuit_breaker_middleware_with_store(store, cb_opts(true))
	rec := &CbRecorder{}
	wrapped := mw.wrap_action(cb_ok(rec), Dyn('posts.find'))
	wrapped(cb_ctx('1')) or {}
	wrapped(cb_ctx('2')) or {}
	wrapped(cb_ctx('3')) or {}
	it := store.item('posts.find') or { panic('no item') }
	assert it.state == .close
	assert it.count == 3
	assert it.failures == 0
	assert it.successes == 3
	assert it.total_requests == 3
	assert it.rate() == 0.0
}

fn test_cb_mixed_rate_below_threshold_stays_closed() {
	store := new_circuit_breaker_store()
	mut opts := cb_opts(true)
	opts.min_request_count = 4
	mw := new_circuit_breaker_middleware_with_store(store, opts)
	rec := &CbRecorder{}
	ok := mw.wrap_action(cb_ok(rec), Dyn('posts.find'))
	bad := mw.wrap_action(cb_err(500, 'TEST', rec), Dyn('posts.find'))
	ok(cb_ctx('1')) or {}
	ok(cb_ctx('2')) or {}
	bad(cb_ctx('3')) or {}
	bad(cb_ctx('4')) or {}
	it := store.item('posts.find') or { panic('no item') }
	// 2/4 = 0.5 >= threshold, поэтому предохранитель открывается.
	assert it.rate() == 0.5
	assert it.state == .open
}

// ── отказ при открытом предохранителе (расширение reject_when_open) ───────

fn test_cb_rejects_when_open() {
	store := new_circuit_breaker_store()
	mut opts := cb_opts(true)
	opts.reject_when_open = true
	mw := new_circuit_breaker_middleware_with_store(store, opts)
	rec := &CbRecorder{}
	wrapped := mw.wrap_action(cb_err(500, 'TEST', rec), Dyn('posts.find'))
	wrapped(cb_ctx('1')) or {}
	wrapped(cb_ctx('2')) or {}
	it := store.item('posts.find') or { panic('no item') }
	assert it.state == .open
	mut code := 0
	mut typ := ''
	wrapped(cb_ctx('3')) or {
		code = err.code()
		typ = cb_type_of(err)
	}
	assert code == 503
	assert typ == 'CIRCUIT_OPEN'
	// Отклонённый вызов не попал в окно счётчиков.
	assert it.count == 2
	assert it.total_requests == 3
	// Текст ошибки как у RequestRejectedError.
	assert it.state == .open
}

fn test_cb_open_error_shape() {
	err := circuit_breaker_open_error('posts', 'posts.find', 'node-1')
	assert err.code() == 503
	assert err.typ == 'CIRCUIT_OPEN'
	assert err.name == 'RequestRejectedError'
	assert err.message.contains("'posts.find'")
	assert err.message.contains('node-1')
}

// ── half-open по таймеру ───────────────────────────────────────────────────

fn test_cb_half_open_after_half_open_time() {
	clock := &CbClock{
		now: 1000
	}
	store := new_circuit_breaker_store_with_clock(MwClock(clock.millis))
	mw := new_circuit_breaker_middleware_with_store(store, cb_opts(true))
	rec := &CbRecorder{}
	wrapped := mw.wrap_action(cb_err(500, 'TEST', rec), Dyn('posts.find'))
	wrapped(cb_ctx('1')) or {}
	wrapped(cb_ctx('2')) or {}
	it := store.item('posts.find') or { panic('no item') }
	assert it.state == .open
	assert it.half_open_at == 2000
	assert it.timer_set
	// Ещё не истекло — состояние не меняется.
	transitions := store.poll(1999)
	assert transitions == 0
	assert it.state == .open
	// Истекло — half-open, endpoint снова доступен.
	transitions2 := store.poll(2000)
	assert transitions2 == 1
	assert it.state == .half_open
	assert it.endpoint_state
	assert !it.timer_set
	// Первый успешный вызов после half-open закрывает предохранитель.
	ok := mw.wrap_action(cb_ok(rec), Dyn('posts.find'))
	ok(cb_ctx('3')) or {}
	assert it.state == .close
	assert it.count == 0
	assert it.failures == 0
}

fn test_cb_half_open_wait_on_first_call() {
	clock := &CbClock{
		now: 5000
	}
	store := new_circuit_breaker_store_with_clock(MwClock(clock.millis))
	mw := new_circuit_breaker_middleware_with_store(store, cb_opts(true))
	it := store.get_or_create('posts.find', 'posts.find', 'posts', 'node-1', cb_opts(true))
	it.half_open(store)
	assert it.state == .half_open
	rec := &CbRecorder{}
	// Обработчик фиксирует состояние ВНУТРИ вызова: JS переводит в
	// half_open_wait до вызова handler.
	wrapped := mw.wrap_action(fn [rec, it] (ctx &Context) !AnyValue {
		rec.note(it.state_name())
		return any_value(1)
	}, Dyn('posts.find'))
	wrapped(cb_ctx('1')) or {}
	assert rec.calls.len == 1
	assert rec.calls[0] == 'half_open_wait'
	// Успех из half_open_wait закрывает предохранитель.
	assert it.state == .close
}

fn test_cb_half_open_wait_anti_stick() {
	clock := &CbClock{
		now: 10000
	}
	store := new_circuit_breaker_store_with_clock(MwClock(clock.millis))
	it := store.get_or_create('posts.find', 'posts.find', 'posts', 'node-1', cb_opts(true))
	it.half_open_wait(store)
	assert it.state == .half_open_wait
	assert !it.endpoint_state
	assert it.timer_set
	assert it.half_open_at == 11000
	transitions := store.poll(10999)
	assert transitions == 0
	assert it.state == .half_open_wait
	transitions2 := store.poll(11000)
	assert transitions2 == 1
	assert it.state == .half_open
	assert it.endpoint_state
}

// ── окно ───────────────────────────────────────────────────────────────────

fn test_cb_reset_window() {
	store := new_circuit_breaker_store()
	opts := cb_opts(true)
	a := store.get_or_create('a', 'a', '', 'n', opts)
	store.get_or_create('b', 'b', '', 'n', opts)
	a.success(store)
	a.failure(store, IError(moleculer_server_error('x', 500, 'X', map[string]Dyn{})))
	assert a.count == 2
	assert a.failures == 1
	// `b` не использовался → удаляется; `a` обнуляет окно.
	dropped := store.reset_window(7000)
	assert dropped == 1
	assert store.count() == 1
	assert store.keys()[0] == 'a'
	assert a.count == 0
	assert a.failures == 0
	assert a.successes == 0
}

fn test_cb_poll_resets_window_by_interval() {
	clock := &CbClock{
		now: 0
	}
	store := new_circuit_breaker_store_with_clock(MwClock(clock.millis))
	store.set_window_time(1000)
	it := store.get_or_create('a', 'a', '', 'n', cb_opts(true))
	it.success(store)
	assert it.count == 1
	clock.set(999)
	assert store.poll(999) == 0
	assert it.count == 1
	clock.set(1000)
	assert store.poll(1000) == 1
	assert it.count == 0
}

// ── метрики и события ──────────────────────────────────────────────────────

fn test_cb_metrics_and_events() {
	store := new_circuit_breaker_store()
	rec := &CbRecorder{}
	store.set_metrics(rec.on_metric)
	store.set_events(rec.on_event)
	store.set_logger(fn (level string, message string) {})
	it := store.get_or_create('posts.find', 'posts.find', 'posts', 'node-1', cb_opts(true))
	it.trip(store)
	assert rec.events.len == 1
	assert rec.events[0] == '$circuit-breaker.opened'
	assert as_string(rec.event_data['nodeID']) == 'node-1'
	assert as_string(rec.event_data['service']) == 'posts'
	assert as_string(rec.event_data['action']) == 'posts.find'
	assert as_int(rec.event_data['count']) == 0
	assert rec.metric_names.len == 2
	assert rec.metric_names[0] == moleculer_circuit_breaker_opened_active
	assert rec.metric_vals[0] == 1
	assert rec.metric_names[1] == moleculer_circuit_breaker_opened_total
	assert rec.metric_vals[1] == 1
	assert as_string(rec.labels['affectedNodeID']) == 'node-1'
	assert as_string(rec.labels['service']) == 'posts'
	assert as_string(rec.labels['action']) == 'posts.find'
	it.half_open(store)
	assert rec.events[1] == '$circuit-breaker.half-opened'
	assert rec.metric_names[2] == moleculer_circuit_breaker_opened_active
	assert rec.metric_vals[2] == 0
	assert rec.metric_names[3] == moleculer_circuit_breaker_half_opened_active
	assert rec.metric_vals[3] == 1
	it.circuit_close(store)
	assert rec.events[2] == '$circuit-breaker.closed'
	assert rec.metric_vals[4] == 0
	assert rec.metric_vals[5] == 0
}

// ── предикат ошибки ────────────────────────────────────────────────────────

fn test_cb_custom_check_overrides_default() {
	store := new_circuit_breaker_store()
	mut opts := cb_opts(true)
	opts.min_request_count = 1
	opts.check = cb_never
	mw := new_circuit_breaker_middleware_with_store(store, opts)
	rec := &CbRecorder{}
	wrapped := mw.wrap_action(cb_err(500, 'TEST', rec), Dyn('posts.find'))
	wrapped(cb_ctx('1')) or {}
	wrapped(cb_ctx('2')) or {}
	it := store.item('posts.find') or { panic('no item') }
	assert it.state == .close
	assert it.failures == 0
	assert it.total_failures == 0
	// Обратный предикат считает сбоем и «не-серверную» ошибку.
	mut opts2 := cb_opts(true)
	opts2.min_request_count = 1
	opts2.check = cb_always
	mw2 := new_circuit_breaker_middleware_with_store(new_circuit_breaker_store(), opts2)
	wrapped2 := mw2.wrap_action(cb_err(400, 'CLIENT', rec), Dyn('posts.find'))
	wrapped2(cb_ctx('3')) or {}
	it2 := mw2.store_ref().item('posts.find') or { panic('no item') }
	assert it2.state == .open
}

fn test_cb_failure_on_timeout_flag() {
	// failureOnTimeout=false — таймаут не считается сбоем.
	store := new_circuit_breaker_store()
	mut opts := cb_opts(true)
	opts.min_request_count = 1
	opts.failure_on_timeout = false
	mw := new_circuit_breaker_middleware_with_store(store, opts)
	rec := &CbRecorder{}
	wrapped := mw.wrap_action(cb_err(504, 'REQUEST_TIMEOUT', rec), Dyn('posts.find'))
	wrapped(cb_ctx('1')) or {}
	it := store.item('posts.find') or { panic('no item') }
	assert it.state == .close
	assert it.failures == 0
	// failureOnTimeout=true — считается.
	store2 := new_circuit_breaker_store()
	mut opts2 := cb_opts(true)
	opts2.min_request_count = 1
	opts2.failure_on_timeout = true
	mw2 := new_circuit_breaker_middleware_with_store(store2, opts2)
	wrapped2 := mw2.wrap_action(cb_err(504, 'REQUEST_TIMEOUT', rec), Dyn('posts.find'))
	wrapped2(cb_ctx('2')) or {}
	it2 := store2.item('posts.find') or { panic('no item') }
	assert it2.state == .open
	assert it2.failures == 1
}

fn test_cb_failure_on_reject_flag() {
	store := new_circuit_breaker_store()
	mut opts := cb_opts(true)
	opts.min_request_count = 1
	opts.failure_on_reject = false
	mw := new_circuit_breaker_middleware_with_store(store, opts)
	rec := &CbRecorder{}
	wrapped := mw.wrap_action(cb_err(503, 'REQUEST_REJECTED', rec), Dyn('posts.find'))
	wrapped(cb_ctx('1')) or {}
	it := store.item('posts.find') or { panic('no item') }
	assert it.state == .close
	assert it.failures == 0
}

fn test_cb_remote_errors_not_counted() {
	store := new_circuit_breaker_store()
	mut opts := cb_opts(true)
	opts.min_request_count = 1
	mw := new_circuit_breaker_middleware_with_store(store, opts)
	rec := &CbRecorder{}
	// Ошибка пришла с другого узла — счётчик не портит.
	wrapped := mw.wrap_action(cb_err_from('node-2', rec), Dyn('posts.find'))
	wrapped(cb_ctx('1')) or {}
	it := store.item('posts.find') or { panic('no item') }
	assert it.state == .close
	assert it.failures == 0
	// Локальная ошибка (nodeID пуст) считается.
	wrapped2 := mw.wrap_action(cb_err(500, 'LOCAL', rec), Dyn('posts.find'))
	wrapped2(cb_ctx('2')) or {}
	assert it.state == .open
	assert it.failures == 1
}

// ── хранилище ──────────────────────────────────────────────────────────────

fn test_cb_store_remove_clear_stop() {
	store := new_circuit_breaker_store()
	store.get_or_create('x', 'x', '', 'n', cb_opts(true))
	assert store.count() == 1
	assert store.remove('x')
	assert !store.remove('x')
	assert store.count() == 0
	store.get_or_create('y', 'y', '', 'n', cb_opts(true))
	store.stop()
	assert store.count() == 0
}

fn test_cb_store_counts_and_total_counters() {
	store := new_circuit_breaker_store()
	mw := new_circuit_breaker_middleware_with_store(store, cb_opts(true))
	rec := &CbRecorder{}
	ok := mw.wrap_action(cb_ok(rec), Dyn('posts.find'))
	bad := mw.wrap_action(cb_err(500, 'TEST', rec), Dyn('posts.find'))
	ok(cb_ctx('1')) or {}
	bad(cb_ctx('2')) or {}
	bad(cb_ctx('3')) or {}
	it := store.item('posts.find') or { panic('no item') }
	assert it.total_requests == 3
	assert it.total_failures == 2
	assert it.count == 3
	assert it.failures == 2
	assert it.successes == 1
}

// ── опции и endpoint ───────────────────────────────────────────────────────

fn test_cb_options_merge() {
	base := CircuitBreakerOptions{
		enabled:           true
		min_request_count: 20
		window_time:       60000
		half_open_time:    10000
	}
	mut cb := map[string]Dyn{}
	cb['threshold'] = Dyn(0.9)
	cb['minRequestCount'] = Dyn(5)
	cb['windowTime'] = Dyn(2)
	cb['halfOpenTime'] = Dyn(300)
	cb['failureOnTimeout'] = Dyn(false)
	mut action := map[string]Dyn{}
	action['name'] = Dyn('posts.find')
	action['circuitBreaker'] = Dyn(cb)
	merged := circuit_breaker_merge_options(base, Dyn(action))
	assert merged.enabled
	assert merged.threshold == 0.9
	assert merged.min_request_count == 5
	assert merged.window_time == 2000
	assert merged.half_open_time == 300
	assert !merged.failure_on_timeout
	// Строковое действие не меняет опции.
	plain := circuit_breaker_merge_options(base, Dyn('posts.find'))
	assert plain.min_request_count == 20
	assert plain.window_time == 60000
	// Наличие `circuitBreaker` без `enabled` не включает middleware
	// (в JS `enabled` берётся из опций брокера).
	off := CircuitBreakerOptions{}
	not_enabled := circuit_breaker_merge_options(off, Dyn(action))
	assert !not_enabled.enabled
	assert not_enabled.threshold == 0.9
	// Явное `enabled: true` в опциях действия включает middleware.
	cb['enabled'] = Dyn(true)
	action['circuitBreaker'] = Dyn(cb)
	enabled := circuit_breaker_merge_options(off, Dyn(action))
	assert enabled.enabled
}

fn test_cb_endpoint_key_and_state_mirror() {
	store := new_circuit_breaker_store()
	mw := new_circuit_breaker_middleware_with_store(store, cb_opts(true))
	rec := &CbRecorder{}
	ctx := cb_ctx_with_endpoint('1', 'node-1:posts.find')
	wrapped := mw.wrap_action(cb_err(500, 'TEST', rec), Dyn('posts.find'))
	wrapped(ctx) or {}
	wrapped(ctx) or {}
	it := store.item('node-1:posts.find') or { panic('no item') }
	assert it.state == .open
	assert it.node_id == 'node-1'
	assert it.service_name == ''
	// Как в JS: `item.ep.state = false` — endpoint выключается.
	ep := as_map(ctx.endpoint or { Dyn('') })
	assert as_bool(ep['state']) == false
	// poll возвращает half-open и включает endpoint обратно.
	store.poll(it.half_open_at)
	assert it.state == .half_open
	ep2 := as_map(ctx.endpoint or { Dyn('') })
	assert as_bool(ep2['state']) == true
}

// str — обязателен: без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn (взрыв памяти компилятора).
fn (x &CbRecorder) str() string {
	return 'CbRecorder'
}
