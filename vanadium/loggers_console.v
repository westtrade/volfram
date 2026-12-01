module vanadium

// Порт `src/loggers/console.js` (82 строки) из MoleculerJS v0.15.2.
//
// Оригинал: `class ConsoleLogger extends FormattedLogger` — логгер, который
// печатает отформатированную строку в консоль:
//
//     getLogHandler(bindings) {
//         const level = bindings ? this.getLogLevel(bindings.mod) : null;
//         if (!level) return null;
//         const levelIdx = FormattedLogger.LEVELS.indexOf(level);
//         const formatter = this.getFormatter(bindings);
//         return (type, args) => {
//             const typeIdx = FormattedLogger.LEVELS.indexOf(type);
//             if (typeIdx > levelIdx) return;
//             const pargs = formatter(type, args);
//             switch (type) {
//                 case "fatal":
//                 case "error": return console.error(...pargs);
//                 case "warn":  return console.warn(...pargs);
//                 default:      return console.log(...pargs);
//             }
//         };
//     }
//
// Отличия от оригинала, неизбежные в V:
//   * `init()` в JS отключает `kleur`, если `!opts.colors`. В V цвета —
//     собственный рендер (`logger_fmt_colorize`), поэтому `colors_enabled`
//     просто наследует `opts.colors` (и это уже делает `ensure_ready()`);
//   * `console.error`/`console.warn`/`console.log` → три sink-а:
//     `stderr` (fatal/error), `stderr` (warn, как `console.warn` в Node) и
//     `stdout` (остальное). По умолчанию warn/error идут в stderr — так же,
//     как Node пишет `console.warn`/`console.error`;
//   * в V нет `console.log` с несколькими аргументами: строка уже собрана
//     форматтером (`format_line`), поэтому sink получает одну строку;
//   * `getLogHandler` в V возвращает `?LogHandler` (в JS — `null`), а уровень
//     проверяется тем же `logger_level_index` из `vanadium/loggers_base.v`;
//   * добавлены `log_level_handler()` (тот же обработчик без биндингов),
//     `set_stdout_sink()`/`set_stderr_sink()` для тестов и `writes` — счётчик
//     записей по уровням (в JS его нет; нужен для проверяемости).

// ConsoleLogger — логгер в консоль (порт `class ConsoleLogger`).
pub struct ConsoleLogger {
pub mut:
	FormattedLogger
	// stdout — sink для info/debug/trace (в JS `console.log`).
	stdout LoggerSink
	// stderr — sink для fatal/error/warn (в JS `console.error`/`console.warn`).
	stderr LoggerSink
	// writes — сколько строк записано по уровням (дополнение порта).
	writes map[string]int
}

// new_console_logger — конструктор `new ConsoleLogger(opts)`.
pub fn new_console_logger(opts ?FormattedLoggerOpts) ConsoleLogger {
	mut o := FormattedLoggerOpts{
		level: Dyn('info')
	}
	if v := opts {
		o = v
	}
	// JS: `ConsoleLogger` не форсит `colors`; значение приходит из опций.
	mut l := ConsoleLogger{
		FormattedLogger: new_formatted_logger(o)
		stdout:          StdoutLoggerSink{}
		stderr:          StderrLoggerSink{}
		writes:          map[string]int{}
	}
	l.sink = l.stdout
	l.ensure_ready()
	return l
}

// StdoutLoggerSink — sink в stdout (в JS `console.log`).
pub struct StdoutLoggerSink {}

pub fn (s StdoutLoggerSink) write(line string) {
	println(line)
}

// console_init — инициализация (JS: `init(loggerFactory)` + отключение kleur).
//
// Имя с префиксом: одноимённый `init` у встроенного `FormattedLogger` делает
// вызов неоднозначным (`ambiguous method init`).
pub fn (mut l ConsoleLogger) console_init(factory Dyn) {
	l.FormattedLogger.init(factory)
	// JS: `if (!this.opts.colors) kleur.enabled = false;`
	l.colors_enabled = l.FormattedLogger.opts.colors
}

// set_stdout_sink — заменить sink stdout (для тестов).
pub fn (mut l ConsoleLogger) set_stdout_sink(sink LoggerSink) {
	l.stdout = sink
}

// set_stderr_sink — заменить sink stderr (для тестов).
pub fn (mut l ConsoleLogger) set_stderr_sink(sink LoggerSink) {
	l.stderr = sink
}

// get_console_log_handler — обработчик записи для биндингов
// (порт `getLogHandler(bindings)`).
//
// Имя отличается от унаследованного `FormattedLogger.get_log_handler`:
// одноимённый метод у встроенной структуры делает вызов неоднозначным
// (`ambiguous method get_log_handler`), а V 0.5.2 не даёт указать, какой
// именно нужен.
pub fn (mut l ConsoleLogger) get_console_log_handler(bindings map[string]Dyn) ?LogHandler {
	mod := as_string(bindings['mod'])
	level := l.get_log_level(mod) or { return none }
	max_idx := logger_level_index(level)
	f := l.get_formatter(bindings)
	out := l.stdout
	err := l.stderr
	return LogHandler(fn [f, out, err, max_idx] (lvl string, args []Dyn) {
		if logger_level_index(lvl) > max_idx {
			return
		}
		line := f.format(lvl, args)
		if lvl == 'fatal' || lvl == 'error' || lvl == 'warn' {
			err.write(line)
		} else {
			out.write(line)
		}
	})
}

// write — записать запись уровня `level` (порт тела обработчика: маршрутизация
// по уровню + счётчик). Возвращает `false`, если уровень отфильтрован.
pub fn (mut l ConsoleLogger) write(level string, args []Dyn) bool {
	if logger_level_index(level) > l.max_level_index() {
		return false
	}
	f := l.get_formatter(map[string]Dyn{})
	line := f.format(level, args)
	if level == 'fatal' || level == 'error' || level == 'warn' {
		l.stderr.write(line)
	} else {
		l.stdout.write(line)
	}
	l.writes[level] = (l.writes[level] or { 0 }) + 1
	return true
}

// max_level_index — индекс текущего уровня (`LEVELS.indexOf(level)`).
fn (mut l ConsoleLogger) max_level_index() int {
	level := l.get_log_level('') or { 'info' }
	return logger_level_index(level)
}
