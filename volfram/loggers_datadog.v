module volfram

// Порт `src/loggers/datadog.js` из MoleculerJS v0.15.2.
//
// Оригинал: копит записи в `queue` и по таймеру (`opts.interval`, по умолчанию
// 10 с) отправляет их батчем на Datadog HTTP API (`fetch`). API-ключ берётся из
// `opts.apiKey` или `DATADOG_API_KEY`; без ключа конструктор бросает
// MoleculerError.
//
// Честная деградация: HTTP-отправки в V-порту нет (сетевого клиента и
// таймеров в пакете нет). Записи по-прежнему попадают в очередь, доступны
// через `flush()`/`flush_json()` и параллельно пишутся в sink (по умолчанию
// stderr) — то есть логгер работает, а не притворяется, что отправил данные.
//
// Отличия от оригинала, неизбежные в V:
//   * `fetch` → TODO(port): нет HTTP-клиента; `flush()` только опустошает
//     очередь и собирает payload;
//   * `setInterval` → TODO(port): нет фоновых таймеров; `init()` лишь
//     запоминает, что интервал задан (`timer_active`), `stop()` сбрасывает
//     флаг и делает финальный `flush()`;
//   * `objectPrinter` по умолчанию — `DefaultLoggerObjectPrinter` (глубина 2);
//   * `MoleculerError` без кода в JS → здесь код 500 и тип
//     `DATADOG_API_KEY_MISSING` (в JS тип не задан);
//   * sink — дополнение порта (в JS запись уходит только в HTTP);
//   * `child()` копирует опции, но получает собственную очередь (в JS child
//     логгера нет — есть только `getLogHandler(bindings)`);
//   * `getTags` подставляет пустые строки вместо `undefined` (в V нет
//     `undefined`), поэтому `env:` может быть пустым;
//   * порядок полей payload фиксирован, ключи биндингов не сортируются
//     (в JS порядок тоже определяется вставкой).

import os
import time

// DatadogLoggerOpts — опции (JS: `DatadogLoggerOptions`).
pub struct DatadogLoggerOpts {
pub mut:
	level          Dyn
	create_logger  ?LogCreator
	url            string = 'https://http-intake.logs.datadoghq.com/api/v2/logs/'
	api_key        string
	dd_source      string = 'moleculer'
	env            string
	hostname       string
	interval       int    = 10000
	object_printer ?LoggerObjectPrinter
}

// DatadogLogRow — запись очереди (JS: `{ ts, level, msg, bindings }`).
pub struct DatadogLogRow {
pub mut:
	ts       i64
	level    string
	msg      string
	bindings map[string]Dyn
}

// DatadogLogger — логгер Datadog.
pub struct DatadogLogger {
pub mut:
	BaseLogger
	opts          DatadogLoggerOpts
	queue         []DatadogLogRow
	timer_active  bool
	last_payload  string
	sink          LoggerSink
	object_printer LoggerObjectPrinter
}

// new_datadog_logger — конструктор `new DatadogLogger(opts)`.
// Возвращает ошибку, если API-ключ не задан (как JS-версия).
pub fn new_datadog_logger(opts ?DatadogLoggerOpts) !DatadogLogger {
	mut o := DatadogLoggerOpts{
		level:     Dyn('info')
		url:       'https://http-intake.logs.datadoghq.com/api/v2/logs/'
		api_key:   ''
		dd_source: 'moleculer'
		env:       ''
		hostname:  ''
		interval:  10000
	}
	if v := opts {
		o = v
		if !is_log_level_value(o.level) {
			o.level = Dyn('info')
		}
	}
	if o.url == '' {
		o.url = 'https://http-intake.logs.datadoghq.com/api/v2/logs/'
	}
	if o.dd_source == '' {
		o.dd_source = 'moleculer'
	}
	if o.hostname == '' {
		o.hostname = logger_fmt_hostname()
	}
	key := if o.api_key != '' { o.api_key } else { os.getenv('DATADOG_API_KEY') }
	if key == '' {
		return IError(moleculer_error('Datadog API key is missing. Set DATADOG_API_KEY environment variable.',
			500, 'DATADOG_API_KEY_MISSING', map[string]Dyn{}))
	}
	o.api_key = key
	base := new_base_logger(LoggerOpts{
		level:         o.level
		create_logger: o.create_logger
	})
	o.level = base.opts.level
	mut printer := default_logger_object_printer()
	if p := o.object_printer {
		printer = p
	}
	return DatadogLogger{
		BaseLogger:     base
		opts:           o
		queue:          []DatadogLogRow{}
		timer_active:   o.interval > 0
		last_payload:   ''
		sink:           StderrLoggerSink{}
		object_printer: printer
	}
}

// init — инициализация (JS: `init(loggerFactory)` + `setInterval`).
pub fn (mut l DatadogLogger) init(factory Dyn) {
	l.BaseLogger.init(factory)
	// TODO(port): setInterval(flush, opts.interval) — фоновых таймеров нет.
	l.timer_active = l.opts.interval > 0
}

// set_sink — сменить приёмник строк (дополнение порта).
pub fn (mut l DatadogLogger) set_sink(sink LoggerSink) {
	l.sink = sink
}

// set_level — сменить уровень и синхронизировать копию в `opts`.
pub fn (mut l DatadogLogger) set_level(level Dyn) bool {
	ok := l.BaseLogger.set_level(level)
	if ok {
		l.opts.level = level
	}
	return ok
}

// child — логгер с дополнительными биндингами (своя очередь, общие опции).
pub fn (l &DatadogLogger) child(bindings map[string]Dyn) DatadogLogger {
	return DatadogLogger{
		BaseLogger:     l.BaseLogger.child(bindings)
		opts:           l.opts
		queue:          []DatadogLogRow{}
		timer_active:   l.timer_active
		last_payload:   ''
		sink:           l.sink
		object_printer: l.object_printer
	}
}

// make_row — запись очереди из аргументов (JS: push в `getLogHandler`).
pub fn (l &DatadogLogger) make_row(bindings map[string]Dyn, level string, args []Dyn) DatadogLogRow {
	return DatadogLogRow{
		ts:       time.now().unix_milli()
		level:    level
		msg:      logger_fmt_print_args(l.object_printer, args)
		bindings: bindings.clone()
	}
}

// get_tags — `ddtags` (JS: `getTags(row)`).
pub fn (l &DatadogLogger) get_tags(row DatadogLogRow) string {
	// Шаблонные строки JS печатают `undefined` для отсутствующей привязки
	// (`references/moleculer/src/loggers/datadog.js:getTags`), поэтому пустая
	// строка порта здесь неверна.
	mut tags := 'env:${l.opts.env},nodeID:${dd_binding(row.bindings, 'nodeID')},namespace:${dd_binding(row.bindings, 'ns')}'
	svc := dd_binding(row.bindings, 'svc')
	if svc != '' && svc != 'undefined' {
		tags += ',service:${svc}'
	}
	return tags
}

// dd_binding — значение привязки в виде `String(x)` из JS: отсутствующий ключ
// и `null` дают `undefined`.
fn dd_binding(b map[string]Dyn, key string) string {
	v := b[key] or { return 'undefined' }
	if v is Undef || is_null(v) {
		return 'undefined'
	}
	return as_string(v)
}

// render_row — JSON-объект записи Datadog (JS: элемент `data` в `flush`).
pub fn (l &DatadogLogger) render_row(row DatadogLogRow) string {
	mut fields := []LoggerFmtField{}
	fields << LoggerFmtField{
		key:   'timestamp'
		value: Dyn(row.ts)
	}
	fields << LoggerFmtField{
		key:   'level'
		value: Dyn(row.level)
	}
	fields << LoggerFmtField{
		key:   'message'
		value: Dyn(row.msg)
	}
	fields << LoggerFmtField{
		key:   'nodeID'
		value: Dyn(as_string(row.bindings['nodeID']))
	}
	fields << LoggerFmtField{
		key:   'namespace'
		value: Dyn(as_string(row.bindings['ns']))
	}
	svc := as_string(row.bindings['svc'])
	if svc != '' {
		fields << LoggerFmtField{
			key:   'service'
			value: Dyn(svc)
		}
	}
	version := as_string(row.bindings['ver'])
	if version != '' {
		fields << LoggerFmtField{
			key:   'version'
			value: Dyn(version)
		}
	}
	fields << LoggerFmtField{
		key:   'ddsource'
		value: Dyn(l.opts.dd_source)
	}
	fields << LoggerFmtField{
		key:   'ddtags'
		value: Dyn(l.get_tags(row))
	}
	fields << LoggerFmtField{
		key:   'hostname'
		value: Dyn(l.opts.hostname)
	}
	return logger_fmt_json(fields)
}

// render_payload — JSON-массив записей (тело HTTP-запроса из JS `flush`).
pub fn (l &DatadogLogger) render_payload(rows []DatadogLogRow) string {
	mut parts := []string{cap: rows.len}
	for row in rows {
		parts << l.render_row(row)
	}
	return '[' + parts.join(',') + ']'
}

// flush — опустошить очередь и вернуть записи (JS: `flush()` + HTTP POST).
// TODO(port): HTTP-отправка на `opts.url` с заголовком `DD-API-KEY`.
pub fn (mut l DatadogLogger) flush() []DatadogLogRow {
	rows := l.queue.clone()
	l.queue = []DatadogLogRow{}
	if rows.len > 0 {
		l.last_payload = l.render_payload(rows)
	}
	return rows
}

// flush_json — `flush()` + готовое тело запроса (дополнение порта).
pub fn (mut l DatadogLogger) flush_json() string {
	if l.queue.len == 0 {
		return ''
	}
	l.flush()
	return l.last_payload
}

// stop — остановить логгер (JS: `clearInterval` + `flush`).
pub fn (mut l DatadogLogger) stop() {
	l.timer_active = false
	l.flush()
}

// pending — сколько записей ждёт отправки.
pub fn (l &DatadogLogger) pending() int {
	return l.queue.len
}

// log_with — записать сообщение с явными биндингами.
pub fn (mut l DatadogLogger) log_with(bindings map[string]Dyn, level string, args []Dyn) {
	if !l.is_level_enabled(level, as_string(bindings['mod'])) {
		return
	}
	row := l.make_row(bindings, level, args)
	// Деградация: вместо HTTP запись видна локально.
	l.sink.write(l.render_row(row))
	l.queue << row
	if l.opts.interval == 0 {
		l.flush()
	}
}

// log — записать сообщение уровня `level`.
pub fn (mut l DatadogLogger) log(level string, args []Dyn) {
	l.log_with(l.bindings, level, args)
}

// fatal — уровень fatal.
pub fn (mut l DatadogLogger) fatal(msg string) {
	l.log('fatal', [Dyn(msg)])
}

// error — уровень error.
pub fn (mut l DatadogLogger) error(msg string) {
	l.log('error', [Dyn(msg)])
}

// warn — уровень warn.
pub fn (mut l DatadogLogger) warn(msg string) {
	l.log('warn', [Dyn(msg)])
}

// info — уровень info.
pub fn (mut l DatadogLogger) info(msg string) {
	l.log('info', [Dyn(msg)])
}

// debug — уровень debug.
pub fn (mut l DatadogLogger) debug(msg string) {
	l.log('debug', [Dyn(msg)])
}

// trace — уровень trace.
pub fn (mut l DatadogLogger) trace(msg string) {
	l.log('trace', [Dyn(msg)])
}

// get_log_handler — обработчик записи для биндингов (JS: замыкание с push).
pub fn (mut l DatadogLogger) get_log_handler(bindings map[string]Dyn) ?LogHandler {
	level := l.get_log_level(as_string(bindings['mod'])) or { return none }
	if !l.is_level_enabled(level, as_string(bindings['mod'])) {
		return none
	}
	mut lp := &l
	b := bindings.clone()
	max_idx := logger_level_index(level)
	return LogHandler(fn [lp, b, max_idx] (lvl string, args []Dyn) {
		if logger_level_index(lvl) > max_idx {
			return
		}
		lp.log_with(b, lvl, args)
	})
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &DatadogLoggerOpts) str() string {
	return 'DatadogLoggerOpts'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &DatadogLogRow) str() string {
	return 'DatadogLogRow'
}
