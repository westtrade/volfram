module vanadium

// Тесты для `vanadium/loggers_formatted.v` (порт `src/loggers/formatted.js`).
// Внешних зависимостей нет: sink подменяется на `MemoryLoggerSink`.

struct UpperFormatter {}

fn (f UpperFormatter) format(level string, args []Dyn, bindings map[string]Dyn, printer LoggerObjectPrinter) string {
	_ = printer
	return '${level}|${as_string(args[0])}|${as_string(bindings['mod'])}'
}

fn test_formatted_default_opts() {
	l := new_formatted_logger(none)
	assert l.opts.formatter == 'full'
	assert l.opts.colors
	assert as_string(l.opts.level) == 'info'
	assert l.level_color_str.len == 0
}

fn test_formatted_full_line() {
	mut sink := MemoryLoggerSink{}
	mut l := new_formatted_logger(FormattedLoggerOpts{
		level:  Dyn('info')
		colors: false
	})
	l.set_sink(&sink)
	l.info('hello world')
	assert sink.lines.len == 1
	line := sink.last()
	assert line.contains('INFO')
	assert line.contains(': hello world')
	assert line.starts_with('[')
}

fn test_formatted_level_filtering() {
	mut sink := MemoryLoggerSink{}
	mut l := new_formatted_logger(FormattedLoggerOpts{
		level:  Dyn('warn')
		colors: false
	})
	l.set_sink(&sink)
	l.info('dropped')
	l.debug('dropped too')
	l.warn('kept')
	l.error('kept too')
	assert sink.lines.len == 2
	assert sink.lines[0].contains('kept')
}

fn test_formatted_json_formatter() {
	mut sink := MemoryLoggerSink{}
	mut l := new_formatted_logger(FormattedLoggerOpts{
		level:     Dyn('info')
		formatter: 'json'
		colors:    false
	})
	l.set_sink(&sink)
	l.info('json message')
	line := sink.last()
	assert line.starts_with('{')
	assert line.contains('"level":"info"')
	assert line.contains('"msg":"json message"')
	assert line.contains('"ts":')
}

fn test_formatted_json_formatter_bindings_sorted() {
	mut sink := MemoryLoggerSink{}
	mut l := new_formatted_logger(FormattedLoggerOpts{
		level:     Dyn('info')
		formatter: 'json'
		colors:    false
	})
	l.set_sink(&sink)
	mut b := map[string]Dyn{}
	b['nodeID'] = Dyn('node-1')
	b['mod'] = Dyn('api')
	b['ns'] = Dyn('dev')
	mut c := l.child(b)
	c.info('with bindings')
	line := sink.last()
	assert line.contains('"mod":"api"')
	assert line.contains('"nodeID":"node-1"')
	assert line.contains('"ns":"dev"')
	// ключи биндингов отсортированы: mod < nodeID < ns
	i_mod := line.index('"mod"') or { -1 }
	i_node := line.index('"nodeID"') or { -1 }
	i_ns := line.index('"ns"') or { -1 }
	assert i_mod >= 0 && i_node >= 0 && i_ns >= 0
	assert i_mod < i_node
	assert i_node < i_ns
}

fn test_formatted_jsonext_formatter() {
	mut sink := MemoryLoggerSink{}
	mut l := new_formatted_logger(FormattedLoggerOpts{
		level:     Dyn('info')
		formatter: 'jsonext'
		colors:    false
	})
	l.set_sink(&sink)
	mut extra := map[string]Dyn{}
	extra['requestId'] = Dyn('r-1')
	mut args := []Dyn{}
	args << Dyn(extra)
	args << Dyn('jsonext message')
	l.log('info', args)
	line := sink.last()
	assert line.contains('"message":"jsonext message"')
	assert line.contains('"requestId":"r-1"')
	assert line.contains('"time":"')
}

fn test_formatted_simple_formatter() {
	mut sink := MemoryLoggerSink{}
	mut l := new_formatted_logger(FormattedLoggerOpts{
		level:     Dyn('info')
		formatter: 'simple'
		colors:    false
	})
	l.set_sink(&sink)
	l.warn('simple message')
	assert sink.last() == 'WARN  - simple message'
}

fn test_formatted_short_formatter() {
	mut sink := MemoryLoggerSink{}
	mut l := new_formatted_logger(FormattedLoggerOpts{
		level:     Dyn('info')
		formatter: 'short'
		colors:    false
	})
	l.set_sink(&sink)
	mut b := map[string]Dyn{}
	b['mod'] = Dyn('api')
	mut c := l.child(b)
	c.info('short message')
	line := sink.last()
	assert line.contains('API: short message')
	assert line.contains('INFO')
	// формат `[HH:MM:SS.mmmZ]`, без даты
	assert line.starts_with('[')
	assert !line.contains('T')
}

fn test_formatted_template_formatter() {
	mut sink := MemoryLoggerSink{}
	mut l := new_formatted_logger(FormattedLoggerOpts{
		level:     Dyn('info')
		formatter: 'lvl={level} msg={msg}'
		colors:    false
	})
	l.set_sink(&sink)
	l.info('templated')
	assert sink.last() == 'lvl=INFO  msg=templated'
}

fn test_formatted_custom_formatter() {
	mut sink := MemoryLoggerSink{}
	mut l := new_formatted_logger(FormattedLoggerOpts{
		level:            Dyn('info')
		colors:           false
		custom_formatter: UpperFormatter{}
	})
	l.set_sink(&sink)
	mut b := map[string]Dyn{}
	b['mod'] = Dyn('api')
	mut c := l.child(b)
	c.info('custom')
	assert sink.last() == 'info|custom|api'
}

fn test_formatted_render() {
	l := new_formatted_logger(none)
	mut obj := map[string]string{}
	obj['level'] = 'INFO'
	obj['msg'] = 'hi'
	assert l.render('{level}: {msg}', obj) == 'INFO: hi'
	assert l.render('{unknown}', obj) == ''
	assert l.render('plain', obj) == 'plain'
}

fn test_formatted_get_next_color() {
	mut l := new_formatted_logger(FormattedLoggerOpts{
		level:         Dyn('info')
		colors:        true
		module_colors: Dyn(true)
	})
	l.init(Dyn(0))
	assert l.module_colors.len == 10
	color := l.get_next_color('API')
	assert color != ''
	assert l.get_next_color('API') == color
}

fn test_formatted_colors_disabled() {
	mut sink := MemoryLoggerSink{}
	mut l := new_formatted_logger(FormattedLoggerOpts{
		level:  Dyn('info')
		colors: false
	})
	l.set_sink(&sink)
	l.info('plain')
	assert !sink.last().contains('\x1b[')
}

fn test_formatted_get_log_handler() {
	mut sink := MemoryLoggerSink{}
	mut l := new_formatted_logger(FormattedLoggerOpts{
		level:     Dyn('info')
		formatter: 'simple'
		colors:    false
	})
	l.set_sink(&sink)
	mut b := map[string]Dyn{}
	b['mod'] = Dyn('api')
	h := l.get_log_handler(b) or { panic('handler expected') }
	h('info', [Dyn('via handler')])
	assert sink.last() == 'INFO  - via handler'
}

fn test_formatted_set_level() {
	mut sink := MemoryLoggerSink{}
	mut l := new_formatted_logger(FormattedLoggerOpts{
		level:     Dyn('info')
		formatter: 'simple'
		colors:    false
	})
	l.set_sink(&sink)
	assert l.set_level(Dyn('error'))
	assert as_string(l.opts.level) == 'error'
	l.warn('dropped')
	l.error('kept')
	assert sink.lines.len == 1
}

fn test_formatted_object_printer() {
	mut sink := MemoryLoggerSink{}
	mut l := new_formatted_logger(FormattedLoggerOpts{
		level:     Dyn('info')
		formatter: 'simple'
		colors:    false
	})
	l.set_sink(&sink)
	mut obj := map[string]Dyn{}
	obj['b'] = Dyn(2)
	obj['a'] = Dyn(1)
	mut args := []Dyn{}
	args << Dyn(obj)
	l.log('info', args)
	assert sink.last() == 'INFO  - { a: 1, b: 2 }'
}
