module vanadium

// Вторая часть тестов `vanadium/logger_factory.v`: подключение логгеров,
// кеш, замена, appenders и запись через обработчики.
// Разбито на три файла: 30 тестов в одном не влезают в лимит памяти
// компилятора V 0.5.2 (autostr-взрыв на структурах с Dyn-полями).

fn test_get_logger_cache_one_per_mod() {
	mut f := new_logger_factory(Dyn(0))
	f.init(true)!
	first := f.get_logger(lf_bindings('node-1', '', 'api'))
	second := f.get_logger(lf_bindings('node-1', '', 'api'))
	// Тот же ключ биндингов — тот же логгер (кеш, как в JS).
	assert lf_same(first, second)
	assert f.cache.len == 1
	// Другой `mod` — другой логгер.
	other := f.get_logger(lf_bindings('node-1', '', 'db'))
	assert !lf_same(other, first)
	assert f.cache.len == 2
	// Биндинги без ключа кешируются под пустым ключом.
	empty := f.get_logger(map[string]Dyn{})
	assert !lf_same(empty, first)
	assert f.cache.len == 3
}

fn test_get_logger_default_bindings_merged() {
	mut f := new_logger_factory(Dyn(0))
	f.init(false)!
	mut defaults := map[string]Dyn{}
	defaults['nodeID'] = Dyn('node-1')
	defaults['ns'] = Dyn('users')
	f.default_bindings = defaults
	l := f.get_logger(map[string]Dyn{})
	assert as_string(l.bindings['nodeID']) == 'node-1'
	assert as_string(l.bindings['ns']) == 'users'
	// Явные биндинги побеждают умолчания.
	l2 := f.get_logger(lf_bindings('node-2', '', 'api'))
	assert as_string(l2.bindings['nodeID']) == 'node-2'
	// Пустая строка в явных биндингах тоже перекрывает умолчание (JS-семантика
	// `{...defaults, ...bindings}`).
	assert as_string(l2.bindings['ns']) == ''
}

fn test_replace_logger() {
	mut f := new_logger_factory(Dyn(0))
	f.init(false)!
	bindings := lf_bindings('node-1', '', 'api')
	original := f.get_logger(bindings)
	mut replacement := &Logger{
		bindings: lf_bindings('node-1', '', 'custom')
		handlers: []LogHandler{}
	}
	replaced := f.replace_logger(bindings, replacement)
	assert lf_same(replaced, replacement)
	assert lf_same(f.get_logger(bindings), replacement)
	assert !lf_same(f.get_logger(bindings), original)
	assert as_string(f.get_logger(bindings).bindings['mod']) == 'custom'
}

fn test_append_by_config_and_instance() {
	mut f := new_logger_factory(Dyn(0))
	f.init(false)!
	mut sink := MemoryLoggerSink{}
	// Экземпляр логгера (JS: `Loggers.resolve(opt)` для готового объекта).
	mut app := f.append(Dyn(lf_memory_logger('info', &sink)))!
	assert app.kind() == 'Formatted'
	assert f.appenders.len == 1
	// Конфиг строкой.
	f.append(Dyn('Base'))!
	assert f.appenders.len == 2
	assert f.appenders[1].kind() == 'Base'
}

fn test_append_clears_logger_cache() {
	mut f := new_logger_factory(Dyn(0))
	f.init(false)!
	before := f.get_logger(map[string]Dyn{})
	assert !before.has_handlers()
	mut sink := MemoryLoggerSink{}
	f.append(Dyn(lf_memory_logger('info', &sink)))!
	after := f.get_logger(map[string]Dyn{})
	assert !lf_same(after, before)
	assert after.handlers.len == 1
	after.info('после append')
	assert sink.lines.len == 1
	assert sink.lines[0].contains('после append')
}

fn test_append_appender() {
	mut f := new_logger_factory(Dyn(0))
	f.init(false)!
	app := new_logger_appender('Base', Dyn(new_base_logger(none)))!
	f.append_appender(app)
	assert f.appenders.len == 1
	assert f.appenders[0].kind() == 'Base'
	// База не даёт обработчика — логгер остаётся noop.
	assert !f.get_logger(map[string]Dyn{}).has_handlers()
}

fn test_logger_writes_through_memory_sink() {
	mut f := new_logger_factory(Dyn(0))
	f.init(false)!
	mut sink := MemoryLoggerSink{}
	f.append(Dyn(lf_memory_logger('warn', &sink)))!
	l := f.get_logger(lf_bindings('node-1', '', 'api'))
	l.info('отфильтровано')
	l.debug('отфильтровано')
	l.warn('предупреждение')
	l.error('ошибка')
	assert sink.lines.len == 2
	assert sink.lines[0].contains('предупреждение')
	assert sink.lines[1].contains('ошибка')
}

fn test_logger_all_levels_and_handlers() {
	mut f := new_logger_factory(Dyn(0))
	f.init(false)!
	mut sink := MemoryLoggerSink{}
	f.append(Dyn(lf_memory_logger('trace', &sink)))!
	l := f.get_logger(map[string]Dyn{})
	l.fatal('f')
	l.error('e')
	l.warn('w')
	l.info('i')
	l.debug('d')
	l.trace('t')
	assert sink.lines.len == 6
	// Уровни в порядке от важного к подробному.
	levels := f.levels()
	assert levels.len == 6
	assert levels[0] == 'fatal'
	assert levels[5] == 'trace'
}
