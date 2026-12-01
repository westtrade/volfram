module vanadium

// Тесты порта `src/middlewares/metrics.js`.
//
// Реестр метрик в V ещё не портирован (см. `MetricsMiddlewareAPI`), поэтому
// тесты подставляют `MetricsRecorder` — он записывает вызовы в срезы и
// объявленные метрики в карту.

// MetricsRecorder — реализация `MetricsMiddlewareAPI` для тестов.
@[heap]
pub struct MetricsRecorder {
pub mut:
	increments []MetricsCall
	decrements []MetricsCall
	observes   []MetricsObserve
	registered []MetricBaseOptions
	// fail_register — если true, `register` возвращает ошибку.
	fail_register bool
}

// MetricsCall — один вызов increment/decrement.
pub struct MetricsCall {
pub mut:
	name   string
	labels map[string]Dyn
	value  f64
}

// MetricsObserve — один вызов observe.
pub struct MetricsObserve {
pub mut:
	name   string
	value  f64
	labels map[string]Dyn
}

pub fn (mut r MetricsRecorder) increment(name string, labels map[string]Dyn, value f64) {
	r.increments << MetricsCall{
		name:   name
		labels: labels
		value:  value
	}
}

pub fn (mut r MetricsRecorder) decrement(name string, labels map[string]Dyn, value f64) {
	r.decrements << MetricsCall{
		name:   name
		labels: labels
		value:  value
	}
}

pub fn (mut r MetricsRecorder) observe(name string, value f64, labels map[string]Dyn) {
	r.observes << MetricsObserve{
		name:   name
		value:  value
		labels: labels
	}
}

pub fn (mut r MetricsRecorder) register(opts MetricBaseOptions) ! {
	if r.fail_register {
		return IError(moleculer_error('register failed', 500, 'TEST', map[string]Dyn{}))
	}
	r.registered << opts
}

// find_increment — найти вызов increment по имени.
fn find_increment(calls []MetricsCall, name string) ?MetricsCall {
	for c in calls {
		if c.name == name {
			return c
		}
	}
	return none
}

fn mm_action_def() Dyn {
	return Dyn({
		'name': Dyn('users.create')
		'service': Dyn({
			'fullName': Dyn('v1.users')
		})
	})
}

fn test_metrics_created_registers_all() {
	mut rec := &MetricsRecorder{}
	mut mw := new_metrics_middleware(rec, none)
	mw.created()!

	// 5 request + 7 event + 4 transit + 4 transporter = 20
	assert rec.registered.len == 20
	assert mw.registered.len == 20

	mut names := []string{}
	for o in rec.registered {
		names << o.name
	}
	assert moleculer_request_total in names
	assert moleculer_request_levels in names
	assert moleculer_event_broadcastlocal_total in names
	assert moleculer_transit_streams_send_active in names
	assert moleculer_transporter_packets_received_bytes in names
}

fn test_metrics_created_disabled_registers_nothing() {
	mut rec := &MetricsRecorder{}
	mut mw := new_metrics_middleware(rec, MetricsMiddlewareOptions{
		enabled: false
	})
	mw.created()!
	assert rec.registered.len == 0
}

fn test_metrics_local_action_counts_request() {
	mut rec := &MetricsRecorder{}
	mut mw := new_metrics_middleware(rec, none)
	mut ctx := new_context(none, none)
	ctx.caller = 'node-caller'
	ctx.level = 3

	handler := mw.local_action(fn (ctx &Context) !AnyValue {
		return any_value(Dyn('done'))
	}, mm_action_def())

	res := handler(&ctx)!
	assert as_string(res.value) == 'done'

	total := find_increment(rec.increments, moleculer_request_total) or {
		assert false, 'нет increment moleculer.request.total'
		return
	}
	assert total.value == 1
	assert as_string(total.labels['action'] or { Dyn('') }) == 'users.create'
	assert as_string(total.labels['service'] or { Dyn('') }) == 'v1.users'
	assert as_string(total.labels['type'] or { Dyn('') }) == 'local'
	assert as_string(total.labels['caller'] or { Dyn('') }) == 'node-caller'

	levels := find_increment(rec.increments, moleculer_request_levels) or {
		assert false, 'нет increment moleculer.request.levels'
		return
	}
	assert as_int(levels.labels['level'] or { Dyn(0) }) == 3

	// гистограмма времени записана, активные уменьшены
	assert rec.observes.len == 1
	assert rec.observes[0].name == moleculer_request_time
	assert rec.decrements.len == 1
	assert rec.decrements[0].name == moleculer_request_active
}

fn test_metrics_remote_action_type_label() {
	mut rec := &MetricsRecorder{}
	mut mw := new_metrics_middleware(rec, none)
	mut ctx := new_context(none, none)
	handler := mw.remote_action(fn (ctx &Context) !AnyValue {
		return any_value(Dyn(1))
	}, mm_action_def())
	handler(&ctx)!

	total := find_increment(rec.increments, moleculer_request_total) or {
		assert false, 'нет increment'
		return
	}
	assert as_string(total.labels['type'] or { Dyn('') }) == 'remote'
}

fn test_metrics_action_error_records_error_labels() {
	mut rec := &MetricsRecorder{}
	mut mw := new_metrics_middleware(rec, none)
	mut ctx := new_context(none, none)
	handler := mw.local_action(fn (ctx &Context) !AnyValue {
		return IError(service_not_found_error(map[string]Dyn{
			'action': Dyn('users.create')
		}))
	}, mm_action_def())

	if _ := handler(&ctx) {
		assert false, 'ожидалась ошибка'
	}

	err_call := find_increment(rec.increments, moleculer_request_error_total) or {
		assert false, 'нет increment moleculer.request.error.total'
		return
	}
	assert as_string(err_call.labels['errorName'] or { Dyn('') }) == 'ServiceNotFoundError'
	assert as_int(err_call.labels['errorCode'] or { Dyn(0) }) == 404
	assert as_string(err_call.labels['errorType'] or { Dyn('') }) == 'SERVICE_NOT_FOUND'
	// замер закрыт и на ошибке
	assert rec.observes.len == 1
	assert rec.decrements.len == 1
}

fn test_metrics_disabled_passes_through() {
	mut rec := &MetricsRecorder{}
	mut mw := new_metrics_middleware(rec, MetricsMiddlewareOptions{
		enabled: false
	})
	mut ctx := new_context(none, none)
	handler := mw.local_action(fn (ctx &Context) !AnyValue {
		return any_value(Dyn('ok'))
	}, mm_action_def())
	handler(&ctx)!

	assert rec.increments.len == 0
	assert rec.observes.len == 0
}

fn test_metrics_local_event_counts() {
	mut rec := &MetricsRecorder{}
	mut mw := new_metrics_middleware(rec, none)
	mut ctx := new_context(none, none)
	ctx.event_name = 'user.created'
	ctx.caller = 'node-a'

	handler := mw.local_event(fn (ctx &Context) !AnyValue {
		return any_value(Dyn('ok'))
	}, Dyn({
		'service': Dyn('users')
		'group':   Dyn('g1')
	}))
	handler(&ctx)!

	recv := find_increment(rec.increments, moleculer_event_received_total) or {
		assert false, 'нет increment moleculer.event.received.total'
		return
	}
	assert as_string(recv.labels['event'] or { Dyn('') }) == 'user.created'
	assert as_string(recv.labels['group'] or { Dyn('') }) == 'g1'
	assert as_string(recv.labels['service'] or { Dyn('') }) == 'users'

	assert rec.observes.len == 1
	assert rec.observes[0].name == moleculer_event_received_time
}

fn test_metrics_local_event_group_defaults_to_service() {
	mut rec := &MetricsRecorder{}
	mut mw := new_metrics_middleware(rec, none)
	mut ctx := new_context(none, none)
	ctx.event_name = 'user.created'
	handler := mw.local_event(fn (ctx &Context) !AnyValue {
		return any_value(Dyn('ok'))
	}, Dyn({
		'service': Dyn('users')
	}))
	handler(&ctx)!

	recv := find_increment(rec.increments, moleculer_event_received_total) or {
		assert false, 'нет increment'
		return
	}
	assert as_string(recv.labels['group'] or { Dyn('') }) == 'users'
}

fn test_metrics_emit_event_variants() {
	mut rec := &MetricsRecorder{}
	mw := new_metrics_middleware(rec, none)

	mw.emit_event('emit', 'user.created', '')
	mw.emit_event('broadcast', 'user.created', 'g1')
	mw.emit_event('broadcastLocal', 'user.created', 'g2')

	assert find_increment(rec.increments, moleculer_event_emit_total) != none
	assert find_increment(rec.increments, moleculer_event_broadcast_total) != none
	assert find_increment(rec.increments, moleculer_event_broadcastlocal_total) != none
}

fn test_metrics_transit_and_transporter() {
	mut rec := &MetricsRecorder{}
	mw := new_metrics_middleware(rec, none)

	mw.transit_send('REQ')
	mw.transit_receive('RES')
	mw.transit_active(3, 5)
	mw.transporter_send(128)
	mw.transporter_receive(256)

	send := find_increment(rec.increments, moleculer_transit_publish_total) or {
		assert false, 'нет increment publish'
		return
	}
	assert as_string(send.labels['type'] or { Dyn('') }) == 'REQ'

	active := find_increment(rec.increments, moleculer_transit_requests_active) or {
		assert false, 'нет increment requests.active'
		return
	}
	assert active.value == 3

	bytes := find_increment(rec.increments, moleculer_transporter_packets_received_bytes) or {
		assert false, 'нет increment bytes'
		return
	}
	assert bytes.value == 256
}

fn test_metrics_clock_is_used_for_timer() {
	mut rec := &MetricsRecorder{}
	mut ticks := []i64{}
	ticks << 1000
	ticks << 1042
	mut i := 0
	clock := fn [mut ticks, mut i] () i64 {
		v := ticks[i]
		i++
		return v
	}
	mut mw := new_metrics_middleware(rec, MetricsMiddlewareOptions{
		clock: clock
	})
	mut ctx := new_context(none, none)
	handler := mw.local_action(fn (ctx &Context) !AnyValue {
		return any_value(Dyn('ok'))
	}, mm_action_def())
	handler(&ctx)!

	assert rec.observes.len == 1
	assert rec.observes[0].value == 42.0
}

fn test_metrics_middleware_object() {
	mut rec := &MetricsRecorder{}
	mw := new_metrics_middleware(rec, none)
	mw_obj := mw.middleware()

	assert mw_obj.name == 'Metrics'
	assert mw_obj.local_action != unsafe { nil }
	assert mw_obj.remote_action != unsafe { nil }
	assert mw_obj.local_event != unsafe { nil }
	assert mw_obj.has_hooks()
}

// str — обязателен: без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn (взрыв памяти компилятора).
fn (x &MetricsCall) str() string {
	return 'MetricsCall'
}

// str — обязателен: без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn (взрыв памяти компилятора).
fn (x &MetricsObserve) str() string {
	return 'MetricsObserve'
}
