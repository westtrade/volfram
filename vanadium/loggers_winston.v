module vanadium

// Порт `src/loggers/winston.js` из MoleculerJS v0.15.2.
//
// Оригинал: `require("winston").createLogger(opts.winston)` в `init()`;
// `getLogHandler` создаёт `winston.child({ level, ...bindings })` (или через
// `loggerFactory`) и маппит уровни Moleculer на методы winston:
// `info` → `logger.info`, `fatal`/`error` → `logger.error`, `warn` →
// `logger.warn`, `debug` → `logger.debug`, `trace` → `logger.log("silly", ...)`,
// прочее → `logger[type]` (иначе `logger.info`).
//
// Честная деградация: npm-пакета `winston` в V нет. Логгер сохраняет интерфейс
// Moleculer и пишет строки в формате консольного транспорта winston:
// `<ISO> <LEVEL> <category> <message>` в sink (по умолчанию stderr).
// `is_library_available()` = false, `missing_library_message()` — текст
// JS-версии.
//
// Отличия от оригинала, неизбежные в V:
//   * `this.winston` заменён на `winston Dyn` (всегда `Dyn(0)`):
//     `createLogger(opts.winston)` не вызывается;
//   * `winston.child({level,...bindings})` заменён на `child(bindings)`:
//     уровень берётся из `opts.level`, фильтрация до записи;
//   * `opts.winston.level` хранится как `default_level` (по умолчанию
//     `'silly'`, как в JS) и используется для `level_for()`: уровни winston —
//     npm-шкала (`silly`…`error`), поэтому в порту она приведена к шкале
//     Moleculer: `silly`/`verbose`/`http` → `trace`, `debug` → `debug`,
//     `info` → `info`, `warn` → `warn`, `error` → `error`;
//   * sink — дополнение порта;
//   * добавлены `log()` и `fatal()`…`trace()` — в JS-файле их нет.

// WinstonLoggerOpts — опции (JS: `WinstonLoggerOptions`).
pub struct WinstonLoggerOpts {
pub mut:
	level         Dyn
	create_logger ?LogCreator
	// default_level — `opts.winston.level` (в JS по умолчанию 'silly').
	default_level string = 'silly'
	// winston — конфигурация createLogger (JS: `opts.winston`).
	winston       ?Dyn
}

// WinstonLogger — логгер в стиле winston.
pub struct WinstonLogger {
pub mut:
	BaseLogger
	opts  WinstonLoggerOpts
	winston Dyn
	sink  LoggerSink
}

// new_winston_logger — конструктор `new WinstonLogger(opts)`.
pub fn new_winston_logger(opts ?WinstonLoggerOpts) WinstonLogger {
	mut o := WinstonLoggerOpts{
		level: Dyn('info')
	}
	if v := opts {
		o = v
		if !is_log_level_value(o.level) {
			o.level = Dyn('info')
		}
		if o.default_level == '' {
			o.default_level = 'silly'
		}
	}
	base := new_base_logger(LoggerOpts{
		level:         o.level
		create_logger: o.create_logger
	})
	o.level = base.opts.level
	return WinstonLogger{
		BaseLogger: base
		opts:       o
		winston:    Dyn(0)
		sink:       StderrLoggerSink{}
	}
}

// is_library_available — пакет winston в V-порту не подключается.
pub fn (l &WinstonLogger) is_library_available() bool {
	_ = l
	return false
}

// missing_library_message — текст ошибки из JS-версии (broker.fatal).
pub fn (l &WinstonLogger) missing_library_message() string {
	_ = l
	return "The 'winston' package is missing! Please install it with 'npm install winston --save' command!"
}

// level_for — уровень Moleculer для уровня winston.
pub fn winston_level_for(level string) string {
	return match level {
		'silly', 'verbose', 'http' { 'trace' }
		'debug' { 'debug' }
		'info' { 'info' }
		'warn' { 'warn' }
		'error' { 'error' }
		else { 'info' }
	}
}

// level_for — уровень winston для метода логгера (обратный маппинг JS-switch).
pub fn (l &WinstonLogger) level_for(level string) string {
	_ = l
	return match level {
		'fatal', 'error' { 'error' }
		'trace' { l.opts.default_level }
		else { level }
	}
}

// init — инициализация (JS: `init(loggerFactory)` + `createLogger`).
pub fn (mut l WinstonLogger) init(factory Dyn) {
	l.BaseLogger.init(factory)
	// TODO(port): createLogger(opts.winston) — пакета нет.
	l.winston = Dyn(0)
}

// set_sink — сменить приёмник строк (дополнение порта).
pub fn (mut l WinstonLogger) set_sink(sink LoggerSink) {
	l.sink = sink
}

// set_level — сменить уровень и синхронизировать копию в `opts`.
pub fn (mut l WinstonLogger) set_level(level Dyn) bool {
	ok := l.BaseLogger.set_level(level)
	if ok {
		l.opts.level = level
	}
	return ok
}

// child — логгер с дополнительными биндингами.
pub fn (l &WinstonLogger) child(bindings map[string]Dyn) WinstonLogger {
	return WinstonLogger{
		BaseLogger: l.BaseLogger.child(bindings)
		opts:       l.opts
		winston:    l.winston
		sink:       l.sink
	}
}

// render_line — строка консольного транспорта winston.
pub fn (l &WinstonLogger) render_line(bindings map[string]Dyn, level string, args []Dyn) string {
	msg := logger_fmt_print_args(default_logger_object_printer(), args)
	return '${logger_fmt_iso_now()} ${level.to_upper()} ${as_string(bindings['mod'])} ${msg}'
}

// log — записать сообщение уровня `level`.
pub fn (l &WinstonLogger) log(level string, args []Dyn) {
	if !l.is_level_enabled(level, as_string(l.bindings['mod'])) {
		return
	}
	l.sink.write(l.render_line(l.bindings, level, args))
}

// fatal — уровень fatal (JS: `logger.error`).
pub fn (l &WinstonLogger) fatal(msg string) {
	l.log('fatal', [Dyn(msg)])
}

// error — уровень error.
pub fn (l &WinstonLogger) error(msg string) {
	l.log('error', [Dyn(msg)])
}

// warn — уровень warn.
pub fn (l &WinstonLogger) warn(msg string) {
	l.log('warn', [Dyn(msg)])
}

// info — уровень info.
pub fn (l &WinstonLogger) info(msg string) {
	l.log('info', [Dyn(msg)])
}

// debug — уровень debug.
pub fn (l &WinstonLogger) debug(msg string) {
	l.log('debug', [Dyn(msg)])
}

// trace — уровень trace (JS: `logger.log("silly", ...)`).
pub fn (l &WinstonLogger) trace(msg string) {
	l.log('trace', [Dyn(msg)])
}

// get_log_handler — обработчик записи для биндингов.
pub fn (l &WinstonLogger) get_log_handler(bindings map[string]Dyn) ?LogHandler {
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
pub fn (x &WinstonLoggerOpts) str() string {
	return 'WinstonLoggerOpts'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &WinstonLogger) str() string {
	return 'WinstonLogger'
}
