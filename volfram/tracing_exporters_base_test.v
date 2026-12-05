module volfram

// Поведенческие тесты для BaseTraceExporter (порт
// `src/tracing/exporters/base.js`). Ожидаемые значения взяты из
// `test/unit/tracing/exporters/base.spec.js` оригинала.

// FakeTracer — минимальный трейсер: брокер, логгер и поля ошибки.
struct FakeTracer {
	fields []string
}

fn (t FakeTracer) broker_ref() Dyn {
	return Dyn('broker')
}

fn (t FakeTracer) logger_ref() Dyn {
	return Dyn('logger')
}

fn (t FakeTracer) error_fields() []string {
	return t.fields
}

// base_trace_spec_obj — объект тегов из спека оригинала
// (`c.i: undefined` в V просто отсутствует).
fn base_trace_spec_obj() Dyn {
	mut e := map[string]Dyn{}
	e['f'] = Dyn(true)
	e['g'] = Dyn(100)

	mut c := map[string]Dyn{}
	c['d'] = Dyn('d')
	c['e'] = Dyn(e)
	c['h'] = null_value()

	mut obj := map[string]Dyn{}
	obj['a'] = Dyn(5)
	obj['b'] = Dyn('John')
	obj['c'] = Dyn(c)
	return obj
}

// case: unit/tracing/exporters/base.spec.js#01-should-create-with-default-options
fn test_base_exporter_default_opts() {
	e := new_base_trace_exporter(none)

	assert e.opts.len == 1
	assert !e.safety_tags()
	assert e.tracer == none
}

// case: unit/tracing/exporters/base.spec.js#02-should-create-with-custom-options
fn test_base_exporter_custom_opts() {
	mut opts := map[string]Dyn{}
	opts['some'] = Dyn('thing')
	opts['a'] = Dyn(5)
	e := new_base_trace_exporter(opts)

	assert e.opts.len == 3
	assert !e.safety_tags()
	assert e.opts['some'] or { Dyn('') } == Dyn('thing')
	assert e.opts['a'] or { Dyn(0) } == Dyn(5)
}

fn test_base_exporter_init_sets_tracer_and_logger() {
	mut e := new_base_trace_exporter(none)
	e.init(FakeTracer{})

	assert e.tracer != none
	assert e.broker == Dyn('broker')
	assert e.logger == Dyn('logger')
}

fn test_base_exporter_init_prefers_opt_logger() {
	mut opts := map[string]Dyn{}
	opts['logger'] = Dyn('custom-logger')
	mut e := new_base_trace_exporter(opts)
	e.init(FakeTracer{})

	assert e.logger == Dyn('custom-logger')
}

fn test_base_exporter_abstract_methods_return_not_implemented() {
	e := new_base_trace_exporter(none)
	mut span := new_span('test', SpanOptions{})

	e.stop() or {
		assert err.msg() == 'Not implemented method!'
		assert err.code() == 500
	}
	e.span_started(&span) or { assert err.msg() == 'Not implemented method!' }
	e.span_finished(&span) or { assert err.msg() == 'Not implemented method!' }
	e.send_span(&span) or { assert err.msg() == 'Not implemented method!' }
}

fn test_base_exporter_flatten_tags_null() {
	e := new_base_trace_exporter(none)

	assert e.flatten_tags(Dyn(0)) == none
	assert e.flatten_tags(Dyn('')) == none
	assert e.flatten_tags(Dyn(false)) == none
	assert e.flatten_tags(null_value()) == none
}

fn test_base_exporter_flatten_tags_object() {
	e := new_base_trace_exporter(none)
	res := e.flatten_tags(base_trace_spec_obj()) or {
		assert false
		return
	}

	assert res.len == 6
	assert res['a'] or { Dyn(0) } == Dyn(5)
	assert res['b'] or { Dyn('') } == Dyn('John')
	assert res['c.d'] or { Dyn('') } == Dyn('d')
	assert res['c.e.f'] or { Dyn(false) } == Dyn(true)
	assert res['c.e.g'] or { Dyn(0) } == Dyn(100)
	assert is_null(res['c.h'] or { Dyn(0) })
}

fn test_base_exporter_flatten_tags_convert_to_string() {
	e := new_base_trace_exporter(none)
	res := e.flatten_tags_with(base_trace_spec_obj(), true, '') or {
		assert false
		return
	}

	assert res['a'] or { Dyn('') } == Dyn('5')
	assert res['b'] or { Dyn('') } == Dyn('John')
	assert res['c.e.f'] or { Dyn('') } == Dyn('true')
	assert res['c.e.g'] or { Dyn('') } == Dyn('100')
	assert res['c.h'] or { Dyn('') } == Dyn('null')
}

fn test_base_exporter_flatten_tags_with_path() {
	e := new_base_trace_exporter(none)
	res := e.flatten_tags_with(base_trace_spec_obj(), false, 'myObj') or {
		assert false
		return
	}

	assert res['myObj.a'] or { Dyn(0) } == Dyn(5)
	assert res['myObj.b'] or { Dyn('') } == Dyn('John')
	assert res['myObj.c.d'] or { Dyn('') } == Dyn('d')
	assert res['myObj.c.e.g'] or { Dyn(0) } == Dyn(100)
	assert is_null(res['myObj.c.h'] or { Dyn(0) })
}

fn test_base_exporter_flatten_tags_array() {
	e := new_base_trace_exporter(none)
	mut arr := []Dyn{}
	arr << Dyn('x')
	arr << Dyn(2)
	res := e.flatten_tags(Dyn(arr)) or {
		assert false
		return
	}

	// JS: Object.keys массива — индексы.
	assert res['0'] or { Dyn('') } == Dyn('x')
	assert res['1'] or { Dyn(0) } == Dyn(2)
}

fn test_base_exporter_flatten_tags_cyclic_with_safety() {
	mut opts := map[string]Dyn{}
	opts['safetyTags'] = Dyn(true)
	e := new_base_trace_exporter(opts)
	assert e.safety_tags()

	// Циклическая ссылка: j.devil = obj.
	mut nasty := map[string]Dyn{}
	nasty['evil'] = Dyn(true)

	mut obj := map[string]Dyn{}
	obj['a'] = Dyn(5)
	obj['b'] = Dyn('John')
	obj['j'] = Dyn(nasty)
	nasty['devil'] = Dyn(obj)

	res := e.flatten_tags(Dyn(obj)) or {
		assert false
		return
	}

	// Обход завершается и сохраняет значения до цикла.
	assert res['a'] or { Dyn(0) } == Dyn(5)
	assert res['j.evil'] or { Dyn(false) } == Dyn(true)
}

fn test_base_exporter_error_to_object_null() {
	mut e := new_base_trace_exporter(none)
	e.init(FakeTracer{
		fields: ['name', 'message']
	})

	assert e.error_to_object(Dyn(0)) == none
	// Не объект ошибки — как `isObject(err) == false` в JS.
	assert e.error_to_object(Dyn('boom')) == none
}

fn test_base_exporter_error_to_object_name_and_message() {
	mut e := new_base_trace_exporter(none)
	e.init(FakeTracer{
		fields: ['name', 'message']
	})

	err := moleculer_retryable_error('Something happened', 512, 'SOMETHING', map[string]Dyn{
		'a': Dyn(5)
	})
	res := e.error_to_object(Dyn(err)) or {
		assert false
		return
	}

	assert res.len == 2
	assert res['name'] or { Dyn('') } == Dyn('MoleculerRetryableError')
	assert res['message'] or { Dyn('') } == Dyn('Something happened')
}

fn test_base_exporter_error_to_object_extra_fields() {
	mut e := new_base_trace_exporter(none)
	e.init(FakeTracer{
		fields: ['name', 'message', 'retryable', 'data', 'code']
	})

	err := moleculer_retryable_error('Something happened', 512, 'SOMETHING', map[string]Dyn{
		'a': Dyn(5)
	})
	res := e.error_to_object(Dyn(err)) or {
		assert false
		return
	}

	assert res['code'] or { Dyn(0) } == Dyn(512)
	assert res['retryable'] or { Dyn(false) } == Dyn(true)
	data := res['data'] or {
		assert false
		return
	}
	if data is map[string]Dyn {
		assert data['a'] or { Dyn(0) } == Dyn(5)
	} else {
		assert false
	}
}

fn test_base_exporter_error_to_object_picks_only_requested() {
	mut e := new_base_trace_exporter(none)
	e.init(FakeTracer{
		fields: ['message']
	})

	err := moleculer_client_error('Bad input', 400, 'BAD', map[string]Dyn{})
	res := e.error_to_object(Dyn(err)) or {
		assert false
		return
	}

	assert res.len == 1
	assert res['message'] or { Dyn('') } == Dyn('Bad input')
}

fn test_base_exporter_is_not_implemented_error() {
	e := new_base_trace_exporter(none)
	mut span := new_span('test', SpanOptions{})

	e.span_started(&span) or {
		assert is_not_implemented_error(err)
		return
	}
	assert false
}
