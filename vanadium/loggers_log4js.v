module vanadium

// Порт `src/loggers/log4js.js` из MoleculerJS v0.15.2.
//
// Оригинал: `require("log4js")` в `init()`, при `opts.log4js` —
// `log4js.configure(opts.log4js)`; `getLogHandler` берёт
// `log4js.getLogger(bindings.mod.toUpperCase())` и пишет через
// `logger[type](...args)`; `stop()` вызывает `log4js.shutdown()`.
//
// Честная деградация: npm-пакета `log4js` в V нет, конфигурация не
// применяется. Логгер сохраняет интерфейс Moleculer и пишет строки в формате
// консольного appender'а log4js:
// `[ISO] [LEVEL] CATEGORY - message` в sink (по умолчанию stderr).
// `is_library_available()` = false, `missing_library_message()` — текст
// JS-версии.
//
// Отличия от оригинала, неизбежные в V:
//   * `this.log4js` заменён на `opts.log4js Dyn` (конфигурация хранится, но не
//     применяется); `configure()` не вызывается;
//   * `log4js.shutdown()` не вызывается: `stop()` только сбрасывает флаг
//     `configured` (TODO(port));
//   * уровень категории (`logger.level = level`) не настраивается в чужой
//     библиотеке — фильтрация выполняется до записи, как в JS-обработчике;
//   * формат строки фиксирован (в JS его задаёт конфигурация log4js);
//   * sink — дополнение порта;
//   * добавлены `log()` и `fatal()`…`trace()` — в JS-файле их нет.

// Log4jsLoggerOpts — опции (JS: `Log4jsLoggerOptions`).
pub struct Log4jsLoggerOpts {
pub mut:
	level         Dyn
	create_logger ?LogCreator
	// log4js — конфигурация log4js (JS: `opts.log4js`); none = не задана.
	log4js        ?Dyn
}

// Log4jsLogger — логгер в стиле log4js.
pub struct Log4jsLogger {
pub mut:
	BaseLogger
	opts       Log4jsLoggerOpts
	configured bool
	sink       LoggerSink
}

// new_log4js_logger — конструктор `new Log4jsLogger(opts)`.
pub fn new_log4js_logger(opts ?Log4jsLoggerOpts) Log4jsLogger {
	mut o := Log4jsLoggerOpts{
		level:  Dyn('info')
	}
	if v := opts {
		o = v
		if !is_log_level_value(o.level) {
			o.level = Dyn('info')
		}
	}
	base := new_base_logger(LoggerOpts{
		level:         o.level
		create_logger: o.create_logger
	})
	o.level = base.opts.level
	return Log4jsLogger{
		BaseLogger: base
		opts:       o
		configured: o.log4js != none
		sink:       StderrLoggerSink{}
	}
}

// is_library_available — пакет log4js в V-порту не подключается.
pub fn (l &Log4jsLogger) is_library_available() bool {
	_ = l
	return false
}

// missing_library_message — текст ошибки из JS-версии (broker.fatal).
pub fn (l &Log4jsLogger) missing_library_message() string {
	_ = l
	return "The 'log4js' package is missing! Please install it with 'npm install log4js --save' command!"
}

// init — инициализация (JS: `init(loggerFactory)` + `log4js.configure`).
pub fn (mut l Log4jsLogger) init(factory Dyn) {
	l.BaseLogger.init(factory)
	// TODO(port): log4js.configure(opts.log4js) — пакета нет.
	l.configured = l.opts.log4js != none
}

// stop — остановка (JS: `log4js.shutdown()`).
pub fn (mut l Log4jsLogger) stop() {
	// TODO(port): дождаться log4js.shutdown(); в порту нечего останавливать.
	l.configured = false
}

// set_sink — сменить приёмник строк (дополнение порта).
pub fn (mut l Log4jsLogger) set_sink(sink LoggerSink) {
	l.sink = sink
}

// set_level — сменить уровень и синхронизировать копию в `opts`.
pub fn (mut l Log4jsLogger) set_level(level Dyn) bool {
	ok := l.BaseLogger.set_level(level)
	if ok {
		l.opts.level = level
	}
	return ok
}

// child — логгер с дополнительными биндингами.
pub fn (l &Log4jsLogger) child(bindings map[string]Dyn) Log4jsLogger {
	return Log4jsLogger{
		BaseLogger: l.BaseLogger.child(bindings)
		opts:       l.opts
		configured: l.configured
		sink:       l.sink
	}
}

// render_line — строка консольного appender'а log4js.
pub fn (l &Log4jsLogger) render_line(bindings map[string]Dyn, level string, args []Dyn) string {
	category := as_string(bindings['mod']).to_upper()
	msg := logger_fmt_print_args(default_logger_object_printer(), args)
	return '[${logger_fmt_iso_now()}] [${level.to_upper()}] ${category} - ${msg}'
}

// log — записать сообщение уровня `level`.
pub fn (l &Log4jsLogger) log(level string, args []Dyn) {
	if !l.is_level_enabled(level, as_string(l.bindings['mod'])) {
		return
	}
	l.sink.write(l.render_line(l.bindings, level, args))
}

// fatal — уровень fatal.
pub fn (l &Log4jsLogger) fatal(msg string) {
	l.log('fatal', [Dyn(msg)])
}

// error — уровень error.
pub fn (l &Log4jsLogger) error(msg string) {
	l.log('error', [Dyn(msg)])
}

// warn — уровень warn.
pub fn (l &Log4jsLogger) warn(msg string) {
	l.log('warn', [Dyn(msg)])
}

// info — уровень info.
pub fn (l &Log4jsLogger) info(msg string) {
	l.log('info', [Dyn(msg)])
}

// debug — уровень debug.
pub fn (l &Log4jsLogger) debug(msg string) {
	l.log('debug', [Dyn(msg)])
}

// trace — уровень trace.
pub fn (l &Log4jsLogger) trace(msg string) {
	l.log('trace', [Dyn(msg)])
}

// get_log_handler — обработчик записи для биндингов.
pub fn (l &Log4jsLogger) get_log_handler(bindings map[string]Dyn) ?LogHandler {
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
		l.sink.write(l.render_line(b, lvl, args))
	})
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &Log4jsLoggerOpts) str() string {
	return 'Log4jsLoggerOpts'
}
