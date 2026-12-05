// Тесты для volfram/tracing_exporters_datadog.v
// Порт references/moleculer/src/tracing/exporters/datadog.js
module volfram

struct DatadogFakeTracer {}

fn (t DatadogFakeTracer) broker_ref() Dyn {
	return null_value()
}

fn (t DatadogFakeTracer) logger_ref() Dyn {
	return null_value()
}

fn (t DatadogFakeTracer) error_fields() []string {
	return ['name', 'message', 'stack']
}

fn new_dd_test_exporter(opts ?map[string]Dyn) DatadogTraceExporter {
	mut e := new_datadog_trace_exporter(opts)
	e.init(DatadogFakeTracer{})
	return e
}

fn dd_span(name string, id string, parent_id string, trace_id string) Span {
	mut s := new_span(name, SpanOptions{
		id:           id
		parent_id:    parent_id
		trace_id:     trace_id
		service_info: SpanServiceInfo{
			name:      'math'
			full_name: 'math'
		}
		tags:         map[string]Dyn{
			'action': Dyn(map[string]Dyn{
				'name': Dyn('math.add')
			})
		}
	})
	s.start(1000)
	s.finish(1012)
	return s
}

fn dd_as_map(d Dyn) map[string]Dyn {
	if d is map[string]Dyn {
		return d
	}
	return map[string]Dyn{}
}

// case: unit/tracing/exporters/datadog.spec.js#01-should-create-with-default-options
fn test_dd_defaults_and_init_message() {
	e := new_dd_test_exporter(none)
	assert as_string(e.BaseTraceExporter.opts['agentUrl'] or { Dyn('') }) == datadog_default_agent_url
	assert as_string(e.BaseTraceExporter.opts['samplingPriority'] or { Dyn('') }) == 'AUTO_KEEP'
	assert !e.available
	assert e.messages.len == 1
	assert e.messages[0].contains('dd-trace')
	assert e.queue.len == 0
}

fn test_dd_span_lifecycle() {
	mut e := new_dd_test_exporter(none)
	s := dd_span('math.add', '0000000000000001', '', '0000000000000001')
	// не начатый спан игнорируется, как в JS (нет span.meta.datadog)
	e.span_finished(&s)!
	assert e.queue.len == 0
	e.span_started(&s)!
	assert s.id in e.started
	e.span_finished(&s)!
	assert e.queue.len == 1
	assert s.id !in e.started
	data := e.flush()
	assert data.len == 1
	assert e.queue.len == 0
	assert e.flush().len == 0
}

fn test_dd_payload_fields() {
	mut e := new_dd_test_exporter(none)
	s := dd_span('math.add', '0000000000000002', '', '0000000000000002')
	e.span_started(&s)!
	e.span_finished(&s)!
	data := e.flush()
	m := dd_as_map(data[0])
	assert as_string(m['name'] or { Dyn('') }) == 'math.add'
	assert as_string(m['resource'] or { Dyn('') }) == 'math.add'
	assert as_string(m['service'] or { Dyn('') }) == 'math'
	assert as_string(m['type'] or { Dyn('') }) == 'custom'
	assert as_int(m['trace_id'] or { Dyn(-1) }) == 2
	assert as_int(m['span_id'] or { Dyn(-1) }) == 2
	assert is_null(m['parent_id'] or { Dyn('') })
	assert as_int(m['start'] or { Dyn(0) }) == 1000 * 1000000
	assert as_int(m['duration'] or { Dyn(0) }) == 12 * 1000000
	assert as_int(m['error'] or { Dyn(-1) }) == 0
	meta := dd_as_map(m['meta'] or { Dyn(map[string]Dyn{}) })
	assert as_string(meta['span.kind'] or { Dyn('') }) == 'server'
	assert as_string(meta['sampling.priority'] or { Dyn('') }) == 'AUTO_KEEP'
}

fn test_dd_parent_and_tag_override() {
	mut e := new_dd_test_exporter(none)
	mut c := dd_span('child', '0000000000000003', '0000000000000002', '0000000000000002')
	c.set_tag('type', Dyn('db'))
	c.set_tag('sampling.priority', Dyn(1))
	e.span_started(&c)!
	e.span_finished(&c)!
	data := e.flush()
	m := dd_as_map(data[0])
	assert as_int(m['parent_id'] or { Dyn(0) }) == 2
	assert as_string(m['type'] or { Dyn('') }) == 'db'
	meta := dd_as_map(m['meta'] or { Dyn(map[string]Dyn{}) })
	assert as_int(meta['sampling.priority'] or { Dyn(0) }) == 1
}

fn test_dd_error_and_logs() {
	mut e := new_dd_test_exporter(none)
	mut s := dd_span('failing', '0000000000000004', '', '0000000000000004')
	s.set_error('boom')
	s.log_at('cache-miss', map[string]Dyn{
		'key': Dyn('users')
	}, 1005)
	e.span_started(&s)!
	e.span_finished(&s)!
	data := e.flush()
	m := dd_as_map(data[0])
	assert as_int(m['error'] or { Dyn(0) }) == 1
	meta := dd_as_map(m['meta'] or { Dyn(map[string]Dyn{}) })
	assert as_string(meta['error.message'] or { Dyn('') }) == 'boom'
	if m['logs'] or { Dyn('') } is []Dyn {
		logs := m['logs'] or { Dyn([]Dyn{}) }
		if logs is []Dyn {
			assert logs.len == 1
			entry := dd_as_map(logs[0])
			assert as_string(entry['event'] or { Dyn('') }) == 'cache-miss'
			assert as_int(entry['time'] or { Dyn(0) }) == 1005
		}
	}
}

fn test_dd_convert_id() {
	assert datadog_trace_convert_id('0000000000000002', 16) or { i64(-1) } == i64(2)
	assert datadog_trace_convert_id('0abcdef0-1234-5678', 16) or { i64(-1) } == i64(0x0abcdef012345678)
	// больше 16 hex-цифр обрезается
	assert datadog_trace_convert_id('0000000000000002ffff', 16) or { i64(-1) } == i64(2)
	if _ := datadog_trace_convert_id('', 16) {
		assert false
	}
	if _ := datadog_trace_convert_id('xyz', 16) {
		assert false
	}
}

fn test_dd_add_tags_recursive() {
	mut e := new_dd_test_exporter(none)
	mut arr := []Dyn{}
	arr << Dyn('a')
	arr << Dyn('b')
	mut target := map[string]Dyn{}
	e.add_tags(mut target, 'root', Dyn(map[string]Dyn{
		'nested': Dyn(map[string]Dyn{
			'leaf': Dyn(1)
		})
		'arr':    Dyn(arr)
	}), '')
	assert as_int(target['root.nested.leaf'] or { Dyn(0) }) == 1
	assert as_string(target['root.arr.0'] or { Dyn('') }) == 'a'
	assert as_string(target['root.arr.1'] or { Dyn('') }) == 'b'
	mut prefixed := map[string]Dyn{}
	e.add_tags(mut prefixed, 'error', Dyn(map[string]Dyn{
		'message': Dyn('oops')
	}), 'span')
	assert as_string(prefixed['span.error.message'] or { Dyn('') }) == 'oops'
}

fn test_dd_stop_clears() {
	mut e := new_dd_test_exporter(none)
	s := dd_span('math.add', '0000000000000005', '', '0000000000000005')
	e.span_started(&s)!
	e.span_finished(&s)!
	assert e.queue.len == 1
	e.stop()!
	assert e.queue.len == 0
	assert e.started.len == 0
}

fn test_dd_payload_json() {
	mut e := new_dd_test_exporter(none)
	s := dd_span('math.add', '0000000000000006', '', '0000000000000006')
	e.span_started(&s)!
	e.span_finished(&s)!
	data := e.flush()
	text := datadog_trace_payload_json(data)
	assert text.starts_with('[')
	assert text.contains('"name":"math.add"')
	assert text.contains('"meta":{')
}

// case: unit/tracing/exporters/datadog.spec.js#02-should-create-with-custom-options
fn test_dd_custom_options() {
	e := new_dd_test_exporter({
		'agentUrl':         Dyn('http://datadog-agent:8126')
		'env':              Dyn('testing')
		'samplingPriority': Dyn('USER_KEEP')
		'tracerOptions':    Dyn(map[string]Dyn{'b': Dyn(10)})
		'defaultTags':      Dyn(map[string]Dyn{'c': Dyn(15)})
	})
	assert as_string(e.BaseTraceExporter.opts['agentUrl'] or { Dyn('') }) == 'http://datadog-agent:8126'
	assert as_string(e.BaseTraceExporter.opts['env'] or { Dyn('') }) == 'testing'
	assert as_string(e.BaseTraceExporter.opts['samplingPriority'] or { Dyn('') }) == 'USER_KEEP'
	assert as_int(dd_as_map(e.BaseTraceExporter.opts['tracerOptions'] or { Dyn('') })['b'] or {
		Dyn(0)
	}) == 10
	assert as_int(dd_as_map(e.BaseTraceExporter.opts['defaultTags'] or { Dyn('') })['c'] or {
		Dyn(0)
	}) == 15
}
