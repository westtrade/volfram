module vanadium

// Тесты для `vanadium/loggers_pino.v` (порт `src/loggers/pino.js`).

fn test_pino_defaults() {
	l := new_pino_logger(none)
	assert as_string(l.opts.level) == 'info'
	assert !l.is_library_available()
	assert l.missing_library_message().contains("'pino' package is missing")
}

fn test_pino_json_record() {
	mut sink := MemoryLoggerSink{}
	mut l := new_pino_logger(PinoLoggerOpts{
		level: Dyn('info')
	})
	l.set_sink(&sink)
	l.info('pino message')
	assert sink.lines.len == 1
	line := sink.last()
	assert line.starts_with('{')
	assert line.contains('"level":30')
	assert line.contains('"msg":"pino message"')
	assert line.contains('"time":')
	assert line.contains('"pid":')
	assert line.contains('"hostname":')
}

fn test_pino_level_numbers() {
	mut sink := MemoryLoggerSink{}
	mut l := new_pino_logger(PinoLoggerOpts{
		level: Dyn('trace')
	})
	l.set_sink(&sink)
	l.trace('t')
	l.debug('d')
	l.info('i')
	l.warn('w')
	l.error('e')
	l.fatal('f')
	assert sink.lines.len == 6
	assert sink.lines[0].contains('"level":10')
	assert sink.lines[1].contains('"level":20')
	assert sink.lines[2].contains('"level":30')
	assert sink.lines[3].contains('"level":40')
	assert sink.lines[4].contains('"level":50')
	assert sink.lines[5].contains('"level":60')
}

fn test_pino_bindings() {
	mut sink := MemoryLoggerSink{}
	mut l := new_pino_logger(PinoLoggerOpts{
		level: Dyn('info')
	})
	l.set_sink(&sink)
	mut b := map[string]Dyn{}
	b['mod'] = Dyn('api')
	b['nodeID'] = Dyn('node-1')
	mut c := l.child(b)
	c.info('child')
	line := sink.last()
	assert line.contains('"mod":"api"')
	assert line.contains('"nodeID":"node-1"')
}

fn test_pino_level_filtering() {
	mut sink := MemoryLoggerSink{}
	mut l := new_pino_logger(PinoLoggerOpts{
		level: Dyn('warn')
	})
	l.set_sink(&sink)
	l.info('dropped')
	l.debug('dropped')
	l.warn('kept')
	assert sink.lines.len == 1
	assert sink.last().contains('"level":40')
}

fn test_pino_get_log_handler() {
	mut sink := MemoryLoggerSink{}
	mut l := new_pino_logger(PinoLoggerOpts{
		level: Dyn('error')
	})
	l.set_sink(&sink)
	mut b := map[string]Dyn{}
	b['mod'] = Dyn('api')
	h := l.get_log_handler(b) or { panic('handler expected') }
	h('warn', [Dyn('filtered')])
	assert sink.lines.len == 0
	h('error', [Dyn('kept')])
	assert sink.lines.len == 1
	assert sink.last().contains('"msg":"kept"')
}

fn test_pino_set_level() {
	mut sink := MemoryLoggerSink{}
	mut l := new_pino_logger(PinoLoggerOpts{
		level: Dyn('info')
	})
	l.set_sink(&sink)
	assert l.set_level(Dyn('trace'))
	l.trace('now enabled')
	assert sink.lines.len == 1
	assert sink.last().contains('"level":10')
}

fn test_pino_options_kept() {
	mut opts := map[string]Dyn{}
	opts['base'] = Dyn('pid')
	l := new_pino_logger(PinoLoggerOpts{
		level:        Dyn('info')
		pino_options: Dyn(opts)
	})
	pv := l.opts.pino_options or { Dyn(0) }
	assert as_string(as_map(pv)['base']) == 'pid'
}
