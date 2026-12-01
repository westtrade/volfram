module vanadium

// Тесты для `middlewares_tracing.v` (порт `middlewares/tracing.js`).

@[heap]
struct TracingRecorder {
mut:
	started  []&Span
	finished []&Span
	next_id  int
}

fn (mut r TracingRecorder) next_span_id() string {
	r.next_id++
	return 'span-${r.next_id}'
}

fn (mut r TracingRecorder) on_started(s &Span) {
	r.started << s
}

fn (mut r TracingRecorder) on_finished(s &Span) {
	r.finished << s
}

fn tracing_test_host(rec &TracingRecorder) SpanHost {
	return SpanHost{
		generate_id:   fn [rec] () string {
			unsafe {
				mut r := rec
				return r.next_span_id()
			}
		}
		span_started:  fn [rec] (s &Span) {
			unsafe {
				rec.on_started(s)
			}
		}
		span_finished: fn [rec] (s &Span) {
			unsafe {
				rec.on_finished(s)
			}
		}
	}
}

@[heap]
struct FakeTracer {
mut:
	trace_id  string
	parent_id string
	started   []string
	finished  int
}

fn (mut t FakeTracer) get_current_trace_id() string {
	return t.trace_id
}

fn (mut t FakeTracer) get_active_span_id() string {
	return t.parent_id
}

fn (mut t FakeTracer) start_span(name string, opts SpanOptions) &Span {
	t.started << name
	mut sp := new_span(name, opts)
	sp.start_now()
	return sp
}

fn (mut t FakeTracer) finish_span(span &Span) {
	t.finished++
}

fn tracing_action_ctx() &Context {
	mut params := map[string]Dyn{}
	params['id'] = Dyn(5)
	params['name'] = Dyn('John')
	params['token'] = Dyn('secret')
	mut action := map[string]Dyn{}
	action['name'] = Dyn('math.add')
	action['rawName'] = Dyn('add')
	mut service := map[string]Dyn{}
	service['name'] = Dyn('math')
	service['version'] = Dyn('1')
	service['fullName'] = Dyn('math')
	return &Context{
		node_id: 'node-1'
		id:      'ctx-1'
		level:   2
		params:  Dyn(params)
		meta:    map[string]Dyn{
			'user': Dyn('bob')
		}
		options: CallingOptions{
			timeout: 1500
			retries: 2
		}
		action:  Dyn(action)
		service: Dyn(service)
	}
}

fn tracing_event_ctx() &Context {
	mut event := map[string]Dyn{}
	event['name'] = Dyn('user.created')
	event['group'] = Dyn('users')
	mut service := map[string]Dyn{}
	service['name'] = Dyn('users')
	service['version'] = Dyn('2')
	service['fullName'] = Dyn('v2.users')
	mut params := map[string]Dyn{}
	params['id'] = Dyn(7)
	return &Context{
		node_id:    'node-2'
		id:         'evt-1'
		level:      1
		event_name: 'user.created'
		event_type: 'emit'
		params:     Dyn(params)
		meta:       map[string]Dyn{}
		event:      Dyn(event)
		service:    Dyn(service)
	}
}

fn tracing_ok_handler(c &Context) !AnyValue {
	mut m := map[string]Dyn{}
	m['a'] = Dyn(1)
	m['b'] = Dyn(2)
	return any_value(Dyn(m))
}

fn tracing_one_handler(c &Context) !AnyValue {
	return any_value(Dyn(42))
}

fn tracing_custom_tags(ctx &Context, res ?Dyn) ?map[string]Dyn {
	mut m := map[string]Dyn{}
	m['custom'] = Dyn(ctx.id)
	if r := res {
		m['res'] = r
	}
	return m
}

fn tracing_custom_span_name(ctx &Context) string {
	return 'named-${ctx.id}'
}

fn test_tracing_action_span_created() {
	mut rec := &TracingRecorder{}
	mw := tracing_middleware(TracingOptions{
		node_id:   'node-1'
		span_host: tracing_test_host(rec)
	})
	mut ctx := tracing_action_ctx()
	h := mw.local_action(tracing_ok_handler, Dyn(map[string]Dyn{}))
	res := h(ctx) or {
		panic(err.msg())
		return
	}
	assert res.value is map[string]Dyn

	assert rec.started.len == 1
	sp := rec.started[0]
	assert sp.name == "action 'math.add'"
	assert sp.typ == 'action'
	assert sp.id == 'ctx-1'
	assert sp.trace_id == 'ctx-1'
	assert sp.parent_id == ''
	assert sp.service.name == 'math'
	assert sp.service.version == '1'
	assert sp.service.full_name == 'math'

	assert rec.finished.len == 1
	assert !sp.is_active()

	assert as_int(sp.tags['callingLevel'] or { Dyn(0) }) == 2
	assert as_bool(sp.tags['remoteCall'] or { Dyn(true) }) == false
	assert as_string(sp.tags['callerNodeID'] or { Dyn('') }) == 'node-1'
	assert as_string(sp.tags['nodeID'] or { Dyn('') }) == 'node-1'
	assert as_string(sp.tags['requestID'] or { Dyn('') }) == ''

	action_tag := sp.tags['action'] or { Dyn(0) }
	am := as_map(action_tag)
	assert as_string(am['name'] or { Dyn('') }) == 'math.add'
	assert as_string(am['rawName'] or { Dyn('') }) == 'add'

	opts_tag := sp.tags['options'] or { Dyn(0) }
	om := as_map(opts_tag)
	assert as_int(om['timeout'] or { Dyn(0) }) == 1500
	assert as_int(om['retries'] or { Dyn(0) }) == 2

	// params добавляется по умолчанию (tracing.tags.params = true)
	params_tag := sp.tags['params'] or { Dyn(0) }
	pm := as_map(params_tag)
	assert as_int(pm['id'] or { Dyn(0) }) == 5

	// sampled по умолчанию true, ctx.span хранит id спана
	assert as_bool(ctx.tracing or { Dyn(false) })
	assert as_string(ctx.span or { Dyn('') }) == 'ctx-1'
}

fn test_tracing_remote_call_with_tracer() {
	mut ft := &FakeTracer{
		trace_id:  'trace-9'
		parent_id: 'parent-9'
	}
	mw := tracing_middleware(TracingOptions{
		node_id: 'node-1'
		tracer:  TracerAPI(ft)
	})
	mut ctx := tracing_action_ctx()
	h := mw.local_action(tracing_one_handler, Dyn(map[string]Dyn{}))
	h(ctx) or {
		panic(err.msg())
		return
	}
	assert ctx.request_id == 'trace-9'
	assert ctx.parent_id == 'parent-9'
	assert ft.started.len == 1
	assert ft.finished == 1
	assert as_bool(ctx.tracing or { Dyn(false) })
}

fn test_tracing_remote_call_tag() {
	mut rec := &TracingRecorder{}
	mw := tracing_middleware(TracingOptions{
		node_id:   'node-1'
		span_host: tracing_test_host(rec)
	})
	mut ctx := tracing_action_ctx()
	ctx.node_id = 'node-2'
	h := mw.local_action(tracing_one_handler, Dyn(map[string]Dyn{}))
	h(ctx) or {
		panic(err.msg())
		return
	}
	sp := rec.started[0]
	assert as_bool(sp.tags['remoteCall'] or { Dyn(false) })
	assert as_string(sp.tags['callerNodeID'] or { Dyn('') }) == 'node-2'
	assert as_string(sp.tags['nodeID'] or { Dyn('') }) == 'node-1'
}

fn test_tracing_tags_map_and_response() {
	mut rec := &TracingRecorder{}
	mw := tracing_middleware(TracingOptions{
		node_id:   'node-1'
		span_host: tracing_test_host(rec)
	})
	mut tag_map := map[string]Dyn{}
	tag_map['meta'] = Dyn(true)
	tag_map['response'] = Dyn(true)
	settings := TracingSettings{
		tags_map:     tag_map
		has_tags_map: true
	}
	mut ctx := tracing_action_ctx()
	ctx.cached_result = true
	h := mw.local_action(tracing_ok_handler, Dyn(settings))
	h(ctx) or {
		panic(err.msg())
		return
	}
	sp := rec.started[0]
	assert as_bool(sp.tags['fromCache'] or { Dyn(false) })

	meta_tag := sp.tags['meta'] or { Dyn(0) }
	mm := as_map(meta_tag)
	assert as_string(mm['user'] or { Dyn('') }) == 'bob'

	resp_tag := sp.tags['response'] or { Dyn(0) }
	rm := as_map(resp_tag)
	assert rm.len == 2
	assert as_int(rm['a'] or { Dyn(0) }) == 1
}

fn test_tracing_response_pick() {
	mut rec := &TracingRecorder{}
	mw := tracing_middleware(TracingOptions{
		node_id:   'node-1'
		span_host: tracing_test_host(rec)
	})
	mut keys := []Dyn{}
	keys << Dyn('a')
	mut tag_map := map[string]Dyn{}
	tag_map['response'] = Dyn(keys)
	settings := TracingSettings{
		tags_map:     tag_map
		has_tags_map: true
	}
	mut ctx := tracing_action_ctx()
	h := mw.local_action(tracing_ok_handler, Dyn(settings))
	h(ctx) or {
		panic(err.msg())
		return
	}
	sp := rec.started[0]
	resp_tag := sp.tags['response'] or { Dyn(0) }
	rm := as_map(resp_tag)
	assert rm.len == 1
	assert as_int(rm['a'] or { Dyn(0) }) == 1
	assert 'b' !in rm
}

fn test_tracing_tags_function() {
	mut rec := &TracingRecorder{}
	mw := tracing_middleware(TracingOptions{
		node_id:   'node-1'
		span_host: tracing_test_host(rec)
	})
	settings := TracingSettings{
		tags_fn: tracing_custom_tags
	}
	mut ctx := tracing_action_ctx()
	h := mw.local_action(tracing_ok_handler, Dyn(settings))
	h(ctx) or {
		panic(err.msg())
		return
	}
	sp := rec.started[0]
	assert as_string(sp.tags['custom'] or { Dyn('') }) == 'ctx-1'
	resp := sp.tags['res'] or { Dyn(0) }
	assert as_bool(sp.tags['fromCache'] or { Dyn(true) }) == false
	// при функции тегов params не добавляется автоматически
	assert 'params' !in sp.tags
}

fn test_tracing_span_name() {
	mut rec := &TracingRecorder{}
	mw := tracing_middleware(TracingOptions{
		node_id:   'node-1'
		span_host: tracing_test_host(rec)
	})
	mut ctx := tracing_action_ctx()
	h := mw.local_action(tracing_one_handler, Dyn(TracingSettings{
		span_name: 'custom-span'
	}))
	h(ctx) or {
		panic(err.msg())
		return
	}
	assert rec.started[0].name == 'custom-span'

	mut rec2 := &TracingRecorder{}
	mw2 := tracing_middleware(TracingOptions{
		node_id:   'node-1'
		span_host: tracing_test_host(rec2)
	})
	h2 := mw2.local_action(tracing_one_handler, Dyn(TracingSettings{
		span_name_fn: tracing_custom_span_name
	}))
	h2(ctx) or {
		panic(err.msg())
		return
	}
	assert rec2.started[0].name == 'named-ctx-1'
}

fn test_tracing_disabled() {
	mw := tracing_middleware(TracingOptions{
		enabled: false
	})
	assert mw.local_action == unsafe { nil }
	assert mw.local_event == unsafe { nil }

	mut rec := &TracingRecorder{}
	mw2 := tracing_middleware(TracingOptions{
		node_id:   'node-1'
		span_host: tracing_test_host(rec)
	})
	h := mw2.local_action(tracing_one_handler, Dyn(TracingSettings{
		enabled: false
	}))
	assert voidptr(h) == voidptr(tracing_one_handler)
	assert rec.started.len == 0
}

fn test_tracing_event_span() {
	mut rec := &TracingRecorder{}
	mw := tracing_middleware(TracingOptions{
		node_id:   'node-1'
		span_host: tracing_test_host(rec)
	})
	mut ctx := tracing_event_ctx()
	h := mw.local_event(tracing_one_handler, Dyn(map[string]Dyn{}))
	h(ctx) or {
		panic(err.msg())
		return
	}
	sp := rec.started[0]
	assert sp.name == "event 'user.created' in 'v2.users'"
	assert sp.typ == 'event'
	assert sp.service.full_name == 'v2.users'

	assert as_string(sp.tags['eventName'] or { Dyn('') }) == 'user.created'
	assert as_string(sp.tags['eventType'] or { Dyn('') }) == 'emit'
	assert as_bool(sp.tags['remoteCall'] or { Dyn(false) })
	ev := sp.tags['event'] or { Dyn(0) }
	em := as_map(ev)
	assert as_string(em['name'] or { Dyn('') }) == 'user.created'
	assert as_string(em['group'] or { Dyn('') }) == 'users'
	assert as_int(sp.tags['callingLevel'] or { Dyn(0) }) == 1
}

fn test_tracing_error_sets_span_error() {
	mut rec := &TracingRecorder{}
	mw := tracing_middleware(TracingOptions{
		node_id:   'node-1'
		span_host: tracing_test_host(rec)
	})
	mut ctx := tracing_action_ctx()
	failing := fn (c &Context) !AnyValue {
		return error('boom')
	}
	h := mw.local_action(failing, Dyn(map[string]Dyn{}))
	h(ctx) or {
		assert err.msg() == 'boom'
		assert rec.finished.len == 1
		sp := rec.started[0]
		assert sp.has_error
		assert sp.error_message == 'boom'
		assert !sp.is_active()
		return
	}
	assert false
}

fn test_tracing_safety_tags() {
	mut rec := &TracingRecorder{}
	mw := tracing_middleware(TracingOptions{
		node_id:   'node-1'
		span_host: tracing_test_host(rec)
	})
	mut tag_map := map[string]Dyn{}
	tag_map['meta'] = Dyn(true)
	settings := TracingSettings{
		safety_tags:  true
		has_tags_map: true
		tags_map:     tag_map
	}
	mut ctx := tracing_action_ctx()
	h := mw.local_action(tracing_one_handler, Dyn(settings))
	h(ctx) or {
		panic(err.msg())
		return
	}
	sp := rec.started[0]
	meta_tag := sp.tags['meta'] or { Dyn(0) }
	mm := as_map(meta_tag)
	assert as_string(mm['user'] or { Dyn('') }) == 'bob'
}
