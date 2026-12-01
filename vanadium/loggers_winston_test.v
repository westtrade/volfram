module vanadium

// Тесты для `vanadium/loggers_winston.v` (порт `src/loggers/winston.js`).

fn test_winston_defaults() {
	l := new_winston_logger(none)
	assert as_string(l.opts.level) == 'info'
	assert l.opts.default_level == 'silly'
	assert !l.is_library_available()
	assert l.missing_library_message().contains("'winston' package is missing")
}

fn test_winston_line_format() {
	mut sink := MemoryLoggerSink{}
	mut l := new_winston_logger(WinstonLoggerOpts{
		level: Dyn('info')
	})
	l.set_sink(&sink)
	mut b := map[string]Dyn{}
	b['mod'] = Dyn('api')
	mut c := l.child(b)
	c.info('winston message')
	assert sink.lines.len == 1
	line := sink.last()
	assert line.contains('INFO api winston message')
}

fn test_winston_level_mapping() {
	assert winston_level_for('silly') == 'trace'
	assert winston_level_for('verbose') == 'trace'
	assert winston_level_for('http') == 'trace'
	assert winston_level_for('debug') == 'debug'
	assert winston_level_for('info') == 'info'
	assert winston_level_for('warn') == 'warn'
	assert winston_level_for('error') == 'error'
	assert winston_level_for('unknown') == 'info'
}

fn test_winston_level_for_methods() {
	l := new_winston_logger(WinstonLoggerOpts{
		level:         Dyn('info')
		default_level: 'silly'
	})
	assert l.level_for('fatal') == 'error'
	assert l.level_for('error') == 'error'
	assert l.level_for('trace') == 'silly'
	assert l.level_for('info') == 'info'
}

fn test_winston_level_filtering() {
	mut sink := MemoryLoggerSink{}
	mut l := new_winston_logger(WinstonLoggerOpts{
		level: Dyn('warn')
	})
	l.set_sink(&sink)
	l.info('dropped')
	l.debug('dropped')
	l.warn('kept')
	assert sink.lines.len == 1
	assert sink.last().contains('WARN')
}

fn test_winston_get_log_handler() {
	mut sink := MemoryLoggerSink{}
	mut l := new_winston_logger(WinstonLoggerOpts{
		level: Dyn('info')
	})
	l.set_sink(&sink)
	mut b := map[string]Dyn{}
	b['mod'] = Dyn('api')
	h := l.get_log_handler(b) or { panic('handler expected') }
	h('debug', [Dyn('filtered')])
	assert sink.lines.len == 0
	h('info', [Dyn('kept')])
	assert sink.lines.len == 1
	assert sink.last().contains('INFO api kept')
}

fn test_winston_child_inherits_sink() {
	mut sink := MemoryLoggerSink{}
	mut l := new_winston_logger(WinstonLoggerOpts{
		level: Dyn('trace')
	})
	l.set_sink(&sink)
	mut b := map[string]Dyn{}
	b['mod'] = Dyn('db')
	mut c := l.child(b)
	c.trace('child trace')
	c.fatal('child fatal')
	assert sink.lines.len == 2
	assert sink.lines[0].contains('TRACE db child trace')
	assert sink.lines[1].contains('FATAL db child fatal')
}

fn test_winston_object_argument() {
	mut sink := MemoryLoggerSink{}
	mut l := new_winston_logger(WinstonLoggerOpts{
		level: Dyn('info')
	})
	l.set_sink(&sink)
	mut obj := map[string]Dyn{}
	obj['a'] = Dyn(1)
	mut args := []Dyn{}
	args << Dyn(obj)
	l.log('info', args)
	assert sink.last().contains('{ a: 1 }')
}
