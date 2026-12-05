module volfram

// Тесты для `volfram/logger_factory.v` (порт `src/logger-factory.js`):
// значения по умолчанию и все ветки `init`, уровень по модулю с наследованием.
// Фикстуры — в `volfram/logger_factory_fixtures.v`, остальные тесты —
// в `logger_factory_wiring_test.v` и `logger_factory_hooks_test.v`.

fn test_factory_defaults() {
	f := new_logger_factory(Dyn(0))
	assert f.global_log_level() == 'info'
	assert f.default_level == 'info'
	assert f.appenders.len == 0
	assert f.cache.len == 0
	assert !f.auto_replace_console_log
	assert f.default_bindings.len == 0
	assert f.new_log_entry == none
	assert f.opts is int
	// Реестр провиндеров: встроенные логгеры на месте.
	assert f.index.has_provider('Console')
	assert f.index.has_provider('Formatted')
	assert f.index.has_provider('File')
	assert f.index.has_provider('Winston')
	// `broker` — `Dyn(0)`: брокера нет, уровень берётся из умолчания.
	assert f.ref_broker() is int
}

fn test_init_false_gives_no_appenders() {
	mut f := new_logger_factory(Dyn(0))
	f.init(false)!
	assert f.appenders.len == 0
	l := f.get_logger(lf_bindings('', '', ''))
	assert l.is_noop()
	assert !l.has_handlers()
}

fn test_init_true_creates_console() {
	mut f := new_logger_factory(Dyn(0))
	f.init(true)!
	assert f.appenders.len == 1
	assert f.appenders[0].kind() == 'Console'
	assert f.get_log_level('') or { '?' } == 'info'
	assert f.get_logger(lf_bindings('', '', '')).has_handlers()
}

fn test_init_string_type() {
	mut f := new_logger_factory(Dyn(0))
	f.init(Dyn('Formatted'))!
	assert f.appenders.len == 1
	assert f.appenders[0].kind() == 'Formatted'
	// Имя без учёта регистра, уровень — глобальный.
	assert f.get_log_level('') or { '?' } == 'info'
}

fn test_init_array_of_configs() {
	mut f := new_logger_factory(Dyn(0))
	mut list := []Dyn{}
	list << Dyn('Base')
	list << Dyn('Bunyan')
	f.init(Dyn(list))!
	assert f.appenders.len == 2
	assert f.appenders[0].kind() == 'Base'
	assert f.appenders[1].kind() == 'Bunyan'
}

fn test_init_empty_array() {
	mut f := new_logger_factory(Dyn(0))
	mut list := []Dyn{}
	f.init(Dyn(list))!
	assert f.appenders.len == 0
}

fn test_init_map_config_with_level_override() {
	mut f := new_logger_factory(Dyn(0))
	mut options := map[string]Dyn{}
	options['level'] = Dyn('trace')
	f.init(Dyn(lf_config('Formatted', options)))!
	assert f.appenders.len == 1
	assert f.appenders[0].kind() == 'Formatted'
	// Явный `options.level` побеждает глобальный `info`.
	assert f.get_log_level('') or { '?' } == 'trace'
}

fn test_init_map_config_without_level_uses_global() {
	mut f := new_logger_factory(Dyn(0))
	f.init(Dyn(lf_config('Base', map[string]Dyn{})))!
	assert f.appenders.len == 1
	assert f.get_log_level('') or { '?' } == 'info'
}

fn test_init_unknown_type_is_error() {
	mut f := new_logger_factory(Dyn(0))
	f.init(Dyn('Nope')) or {
		assert err.msg().contains("Invalid logger configuration")
		assert err.msg().contains('Nope')
		if err is MoleculerError {
			assert err.error_code == 500
			assert err.typ == 'BROKER_OPTIONS_ERROR'
		}
		return
	}
	assert false, 'init(Dyn("Nope")) должен вернуть ошибку'
}

fn test_init_unavailable_type_is_error() {
	mut f := new_logger_factory(Dyn(0))
	// Все встроенные логгеры реализованы, поэтому ветку «недоступен» проверяем,
	// убрав провайдер из реестра вручную.
	f.index.providers.delete('File')
	f.init(Dyn('File')) or {
		assert err.msg().contains('not available')
		return
	}
	assert false, 'init(Dyn("File")) должен вернуть ошибку'
}

fn test_global_level_from_broker_map() {
	mut options := map[string]Dyn{}
	options['logLevel'] = Dyn('warn')
	mut broker := map[string]Dyn{}
	broker['options'] = Dyn(options)
	mut f := new_logger_factory(Dyn(broker))
	assert f.global_log_level() == 'warn'
	f.init(true)!
	assert f.get_log_level('') or { '?' } == 'warn'
}

fn test_global_level_from_broker_contract() {
	probe := LfLevelProbe{
		level: 'error'
	}
	mut f := new_logger_factory(Dyn(&probe))
	assert f.global_log_level() == 'error'
}

fn test_get_log_level_module_inheritance() {
	mut level := map[string]Dyn{}
	level['SVC'] = Dyn('debug')
	mut sink := MemoryLoggerSink{}
	l := new_formatted_logger(FormattedLoggerOpts{
		level: Dyn(level)
	})
	_ = l
	mut logger := lf_memory_logger('info', &sink)
	_ = logger
	mut f := new_logger_factory(Dyn(0))
	mut with_map := new_formatted_logger(FormattedLoggerOpts{
		level: Dyn(level)
	})
	with_map.set_sink(&sink)
	f.append(Dyn(with_map))!
	// Точного ключа нет, но есть родитель `SVC`.
	assert f.get_log_level('svc') or { '?' } == 'debug'
	assert f.get_log_level('svc.users') or { '?' } == 'debug'
	assert f.get_log_level('svc.users.admin') or { '?' } == 'debug'
	// Другого модуля в карте нет — уровня нет.
	assert f.get_log_level('other') == none
}

fn test_get_log_level_first_appender_wins() {
	mut sink_a := MemoryLoggerSink{}
	mut sink_b := MemoryLoggerSink{}
	mut f := new_logger_factory(Dyn(0))
	f.append(Dyn(lf_memory_logger('debug', &sink_a)))!
	f.append(Dyn(lf_memory_logger('trace', &sink_b)))!
	assert f.get_log_level('') or { '?' } == 'debug'
}

fn test_get_bindings_key() {
	f := new_logger_factory(Dyn(0))
	assert f.get_bindings_key(lf_bindings('n1', 'users', 'api')) == 'n1|users|api'
	// Пустая карта — это `{}` из JS (`!bindings` там ложно для объекта),
	// поэтому ключ склеивается из трёх пустых полей. См. `get_bindings_key`.
	assert f.get_bindings_key(map[string]Dyn{}) == '||'
	// Отсутствующие поля — пустые части.
	mut partial := map[string]Dyn{}
	partial['nodeID'] = Dyn('n1')
	assert f.get_bindings_key(partial) == 'n1||'
}
