module vanadium

// Тесты порта `src/loggers/console.js`.
//
// `ConsoleLogger` маршрутизирует записи по уровню: fatal/error/warn → stderr,
// остальное → stdout (в Node так же ведут себя `console.error`/`console.warn`
// и `console.log`). Тесты подменяют оба sink-а на `MemoryLoggerSink`.

fn console_mem_logger() ConsoleLogger {
	mut l := new_console_logger(FormattedLoggerOpts{
		level:  Dyn('info')
		colors: false
	})
	l.set_stdout_sink(&MemoryLoggerSink{})
	l.set_stderr_sink(&MemoryLoggerSink{})
	return l
}

fn console_sink_lines(sink LoggerSink) []string {
	if sink is MemoryLoggerSink {
		return sink.lines
	}
	return []string{}
}

fn test_console_defaults() {
	l := console_mem_logger()
	assert l.FormattedLogger.opts.level == Dyn('info')
	assert !l.colors_enabled
	assert l.levels() == logger_levels
}

fn test_console_info_goes_to_stdout() {
	mut l := console_mem_logger()
	assert l.write('info', [Dyn('hello')])
	out := console_sink_lines(l.stdout)
	assert out.len == 1
	assert out[0].contains('hello')
	assert console_sink_lines(l.stderr).len == 0
}

fn test_console_error_goes_to_stderr() {
	mut l := console_mem_logger()
	assert l.write('error', [Dyn('boom')])
	err := console_sink_lines(l.stderr)
	assert err.len == 1
	assert err[0].contains('boom')
	assert console_sink_lines(l.stdout).len == 0
}

fn test_console_warn_goes_to_stderr() {
	mut l := console_mem_logger()
	assert l.write('warn', [Dyn('careful')])
	assert console_sink_lines(l.stderr).len == 1
	assert console_sink_lines(l.stdout).len == 0
}

fn test_console_fatal_goes_to_stderr() {
	mut l := console_mem_logger()
	assert l.write('fatal', [Dyn('dead')])
	assert console_sink_lines(l.stderr).len == 1
}

fn test_console_level_filter() {
	mut l := console_mem_logger()
	// уровень info: debug и trace отфильтрованы
	assert !l.write('debug', [Dyn('hidden')])
	assert !l.write('trace', [Dyn('hidden')])
	assert l.write('warn', [Dyn('shown')])
	assert console_sink_lines(l.stdout).len == 0
	assert console_sink_lines(l.stderr).len == 1
}

fn test_console_trace_level_allows_debug() {
	mut l := new_console_logger(FormattedLoggerOpts{
		level:  Dyn('trace')
		colors: false
	})
	l.set_stdout_sink(&MemoryLoggerSink{})
	l.set_stderr_sink(&MemoryLoggerSink{})
	assert l.write('debug', [Dyn('d')])
	assert l.write('trace', [Dyn('t')])
	assert console_sink_lines(l.stdout).len == 2
}

fn test_console_writes_counter() {
	mut l := console_mem_logger()
	l.write('info', [Dyn('a')])
	l.write('info', [Dyn('b')])
	l.write('error', [Dyn('c')])
	assert (l.writes['info'] or { 0 }) == 2
	assert (l.writes['error'] or { 0 }) == 1
}

fn test_console_get_log_handler() {
	mut l := console_mem_logger()
	h := l.get_console_log_handler({
		'mod': Dyn('db')
	}) or {
		assert false, 'ожидался обработчик для модуля db'
		return
	}
	h('info', [Dyn('query')])
	h('error', [Dyn('failed')])
	assert console_sink_lines(l.stdout).len == 1
	assert console_sink_lines(l.stderr).len == 1
}

fn test_console_get_log_handler_respects_module_level() {
	mut m := map[string]Dyn{}
	m['db'] = Dyn('error')
	mut l := new_console_logger(FormattedLoggerOpts{
		level:  Dyn(m)
		colors: false
	})
	l.set_stdout_sink(&MemoryLoggerSink{})
	l.set_stderr_sink(&MemoryLoggerSink{})

	h := l.get_console_log_handler({
		'mod': Dyn('db')
	}) or {
		assert false, 'ожидался обработчик'
		return
	}
	// info отфильтрован уровнем модуля, error — нет
	h('info', [Dyn('hidden')])
	h('error', [Dyn('shown')])
	assert console_sink_lines(l.stdout).len == 0
	assert console_sink_lines(l.stderr).len == 1
}

fn test_console_get_log_handler_none_without_level() {
	mut m := map[string]Dyn{}
	m['db'] = Dyn('debug')
	mut l := new_console_logger(FormattedLoggerOpts{
		level:  Dyn(m)
		colors: false
	})
	// для модуля без записи и без "**" уровень не задан → обработчика нет
	assert l.get_console_log_handler({
		'mod': Dyn('api')
	}) == none
	assert l.get_console_log_handler({
		'mod': Dyn('db')
	}) != none
}

fn test_console_init_sets_colors() {
	mut l := new_console_logger(FormattedLoggerOpts{
		level:  Dyn('info')
		colors: true
	})
	l.set_stdout_sink(&MemoryLoggerSink{})
	l.set_stderr_sink(&MemoryLoggerSink{})
	l.console_init(Dyn(0))
	assert l.colors_enabled
}

fn test_console_child_inherits_sinks() {
	mut l := console_mem_logger()
	child := l.FormattedLogger.child({
		'mod': Dyn('api')
	})
	assert as_string(child.opts.level) == as_string(l.FormattedLogger.opts.level)
}

fn test_console_set_level() {
	mut l := console_mem_logger()
	assert l.FormattedLogger.set_level(Dyn('debug'))
	assert l.get_log_level('') or { '' } == 'debug'
	assert !l.write('trace', [Dyn('no')])
}
