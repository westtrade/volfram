module vanadium

// Тесты порта `src/tracing/tracer.js` (MoleculerJS v0.15.2).
//
// Покрыто: опции и умолчания (`defaultsDeep`), `stackTrace` → `errorFields`,
// `init()` с экспортёрами (строка, срез, карта `{type, options}`, готовый
// экземпляр, неизвестное имя, выключенный трейсинг), `stop()`, `shouldSample`
// (rate 0/1/дробный, `minPriority`, rate limiter), контекст запроса
// (стек спанов, `getCurrentTraceID`/`getActiveSpanID`), `defaultTags`
// (карта и функция), фильтры `actions`/`events` с `**`-масками,
// `middleware_options` (шов `TracerAPI` для `middlewares_tracing.v`)
// и генератор id.

@[heap]
struct FakeTracerExporter {
mut:
	init_calls     int
	started_calls  int
	finished_calls int
	stopped_calls  int
	last_span_name string
	last_span_id   string
	error_fields   []string
	broker_is_null bool
}

fn (mut e FakeTracerExporter) init(tracer TraceExporterTracer) {
	e.init_calls++
	e.error_fields = tracer.error_fields()
	e.broker_is_null = is_null(tracer.broker_ref())
}

fn (mut e FakeTracerExporter) stop() ! {
	e.stopped_calls++
}

fn (mut e FakeTracerExporter) span_started(span &Span) ! {
	e.started_calls++
	e.last_span_name = span.name
	e.last_span_id = span.id
}

fn (mut e FakeTracerExporter) span_finished(span &Span) ! {
	e.finished_calls++
	e.last_span_name = span.name
}

fn (mut e FakeTracerExporter) send_span(span &Span) ! {}

// TracerTestClock — подменяемые часы для rate limiter.
@[heap]
struct TracerTestClock {
mut:
	now_ms i64
}

// tracer_test_tags — `defaultTags` как функция (JS: `defaultTags: (tracer) => ({})`).
fn tracer_test_tags(tracer &Tracer) map[string]Dyn {
	mut tags := map[string]Dyn{}
	tags['enabled'] = Dyn(tracer.is_enabled())
	return tags
}

fn test_new_tracer_defaults() {
	t := new_tracer(TracerOptions{})
	assert t.is_enabled()
	assert t.opts.sampling.rate == 1.0
	assert t.opts.sampling.min_priority == -1
	assert t.opts.actions
	assert !t.opts.events
	assert !t.opts.stack_trace
	assert t.opts.error_fields == tracer_default_error_fields
	assert t.exporters_count() == 0
	assert t.active_spans_count() == 0
	assert !t.has_rate_limiter
	// JS: logger.info("Tracing: Enabled")
	assert t.infos.len == 1
	assert t.infos[0] == 'Tracing: Enabled'
}

fn test_new_tracer_stack_trace_adds_error_field() {
	t := new_tracer(TracerOptions{
		stack_trace: true
	})
	assert t.opts.error_fields.len == 6
	assert t.opts.error_fields[5] == 'stack'

	// повторный `stackTrace` не дублирует поле (JS: `indexOf("stack") === -1`)
	t2 := new_tracer(TracerOptions{
		stack_trace:  true
		error_fields: ['name', 'stack']
	})
	assert t2.opts.error_fields == ['name', 'stack']
}

fn test_new_tracer_disabled() {
	t := new_tracer_from_bool(false)
	assert !t.is_enabled()
	// выключенный трейсер ничего не логирует
	assert t.infos.len == 0
	assert t.warnings.len == 0
}

fn test_new_tracer_from_map() {
	mut sampling := map[string]Dyn{}
	sampling['rate'] = Dyn(0.25)
	sampling['tracesPerSecond'] = Dyn(10.0)
	sampling['minPriority'] = Dyn(3)
	mut m := map[string]Dyn{}
	m['enabled'] = Dyn(true)
	m['events'] = Dyn(true)
	m['actions'] = Dyn(false)
	m['errorFields'] = Dyn(['name', 'message'])
	m['sampling'] = Dyn(sampling)
	m['rateLimit'] = Dyn(5.0)

	o := tracer_opts_from_map(m)
	assert o.enabled
	assert o.events
	assert !o.actions
	assert o.error_fields == ['name', 'message']
	assert o.sampling.rate == 0.25
	assert o.sampling.traces_per_second == 10.0
	assert o.sampling.min_priority == 3
	assert o.rate_limit == 5.0

	// пустая карта — умолчания JS
	o2 := tracer_opts_from_map(map[string]Dyn{})
	assert o2.enabled
	assert o2.actions
	assert !o2.events
	assert o2.sampling.rate == 1.0
	assert o2.error_fields == tracer_default_error_fields
}

fn test_init_string_exporter() {
	mut t := new_tracer(TracerOptions{
		exporter: Dyn('Console')
	})
	t.init() or { panic(err) }
	assert t.exporters_count() == 1
	assert t.exporter_name_list() == ['Console']
	// JS: logger.info("Tracing exporter: Console")
	assert t.infos.len == 2
	assert t.infos[1] == 'Tracing exporter: Console'
}

fn test_init_exporter_list() {
	mut list := []Dyn{}
	list << Dyn('console')
	list << Dyn('event')
	mut t := new_tracer(TracerOptions{
		exporter: Dyn(list)
	})
	t.init() or { panic(err) }
	assert t.exporters_count() == 2
	assert t.exporter_name_list() == ['Console', 'Event']
	// JS: `Tracing exporters: Console, Event` (множественное число)
	assert t.infos[1] == 'Tracing exporters: Console, Event'
}

fn test_init_map_exporter() {
	mut ex := map[string]Dyn{}
	ex['type'] = Dyn('Console')
	mut opts := map[string]Dyn{}
	opts['colors'] = Dyn(false)
	ex['options'] = Dyn(opts)
	mut t := new_tracer(TracerOptions{
		exporter: Dyn(ex)
	})
	t.init() or { panic(err) }
	assert t.exporters_count() == 1
	assert t.exporter_name_list() == ['Console']
}

fn test_init_invalid_exporter() {
	mut t := new_tracer(TracerOptions{
		exporter: Dyn('Nope')
	})
	mut got_error := false
	t.init() or {
		got_error = true
		assert err is MoleculerError
		if err is MoleculerError {
			assert err.error_code == 500
			assert err.typ == 'INVALID_TRACE_EXPORTER'
			assert err.msg() == "Invalid tracing exporter type 'Nope'."
		}
	}
	assert got_error
	assert t.exporters_count() == 0
}

fn test_init_disabled_skips_exporters() {
	mut t := new_tracer(TracerOptions{
		enabled:  false
		exporter: Dyn('Console')
	})
	t.init() or { panic(err) }
	assert t.exporters_count() == 0
	assert t.exporter_name_list().len == 0
}

fn test_init_instance_exporter_and_hooks() {
	mut fake := &FakeTracerExporter{}
	mut t := new_tracer(TracerOptions{
		exporter: Dyn(fake)
	})
	t.init() or { panic(err) }
	assert fake.init_calls == 1
	assert fake.error_fields == tracer_default_error_fields
	assert fake.broker_is_null
	assert t.exporters_count() == 1

	span := t.start_span('my-action', SpanOptions{
		typ: 'action'
	})
	assert span.name == 'my-action'
	assert span.typ == 'action'
	assert span.sampled
	// JS: spanStarted → invokeExporter("spanStarted")
	assert fake.started_calls == 1
	assert fake.last_span_name == 'my-action'
	assert fake.last_span_id == span.id

	t.finish_span(span)
	assert fake.finished_calls == 1
	assert !span.is_active()
}

fn test_finish_span_twice_is_noop() {
	mut fake := &FakeTracerExporter{}
	mut t := new_tracer(TracerOptions{
		exporter: Dyn(fake)
	})
	t.init() or { panic(err) }
	span := t.start_span('once', SpanOptions{})
	t.finish_span(span)
	t.finish_span(span)
	// второй `finish` не доходит до экспортёра (JS: finishTime уже задан)
	assert fake.finished_calls == 1
	assert t.active_spans_count() == 0
}

fn test_should_sample_rate() {
	span := new_span('x', SpanOptions{})

	mut no := new_tracer(TracerOptions{
		sampling: SamplingOptions{
			rate: 0.0
		}
	})
	assert !no.should_sample(span)

	mut all := new_tracer(TracerOptions{
		sampling: SamplingOptions{
			rate: 1.0
		}
	})
	assert all.should_sample(span)
	assert all.should_sample(span)
}

fn test_should_sample_fractional() {
	mut t := new_tracer(TracerOptions{
		sampling: SamplingOptions{
			rate: 0.5
		}
	})
	span := new_span('x', SpanOptions{})
	mut results := []bool{}
	for _ in 0 .. 4 {
		results << t.should_sample(span)
	}
	// JS: `++sampleCounter * rate >= 1.0` → 1-й сэмпл пропускается, 2-й берётся
	assert results == [false, true, false, true]
	assert t.sample_counter == 0
}

fn test_should_sample_min_priority() {
	mut t := new_tracer(TracerOptions{
		sampling: SamplingOptions{
			min_priority: 6
		}
	})
	low := new_span('low', SpanOptions{
		priority: 3
	})
	high := new_span('high', SpanOptions{
		priority: 8
	})
	assert !t.should_sample(low)
	assert t.should_sample(high)
}

fn test_should_sample_rate_limiter() {
	mut clock := &TracerTestClock{}
	mut t := new_tracer(TracerOptions{
		sampling: SamplingOptions{
			traces_per_second: 1.0
		}
	})
	assert t.has_rate_limiter
	t.rate_limiter.clock = fn [clock] () i64 {
		return clock.now_ms
	}
	t.rate_limiter.reset()
	span := new_span('x', SpanOptions{})
	assert !t.should_sample(span) // копилка пуста
	clock.now_ms = 1000
	assert t.should_sample(span) // +1 токен за секунду
	assert !t.should_sample(span) // токен израсходован, время не шло
	clock.now_ms = 2000
	assert t.should_sample(span)
}

fn test_context_stack() {
	mut t := new_tracer(TracerOptions{})
	parent := t.start_span('parent', SpanOptions{})
	assert t.active_spans_count() == 1
	assert t.get_current_trace_id() == parent.id
	assert t.get_active_span_id() == parent.id

	child := t.start_span('child', SpanOptions{})
	// дочерний спан наследует traceID и получает parentID
	assert child.trace_id == parent.trace_id
	assert child.parent_id == parent.id
	assert t.active_spans_count() == 2
	assert t.get_active_span_id() == child.id

	t.finish_span(child)
	assert t.active_spans_count() == 1
	assert t.get_active_span_id() == parent.id

	t.finish_span(parent)
	assert t.active_spans_count() == 0
	assert t.get_current_trace_id() == ''
	assert t.get_active_span_id() == ''
}

fn test_span_api_inherits_context() {
	mut t := new_tracer(TracerOptions{})
	parent := t.start_span('parent', SpanOptions{})
	child := parent.start_span('child', SpanOptions{})
	assert child.trace_id == parent.trace_id
	assert child.parent_id == parent.id
	assert t.active_spans_count() == 2
	assert t.get_active_span_id() == child.id
}

fn test_default_tags_map() {
	mut tags := map[string]Dyn{}
	tags['env'] = Dyn('test')
	mut t := new_tracer(TracerOptions{
		default_tags: tags
	})
	t.init() or { panic(err) }
	span := t.start_span('tagged', SpanOptions{})
	assert as_string(span.tags['env'] or { Dyn('') }) == 'test'
}

fn test_default_tags_fn() {
	mut t := new_tracer(TracerOptions{
		default_tags_fn: tracer_test_tags
	})
	t.init() or { panic(err) }
	span := t.start_span('tagged', SpanOptions{})
	assert as_bool(span.tags['enabled'] or { Dyn(false) })
}

fn test_action_event_filters() {
	mut masks := []string{}
	masks << 'math.*'
	mut t := new_tracer(TracerOptions{
		action_masks: masks
	})
	assert t.is_action_enabled('math.add')
	assert !t.is_action_enabled('users.get')

	off := new_tracer(TracerOptions{
		actions: false
	})
	assert !off.is_action_enabled('math.add')

	// `events` по умолчанию выключены (JS: `events: false`)
	assert !off.is_event_enabled('user.created')

	mut event_masks := []string{}
	event_masks << 'user.**'
	ev := new_tracer(TracerOptions{
		events:      true
		event_masks: event_masks
	})
	assert ev.is_event_enabled('user.created')
	assert !ev.is_event_enabled('order.created')
}

fn test_stop() {
	mut fake := &FakeTracerExporter{}
	mut t := new_tracer(TracerOptions{
		exporter: Dyn(fake)
	})
	t.init() or { panic(err) }
	t.stop() or { panic(err) }
	assert fake.stopped_calls == 1
	assert t.exporters_count() == 0
	// повторный `stop` ничего не делает
	t.stop() or { panic(err) }
	assert fake.stopped_calls == 1
}

fn test_middleware_seam() {
	mut t := new_tracer(TracerOptions{})
	t.init() or { panic(err) }
	opts := t.middleware_options('node-1')
	assert opts.node_id == 'node-1'
	assert opts.enabled
	assert opts.actions
	if api := opts.tracer {
		assert api.get_current_trace_id() == ''
		assert api.get_active_span_id() == ''
		span := api.start_span('action:math.add', SpanOptions{
			typ: 'action'
		})
		assert span.typ == 'action'
		assert span.sampled
		// трейсер видит спан, созданный через шов middleware
		assert t.get_active_span_id() == span.id
		assert api.get_current_trace_id() == span.trace_id
		api.finish_span(span)
		assert t.get_active_span_id() == ''
		assert t.active_spans_count() == 0
	} else {
		assert false
	}
	assert tracing_middleware(opts).name == 'Tracing'
}

fn test_generate_uid() {
	t := new_tracer(TracerOptions{})
	uid := t.generate_uid()
	assert uid.len == 36
	assert uid.count('-') == 4
	assert uid[14] == `4`
	assert t.generate_uid() != uid
}

fn test_unsampled_span_skips_exporters() {
	mut fake := &FakeTracerExporter{}
	mut t := new_tracer(TracerOptions{
		exporter: Dyn(fake)
		sampling: SamplingOptions{
			rate: 0.0
		}
	})
	t.init() or { panic(err) }
	span := t.start_span('dropped', SpanOptions{})
	assert !span.sampled
	assert fake.started_calls == 0
	t.finish_span(span)
	assert fake.finished_calls == 0
	// но стек спанов ведётся независимо от сэмплирования
	assert t.active_spans_count() == 0
}
