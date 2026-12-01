module vanadium

// Порт `references/moleculer/src/middlewares/debugging/transit-logger.js` (103 строки).
//
// Middleware логирует транзитные сообщения: исходящие пакеты (`transitPublish`)
// и входящие (`transitMessageHandler`) — тип пакета, узел-адресат/отправитель,
// действие, при `logPacketData` — полезную нагрузку. Логи идут в sink логгера
// и, если задан `folder`, в JSON-файлы `<folder>/<nodeID>/<ms>-send-…`.
//
// Отличия от JS:
//   * в JS middleware — объект с хуками `created`, `transitPublish(next)` и
//     `transitMessageHandler(next)`. В `middlewares_hooks.v` таких хуков нет,
//     поэтому фабрика возвращает `TransitLoggerMiddleware` с методами
//     `created(broker)` / `wrap_publish(next)` / `wrap_message_handler(next)`
//     (интерфейсы `TransitPublishHook`, `TransitMessageHandlerHook`).
//     `transit_logger_hooks()` отдаёт `MiddlewareHooks` только с `created` —
//     для брокеров, знающих контракт `middlewares_hooks.v`;
//   * логгер — sink `TransitLoggerLogFn(level, message, data)` вместо
//     `logger[logLevel]`; уровень задаётся `log_level` (пусто — не логировать);
//   * `kleur` отсутствует: цвета задаются именами и включаются `colors_enabled`;
//   * `Date.now()` → подменяемые часы `clock` (по умолчанию
//     `time.now().unix_milli()`), запись файла — хук `writer`
//     (по умолчанию `os.write_file`) — тесты детерминированы;
//   * `JSON.stringify(payload, null, 4)` → `json_encode_any` + `safety_object`
//     (компактный JSON с сортированными ключами);
//   * расширения порта (по умолчанию включены/выключены так, что JS-вид логов
//     не меняется): `log_action` — дописывает `(action: '<name>')` в сообщение
//     (по умолчанию `true`), `max_payload_length` — усечение длинной
//     payload в логгере (0 — без усечения), `send_color`/`receive_color`
//     как плоские строки вместо `colors: { send, receive }`.
//
// TODO(port): когда появится `LoggerBase`, заменить `TransitLoggerLogFn`
// адаптером к `broker.getLogger('debug')` и брать логгер в `created`, как в JS.

import os
import time

// TransitLoggerLogFn — sink логов middleware: уровень, сообщение, данные.
pub type TransitLoggerLogFn = fn (level string, message string, data ?Dyn)

// TransitLoggerWriteFn — запись файла лога (подменяется в тестах).
pub type TransitLoggerWriteFn = fn (path string, data string)

// TransitPublishFn — исходящая публикация пакета (JS: `next(packet)`).
pub type TransitPublishFn = fn (packet Packet) !AnyValue

// TransitMessageHandlerFn — обработка входящего пакета (JS: `next(cmd, packet)`).
pub type TransitMessageHandlerFn = fn (cmd string, packet Packet) !AnyValue

// TransitPublishHook — обёртка исходящих пакетов (JS: `transitPublish(next)`).
pub interface TransitPublishHook {
	wrap_publish(next TransitPublishFn) TransitPublishFn
}

// TransitMessageHandlerHook — обёртка входящих пакетов
// (JS: `transitMessageHandler(next)`).
pub interface TransitMessageHandlerHook {
	wrap_message_handler(next TransitMessageHandlerFn) TransitMessageHandlerFn
}

// TransitLoggerOptions — опции middleware (JS `opts` после `defaultsDeep`).
pub struct TransitLoggerOptions {
pub mut:
	logger          ?TransitLoggerLogFn
	log_level       string = 'info'
	log_packet_data bool
	// Расширения порта (в JS их нет).
	log_action         bool     = true
	max_payload_length int      = 512
	folder             string
	extension          string   = '.json'
	colors_enabled     bool // по умолчанию ВЫКЛ: `kleur` отключает цвета вне TTY
	send_color         string   = 'grey'
	receive_color      string   = 'grey'
	packet_filter      []string = ['HEARTBEAT']
	clock              ?MwClock
	writer             ?TransitLoggerWriteFn
}

// TransitLogger — состояние middleware: sink, узел, каталог, часы.
@[heap]
pub struct TransitLogger {
mut:
	opts          TransitLoggerOptions
	logger        ?TransitLoggerLogFn
	node_id       string
	target_folder string
	clock         ?MwClock
	writer        ?TransitLoggerWriteFn
}

// new_transit_logger — конструктор (JS: middleware-функция с замыканием).
pub fn new_transit_logger(opts TransitLoggerOptions) &TransitLogger {
	mut l := &TransitLogger{
		opts:   opts
		logger: opts.logger
		clock:  opts.clock
		writer: opts.writer
	}
	return l
}

// created — JS `created(broker)`: запоминает nodeID и готовит каталог
// `<folder>/<nodeID>`.
pub fn (mut l TransitLogger) created(broker Dyn) {
	l.node_id = action_logger_node_id(broker)
	if l.opts.folder != '' {
		l.target_folder = os.join_path(l.opts.folder, l.node_id)
		os.mkdir_all(l.target_folder) or {}
	}
}

// is_filtered — тип пакета исключён `packetFilter`.
pub fn (l &TransitLogger) is_filtered(typ string) bool {
	return typ in l.opts.packet_filter
}

// wrap_publish — JS `transitPublish(next)`.
pub fn (mut l TransitLogger) wrap_publish(next TransitPublishFn) TransitPublishFn {
	return fn [l, next] (packet Packet) !AnyValue {
		if l.is_filtered(packet.typ) {
			return next(packet)
		}
		l.log_send(packet)
		return next(packet)
	}
}

// wrap_message_handler — JS `transitMessageHandler(next)`.
pub fn (mut l TransitLogger) wrap_message_handler(next TransitMessageHandlerFn) TransitMessageHandlerFn {
	return fn [l, next] (cmd string, packet Packet) !AnyValue {
		if l.is_filtered(cmd) {
			return next(cmd, packet)
		}
		l.log_receive(cmd, packet)
		return next(cmd, packet)
	}
}

// log_send — запись исходящего пакета.
fn (l &TransitLogger) log_send(packet Packet) {
	target := if packet.target == '' { '<all nodes>' } else { packet.target }
	mut message := "=> Send ${packet.typ} packet to '${target}'"
	if l.opts.log_action {
		if action := transit_logger_action(packet.payload) {
			if action != '' {
				message += " (action: '${action}')"
			}
		}
	}
	l.emit(l.colorize(message, l.opts.send_color), l.opts.log_packet_data, packet.payload)
	if l.target_folder != '' {
		name := '${l.now_ms()}-send-${packet.typ}-to-${transit_logger_slug(target)}${l.opts.extension}'
		l.save_to_file(name, packet.payload)
	}
}

// log_receive — запись входящего пакета.
fn (l &TransitLogger) log_receive(cmd string, packet Packet) {
	sender := transit_logger_sender(packet.payload)
	mut message := "<= Receive ${cmd} packet from '${sender}'"
	if l.opts.log_action {
		if action := transit_logger_action(packet.payload) {
			if action != '' {
				message += " (action: '${action}')"
			}
		}
	}
	l.emit(l.colorize(message, l.opts.receive_color), l.opts.log_packet_data, packet.payload)
	if l.target_folder != '' {
		name := '${l.now_ms()}-receive-${cmd}-from-${transit_logger_slug(sender)}${l.opts.extension}'
		l.save_to_file(name, packet.payload)
	}
}

// emit — вызов sink'а; уровень берётся из `log_level` (пусто — молчать).
fn (l &TransitLogger) emit(message string, with_data bool, payload Dyn) {
	if l.opts.log_level == '' {
		return
	}
	if logger := l.logger {
		if with_data {
			logger(l.opts.log_level, message, l.payload_for_log(payload))
		} else {
			logger(l.opts.log_level, message, none)
		}
	}
}

// save_to_file — запись payload в JSON-файл каталога узла.
fn (l &TransitLogger) save_to_file(filename string, payload Dyn) {
	path := os.join_path(l.target_folder, filename)
	data := transit_logger_json(payload)
	if w := l.writer {
		w(path, data)
	} else {
		os.write_file(path, data) or {}
	}
}

// now_ms — текущее время: подменённые часы либо системные.
fn (l &TransitLogger) now_ms() i64 {
	if c := l.clock {
		return c()
	}
	return time.now().unix_milli()
}

// colorize — ANSI-цвет по имени (`kleur`-путь вида `bold.yellow` берётся по
// последнему сегменту; неизвестный цвет — без окраски).
fn (l &TransitLogger) colorize(text string, color string) string {
	if !l.opts.colors_enabled {
		return text
	}
	code := ansi_color_code(color)
	if code == '' {
		return text
	}
	return '${code}${text}\x1b[0m'
}

// payload_for_log — payload для sink'а с усечением до `max_payload_length`
// (0 — без усечения). Усекается строковое JSON-представление.
fn (l &TransitLogger) payload_for_log(payload Dyn) Dyn {
	limit := l.opts.max_payload_length
	if limit <= 0 {
		return payload
	}
	text := json_encode_any(safety_object(payload))
	if text.len <= limit {
		return payload
	}
	return Dyn('${text[..limit]}…(truncated, ${text.len} bytes)')
}

// transit_logger_json — JSON-представление payload для файла.
fn transit_logger_json(payload Dyn) string {
	return json_encode_any(safety_object(payload))
}

// transit_logger_sender — `payload.sender` (JS: `payload.sender`).
fn transit_logger_sender(payload Dyn) string {
	if payload is map[string]Dyn {
		return as_string(payload['sender'] or { Dyn('') })
	}
	return ''
}

// transit_logger_action — имя действия из payload (`payload.action`), если есть.
fn transit_logger_action(payload Dyn) ?string {
	if payload is map[string]Dyn {
		if 'action' in payload {
			action := payload['action'] or { Dyn('') }
			if action is string {
				return action as string
			}
			if action is map[string]Dyn {
				name := as_string(action['name'] or { Dyn('') })
				if name != '' {
					return name
				}
			}
		}
	}
	return none
}

// transit_logger_slug — часть имени файла: `<all nodes>` → `all`.
fn transit_logger_slug(value string) string {
	if value == '<all nodes>' {
		return 'all'
	}
	return value
}

// TransitLoggerMiddleware — объект middleware (JS: возвращаемый объект хуков).
@[heap]
pub struct TransitLoggerMiddleware {
mut:
	inner &TransitLogger = unsafe { nil }
}

// transit_logger_middleware — фабрика (JS: `TransitLoggerMiddleware(opts)`).
pub fn transit_logger_middleware(opts TransitLoggerOptions) &TransitLoggerMiddleware {
	return &TransitLoggerMiddleware{
		inner: new_transit_logger(opts)
	}
}

// created — проброс в `TransitLogger.created`.
pub fn (mut m TransitLoggerMiddleware) created(broker Dyn) {
	m.inner.created(broker)
}

// wrap_publish — проброс в `TransitLogger.wrap_publish`.
pub fn (mut m TransitLoggerMiddleware) wrap_publish(next TransitPublishFn) TransitPublishFn {
	return m.inner.wrap_publish(next)
}

// wrap_message_handler — проброс в `TransitLogger.wrap_message_handler`.
pub fn (mut m TransitLoggerMiddleware) wrap_message_handler(next TransitMessageHandlerFn) TransitMessageHandlerFn {
	return m.inner.wrap_message_handler(next)
}

// transit_logger_hooks — стандартный `MiddlewareHooks` (только `created`).
pub fn transit_logger_hooks(opts TransitLoggerOptions) MiddlewareHooks {
	l := new_transit_logger(opts)
	return MiddlewareHooks{
		name:    'TransitLogger'
		created: fn [l] (broker Dyn) {
			l.created(broker)
		}
	}
}
