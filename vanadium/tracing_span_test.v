module vanadium

import time

// Тесты поведения `Span` (порт `src/tracing/span.js`).
// Время старта/финиша задаётся явно, поэтому проверки детерминированы.

// ---- хелперы для Dyn ----

fn sp_str(v Dyn) string {
	return v as string
}

fn sp_int(v Dyn) int {
	return v as int
}

fn sp_bool(v Dyn) bool {
	return v as bool
}

fn sp_f64(v Dyn) f64 {
	return v as f64
}

fn sp_map(v Dyn) map[string]Dyn {
	return v as map[string]Dyn
}

// ---- подставки вместо Tracer ----

@[heap]
struct SpRecorder {
mut:
	started    []string
	finished   []string
	messages   []string
	generated  int
	start_calls int
	last_child_trace_id string
	last_child_parent_id string
}

fn (mut r SpRecorder) on_started(s &Span) {
	r.started << s.name
}

fn (mut r SpRecorder) on_finished(s &Span) {
	r.finished << s.name
}

fn (mut r SpRecorder) log(level string, message string, fields map[string]Dyn) {
	r.messages << message
}

fn (mut r SpRecorder) next_id() string {
	r.generated++
	return 'gen-${r.generated}'
}

fn (mut r SpRecorder) child(name string, opts SpanOptions) &Span {
	r.start_calls++
	r.last_child_trace_id = opts.trace_id
	r.last_child_parent_id = opts.parent_id
	mut sp := new_span(name, opts)
	return sp.start(5_000)
}

fn sp_never_sample(s &Span) bool {
	return false
}

fn sp_always_sample(s &Span) bool {
	return true
}

// ---- конструктор ----

fn test_span_defaults() {
	s := new_span('my-span', SpanOptions{})

	assert s.name == 'my-span'
	assert s.typ == 'custom'
	assert s.id != ''
	assert s.trace_id == s.id
	assert s.parent_id == ''
	assert s.priority == 5
	assert s.sampled == true
	assert s.flags == 1
	assert s.start_time == 0
	assert s.finish_time == 0
	assert s.duration == 0.0
	assert s.has_error == false
	assert s.logs.len == 0
	assert s.tags.len == 0
	assert s.is_active() == true
}

fn test_span_explicit_ids() {
	s := new_span('child', SpanOptions{
		id: 'span-1'
		trace_id: 'trace-1'
		parent_id: 'parent-1'
	})
	assert s.id == 'span-1'
	assert s.trace_id == 'trace-1'
	assert s.parent_id == 'parent-1'
}

fn test_span_type_and_priority() {
	s := new_span('db.query', SpanOptions{ typ: 'db', priority: 2 })
	assert s.typ == 'db'
	assert s.priority == 2
}

fn test_span_service_as_string() {
	s := new_span('x', SpanOptions{ service: 'users' })
	assert s.service.name == 'users'
	assert s.service.full_name == 'users'
	assert s.service.version == ''
}

fn test_span_service_as_object() {
	s := new_span('x', SpanOptions{
		service_info: SpanServiceInfo{
			name: 'users'
			version: '2'
			full_name: 'v2.users'
		}
	})
	assert s.service.name == 'users'
	assert s.service.version == '2'
	assert s.service.full_name == 'v2.users'
}

fn test_span_sampled_can_be_disabled() {
	s := new_span('x', SpanOptions{ sampled: false, has_sampled: true })
	assert s.sampled == false
	assert s.flags == 0
}

fn test_span_uses_host_sampler() {
	host := SpanHost{ should_sample: SpanSampler(sp_never_sample) }
	s := new_span_with_host('x', SpanOptions{}, host)
	assert s.sampled == false
	assert s.flags == 0

	host2 := SpanHost{ should_sample: SpanSampler(sp_always_sample) }
	s2 := new_span_with_host('x', SpanOptions{}, host2)
	assert s2.sampled == true
}

fn test_span_uses_host_id_generator() {
	mut rec := &SpRecorder{}
	host := SpanHost{ generate_id: SpanIDGenerator(rec.next_id) }
	s := new_span_with_host('x', SpanOptions{}, host)
	assert s.id == 'gen-1'
	assert s.trace_id == 'gen-1'
	assert rec.generated == 1
}

fn test_span_default_tags_then_tags() {
	s := new_span('x', SpanOptions{
		default_tags: map[string]Dyn{'env': 'prod', 'node': 'n1'}
		tags: map[string]Dyn{'node': 'n2'}
	})
	assert sp_str(s.tags['env']) == 'prod'
	// tags применяются после defaultTags и перекрывают их.
	assert sp_str(s.tags['node']) == 'n2'
	assert s.tags.len == 2
}

// ---- теги ----

fn test_span_add_set_tags() {
	mut s := new_span('x', SpanOptions{})
	s.add_tags(map[string]Dyn{'a': 1})
	s.set_tag('b', 'two')
	s.set_tags(map[string]Dyn{'c': true})

	assert sp_int(s.tags['a']) == 1
	assert sp_str(s.tags['b']) == 'two'
	assert sp_bool(s.tags['c']) == true
	assert s.tags.len == 3

	// add_tags сливает, а не заменяет карту целиком.
	s.add_tags(map[string]Dyn{'d': 4})
	assert s.tags.len == 4
}

// ---- старт/финиш/время ----

fn test_span_start_and_finish() {
	mut s := new_span('op', SpanOptions{})
	s.start(1_000)
	assert s.start_time == 1_000
	assert s.start_ticks > 0
	assert s.is_active() == true
	// get_time() = start_time + монотонный сдвиг, т.е. не меньше start_time.
	assert s.get_time() >= 1_000

	s.finish(1_250)
	assert s.finish_time == 1_250
	assert s.duration == 250.0
	assert s.is_active() == false
}

fn test_span_start_now_uses_wall_clock() {
	mut s := new_span('op', SpanOptions{})
	before := time.now().unix_milli()
	s.start_now()
	after := time.now().unix_milli()
	assert s.start_time >= before
	assert s.start_time <= after
}

fn test_span_finish_now_uses_current_time() {
	mut s := new_span('op', SpanOptions{})
	s.start(1_000)
	s.finish_now()
	assert s.finish_time >= 1_000
	assert s.duration == f64(s.finish_time - 1_000)
}

// ---- логи ----

fn test_span_log_records_entries() {
	mut s := new_span('op', SpanOptions{})
	s.start(1_000)
	s.log_at('first', map[string]Dyn{'k': 'v'}, 1_100)
	s.log_at('second', map[string]Dyn{}, 1_200)

	assert s.logs.len == 2
	assert s.logs[0].name == 'first'
	assert sp_str(s.logs[0].fields['k']) == 'v'
	assert s.logs[0].time == 1_100
	assert s.logs[0].elapsed == 100
	assert s.logs[1].name == 'second'
	assert s.logs[1].fields.len == 0
	assert s.logs[1].elapsed == 200
}

fn test_span_log_uses_current_time() {
	mut s := new_span('op', SpanOptions{})
	s.start(1_000)
	s.log('event', map[string]Dyn{})
	assert s.logs.len == 1
	assert s.logs[0].time >= 1_000
}

// ---- ошибки ----

fn test_span_set_error_message() {
	mut s := new_span('op', SpanOptions{})
	s.set_error('boom')
	assert s.has_error == true
	assert s.error_is_flag == false
	assert s.error_message == 'boom'
}

fn test_span_set_error_flag() {
	mut s := new_span('op', SpanOptions{})
	// JS: setError(null) → error = true.
	s.set_error('')
	assert s.has_error == true
	assert s.error_is_flag == true
	assert s.error_message == ''
}

// ---- хуки хоста ----

fn test_span_notifies_host() {
	mut rec := &SpRecorder{}
	host := SpanHost{
		span_started: SpanNotifier(rec.on_started)
		span_finished: SpanNotifier(rec.on_finished)
		logger: SpanLogger(rec.log)
	}
	mut s := new_span_with_host('traced', SpanOptions{}, host)
	s.start(1_000)
	s.log('hello', map[string]Dyn{})
	s.finish(1_100)

	assert rec.started.len == 1
	assert rec.started[0] == 'traced'
	assert rec.finished.len == 1
	assert rec.finished[0] == 'traced'
	assert rec.messages.len == 3
	assert rec.messages[0].contains("Span 'traced' is started")
	assert rec.messages[1].contains('new log event: hello')
	assert rec.messages[2].contains('is finished')
}

// ---- дочерние спаны ----

fn test_span_start_span_inherits_trace_context() {
	parent := new_span('parent', SpanOptions{
		id: 'p1'
		trace_id: 't1'
		service_info: SpanServiceInfo{ name: 'svc', full_name: 'svc' }
	})
	child := parent.start_span('child', SpanOptions{})

	assert child.name == 'child'
	assert child.trace_id == 't1'
	assert child.parent_id == 'p1'
	assert child.sampled == parent.sampled
	assert child.service.name == 'svc'
	// Дочерний спан уже стартовал (JS: tracer.startSpan стартует спан).
	assert child.start_time > 0
	assert child.is_active() == true
}

fn test_span_start_span_keeps_explicit_overrides() {
	parent := new_span('parent', SpanOptions{ id: 'p1', trace_id: 't1' })
	child := parent.start_span('child', SpanOptions{
		id: 'c1'
		parent_id: 'other'
		sampled: false
		has_sampled: true
	})
	assert child.id == 'c1'
	assert child.parent_id == 'p1' // parentID всегда перезаписывается
	assert child.sampled == false
}

fn test_span_start_span_uses_host_starter() {
	mut rec := &SpRecorder{}
	host := SpanHost{ start_span: SpanStarter(rec.child) }
	parent := new_span_with_host('parent', SpanOptions{ id: 'p1', trace_id: 't1' }, host)
	child := parent.start_span('child', SpanOptions{})

	assert rec.start_calls == 1
	assert rec.last_child_trace_id == 't1'
	assert rec.last_child_parent_id == 'p1'
	assert child.name == 'child'
	assert child.start_time == 5_000
}

// ---- to_json / str ----

fn test_span_to_json() {
	mut s := new_span('db', SpanOptions{
		id: 's1'
		trace_id: 't1'
		parent_id: 'p0'
		typ: 'db'
		priority: 3
		service: 'users'
		tags: map[string]Dyn{'db': 'pg'}
	})
	s.start(1_000)
	s.log_at('query', map[string]Dyn{'sql': 'select 1'}, 1_050)
	s.set_error('timeout')
	s.finish(1_200)

	j := s.to_json()
	assert sp_str(j['name']) == 'db'
	assert sp_str(j['type']) == 'db'
	assert sp_str(j['id']) == 's1'
	assert sp_str(j['traceID']) == 't1'
	assert sp_str(j['parentID']) == 'p0'
	assert sp_int(j['priority']) == 3
	assert sp_bool(j['sampled']) == true
	assert sp_int(j['flags']) == 1
	assert sp_int(j['startTime']) == 1_000
	assert sp_int(j['finishTime']) == 1_200
	assert sp_f64(j['duration']) == 200.0
	assert sp_str(j['error']) == 'timeout'

	svc := sp_map(j['service'])
	assert sp_str(svc['name']) == 'users'

	tags := sp_map(j['tags'])
	assert sp_str(tags['db']) == 'pg'

	logs := j['logs'] as []Dyn
	assert logs.len == 1
	entry := logs[0] as map[string]Dyn
	assert sp_str(entry['name']) == 'query'
	assert sp_int(entry['elapsed']) == 50
}

fn test_span_to_json_without_error() {
	s := new_span('x', SpanOptions{})
	j := s.to_json()
	assert sp_bool(j['error']) == false
	assert sp_int(j['startTime']) == 0
	assert sp_int(j['finishTime']) == 0
}

fn test_span_to_json_error_flag() {
	mut s := new_span('x', SpanOptions{})
	s.set_error('')
	j := s.to_json()
	assert sp_bool(j['error']) == true
}

fn test_span_str() {
	s := new_span('db', SpanOptions{ id: 's1', trace_id: 't1' })
	assert s.str().contains("name='db'")
	assert s.str().contains("id='s1'")
	assert s.str().contains("traceID='t1'")
}
