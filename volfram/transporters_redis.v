module volfram

// Порт `src/transporters/redis.js` из MoleculerJS v0.15.2
//
// Redis-транспорт: два клиента (`sub` и `pub`), подписка sub-клиента на темы
// `<prefix>.<cmd>[.<nodeID>]`, публикация через pub-клиент. Встроенного
// балансировщика у Redis нет: `subscribeBalanced*` — заглушки, как в
// оригинале (`hasBuiltInBalancer` не включается).
//
// Отличия от оригинала:
// - Пакета `ioredis` в V нет, поэтому клиент вынесен за шов
//   `TransporterRedisClient` (`connect/subscribe/publish/disconnect/
//   is_ready`). Клиентов создаёт фабрика `client_factory` (JS:
//   `getRedisClient(opts)`); без неё `connect()` возвращает
//   `redis_package_missing()` — аналог
//   `broker.fatal("The 'ioredis' package is missing. ...")`.
// - `EventEmitter` заменён интерфейсом `RedisClientListener`
//   (`on_redis_ready` / `on_redis_error` / `on_redis_close` /
//   `on_redis_message`). События sub- и pub-клиентов различаются, поэтому
//   транспорт подписывает на них два адаптера — `RedisSubListener` и
//   `RedisPubListener` (в JS это разные замыкания на один `this`).
// - `client.on("messageBuffer", (rawTopic, buf) => ...)` → `on_redis_message`.
// - `broker.broadcastLocal("$transporter.error", ...)` заменён записью в
//   `broadcasts` (`RedisBroadcast`): брокер ещё не портирован.
// - Логгер заменён буферами `infos/warnings/debugs/errors`.
// - Promise-цепочки заменены `!`-вызовами; `reject(e)` из обработчика ошибки
//   pub-клиента смоделирован полем `connect_error`.
// - `BrokerOptionsError("No nodes defined for cluster")` возвращается
//   ошибкой `broker_options_error(...)` из `connect()`.
// - Таймеров в оригинале нет, поэтому `poll(now_ms)` не нужен: все события
//   клиентов приходят явными вызовами методов.
//
// TODO(port):
// - Режим `cluster` только проверяется (`cluster.nodes`) и передаётся
//   фабрике в `options.client_opts`; создание `Redis.Cluster` — на стороне
//   клиента.
// - TLS/`sentinels`/`clusterOptions` не разбираются: уходят как есть.
// - `client.flush()` из `unsubscribeFromBalancedCommands` в Redis-транспорте
//   отсутствует (в оригинале его тоже нет).

// RedisBroadcast — запись `broker.broadcastLocal("$transporter.error", payload)`.
pub struct RedisBroadcast {
pub:
	event   string
	message string
	module  string
	typ     string
}

// RedisClientListener — события клиента Redis.
//
// JS: `client.on("ready" | "error" | "close" | "messageBuffer", ...)`.
pub interface RedisClientListener {
	on_redis_ready()
	on_redis_error(message string)
	on_redis_close()
	on_redis_message(raw_topic string, payload []u8)
}

// TransporterRedisClient — шов внешнего пакета `ioredis`.
//
// Методы повторяют то, что транспорт вызывает у клиента:
// `new R.Redis(opts)` + `on("ready")` → `connect`, `client.subscribe(topic)` →
// `subscribe`, `client.publish(topic, data)` → `publish`,
// `client.disconnect()` → `disconnect`.
pub interface TransporterRedisClient {
mut:
	connect(listener RedisClientListener) !
	subscribe(topic string) !
	publish(topic string, payload []u8) !
	disconnect() !
	is_ready() bool
}

// NoopRedisClient — клиент по умолчанию: любой вызов — ошибка пакета.
pub struct NoopRedisClient {}

pub fn (mut c NoopRedisClient) connect(listener RedisClientListener) ! {
	_ = listener
	return IError(redis_package_missing())
}

pub fn (mut c NoopRedisClient) subscribe(topic string) ! {
	_ = topic
	return IError(redis_package_missing())
}

pub fn (mut c NoopRedisClient) publish(topic string, payload []u8) ! {
	_ = topic
	_ = payload
	return IError(redis_package_missing())
}

pub fn (mut c NoopRedisClient) disconnect() ! {}

pub fn (mut c NoopRedisClient) is_ready() bool {
	return false
}

// RedisTransporterOptions — нормализованные опции (JS: `this.opts`).
pub struct RedisTransporterOptions {
pub mut:
	cluster       bool
	cluster_nodes []string
	// client_opts — опции, которые уходят в `new R.Redis(opts)`.
	client_opts map[string]Dyn
}

// redis_package_missing — JS: `broker.fatal("The 'ioredis' package is missing.
// Please install it with 'npm install ioredis --save' command.", err, true)`.
pub fn redis_package_missing() MoleculerError {
	return moleculer_retryable_error("The 'ioredis' package is missing. Please install it with 'npm install ioredis --save' command.",
		502, 'TRANSPORT_ERROR', map[string]Dyn{})
}

// redis_client_unavailable — JS: `reject(new MoleculerError("Redis Client is
// not available"))` в `send`.
pub fn redis_client_unavailable() MoleculerError {
	return moleculer_error('Redis Client is not available', 500, 'TRANSPORT_ERROR', map[string]Dyn{})
}

// redis_client_not_ready — в JS такого нет: обращение к `this.clientSub` до
// соединения дало бы TypeError.
pub fn redis_client_not_ready(method string) MoleculerError {
	return moleculer_retryable_error('Redis client is not ready. Method: ${method}', 502,
		'TRANSPORT_ERROR', map[string]Dyn{
		'method': Dyn(method)
	})
}

// redis_parse_options — нормализация опций (JS: `isObject(opts) && opts.cluster`).
pub fn redis_parse_options(raw Dyn) RedisTransporterOptions {
	mut opts := RedisTransporterOptions{}
	m := as_map(raw)
	opts.client_opts = m.clone()
	if 'cluster' in m {
		c := m['cluster']
		if c is bool {
			opts.cluster = c
		} else {
			// JS: `isObject(opts) && opts.cluster` — режим кластера включён.
			opts.cluster = true
			cm := as_map(c)
			for node in as_string_list(cm['nodes']) {
				opts.cluster_nodes << node
			}
		}
	}
	return opts
}

// RedisSubListener — адаптер событий sub-клиента (JS: замыкания на `this`).
struct RedisSubListener {
	t &TransporterRedis
}

fn (mut l RedisSubListener) on_redis_ready() {
	l.t.on_sub_ready()
}

fn (mut l RedisSubListener) on_redis_error(message string) {
	l.t.on_sub_error(message)
}

fn (mut l RedisSubListener) on_redis_close() {
	l.t.on_sub_close()
}

fn (mut l RedisSubListener) on_redis_message(raw_topic string, payload []u8) {
	l.t.handle_message(raw_topic, payload)
}

// RedisPubListener — адаптер событий pub-клиента.
struct RedisPubListener {
	t &TransporterRedis
}

fn (mut l RedisPubListener) on_redis_ready() {
	l.t.on_pub_ready()
}

fn (mut l RedisPubListener) on_redis_error(message string) {
	l.t.on_pub_error(message)
}

fn (mut l RedisPubListener) on_redis_close() {
	l.t.on_pub_close()
}

fn (mut l RedisPubListener) on_redis_message(raw_topic string, payload []u8) {
	_ = raw_topic
	_ = payload
}

// RedisDriver — реализация абстрактных методов транспорта.
struct RedisDriver {
mut:
	t &TransporterRedis
}

fn (mut d RedisDriver) connect(error_handler ?TransporterErrorHandler) ! {
	// JS: `connect()` не использует errorHandler базового класса.
	_ = error_handler
	if d.t.options.cluster && d.t.options.cluster_nodes.len == 0 {
		// JS: `throw new BrokerOptionsError("No nodes defined for cluster")`.
		return IError(broker_options_error('No nodes defined for cluster', map[string]Dyn{}))
	}
	if factory := d.t.client_factory {
		mut sub := factory(d.t.options.client_opts)
		d.t.pending_sub = sub
		d.t.has_sub = true
		sub.connect(RedisSubListener{
			t: d.t
		})!
		if d.t.connect_error != '' {
			message := d.t.connect_error
			d.t.connect_error = ''
			return IError(redis_connect_error(message))
		}
		if !d.t.has_pub {
			return IError(redis_client_not_ready('connect'))
		}
		return
	}
	return IError(redis_package_missing())
}

fn (mut d RedisDriver) disconnect() ! {
	if d.t.has_sub {
		d.t.client_sub.disconnect()!
	}
	if d.t.has_pub {
		d.t.client_pub.disconnect()!
	}
	d.t.client_sub = NoopRedisClient{}
	d.t.client_pub = NoopRedisClient{}
	d.t.pending_sub = NoopRedisClient{}
	d.t.pending_pub = NoopRedisClient{}
	d.t.has_sub = false
	d.t.has_pub = false
}

fn (mut d RedisDriver) subscribe(cmd string, node_id string) ! {
	if !d.t.has_sub {
		return IError(redis_client_not_ready('subscribe'))
	}
	d.t.client_sub.subscribe(d.t.get_topic_name(cmd, node_id))!
}

// subscribe_balanced_request — JS: «Not implemented», `Promise.resolve()`.
fn (mut d RedisDriver) subscribe_balanced_request(action string) ! {
	_ = action
}

// subscribe_balanced_event — JS: «Not implemented», `Promise.resolve()`.
fn (mut d RedisDriver) subscribe_balanced_event(event string, group string) ! {
	_ = event
	_ = group
}

fn (mut d RedisDriver) send(topic string, data []u8, meta Dyn) ! {
	_ = meta
	// JS: `if (!this.clientPub) return Promise.reject(new MoleculerError(...))`.
	if !d.t.has_pub {
		return IError(redis_client_unavailable())
	}
	d.t.client_pub.publish(topic, data)!
}

fn (mut d RedisDriver) publish(packet Packet) ! {
	d.t.publish(packet)!
}

// redis_connect_error — сбой pub-клиента до установки соединения
// (JS: `if (!this.connected) reject(e)`).
pub fn redis_connect_error(message string) MoleculerError {
	return moleculer_retryable_error('Redis error. ${message}', 502, 'TRANSPORT_ERROR',
		map[string]Dyn{
		'message': Dyn(message)
	})
}

// TransporterRedis — Redis-транспорт (JS: `class RedisTransporter`).
pub struct TransporterRedis {
	TransporterBase
pub mut:
	// options — нормализованные опции (JS: `this.opts`).
	options RedisTransporterOptions
	// client_sub — клиент подписки (JS: `this.clientSub`).
	client_sub TransporterRedisClient
	// client_pub — клиент публикации (JS: `this.clientPub`).
	client_pub TransporterRedisClient
	// pending_sub / pending_pub — клиенты до события `ready`
	// (JS: `this._clientSub` / `this._clientPub`, «For tests»).
	pending_sub TransporterRedisClient
	pending_pub TransporterRedisClient
	// has_sub / has_pub — замена проверок `if (this.clientSub)`.
	has_sub bool
	has_pub bool
	// client_factory — создание клиента (JS: `getRedisClient(opts)`).
	client_factory ?fn (opts map[string]Dyn) TransporterRedisClient
	// connect_error — сбой pub-клиента до соединения (JS: `reject(e)`).
	connect_error string
	// errors — журнал `logger.error` (у базового класса такого буфера нет).
	errors []string
	// broadcasts — история `broadcastLocal("$transporter.error", ...)`.
	broadcasts []RedisBroadcast
}

// new_transporter_redis — конструктор (JS: `new RedisTransporter(opts)`).
//
// Встроенного балансировщика нет (`hasBuiltInBalancer` не включается).
pub fn new_transporter_redis(opts ?Dyn) &TransporterRedis {
	mut raw := Dyn(map[string]Dyn{})
	if o := opts {
		raw = o
	}
	mut t := &TransporterRedis{
		TransporterBase: *new_transporter_base(raw)
		options:         redis_parse_options(raw)
		client_sub:      NoopRedisClient{}
		client_pub:      NoopRedisClient{}
		pending_sub:     NoopRedisClient{}
		pending_pub:     NoopRedisClient{}
	}
	t.TransporterBase.driver = &RedisDriver{
		t: t
	}
	return t
}

// log_error — `logger.error` (буфера ошибок у `TransporterBase` нет).
pub fn (mut t TransporterRedis) log_error(msg string) {
	t.errors << msg
}

// on_sub_ready — JS: `clientSub.on("ready", () => { ... })`.
//
// После готовности sub-клиента создаётся pub-клиент.
pub fn (mut t TransporterRedis) on_sub_ready() {
	t.log_info('Redis-sub client is connected.')
	if factory := t.client_factory {
		mut pub_client := factory(t.options.client_opts)
		t.pending_pub = pub_client
		pub_client.connect(RedisPubListener{
			t: t
		}) or { t.log_error('Redis-pub connect error ${err.msg()}') }
	} else {
		t.log_error('Redis client factory is missing.')
	}
}

// on_pub_ready — JS: `clientPub.on("ready", () => { ... onConnected() })`.
pub fn (mut t TransporterRedis) on_pub_ready() {
	t.client_sub = t.pending_sub
	t.client_pub = t.pending_pub
	t.has_sub = true
	t.has_pub = true
	t.log_info('Redis-pub client is connected.')
	t.on_connected(false) or { t.log_warn('afterConnect failed: ${err.msg()}') }
}

// on_sub_error — JS: `clientSub.on("error", e => ...)`.
pub fn (mut t TransporterRedis) on_sub_error(message string) {
	t.log_error('Redis-sub error ${message}')
	t.log_debug(message)
	t.broadcasts << RedisBroadcast{
		event:   transporter_error_event
		message: message
		module:  'transporter'
		typ:     failed_consumer_error
	}
}

// on_pub_error — JS: `clientPub.on("error", e => ...)`.
pub fn (mut t TransporterRedis) on_pub_error(message string) {
	t.log_error('Redis-pub error ${message}')
	t.log_debug(message)
	t.broadcasts << RedisBroadcast{
		event:   transporter_error_event
		message: message
		module:  'transporter'
		typ:     failed_publisher_error
	}
	if !t.connected {
		t.connect_error = message
	}
}

// on_sub_close — JS: `clientSub.on("close", () => ...)`.
pub fn (mut t TransporterRedis) on_sub_close() {
	t.connected = false
	t.log_warn('Redis-sub client is disconnected.')
}

// on_pub_close — JS: `clientPub.on("close", () => ...)`.
pub fn (mut t TransporterRedis) on_pub_close() {
	t.connected = false
	t.log_warn('Redis-pub client is disconnected.')
}

// handle_message — JS: `clientSub.on("messageBuffer", (rawTopic, buf) => ...)`.
//
// Из темы срезается `<prefix>.`, команда — первая часть остатка.
pub fn (mut t TransporterRedis) handle_message(raw_topic string, payload []u8) {
	start := t.prefix.len + 1
	if raw_topic.len < start {
		t.log_warn('Invalid Redis topic: ${raw_topic}')
		return
	}
	topic := raw_topic[start..]
	if topic == '' {
		t.log_warn('Invalid Redis topic: ${raw_topic}')
		return
	}
	cmd := topic.split('.')[0]
	t.receive(cmd, payload) or { t.log_warn('Redis receive error: ${err.msg()}') }
}

// set_client_factory — задать фабрику клиента (JS: `require("ioredis")`).
pub fn (mut t TransporterRedis) set_client_factory(factory fn (opts map[string]Dyn) TransporterRedisClient) {
	t.client_factory = factory
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &RedisTransporterOptions) str() string {
	return 'RedisTransporterOptions'
}
