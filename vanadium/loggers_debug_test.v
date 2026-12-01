module vanadium

// Тесты для `vanadium/loggers_debug.v` (порт `src/loggers/debug.js`).

fn test_debug_defaults() {
	l := new_debug_logger(none)
	assert as_string(l.opts.level) == 'info'
	assert l.opts.namespace == 'moleculer'
	assert l.opts.enabled
	assert !l.is_library_available()
	assert l.missing_library_message().contains("'debug' package is missing")
}

fn test_debug_namespace() {
	l := new_debug_logger(DebugLoggerOpts{
		level: Dyn('info')
	})
	assert l.namespace_for('') == 'moleculer'
	assert l.namespace_for('api') == 'moleculer:api'
	mut b := map[string]Dyn{}
	b['mod'] = Dyn('api')
	assert l.render_line(b, 'info', [Dyn('hello')]) == 'moleculer:api hello'
}

fn test_debug_custom_namespace() {
	l := new_debug_logger(DebugLoggerOpts{
		level:     Dyn('info')
		namespace: 'svc'
	})
	assert l.namespace_for('db') == 'svc:db'
}

fn test_debug_writes_line() {
	mut sink := MemoryLoggerSink{}
	mut l := new_debug_logger(DebugLoggerOpts{
		level: Dyn('info')
	})
	l.set_sink(&sink)
	mut b := map[string]Dyn{}
	b['mod'] = Dyn('api')
	mut c := l.child(b)
	c.info('debug message')
	assert sink.lines.len == 1
	assert sink.last() == 'moleculer:api debug message'
}

fn test_debug_level_filtering() {
	mut sink := MemoryLoggerSink{}
	mut l := new_debug_logger(DebugLoggerOpts{
		level: Dyn('warn')
	})
	l.set_sink(&sink)
	l.info('dropped')
	l.debug('dropped')
	l.warn('kept')
	assert sink.lines.len == 1
	assert sink.last().contains('kept')
}

fn test_debug_disabled() {
	mut sink := MemoryLoggerSink{}
	mut l := new_debug_logger(DebugLoggerOpts{
		level:   Dyn('info')
		enabled: false
	})
	l.set_sink(&sink)
	l.info('silent')
	assert sink.lines.len == 0
}

fn test_debug_get_log_handler() {
	mut sink := MemoryLoggerSink{}
	mut l := new_debug_logger(DebugLoggerOpts{
		level: Dyn('info')
	})
	l.set_sink(&sink)
	mut b := map[string]Dyn{}
	b['mod'] = Dyn('api')
	h := l.get_log_handler(b) or { panic('handler expected') }
	h('info', [Dyn('via handler')])
	assert sink.lines.len == 1
	assert sink.last() == 'moleculer:api via handler'
}

fn test_debug_object_arguments() {
	mut sink := MemoryLoggerSink{}
	mut l := new_debug_logger(DebugLoggerOpts{
		level: Dyn('info')
	})
	l.set_sink(&sink)
	mut obj := map[string]Dyn{}
	obj['a'] = Dyn(1)
	mut args := []Dyn{}
	args << Dyn(obj)
	l.log('info', args)
	assert sink.last() == 'moleculer { a: 1 }'
}
