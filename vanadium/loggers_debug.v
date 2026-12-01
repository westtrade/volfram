module vanadium

// Порт `src/loggers/debug.js` из MoleculerJS v0.15.2.
//
// Оригинал: `require("debug")("moleculer")` в `init()`, для модуля —
// `debug.extend(mod)`, затем `logger(...args)`. Формат строки debug —
// `namespace message` (namespace через `:`), без уровня в тексте.
//
// Честная деградация: npm-пакета `debug` в V нет. Логгер сохраняет интерфейс
// Moleculer, сам собирает строку `moleculer[:mod] message` и пишет её в sink
// (по умолчанию stderr). `is_library_available()` возвращает false,
// `missing_library_message()` — текст из JS-версии.
//
// Отличия от оригинала, неизбежные в V:
//   * `this.debug` (функция пакета) отсутствует; `require()` не выполняется;
//   * `debug.extend(mod)` заменён на `namespace_for(mod)`;
//   * в JS `debug` умеет форматировать объекты через `%o`/`%O`; здесь объекты
//     печатаются `DefaultLoggerObjectPrinter` (глубина 2);
//   * цвета debug-пакета (ANSI для namespace) не воспроизводятся — в порту
//     нет глобального `debug.enabled`/цветовых настроек;
//   * добавлен `enabled` (дополнение порта): `false` полностью выключает
//     вывод, как `debug.disable()` в оригинале;
//   * добавлены `log()` и `fatal()`…`trace()` — в JS-файле их нет (их роль
//     играет `LoggerFactory`).

// DebugLoggerOpts — опции (JS: `DebugLoggerOptions`).
pub struct DebugLoggerOpts {
pub mut:
	level         Dyn
	create_logger ?LogCreator
	// namespace — корневой namespace (JS: `debug("moleculer")`).
	namespace     string = 'moleculer'
	enabled       bool   = true
}

// DebugLogger — логгер в стиле пакета `debug`.
pub struct DebugLogger {
pub mut:
	BaseLogger
	opts DebugLoggerOpts
	sink LoggerSink
}

// new_debug_logger — конструктор `new DebugLogger(opts)`.
pub fn new_debug_logger(opts ?DebugLoggerOpts) DebugLogger {
	mut o := DebugLoggerOpts{
		level:     Dyn('info')
		namespace: 'moleculer'
		enabled:   true
	}
	if v := opts {
		o = v
		if !is_log_level_value(o.level) {
			o.level = Dyn('info')
		}
		if o.namespace == '' {
			o.namespace = 'moleculer'
		}
	}
	base := new_base_logger(LoggerOpts{
		level:         o.level
		create_logger: o.create_logger
	})
	o.level = base.opts.level
	return DebugLogger{
		BaseLogger: base
		opts:       o
		sink:       StderrLoggerSink{}
	}
}

// is_library_available — пакет `debug` в V-порту не подключается.
pub fn (l &DebugLogger) is_library_available() bool {
	_ = l
	return false
}

// missing_library_message — текст ошибки из JS-версии (broker.fatal).
pub fn (l &DebugLogger) missing_library_message() string {
	_ = l
	return "The 'debug' package is missing! Please install it with 'npm install debug --save' command!"
}

// init — инициализация (JS: `init(loggerFactory)`).
pub fn (mut l DebugLogger) init(factory Dyn) {
	l.BaseLogger.init(factory)
}

// set_sink — сменить приёмник строк (дополнение порта).
pub fn (mut l DebugLogger) set_sink(sink LoggerSink) {
	l.sink = sink
}

// set_level — сменить уровень и синхронизировать копию в `opts`.
pub fn (mut l DebugLogger) set_level(level Dyn) bool {
	ok := l.BaseLogger.set_level(level)
	if ok {
		l.opts.level = level
	}
	return ok
}

// child — логгер с дополнительными биндингами.
pub fn (l &DebugLogger) child(bindings map[string]Dyn) DebugLogger {
	return DebugLogger{
		BaseLogger: l.BaseLogger.child(bindings)
		opts:       l.opts
		sink:       l.sink
	}
}

// namespace_for — namespace debug для модуля (JS: `debug.extend(mod)`).
pub fn (l &DebugLogger) namespace_for(mod string) string {
	if mod == '' {
		return l.opts.namespace
	}
	return '${l.opts.namespace}:${mod}'
}

// render_line — строка debug: `namespace message`.
pub fn (l &DebugLogger) render_line(bindings map[string]Dyn, level string, args []Dyn) string {
	_ = level
	ns := l.namespace_for(as_string(bindings['mod']))
	return '${ns} ${logger_fmt_print_args(default_logger_object_printer(), args)}'
}

// log — записать сообщение уровня `level`.
pub fn (l &DebugLogger) log(level string, args []Dyn) {
	if !l.opts.enabled {
		return
	}
	if !l.is_level_enabled(level, as_string(l.bindings['mod'])) {
		return
	}
	l.sink.write(l.render_line(l.bindings, level, args))
}

// fatal — уровень fatal.
pub fn (l &DebugLogger) fatal(msg string) {
	l.log('fatal', [Dyn(msg)])
}

// error — уровень error.
pub fn (l &DebugLogger) error(msg string) {
	l.log('error', [Dyn(msg)])
}

// warn — уровень warn.
pub fn (l &DebugLogger) warn(msg string) {
	l.log('warn', [Dyn(msg)])
}

// info — уровень info.
pub fn (l &DebugLogger) info(msg string) {
	l.log('info', [Dyn(msg)])
}

// debug — уровень debug.
pub fn (l &DebugLogger) debug(msg string) {
	l.log('debug', [Dyn(msg)])
}

// trace — уровень trace.
pub fn (l &DebugLogger) trace(msg string) {
	l.log('trace', [Dyn(msg)])
}

// get_log_handler — обработчик записи для биндингов.
pub fn (l &DebugLogger) get_log_handler(bindings map[string]Dyn) ?LogHandler {
	level := l.get_log_level(as_string(bindings['mod'])) or { return none }
	if !l.is_level_enabled(level, as_string(bindings['mod'])) {
		return none
	}
	b := bindings.clone()
	max_idx := logger_level_index(level)
	return LogHandler(fn [l, b, max_idx] (lvl string, args []Dyn) {
		if logger_level_index(lvl) > max_idx {
			return
		}
		if !l.opts.enabled {
			return
		}
		l.sink.write(l.render_line(b, lvl, args))
	})
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &DebugLoggerOpts) str() string {
	return 'DebugLoggerOpts'
}
