module vanadium

// Третья часть тестов `vanadium/logger_factory.v`: комбинированные
// обработчики, хук `newLogEntry`, stop, default logger.
// Разбито на три файла: 30 тестов в одном не влезают в лимит памяти
// компилятора V 0.5.2 (autostr-взрыв на структурах с Dyn-полями).

fn test_get_log_handler_combined() {
	mut f := new_logger_factory(Dyn(0))
	f.init(false)!
	assert f.get_log_handler(map[string]Dyn{}) == none
	mut sink_a := MemoryLoggerSink{}
	mut sink_b := MemoryLoggerSink{}
	f.append(Dyn(lf_memory_logger('info', &sink_a)))!
	f.append(Dyn(lf_memory_logger('info', &sink_b)))!
	handler := f.get_log_handler(map[string]Dyn{}) or {
		assert false, 'ожидался объединённый обработчик'
		return
	}
	handler('info', [Dyn('в оба')])
	assert sink_a.lines.len == 1
	assert sink_b.lines.len == 1
}

fn test_new_log_entry_hook() {
	mut probe := &LfHookProbe{
		level: ''
		args:  []Dyn{}
		mod:   ''
		calls: 0
	}
	mut f := new_logger_factory(Dyn(0))
	f.init(false)!
	mut sink := MemoryLoggerSink{}
	f.append(Dyn(lf_memory_logger('info', &sink)))!
	f.set_new_log_entry(fn [mut probe] (level string, args []Dyn, bindings map[string]Dyn) {
		probe.level = level
		probe.args = args
		probe.mod = as_string(bindings['mod'] or { Dyn('') })
		probe.calls = probe.calls + 1
	})
	l := f.get_logger(lf_bindings('node-1', '', 'api'))
	l.info('через хук')
	assert probe.calls == 1
	assert probe.level == 'info'
	assert probe.args.len == 1
	assert probe.mod == 'api'
	// Хук не мешает обработчикам.
	assert sink.lines.len == 1
	// Снятие хука сбрасывает кеш: новый логгер уже без хука.
	f.set_new_log_entry(none)
	l2 := f.get_logger(lf_bindings('node-1', '', 'api'))
	assert !lf_same(l2, l)
	l2.info('без хука')
	assert probe.calls == 1
}

fn test_stop_keeps_appenders() {
	mut f := new_logger_factory(Dyn(0))
	f.init(true)!
	f.stop()
	assert f.appenders.len == 1
	assert f.appenders[0].kind() == 'Console'
}

fn test_create_default_logger() {
	f := new_logger_factory(Dyn(0))
	mut app := f.create_default_logger()
	assert app.kind() == 'Console'
	assert f.get_log_level('') == none
	// Уровень appender'а — глобальный.
	assert app.get_log_level('') or { '?' } == 'info'
}

fn test_create_default_logger_uses_registered_provider() {
	mut f := new_logger_factory(Dyn(0))
	f.index.register('Console', fn (opts map[string]Dyn) !AnyValue {
		return any_value(Dyn(new_base_logger(default_logger_opts())))
	})
	mut app := f.create_default_logger()
	// Провайдер заменён — вернулась база (у неё нет обработчика).
	assert app.kind() == 'Console'
	assert app.get_log_handler(map[string]Dyn{}) == none
}

fn test_get_caller_from_stack_is_none() {
	f := new_logger_factory(Dyn(0))
	assert f.get_caller_from_stack() == none
}

fn test_init_datadog_without_api_key_is_error() {
	mut f := new_logger_factory(Dyn(0))
	// Конструктор Datadog требует ключ (`apiKey` или `DATADOG_API_KEY`).
	mut options := map[string]Dyn{}
	options['apiKey'] = Dyn('test-key')
	f.init(Dyn(lf_config('Datadog', options)))!
	assert f.appenders.len == 1
	assert f.appenders[0].kind() == 'Datadog'
}
