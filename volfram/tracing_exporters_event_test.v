// Тесты для volfram/tracing_exporters_event.v
// Порт references/moleculer/src/tracing/exporters/event.js
module volfram

struct EventFakeTracer {}

fn (t EventFakeTracer) broker_ref() Dyn {
	return null_value()
}

fn (t EventFakeTracer) logger_ref() Dyn {
	return null_value()
}

fn (t EventFakeTracer) error_fields() []string {
	return ['name', 'message', 'stack']
}

fn new_event_test_exporter(opts ?map[string]Dyn) EventTraceExporter {
	mut e := new_event_trace_exporter(opts)
	e.init(EventFakeTracer{})
	return e
}

fn ev_span(name string, id string, parent_id string) Span {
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

fn event_as_map(d Dyn) map[string]Dyn {
	if d is map[string]Dyn {
		return d
	}
	return map[string]Dyn{}
}

// case: unit/tracing/exporters/event.spec.js#01-should-create-with-default-options
fn test_event_defaults() {
	e := new_event_test_exporter(none)
	assert as_string(e.BaseTraceExporter.opts['eventName'] or { Dyn('') }) == '$tracing.spans'
	assert !as_bool(e.BaseTraceExporter.opts['sendStartSpan'] or { Dyn(true) })
	assert as_bool(e.BaseTraceExporter.opts['sendFinishSpan'] or { Dyn(false) })
	assert !as_bool(e.BaseTraceExporter.opts['broadcast'] or { Dyn(true) })
	assert as_int(e.BaseTraceExporter.opts['interval'] or { Dyn(0) }) == 5
	assert e.has_timer
	assert e.queue.len == 0
}

fn test_event_immediate_flush_without_timer() {
	mut e := new_event_test_exporter({
		'interval': Dyn(0)
	})
	assert !e.has_timer
	s := ev_span('math.add', 'id-1', '')
	e.span_finished(&s)!
	// flush случился сразу: очередь пуста, батч сохранён
	assert e.queue.len == 0
	assert e.sent.len == 1
	assert e.sent[0].data.len == 1
	assert e.sent[0].event_name == '$tracing.spans'
	assert e.messages.len == 1
	assert e.messages[0].contains('events.')
}

fn test_event_payload_fields() {
	mut e := new_event_test_exporter({
		'interval': Dyn(0)
	})
	s := ev_span('math.add', 'id-2', '')
	e.span_finished(&s)!
	payload := event_as_map(e.sent[0].data[0])
	assert as_string(payload['name'] or { Dyn('') }) == 'math.add'
	assert as_string(payload['type'] or { Dyn('') }) == 'custom'
	assert as_string(payload['id'] or { Dyn('') }) == 'id-2'
	assert as_string(payload['traceID'] or { Dyn('') }) == 'id-2'
	assert is_null(payload['parentID'] or { Dyn('') })
	assert as_int(payload['priority'] or { Dyn(0) }) == 5
	assert as_bool(payload['sampled'] or { Dyn(false) })
	assert as_int(payload['startTime'] or { Dyn(0) }) == 1000
	assert as_int(payload['finishTime'] or { Dyn(0) }) == 1012
	assert as_f64(payload['duration'] or { Dyn(0.0) }) == 12.0
	assert is_null(payload['error'] or { Dyn('') })
	service := event_as_map(payload['service'] or { Dyn('') })
	assert as_string(service['fullName'] or { Dyn('') }) == 'math'
	logs := payload['logs'] or { Dyn('') }
	if logs is []Dyn {
		assert logs.len == 0
	}
	tags := event_as_map(payload['tags'] or { Dyn('') })
	assert 'action' in tags
}

fn test_event_send_finish_span_disabled() {
	mut e := new_event_test_exporter({
		'interval':       Dyn(0)
		'sendFinishSpan': Dyn(false)
	})
	s := ev_span('math.add', 'id-3', '')
	e.span_finished(&s)!
	assert e.queue.len == 0
	assert e.sent.len == 0
	e.flush()
	assert e.sent.len == 0
}

fn test_event_send_start_span_enabled() {
	mut e := new_event_test_exporter({
		'interval':      Dyn(0)
		'sendStartSpan': Dyn(true)
	})
	s := ev_span('math.add', 'id-4', '')
	e.span_started(&s)!
	assert e.sent.len == 1
	payload := event_as_map(e.sent[0].data[0])
	assert as_string(payload['id'] or { Dyn('') }) == 'id-4'
}

fn test_event_skips_own_event_and_broadcast() {
	mut e := new_event_test_exporter({
		'interval':  Dyn(0)
		'broadcast': Dyn(true)
		'eventName': Dyn('$tracing.spans')
	})
	mut own := ev_span('own', 'id-5', '')
	own.set_tag('eventName', Dyn('$tracing.spans'))
	e.span_finished(&own)!
	assert e.sent.len == 0
	s := ev_span('math.add', 'id-6', '')
	e.span_finished(&s)!
	assert e.sent.len == 1
	assert e.sent[0].broadcast
	assert e.messages[0].contains('broadcast events.')
}

fn test_event_error_payload() {
	mut e := new_event_test_exporter({
		'interval': Dyn(0)
	})
	mut s := ev_span('failing', 'id-7', '')
	s.set_error('boom')
	e.span_finished(&s)!
	payload := event_as_map(e.sent[0].data[0])
	err := payload['error'] or { Dyn('') }
	if err is map[string]Dyn {
		err_map := event_as_map(payload['error'] or { Dyn('') })
		assert as_string(err_map['message'] or { Dyn('') }) == 'boom'
	} else {
		assert false
	}
}

fn test_event_stop_and_manual_flush() {
	mut e := new_event_test_exporter(none)
	assert e.has_timer
	// с «таймером» спан копится в очереди до ручного flush
	s := ev_span('math.add', 'id-8', '')
	e.span_finished(&s)!
	assert e.queue.len == 1
	assert e.sent.len == 0
	data := e.flush()
	assert data.len == 1
	assert e.queue.len == 0
	assert e.sent.len == 1
	assert e.spans.len == 0
	// после stop() «таймера» нет — flush происходит сразу
	e.stop()!
	assert !e.has_timer
	s2 := ev_span('math.add', 'id-9', '')
	e.span_finished(&s2)!
	assert e.queue.len == 0
	assert e.sent.len == 2
}

// case: unit/tracing/exporters/event.spec.js#02-should-create-with-custom-options
fn test_event_custom_options() {
	e := new_event_test_exporter({
		'eventName':      Dyn('my-tracing.spans')
		'sendStartSpan':  Dyn(true)
		'sendFinishSpan': Dyn(true)
		'broadcast':      Dyn(true)
		'interval':       Dyn(10)
		'defaultTags':    Dyn(map[string]Dyn{'a': Dyn(5)})
	})
	assert as_string(e.BaseTraceExporter.opts['eventName'] or { Dyn('') }) == 'my-tracing.spans'
	assert as_bool(e.BaseTraceExporter.opts['sendStartSpan'] or { Dyn(false) })
	assert as_bool(e.BaseTraceExporter.opts['sendFinishSpan'] or { Dyn(false) })
	assert as_bool(e.BaseTraceExporter.opts['broadcast'] or { Dyn(false) })
	assert as_int(e.BaseTraceExporter.opts['interval'] or { Dyn(0) }) == 10
	assert as_int(event_as_map(e.BaseTraceExporter.opts['defaultTags'] or { Dyn('') })['a'] or {
		Dyn(0)
	}) == 5
}
