module volfram

// Тесты порта `references/moleculer/src/transporters/nats.js`
// (volfram/transporters_nats_live.v).
//
// Пакета `nats` в V нет, поэтому клиент подменён `FakeNatsClient`: он
// реализует шов `TransporterNatsClient` и доставляет сообщения через общую
// шину `FakeNatsServer` в памяти процесса. Шина поддерживает wildcard
// `*`/`>` и queue-группы, как настоящий NATS, поэтому тесты проверяют
// реальную доставку и реальную балансировку, а не запись вызовов.
//
// Запуск (v test сломан):
//   cd .tmp/agents/p1 &&
//   ( ulimit -v 6291456; timeout 300 v -skip-unused -o build/nats verify/volfram/transporters_nats_live_test.v ) &&
//   ./build/nats

// NatsTestTransit — транзит с фиксированным id узла (даёт префикс MOL).
struct NatsTestTransit {
	node string
}

fn (t NatsTestTransit) ref_broker() Dyn {
	return Dyn('broker')
}

fn (t NatsTestTransit) ref_node_id() string {
	return t.node
}

// NatsFakeSub — подписка на шине (JS: `client.subscribe(subject, {queue})`).
struct NatsFakeSub {
	id      int
	subject string
	queue   string
	handler NatsMessageHandler
}

// FakeNatsServer — NATS-сервер в памяти: доставляет сообщения подписчикам.
@[heap]
struct FakeNatsServer {
mut:
	subs          []NatsFakeSub
	queue_counter map[string]int
	next_id       int
	published     []string
}

fn new_fake_nats_server() &FakeNatsServer {
	return &FakeNatsServer{
		queue_counter: map[string]int{}
	}
}

// add — зарегистрировать подписку, вернуть её id.
fn (mut s FakeNatsServer) add(subject string, queue string, handler NatsMessageHandler) int {
	s.next_id++
	id := s.next_id
	s.subs << NatsFakeSub{
		id:      id
		subject: subject
		queue:   queue
		handler: handler
	}
	return id
}

// remove — отписать по id (JS: `sub.unsubscribe()`).
fn (mut s FakeNatsServer) remove(sub_id int) {
	mut kept := []NatsFakeSub{}
	for sub in s.subs {
		if sub.id != sub_id {
			kept << sub
		}
	}
	s.subs = kept
}

// publish — доставить сообщение, вернуть число получателей.
//
// Без queue — всем подходящим подпискам; с queue — ровно одному
// представителю группы (round-robin), как в NATS.
fn (mut s FakeNatsServer) publish(subject string, payload []u8) int {
	s.published << subject
	mut plain := []NatsMessageHandler{}
	mut by_queue := map[string][]NatsMessageHandler{}
	for sub in s.subs {
		if !nats_fake_subject_matches(sub.subject, subject) {
			continue
		}
		if sub.queue == '' {
			plain << sub.handler
		} else {
			mut list := by_queue[sub.queue] or { []NatsMessageHandler{} }
			list << sub.handler
			by_queue[sub.queue] = list
		}
	}
	for mut handler in plain {
		handler.handle_nats_message(subject, payload)
	}
	mut delivered := plain.len
	mut queues := by_queue.keys()
	queues.sort()
	for queue in queues {
		handlers := by_queue[queue]
		if handlers.len == 0 {
			continue
		}
		idx := s.queue_counter[queue] or { 0 }
		mut handler := handlers[idx % handlers.len]
		handler.handle_nats_message(subject, payload)
		s.queue_counter[queue] = idx + 1
		delivered++
	}
	return delivered
}

// nats_fake_subject_matches — сопоставление темы с фильтром NATS (`*`, `>`).
fn nats_fake_subject_matches(filter string, subject string) bool {
	if filter == subject {
		return true
	}
	f := filter.split('.')
	s := subject.split('.')
	mut i := 0
	for i < f.len {
		if f[i] == '>' {
			return true
		}
		if i >= s.len {
			return false
		}
		if f[i] != '*' && f[i] != s[i] {
			return false
		}
		i++
	}
	return i == s.len
}

// FakeNatsClient — клиент `nats` в памяти (реализация шва).
@[heap]
struct FakeNatsClient {
mut:
	server       &FakeNatsServer = unsafe { nil }
	listener     NatsClientListener
	connected    bool
	fail_connect bool
	flushed      bool
	closed       bool
	subs         []int
}

fn new_fake_nats_client(server &FakeNatsServer) &FakeNatsClient {
	return &FakeNatsClient{
		server: server
	}
}

fn (mut c FakeNatsClient) connect(opts map[string]Dyn, listener NatsClientListener) ! {
	_ = opts
	c.listener = listener
	if c.fail_connect {
		// JS: `catch(err => { ...; throw err; })` — ошибка до соединения.
		c.listener.on_nats_error('connection refused')
		return
	}
	c.connected = true
	c.listener.on_nats_connect()
}

fn (mut c FakeNatsClient) subscribe(subject string, queue string, handler NatsMessageHandler) !int {
	if !c.connected {
		return error('fake nats client is not connected')
	}
	id := c.server.add(subject, queue, handler)
	c.subs << id
	return id
}

fn (mut c FakeNatsClient) unsubscribe(sub_id int) ! {
	c.server.remove(sub_id)
}

fn (mut c FakeNatsClient) publish(subject string, payload []u8) ! {
	if !c.connected {
		return error('fake nats client is not connected')
	}
	c.server.publish(subject, payload)
}

fn (mut c FakeNatsClient) flush() ! {
	c.flushed = true
}

fn (mut c FakeNatsClient) close() ! {
	c.closed = true
	c.connected = false
	// JS: `client.closed().then(() => { this.connected = false; ... })`.
	c.listener.on_nats_close()
}

fn (mut c FakeNatsClient) is_connected() bool {
	return c.connected
}

// NatsTestHandler — обработчик входящих пакетов (JS: `messageHandler`).
struct NatsTestHandler {
mut:
	calls []string
}

fn (mut h NatsTestHandler) handle(cmd string, packet Packet) ! {
	h.calls << '${cmd}:${as_string(packet.payload_map()['raw'])}'
}

// nats_wire_hooks — сериализатор по умолчанию (JS: `broker.serializer`).
//
// У `TransporterBase` хуки не заданы, а без них `serialize`/`deserialize`
// возвращают `transporter_not_implemented`.
fn nats_wire_hooks(mut t TransporterNATS) {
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

// nats_test_transporter — транспорт с транзитом и фабрикой fake-клиента.
fn nats_test_transporter(server &FakeNatsServer, node string) &TransporterNATS {
	mut t := new_transporter_nats(none)
	t.init(Dyn(NatsTestTransit{
		node: node
	}))
	// Замыкание не должно ссылаться на параметр внешней функции напрямую.
	inner := server
	t.set_client_factory(fn [inner] () TransporterNatsClient {
		return new_fake_nats_client(inner)
	})
	nats_wire_hooks(mut t)
	return t
}

// case: unit/transporters/nats.spec.js#01-check-constructor
fn test_nats_defaults() {
	t := new_transporter_nats(none)
	assert t.options.url == ''
	assert t.options.preserve_buffers
	assert t.options.max_reconnect_attempts == -1
	assert t.options.servers.len == 0
	assert !t.has_client
	assert !t.connected
	// JS: `this.hasBuiltInBalancer = true;`
	assert t.has_built_in_balancer
	assert t.prefix == ''
	assert t.subscriptions.len == 0
	assert t.errors.len == 0
	assert t.broadcasts.len == 0
}

// case: unit/transporters/nats.spec.js#02-check-constructor-with-string-param
fn test_nats_string_option_becomes_url() {
	t := new_transporter_nats(Dyn('nats://demo.nats.io:4222'))
	assert t.options.url == 'nats://demo.nats.io:4222'
	assert t.options.servers.len == 1
	assert t.options.servers[0] == 'demo.nats.io:4222'
	assert as_string(t.options.client_opts['url']) == 'nats://demo.nats.io:4222'
}

fn test_nats_url_parsed_into_servers_and_credentials() {
	t := new_transporter_nats(Dyn(map[string]Dyn{
		'url': Dyn('nats://user:secret@host1:4222,nats://host2:4222')
	}))
	// JS: `opts.url.split(",").reduce(...)` — по серверу на каждый хост.
	assert t.options.servers.len == 2
	assert t.options.servers[0] == 'host1:4222'
	assert t.options.servers[1] == 'host2:4222'
	// JS: `acc.user = acc.user || url.username` — первое непустое значение.
	assert t.options.user == 'user'
	assert t.options.pass == 'secret'
	assert as_string(t.options.client_opts['user']) == 'user'
	assert as_string(t.options.client_opts['pass']) == 'secret'
}

// case: unit/transporters/nats.spec.js#05-check-constructor-with-disabled-preservebuffers-maxreconnect
fn test_nats_preserve_buffers_and_reconnect_defaults() {
	// JS: `if (this.opts.preserveBuffers !== false) ... = true;`
	t := new_transporter_nats(Dyn(map[string]Dyn{
		'preserveBuffers': Dyn(false)
	}))
	assert !t.options.preserve_buffers
	// JS: `if (this.opts.maxReconnectAttempts == null) ... = -1;`
	t2 := new_transporter_nats(Dyn(map[string]Dyn{
		'maxReconnectAttempts': Dyn(5)
	}))
	assert t2.options.max_reconnect_attempts == 5
	assert t2.options.preserve_buffers
}

fn test_nats_topic_names() {
	mut t := new_transporter_nats(none)
	t.init(Dyn(NatsTestTransit{
		node: 'node-1'
	}))
	assert t.prefix == 'MOL'
	assert t.get_topic_name('EVENT', 'node-1') == 'MOL.EVENT.node-1'
	assert t.get_topic_name('INFO', 'node-1') == 'MOL.INFO.node-1'
	assert t.get_topic_name('HEARTBEAT', '') == 'MOL.HEARTBEAT'
}

fn test_nats_connect_without_package() {
	mut t := new_transporter_nats(none)
	t.init(Dyn(NatsTestTransit{
		node: 'node-1'
	}))
	mut failed := false
	t.connect(none) or {
		failed = true
		assert err is MoleculerError
		if err is MoleculerError {
			assert err.retryable
			assert err.message.contains("'nats' package is missing")
		}
	}
	assert failed
	assert !t.has_client
}

fn test_nats_connect_with_fake_client() {
	server := new_fake_nats_server()
	mut t := nats_test_transporter(server, 'node-1')
	t.connect(none)!
	assert t.has_client
	assert t.connected
	assert t.infos.contains('NATS client is connected.')
}

fn test_nats_publish_delivers_between_transports() {
	server := new_fake_nats_server()
	mut receiver := nats_test_transporter(server, 'node-1')
	mut handler := &NatsTestHandler{}
	receiver.set_message_handler(handler)
	receiver.connect(none)!
	receiver.subscribe('EVENT', 'node-1')!

	mut sender := nats_test_transporter(server, 'node-2')
	sender.connect(none)!
	sender.publish(new_packet(packet_type_event, 'node-1', Dyn(map[string]Dyn{
		'raw': Dyn('hello')
	})))!

	// Тема — `MOL.EVENT.node-1`, `cmd` восстановлен из неё.
	assert handler.calls.len == 1
	assert handler.calls[0] == 'EVENT:hello'
	assert server.published.contains('MOL.EVENT.node-1')
}

fn test_nats_balanced_request_uses_queue_group() {
	server := new_fake_nats_server()
	mut first := nats_test_transporter(server, 'node-1')
	mut h1 := &NatsTestHandler{}
	first.set_message_handler(h1)
	first.connect(none)!
	first.subscribe_balanced_request('math.add')!

	mut second := nats_test_transporter(server, 'node-2')
	mut h2 := &NatsTestHandler{}
	second.set_message_handler(h2)
	second.connect(none)!
	second.subscribe_balanced_request('math.add')!

	mut sender := nats_test_transporter(server, 'node-3')
	sender.connect(none)!
	// Балансируемый запрос публикуется в `MOL.REQB.<action>`.
	sender.publish_balanced_request(new_packet(packet_type_request, '', Dyn(map[string]Dyn{
		'action': Dyn('math.add')
	})))!

	// Обе подписки в одной queue-группе `math.add`: доставка ровно одному.
	assert h1.calls.len + h2.calls.len == 1
	assert first.subscriptions.len == 1
	assert second.subscriptions.len == 1
}

fn test_nats_balanced_event_topic_replaces_double_star() {
	// JS: `.replace(/\*\*.*$/g, ">")`
	assert nats_balanced_event_topic('MOL', 'group1', 'user.**') == 'MOL.EVENTB.group1.user.>'
	assert nats_balanced_event_topic('MOL', 'group1', 'user.created') == 'MOL.EVENTB.group1.user.created'
}

fn test_nats_disconnect_flushes_and_closes() {
	server := new_fake_nats_server()
	mut t := nats_test_transporter(server, 'node-1')
	t.connect(none)!
	t.disconnect()!
	assert !t.has_client
	assert !t.connected
	assert t.infos.contains('NATS connection closed.')
}

fn test_nats_error_before_connect_rejects() {
	server := new_fake_nats_server()
	mut t := new_transporter_nats(none)
	t.init(Dyn(NatsTestTransit{
		node: 'node-1'
	}))
	inner := server
	t.set_client_factory(fn [inner] () TransporterNatsClient {
		mut c := new_fake_nats_client(inner)
		c.fail_connect = true
		return c
	})
	mut failed := false
	t.connect(none) or {
		failed = true
		assert err is MoleculerError
		if err is MoleculerError {
			assert err.message.contains('connection refused')
		}
	}
	assert failed
	// JS: `broadcastLocal("$transporter.error", { type: CLIENT_ERROR })`.
	assert t.errors.contains('NATS error. connection refused')
	assert t.broadcasts.len == 1
	assert t.broadcasts[0].event == '\$transporter.error'
	assert t.broadcasts[0].typ == 'clientError'
	assert t.broadcasts[0].module == 'transporter'
}

fn test_nats_poll_moves_status_to_debug() {
	mut t := new_transporter_nats(none)
	t.on_nats_status('reconnecting', 'attempt 1')
	t.on_nats_status('reconnect', 'ok')
	assert t.pending_status.len == 2
	assert t.poll(1000) == 2
	assert t.pending_status.len == 0
	assert t.debugs.len == 2
	assert t.debugs[0] == 'NATS client reconnecting: attempt 1'
	assert t.debugs[1] == 'NATS client reconnect: ok'
	// Повторный вызов ничего не делает.
	assert t.poll(2000) == 0
}

fn test_nats_send_without_client_is_silent() {
	mut t := new_transporter_nats(none)
	t.init(Dyn(NatsTestTransit{
		node: 'node-1'
	}))
	nats_wire_hooks(mut t)
	// JS: `if (!this.client) return this.broker.Promise.resolve();`
	t.publish(new_packet(packet_type_ping, 'node-1', Dyn(map[string]Dyn{})))!
	assert t.warnings.len == 0
	assert t.errors.len == 0
}

fn test_nats_unsubscribe_from_balanced_commands() {
	server := new_fake_nats_server()
	mut t := nats_test_transporter(server, 'node-1')
	t.connect(none)!
	t.subscribe_balanced_request('math.add')!
	t.subscribe_balanced_event('user.created', 'group1')!
	assert t.subscriptions.len == 2
	assert server.subs.len == 2
	t.unsubscribe_from_balanced_commands()!
	assert t.subscriptions.len == 0
	assert server.subs.len == 0
}

// case: unit/transporters/nats.spec.js#04-check-constructor-with-options
fn test_nats_map_options_keep_host_and_port() {
	// JS: `opts` дополняется умолчаниями (`defaultsDeep`) и остаётся
	// объектом — host/port уходят в `nats.connect` как есть.
	t := new_transporter_nats(Dyn(map[string]Dyn{
		'host': Dyn('localhost')
		'port': Dyn(1234)
	}))
	assert t.options.url == ''
	assert t.options.servers.len == 0
	assert as_string(t.options.client_opts['host']) == 'localhost'
	assert as_int(t.options.client_opts['port']) == 1234
	assert t.options.preserve_buffers
	assert t.options.max_reconnect_attempts == -1
}

// case: unit/transporters/nats.spec.js#03-check-constructor-with-string-param-of-multiple-servers
fn test_nats_string_option_multiple_servers() {
	// JS: строка-параметр с несколькими серверами через запятую.
	t := new_transporter_nats(Dyn('nats://server1:4222,nats://server2:4222,nats://server3:4222'))
	assert t.options.servers.len == 3
	assert t.options.servers[0] == 'server1:4222'
	assert t.options.servers[1] == 'server2:4222'
	assert t.options.servers[2] == 'server3:4222'
}
