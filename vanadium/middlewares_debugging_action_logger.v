module vanadium

// Порт `references/moleculer/src/middlewares/debugging/action-logger.js` (184 строки).
//
// Middleware логирует вызовы действий: запрос (с параметрами и метаданными),
// ответ или ошибку. Логи идут в логгер (`logLevel`) и, если задан `folder`,
// в JSON-файлы `<folder>/<nodeID>/<timestamp>-call-<action>-<kind><extension>`.
//
// Отличия от JS:
//   * в JS middleware — объект с хуками `created` и `call(next)`. В V хука
//     `call` нет ни в `Middleware`, ни в `MiddlewareHooks`, поэтому фабрика
//     возвращает `ActionLoggerMiddleware`: `created(broker)` + `wrap_call(next)`
//     (интерфейс `ActionCallHook`). `action_logger_hooks()` отдаёт стандартный
//     `MiddlewareHooks` с одним `created` — для брокеров, знающих только
//     контракт `middlewares_hooks.v`;
//   * логгер — не объект с методами `info/debug/...`, а sink
//     `ActionLoggerLogFn(level, message, data)`; `opts.logLevel` передаётся
//     уровнем в sink. Когда появится `LoggerBase`, sink будет адаптером к нему;
//   * `kleur` отсутствует: цвета задаются именами (`yellow`/`cyan`/`red`) и
//     включаются флагом `colors_enabled` (в JS `colors: false` даёт тот же
//     результат — строки без ANSI);
//   * `Date.now()` заменён подменяемыми часами `clock` (по умолчанию
//     `time.now().unix_milli()`), запись файла — хуком `writer`
//     (по умолчанию `os.write_file`) — так тесты детерминированы;
//   * `JSON.stringify(payload, null, 4)` заменён на `json_encode_any` +
//     `safety_object`: компактный JSON с сортированными ключами (в JS —
//     pretty-print с порядком вставки). `undefined` → `'<undefined>'`, как в JS;
//   * `payload instanceof Error` не нужен: `json_encode_any` умеет `IError`;
//   * добавлены необязательные расширения порта (по умолчанию выключены, JS-вид
//     логов не меняют): `log_duration` — дописывает длительность вызова,
//     `log_request_id` — отдельная строка `RequestID: …`;
//   * функция-фильтр `whitelist` (`match(actionName, pattern)`) — та же, что в JS
//     (`**`, `*`, `?`), но пустой список означает «не логировать ничего»,
//     а не «логировать всё»: в JS `defaultsDeep` не отличил бы пустой массив от
//     отсутствующего поля, здесь значение по умолчанию задаёт конструктор.
//
// TODO(port): когда появится `LoggerBase` (`loggers/base.js`), заменить
// `ActionLoggerLogFn` адаптером к `logger[opts.logLevel]` и брать логгер из
// `broker.getLogger('debug')` в `created`, как в JS.

import os
import time

// ActionLoggerLogFn — sink логов middleware: уровень, сообщение, данные.
// Данные необязательны: JS вызывает `logFn(msg)` без второго аргумента.
pub type ActionLoggerLogFn = fn (level string, message string, data ?Dyn)

// ActionLoggerWriteFn — запись файла лога (подменяется в тестах).
pub type ActionLoggerWriteFn = fn (path string, data string)

// ActionCallFn — вызов действия на входе хука `call`
// (JS: `(actionName, params, callingOpts) => Promise`).
pub type ActionCallFn = fn (action_name Dyn, params ?Dyn, opts Dyn) !AnyValue

// ActionCallHook — обёртка вызова действия (JS: `call(next)`).
pub interface ActionCallHook {
	wrap_call(next ActionCallFn) ActionCallFn
}

// ActionLoggerOptions — опции middleware (JS `opts` после `defaultsDeep`).
pub struct ActionLoggerOptions {
pub mut:
	logger         ?ActionLoggerLogFn
	log_level      string = 'info'
	log_params     bool
	log_response   bool
	log_meta       bool
	// Расширения порта (в JS их нет).
	log_duration   bool
	log_request_id bool
	folder         string
	extension      string = '.json'
	colors_enabled bool // по умолчанию ВЫКЛ: `kleur` отключает цвета вне TTY
	request_color  string = 'yellow'
	response_color string = 'cyan'
	error_color    string = 'red'
	whitelist      []string = ['**']
	clock          ?MwClock
	writer         ?ActionLoggerWriteFn
}

// ActionLogger — состояние middleware: настройки, узел, каталог и sink.
@[heap]
pub struct ActionLogger {
pub mut:
	opts          ActionLoggerOptions
	node_id       string
	target_folder string
	log_fn        ?ActionLoggerLogFn
mut:
	clock  ?MwClock
	writer ?ActionLoggerWriteFn
}

// new_action_logger — конструктор состояния (JS: `created(broker)` заполняет
// переменные замыкания; здесь состояние создаётся заранее).
pub fn new_action_logger(opts ActionLoggerOptions) &ActionLogger {
	mut l := &ActionLogger{
		opts: opts
	}
	// JS: `logFn = opts.logLevel ? logger[opts.logLevel] : null`.
	if opts.log_level != '' {
		if f := opts.logger {
			l.log_fn = f
		}
	}
	if c := opts.clock {
		l.clock = c
	}
	if w := opts.writer {
		l.writer = w
	}
	return l
}

// created — хук `created(broker)`: запоминает nodeID и создаёт каталог логов.
pub fn (mut l ActionLogger) created(broker Dyn) {
	l.node_id = action_logger_node_id(broker)
	if l.opts.folder != '' {
		l.target_folder = os.join_path(l.opts.folder, l.node_id)
		os.mkdir_all(l.target_folder) or {}
	}
}

// ActionLoggerMiddleware — middleware-объект: имя, `created` и `call`.
@[heap]
pub struct ActionLoggerMiddleware {
pub mut:
	name   string = 'ActionLogger'
	logger &ActionLogger
}

// created — прокси к `ActionLogger.created`.
pub fn (mut m ActionLoggerMiddleware) created(broker Dyn) {
	m.logger.created(broker)
}

// wrap_call — реализация `ActionCallHook` (JS: `call(next)`).
pub fn (m &ActionLoggerMiddleware) wrap_call(next ActionCallFn) ActionCallFn {
	return m.logger.wrap_call(next)
}

// action_logger_middleware — фабрика middleware
// (JS: `module.exports = function ActionLoggerMiddleware(opts) { … }`).
pub fn action_logger_middleware(opts ActionLoggerOptions) &ActionLoggerMiddleware {
	return &ActionLoggerMiddleware{
		logger: new_action_logger(opts)
	}
}

// action_logger_hooks — стандартные хуки `MiddlewareHooks` (только `created`:
// хука `call` в этом контракте нет).
pub fn action_logger_hooks(opts ActionLoggerOptions) MiddlewareHooks {
	m := action_logger_middleware(opts)
	return MiddlewareHooks{
		name:    'ActionLogger'
		created: m.created
	}
}

// wrap_call — обёртка вызова: whitelist → лог запроса → вызов → лог ответа
// или ошибки (JS: `call(next) { return (actionName, params, callingOpts) => … }`).
pub fn (l &ActionLogger) wrap_call(next ActionCallFn) ActionCallFn {
	return fn [l, next] (action_name Dyn, params ?Dyn, opts Dyn) !AnyValue {
		name := action_logger_name(action_name)
		if !l.is_whitelisted(name) {
			return next(action_name, params, opts)!
		}

		start := l.now_ms()
		l.log_request(name, params, opts)

		res := next(action_name, params, opts) or {
			l.log_error(name, err, l.now_ms() - start)
			return IError(err)
		}
		l.log_response(name, res.value, l.now_ms() - start)
		return res
	}
}

// is_whitelisted — проверка имени действия по шаблонам `whitelist`
// (JS: `!!opts.whitelist.find(pattern => match(actionName, pattern))`).
pub fn (l &ActionLogger) is_whitelisted(action_name string) bool {
	for pattern in l.opts.whitelist {
		if vanadium.match(action_name, pattern) {
			return true
		}
	}
	return false
}

// log_request — лог запроса (JS: ветка `Calling '…'`).
fn (l &ActionLogger) log_request(name string, params ?Dyn, opts Dyn) {
	if l.log_fn != none {
		mut msg := "Calling '${name}'"
		msg += if l.opts.log_params { ' with params:' } else { '.' }
		l.emit(l.colorize(msg, l.opts.request_color), params)

		if l.opts.log_meta {
			if meta := action_logger_meta(opts) {
				l.emit('Meta:', meta)
			}
		}
		if l.opts.log_request_id {
			if rid := action_logger_request_id(opts) {
				l.emit('RequestID: ${rid}', none)
			}
		}
	}

	if l.target_folder == '' {
		return
	}
	if l.opts.log_params {
		l.save_to_file('${l.now_ms()}-call-${name}-request${l.opts.extension}', params)
	}
	if l.opts.log_meta {
		if meta := action_logger_meta(opts) {
			l.save_to_file('${l.now_ms()}-call-${name}-meta${l.opts.extension}', meta)
		}
	}
}

// log_response — лог успешного ответа (JS: ветка `Response for '…' is received`).
fn (l &ActionLogger) log_response(name string, response Dyn, duration i64) {
	if l.log_fn != none {
		mut msg := "Response for '${name}' is received"
		msg += if l.opts.log_response { ':' } else { '.' }
		if l.opts.log_duration {
			msg += ' Duration: ${duration} ms'
		}
		l.emit(l.colorize(msg, l.opts.response_color), if l.opts.log_response {
			response
		} else {
			none
		})
	}

	if l.target_folder != '' && l.opts.log_response {
		l.save_to_file('${l.now_ms()}-call-${name}-response${l.opts.extension}', response)
	}
}

// log_error — лог ошибки (JS: ветка `Error for '…' is received:`).
fn (l &ActionLogger) log_error(name string, err IError, duration i64) {
	if l.log_fn != none {
		mut msg := l.colorize("Error for '${name}' is received:", l.opts.error_color)
		if l.opts.log_duration {
			msg += ' Duration: ${duration} ms'
		}
		l.emit(msg, Dyn(error_to_log_value(err)))
	}

	if l.target_folder != '' && l.opts.log_response {
		l.save_to_file('${l.now_ms()}-call-${name}-error${l.opts.extension}', Dyn(error_to_log_value(err)))
	}
}

// emit — вызов sink'а логов.
fn (l &ActionLogger) emit(message string, data ?Dyn) {
	if f := l.log_fn {
		f(l.opts.log_level, message, data)
	}
}

// save_to_file — запись файла лога (JS: `saveToFile(filename, payload)`).
fn (l &ActionLogger) save_to_file(filename string, payload ?Dyn) {
	if l.target_folder == '' {
		return
	}
	path := os.join_path(l.target_folder, filename)
	data := action_logger_json(payload)
	if w := l.writer {
		w(path, data)
	} else {
		os.write_file(path, data) or {}
	}
}

// now_ms — текущее время: подменённые часы либо системные.
fn (l &ActionLogger) now_ms() i64 {
	if c := l.clock {
		return c()
	}
	return time.now().unix_milli()
}

// colorize — ANSI-цвет по имени (`kleur`-путь вида `bold.yellow` берётся по
// последнему сегменту; неизвестный цвет — без окраски).
fn (l &ActionLogger) colorize(text string, color string) string {
	if !l.opts.colors_enabled {
		return text
	}
	code := ansi_color_code(color)
	if code == '' {
		return text
	}
	return '${code}${text}\x1b[0m'
}

// ansi_color_code — код цвета по имени (общий для debugging-middleware).
fn ansi_color_code(color string) string {
	name := color.all_after_last('.')
	return match name {
		'yellow' { '\x1b[33m' }
		'cyan' { '\x1b[36m' }
		'red' { '\x1b[31m' }
		'green' { '\x1b[32m' }
		'grey', 'gray' { '\x1b[90m' }
		'blue' { '\x1b[34m' }
		'magenta' { '\x1b[35m' }
		'white' { '\x1b[37m' }
		else { '' }
	}
}

// action_logger_json — JSON-представление payload для файла
// (JS: `JSON.stringify(payload, …, 4)`; `undefined` → `'<undefined>'`).
fn action_logger_json(payload ?Dyn) string {
	v := payload or { return '<undefined>' }
	return json_encode_any(safety_object(v))
}

// action_logger_name — имя действия из `Dyn`: строка, описание действия или
// обёртка `{ action: { name } }` (JS: `isObject(actionName) ? actionName.action.name : actionName`).
fn action_logger_name(action_name Dyn) string {
	if action_name is string {
		return action_name as string
	}
	if action_name is map[string]Dyn {
		for key in ['name', 'action'] {
			if key in action_name {
				value := action_name[key] or { Dyn('') }
				if value is string {
					return value as string
				}
				if value is map[string]Dyn {
					if 'name' in value {
						return as_string(value['name'] or { Dyn('') })
					}
				}
			}
		}
	}
	if action_name is ServiceAction {
		return action_name.name
	}
	if action_name is ServiceActionInput {
		return action_name.raw_name
	}
	return ''
}

// action_logger_meta — метаданные вызова из `opts` (JS: `callingOpts.meta`).
fn action_logger_meta(opts Dyn) ?Dyn {
	if opts is map[string]Dyn {
		if 'meta' in opts {
			meta := opts['meta'] or { Dyn(0) }
			if meta is map[string]Dyn {
				return dyn_from_map(meta)
			}
			return none
		}
	}
	if opts is CallingOptions {
		if opts.meta.len > 0 {
			return Dyn(opts.meta)
		}
	}
	return none
}

// dyn_from_map — упаковка карты в `Dyn`. Нужна как отдельная функция: прямой
// `return meta` после смарткаста в V 0.5.2 генерирует битый C
// (`incompatible types ... using type 'map'`).
fn dyn_from_map(v map[string]Dyn) Dyn {
	return Dyn(v)
}

// action_logger_request_id — requestID вызова из `opts` (расширение порта).
fn action_logger_request_id(opts Dyn) ?string {
	if opts is map[string]Dyn {
		for key in ['requestID', 'request_id'] {
			if key in opts {
				id := as_string(opts[key] or { Dyn('') })
				if id != '' {
					return id
				}
			}
		}
	}
	if opts is CallingOptions {
		if rid := opts.request_id {
			return rid
		}
	}
	return none
}

// action_logger_node_id — nodeID брокера из `Dyn` (брокер ещё не портирован).
fn action_logger_node_id(broker Dyn) string {
	if broker is string {
		return broker as string
	}
	if broker is map[string]Dyn {
		for key in ['nodeID', 'node_id'] {
			if key in broker {
				id := as_string(broker[key] or { Dyn('') })
				if id != '' {
					return id
				}
			}
		}
	}
	return ''
}

// error_to_log_value — значение ошибки для лога/файла: `MoleculerError`
// превращается в карту, остальные ошибки — в текст (JS передаёт сам Error).
fn error_to_log_value(err IError) Dyn {
	if err is MoleculerError {
		mut data := map[string]Dyn{}
		for k, v in err.data {
			data[k] = v
		}
		mut out := map[string]Dyn{}
		out['name'] = Dyn(err.name)
		out['message'] = Dyn(err.message)
		out['code'] = Dyn(err.error_code)
		out['type'] = Dyn(err.typ)
		out['data'] = Dyn(data)
		out['retryable'] = Dyn(err.retryable)
		out['nodeID'] = Dyn(err.node_id)
		return out
	}
	return err.msg()
}
