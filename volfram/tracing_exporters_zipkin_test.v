// Тесты для volfram/tracing_exporters_zipkin.v
// Порт references/moleculer/src/tracing/exporters/zipkin.js
module volfram

struct ZipkinFakeTracer {}

fn (t ZipkinFakeTracer) broker_ref() Dyn {
	return null_value()
}

fn (t ZipkinFakeTracer) logger_ref() Dyn {
	return null_value()
}

fn (t ZipkinFakeTracer) error_fields() []string {
	return ['name', 'message', 'stack']
}

fn new_zipkin_test_exporter(opts ?map[string]Dyn) ZipkinTraceExporter {
	mut e := new_zipkin_trace_exporter(opts)
	e.init(ZipkinFakeTracer{})
	return e
}

fn zipkin_test_span(name string, id string, parent_id string) Span {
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

fn zk_as_map(d Dyn) map[string]Dyn {
	if d is map[string]Dyn {
		return d
	}
	return map[string]Dyn{}
}

// case: unit/tracing/exporters/zipkin.spec.js#01-should-create-with-default-options
fn test_zipkin_defaults() {
	e := new_zipkin_test_exporter(none)
	assert as_string(e.BaseTraceExporter.opts['baseURL'] or { Dyn('') }) == 'http://localhost:9411'
	assert as_int(e.BaseTraceExporter.opts['interval'] or { Dyn(0) }) == 5
	assert e.has_timer
	headers := zk_as_map(e.BaseTraceExporter.opts['headers'] or { Dyn('') })
	assert as_string(headers['Content-Type'] or { Dyn('') }) == 'application/json'
	assert e.queue.len == 0
	assert e.requests.len == 0
}

fn test_zipkin_make_payload() {
	e := new_zipkin_test_exporter(none)
	s := zipkin_test_span('math.add', 'abcdef1234567890aa', '')
	p := e.make_payload(&s)
	assert as_string(p['name'] or { Dyn('') }) == 'math.add'
	assert as_string(p['kind'] or { Dyn('') }) == 'SERVER'
	assert as_string(p['traceId'] or { Dyn('') }) == 'abcdef1234567890'
	assert as_string(p['id'] or { Dyn('') }) == 'abcdef1234567890'
	assert is_null(p['parentId'] or { Dyn('') })
	le := zk_as_map(p['localEndpoint'] or { Dyn('') })
	assert as_string(le['serviceName'] or { Dyn('') }) == 'math'
	assert as_int(p['timestamp'] or { Dyn(0) }) == 1000000
	assert as_int(p['duration'] or { Dyn(0) }) == 12000
	assert !as_bool(p['debug'] or { Dyn(true) })
	assert !as_bool(p['shared'] or { Dyn(true) })
	// без ошибки аннотаций нет
	ann := p['annotations'] or { Dyn('') }
	if ann is []Dyn {
		assert ann.len == 0
	}
	tags := zk_as_map(p['tags'] or { Dyn('') })
	assert as_string(tags['service'] or { Dyn('') }) == 'math'
	assert as_string(tags['span.type'] or { Dyn('') }) == 'custom'
	assert as_string(tags['action.name'] or { Dyn('') }) == 'math.add'
}

fn test_zipkin_error_payload() {
	e := new_zipkin_test_exporter(none)
	mut s := zipkin_test_span('failing', 'abcdef1234567890bb', '')
	s.set_error('boom')
	p := e.make_payload(&s)
	tags := zk_as_map(p['tags'] or { Dyn('') })
	assert as_string(tags['error'] or { Dyn('') }) == 'boom'
	assert as_string(tags['error.message'] or { Dyn('') }) == 'boom'
	ann := p['annotations'] or { Dyn('') }
	if ann is []Dyn {
		assert ann.len == 1
		a := zk_as_map(ann[0])
		assert as_string(a['value'] or { Dyn('') }) == 'error'
		assert as_int(a['timestamp'] or { Dyn(0) }) == 1012000
		ep := zk_as_map(a['endpoint'] or { Dyn('') })
		assert as_string(ep['serviceName'] or { Dyn('') }) == 'math'
		assert as_string(ep['ipv4'] or { Dyn('x') }) == ''
	}
}

fn test_zipkin_flush_builds_request() {
	mut e := new_zipkin_test_exporter({
		'interval': Dyn(0)
	})
	assert !e.has_timer
	s := zipkin_test_span('math.add', 'abcdef1234567890cc', '')
	e.span_finished(&s)!
	assert e.queue.len == 0
	assert e.requests.len == 1
	req := e.requests[0]
	assert req.url == 'http://localhost:9411/api/v2/spans'
	assert req.method == 'post'
	assert req.headers['Content-Type'] == 'application/json'
	assert req.body.contains('"math.add"')
	assert e.messages[0].contains('TODO(port)')
	assert e.messages[0].contains('1 spans')
}

fn test_zipkin_custom_base_url_and_manual_flush() {
	mut e := new_zipkin_test_exporter({
		'baseURL': Dyn('http://zipkin:9411')
		'headers': Dyn(map[string]Dyn{
			'Content-Type': Dyn('application/json')
			'X-Test':       Dyn('1')
		})
	})
	s := zipkin_test_span('math.add', 'abcdef1234567890dd', '')
	e.span_finished(&s)!
	assert e.queue.len == 1
	assert e.requests.len == 0
	data := e.flush()
	assert data.len == 1
	assert e.queue.len == 0
	assert e.requests.len == 1
	assert e.requests[0].url == 'http://zipkin:9411/api/v2/spans'
	assert e.requests[0].headers['X-Test'] == '1'
	// пустая очередь — flush ничего не делает
	assert e.flush().len == 0
	e.stop()!
	assert !e.has_timer
}

fn test_zipkin_default_tags_and_ids() {
	e := new_zipkin_test_exporter({
		'defaultTags': Dyn(map[string]Dyn{
			'env': Dyn('test')
			'num': Dyn(42)
		})
	})
	s := zipkin_test_span('math.add', 'abcdef1234567890ee', '')
	p := e.make_payload(&s)
	tags := zk_as_map(p['tags'] or { Dyn('') })
	assert as_string(tags['env'] or { Dyn('') }) == 'test'
	assert as_string(tags['num'] or { Dyn('') }) == '42'
	assert e.convert_id('abcd-ef01-2345-6789-aaaa') == 'abcdef0123456789'
	assert e.convert_id('') == ''
	assert e.convert_time(1000) == 1000000
}

fn test_zipkin_parent_and_no_service() {
	e := new_zipkin_test_exporter(none)
	s := zipkin_test_span('math.add', 'abcdef1234567890aa', '1122334455667788bb')
	p := e.make_payload(&s)
	assert as_string(p['parentId'] or { Dyn('') }) == '1122334455667788'
	mut s2 := new_span('orphan', SpanOptions{
		id: 'abcdef1234567890ff'
	})
	s2.start(1000)
	s2.finish(1001)
	p2 := e.make_payload(&s2)
	le := zk_as_map(p2['localEndpoint'] or { Dyn('') })
	assert is_null(le['serviceName'] or { Dyn('') })
	tags := zk_as_map(p2['tags'] or { Dyn('') })
	assert is_null(tags['service'] or { Dyn('') })
}

// case: unit/tracing/exporters/zipkin.spec.js#02-should-create-with-custom-options
fn test_zipkin_custom_options() {
	e := new_zipkin_test_exporter({
		'baseURL':        Dyn('http://zipkin-server:9411')
		'interval':       Dyn(10)
		'payloadOptions': Dyn(map[string]Dyn{'debug': Dyn(true)})
		'defaultTags':    Dyn(map[string]Dyn{'a': Dyn(5)})
		'headers':        Dyn(map[string]Dyn{'X-B3-Sampled': Dyn(0)})
	})
	assert as_string(e.BaseTraceExporter.opts['baseURL'] or { Dyn('') }) == 'http://zipkin-server:9411'
	assert as_int(e.BaseTraceExporter.opts['interval'] or { Dyn(0) }) == 10
	assert as_bool(zk_as_map(e.BaseTraceExporter.opts['payloadOptions'] or { Dyn('') })['debug'] or {
		Dyn(false)
	})
	assert as_int(zk_as_map(e.BaseTraceExporter.opts['headers'] or { Dyn('') })['X-B3-Sampled'] or {
		Dyn(-1)
	}) == 0
	assert as_int(zk_as_map(e.BaseTraceExporter.opts['defaultTags'] or { Dyn('') })['a'] or {
		Dyn(0)
	}) == 5
}
