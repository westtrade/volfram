module vanadium

// Тесты для `vanadium/loggers_log4js.v` (порт `src/loggers/log4js.js`).

fn test_log4js_defaults() {
	l := new_log4js_logger(none)
	assert as_string(l.opts.level) == 'info'
	assert !l.configured
	assert !l.is_library_available()
	assert l.missing_library_message().contains("'log4js' package is missing")
}

fn test_log4js_line_format() {
	mut sink := MemoryLoggerSink{}
	mut l := new_log4js_logger(Log4jsLoggerOpts{
		level: Dyn('info')
	})
	l.set_sink(&sink)
	mut b := map[string]Dyn{}
	b['mod'] = Dyn('api')
	mut c := l.child(b)
	c.info('log4js message')
	assert sink.lines.len == 1
	line := sink.last()
	assert line.starts_with('[')
	assert line.contains('[INFO]')
	assert line.contains('API - log4js message')
}

fn test_log4js_level_filtering() {
	mut sink := MemoryLoggerSink{}
	mut l := new_log4js_logger(Log4jsLoggerOpts{
		level: Dyn('error')
	})
	l.set_sink(&sink)
	l.info('dropped')
	l.warn('dropped')
	l.error('kept')
	assert sink.lines.len == 1
	assert sink.last().contains('[ERROR]')
}

fn test_log4js_configure_flag() {
	mut cfg := map[string]Dyn{}
	cfg['appenders'] = Dyn('console')
	l := new_log4js_logger(Log4jsLoggerOpts{
		level:  Dyn('info')
		log4js: Dyn(cfg)
	})
	assert l.configured
}

fn test_log4js_stop() {
	mut cfg := map[string]Dyn{}
	cfg['appenders'] = Dyn('console')
	mut l := new_log4js_logger(Log4jsLoggerOpts{
		level:  Dyn('info')
		log4js: Dyn(cfg)
	})
	assert l.configured
	l.stop()
	assert !l.configured
}

fn test_log4js_get_log_handler() {
	mut sink := MemoryLoggerSink{}
	mut l := new_log4js_logger(Log4jsLoggerOpts{
		level: Dyn('warn')
	})
	l.set_sink(&sink)
	mut b := map[string]Dyn{}
	b['mod'] = Dyn('api')
	h := l.get_log_handler(b) or { panic('handler expected') }
	h('debug', [Dyn('filtered')])
	assert sink.lines.len == 0
	h('warn', [Dyn('kept')])
	assert sink.lines.len == 1
	assert sink.last().contains('API - kept')
}

fn test_log4js_set_level() {
	mut sink := MemoryLoggerSink{}
	mut l := new_log4js_logger(Log4jsLoggerOpts{
		level: Dyn('info')
	})
	l.set_sink(&sink)
	assert l.set_level(Dyn('debug'))
	l.debug('now enabled')
	assert sink.lines.len == 1
}
