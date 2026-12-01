module vanadium

// Тесты поведения `middlewares_bulkhead.v` (порт `src/middlewares/bulkhead.js`).
//
// В JS семафор работает поверх Promise: пока `currentInFlight < concurrency`,
// вызов идёт в обработчик сразу, иначе кладётся в очередь и его Promise
// разрешается позже. В V обработчик синхронный, поэтому «одновременность»
// моделируется реентерабельным вызовом: обработчик, находясь в полёте, сам
// вызывает обёрнутый обработчик ещё раз. Это ровно та же точка, где JS
// сравнивает `currentInFlight` с `concurrency`.
//
// Очередь разбирается сразу после завершения вызова (`processQueue`), а
// `maxQueueTime` проверяется по подменяемым часам — без таймеров.

// ── вспомогательные структуры ──────────────────────────────────────────────

@[heap]
struct BhRecorder {
mut:
	calls        []string
	ticket_ids   []int
	errors       []string
	metric_names []string
	metric_vals  []int
	last_labels  map[string]Dyn
}

fn (mut r BhRecorder) note(s string) {
	r.calls << s
}

fn (mut r BhRecorder) note_ticket(id int) {
	r.ticket_ids << id
}

fn (mut r BhRecorder) note_error(code int, typ string) {
	r.errors << '${code}:${typ}'
}

// on_metric — приёмник метрик (BulkheadMetricsFn).
fn (mut r BhRecorder) on_metric(name string, value int, labels map[string]Dyn) {
	r.metric_names << name
	r.metric_vals << value
	r.last_labels = labels
}

@[heap]
struct BhClock {
mut:
	now i64
}

fn (c &BhClock) millis() i64 {
	return c.now
}

fn (mut c BhClock) set(now i64) {
	c.now = now
}

fn bh_action_ctx(id string, params Dyn) &Context {
	return &Context{
		id:      id
		params:  params
		action:  Dyn('posts.find')
		node_id: 'node-1'
	}
}

fn bh_event_ctx(id string, params Dyn) &Context {
	return &Context{
		id:         id
		params:     params
		event:      Dyn('post.created')
		event_name: 'post.created'
		node_id:    'node-1'
	}
}

// ── disabled ──────────────────────────────────────────────────────────────

fn test_bulkhead_disabled_passes_handler_through() {
	mw := bulkhead_middleware()
	assert mw.name == 'Bulkhead'
	handler := fn (ctx &Context) !AnyValue {
		return any_value(42)
	}
	wrapped := mw.wrap_local_action(handler, Dyn('posts.find'))
	res := wrapped(&Context{}) or { panic(err) }
	assert as_int(res.value) == 42
}

fn test_bulkhead_disabled_action_overrides_enabled_middleware() {
	mw := new_bulkhead_middleware(BulkheadOptions{
		enabled: true
	})
	mut opts := map[string]Dyn{}
	opts['enabled'] = Dyn(false)
	mut action := map[string]Dyn{}
	action['name'] = Dyn('posts.find')
	action['bulkhead'] = Dyn(opts)
	handler := fn (ctx &Context) !AnyValue {
		return any_value(7)
	}
	wrapped := mw.wrap_action(handler, Dyn(action))
	res := wrapped(&Context{}) or { panic(err) }
	assert as_int(res.value) == 7
	// `action.bulkhead.enabled = false` — состояние не создаётся.
	assert mw.registry_ref().count() == 0
}

// ── семафор ───────────────────────────────────────────────────────────────

fn test_bulkhead_immediate_call_counts() {
	st := new_bulkhead_state('posts.find', 'posts.find', 'posts', 'action', BulkheadOptions{
		enabled:     true
		concurrency: 2
	})
	rec := &BhRecorder{}
	st.set_next(fn [rec] (ctx &Context) !AnyValue {
		rec.note('call')
		return any_value(Dyn('ok'))
	})
	res := st.handle(bh_action_ctx('c1', Dyn(0))) or { panic(err) }
	assert as_string(res.value) == 'ok'
	assert rec.calls.len == 1
	assert st.total == 1
	assert st.completed == 1
	assert st.failed == 0
	assert st.in_flight == 0
	assert st.queue_len() == 0
	assert st.has_result(1) == false
}

fn test_bulkhead_queues_when_concurrency_reached() {
	st := new_bulkhead_state('posts.find', 'posts.find', 'posts', 'action', BulkheadOptions{
		enabled:     true
		concurrency: 1
	})
	rec := &BhRecorder{}
	st.set_next(fn [st, rec] (ctx &Context) !AnyValue {
		if as_string(ctx.params) == 'inner' {
			rec.note('inner')
			return any_value(Dyn('inner-res'))
		}
		// Внешний вызов в полёте (in_flight == 1): внутренний должен попасть
		// в очередь и получить BulkheadTicket.
		inner := bh_action_ctx('inner', Dyn('inner'))
		if r := st.handle(inner) {
			v := r.value
			if v is BulkheadTicket {
				rec.note_ticket(v.id)
			}
		}
		rec.note('outer')
		return any_value(Dyn('outer-res'))
	})
	res := st.handle(bh_action_ctx('outer', Dyn('outer'))) or { panic(err) }
	assert as_string(res.value) == 'outer-res'
	// Внутренний обработчик НЕ выполнялся, пока внешний был в полёте.
	assert rec.calls.len == 2
	assert rec.calls[0] == 'outer'
	assert rec.calls[1] == 'inner'
	assert rec.ticket_ids.len == 1
	id := rec.ticket_ids[0]
	assert id > 0
	assert st.has_result(id)
	queued := st.take_result(id) or { panic('no result') }
	assert queued.failed == false
	assert as_string(queued.value.value) == 'inner-res'
	assert st.total == 2
	assert st.completed == 2
	assert st.max_in_flight == 1
	assert st.in_flight == 0
	assert st.queue_len() == 0
}

fn test_bulkhead_queue_full_rejects() {
	st := new_bulkhead_state('posts.find', 'posts.find', 'posts', 'action', BulkheadOptions{
		enabled:        true
		concurrency:    1
		max_queue_size: 1
	})
	rec := &BhRecorder{}
	st.set_next(fn [st, rec] (ctx &Context) !AnyValue {
		if as_string(ctx.params) == 'inner' {
			rec.note('inner')
			return any_value(Dyn('inner'))
		}
		// Первый внутренний вызов — в очередь.
		if _ := st.handle(bh_action_ctx('inner-1', Dyn('inner'))) {}
		assert st.queue_len() == 1
		// Второй — отклоняется QueueIsFullError.
		if _ := st.handle(bh_action_ctx('inner-2', Dyn('inner'))) {
			rec.note('unexpected')
		} else {
			if err is MoleculerError {
				rec.note_error(err.code(), err.typ)
			} else {
				rec.note_error(err.code(), '')
			}
		}
		rec.note('outer')
		return any_value(Dyn('outer'))
	})
	st.handle(bh_action_ctx('outer', Dyn('outer'))) or { panic(err) }
	assert st.rejected == 1
	assert rec.errors.len == 1
	assert rec.errors[0] == '429:QUEUE_FULL'
	// Очередь разобрана после завершения внешнего вызова.
	assert rec.calls == ['outer', 'inner']
	assert st.completed == 2
	assert st.queue_len() == 0
}

fn test_bulkhead_unlimited_queue_when_max_queue_size_zero() {
	st := new_bulkhead_state('posts.find', 'posts.find', 'posts', 'action', BulkheadOptions{
		enabled:     true
		concurrency: 1
	})
	rec := &BhRecorder{}
	st.set_next(fn [st, rec] (ctx &Context) !AnyValue {
		if as_string(ctx.params) == 'inner' {
			rec.note(as_string(ctx.id))
			return any_value(Dyn(as_string(ctx.id)))
		}
		for i in 0 .. 3 {
			if r := st.handle(bh_action_ctx('inner-${i}', Dyn('inner'))) {
				v := r.value
				if v is BulkheadTicket {
					rec.note_ticket(v.id)
				}
			}
		}
		assert st.queue_len() == 3
		rec.note('outer')
		return any_value(Dyn('outer'))
	})
	st.handle(bh_action_ctx('outer', Dyn('outer'))) or { panic(err) }
	assert st.rejected == 0
	assert rec.ticket_ids.len == 3
	assert rec.calls.len == 4
	assert rec.calls[0] == 'outer'
	assert rec.calls[1] == 'inner-0'
	assert rec.calls[2] == 'inner-1'
	assert rec.calls[3] == 'inner-2'
	assert st.enqueued == 3
	assert st.completed == 4
	assert st.queue_len() == 0
	// Каждый отложенный вызов получил свой результат.
	for i in 0 .. 3 {
		id := rec.ticket_ids[i]
		r := st.take_result(id) or { panic('no result ${id}') }
		assert as_string(r.value.value) == 'inner-${i}'
	}
}

// ── maxQueueTime ──────────────────────────────────────────────────────────

fn test_bulkhead_max_queue_time_expires_on_drain() {
	mut clock := &BhClock{}
	st := new_bulkhead_state_with_clock('posts.find', 'posts.find', 'posts', 'action', BulkheadOptions{
		enabled:        true
		concurrency:    1
		max_queue_time: 100
	}, MwClock(clock.millis))
	rec := &BhRecorder{}
	st.set_next(fn [st, rec, clock] (ctx &Context) !AnyValue {
		if as_string(ctx.params) == 'inner' {
			rec.note('inner')
			return any_value(Dyn('inner'))
		}
		if r := st.handle(bh_action_ctx('inner', Dyn('inner'))) {
			v := r.value
			if v is BulkheadTicket {
				rec.note_ticket(v.id)
			}
		}
		// Время идёт, пока внешний вызов в полёте.
		clock.set(150)
		rec.note('outer')
		return any_value(Dyn('outer'))
	})
	st.handle(bh_action_ctx('outer', Dyn('outer'))) or { panic(err) }
	assert rec.ticket_ids.len == 1
	// Внутренний обработчик так и не был вызван.
	assert rec.calls == ['outer']
	assert st.timed_out == 1
	r := st.take_result(rec.ticket_ids[0]) or { panic('no result') }
	assert r.failed
	assert r.err.code() == 504
	assert r.err.typ == 'REQUEST_TIMEOUT'
}

fn test_bulkhead_check_queues_explicit() {
	mut clock := &BhClock{}
	st := new_bulkhead_state_with_clock('posts.find', 'posts.find', 'posts', 'action', BulkheadOptions{
		enabled:        true
		concurrency:    1
		max_queue_time: 100
	}, MwClock(clock.millis))
	rec := &BhRecorder{}
	st.set_next(fn [st, rec, clock] (ctx &Context) !AnyValue {
		if as_string(ctx.params) == 'inner' {
			rec.note('inner')
			return any_value(Dyn('inner'))
		}
		if r := st.handle(bh_action_ctx('inner', Dyn('inner'))) {
			v := r.value
			if v is BulkheadTicket {
				rec.note_ticket(v.id)
			}
		}
		clock.set(150)
		n := st.check_queues(clock.now)
		assert n == 1
		assert st.timed_out == 1
		assert st.queue_len() == 0
		rec.note('outer')
		return any_value(Dyn('outer'))
	})
	st.handle(bh_action_ctx('outer', Dyn('outer'))) or { panic(err) }
	assert rec.calls == ['outer']
	assert st.timed_out == 1
	r := st.take_result(rec.ticket_ids[0]) or { panic('no result') }
	assert r.failed
	assert r.err.code() == 504
}

// ── реестр ────────────────────────────────────────────────────────────────

fn test_bulkhead_registry_remove_and_count() {
	reg := new_bulkhead_registry()
	mw := new_bulkhead_middleware_with_registry(reg, BulkheadOptions{
		enabled:     true
		concurrency: 2
	})
	handler := fn (ctx &Context) !AnyValue {
		return any_value(1)
	}
	_ := mw.wrap_action(handler, Dyn('posts.find'))
	_ := mw.wrap_action(handler, Dyn('posts.list'))
	assert reg.count() == 2
	keys := reg.keys()
	assert keys.len == 2
	mut has_find := false
	for k in keys {
		if k == 'posts.find' {
			has_find = true
		}
	}
	assert has_find
	assert reg.remove_action('posts.find')
	assert reg.remove_action('posts.find') == false
	assert reg.count() == 1
	assert reg.remove_all() == 1
	assert reg.count() == 0
}

fn test_bulkhead_options_merge() {
	base := BulkheadOptions{
		enabled:     true
		concurrency: 2
	}
	mut action_opts := map[string]Dyn{}
	action_opts['concurrency'] = Dyn(5)
	action_opts['maxQueueSize'] = Dyn(7)
	action_opts['maxQueueTime'] = Dyn(250)
	mut action := map[string]Dyn{}
	action['name'] = Dyn('posts.find')
	action['bulkhead'] = Dyn(action_opts)
	merged := bulkhead_merge_options(base, Dyn(action))
	assert merged.enabled
	assert merged.concurrency == 5
	assert merged.max_queue_size == 7
	assert merged.max_queue_time == 250
	// Без опций действия наследуются опции middleware.
	plain := bulkhead_merge_options(base, Dyn('posts.find'))
	assert plain.concurrency == 2
	assert plain.max_queue_size == 0
	// Прямые ключи (без вложенного `bulkhead`) тоже читаются.
	mut direct := map[string]Dyn{}
	direct['concurrency'] = Dyn(9)
	d2 := bulkhead_merge_options(base, Dyn(direct))
	assert d2.concurrency == 9
}

// ── метрики ───────────────────────────────────────────────────────────────

fn test_bulkhead_metrics_emitted() {
	st := new_bulkhead_state('posts.find', 'posts.find', 'posts', 'action', BulkheadOptions{
		enabled:     true
		concurrency: 2
	})
	rec := &BhRecorder{}
	st.set_metrics(rec.on_metric)
	st.set_next(fn (ctx &Context) !AnyValue {
		return any_value(1)
	})
	st.handle(bh_action_ctx('c1', Dyn(0))) or { panic(err) }
	assert rec.metric_names.len >= 2
	mut has_inflight := false
	mut has_queue := false
	for name in rec.metric_names {
		if name == moleculer_request_bulkhead_inflight {
			has_inflight = true
		}
		if name == moleculer_request_bulkhead_queue_size {
			has_queue = true
		}
	}
	assert has_inflight
	assert has_queue
	assert as_string(rec.last_labels['action']) == 'posts.find'
	assert as_string(rec.last_labels['service']) == 'posts'
}

// ── события ───────────────────────────────────────────────────────────────

fn test_bulkhead_event_queue_full_error_shape() {
	st := new_bulkhead_state('post.created', 'post.created', 'posts', 'event', BulkheadOptions{
		enabled:        true
		concurrency:    1
		max_queue_size: 1
	})
	rec := &BhRecorder{}
	st.set_next(fn [st, rec] (ctx &Context) !AnyValue {
		if as_string(ctx.params) == 'inner' {
			rec.note('inner')
			return any_value(Dyn('inner'))
		}
		if _ := st.handle(bh_event_ctx('inner-1', Dyn('inner'))) {}
		if _ := st.handle(bh_event_ctx('inner-2', Dyn('inner'))) {
			rec.note('unexpected')
		} else {
			if err is MoleculerError {
				rec.note_error(err.code(), err.typ)
				rec.note('event:' + as_string(err.data['event']))
				rec.note('service:' + as_string(err.data['service']))
				rec.note('node:' + as_string(err.data['nodeID']))
			}
		}
		rec.note('outer')
		return any_value(Dyn('outer'))
	})
	st.handle(bh_event_ctx('outer', Dyn('outer'))) or { panic(err) }
	assert rec.errors.len == 1
	assert rec.errors[0] == '429:QUEUE_FULL'
	assert 'event:post.created' in rec.calls
	assert 'service:posts' in rec.calls
	assert 'node:node-1' in rec.calls
}

// ── очередь: наблюдение ───────────────────────────────────────────────────

fn test_bulkhead_queue_observation_helpers() {
	st := new_bulkhead_state('posts.find', 'posts.find', 'posts', 'action', BulkheadOptions{
		enabled:        true
		concurrency:    1
		max_queue_size: 2
	})
	assert st.queue_len() == 0
	assert st.is_full() == false
	assert st.take_result(99) == none
	assert st.has_result(99) == false
	// Безлимитная очередь не считается заполненной.
	unlimited := new_bulkhead_state('posts.list', 'posts.list', 'posts', 'action', BulkheadOptions{
		enabled:     true
		concurrency: 1
	})
	assert unlimited.is_full() == false
}

// str — обязателен: без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn (взрыв памяти компилятора).
fn (x &BhRecorder) str() string {
	return 'BhRecorder'
}
