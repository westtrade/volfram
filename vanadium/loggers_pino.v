module vanadium

// Порт `src/loggers/pino.js` из MoleculerJS v0.15.2.
//
// Оригинал: `Pino(opts.pino.options, opts.pino.destination)` в `init()`,
// `pino.child(bindings, { level })` для модуля, `logger[type](...args)`.
//
// Честная деградация: npm-пакета `pino` в V нет. Логгер сохраняет интерфейс
// Moleculer и пишет записи в формате pino (JSON-строки):
// `{"level":30,"time":<ms>,"pid":…,"hostname":…,…bindings,"msg":"…"}` в sink
// (по умолчанию stderr). `is_library_available()` = false,
// `missing_library_message()` — текст JS-версии.
//
// Отличия от оригинала, неизбежные в V:
//   * `this.pino` заменён на `pino Dyn` (всегда `Dyn(0)`): пакета нет,
//     `Pino()` не вызывается; `pino_options`/`pino_destination` хранятся как
//     `Dyn` для совместимости конфигурации;
//   * `pino.child(bindings, {level})` заменён на `child(bindings)`: уровень
//     берётся из `opts.level` (фильтрация до записи);
//   * JSON собирается вручную (`logger_fmt_json`), ключи биндингов
//     сортируются (в pino порядок — порядок вставки);
//   * `time` — `unix_milli()` (pino по умолчанию пишет epoch millis);
//   * sink — дополнение порта;
//   * добавлены `log()` и `fatal()`…`trace()` — в JS-файле их нет.

import os
import time

// PinoLoggerOpts — опции (JS: `PinoLoggerOptions`).
pub struct PinoLoggerOpts {
pub mut:
	level           Dyn
	create_logger   ?LogCreator
	// pino_options — `opts.pino.options` (передаётся в Pino() в JS).
	pino_options    ?Dyn
	// pino_destination — `opts.pino.destination`.
	pino_destination ?Dyn
}

// PinoLogger — логгер в формате pino.
pub struct PinoLogger {
pub mut:
	BaseLogger
	opts PinoLoggerOpts
	pino Dyn
	sink LoggerSink
}

// new_pino_logger — конструктор `new PinoLogger(opts)`.
pub fn new_pino_logger(opts ?PinoLoggerOpts) PinoLogger {
	mut o := PinoLoggerOpts{
		level:            Dyn('info')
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
	return PinoLogger{
		BaseLogger: base
		opts:       o
		pino:       Dyn(0)
		sink:       StderrLoggerSink{}
	}
}

// is_library_available — пакет pino в V-порту не подключается.
pub fn (l &PinoLogger) is_library_available() bool {
	_ = l
	return false
}

// missing_library_message — текст ошибки из JS-версии (broker.fatal).
pub fn (l &PinoLogger) missing_library_message() string {
	_ = l
	return "The 'pino' package is missing! Please install it with 'npm install pino --save' command!"
}

// init — инициализация (JS: `init(loggerFactory)` + `Pino(...)`).
pub fn (mut l PinoLogger) init(factory Dyn) {
	l.BaseLogger.init(factory)
	// TODO(port): Pino(opts.pino.options, opts.pino.destination) — пакета нет.
	l.pino = Dyn(0)
}

// set_sink — сменить приёмник строк (дополнение порта).
pub fn (mut l PinoLogger) set_sink(sink LoggerSink) {
	l.sink = sink
}

// set_level — сменить уровень и синхронизировать копию в `opts`.
pub fn (mut l PinoLogger) set_level(level Dyn) bool {
	ok := l.BaseLogger.set_level(level)
	if ok {
		l.opts.level = level
	}
	return ok
}

// child — логгер с дополнительными биндингами.
pub fn (l &PinoLogger) child(bindings map[string]Dyn) PinoLogger {
	return PinoLogger{
		BaseLogger: l.BaseLogger.child(bindings)
		opts:       l.opts
		pino:       l.pino
		sink:       l.sink
	}
}

// render_record — JSON-строка pino для биндингов.
pub fn (l &PinoLogger) render_record(bindings map[string]Dyn, level string, args []Dyn) string {
	mut fields := []LoggerFmtField{}
	fields << LoggerFmtField{
		key:   'level'
		value: Dyn(logger_fmt_level_number(level))
	}
	fields << LoggerFmtField{
		key:   'time'
		value: Dyn(time.now().unix_milli())
	}
	fields << LoggerFmtField{
		key:   'pid'
		value: Dyn(os.getpid())
	}
	fields << LoggerFmtField{
		key:   'hostname'
		value: Dyn(logger_fmt_hostname())
	}
	skip := ['level', 'time', 'pid', 'hostname', 'msg']
	fields << logger_fmt_bindings_fields(bindings, skip)
	fields << LoggerFmtField{
		key:   'msg'
		value: Dyn(logger_fmt_print_args(default_logger_object_printer(), args))
	}
	return logger_fmt_json(fields)
}

// log — записать сообщение уровня `level`.
pub fn (l &PinoLogger) log(level string, args []Dyn) {
	if !l.is_level_enabled(level, as_string(l.bindings['mod'])) {
		return
	}
	l.sink.write(l.render_record(l.bindings, level, args))
}

// fatal — уровень fatal.
pub fn (l &PinoLogger) fatal(msg string) {
	l.log('fatal', [Dyn(msg)])
}

// error — уровень error.
pub fn (l &PinoLogger) error(msg string) {
	l.log('error', [Dyn(msg)])
}

// warn — уровень warn.
pub fn (l &PinoLogger) warn(msg string) {
	l.log('warn', [Dyn(msg)])
}

// info — уровень info.
pub fn (l &PinoLogger) info(msg string) {
	l.log('info', [Dyn(msg)])
}

// debug — уровень debug.
pub fn (l &PinoLogger) debug(msg string) {
	l.log('debug', [Dyn(msg)])
}

// trace — уровень trace.
pub fn (l &PinoLogger) trace(msg string) {
	l.log('trace', [Dyn(msg)])
}

// get_log_handler — обработчик записи для биндингов.
pub fn (l &PinoLogger) get_log_handler(bindings map[string]Dyn) ?LogHandler {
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
		l.sink.write(l.render_record(b, lvl, args))
	})
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &PinoLoggerOpts) str() string {
	return 'PinoLoggerOpts'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &PinoLogger) str() string {
	return 'PinoLogger'
}
