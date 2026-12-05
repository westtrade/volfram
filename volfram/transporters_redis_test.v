module volfram

// Тесты порта `references/moleculer/src/transporters/redis.js`
// (volfram/transporters_redis.v).
//
// Пакета `ioredis` в V нет, поэтому клиенты подменены `FakeRedisClient`: он
// реализует шов `TransporterRedisClient` и доставляет сообщения через общую
// шину `FakeRedisServer` в памяти процесса (pub/sub по каналам, как в Redis).
// Поэтому тесты проверяют реальную доставку, а не запись вызовов.
//
// Запуск (v test сломан):
//   cd .tmp/agents/p1 &&
//   ( ulimit -v 6291456; timeout 300 v -skip-unused -o build/redis verify/volfram/transporters_redis_test.v ) &&
//   ./build/redis

// RedisTestTransit — транзит с фиксированным id узла (даёт префикс MOL).
struct RedisTestTransit {
	node string
}

fn (t RedisTestTransit) ref_broker() Dyn {
	return Dyn('broker')
}

fn (t RedisTestTransit) ref_node_id() string {
	return t.node
}

// FakeRedisServer — Redis pub/sub в памяти.
@[heap]
struct FakeRedisServer {
mut:
	channels        map[string][]RedisClientListener
	published       []string
	attempts        int
	fail_on_attempt int
	fail_message    string
}

fn new_fake_redis_server() &FakeRedisServer {
	return &FakeRedisServer{
		channels: map[string][]RedisClientListener{}
	}
}

// subscribe — подписать слушателя на канал (JS: `client.subscribe(channel)`).
fn (mut s FakeRedisServer) subscribe(channel string, listener RedisClientListener) {
	mut list := []RedisClientListener{}
	if cur := s.channels[channel] {
		list = cur.clone()
	}
	list << listener
	s.channels[channel] = list
}

// publish — доставить всем подписчикам канала, вернуть их число.
fn (mut s FakeRedisServer) publish(channel string, payload []u8) int {
	s.published << channel
	if cur := s.channels[channel] {
		mut list := cur.clone()
		for mut listener in list {
			listener.on_redis_message(channel, payload)
		}
		return list.len
	}
	return 0
}

// next_attempt_error — ошибка для N-й попытки соединения (для тестов сбоев).
fn (mut s FakeRedisServer) next_attempt_error() string {
	s.attempts++
	if s.fail_on_attempt == s.attempts {
		return s.fail_message
	}
	return ''
}

// FakeRedisClient — клиент `ioredis` в памяти (реализация шва).
@[heap]
struct FakeRedisClient {
mut:
	server   &FakeRedisServer = unsafe { nil }
	listener RedisClientListener
	ready    bool
	closed   bool
	subs     []string
}

fn new_fake_redis_client(server &FakeRedisServer) &FakeRedisClient {
	return &FakeRedisClient{
		server: server
	}
}

fn (mut c FakeRedisClient) connect(listener RedisClientListener) ! {
	c.listener = listener
	// JS: `client.on("error", ...)` до `ready` — соединения не будет.
	message := c.server.next_attempt_error()
	if message != '' {
		c.listener.on_redis_error(message)
		return
	}
	c.ready = true
	c.listener.on_redis_ready()
}

fn (mut c FakeRedisClient) subscribe(topic string) ! {
	if !c.ready {
		return error('fake redis client is not ready')
	}
	c.subs << topic
	c.server.subscribe(topic, c.listener)
}

fn (mut c FakeRedisClient) publish(topic string, payload []u8) ! {
	if !c.ready {
		return error('fake redis client is not ready')
	}
	c.server.publish(topic, payload)
}

fn (mut c FakeRedisClient) disconnect() ! {
	c.closed = true
	c.ready = false
	c.listener.on_redis_close()
}

fn (mut c FakeRedisClient) is_ready() bool {
	return c.ready
}

// RedisTestHandler — обработчик входящих пакетов (JS: `messageHandler`).
struct RedisTestHandler {
mut:
	calls []string
}

fn (mut h RedisTestHandler) handle(cmd string, packet Packet) ! {
	h.calls << '${cmd}:${as_string(packet.payload_map()['raw'])}'
}

// redis_wire_hooks — сериализатор по умолчанию (JS: `broker.serializer`).
fn redis_wire_hooks(mut t TransporterRedis) {
	t.hooks.serialize = fn (payload map[string]Dyn, typ string) ![]u8 {
		_ = typ
		return json_encode_any(Dyn(payload)).bytes()
	}
	t.hooks.deserialize = fn (buf []u8, typ string) !map[string]Dyn {
		_ = typ
		raw := json_decode_any(buf.bytestr())!
		return as_map(raw)
	}
}

// redis_test_transporter — транспорт с транзитом и фабрикой fake-клиентов.
fn redis_test_transporter(server &FakeRedisServer, node string) &TransporterRedis {
	mut t := new_transporter_redis(none)
	t.init(Dyn(RedisTestTransit{
		node: node
	}))
	inner := server
	t.set_client_factory(fn [inner] (opts map[string]Dyn) TransporterRedisClient {
		_ = opts
		return new_fake_redis_client(inner)
	})
	redis_wire_hooks(mut t)
	return t
}

// case: unit/transporters/redis.spec.js#01-check-constructor
fn test_redis_defaults() {
	t := new_transporter_redis(none)
	assert !t.options.cluster
	assert t.options.cluster_nodes.len == 0
	assert !t.has_sub
	assert !t.has_pub
	assert !t.connected
	assert !t.has_built_in_balancer
	assert t.prefix == ''
	assert t.errors.len == 0
	assert t.broadcasts.len == 0
}

fn test_redis_connect_without_package() {
	mut t := new_transporter_redis(none)
	t.init(Dyn(RedisTestTransit{
		node: 'node-1'
	}))
	mut failed := false
	t.connect(none) or {
		failed = true
		assert err is MoleculerError
		if err is MoleculerError {
			assert err.retryable
			assert err.message.contains("'ioredis' package is missing")
		}
	}
	assert failed
	assert !t.has_sub
}

// case: unit/transporters/redis.spec.js#06-check-connect
// case: unit/transporters/redis.spec.js#08-check-onconnected-after-connect
fn test_redis_connect_creates_sub_and_pub_clients() {
	server := new_fake_redis_server()
	mut t := redis_test_transporter(server, 'node-1')
	t.connect(none)!
	// JS: сначала 'ready' sub-клиента, затем 'ready' pub-клиента.
	assert t.has_sub
	assert t.has_pub
	assert t.connected
	assert t.infos.contains('Redis-sub client is connected.')
	assert t.infos.contains('Redis-pub client is connected.')
}

fn test_redis_subscribe_uses_topic_name() {
	server := new_fake_redis_server()
	mut t := redis_test_transporter(server, 'node-1')
	t.connect(none)!
	t.subscribe('EVENT', 'node-1')!
	t.subscribe('INFO', 'node-1')!
	assert server.channels['MOL.EVENT.node-1'].len == 1
	assert server.channels['MOL.INFO.node-1'].len == 1
}

fn test_redis_publish_delivers_between_transports() {
	server := new_fake_redis_server()
	mut receiver := redis_test_transporter(server, 'node-1')
	mut handler := &RedisTestHandler{}
	receiver.set_message_handler(handler)
	receiver.connect(none)!
	receiver.subscribe('EVENT', 'node-1')!

	mut sender := redis_test_transporter(server, 'node-2')
	sender.connect(none)!
	sender.publish(new_packet(packet_type_event, 'node-1', Dyn(map[string]Dyn{
		'raw': Dyn('hello')
	})))!

	// Канал `MOL.EVENT.node-1`, `cmd` восстановлен из темы.
	assert handler.calls.len == 1
	assert handler.calls[0] == 'EVENT:hello'
	assert server.published.contains('MOL.EVENT.node-1')
}

fn test_redis_handle_message_strips_prefix() {
	server := new_fake_redis_server()
	mut t := redis_test_transporter(server, 'node-1')
	mut handler := &RedisTestHandler{}
	t.set_message_handler(handler)
	redis_wire_hooks(mut t)
	// Пакет в том же виде, в каком его отправляет `publish`.
	payload := json_encode_any(Dyn(map[string]Dyn{
		'raw': Dyn('hello')
	})).bytes()
	t.handle_message('MOL.EVENT.node-1', payload)
	assert handler.calls.len == 1
	assert handler.calls[0] == 'EVENT:hello'
	// Тема короче префикса — предупреждение, без падения.
	t.handle_message('MOL', 'x'.bytes())
	assert t.warnings.len == 1
}

fn test_redis_send_without_pub_client_rejects() {
	server := new_fake_redis_server()
	mut t := redis_test_transporter(server, 'node-1')
	// JS: `return Promise.reject(new MoleculerError("Redis Client is not available"))`
	mut failed := false
	t.publish(new_packet(packet_type_event, 'node-1', Dyn(map[string]Dyn{
		'raw': Dyn('x')
	}))) or {
		failed = true
		assert err is MoleculerError
		if err is MoleculerError {
			assert err.message == 'Redis Client is not available'
		}
	}
	assert failed
	assert server.published.len == 0
}

// case: unit/transporters/redis.spec.js#09-check-disconnect
fn test_redis_disconnect_closes_both_clients() {
	server := new_fake_redis_server()
	mut t := redis_test_transporter(server, 'node-1')
	t.connect(none)!
	t.disconnect()!
	assert !t.has_sub
	assert !t.has_pub
	assert !t.connected
	assert t.warnings.contains('Redis-sub client is disconnected.')
	assert t.warnings.contains('Redis-pub client is disconnected.')
}

fn test_redis_sub_error_broadcasts_consumer_error() {
	mut server := new_fake_redis_server()
	server.fail_on_attempt = 1
	server.fail_message = 'connect ECONNREFUSED'
	mut t := redis_test_transporter(server, 'node-1')
	t.connect(none) or {}
	assert t.errors.contains('Redis-sub error connect ECONNREFUSED')
	assert t.broadcasts.len == 1
	assert t.broadcasts[0].event == '\$transporter.error'
	assert t.broadcasts[0].typ == 'consumerError'
	assert t.broadcasts[0].module == 'transporter'
}

// case: unit/transporters/redis.spec.js#07-check-connect-should-broadcast-error
fn test_redis_pub_error_rejects_connect() {
	mut server := new_fake_redis_server()
	// Первая попытка — sub-клиент, вторая — pub-клиент.
	server.fail_on_attempt = 2
	server.fail_message = 'connect ECONNREFUSED'
	mut t := redis_test_transporter(server, 'node-1')
	mut failed := false
	t.connect(none) or {
		failed = true
		assert err is MoleculerError
		if err is MoleculerError {
			assert err.message.contains('connect ECONNREFUSED')
		}
	}
	assert failed
	assert t.errors.contains('Redis-pub error connect ECONNREFUSED')
	assert t.broadcasts.len == 1
	assert t.broadcasts[0].typ == 'publisherError'
	assert !t.connected
}

fn test_redis_pub_close_marks_disconnected() {
	server := new_fake_redis_server()
	mut t := redis_test_transporter(server, 'node-1')
	t.connect(none)!
	// JS: `clientPub.on("close", () => { this.connected = false; ... })`.
	t.on_pub_close()
	assert !t.connected
	assert t.warnings.contains('Redis-pub client is disconnected.')
}

fn test_redis_balanced_subscriptions_are_noops() {
	mut t := new_transporter_redis(none)
	t.init(Dyn(RedisTestTransit{
		node: 'node-1'
	}))
	// JS: «Not implemented. return Promise.resolve();»
	t.subscribe_balanced_request('math.add')!
	t.subscribe_balanced_event('user.created', 'group1')!
	assert t.has_built_in_balancer == false
}

fn test_redis_cluster_without_nodes_rejects() {
	mut t := new_transporter_redis(Dyn(map[string]Dyn{
		'cluster': Dyn(map[string]Dyn{})
	}))
	t.init(Dyn(RedisTestTransit{
		node: 'node-1'
	}))
	inner := new_fake_redis_server()
	t.set_client_factory(fn [inner] (opts map[string]Dyn) TransporterRedisClient {
		_ = opts
		return new_fake_redis_client(inner)
	})
	mut failed := false
	t.connect(none) or {
		failed = true
		assert err is MoleculerError
		if err is MoleculerError {
			assert err.name == 'BrokerOptionsError'
			assert err.message == 'No nodes defined for cluster'
		}
	}
	assert failed
}

// case: unit/transporters/redis.spec.js#04-check-constructor-with-cluster-options
fn test_redis_cluster_with_nodes_passes_options() {
	mut t := new_transporter_redis(Dyn(map[string]Dyn{
		'cluster': Dyn(map[string]Dyn{
			'nodes': Dyn(['a:6379', 'b:6379'])
		})
	}))
	assert t.options.cluster
	assert t.options.cluster_nodes.len == 2
	assert t.options.cluster_nodes[0] == 'a:6379'
}

// case: unit/transporters/redis.spec.js#02-check-constructor-with-string-param
fn test_redis_string_param_stays_raw() {
	// JS: `this.opts = "redis://localhost"` — строка остаётся строкой,
	// клиентские опции из неё не строятся (`ioredis` сам разбирает URL).
	t := new_transporter_redis(Dyn('redis://localhost'))
	assert t.opts is string
	assert as_string(t.opts) == 'redis://localhost'
	assert t.options.client_opts.len == 0
	assert !t.options.cluster
}

// case: unit/transporters/redis.spec.js#03-check-constructor-with-options
fn test_redis_map_options_become_client_opts() {
	// JS: `this.opts` — тот же объект, что передали (`toBe(opts)`).
	t := new_transporter_redis(Dyn(map[string]Dyn{
		'host': Dyn('localhost')
		'port': Dyn(1234)
	}))
	assert !t.options.cluster
	assert t.options.cluster_nodes.len == 0
	assert t.options.client_opts.len == 2
	assert as_string(t.options.client_opts['host']) == 'localhost'
	assert as_int(t.options.client_opts['port']) == 1234
}
