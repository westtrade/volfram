module vanadium

// Тесты для `vanadium/loggers_index.v` (порт `src/loggers/index.js`):
// список имён, канонизация без учёта регистра, создание встроенных логгеров,
// `resolve` по строке/карте/экземпляру и ошибки для неизвестных типов.

fn test_logger_names_list() {
	names := logger_names()
	assert names.len == 10
	assert names[0] == 'Base'
	assert names[9] == 'Winston'
	// Все имена из `Loggers` JS-оригинала.
	mut found := map[string]bool{}
	for name in names {
		found[name] = true
	}
	for expected in ['Base', 'Formatted', 'Bunyan', 'Console', 'Datadog', 'Debug', 'File', 'Log4js', 'Pino', 'Winston'] {
		assert found[expected], 'нет имени ${expected}'
	}
}

fn test_canonical_name_case_insensitive() {
	assert logger_canonical_name('console') or { '' } == 'Console'
	assert logger_canonical_name('BUNYAN') or { '' } == 'Bunyan'
	assert logger_canonical_name('Formatted') or { '' } == 'Formatted'
	assert logger_canonical_name('debug') or { '' } == 'Debug'
	assert logger_canonical_name('log4js') or { '' } == 'Log4js'
	assert logger_canonical_name('PINO') or { '' } == 'Pino'
	// Неизвестные имена.
	assert logger_canonical_name('nope') == none
	assert logger_canonical_name('') == none
}

fn test_available_names() {
	// Все 10 имён из JS-карты `Loggers` имеют встроенный конструктор:
	// File и Winston добавлены вместе с портом `loggers/file.js`/`loggers/winston.js`.
	available := logger_available_names()
	assert available.len == 10
	for name in ['Base', 'Bunyan', 'Console', 'Datadog', 'Debug', 'File', 'Formatted', 'Log4js', 'Pino', 'Winston'] {
		assert name in available, 'нет доступного имени ${name}'
	}
}

fn test_create_all_available_loggers() {
	idx := new_logger_index()
	for name in logger_available_names() {
		// Datadog без `apiKey` не создаётся принципиально (как в JS): даём ключ,
		// чтобы проверить сам конструктор, а не требование к конфигурации.
		mut opts := map[string]Dyn{}
		if name == 'Datadog' {
			opts['apiKey'] = Dyn('test-api-key')
		}
		value := idx.create(name, opts) or {
			assert false, 'не создался ${name}: ${err.msg()}'
			continue
		}
		// Каждый провайдер вернул экземпляр логгера с тем же именем.
		assert logger_instance_kind(value.value) == name, '${name} -> ${logger_instance_kind(value.value)}'
	}
}

fn test_create_unknown_name_is_error() {
	idx := new_logger_index()
	idx.create('Nope', map[string]Dyn{}) or {
		assert err.msg().contains("Invalid logger configuration. Type: 'Nope'.")
		if err is MoleculerError {
			assert err.error_code == 500
			assert err.typ == 'BROKER_OPTIONS_ERROR'
			assert as_string(err.data['type']) == 'Nope'
		}
		return
	}
	assert false, 'ожидалась ошибка для неизвестного типа'
}

fn test_create_unknown_name_is_invalid() {
	idx := new_logger_index()
	// Имя не из карты `Loggers` JS — ошибка конфигурации, а не «недоступно».
	for name in ['Syslog', 'Loggly'] {
		idx.create(name, map[string]Dyn{}) or {
			assert err.msg().contains('Invalid logger configuration'), '${name}: ${err.msg()}'
			assert err.msg().contains(name)
			return
		}
		assert false, '${name} должен быть неизвестным типом'
	}
}

fn test_create_without_provider_is_unavailable() {
	// Путь «тип известен, но провайдера нет» достижим только в кастомном
	// реестре: все 10 имён из карты `Loggers` реализованы в порте.
	mut idx := new_logger_index()
	idx.providers.delete('File')
	idx.create('File', map[string]Dyn{}) or {
		assert err.msg().contains('not available'), err.msg()
		assert err.msg().contains('File')
		return
	}
	assert false, 'File без провайдера должен быть недоступен'
}

fn test_resolve_by_string() {
	value := resolve_logger(Dyn('Formatted'))!
	assert logger_instance_kind(value.value) == 'Formatted'
}

fn test_resolve_by_instance_returns_same() {
	l := new_base_logger(none)
	value := resolve_logger(Dyn(l))!
	// JS: объект-наследник `Base` возвращается как есть.
	if value.value is BaseLogger {
		base := value.value as BaseLogger
		assert as_string(base.opts.level) == 'info'
	} else {
		assert false, 'resolve(instance) должен вернуть экземпляр'
	}
}

fn test_resolve_by_config_map() {
	mut options := map[string]Dyn{}
	options['level'] = Dyn('debug')
	mut cfg := map[string]Dyn{}
	cfg['type'] = Dyn('Bunyan')
	cfg['options'] = Dyn(options)
	value := resolve_logger(Dyn(cfg))!
	assert logger_instance_kind(value.value) == 'Bunyan'
}

fn test_resolve_map_without_type_is_error() {
	mut cfg := map[string]Dyn{}
	cfg['options'] = Dyn(map[string]Dyn{})
	resolve_logger(Dyn(cfg)) or {
		assert err.msg().contains('Invalid logger configuration')
		return
	}
	assert false, 'карта без type должна быть ошибкой'
}

fn test_resolve_invalid_value_is_error() {
	resolve_logger(Dyn(42)) or {
		assert err.msg().contains('Invalid logger configuration')
		return
	}
	assert false, 'число не является конфигом логгера'
}

fn test_register_replaces_provider() {
	mut idx := new_logger_index()
	assert idx.has_provider('Console')
	idx.register('Console', fn (opts map[string]Dyn) !AnyValue {
		return any_value(Dyn(new_base_logger(default_logger_opts())))
	})
	value := idx.create('Console', map[string]Dyn{})!
	assert logger_instance_kind(value.value) == 'Base'
	// Регистр имени не важен, но исходное написание ключа сохраняется.
	idx.register('DEBUG', fn (opts map[string]Dyn) !AnyValue {
		return any_value(Dyn(new_base_logger(default_logger_opts())))
	})
	assert idx.has_provider('debug')
	value2 := idx.create('debug', map[string]Dyn{})!
	assert logger_instance_kind(value2.value) == 'Base'
}

fn test_get_by_name_and_names() {
	idx := new_logger_index()
	value := idx.get_by_name('console')(map[string]Dyn{}) or {
		assert false, 'провайдер console: ${err.msg()}'
		return
	}
	assert logger_instance_kind(value.value) == 'Console'
	// Незарегистрированное имя отдаёт заглушку, которая всегда ошибается.
	mut stub_failed := false
	idx.get_by_name('nope')(map[string]Dyn{}) or {
		stub_failed = true
	}
	assert stub_failed, 'заглушка для неизвестного имени должна ошибаться'
	assert idx.has_provider('nope') == false
	assert idx.names().len == 10
}

fn test_new_logger_by_name_helper_level_override() {
	mut options := map[string]Dyn{}
	options['level'] = Dyn('trace')
	value := new_logger_by_name('Formatted', options)!
	if value.value is FormattedLogger {
		l := value.value as FormattedLogger
		assert l.get_log_level('') or { '' } == 'trace'
	} else {
		assert false, 'ожидался FormattedLogger'
	}
}

fn test_formatted_options_from_map() {
	mut options := map[string]Dyn{}
	options['colors'] = Dyn(false)
	options['formatter'] = Dyn('simple')
	options['autoPadding'] = Dyn(false)
	value := new_logger_by_name('Formatted', options)!
	if value.value is FormattedLogger {
		l := value.value as FormattedLogger
		assert !l.opts.colors
		assert l.opts.formatter == 'simple'
		assert !l.opts.auto_padding
	} else {
		assert false, 'ожидался FormattedLogger'
	}
}

fn test_console_defaults_to_colored_formatted() {
	// `Console` — собственный `ConsoleLogger` (порт `loggers/console.js`),
	// встроенный в `FormattedLogger`; по умолчанию формат `full` и цвета вкл.
	value := new_logger_by_name('Console', map[string]Dyn{})!
	if value.value is ConsoleLogger {
		l := value.value as ConsoleLogger
		assert l.FormattedLogger.opts.colors
		assert l.FormattedLogger.opts.formatter == 'full'
	} else {
		assert false, 'ожидался ConsoleLogger для Console'
	}
}

fn test_datadog_requires_api_key() {
	mut missing_key := false
	new_logger_by_name('Datadog', map[string]Dyn{}) or {
		missing_key = true
		assert err.msg().contains('API key')
	}
	assert missing_key, 'Datadog без ключа должен быть ошибкой'
	// С ключом — создаётся.
	mut options := map[string]Dyn{}
	options['apiKey'] = Dyn('test-key')
	value := new_logger_by_name('Datadog', options)!
	assert logger_instance_kind(value.value) == 'Datadog'
}

fn test_is_logger_instance() {
	assert is_logger_instance(Dyn(new_base_logger(none)))
	assert is_logger_instance(Dyn(new_formatted_logger(none)))
	assert !is_logger_instance(Dyn('Console'))
	assert !is_logger_instance(Dyn(1))
}
