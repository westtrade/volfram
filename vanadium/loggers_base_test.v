module vanadium

// Тесты порта `src/loggers/base.js`.
// Запуск (v test сломан): mkdir -p .tmp/build &&
//   v -o .tmp/build/loggers_base_test vanadium/loggers_base_test.v &&
//   ./.tmp/build/loggers_base_test

// LoggerProbeFactory — заглушка `LoggerFactory` (реализует контракт
// `LoggerFactoryRef`, которого базе хватает для `init()`).
struct LoggerProbeFactory {
	broker_name string
}

fn (f LoggerProbeFactory) ref_broker() Dyn {
	return Dyn(f.broker_name)
}

// probe_level_map — карта `модуль → уровень` в обход ограничения литералов
// `map[string]Dyn` со смешанными типами.
fn probe_level_map() Dyn {
	mut m := map[string]Dyn{}
	m['DB*'] = Dyn('trace')
	m['**'] = Dyn('info')
	return Dyn(m)
}

fn test_defaults_and_levels() {
	l := new_base_logger(none)
	// JS: LEVELS = ["fatal","error","warn","info","debug","trace"]
	assert l.levels() == logger_levels
	assert logger_levels.len == 6
	assert logger_levels[0] == 'fatal'
	assert logger_levels[5] == 'trace'
	// JS: умолчание level = "info"
	assert l.get_log_level('') or { '' } == 'info'
	assert l.get_log_level('db') or { '' } == 'info'
	assert l.bindings.len == 0
	assert l.get_bindings_key() == ''
}

fn test_non_string_level_falls_back_to_info() {
	l := new_base_logger(LoggerOpts{
		level: Dyn(123)
	})
	assert l.get_log_level('') or { '' } == 'info'
}

fn test_level_map_lookup() {
	l := new_base_logger(LoggerOpts{
		level: probe_level_map()
	})
	// точное совпадение (mod приводится к верхнему регистру)
	assert l.get_log_level('DB') or { '' } == 'trace'
	// совпадение по маске ключа
	assert l.get_log_level('db.things') or { '' } == 'trace'
	// ни одна маска не подошла — остаётся "**"
	assert l.get_log_level('api') or { '' } == 'info'
}

fn test_level_map_without_wildcard_returns_none() {
	mut m := map[string]Dyn{}
	m['DB'] = Dyn('debug')
	l := new_base_logger(LoggerOpts{
		level: Dyn(m)
	})
	assert l.get_log_level('db') or { '' } == 'debug'
	// нет "**" и нет совпадений — уровень не задан (в JS getLogLevel → null)
	assert l.get_log_level('api') == none
}

fn test_is_level_enabled() {
	l := new_base_logger(none) // info
	assert l.is_level_enabled('fatal', '')
	assert l.is_level_enabled('error', '')
	assert l.is_level_enabled('info', '')
	assert !l.is_level_enabled('debug', '')
	assert !l.is_level_enabled('trace', '')
	// неизвестный уровень не пишется никогда
	assert !l.is_level_enabled('verbose', '')
	// незаданный уровень модуля (карта без "**")
	mut m := map[string]Dyn{}
	m['DB'] = Dyn('trace')
	l2 := new_base_logger(LoggerOpts{
		level: Dyn(m)
	})
	assert l2.is_level_enabled('trace', 'DB')
	assert !l2.is_level_enabled('error', 'api')
}

fn test_set_level() {
	mut l := new_base_logger(none)
	assert l.set_level(Dyn('trace'))
	assert l.get_level('') or { '' } == 'trace'
	assert l.is_level_enabled('debug', '')
	// карта уровней тоже принимается
	assert l.set_level(probe_level_map())
	assert l.get_level('db.x') or { '' } == 'trace'
	assert l.get_level('api') or { '' } == 'info'
	// недопустимое значение игнорируется, уровень не меняется
	assert !l.set_level(Dyn(42))
	assert l.get_level('api') or { '' } == 'info'
}

fn test_child_and_bindings() {
	l := new_base_logger(none)
	mut b := map[string]Dyn{}
	b['nodeID'] = Dyn('node-1')
	child := l.child(b)
	assert as_string(child.bindings['nodeID']) == 'node-1'
	// исходный логгер не меняется
	assert l.bindings.len == 0
	// JS: LoggerFactory.getBindingsKey — "nodeID|ns|mod"
	assert child.get_bindings_key() == 'node-1||'
	mut b2 := map[string]Dyn{}
	b2['ns'] = Dyn('users')
	grand := child.child(b2)
	assert grand.get_bindings_key() == 'node-1|users|'
	assert as_string(grand.bindings['ns']) == 'users'
	// биндинги не текут обратно
	assert child.get_bindings_key() == 'node-1||'
}

fn test_init_and_stop() {
	mut l := new_base_logger(none)
	l.init(LoggerProbeFactory{
		broker_name: 'broker-1'
	})
	// JS: this.broker = loggerFactory.broker
	assert as_string(l.broker) == 'broker-1'
	// Проверка идёт через локальную копию: cgen неверно сужает тип
	// `l.logger_factory` (поле-`Dyn`) и передаёт в dispatch-функцию
	// `&Dyn` вместо `&LoggerFactoryRef` (src.c: passing argument 1 ...
	// from incompatible pointer type).
	factory := l.logger_factory
	if factory is LoggerFactoryRef {
		assert as_string(factory.ref_broker()) == 'broker-1'
	} else {
		assert false
	}
	// JS: stop() → Promise.resolve(); в V — no-op, не падает
	l.stop()
}

fn test_get_log_handler_base_returns_none() {
	l := new_base_logger(none)
	// JS: BaseLogger.getLogHandler() возвращает null
	if _ := l.get_log_handler(map[string]Dyn{}) {
		assert false
	}
}
