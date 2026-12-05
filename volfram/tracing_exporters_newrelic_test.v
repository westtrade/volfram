// Тесты для volfram/tracing_exporters_newrelic.v
// Порт references/moleculer/src/tracing/exporters/newrelic.js
module volfram

struct NewRelicFakeTracer {}

fn (t NewRelicFakeTracer) broker_ref() Dyn {
	return null_value()
}

fn (t NewRelicFakeTracer) logger_ref() Dyn {
	return null_value()
}

fn (t NewRelicFakeTracer) error_fields() []string {
	return ['name', 'message', 'stack']
}

fn new_newrelic_test_exporter(opts ?map[string]Dyn) NewRelicTraceExporter {
	mut e := new_newrelic_trace_exporter(opts)
	e.init(NewRelicFakeTracer{})
	return e
}

fn newrelic_test_span(name string, id string, parent_id string) Span {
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

fn nr_as_map(d Dyn) map[string]Dyn {
	if d is map[string]Dyn {
		return d
	}
	return map[string]Dyn{}
}

// case: unit/tracing/exporters/newrelic.spec.js#01-should-create-with-default-options
fn test_newrelic_defaults() {
	e := new_newrelic_test_exporter(none)
	assert as_string(e.BaseTraceExporter.opts['baseURL'] or { Dyn('') }) == 'https://trace-api.newrelic.com'
	assert as_string(e.BaseTraceExporter.opts['insertKey'] or { Dyn('x') }) == ''
	assert as_int(e.BaseTraceExporter.opts['interval'] or { Dyn(0) }) == 5
	assert e.has_timer
	assert e.queue.len == 0
	assert e.requests.len == 0
}

fn test_newrelic_make_payload() {
	e := new_newrelic_test_exporter(none)
	s := newrelic_test_span('math.add', 'abcdef1234567890aa', '')
	p := e.make_payload(&s)
	assert as_string(p['name'] or { Dyn('') }) == 'math.add'
	assert as_string(p['kind'] or { Dyn('') }) == 'CONSUMER'
	assert as_string(p['traceId'] or { Dyn('') }) == 'abcdef1234567890'
	assert as_string(p['id'] or { Dyn('') }) == 'abcdef1234567890'
	assert is_null(p['parentId'] or { Dyn('') })
	le := nr_as_map(p['localEndpoint'] or { Dyn('') })
	assert as_string(le['serviceName'] or { Dyn('') }) == 'math'
	re := nr_as_map(p['remoteEndpoint'] or { Dyn('') })
	assert as_string(re['serviceName'] or { Dyn('') }) == 'math'
	assert as_int(p['timestamp'] or { Dyn(0) }) == 1000000
	assert as_int(p['duration'] or { Dyn(0) }) == 12000
	assert !as_bool(p['debug'] or { Dyn(true) })
	assert !as_bool(p['shared'] or { Dyn(true) })
	ann := p['annotations'] or { Dyn('') }
	if ann is []Dyn {
		assert ann.len == 2
		a0 := nr_as_map(ann[0])
		assert as_string(a0['value'] or { Dyn('') }) == 'sr'
		assert as_int(a0['timestamp'] or { Dyn(0) }) == 1000000
		a1 := nr_as_map(ann[1])
		assert as_string(a1['value'] or { Dyn('') }) == 'ss'
		assert as_int(a1['timestamp'] or { Dyn(0) }) == 1012000
	}
	tags := nr_as_map(p['tags'] or { Dyn('') })
	assert as_string(tags['service'] or { Dyn('') }) == 'math'
	assert as_string(tags['span.type'] or { Dyn('') }) == 'custom'
	// flattenTags(span.tags, true) → строки
	assert as_string(tags['action.name'] or { Dyn('') }) == 'math.add'
}

fn test_newrelic_error_payload() {
	e := new_newrelic_test_exporter(none)
	mut s := newrelic_test_span('failing', 'abcdef1234567890bb', '')
	s.set_error('boom')
	p := e.make_payload(&s)
	tags := nr_as_map(p['tags'] or { Dyn('') })
	assert as_string(tags['error'] or { Dyn('') }) == 'boom'
	assert as_string(tags['error.message'] or { Dyn('') }) == 'boom'
	ann := p['annotations'] or { Dyn('') }
	if ann is []Dyn {
		assert ann.len == 3
		last := nr_as_map(ann[2])
		assert as_string(last['value'] or { Dyn('') }) == 'error'
		ep := nr_as_map(last['endpoint'] or { Dyn('') })
		assert as_string(ep['serviceName'] or { Dyn('') }) == 'math'
		assert as_int(ep['port'] or { Dyn(1) }) == 0
	}
}

fn test_newrelic_flush_builds_request() {
	mut e := new_newrelic_test_exporter({
		'interval':  Dyn(0)
		'insertKey': Dyn('secret-key')
	})
	assert !e.has_timer
	s := newrelic_test_span('math.add', 'abcdef1234567890cc', '')
	e.span_finished(&s)!
	assert e.queue.len == 0
	assert e.requests.len == 1
	req := e.requests[0]
	assert req.url == 'https://trace-api.newrelic.com/trace/v1'
	assert req.method == 'post'
	assert req.headers['Content-Type'] == 'application/json'
	assert req.headers['Api-Key'] == 'secret-key'
	assert req.headers['Data-Format'] == 'zipkin'
	assert req.headers['Data-Format-Version'] == '2'
	assert req.body.contains('"math.add"')
	assert e.messages[0].contains('TODO(port)')
	assert e.messages[0].contains('1 spans')
}

fn test_newrelic_manual_flush_and_stop() {
	mut e := new_newrelic_test_exporter(none)
	s := newrelic_test_span('math.add', 'abcdef1234567890dd', '')
	e.span_finished(&s)!
	assert e.queue.len == 1
	assert e.requests.len == 0
	data := e.flush()
	assert data.len == 1
	assert e.queue.len == 0
	assert e.requests.len == 1
	// пустая очередь — flush ничего не делает
	data2 := e.flush()
	assert data2.len == 0
	assert e.requests.len == 1
	e.stop()!
	assert !e.has_timer
}

fn test_newrelic_default_tags_and_ids() {
	e := new_newrelic_test_exporter({
		'defaultTags': Dyn(map[string]Dyn{
			'env': Dyn('test')
			'num': Dyn(42)
		})
	})
	s := newrelic_test_span('math.add', 'abcdef1234567890ee', '')
	p := e.make_payload(&s)
	tags := nr_as_map(p['tags'] or { Dyn('') })
	assert as_string(tags['env'] or { Dyn('') }) == 'test'
	// convertToString = true
	assert as_string(tags['num'] or { Dyn('') }) == '42'
	assert e.convert_id('abcd-ef01-2345-6789-aaaa') == 'abcdef0123456789'
	assert e.convert_id('') == ''
	assert e.convert_time(1000) == 1000000
}

fn test_newrelic_payload_without_service() {
	e := new_newrelic_test_exporter(none)
	mut s := new_span('orphan', SpanOptions{
		id: 'abcdef1234567890ff'
	})
	s.start(1000)
	s.finish(1001)
	p := e.make_payload(&s)
	le := nr_as_map(p['localEndpoint'] or { Dyn('') })
	assert is_null(le['serviceName'] or { Dyn('') })
	tags := nr_as_map(p['tags'] or { Dyn('') })
	assert is_null(tags['service'] or { Dyn('') })
}

// case: unit/tracing/exporters/newrelic.spec.js#02-should-create-with-custom-options
fn test_newrelic_custom_options() {
	e := new_newrelic_test_exporter({
		'baseURL':        Dyn('https://trace-api.newrelic.com')
		'interval':       Dyn(10)
		'insertKey':      Dyn('mock-newrelic-insert-key')
		'payloadOptions': Dyn(map[string]Dyn{'debug': Dyn(true)})
		'defaultTags':    Dyn(map[string]Dyn{'a': Dyn(5)})
	})
	assert as_string(e.BaseTraceExporter.opts['baseURL'] or { Dyn('') }) == 'https://trace-api.newrelic.com'
	assert as_int(e.BaseTraceExporter.opts['interval'] or { Dyn(0) }) == 10
	assert as_string(e.BaseTraceExporter.opts['insertKey'] or { Dyn('') }) == 'mock-newrelic-insert-key'
	payload := nr_as_map(e.BaseTraceExporter.opts['payloadOptions'] or { Dyn('') })
	assert as_bool(payload['debug'] or { Dyn(false) })
	assert !as_bool(payload['shared'] or { Dyn(true) })
	assert as_int(nr_as_map(e.BaseTraceExporter.opts['defaultTags'] or { Dyn('') })['a'] or {
		Dyn(0)
	}) == 5
}
