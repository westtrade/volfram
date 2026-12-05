module volfram

// Порт `src/transporters/nats.js` из MoleculerJS v0.15.2
//
// NATS-транспорт: один клиент `nats`, подписки на широковещательные темы
// `<prefix>.<cmd>[.<nodeID>]`, встроенный балансировщик через queue-группы
// (`queue = action` для запросов, `queue = group` для событий).
//
// Отличия от оригинала:
// - Пакета `nats` в V нет, поэтому клиент вынесен за шов
//   `TransporterNatsClient` (`connect/subscribe/unsubscribe/publish/flush/
//   close/is_connected`). Клиент создаёт фабрика `client_factory`; без неё
//   `connect()` возвращает `nats_package_missing()` — аналог
//   `broker.fatal("The 'nats' package is missing! ...")`.
// - `EventEmitter` заменён интерфейсом `NatsClientListener`
//   (`on_nats_connect` / `on_nats_error` / `on_nats_status` / `on_nats_close`).
//   `client.closed().then(...)` → `on_nats_close`.
// - Асинхронный итератор `client.status()` → `on_nats_status`: сообщения
//   копятся в `pending_status`, а `poll(now_ms)` переносит их в `debugs`
//   (JS: `this.logger.debug(`NATS client ${s.type}: ${s.data}`)`).
// - Подписка возвращает числовой id (`subscribe(...) !int`), а
//   `unsubscribeFromBalancedCommands` отписывается по этим id
//   (JS: `this.subscriptions.forEach(sub => sub.unsubscribe())`).
// - `broker.broadcastLocal("$transporter.error", ...)` заменён записью в
//   `broadcasts` (`NatsBroadcast`): брокер ещё не портирован.
// - Логгер заменён буферами `infos/warnings/debugs/errors`, как в
//   `transporters_base.v`; `logger.error` пишет в `errors`.
// - Promise-цепочки заменены `!`-вызовами; `reject(err)` из обработчика
//   ошибки смоделирован полем `connect_error`: `connect()` возвращает эту
//   ошибку, если клиент сообщил о сбое синхронно.
// - `new URL(...)` разбирается вручную (`nats_parse_url`): нужны только
//   `servers`, `user`, `pass` — ровно то, что оригинал кладёт в `this.opts`.
// - `send` без клиента молча возвращает управление (JS: `if (!this.client)
//   return this.broker.Promise.resolve()`).
// - `receive` вызывается обработчиком подписки напрямую (в JS — из
//   `callback(err, msg)`); тема уже известна клиенту, поэтому `cmd`
//   вычисляется из неё, как `topic.split(".")[0]` после среза префикса.
//
// TODO(port):
// - TLS/credentials (`token`, `nkey`, `tls`) не разбираются и не проверяются:
//   уходят клиенту как есть в `options.client_opts`.
// - `preserveBuffers` и `maxReconnectAttempts` только нормализуются в
//   опциях; реальное переподключение — на стороне клиента.
// - `client.flush()` синхронный; в JS это Promise.
// - `Nats.connect` в оригинале принимает и строку, и объект; здесь шов
//   всегда получает карту опций.

// nats_status — сообщение из `client.status()` (JS: async iterator).
pub struct NatsStatus {
pub:
	typ  string
	data string
}

// NatsClientListener — события клиента NATS.
//
// JS: `client.closed()`, `client.status()`, `client.on("error")`.
pub interface NatsClientListener {
	on_nats_connect()
	on_nats_error(message string)
	on_nats_status(typ string, data string)
	on_nats_close()
}

// NatsMessageHandler — получатель сообщения подписки
// (JS: `subscribe(t, { callback: (err, msg) => ... })`).
pub interface NatsMessageHandler {
	handle_nats_message(subject string, payload []u8)
}

// TransporterNatsClient — шов внешнего пакета `nats`.
//
// Методы повторяют то, что транспорт вызывает у клиента:
// `Nats.connect(opts)` → `connect`, `client.subscribe(subject, {queue})` →
// `subscribe`, `sub.unsubscribe()` → `unsubscribe`, `client.publish` →
// `publish`, `client.flush` → `flush`, `client.close` → `close`.
pub interface TransporterNatsClient {
mut:
	connect(opts map[string]Dyn, listener NatsClientListener) !
	subscribe(subject string, queue string, handler NatsMessageHandler) !int
	unsubscribe(sub_id int) !
	publish(subject string, payload []u8) !
	flush() !
	close() !
	is_connected() bool
}

// NoopNatsClient — клиент по умолчанию: любой вызов — ошибка пакета.
pub struct NoopNatsClient {}

pub fn (mut c NoopNatsClient) connect(opts map[string]Dyn, listener NatsClientListener) ! {
	_ = opts
	_ = listener
	return IError(nats_package_missing())
}

pub fn (mut c NoopNatsClient) subscribe(subject string, queue string, handler NatsMessageHandler) !int {
	_ = subject
	_ = queue
	_ = handler
	return IError(nats_package_missing())
}

pub fn (mut c NoopNatsClient) unsubscribe(sub_id int) ! {
	_ = sub_id
}

pub fn (mut c NoopNatsClient) publish(subject string, payload []u8) ! {
	_ = subject
	_ = payload
	return IError(nats_package_missing())
}

pub fn (mut c NoopNatsClient) flush() ! {}

pub fn (mut c NoopNatsClient) close() ! {}

pub fn (mut c NoopNatsClient) is_connected() bool {
	return false
}

// NatsBroadcast — запись `broker.broadcastLocal("$transporter.error", payload)`.
pub struct NatsBroadcast {
pub:
	event   string
	message string
	module  string
	typ     string
}

// NatsTransporterOptions — нормализованные опции (JS: `this.opts` после
// разбора `url` и значений по умолчанию).
pub struct NatsTransporterOptions {
pub mut:
	url                    string
	preserve_buffers       bool = true
	max_reconnect_attempts int  = -1
	// servers — хосты из `url` (JS: `opts.servers`).
	servers []string
	user    string
	pass    string
	// client_opts — опции, которые уходят в `Nats.connect` (в JS — `this.opts`).
	client_opts map[string]Dyn
}

// nats_package_missing — JS: `broker.fatal("The 'nats' package is missing!
// Please install it with 'npm install nats --save' command.", err, true)`.
pub fn nats_package_missing() MoleculerError {
	return moleculer_retryable_error("The 'nats' package is missing! Please install it with 'npm install nats --save' command.",
		502, 'TRANSPORT_ERROR', map[string]Dyn{})
}

// nats_client_not_connected — в JS такого нет: если клиент не сообщил о
// соединении, Promise `Nats.connect` просто остался бы висеть.
pub fn nats_client_not_connected(method string) MoleculerError {
	return moleculer_retryable_error('NATS client is not connected. Method: ${method}', 502,
		'TRANSPORT_ERROR', map[string]Dyn{
		'method': Dyn(method)
	})
}

// nats_client_error — сбой клиента, из-за которого `connect` не состоялся
// (JS: `reject(err)` в `catch`).
pub fn nats_client_error(message string) MoleculerError {
	return moleculer_retryable_error('NATS error. ${message}', 502, 'TRANSPORT_ERROR',
		map[string]Dyn{
		'message': Dyn(message)
	})
}

// nats_parse_url — разбор `nats://user:pass@host:4222,host2:4222`
// (JS: `opts.url.split(",").reduce(...)` + `new URL(...)`).
pub fn nats_parse_url(url string) ([]string, string, string) {
	mut servers := []string{}
	mut user := ''
	mut pass := ''
	for part in url.split(',') {
		s := part.trim_space()
		if s == '' {
			continue
		}
		mut rest := s
		if idx := rest.index('://') {
			rest = rest[idx + 3..]
		}
		mut host := rest
		if at := rest.last_index('@') {
			info := rest[..at]
			host = rest[at + 1..]
			if colon := info.index(':') {
				if user == '' {
					user = info[..colon]
				}
				if pass == '' {
					pass = info[colon + 1..]
				}
			} else if user == '' {
				user = info
			}
		}
		if host != '' {
			servers << host
		}
	}
	return servers, user, pass
}

// nats_parse_options — нормализация опций (JS: конструктор + `connect`).
pub fn nats_parse_options(raw Dyn) NatsTransporterOptions {
	mut opts := NatsTransporterOptions{}
	mut m := map[string]Dyn{}
	if raw is string {
		// JS: `if (typeof opts == "string") opts = { url: opts };`
		opts.url = raw
		m['url'] = Dyn(raw)
	} else {
		m = as_map(raw)
		opts.url = as_string(m['url'])
	}
	// JS: `if (this.opts.preserveBuffers !== false) this.opts.preserveBuffers = true;`
	if 'preserveBuffers' in m {
		opts.preserve_buffers = as_bool(m['preserveBuffers'])
	}
	// JS: `if (this.opts.maxReconnectAttempts == null) ... = -1;`
	if 'maxReconnectAttempts' in m {
		opts.max_reconnect_attempts = as_int(m['maxReconnectAttempts'])
	}
	if opts.url != '' {
		servers, user, pass := nats_parse_url(opts.url)
		opts.servers = servers
		opts.user = user
		opts.pass = pass
	}
	mut client_opts := m.clone()
	if opts.servers.len > 0 {
		mut arr := []Dyn{}
		for s in opts.servers {
			arr << Dyn(s)
		}
		client_opts['servers'] = Dyn(arr)
	}
	if opts.user != '' {
		client_opts['user'] = Dyn(opts.user)
	}
	if opts.pass != '' {
		client_opts['pass'] = Dyn(opts.pass)
	}
	client_opts['preserveBuffers'] = Dyn(opts.preserve_buffers)
	client_opts['maxReconnectAttempts'] = Dyn(opts.max_reconnect_attempts)
	opts.client_opts = client_opts
	return opts
}

// nats_balanced_event_topic — тема балансируемого события.
//
// JS: `` `${this.prefix}.${PACKET_EVENT}B.${group}.${event}`.replace(/\*\*.*$/g, ">") ``
pub fn nats_balanced_event_topic(prefix string, group string, event string) string {
	topic := '${prefix}.${packet_type_event}B.${group}.${event}'
	idx := topic.index('**') or { return topic }
	return topic[..idx] + '>'
}

// NatsDriver — реализация абстрактных методов транспорта.
struct NatsDriver {
mut:
	t &TransporterNATS
}

fn (mut d NatsDriver) connect(error_handler ?TransporterErrorHandler) ! {
	// JS: `connect()` не использует errorHandler базового класса.
	_ = error_handler
	if factory := d.t.client_factory {
		mut client := factory()
		d.t.pending_client = client
		client.connect(d.t.options.client_opts, d.t)!
		if d.t.connect_error != '' {
			message := d.t.connect_error
			d.t.connect_error = ''
			return IError(nats_client_error(message))
		}
		if !d.t.has_client {
			return IError(nats_client_not_connected('connect'))
		}
		return
	}
	return IError(nats_package_missing())
}

fn (mut d NatsDriver) disconnect() ! {
	if !d.t.has_client {
		return
	}
	// JS: `client.flush().then(() => client.close())`.
	d.t.client.flush()!
	d.t.client.close()!
	d.t.client = NoopNatsClient{}
	d.t.pending_client = NoopNatsClient{}
	d.t.has_client = false
}

fn (mut d NatsDriver) subscribe(cmd string, node_id string) ! {
	if !d.t.has_client {
		return IError(nats_client_not_connected('subscribe'))
	}
	topic := d.t.get_topic_name(cmd, node_id)
	d.t.client.subscribe(topic, '', d.t)!
}

fn (mut d NatsDriver) subscribe_balanced_request(action string) ! {
	if !d.t.has_client {
		return IError(nats_client_not_connected('subscribeBalancedRequest'))
	}
	// JS: `const queue = action;`
	topic := '${d.t.prefix}.${packet_type_request}B.${action}'
	id := d.t.client.subscribe(topic, action, d.t)!
	d.t.subscriptions << id
}

fn (mut d NatsDriver) subscribe_balanced_event(event string, group string) ! {
	if !d.t.has_client {
		return IError(nats_client_not_connected('subscribeBalancedEvent'))
	}
	topic := nats_balanced_event_topic(d.t.prefix, group, event)
	id := d.t.client.subscribe(topic, group, d.t)!
	d.t.subscriptions << id
}

fn (mut d NatsDriver) send(topic string, data []u8, meta Dyn) ! {
	_ = meta
	// JS: `if (!this.client) return this.broker.Promise.resolve();`
	if !d.t.has_client {
		return
	}
	d.t.client.publish(topic, data)!
}

fn (mut d NatsDriver) publish(packet Packet) ! {
	d.t.publish(packet)!
}

// TransporterNATS — NATS-транспорт (JS: `class NatsTransporter`).
pub struct TransporterNATS {
	TransporterBase
pub mut:
	// options — нормализованные опции (JS: `this.opts`).
	options NatsTransporterOptions
	// client — текущий клиент (JS: `this.client`).
	client TransporterNatsClient
	// pending_client — клиент до события соединения.
	pending_client TransporterNatsClient
	// has_client — замена проверки `if (this.client)`.
	has_client bool
	// subscriptions — id подписок балансировщика (JS: массив `sub`-объектов).
	subscriptions []int
	// client_factory — создание клиента (JS: `require("nats")` + `Nats.connect`).
	client_factory ?fn () TransporterNatsClient
	// connect_error — сбой клиента до установки соединения (JS: `reject(err)`).
	connect_error string
	// errors — журнал `logger.error` (у базового класса такого буфера нет).
	errors []string
	// broadcasts — история `broadcastLocal("$transporter.error", ...)`.
	broadcasts []NatsBroadcast
	// pending_status — ещё не разобранные сообщения `client.status()`.
	pending_status []NatsStatus
}

// new_transporter_nats — конструктор (JS: `new NatsTransporter(opts)`).
//
// `hasBuiltInBalancer = true` — балансировка через queue-группы.
pub fn new_transporter_nats(opts ?Dyn) &TransporterNATS {
	mut raw := Dyn(map[string]Dyn{})
	if o := opts {
		raw = o
	}
	mut t := &TransporterNATS{
		TransporterBase: *new_transporter_base(raw)
		options:         nats_parse_options(raw)
		client:          NoopNatsClient{}
		pending_client:  NoopNatsClient{}
	}
	t.has_built_in_balancer = true
	t.TransporterBase.driver = &NatsDriver{
		t: t
	}
	return t
}

// log_error — `logger.error` (буфера ошибок у `TransporterBase` нет).
pub fn (mut t TransporterNATS) log_error(msg string) {
	t.errors << msg
}

// on_nats_connect — JS: `Nats.connect(this.opts).then(client => { this.client = client; ... })`.
pub fn (mut t TransporterNATS) on_nats_connect() {
	t.client = t.pending_client
	t.has_client = true
	t.log_info('NATS client is connected.')
	t.on_connected(false) or { t.log_warn('afterConnect failed: ${err.msg()}') }
}

// on_nats_error — JS: `catch(err => { logger.error(...); broadcastLocal(...); throw err; })`.
pub fn (mut t TransporterNATS) on_nats_error(message string) {
	t.log_error('NATS error. ${message}')
	t.log_debug(message)
	t.broadcasts << NatsBroadcast{
		event:   transporter_error_event
		message: message
		module:  'transporter'
		typ:     client_error
	}
	if !t.pending_client.is_connected() {
		t.connect_error = message
	}
}

// on_nats_status — JS: `for await (const s of this.client.status())`.
pub fn (mut t TransporterNATS) on_nats_status(typ string, data string) {
	t.pending_status << NatsStatus{
		typ:  typ
		data: data
	}
}

// on_nats_close — JS: `client.closed().then(() => { this.connected = false; ... })`.
pub fn (mut t TransporterNATS) on_nats_close() {
	t.connected = false
	t.log_info('NATS connection closed.')
}

// poll — разобрать накопленные сообщения `client.status()` (JS: async iterator).
//
// Возвращает число обработанных сообщений; `now_ms` не используется и нужен
// для единообразия с другими транспортами.
pub fn (mut t TransporterNATS) poll(now_ms i64) int {
	_ = now_ms
	count := t.pending_status.len
	for s in t.pending_status {
		t.log_debug('NATS client ${s.typ}: ${s.data}')
	}
	t.pending_status.clear()
	return count
}

// handle_nats_message — JS: `callback: (err, msg) => this.receive(cmd, Buffer.from(msg.data))`.
//
// `cmd` — первая часть темы после префикса, как `topic.split(".")[0]`.
pub fn (mut t TransporterNATS) handle_nats_message(subject string, payload []u8) {
	topic := nats_strip_prefix(subject, t.prefix)
	if topic == '' {
		t.log_warn('Invalid NATS subject: ${subject}')
		return
	}
	cmd := topic.split('.')[0]
	t.receive(cmd, payload) or { t.log_warn('NATS receive error: ${err.msg()}') }
}

// nats_strip_prefix — срезать `<prefix>.` из темы.
fn nats_strip_prefix(subject string, prefix string) string {
	if prefix == '' {
		return subject
	}
	head := '${prefix}.'
	if subject.starts_with(head) {
		return subject[head.len..]
	}
	return ''
}

// unsubscribe_from_balanced_commands — отписаться от всех балансируемых тем
// (JS: `this.subscriptions.forEach(sub => sub.unsubscribe()); ... flush()`).
pub fn (mut t TransporterNATS) unsubscribe_from_balanced_commands() ! {
	for id in t.subscriptions {
		t.client.unsubscribe(id) or { t.log_warn('NATS unsubscribe failed: ${err.msg()}') }
	}
	t.subscriptions.clear()
	if t.has_client {
		t.client.flush()!
	}
}

// set_client_factory — задать фабрику клиента (JS: `require("nats")`).
pub fn (mut t TransporterNATS) set_client_factory(factory fn () TransporterNatsClient) {
	t.client_factory = factory
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &NatsTransporterOptions) str() string {
	return 'NatsTransporterOptions'
}
