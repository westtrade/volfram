module vanadium

// Тесты порта `references/moleculer/src/transporters/base.js`
// (vanadium/transporters_base.v).
//
// Запуск (v test сломан):
//   mkdir -p .tmp/build &&
//   v -o .tmp/build/transporters_base_test vanadium/transporters_base_test.v &&
//   ./.tmp/build/transporters_base_test

// BaseTestDriver — драйвер, записывающий все вызовы (замена абстрактных
// методов базового класса в JS).
struct BaseTestDriver {
mut:
	connects        int
	disconnects     int
	subscriptions   []string
	balanced_reqs   []string
	balanced_events []string
	sent_topics     []string
	sent_metas      []string
	fail_connect    bool
}

fn (mut d BaseTestDriver) connect(error_handler ?TransporterErrorHandler) ! {
	d.connects++
	if d.fail_connect {
		return IError(moleculer_error('connect failed', 500, 'TEST', map[string]Dyn{}))
	}
}

fn (mut d BaseTestDriver) disconnect() ! {
	d.disconnects++
}

fn (mut d BaseTestDriver) subscribe(cmd string, node_id string) ! {
	d.subscriptions << '${cmd}|${node_id}'
}

fn (mut d BaseTestDriver) subscribe_balanced_request(action string) ! {
	d.balanced_reqs << action
}

fn (mut d BaseTestDriver) subscribe_balanced_event(event string, group string) ! {
	d.balanced_events << '${group}:${event}'
}

fn (mut d BaseTestDriver) send(topic string, data []u8, meta Dyn) ! {
	d.sent_topics << topic
	d.sent_metas << '${as_map(meta)}'
}

// BaseTestTransit — заглушка Transit для `init`.
struct BaseTestTransit {}

fn (t BaseTestTransit) ref_broker() Dyn {
	return Dyn('broker')
}

fn (t BaseTestTransit) ref_node_id() string {
	return 'node-1'
}

// BaseTestHandler — обработчик входящих пакетов.
struct BaseTestHandler {
mut:
	calls []string
}

fn (mut h BaseTestHandler) handle(cmd string, packet Packet) ! {
	h.calls << '${cmd}:${packet.typ}'
}

// BaseTestAfterConnect — колбэк после соединения.
struct BaseTestAfterConnect {
mut:
	calls int
	last  bool
}

fn (mut a BaseTestAfterConnect) after_connect(was_reconnect bool) ! {
	a.calls++
	a.last = was_reconnect
}

fn base_test_transporter() (&TransporterBase, &BaseTestDriver, &BaseTestHandler, &BaseTestAfterConnect) {
	mut driver := &BaseTestDriver{}
	mut handler := &BaseTestHandler{}
	mut after := &BaseTestAfterConnect{}
	mut t := new_transporter_base(none)
	t.init(Dyn(BaseTestTransit{}))
	t.driver = driver
	t.message_handler = handler
	t.after_connect = after
	return t, driver, handler, after
}

fn test_base_defaults() {
	t := new_transporter_base(none)
	assert !t.connected
	assert !t.has_built_in_balancer
	assert t.prefix == ''
	assert t.node_id == ''
	assert t.opts_map().len == 0
}

fn test_base_init_without_transit() {
	mut t := new_transporter_base(none)
	mut handler := &BaseTestHandler{}
	t.init_with(Dyn(NullValue{}), handler, NoopAfterConnect{})
	// Как и в JS, без transit ничего не инициализируется.
	assert t.prefix == ''
	assert t.node_id == ''
}

fn test_base_init_sets_prefix_and_node_id() {
	mut t := new_transporter_base(none)
	mut handler := &BaseTestHandler{}
	mut after := &BaseTestAfterConnect{}
	t.init_with(Dyn(BaseTestTransit{}), handler, after)
	assert t.node_id == 'node-1'
	assert t.prefix == 'MOL'
	assert t.get_protocol_version() == protocol_version
}

fn test_base_init_with_namespace() {
	mut t := new_transporter_base(none)
	t.hooks.namespace = fn () string {
		return 'dev'
	}
	t.init(Dyn(BaseTestTransit{}))
	assert t.prefix == 'MOL-dev'
}

fn test_base_get_topic_name() {
	t, _, _, _ := base_test_transporter()
	assert t.get_topic_name('EVENT', '') == 'MOL.EVENT'
	assert t.get_topic_name('EVENT', 'abc') == 'MOL.EVENT.abc'
	assert t.get_topic_name('REQ', 'n1') == 'MOL.REQ.n1'
}

fn test_base_not_implemented_driver() {
	mut t := new_transporter_base(none)
	t.driver = NoopTransporterDriver{}
	t.connect(none) or {
		assert err.msg().contains('Not implemented')
		assert err.code() == 500
		return
	}
	assert false
}

fn test_base_make_subscriptions() {
	mut t, mut driver, _, _ := base_test_transporter()
	t.make_subscriptions([
		TransporterTopic{
			cmd:     'EVENT'
			node_id: 'a'
		},
		TransporterTopic{
			cmd:     'REQ'
			node_id: ''
		},
	])!
	assert driver.subscriptions == ['EVENT|a', 'REQ|']
}

fn test_base_on_connected() {
	mut t, _, _, mut after := base_test_transporter()
	t.on_connected(true)!
	assert t.connected
	assert after.calls == 1
	assert after.last
}

fn test_base_incoming_message_deserializes() {
	mut t, _, mut handler, _ := base_test_transporter()
	t.hooks.deserialize = fn (buf []u8, typ string) !map[string]Dyn {
		return {
			'event': Dyn(buf.bytestr())
		}
	}
	t.incoming_message('EVENT', 'hello'.bytes())!
	assert handler.calls == ['EVENT:EVENT']
}

fn test_base_incoming_message_empty_is_ignored() {
	mut t, _, mut handler, _ := base_test_transporter()
	t.incoming_message('EVENT', []u8{})!
	assert handler.calls.len == 0
}

fn test_base_incoming_message_bad_packet_logs_warning() {
	mut t, _, mut handler, _ := base_test_transporter()
	t.hooks.deserialize = fn (buf []u8, typ string) !map[string]Dyn {
		return IError(moleculer_error('bad', 400, 'TEST', map[string]Dyn{}))
	}
	t.incoming_message('EVENT', [u8(1), 2])!
	assert handler.calls.len == 0
	assert t.warnings.len == 1
	assert t.warnings[0].contains('Invalid incoming packet')
}

fn test_base_serialize_adds_ver_and_sender() {
	mut t, _, _, _ := base_test_transporter()
	t.node_id = 'n42'
	t.hooks.serialize = fn (payload map[string]Dyn, typ string) ![]u8 {
		return '${typ}:${as_string(payload['ver'])}:${as_string(payload['sender'])}'.bytes()
	}
	mut p := new_packet(packet_type_event, 'x', Dyn(map[string]Dyn{
		'event': Dyn('user.created')
	}))
	data := t.serialize(mut p)!
	assert data.bytestr() == 'EVENT:${protocol_version}:n42'
	assert as_string(p.payload_map()['sender']) == 'n42'
	assert as_string(p.payload_map()['event']) == 'user.created'
}

fn test_base_publish_topic_and_meta() {
	mut t, mut driver, _, _ := base_test_transporter()
	t.hooks.serialize = fn (payload map[string]Dyn, typ string) ![]u8 {
		return 'body'.bytes()
	}
	p := new_packet(packet_type_ping, 'node-9', Dyn(map[string]Dyn{}))
	t.publish(p)!
	assert driver.sent_topics == ['MOL.PING.node-9']
	assert driver.sent_metas[0].contains('packet')
}

fn test_base_publish_balanced_event_topic() {
	mut t, mut driver, _, _ := base_test_transporter()
	t.hooks.serialize = fn (payload map[string]Dyn, typ string) ![]u8 {
		return 'body'.bytes()
	}
	p := new_packet(packet_type_event, '', Dyn(map[string]Dyn{
		'event': Dyn('user.created')
	}))
	t.publish_balanced_event(p, 'g1')!
	assert driver.sent_topics == ['MOL.EVENTB.g1.user.created']
}

fn test_base_publish_balanced_request_topic() {
	mut t, mut driver, _, _ := base_test_transporter()
	t.hooks.serialize = fn (payload map[string]Dyn, typ string) ![]u8 {
		return 'body'.bytes()
	}
	p := new_packet(packet_type_request, '', Dyn(map[string]Dyn{
		'action': Dyn('users.get')
	}))
	t.publish_balanced_request(p)!
	assert driver.sent_topics == ['MOL.REQB.users.get']
}

fn test_base_prepublish_disconnected_rejects() {
	mut t, _, _, _ := base_test_transporter()
	for typ in [packet_type_request, packet_type_event, packet_type_ping] {
		p := new_packet(typ, 'n1', Dyn(map[string]Dyn{}))
		t.prepublish(p) or {
			assert err.msg() == 'Broker is disconnected!'
			assert err.code() == 502
			continue
		}
		assert false
	}
	// PONG и прочие типы при отсутствии соединения просто игнорируются.
	pong := new_packet(packet_type_pong, 'n1', Dyn(map[string]Dyn{}))
	t.prepublish(pong)!
}

fn test_base_prepublish_event_with_groups() {
	mut t, mut driver, _, _ := base_test_transporter()
	t.connected = true
	t.hooks.serialize = fn (payload map[string]Dyn, typ string) ![]u8 {
		return 'body'.bytes()
	}
	mut groups := []string{}
	groups << 'g1'
	groups << 'g2'
	p := new_packet(packet_type_event, '', Dyn(map[string]Dyn{
		'event':  Dyn('user.created')
		'groups': Dyn(groups)
	}))
	t.prepublish(p)!
	assert driver.sent_topics.len == 2
	assert driver.sent_topics[0] == 'MOL.EVENTB.g1.user.created'
	assert driver.sent_topics[1] == 'MOL.EVENTB.g2.user.created'
	// Исходный пакет не мутирован.
	assert as_string_list(p.payload_map()['groups']).len == 2
}

fn test_base_prepublish_event_empty_groups_publishes_plain() {
	mut t, mut driver, _, _ := base_test_transporter()
	t.connected = true
	t.hooks.serialize = fn (payload map[string]Dyn, typ string) ![]u8 {
		return 'body'.bytes()
	}
	p := new_packet(packet_type_event, 'n1', Dyn(map[string]Dyn{
		'event': Dyn('user.created')
	}))
	t.prepublish(p)!
	assert driver.sent_topics == ['MOL.EVENT.n1']
}

fn test_base_prepublish_request_without_target_is_balanced() {
	mut t, mut driver, _, _ := base_test_transporter()
	t.connected = true
	t.hooks.serialize = fn (payload map[string]Dyn, typ string) ![]u8 {
		return 'body'.bytes()
	}
	p := new_packet(packet_type_request, '', Dyn(map[string]Dyn{
		'action': Dyn('users.get')
	}))
	t.prepublish(p)!
	assert driver.sent_topics == ['MOL.REQB.users.get']
}

fn test_base_make_balanced_subscriptions_requires_balancer() {
	mut t, mut driver, _, _ := base_test_transporter()
	t.make_balanced_subscriptions()!
	assert driver.balanced_reqs.len == 0
	assert driver.balanced_events.len == 0
}

fn test_base_make_balanced_subscriptions_uses_services() {
	mut t, mut driver, _, _ := base_test_transporter()
	t.has_built_in_balancer = true
	t.hooks.get_local_node_info = fn () map[string]Dyn {
		mut events := map[string]Dyn{}
		events['user.created'] = Dyn(map[string]Dyn{})
		events['user.removed'] = Dyn(map[string]Dyn{
			'group': Dyn('custom')
		})
		mut actions := map[string]Dyn{}
		actions['users.get'] = Dyn(map[string]Dyn{})
		actions['users.list'] = Dyn(map[string]Dyn{})
		mut services := []map[string]Dyn{}
		services << map[string]Dyn{
			'name':    Dyn('users')
			'actions': Dyn(actions)
			'events':  Dyn(events)
		}
		mut info := map[string]Dyn{}
		info['services'] = Dyn(services)
		return info
	}
	t.make_balanced_subscriptions()!
	// Ключи сортируются — порядок детерминирован.
	assert driver.balanced_reqs == ['users.get', 'users.list']
	assert driver.balanced_events == ['users:user.created', 'custom:user.removed']
}

fn test_base_connect_disconnect_delegate_to_driver() {
	mut t, mut driver, _, _ := base_test_transporter()
	t.connect(none)!
	t.disconnect()!
	assert driver.connects == 1
	assert driver.disconnects == 1
}

fn test_base_connect_propagates_driver_error() {
	mut t, mut driver, _, _ := base_test_transporter()
	driver.fail_connect = true
	t.connect(none) or {
		assert err.msg() == 'connect failed'
		return
	}
	assert false
}
