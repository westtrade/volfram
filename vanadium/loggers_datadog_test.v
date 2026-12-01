module vanadium

// Тесты для `vanadium/loggers_datadog.v` (порт `src/loggers/datadog.js`).
// HTTP-отправка не выполняется: проверяем очередь, payload и деградацию.

import os

fn test_datadog_requires_api_key() {
	if _ := new_datadog_logger(DatadogLoggerOpts{
		level: Dyn('info')
	}) {
		assert false
	} else {
		assert err.msg().contains('Datadog API key is missing')
	}
}

fn test_datadog_defaults() {
	l := new_datadog_logger(DatadogLoggerOpts{
		level:   Dyn('info')
		api_key: 'test-key'
	}) or { panic(err) }
	assert l.opts.url == 'https://http-intake.logs.datadoghq.com/api/v2/logs/'
	assert l.opts.dd_source == 'moleculer'
	assert l.opts.interval == 10000
	assert l.opts.hostname != ''
	assert l.timer_active
}

fn test_datadog_log_writes_row_and_queue() {
	mut sink := MemoryLoggerSink{}
	mut l := new_datadog_logger(DatadogLoggerOpts{
		level:   Dyn('info')
		api_key: 'test-key'
	}) or { panic(err) }
	l.set_sink(&sink)
	mut b := map[string]Dyn{}
	b['mod'] = Dyn('api')
	b['nodeID'] = Dyn('node-1')
	b['ns'] = Dyn('dev')
	l.bindings = b.clone()
	l.info('datadog message')
	assert l.pending() == 1
	assert sink.lines.len == 1
	line := sink.last()
	assert line.contains('"message":"datadog message"')
	assert line.contains('"nodeID":"node-1"')
	assert line.contains('"namespace":"dev"')
	assert line.contains('"ddsource":"moleculer"')
	assert line.contains('"ddtags":"env:,nodeID:node-1,namespace:dev"')
}

fn test_datadog_get_tags_with_service() {
	mut l := new_datadog_logger(DatadogLoggerOpts{
		level:   Dyn('info')
		api_key: 'test-key'
		env:     'prod'
	}) or { panic(err) }
	mut b := map[string]Dyn{}
	b['nodeID'] = Dyn('n1')
	b['ns'] = Dyn('users')
	b['svc'] = Dyn('users-svc')
	row := DatadogLogRow{
		ts:       0
		level:    'info'
		msg:      'x'
		bindings: b
	}
	assert l.get_tags(row) == 'env:prod,nodeID:n1,namespace:users,service:users-svc'
}

fn test_datadog_flush() {
	mut l := new_datadog_logger(DatadogLoggerOpts{
		level:   Dyn('info')
		api_key: 'test-key'
	}) or { panic(err) }
	l.info('one')
	l.info('two')
	assert l.pending() == 2
	rows := l.flush()
	assert rows.len == 2
	assert l.pending() == 0
	payload := l.flush_json()
	assert payload == ''
	l.info('three')
	payload2 := l.flush_json()
	assert payload2.starts_with('[')
	assert payload2.contains('"message":"three"')
}

fn test_datadog_handler_filters_by_level() {
	mut sink := MemoryLoggerSink{}
	mut l := new_datadog_logger(DatadogLoggerOpts{
		level:   Dyn('warn')
		api_key: 'test-key'
	}) or { panic(err) }
	l.set_sink(&sink)
	mut b := map[string]Dyn{}
	b['mod'] = Dyn('api')
	h := l.get_log_handler(b) or { panic('handler expected') }
	h('info', [Dyn('filtered')])
	assert l.pending() == 0
	h('error', [Dyn('kept')])
	assert l.pending() == 1
	assert sink.last().contains('"level":"error"')
}

fn test_datadog_stop_flushes() {
	mut l := new_datadog_logger(DatadogLoggerOpts{
		level:   Dyn('info')
		api_key: 'test-key'
	}) or { panic(err) }
	l.info('pending before stop')
	assert l.pending() == 1
	l.stop()
	assert l.pending() == 0
	assert !l.timer_active
	assert l.last_payload.contains('pending before stop')
}

fn test_datadog_api_key_from_env() {
	os.setenv('DATADOG_API_KEY', 'env-key', true)
	l := new_datadog_logger(DatadogLoggerOpts{
		level: Dyn('info')
	}) or { panic(err) }
	assert l.opts.api_key == 'env-key'
	os.unsetenv('DATADOG_API_KEY')
}

fn test_datadog_level_filtering() {
	mut sink := MemoryLoggerSink{}
	mut l := new_datadog_logger(DatadogLoggerOpts{
		level:   Dyn('error')
		api_key: 'test-key'
	}) or { panic(err) }
	l.set_sink(&sink)
	l.info('dropped')
	l.warn('dropped')
	l.error('kept')
	assert l.pending() == 1
	assert sink.lines.len == 1
}
