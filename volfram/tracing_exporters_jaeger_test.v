// Тесты для volfram/tracing_exporters_jaeger.v
// Порт references/moleculer/src/tracing/exporters/jaeger.js
module volfram

struct JaegerFakeTracer {}

fn (t JaegerFakeTracer) broker_ref() Dyn {
	return null_value()
}

fn (t JaegerFakeTracer) logger_ref() Dyn {
	return null_value()
}

fn (t JaegerFakeTracer) error_fields() []string {
	return ['name', 'message', 'stack']
}

fn new_jaeger_test_exporter(opts ?map[string]Dyn) JaegerTraceExporter {
	mut e := new_jaeger_trace_exporter(opts)
	e.init(JaegerFakeTracer{})
	return e
}

fn jaeger_test_span(name string, id string, parent_id string) Span {
	mut s := new_span(name, SpanOptions{
		id:        id
		parent_id: parent_id
		service_info: SpanServiceInfo{
			name:      'math'
			version:   '1'
			full_name: 'math'
		}
		tags:      map[string]Dyn{
			'action': Dyn(map[string]Dyn{
				'name': Dyn('math.add')
			})
		}
	})
	s.start(1000)
	s.finish(1012)
	return s
}

fn jaeger_as_map(d Dyn) map[string]Dyn {
	if d is map[string]Dyn {
		return d
	}
	return map[string]Dyn{}
}

// case: unit/tracing/exporters/jaeger.spec.js#01-should-create-with-default-options
fn test_jaeger_defaults() {
	e := new_jaeger_test_exporter(none)
	assert as_string(e.BaseTraceExporter.opts['host'] or { Dyn('') }) == '127.0.0.1'
	assert as_int(e.BaseTraceExporter.opts['port'] or { Dyn(0) }) == 6832
	assert as_bool(e.BaseTraceExporter.opts['legacyMode'] or { Dyn(false) })
	assert e.legacy_mode
	assert e.tracers.len == 0
	assert e.spans.len == 0
}

fn test_jaeger_convert_ids() {
	e := new_jaeger_test_exporter(none)
	assert e.convert_span_id('abcdef1234567890abcdef') == 'abcdef1234567890'
	assert e.convert_span_id('') == ''
	assert e.convert_trace_id('0123456789abcdef0123456789abcdef') == '0123456789abcdef'
	mut e2 := new_jaeger_test_exporter({
		'legacyMode': Dyn(false)
	})
	assert !e2.legacy_mode
	assert e2.convert_trace_id('0123456789abcdef0123456789abcdef') == '0123456789abcdef0123456789abcdef'
	// дефисы вырезаются
	assert e.convert_span_id('abcd-ef01-2345-6789') == 'abcdef0123456789'
}

fn test_jaeger_generate_span_basic() {
	mut e := new_jaeger_test_exporter(none)
	s := jaeger_test_span('math.add', 'abcdef1234567890aa', '')
	payload := e.generate_jaeger_span(&s)
	assert as_string(payload['name'] or { Dyn('') }) == 'math.add'
	assert as_string(payload['serviceName'] or { Dyn('') }) == 'math'
	assert as_string(payload['spanKind'] or { Dyn('') }) == 'server'
	assert as_string(payload['spanID'] or { Dyn('') }) == 'abcdef1234567890'
	assert as_string(payload['parentSpanID'] or { Dyn('') }) == ''
	assert as_int(payload['startTime'] or { Dyn(0) }) == 1000
	assert as_f64(payload['duration'] or { Dyn(0.0) }) == 12.0
	tags := jaeger_as_map(payload['tags'] or { Dyn('') })
	assert as_string(tags['service'] or { Dyn('') }) == 'math'
	assert as_string(tags['span.kind'] or { Dyn('') }) == 'server'
	assert as_string(tags['span.type'] or { Dyn('') }) == 'custom'
	assert as_string(tags['action.name'] or { Dyn('') }) == 'math.add'
	assert e.spans.len == 1
}

fn test_jaeger_parent_span_and_no_service() {
	mut e := new_jaeger_test_exporter(none)
	s := jaeger_test_span('math.add', 'abcdef1234567890aa', '1122334455667788bb')
	payload := e.generate_jaeger_span(&s)
	assert as_string(payload['parentSpanID'] or { Dyn('') }) == '1122334455667788'
	// спан без сервиса → no-service
	mut s2 := new_span('orphan', SpanOptions{
		id: 'abcdef1234567890cc'
	})
	s2.start(1000)
	s2.finish(1001)
	p2 := e.generate_jaeger_span(&s2)
	assert as_string(p2['serviceName'] or { Dyn('') }) == 'no-service'
}

fn test_jaeger_samplers() {
	mut e := new_jaeger_test_exporter({
		'sampler': Dyn(map[string]Dyn{
			'type':    Dyn('RateLimiting')
			'options': Dyn(map[string]Dyn{
				'maxTracesPerSecond': Dyn(10.0)
				'initBalance':        Dyn(2.0)
			})
		})
	})
	rl := e.get_sampler('math')
	assert rl.typ == 'RateLimiting'
	assert rl.max_traces_per_second == 10.0
	assert rl.init_balance == 2.0

	mut p := new_jaeger_test_exporter({
		'sampler': Dyn(map[string]Dyn{
			'type':    Dyn('Probabilistic')
			'options': Dyn(map[string]Dyn{
				'samplingRate': Dyn(0.25)
			})
		})
	})
	pr := p.get_sampler('math')
	assert pr.sampling_rate == 0.25

	mut g := new_jaeger_test_exporter({
		'sampler': Dyn(map[string]Dyn{
			'type':    Dyn('GuaranteedThroughput')
			'options': Dyn(map[string]Dyn{
				'lowerBound':   Dyn(1.5)
				'samplingRate': Dyn(0.5)
			})
		})
	})
	gt := g.get_sampler('math')
	assert gt.lower_bound == 1.5
	assert gt.sampling_rate == 0.5

	mut c := new_jaeger_test_exporter({
		'sampler': Dyn(map[string]Dyn{
			'type':    Dyn('Const')
			'options': Dyn(map[string]Dyn{
				'decision': Dyn(0)
			})
		})
	})
	cs := c.get_sampler('math')
	assert cs.decision == 0
	// по умолчанию decision = 1
	d := new_jaeger_test_exporter(none)
	assert d.get_sampler('math').decision == 1
}

fn test_jaeger_reporter() {
	u := new_jaeger_test_exporter(none)
	rep := u.get_reporter()
	assert rep.kind == 'udp'
	assert rep.host == '127.0.0.1'
	assert rep.port == 6832
	h := new_jaeger_test_exporter({
		'endpoint': Dyn('http://localhost:14268/api/traces')
	})
	hrep := h.get_reporter()
	assert hrep.kind == 'http'
	assert hrep.endpoint == 'http://localhost:14268/api/traces'
}

fn test_jaeger_error_and_logs() {
	mut e := new_jaeger_test_exporter(none)
	mut s := jaeger_test_span('failing', 'abcdef1234567890dd', '')
	s.set_error('boom')
	s.log('checkpoint', map[string]Dyn{
		'x': Dyn(1)
	})
	payload := e.generate_jaeger_span(&s)
	tags := jaeger_as_map(payload['tags'] or { Dyn('') })
	assert as_bool(tags['error'] or { Dyn(false) })
	assert as_string(tags['error.message'] or { Dyn('') }) == 'boom'
	logs := payload['logs'] or { Dyn('') }
	if logs is []Dyn {
		assert logs.len == 1
		first := jaeger_as_map(logs[0])
		assert as_string(first['event'] or { Dyn('') }) == 'checkpoint'
		pl := jaeger_as_map(first['payload'] or { Dyn('') })
		assert as_int(pl['x'] or { Dyn(0) }) == 1
	}
}

fn test_jaeger_tracer_cache_and_stop() {
	mut e := new_jaeger_test_exporter(none)
	e.get_tracer('math')
	e.get_tracer('math')
	e.get_tracer('users')
	assert e.tracers.len == 2
	e.stop()!
	assert e.tracers.len == 0
}

fn test_jaeger_payload_json() {
	mut e := new_jaeger_test_exporter(none)
	s := jaeger_test_span('math.add', 'abcdef1234567890aa', '')
	e.span_finished(&s)!
	j := e.jaeger_payload_json()
	assert j.contains('"math.add"')
	assert j.contains('"spanID"')
}

// case: unit/tracing/exporters/jaeger.spec.js#02-should-create-with-custom-options
fn test_jaeger_custom_options() {
	e := new_jaeger_test_exporter({
		'endpoint':      Dyn('http://jaeger:9411')
		'sampler':       Dyn(map[string]Dyn{
			'type':    Dyn('Const')
			'options': Dyn(map[string]Dyn{'a': Dyn(5)})
		})
		'tracerOptions': Dyn(map[string]Dyn{'b': Dyn(10)})
		'defaultTags':   Dyn(map[string]Dyn{'c': Dyn(15)})
	})
	assert as_string(e.BaseTraceExporter.opts['endpoint'] or { Dyn('') }) == 'http://jaeger:9411'
	sampler := jaeger_as_map(e.BaseTraceExporter.opts['sampler'] or { Dyn('') })
	assert as_string(sampler['type'] or { Dyn('') }) == 'Const'
	assert as_int(jaeger_as_map(sampler['options'] or { Dyn('') })['a'] or { Dyn(0) }) == 5
	assert as_int(jaeger_as_map(e.BaseTraceExporter.opts['tracerOptions'] or { Dyn('') })['b'] or {
		Dyn(0)
	}) == 10
	assert as_int(jaeger_as_map(e.BaseTraceExporter.opts['defaultTags'] or { Dyn('') })['c'] or {
		Dyn(0)
	}) == 15
}
