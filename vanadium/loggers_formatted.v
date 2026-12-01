module vanadium

// Порт `src/loggers/formatted.js` из MoleculerJS v0.15.2.
//
// FormattedLogger — «форматирующий» логгер: собирает строку записи из уровня,
// биндингов (`nodeID`/`ns`/`mod`), времени и аргументов и отдаёт её в sink.
// В JS он абстрактный: наследники (`console.js`, `file.js`) берут
// `getFormatter(bindings)` и пишут результат в свой поток. Здесь он сам
// работает как готовый логгер с выводом в stderr — ровно то, что нужно, пока
// `console`/`file` не портированы (см. «Отличия»).
//
// Отличия от оригинала, неизбежные в V:
//   * наследования нет: `FormattedLogger` встраивает `BaseLogger` (как
//     `FastestValidator` встраивает `ValidatorBase`); `console.js`/`file.js`
//     должны встроить уже его;
//   * kleur — глобальный переключатель `kleur.enabled`; в V глобального
//     состояния нет, цвета хранятся в самом логгере (`colors`), а `getColor`
//     реализован локальными ANSI-кодами (`logger_fmt_colorize`);
//   * `formatter` в JS — строка ИЛИ функция; в V функции как значения в полях
//     дают битый C, поэтому строка — `formatter`, а функция — отдельное поле
//     `custom_formatter ?LoggerFormatterFunc` (однометодный интерфейс);
//   * `objectPrinter` — тоже функция в JS; здесь интерфейс
//     `LoggerObjectPrinter` с методом `print(value Dyn) string`;
//   * `getLogHandler` в JS-файле НЕТ (он в `console.js`/`file.js`). Здесь он
//     добавлен, чтобы файл был самодостаточным логгером: пишет готовую строку
//     в `sink` (по умолчанию stderr);
//   * `maxPrefixLength`/`autoPadding` живут в самом логгере и обновляются в
//     `get_formatter()` — как и в JS, но без побочного глобального эффекта;
//   * `new Date().toISOString()` → `time.utc()` + ручная ISO-8601-сборка
//     (`logger_fmt_iso_now`): в V 0.5.2 нет `Time.format_iso8601`;
//   * `util.inspect` → `logger_fmt_inspect` (глубина 2, как в оригинале);
//   * `JSON.stringify` → собственный детерминированный сборщик
//     `logger_fmt_json` с сортировкой ключей карт (карты V неупорядочены);
//   * `render()` (интерполяция `{key}`) перенесён вручную: regexp
//     `\{\s?(\w+)\s?\}` заменён посимвольным разбором;
//   * добавлены `log()`/`fatal()`/…/`trace()` и `child()`, которых в JS-файле
//     нет (их роль играет `LoggerFactory`), — для единого интерфейса порта;
//   * `moduleColors: true` в JS разворачивается в список цветов в `init()`;
//     в V `module_colors` — `Dyn` (bool или `[]string`), разворачивается там же.

import json
import os
import time

// ── Sink: куда пишутся готовые строки ───────────────────────────────────────

// LoggerSink — приёмник готовых строк журнала (в JS — `process.stdout`/файл).
pub interface LoggerSink {
	write(line string)
}

// StderrLoggerSink — sink по умолчанию: пишет в stderr (как console-логгер,
// который в JS по умолчанию смотрит в stderr для warn/error и в stdout).
pub struct StderrLoggerSink {}

pub fn (s StderrLoggerSink) write(line string) {
	eprintln(line)
}

// MemoryLoggerSink — sink в память: удобен для тестов и для встраивания.
pub struct MemoryLoggerSink {
pub mut:
	lines []string
}

pub fn (mut m MemoryLoggerSink) write(line string) {
	m.lines << line
}

// output — все строки через перевод строки.
pub fn (m &MemoryLoggerSink) output() string {
	return m.lines.join('\n')
}

// last — последняя записанная строка ('' если пусто).
pub fn (m &MemoryLoggerSink) last() string {
	if m.lines.len == 0 {
		return ''
	}
	return m.lines[m.lines.len - 1]
}

// clear — очистить накопленные строки.
pub fn (mut m MemoryLoggerSink) clear() {
	m.lines.clear()
}

// ── Форматирование Dyn ──────────────────────────────────────────────────────

// logger_fmt_text — человекочитаемое значение (аналог `String(value)`).
fn logger_fmt_text(v Dyn) string {
	if v is string {
		return v
	}
	if v is bool {
		return if v { 'true' } else { 'false' }
	}
	if v is int {
		return '${v}'
	}
	if v is i64 {
		return '${v}'
	}
	if v is f64 {
		return '${v}'
	}
	if v is []Dyn {
		mut parts := []string{cap: v.len}
		for item in v {
			parts << logger_fmt_text(item)
		}
		return '[' + parts.join(', ') + ']'
	}
	if v is map[string]Dyn {
		mut keys := v.keys()
		keys.sort()
		mut parts := []string{cap: keys.len}
		for k in keys {
			parts << '${k}: ${logger_fmt_text(v[k])}'
		}
		return '{' + parts.join(', ') + '}'
	}
	// `println(Dyn)` вешает компилятор V 0.5.2, но интерполяция безопасна.
	return '${v}'
}

// logger_fmt_inspect — аналог `util.inspect(o, { depth: 2 })`.
fn logger_fmt_inspect(v Dyn, depth int) string {
	if v is map[string]Dyn {
		if depth <= 0 {
			return '[Object]'
		}
		mut keys := v.keys()
		keys.sort()
		if keys.len == 0 {
			return '{}'
		}
		mut parts := []string{cap: keys.len}
		for k in keys {
			parts << '${k}: ${logger_fmt_inspect(v[k], depth - 1)}'
		}
		return '{ ' + parts.join(', ') + ' }'
	}
	if v is []Dyn {
		if depth <= 0 {
			return '[Array]'
		}
		if v.len == 0 {
			return '[]'
		}
		mut parts := []string{cap: v.len}
		for item in v {
			parts << logger_fmt_inspect(item, depth - 1)
		}
		return '[ ' + parts.join(', ') + ' ]'
	}
	return logger_fmt_text(v)
}

// logger_fmt_print_args — `printArgs` из JS: объекты/массивы печатаются
// объектным принтером, остальное — как есть; склейка через пробел.
fn logger_fmt_print_args(printer LoggerObjectPrinter, args []Dyn) string {
	mut parts := []string{cap: args.len}
	for a in args {
		if is_object(a) {
			parts << printer.print(a)
		} else {
			parts << logger_fmt_text(a)
		}
	}
	return parts.join(' ')
}

// ── Детерминированный JSON ──────────────────────────────────────────────────

// LoggerFmtField — поле JSON-объекта в порядке добавления.
struct LoggerFmtField {
	key   string
	value Dyn
}

// logger_fmt_is_map — проверка без смарткаста (иначе `as_map` получает map).
fn logger_fmt_is_map(v Dyn) bool {
	return v is map[string]Dyn
}

// logger_fmt_json_value — значение в JSON-виде.
fn logger_fmt_json_value(v Dyn) string {
	if v is string {
		return json.encode(v)
	}
	if v is bool {
		return if v { 'true' } else { 'false' }
	}
	if v is int {
		return '${v}'
	}
	if v is i64 {
		return '${v}'
	}
	if v is f64 {
		if v != v {
			return 'null'
		}
		return '${v}'
	}
	if v is []Dyn {
		mut parts := []string{cap: v.len}
		for item in v {
			parts << logger_fmt_json_value(item)
		}
		return '[' + parts.join(',') + ']'
	}
	if v is map[string]Dyn {
		mut keys := v.keys()
		keys.sort()
		mut parts := []string{cap: keys.len}
		for k in keys {
			parts << '${json.encode(k)}:${logger_fmt_json_value(v[k])}'
		}
		return '{' + parts.join(',') + '}'
	}
	return json.encode(logger_fmt_text(v))
}

// logger_fmt_json — JSON-объект из полей в заданном порядке.
fn logger_fmt_json(fields []LoggerFmtField) string {
	mut parts := []string{cap: fields.len}
	for f in fields {
		parts << '${json.encode(f.key)}:${logger_fmt_json_value(f.value)}'
	}
	return '{' + parts.join(',') + '}'
}

// logger_fmt_bindings_fields — поля биндингов (ключи отсортированы), кроме
// перечисленных в `skip`.
fn logger_fmt_bindings_fields(bindings map[string]Dyn, skip []string) []LoggerFmtField {
	mut out := []LoggerFmtField{}
	mut keys := bindings.keys()
	keys.sort()
	for k in keys {
		if k in skip {
			continue
		}
		out << LoggerFmtField{
			key:   k
			value: bindings[k]
		}
	}
	return out
}

// ── Время ───────────────────────────────────────────────────────────────────

// logger_fmt_pad_zero — число с ведущими нулями до ширины `width`.
fn logger_fmt_pad_zero(n int, width int) string {
	mut s := '${n}'
	for s.len < width {
		s = '0' + s
	}
	return s
}

// logger_fmt_iso_at — ISO-8601 с миллисекундами и `Z` (JS: toISOString()).
fn logger_fmt_iso_at(t time.Time) string {
	ms := t.nanosecond / 1_000_000
	return '${t.year}-${logger_fmt_pad_zero(t.month, 2)}-${logger_fmt_pad_zero(t.day, 2)}T${logger_fmt_pad_zero(t.hour, 2)}:${logger_fmt_pad_zero(t.minute, 2)}:${logger_fmt_pad_zero(t.second, 2)}.${logger_fmt_pad_zero(ms, 3)}Z'
}

// logger_fmt_iso_now — текущее время в ISO-8601 (UTC, как `new Date()`).
fn logger_fmt_iso_now() string {
	return logger_fmt_iso_at(time.utc())
}

// logger_fmt_time_now — `toISOString().substring(11)` — `HH:MM:SS.mmmZ`.
fn logger_fmt_time_now() string {
	iso := logger_fmt_iso_now()
	return iso[11..]
}

// logger_fmt_hostname — имя хоста (JS: `os.hostname()`).
fn logger_fmt_hostname() string {
	return os.hostname() or { 'localhost' }
}

// ── Уровни и цвета ──────────────────────────────────────────────────────────

// logger_fmt_level_number — числовой уровень bunyan/pino.
fn logger_fmt_level_number(level string) int {
	return match level {
		'trace' { 10 }
		'debug' { 20 }
		'info' { 30 }
		'warn' { 40 }
		'error' { 50 }
		'fatal' { 60 }
		else { 30 }
	}
}

// logger_level_index — индекс уровня в `logger_levels` (-1 для неизвестного).
fn logger_level_index(level string) int {
	return logger_levels.index(level)
}

// logger_fmt_ansi — ANSI-код цвета kleur-стиля ('' для неизвестного).
fn logger_fmt_ansi(name string) string {
	return match name {
		'red' { '\x1b[31m' }
		'red_inverse' { '\x1b[31;7m' }
		'yellow' { '\x1b[33m' }
		'green' { '\x1b[32m' }
		'cyan' { '\x1b[36m' }
		'blue' { '\x1b[34m' }
		'magenta' { '\x1b[35m' }
		'grey' { '\x1b[90m' }
		'gray' { '\x1b[90m' }
		'bold.yellow' { '\x1b[1;33m' }
		'bold.cyan' { '\x1b[1;36m' }
		'bold.green' { '\x1b[1;32m' }
		'bold.magenta' { '\x1b[1;35m' }
		'bold.blue' { '\x1b[1;34m' }
		else { '' }
	}
}

// logger_fmt_colorize — покрасить текст (kleur-функция).
fn logger_fmt_colorize(name string, text string, enabled bool) string {
	if !enabled {
		return text
	}
	code := logger_fmt_ansi(name)
	if code == '' {
		return text
	}
	return '${code}${text}\x1b[0m'
}

// logger_fmt_level_color — цвет уровня (JS: getColor()).
fn logger_fmt_level_color(level string) string {
	return match level {
		'fatal' { 'red_inverse' }
		'error' { 'red' }
		'warn' { 'yellow' }
		'debug' { 'magenta' }
		'trace' { 'grey' }
		else { 'green' }
	}
}

// logger_fmt_pad_right — `_.padEnd(text, width)`.
fn logger_fmt_pad_right(text string, width int) string {
	if text.len >= width {
		return text
	}
	return text + ' '.repeat(width - text.len)
}

// logger_fmt_bracketed — `kleur.grey(`[${text}]`)`.
fn logger_fmt_bracketed(text string, colors bool) string {
	return '[' + logger_fmt_colorize('grey', text, colors) + ']'
}

// default_module_colors — список цветов модулей из JS (moduleColors: true).
fn default_module_colors() []string {
	return ['yellow', 'bold.yellow', 'cyan', 'bold.cyan', 'green', 'bold.green',
		'magenta', 'bold.magenta', 'blue', 'bold.blue']
}

// build_level_color_str — `levelColorStr` из JS: уровень в верхнем регистре,
// дополненный до 5 символов и покрашенный.
fn build_level_color_str(colors bool) map[string]string {
	mut m := map[string]string{}
	for level in logger_levels {
		m[level] = logger_fmt_colorize(logger_fmt_level_color(level), logger_fmt_pad_right(level.to_upper(),
			5), colors)
	}
	return m
}

// ── Интерфейсы форматирования ───────────────────────────────────────────────

// LoggerObjectPrinter — печать объекта (JS: `opts.objectPrinter`).
pub interface LoggerObjectPrinter {
	print(value Dyn) string
}

// DefaultLoggerObjectPrinter — печать через `logger_fmt_inspect` (глубина 2).
pub struct DefaultLoggerObjectPrinter {}

pub fn (p DefaultLoggerObjectPrinter) print(value Dyn) string {
	return logger_fmt_inspect(value, 2)
}

// default_logger_object_printer — объектный принтер по умолчанию.
fn default_logger_object_printer() LoggerObjectPrinter {
	return DefaultLoggerObjectPrinter{}
}

// LoggerFormatter — готовый форматтер записи (JS: результат `getFormatter`).
pub interface LoggerFormatter {
	format(level string, args []Dyn) string
}

// LoggerFormatterFunc — пользовательский форматтер (JS: `formatter`-функция).
pub interface LoggerFormatterFunc {
	format(level string, args []Dyn, bindings map[string]Dyn, printer LoggerObjectPrinter) string
}

// LogFormatterJSON — formatter == "json".
struct LogFormatterJSON {
	printer  LoggerObjectPrinter
	bindings map[string]Dyn
}

fn (f LogFormatterJSON) format(level string, args []Dyn) string {
	mut fields := []LoggerFmtField{}
	fields << LoggerFmtField{
		key:   'ts'
		value: Dyn(time.now().unix_milli())
	}
	fields << LoggerFmtField{
		key:   'level'
		value: Dyn(level)
	}
	fields << LoggerFmtField{
		key:   'msg'
		value: Dyn(logger_fmt_print_args(f.printer, args))
	}
	mut skip := []string{}
	skip << 'ts'
	skip << 'level'
	skip << 'msg'
	fields << logger_fmt_bindings_fields(f.bindings, skip)
	return logger_fmt_json(fields)
}

// LogFormatterJSONExt — formatter == "jsonext".
struct LogFormatterJSONExt {
	printer  LoggerObjectPrinter
	bindings map[string]Dyn
}

fn (f LogFormatterJSONExt) format(level string, args []Dyn) string {
	mut msg := ''
	mut arg_fields := []LoggerFmtField{}
	if args.len > 0 && logger_fmt_is_map(args[0]) {
		// JS: Object.assign(res, args[0]); message — из остальных аргументов.
		m := as_map(args[0])
		mut keys := m.keys()
		keys.sort()
		for k in keys {
			arg_fields << LoggerFmtField{
				key:   k
				value: m[k]
			}
		}
		msg = logger_fmt_print_args(f.printer, args[1..])
	} else {
		msg = logger_fmt_print_args(f.printer, args)
	}
	mut fields := []LoggerFmtField{}
	fields << LoggerFmtField{
		key:   'time'
		value: Dyn(logger_fmt_iso_now())
	}
	fields << LoggerFmtField{
		key:   'level'
		value: Dyn(level)
	}
	fields << LoggerFmtField{
		key:   'message'
		value: Dyn(msg)
	}
	mut skip := []string{}
	skip << 'time'
	skip << 'level'
	skip << 'message'
	fields << logger_fmt_bindings_fields(f.bindings, skip)
	for af in arg_fields {
		if af.key in skip {
			continue
		}
		fields << af
	}
	return logger_fmt_json(fields)
}

// LogFormatterSimple — formatter == "simple".
struct LogFormatterSimple {
	level_color_str map[string]string
	printer         LoggerObjectPrinter
}

fn (f LogFormatterSimple) format(level string, args []Dyn) string {
	return '${f.level_color_str[level]} - ${logger_fmt_print_args(f.printer, args)}'
}

// LogFormatterShort — formatter == "short".
struct LogFormatterShort {
	level_color_str   map[string]string
	printer           LoggerObjectPrinter
	mod_color_name    string
	prefix_len        int
	auto_padding      bool
	max_prefix_length int
	colors            bool
}

fn (f LogFormatterShort) format(level string, args []Dyn) string {
	mut pad := ''
	if f.auto_padding {
		n := f.max_prefix_length - f.prefix_len
		if n > 0 {
			pad = ' '.repeat(n)
		}
	}
	colon := logger_fmt_colorize('grey', ':', f.colors)
	return '${logger_fmt_bracketed(logger_fmt_time_now(), f.colors)} ${f.level_color_str[level]} ${f.mod_color_name}${pad}${colon} ${logger_fmt_print_args(f.printer,
		args)}'
}

// LogFormatterFull — formatter == "full" (умолчание).
struct LogFormatterFull {
	level_color_str   map[string]string
	printer           LoggerObjectPrinter
	module_color_name string
	prefix_len        int
	auto_padding      bool
	max_prefix_length int
	colors            bool
}

fn (f LogFormatterFull) format(level string, args []Dyn) string {
	mut pad := ''
	if f.auto_padding {
		n := f.max_prefix_length - f.prefix_len
		if n > 0 {
			pad = ' '.repeat(n)
		}
	}
	colon := logger_fmt_colorize('grey', ':', f.colors)
	return '${logger_fmt_bracketed(logger_fmt_iso_now(), f.colors)} ${f.level_color_str[level]} ${f.module_color_name}${pad}${colon} ${logger_fmt_print_args(f.printer,
		args)}'
}

// LogFormatterTemplate — произвольный шаблон с `{timestamp}`/`{level}`/…
struct LogFormatterTemplate {
	template        string
	level_color_str map[string]string
	printer         LoggerObjectPrinter
	bindings        map[string]Dyn
	mod_color_name  string
	colors          bool
}

fn (f LogFormatterTemplate) format(level string, args []Dyn) string {
	iso := logger_fmt_iso_now()
	mut values := map[string]string{}
	values['timestamp'] = logger_fmt_colorize('grey', iso, f.colors)
	values['time'] = logger_fmt_colorize('grey', iso[11..], f.colors)
	values['level'] = f.level_color_str[level]
	values['nodeID'] = logger_fmt_colorize('grey', as_string(f.bindings['nodeID']), f.colors)
	values['mod'] = f.mod_color_name
	values['msg'] = logger_fmt_print_args(f.printer, args)
	return logger_formatted_render(f.template, values)
}

// LogFormatterCustom — пользовательский форматтер из `custom_formatter`.
struct LogFormatterCustom {
	f        LoggerFormatterFunc
	printer  LoggerObjectPrinter
	bindings map[string]Dyn
}

fn (f LogFormatterCustom) format(level string, args []Dyn) string {
	return f.f.format(level, args, f.bindings, f.printer)
}

// logger_formatted_render — замена `str.replace(/\{\s?(\w+)\s?\}/g, …)`.
// Неизвестный ключ даёт пустую строку (как `obj[v] || ""`).
fn logger_formatted_render(str string, obj map[string]string) string {
	mut out := ''
	mut i := 0
	for i < str.len {
		c := str[i]
		if c == `{` {
			mut j := i + 1
			for j < str.len && str[j] != `}` {
				j++
			}
			if j < str.len {
				key := str[i + 1..j].trim_space()
				mut valid := key.len > 0
				for ch in key {
					if !((ch >= `a` && ch <= `z`) || (ch >= `A` && ch <= `Z`) || (ch >= `0` && ch <= `9`) || ch == `_`) {
						valid = false
					}
				}
				if valid {
					out += obj[key]
					i = j + 1
					continue
				}
			}
		}
		out += c.ascii_str()
		i++
	}
	return out
}

// ── Опции и логгер ──────────────────────────────────────────────────────────

// FormattedLoggerOpts — опции (JS: `FormattedLoggerOptions`).
pub struct FormattedLoggerOpts {
pub mut:
	level           Dyn
	create_logger   ?LogCreator
	colors          bool = true
	// module_colors — `false`/`true` или список цветов (`[]string`); none = не задан.
	module_colors   ?Dyn
	formatter       string = 'full'
	custom_formatter ?LoggerFormatterFunc
	object_printer  ?LoggerObjectPrinter
	auto_padding    bool
}

// FormattedLogger — форматирующий логгер (JS: class FormattedLogger).
pub struct FormattedLogger {
pub mut:
	BaseLogger
	opts              FormattedLoggerOpts
	sink              LoggerSink
	max_prefix_length int
	level_color_str   map[string]string
	module_colors     []string
	object_printer    LoggerObjectPrinter
	colors_enabled    bool
	ready             bool
}

// new_formatted_logger — конструктор `new FormattedLogger(opts)`.
pub fn new_formatted_logger(opts ?FormattedLoggerOpts) FormattedLogger {
	mut o := FormattedLoggerOpts{
		level: Dyn('info')
	}
	if v := opts {
		o = v
		if !is_log_level_value(o.level) {
			o.level = Dyn('info')
		}
	}
	if o.formatter == '' {
		o.formatter = 'full'
	}
	base := new_base_logger(LoggerOpts{
		level:         o.level
		create_logger: o.create_logger
	})
	o.level = base.opts.level
	return FormattedLogger{
		BaseLogger:        base
		opts:              o
		sink:              StderrLoggerSink{}
		max_prefix_length: 0
		level_color_str:   map[string]string{}
		module_colors:     []string{}
		object_printer:    DefaultLoggerObjectPrinter{}
		colors_enabled:    o.colors
		ready:             false
	}
}

// ensure_ready — ленивая инициализация того, что JS делает в `init()`.
fn (mut l FormattedLogger) ensure_ready() {
	if l.ready {
		return
	}
	if p := l.opts.object_printer {
		l.object_printer = p
	} else {
		l.object_printer = DefaultLoggerObjectPrinter{}
	}
	l.colors_enabled = l.opts.colors
	l.level_color_str = build_level_color_str(l.opts.colors)
	l.module_colors = []string{}
	if l.opts.colors {
		if raw := l.opts.module_colors {
			if raw is bool {
				if raw {
					l.module_colors = default_module_colors()
				}
			} else if raw is []string {
				l.module_colors = raw.clone()
			}
		}
	}
	l.ready = true
}

// init — инициализация (JS: `init(loggerFactory)`).
pub fn (mut l FormattedLogger) init(factory Dyn) {
	l.BaseLogger.init(factory)
	l.ready = false
	l.ensure_ready()
}

// set_sink — сменить приёмник строк (дополнение порта).
pub fn (mut l FormattedLogger) set_sink(sink LoggerSink) {
	l.sink = sink
}

// set_level — сменить уровень и синхронизировать копию в `opts`.
pub fn (mut l FormattedLogger) set_level(level Dyn) bool {
	ok := l.BaseLogger.set_level(level)
	if ok {
		l.opts.level = level
	}
	return ok
}

// child — логгер с дополнительными биндингами (дополнение порта).
pub fn (l &FormattedLogger) child(bindings map[string]Dyn) FormattedLogger {
	return FormattedLogger{
		BaseLogger:        l.BaseLogger.child(bindings)
		opts:              l.opts
		sink:              l.sink
		max_prefix_length: l.max_prefix_length
		level_color_str:   l.level_color_str.clone()
		module_colors:     l.module_colors.clone()
		object_printer:    l.object_printer
		colors_enabled:    l.colors_enabled
		ready:             l.ready
	}
}

// get_next_color — цвет модуля (JS: `getNextColor(mod)`).
// Хеш повторяет 32-битную арифметику JS (`hash = (hash << 5) - hash + code`).
pub fn (l &FormattedLogger) get_next_color(mod string) string {
	if l.opts.colors && l.module_colors.len > 0 {
		mut hash := i64(0)
		for ch in mod {
			hash = (hash * 32 - hash + i64(ch)) & 0xFFFFFFFF
		}
		mut signed := hash
		if signed > 0x7FFFFFFF {
			signed -= 0x100000000
		}
		if signed < 0 {
			signed = -signed
		}
		idx := int(signed % i64(l.module_colors.len))
		return l.module_colors[idx]
	}
	return 'grey'
}

// pad_left — выравнивание префикса при `autoPadding`.
pub fn (l &FormattedLogger) pad_left(len int) string {
	if l.opts.auto_padding {
		n := l.max_prefix_length - len
		if n > 0 {
			return ' '.repeat(n)
		}
	}
	return ''
}

// get_formatter — построить форматтер для биндингов
// (JS: `getFormatter(bindings)`).
pub fn (mut l FormattedLogger) get_formatter(bindings map[string]Dyn) LoggerFormatter {
	l.ensure_ready()
	mod := as_string(bindings['mod']).to_upper()
	mod_color_name := logger_fmt_colorize(l.get_next_color(mod), mod, l.opts.colors)
	node_id := as_string(bindings['nodeID'])
	module_color_name := if bindings.len > 0 {
		logger_fmt_colorize('grey', '${node_id}/', l.opts.colors) + mod_color_name
	} else {
		''
	}

	if f := l.opts.custom_formatter {
		return LogFormatterCustom{
			f:        f
			printer:  l.object_printer
			bindings: bindings
		}
	}

	formatter := l.opts.formatter
	if formatter == 'json' {
		return LogFormatterJSON{
			printer:  l.object_printer
			bindings: bindings
		}
	} else if formatter == 'jsonext' {
		return LogFormatterJSONExt{
			printer:  l.object_printer
			bindings: bindings
		}
	} else if formatter == 'simple' {
		return LogFormatterSimple{
			level_color_str: l.level_color_str
			printer:         l.object_printer
		}
	} else if formatter == 'short' {
		prefix_len := 23 + mod.len
		if prefix_len > l.max_prefix_length {
			l.max_prefix_length = prefix_len
		}
		return LogFormatterShort{
			level_color_str:   l.level_color_str
			printer:           l.object_printer
			mod_color_name:    mod_color_name
			prefix_len:        prefix_len
			auto_padding:      l.opts.auto_padding
			max_prefix_length: l.max_prefix_length
			colors:            l.opts.colors
		}
	} else if formatter == 'full' {
		prefix_len := 35 + node_id.len + mod.len
		if prefix_len > l.max_prefix_length {
			l.max_prefix_length = prefix_len
		}
		return LogFormatterFull{
			level_color_str:   l.level_color_str
			printer:           l.object_printer
			module_color_name: module_color_name
			prefix_len:        prefix_len
			auto_padding:      l.opts.auto_padding
			max_prefix_length: l.max_prefix_length
			colors:            l.opts.colors
		}
	}
	return LogFormatterTemplate{
		template:        formatter
		level_color_str: l.level_color_str
		printer:         l.object_printer
		bindings:        bindings
		mod_color_name:  mod_color_name
		colors:          l.opts.colors
	}
}

// render — интерполяция `{key}` в шаблоне (JS: `render(str, obj)`).
pub fn (l &FormattedLogger) render(str string, obj map[string]string) string {
	_ = l
	return logger_formatted_render(str, obj)
}

// format_line — готовая строка записи для биндингов (дополнение порта:
// в JS это делают `console.js`/`file.js`).
pub fn (mut l FormattedLogger) format_line(bindings map[string]Dyn, level string, args []Dyn) string {
	f := l.get_formatter(bindings)
	return f.format(level, args)
}

// log — записать сообщение уровня `level` в sink.
pub fn (mut l FormattedLogger) log(level string, args []Dyn) {
	mod := as_string(l.bindings['mod'])
	if !l.is_level_enabled(level, mod) {
		return
	}
	l.sink.write(l.format_line(l.bindings, level, args))
}

// fatal — уровень fatal.
pub fn (mut l FormattedLogger) fatal(msg string) {
	l.log('fatal', [Dyn(msg)])
}

// error — уровень error.
pub fn (mut l FormattedLogger) error(msg string) {
	l.log('error', [Dyn(msg)])
}

// warn — уровень warn.
pub fn (mut l FormattedLogger) warn(msg string) {
	l.log('warn', [Dyn(msg)])
}

// info — уровень info.
pub fn (mut l FormattedLogger) info(msg string) {
	l.log('info', [Dyn(msg)])
}

// debug — уровень debug.
pub fn (mut l FormattedLogger) debug(msg string) {
	l.log('debug', [Dyn(msg)])
}

// trace — уровень trace.
pub fn (mut l FormattedLogger) trace(msg string) {
	l.log('trace', [Dyn(msg)])
}

// get_log_handler — обработчик записи для биндингов
// (в JS-файле отсутствует; добавлен, см. шапку).
pub fn (mut l FormattedLogger) get_log_handler(bindings map[string]Dyn) ?LogHandler {
	level := l.get_log_level(as_string(bindings['mod'])) or { return none }
	if !l.is_level_enabled(level, as_string(bindings['mod'])) {
		return none
	}
	l.ensure_ready()
	f := l.get_formatter(bindings)
	sink := l.sink
	max_idx := logger_level_index(level)
	return LogHandler(fn [f, sink, max_idx] (lvl string, args []Dyn) {
		if logger_level_index(lvl) > max_idx {
			return
		}
		sink.write(f.format(lvl, args))
	})
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &LoggerFmtField) str() string {
	return 'LoggerFmtField'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &LogFormatterJSON) str() string {
	return 'LogFormatterJSON'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &LogFormatterJSONExt) str() string {
	return 'LogFormatterJSONExt'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &LogFormatterTemplate) str() string {
	return 'LogFormatterTemplate'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &LogFormatterCustom) str() string {
	return 'LogFormatterCustom'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &FormattedLoggerOpts) str() string {
	return 'FormattedLoggerOpts'
}
