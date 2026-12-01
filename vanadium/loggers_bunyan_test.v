module vanadium

// Тесты для `vanadium/loggers_bunyan.v` (порт `src/loggers/bunyan.js`).

fn test_bunyan_defaults() {
	l := new_bunyan_logger(none)
	assert as_string(l.opts.level) == 'info'
	assert l.opts.bunyan_name == 'moleculer'
	assert !l.is_library_available()
	assert l.missing_library_message().contains("'bunyan' package is missing")
}

fn test_bunyan_json_record() {
	mut sink := MemoryLoggerSink{}
	mut l := new_bunyan_logger(BunyanLoggerOpts{
		level: Dyn('info')
	})
	l.set_sink(&sink)
	l.info('hello bunyan')
	assert sink.lines.len == 1
	line := sink.last()
	assert line.starts_with('{')
	assert line.contains('"name":"moleculer"')
	assert line.contains('"level":30')
	assert line.contains('"msg":"hello bunyan"')
	assert line.contains('"pid":')
	assert line.contains('"hostname":')
	assert line.contains('"v":0')
}

fn test_bunyan_level_filtering() {
	mut sink := MemoryLoggerSink{}
	mut l := new_bunyan_logger(BunyanLoggerOpts{
		level: Dyn('warn')
	})
	l.set_sink(&sink)
	l.info('dropped')
	l.debug('dropped')
	l.warn('kept')
	l.fatal('kept too')
	assert sink.lines.len == 2
	assert sink.lines[0].contains('"level":40')
	assert sink.lines[1].contains('"level":60')
}

fn test_bunyan_child_bindings() {
	mut sink := MemoryLoggerSink{}
	mut l := new_bunyan_logger(BunyanLoggerOpts{
		level: Dyn('info')
	})
	l.set_sink(&sink)
	mut b := map[string]Dyn{}
	b['nodeID'] = Dyn('node-1')
	b['mod'] = Dyn('api')
	mut c := l.child(b)
	c.info('child message')
	line := sink.last()
	assert line.contains('"mod":"api"')
	assert line.contains('"nodeID":"node-1"')
	assert line.contains('"msg":"child message"')
}

fn test_bunyan_get_log_handler() {
	mut sink := MemoryLoggerSink{}
	mut l := new_bunyan_logger(BunyanLoggerOpts{
		level: Dyn('warn')
	})
	l.set_sink(&sink)
	mut b := map[string]Dyn{}
	b['mod'] = Dyn('api')
	h := l.get_log_handler(b) or { panic('handler expected') }
	h('info', [Dyn('filtered by handler')])
	assert sink.lines.len == 0
	h('error', [Dyn('through handler')])
	assert sink.lines.len == 1
	assert sink.last().contains('"msg":"through handler"')
}

fn test_bunyan_set_level() {
	mut sink := MemoryLoggerSink{}
	mut l := new_bunyan_logger(BunyanLoggerOpts{
		level: Dyn('info')
	})
	l.set_sink(&sink)
	assert l.set_level(Dyn('error'))
	assert as_string(l.opts.level) == 'error'
	l.warn('dropped')
	l.error('kept')
	assert sink.lines.len == 1
}

fn test_bunyan_custom_name() {
	mut sink := MemoryLoggerSink{}
	mut l := new_bunyan_logger(BunyanLoggerOpts{
		level:       Dyn('info')
		bunyan_name: 'my-service'
	})
	l.set_sink(&sink)
	l.info('named')
	assert sink.last().contains('"name":"my-service"')
}

fn test_bunyan_child_unknown_mod_returns_none() {
	l := new_bunyan_logger(BunyanLoggerOpts{
		level: Dyn(map_level_probe())
	})
	mut b := map[string]Dyn{}
	b['mod'] = Dyn('other')
	assert l.get_log_handler(b) == none
}

fn map_level_probe() map[string]Dyn {
	mut m := map[string]Dyn{}
	m['API'] = Dyn('info')
	return m
}
