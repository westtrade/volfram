module vanadium

// Порт `src/loggers/bunyan.js` из MoleculerJS v0.15.2.
//
// Оригинал: `require("bunyan")` в `init()`, затем `bunyan.child({ level,
// ...bindings })` для каждого модуля и `logger[type](...args)`.
//
// В V внешних npm-пакетов нет, поэтому bunyan НЕ подключается. Честная
// деградация: логгер сохраняет интерфейс Moleculer (`get_log_level`,
// `get_log_handler`, `child`, `set_level`, `fatal`…`trace`) и пишет записи в
// формате bunyan (JSON-строки) в sink — по умолчанию stderr. Это не имитация
// чужого API: `is_library_available()` возвращает false, а
// `missing_library_message()` отдаёт тот же текст, что JS-версия пишет в
// `broker.fatal`.
//
// Отличия от оригинала, неизбежные в V:
//   * `this.bunyan` (экземпляр npm-пакета) заменён на `bunyan Dyn` — всегда
//     `Dyn(0)`, т.к. пакета нет; `require()` не выполняется;
//   * `createLogger(level, bindings)` из `BaseLogger` остаётся контрактом:
//     если фабрика вернёт логгер, `init()` вызывает его `init()`, как в JS;
//   * JSON-строка собирается вручную (`logger_fmt_json`) с сортировкой
//     биндингов: `JSON.stringify` в V недоступен для смешанных Dyn-карт;
//   * добавлены `log()` и `fatal()`…`trace()` — в JS-файле их нет (их роль
//     играет `LoggerFactory`), но без них файл не является логгером;
//   * sink (`LoggerSink`) — дополнение порта: bunyan в JS пишет в stdout,
//     здесь по умолчанию stderr, чтобы не смешиваться с выводом приложения;
//   * `hostname`/`pid`/`v` — как в bunyan: `os.hostname()`, `os.getpid()`,
//     `v: 0`; `time` — ISO-8601 (`logger_fmt_iso_now`).

import os

// BunyanLoggerOpts — опции (JS: `BunyanLoggerOptions`).
pub struct BunyanLoggerOpts {
pub mut:
	level         Dyn
	create_logger ?LogCreator
	// bunyan_name — `opts.bunyan.name` (по умолчанию "moleculer").
	bunyan_name   string
}

// BunyanLogger — логгер в формате bunyan.
pub struct BunyanLogger {
pub mut:
	BaseLogger
	opts   BunyanLoggerOpts
	bunyan Dyn
	sink   LoggerSink
}

// new_bunyan_logger — конструктор `new BunyanLogger(opts)`.
pub fn new_bunyan_logger(opts ?BunyanLoggerOpts) BunyanLogger {
	mut o := BunyanLoggerOpts{
		level:       Dyn('info')
		bunyan_name: 'moleculer'
	}
	if v := opts {
		o = v
		if !is_log_level_value(o.level) {
			o.level = Dyn('info')
		}
		if o.bunyan_name == '' {
			o.bunyan_name = 'moleculer'
		}
	}
	base := new_base_logger(LoggerOpts{
		level:         o.level
		create_logger: o.create_logger
	})
	o.level = base.opts.level
	return BunyanLogger{
		BaseLogger: base
		opts:       o
		bunyan:     Dyn(0)
		sink:       StderrLoggerSink{}
	}
}

// is_library_available — пакет bunyan в V-порту не подключается.
pub fn (l &BunyanLogger) is_library_available() bool {
	_ = l
	return false
}

// missing_library_message — текст ошибки из JS-версии (broker.fatal).
pub fn (l &BunyanLogger) missing_library_message() string {
	_ = l
	return "The 'bunyan' package is missing! Please install it with 'npm install bunyan --save' command!"
}

// init — инициализация (JS: `init(loggerFactory)`).
pub fn (mut l BunyanLogger) init(factory Dyn) {
	l.BaseLogger.init(factory)
	// `require("bunyan")` недоступен: экземпляра пакета нет.
	l.bunyan = Dyn(0)
}

// set_sink — сменить приёмник строк (дополнение порта).
pub fn (mut l BunyanLogger) set_sink(sink LoggerSink) {
	l.sink = sink
}

// set_level — сменить уровень и синхронизировать копию в `opts`.
pub fn (mut l BunyanLogger) set_level(level Dyn) bool {
	ok := l.BaseLogger.set_level(level)
	if ok {
		l.opts.level = level
	}
	return ok
}

// child — логгер с дополнительными биндингами.
pub fn (l &BunyanLogger) child(bindings map[string]Dyn) BunyanLogger {
	return BunyanLogger{
		BaseLogger: l.BaseLogger.child(bindings)
		opts:       l.opts
		bunyan:     l.bunyan
		sink:       l.sink
	}
}

// render_record — JSON-строка bunyan для биндингов.
pub fn (l &BunyanLogger) render_record(bindings map[string]Dyn, level string, args []Dyn) string {
	printer := DefaultLoggerObjectPrinter{}
	mut fields := []LoggerFmtField{}
	fields << LoggerFmtField{
		key:   'name'
		value: Dyn(l.opts.bunyan_name)
	}
	fields << LoggerFmtField{
		key:   'hostname'
		value: Dyn(logger_fmt_hostname())
	}
	fields << LoggerFmtField{
		key:   'pid'
		value: Dyn(os.getpid())
	}
	fields << LoggerFmtField{
		key:   'level'
		value: Dyn(logger_fmt_level_number(level))
	}
	fields << LoggerFmtField{
		key:   'msg'
		value: Dyn(logger_fmt_print_args(printer, args))
	}
	fields << LoggerFmtField{
		key:   'time'
		value: Dyn(logger_fmt_iso_now())
	}
	fields << LoggerFmtField{
		key:   'v'
		value: Dyn(0)
	}
	skip := ['name', 'hostname', 'pid', 'level', 'msg', 'time', 'v']
	fields << logger_fmt_bindings_fields(bindings, skip)
	return logger_fmt_json(fields)
}

// log — записать сообщение уровня `level`.
pub fn (l &BunyanLogger) log(level string, args []Dyn) {
	mod := as_string(l.bindings['mod'])
	if !l.is_level_enabled(level, mod) {
		return
	}
	l.sink.write(l.render_record(l.bindings, level, args))
}

// fatal — уровень fatal.
pub fn (l &BunyanLogger) fatal(msg string) {
	l.log('fatal', [Dyn(msg)])
}

// error — уровень error.
pub fn (l &BunyanLogger) error(msg string) {
	l.log('error', [Dyn(msg)])
}

// warn — уровень warn.
pub fn (l &BunyanLogger) warn(msg string) {
	l.log('warn', [Dyn(msg)])
}

// info — уровень info.
pub fn (l &BunyanLogger) info(msg string) {
	l.log('info', [Dyn(msg)])
}

// debug — уровень debug.
pub fn (l &BunyanLogger) debug(msg string) {
	l.log('debug', [Dyn(msg)])
}

// trace — уровень trace.
pub fn (l &BunyanLogger) trace(msg string) {
	l.log('trace', [Dyn(msg)])
}

// get_log_handler — обработчик записи для биндингов.
pub fn (l &BunyanLogger) get_log_handler(bindings map[string]Dyn) ?LogHandler {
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
pub fn (x &BunyanLoggerOpts) str() string {
	return 'BunyanLoggerOpts'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &BunyanLogger) str() string {
	return 'BunyanLogger'
}
