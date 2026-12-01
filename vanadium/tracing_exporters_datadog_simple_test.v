// Тесты для vanadium/tracing_exporters_datadog_simple.v
// Порт references/moleculer/src/tracing/exporters/datadog-simple.js
module vanadium

struct DatadogSimpleFakeTracer {}

fn (t DatadogSimpleFakeTracer) broker_ref() Dyn {
	return null_value()
}

fn (t DatadogSimpleFakeTracer) logger_ref() Dyn {
	return null_value()
}

fn (t DatadogSimpleFakeTracer) error_fields() []string {
	return ['name', 'message', 'stack']
}

fn new_dds_test_exporter(opts ?map[string]Dyn) DatadogSimpleTraceExporter {
	mut e := new_datadog_simple_trace_exporter(opts)
	e.init(DatadogSimpleFakeTracer{})
	return e
}

fn dds_span(name string, id string, parent_id string, trace_id string) Span {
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

fn dds_as_map(d Dyn) map[string]Dyn {
	if d is map[string]Dyn {
		return d
	}
	return map[string]Dyn{}
}

fn test_dds_defaults() {
	e := new_dds_test_exporter(none)
	assert as_string(e.BaseTraceExporter.opts['agentUrl'] or { Dyn('') }) != ''
	assert as_int(e.BaseTraceExporter.opts['interval'] or { Dyn(0) }) == 5
	assert e.queue.len == 0
	assert e.default_tags.len == 0
}

fn test_dds_span_finished_and_flush() {
	mut e := new_dds_test_exporter({
		'interval': Dyn(0)
	})
	s := dds_span('math.add', 'abcdef0123456789', '', 'abcdef0123456789')
	e.span_finished(&s)!
	assert e.queue.len == 1
	data := e.flush()
	assert data.len == 1
	assert e.queue.len == 0
	assert e.messages.len == 1
	assert e.flush().len == 0
	// payload — массив спанов
	if data[0] is []Dyn {
		assert data[0].len == 1
		m := dds_as_map(data[0][0])
		assert as_string(m['name'] or { Dyn('') }) == 'math.add'
		assert as_string(m['resource'] or { Dyn('') }) == 'math.add'
		assert as_string(m['service'] or { Dyn('') }) == 'math'
		assert as_string(m['type'] or { Dyn('') }) == 'custom'
		assert as_int(m['error'] or { Dyn(-1) }) == 0
		assert as_int(m['trace_id'] or { Dyn(-1) }) == 0xabcdef01
		assert as_int(m['span_id'] or { Dyn(-1) }) == 0xabcdef01
		assert is_null(m['parent_id'] or { Dyn('') })
		assert as_int(m['start'] or { Dyn(0) }) == 1000 * 1000000
		assert as_int(m['duration'] or { Dyn(0) }) == 12 * 1000000
	}
}

fn test_dds_convert_id_to_number() {
	assert datadog_simple_convert_id_to_number('abcdef01-2345-6789') or { i64(-1) } == i64(0xabcdef01)
	assert datadog_simple_convert_id_to_number('abc') or { i64(-1) } == i64(0xabc)
	if _ := datadog_simple_convert_id_to_number('') {
		assert false
	}
	if _ := datadog_simple_convert_id_to_number('zzz') {
		assert false
	}
}

fn test_dds_error_span_meta() {
	mut e := new_dds_test_exporter(none)
	mut s := dds_span('failing', '0000000000000001', '', '0000000000000001')
	s.set_error('boom')
	e.span_finished(&s)!
	data := e.flush()
	if data[0] is []Dyn {
		m := dds_as_map(data[0][0])
		assert as_int(m['error'] or { Dyn(0) }) == 1
		meta := dds_as_map(m['meta'] or { Dyn(map[string]Dyn{}) })
		assert as_string(meta['error.message'] or { Dyn('') }) == 'boom'
	}
}

fn test_dds_default_tags_and_span_tags() {
	mut e := new_dds_test_exporter({
		'interval':    Dyn(0)
		'defaultTags': Dyn(map[string]Dyn{
			'service.env': Dyn('test')
		})
	})
	assert as_string(e.default_tags['service.env'] or { Dyn('') }) == 'test'
	s := dds_span('math.add', '0000000000000002', '', '0000000000000002')
	e.span_finished(&s)!
	data := e.flush()
	if data[0] is []Dyn {
		m := dds_as_map(data[0][0])
		meta := dds_as_map(m['meta'] or { Dyn(map[string]Dyn{}) })
		assert as_string(meta['service.env'] or { Dyn('') }) == 'test'
		assert as_string(meta['action.name'] or { Dyn('') }) == 'math.add'
	}
}

fn test_dds_grouping_by_trace_and_stop() {
	mut e := new_dds_test_exporter(none)
	root := dds_span('root', '0000000000000010', '', '00000000000000aa')
	child := dds_span('child', '0000000000000011', '0000000000000010', '00000000000000aa')
	other := dds_span('other', '0000000000000012', '', '00000000000000bb')
	e.span_finished(&root)!
	e.span_finished(&child)!
	e.span_finished(&other)!
	data := e.generate_datadog_tracing_data()
	assert data.len == 2
	if data[0] is []Dyn && data[1] is []Dyn {
		assert data[0].len == 2
		assert data[1].len == 1
	}
	e.stop()!
	assert e.queue.len == 0
}

fn test_dds_payload_json() {
	mut e := new_dds_test_exporter(none)
	s := dds_span('math.add', '0000000000000003', '', '0000000000000003')
	e.span_finished(&s)!
	data := e.flush()
	text := datadog_simple_payload_json(data)
	assert text.starts_with('[[')
	assert text.ends_with(']]')
	assert text.contains('"name":"math.add"')
	assert text.contains('"type":"custom"')
}
