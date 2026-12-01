module vanadium

// Порт `src/loggers/file.js` из MoleculerJS v0.15.2.
//
// FileLogger — логгер, который копит отформатированные строки в очереди и
// сбрасывает их в файл пачкой (`flush`). Имя файла — шаблон с `{date}`,
// `{nodeID}`, `{namespace}`; каталог создаётся при `init`.
//
// Отличия от оригинала, неизбежные в V:
//   * наследования нет: `FileLogger` встраивает `FormattedLogger` (как
//     `ConsoleLogger`), а не расширяет его;
//   * `setInterval(flush, interval)` — в V 0.5.2 нет таймеров: интервал хранится
//     в `opts.interval`, а `flush()` вызывается вручную (раннером брокера или
//     тестом). Флаг `has_timer` повторяет JS-условие `interval > 0`;
//   * `fs.appendFile` — `os.open_file(..., 'a')` + запись; ошибка попадает в
//     `last_error` (в JS она уходила в `console.debug`);
//   * `os.EOL` — `\n` (в V нет платформенной константы; в JS на Windows это
//     `\r\n`);
//   * `new Date().toISOString().substring(0, 10)` → `file_logger_date(now)`
//     поверх `time.Time` (`time.utc()` + ручная сборка `YYYY-MM-DD`);
//   * цвета принудительно выключены (`opts.colors = false`) — как в JS:
//     в файл пишутся строки без ANSI-последовательностей, они ещё и
//     вычищаются регуляркой из JS (`\u001b\[.*?m`);
//   * одноимённые методы встроенного `FormattedLogger` (`init`, `child`,
//     `set_level`, `get_log_handler`) дают `ambiguous method` при вызове через
//     `FileLogger`, поэтому собственные методы названы с префиксом
//     (`file_init`, `get_file_log_handler`);
//   * `logFolder` в JS — поле, вычисленное в `init`; здесь `log_folder`,
//     а `folder`/`filename` рендерятся тем же `render()`, что и в JS.

import os
import time

// file_logger_default_folder — JS: `folder: "./logs"`.
pub const file_logger_default_folder = './logs'

// file_logger_default_filename — JS: `filename: "moleculer-{date}.log"`.
pub const file_logger_default_filename = 'moleculer-{date}.log'

// file_logger_default_interval — JS: `interval: 1 * 1000` (мс).
pub const file_logger_default_interval = 1000

// FileLoggerOpts — опции (JS: `FileLoggerOptions`).
pub struct FileLoggerOpts {
pub mut:
	// level — как у базового логгера: строка или карта `модуль → уровень`.
	level          Dyn
	create_logger  ?LogCreator
	// colors — в JS принудительно `false`; поле оставлено для совместимости.
	colors         bool
	module_colors  ?Dyn
	formatter      string = 'full'
	custom_formatter ?LoggerFormatterFunc
	object_printer ?LoggerObjectPrinter
	auto_padding   bool
	// folder — каталог логов (может содержать `{nodeID}`/`{namespace}`).
	folder         string = file_logger_default_folder
	// filename — шаблон имени файла (`{date}`, `{nodeID}`, `{namespace}`).
	filename       string = file_logger_default_filename
	// eol — разделитель строк (JS: `os.EOL`).
	eol            string = '\n'
	// interval — период автосброса в мс; `0` — сбрасывать сразу после записи.
	interval       int    = file_logger_default_interval
}

// FileLoggerState — изменяемое состояние файлового логгера.
//
// Отдельная `@[heap]`-структура нужна из-за ограничения V 0.5.2: замыкание,
// захватившее `[mut l]` (логгер по значению), генерирует битый C
// (`invalid type argument of '->'`). Указатель на heap-структуру, захваченный
// по значению, работает — на этом же приёме построены `middleware_test.v` и
// `ActionLoggerMiddleware`.
@[heap]
pub struct FileLoggerState {
pub mut:
	// queue — накопленные строки (JS: `this.queue`).
	queue            []string
	// log_folder — вычисленный каталог (JS: `this.logFolder`).
	log_folder       string
	// current_filename — последнее имя файла (JS: `this.currentFilename`).
	current_filename string
	// has_timer — в JS `this.timer !== null`; здесь только флаг.
	has_timer        bool
	// writes — счётчик успешных сбросов (дополнение порта).
	writes           int
	// last_error — текст последней ошибки записи (в JS — `console.debug`).
	last_error       string
}

// FileLogger — файловый логгер (JS: class FileLogger extends FormattedLogger).
pub struct FileLogger {
pub mut:
	FormattedLogger
	file_opts FileLoggerOpts
	state     &FileLoggerState
}

// new_file_logger — конструктор `new FileLogger(opts)`.
pub fn new_file_logger(opts ?FileLoggerOpts) FileLogger {
	mut o := FileLoggerOpts{
		level:    Dyn('info')
		colors:   false
		formatter: 'full'
		folder:   file_logger_default_folder
		filename: file_logger_default_filename
		eol:      '\n'
		interval: file_logger_default_interval
	}
	if v := opts {
		o = v
	}
	if !is_log_level_value(o.level) {
		o.level = Dyn('info')
	}
	if o.formatter == '' {
		o.formatter = 'full'
	}
	if o.folder == '' {
		o.folder = file_logger_default_folder
	}
	if o.filename == '' {
		o.filename = file_logger_default_filename
	}
	if o.eol == '' {
		o.eol = '\n'
	}
	// JS: `this.opts.colors = false` — в файл цвета не пишутся.
	o.colors = false

	fl := new_formatted_logger(FormattedLoggerOpts{
		level:            o.level
		create_logger:    o.create_logger
		colors:           false
		module_colors:    o.module_colors
		formatter:        o.formatter
		custom_formatter: o.custom_formatter
		object_printer:   o.object_printer
		auto_padding:     o.auto_padding
	})

	return FileLogger{
		FormattedLogger: fl
		file_opts:       o
		state:           &FileLoggerState{}
	}
}

// file_logger_date — `new Date().toISOString().substring(0, 10)`.
pub fn file_logger_date(now time.Time) string {
	return logger_fmt_iso_at(now)[0..10]
}

// file_logger_broker_field — поле брокера из `Dyn` (JS: `this.broker.nodeID`).
fn file_logger_broker_field(broker Dyn, key string) string {
	if broker is map[string]Dyn {
		return as_string(broker[key] or { Dyn('') })
	}
	return ''
}

// file_init — инициализация (JS: `init(loggerFactory)`).
//
// Считает каталог логов, создаёт его и ставит флаг «есть таймер» по
// `interval > 0` (сам таймер не создаётся — см. шапку).
pub fn (mut l FileLogger) file_init(factory Dyn) {
	l.FormattedLogger.init(factory)
	node_id := file_logger_broker_field(l.FormattedLogger.broker, 'nodeID')
	namespace := file_logger_broker_field(l.FormattedLogger.broker, 'namespace')
	mut vars := map[string]string{}
	vars['nodeID'] = node_id
	vars['namespace'] = namespace
	folder := l.render(l.file_opts.folder, vars)
	// path.resolve: пустой путь → текущий каталог.
	l.state.log_folder = if folder == '' { '.' } else { folder }
	if l.state.log_folder != '.' && l.state.log_folder != '' {
		os.mkdir_all(l.state.log_folder) or { l.state.last_error = err.msg() }
	}
	l.state.has_timer = l.file_opts.interval > 0
}

// file_stop — остановка логгера (JS: `stop()` → `flush()`).
pub fn (mut l FileLogger) file_stop() ! {
	l.state.has_timer = false
	l.flush()!
}

// get_filename — текущее имя файла (JS: `getFilename()`).
pub fn (mut l FileLogger) get_filename() string {
	date := file_logger_date(time.now())
	node_id := file_logger_broker_field(l.FormattedLogger.broker, 'nodeID')
	namespace := file_logger_broker_field(l.FormattedLogger.broker, 'namespace')
	mut vars := map[string]string{}
	vars['date'] = date
	vars['nodeID'] = node_id
	vars['namespace'] = namespace
	name := l.render(l.file_opts.filename, vars)
	folder := if l.state.log_folder == '' { '.' } else { l.state.log_folder }
	return '${folder}/${name}'
}

// get_file_log_handler — обработчик записи (JS: `getLogHandler(bindings)`).
//
// Кладёт отформатированную строку без ANSI-кодов в очередь; при
// `interval == 0` сразу сбрасывает её на диск.
pub fn (mut l FileLogger) get_file_log_handler(bindings map[string]Dyn) ?LogHandler {
	mod := as_string(bindings['mod'])
	level := l.get_log_level(mod) or { return none }
	if !l.is_level_enabled(level, mod) {
		return none
	}
	level_idx := logger_level_index(level)
	f := l.get_formatter(bindings)
	// Захват указателя на heap-состояние по значению (см. `FileLoggerState`).
	mut st := l.state
	eol := l.file_opts.eol
	immediate := l.file_opts.interval == 0
	return LogHandler(fn [mut st, f, level_idx, eol, immediate] (lvl string, args []Dyn) {
		if logger_level_index(lvl) > level_idx {
			return
		}
		msg := file_logger_strip_ansi(f.format(lvl, args))
		st.queue << msg
		if immediate {
			file_logger_flush_state(mut st, eol) or {}
		}
	})
}

// file_logger_strip_ansi — удаление ANSI-последовательностей
// (JS: `replace(/\u001b\[.*?m/g, "")`).
pub fn file_logger_strip_ansi(s string) string {
	if !s.contains('\u001b') {
		return s
	}
	mut out := []u8{cap: s.len}
	mut i := 0
	for i < s.len {
		if s[i] == 0x1b && i + 1 < s.len && s[i + 1] == `[` {
			mut j := i + 2
			for j < s.len && s[j] != `m` {
				j++
			}
			// `m` найден — пропускаем последовательность целиком.
			i = if j < s.len { j + 1 } else { s.len }
			continue
		}
		out << s[i]
		i++
	}
	return out.bytestr()
}

// flush — сбросить очередь в файл (JS: `flush()`).
//
// Имя файла пересчитывается при каждом сбросе, как в JS (`getFilename()`
// вызывается внутри `flush`). Ошибка записи не бросается — она попадает в
// `last_error`, как `console.debug` в оригинале.
pub fn (mut l FileLogger) flush() ! {
	if l.state.queue.len == 0 {
		return
	}
	filename := l.get_filename()
	l.state.current_filename = filename
	// JS полагается на `makeDirs` из `init`; здесь каталог проверяется на
	// каждом сбросе — дешевле, чем потерять строки при смене `{date}`.
	dir := os.dir(filename)
	if dir != '' && dir != '.' {
		os.mkdir_all(dir) or { l.state.last_error = err.msg() }
	}
	file_logger_flush_state(mut l.state, l.file_opts.eol)!
}

// file_logger_flush_state — сброс очереди состояния в файл.
fn file_logger_flush_state(mut st FileLoggerState, eol string) ! {
	if st.queue.len == 0 {
		return
	}
	rows := st.queue.clone()
	st.queue.clear()
	buf := rows.join(eol) + eol
	mut f := os.open_file(st.current_filename, 'a') or {
		st.last_error = err.msg()
		return
	}
	f.write_string(buf) or {
		st.last_error = err.msg()
		f.close()
		return
	}
	f.close()
	st.writes++
}

// pending — сколько строк ждёт сброса (дополнение порта, для тестов).
pub fn (l &FileLogger) pending() int {
	return l.state.queue.len
}

// queue_message — положить готовую строку в очередь (дополнение порта:
// в JS это делает обработчик из `getLogHandler`).
pub fn (mut l FileLogger) queue_message(msg string) {
	l.state.queue << msg
	if l.file_opts.interval == 0 {
		l.flush() or {}
	}
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &FileLoggerOpts) str() string {
	return 'FileLoggerOpts'
}
