module vanadium

// Тесты порта `references/moleculer/src/transporters/fake.js`
// (vanadium/transporters_fake.v). Проверяют шину в памяти, жизненный цикл
// транспорта, подписки и реальную доставку пакетов между двумя
// транспортами с общей шиной.

// FakeTr6Transit — транзит с фиксированным id узла (для префикса MOL).
struct FakeTr6Transit {
	node string
}

fn (t FakeTr6Transit) ref_broker() Dyn {
	return NullValue{}
}

fn (t FakeTr6Transit) ref_node_id() string {
	return t.node
}

// FakeTr6BusHandler — слушатель шины (JS: слушатель EventEmitter2).
struct FakeTr6BusHandler {
mut:
	count int
}

fn (mut h FakeTr6BusHandler) handle(data []u8) {
	_ = data
	h.count++
}

// FakeTr6Handler — приёмник входящих пакетов.
struct FakeTr6Handler {
mut:
	cmds     []string
	received []string
}

fn (mut h FakeTr6Handler) handle(cmd string, packet Packet) ! {
	h.cmds << cmd
	h.received << as_string(packet.payload_map()['event'] or { Dyn('') })
}

// FakeTr6AfterConnect — колбэк после установки соединения.
struct FakeTr6AfterConnect {
mut:
	calls      int
	reconnects []bool
}

fn (mut a FakeTr6AfterConnect) after_connect(was_reconnect bool) ! {
	a.calls++
	a.reconnects << was_reconnect
}

// Простейший «протокол» fake-транспорта: строка "FAKE:<event>".
fn fake_tr6_serialize(payload map[string]Dyn, typ string) ![]u8 {
	_ = typ
	return ('FAKE:' + as_string(payload['event'])).bytes()
}

fn fake_tr6_deserialize(buf []u8, typ string) !map[string]Dyn {
	_ = typ
	s := buf.bytestr()
	if !s.starts_with('FAKE:') {
		return IError(moleculer_error('bad fake frame', 500, 'TRANSPORT_ERROR', map[string]Dyn{}))
	}
	return {
		'event': Dyn(s[5..])
	}
}

fn fake_tr6_transporter(node string) (&TransporterFake, &FakeTr6Handler) {
	mut t := new_transporter_fake(none)
	t.init(Dyn(FakeTr6Transit{
		node: node
	}))
	t.hooks = TransporterHooks{
		serialize:   fake_tr6_serialize
		deserialize: fake_tr6_deserialize
	}
	handler := &FakeTr6Handler{}
	t.set_message_handler(handler)
	return t, handler
}

fn test_fake_bus_basics() {
	mut bus := new_fake_bus()
	assert bus.subscriptions.len == 0
	assert bus.topics().len == 0
	assert bus.listener_count('MOL.REQ') == 0

	h1 := &FakeTr6BusHandler{}
	h2 := &FakeTr6BusHandler{}
	id1 := bus.on('MOL.REQ', h1)
	id2 := bus.on('MOL.REQ', h2)
	id3 := bus.on('MOL.INFO.node-1', h2)
	assert id1 == 1
	assert id2 == 2
	assert id3 == 3
	assert bus.listener_count('MOL.REQ') == 2
	assert bus.listener_count('MOL.INFO.node-1') == 1

	// Карты неупорядочены — темы возвращаются отсортированными.
	assert bus.topics() == ['MOL.INFO.node-1', 'MOL.REQ']

	// Доставка идёт только подписчикам своей темы.
	delivered := bus.emit('MOL.REQ', 'hello'.bytes())
	assert delivered == 2
	assert bus.deliveries == 2
	assert bus.emit('MOL.NOBODY', 'x'.bytes()) == 0
	assert bus.deliveries == 2
	assert h1.count == 1
	assert h2.count == 1

	assert bus.off(id1)
	assert bus.listener_count('MOL.REQ') == 1
	assert !bus.off(id1)

	assert bus.off_topic('MOL.REQ') == 1
	assert bus.listener_count('MOL.REQ') == 0
	assert bus.topics() == ['MOL.INFO.node-1']

	bus.clear()
	assert bus.subscriptions.len == 0
	assert bus.next_id == 0
	assert bus.deliveries == 0
}

fn test_fake_bus_emit_snapshot_survives_unsubscribe() {
	mut bus := new_fake_bus()
	// Отписка внутри обработчика не должна ломать текущую доставку:
	// emit идёт по снимку списка подписчиков.
	h := &FakeTr6UnsubHandler{
		bus: bus
	}
	id := bus.on('MOL.REQ', h)
	assert id == 1
	assert bus.emit('MOL.REQ', 'a'.bytes()) == 1
	assert bus.listener_count('MOL.REQ') == 0
	assert bus.emit('MOL.REQ', 'a'.bytes()) == 0
}

struct FakeTr6UnsubHandler {
mut:
	bus &FakeBus = unsafe { nil }
}

fn (mut h FakeTr6UnsubHandler) handle(data []u8) {
	_ = data
	for sub in h.bus.subscriptions {
		h.bus.off(sub.id)
	}
}

fn test_fake_transporter_defaults() {
	t := new_transporter_fake(none)
	// JS: hasBuiltInBalancer = true, connected = false, subscriptions = [].
	assert t.has_built_in_balancer
	assert !t.connected
	assert t.subscriptions.len == 0
	assert t.bus != unsafe { nil }
	assert t.owns_bus
	// Без транзита префикс пуст, id узла пуст.
	assert t.prefix == ''
	assert t.node_id == ''
}

fn test_fake_transporter_shared_bus() {
	mut bus := new_fake_bus()
	t1 := new_transporter_fake_with_bus(bus)
	t2 := new_transporter_fake(FakeTransporterOptions{
		bus: bus
	})
	assert !t1.owns_bus
	assert !t2.owns_bus
	assert voidptr(t1.bus) == voidptr(t2.bus)
	assert voidptr(t1.bus) == voidptr(bus)
	// Одиночные транспорты получают собственные шины (изоляция).
	t3 := new_transporter_fake(none)
	t4 := new_transporter_fake(none)
	assert t3.owns_bus
	assert t4.owns_bus
	assert voidptr(t3.bus) != voidptr(t4.bus)

	// Удобный конструктор от шины.
	mut bus2 := new_fake_bus()
	t5 := bus2.transporter()
	assert !t5.owns_bus
	assert voidptr(t5.bus) == voidptr(bus2)
}

fn test_fake_connect_and_disconnect() {
	mut t, _ := fake_tr6_transporter('node-1')
	assert t.prefix == 'MOL'
	mut after := &FakeTr6AfterConnect{}
	t.set_after_connect(after)
	t.connect(none)!
	assert t.connected
	assert after.calls == 1
	assert after.reconnects == [false]

	t.subscribe('REQ', '')!
	t.subscribe('EVENT', '')!
	assert t.subscriptions.len == 2
	assert t.bus.listener_count('MOL.REQ') == 1
	assert t.bus.listener_count('MOL.EVENT') == 1

	t.disconnect()!
	assert !t.connected
	assert t.subscriptions.len == 0
	assert t.bus.listener_count('MOL.REQ') == 0
	assert t.bus.listener_count('MOL.EVENT') == 0
}

fn test_fake_subscribe_topic_names() {
	mut t, _ := fake_tr6_transporter('node-1')
	t.connect(none)!
	t.subscribe('REQ', '')!
	t.subscribe('REQ', 'node-2')!
	assert t.subscriptions.len == 2
	assert t.subscriptions[0].topic == 'MOL.REQ'
	assert t.subscriptions[1].topic == 'MOL.REQ.node-2'
	assert t.bus.listener_count('MOL.REQ') == 1
	assert t.bus.listener_count('MOL.REQ.node-2') == 1
	assert t.bus.topics() == ['MOL.REQ', 'MOL.REQ.node-2']

	// Повторная подписка добавляет ещё одного слушателя (JS: bus.on).
	t.subscribe('REQ', '')!
	assert t.subscriptions.len == 3
	assert t.bus.listener_count('MOL.REQ') == 2
}

fn test_fake_send_delivers_to_handler() {
	mut t, handler := fake_tr6_transporter('node-1')
	t.connect(none)!
	t.subscribe('EVENT', '')!

	// send() без сериализации: доставляет сырые байты, как bus.emit в JS.
	t.send('MOL.EVENT', 'FAKE:raw'.bytes(), Dyn(map[string]Dyn{}))!
	assert handler.cmds == ['EVENT']
	assert handler.received == ['raw']
	assert t.bus.deliveries == 1
}

fn test_fake_publish_between_two_transporters() {
	mut bus := new_fake_bus()
	mut t1, _ := fake_tr6_transporter('node-1')
	t1.bus = bus
	mut t2, handler2 := fake_tr6_transporter('node-2')
	t2.bus = bus
	t1.connect(none)!
	t2.connect(none)!
	t2.subscribe('EVENT', '')!

	packet := new_packet(packet_type_event, '', Dyn({
		'event': Dyn('user.created')
	}))
	t1.publish(packet)!

	assert handler2.cmds == ['EVENT']
	assert handler2.received == ['user.created']
	assert bus.deliveries == 1

	// t1 не подписан — собственный пакет ему не доставляется.
	assert t1.bus.deliveries == 1
}

fn test_fake_delivery_only_for_subscribed_topic() {
	mut bus := new_fake_bus()
	mut t1, _ := fake_tr6_transporter('node-1')
	t1.bus = bus
	mut t2, handler2 := fake_tr6_transporter('node-2')
	t2.bus = bus
	t1.connect(none)!
	t2.connect(none)!
	// t2 подписан только на адресный запрос, а не на широковещательный.
	t2.subscribe('REQ', 'node-2')!

	t1.publish(new_packet('REQ', 'node-3', Dyn({
		'action': Dyn('users.get')
	})))!
	assert handler2.cmds.len == 0
	assert bus.deliveries == 0

	t1.publish(new_packet('REQ', 'node-2', Dyn({
		'action': Dyn('users.get')
	})))!
	assert handler2.cmds == ['REQ']
	assert bus.deliveries == 1
}

fn test_fake_isolated_buses_do_not_deliver() {
	mut t1, _ := fake_tr6_transporter('node-1')
	mut t2, handler2 := fake_tr6_transporter('node-2')
	t1.connect(none)!
	t2.connect(none)!
	t2.subscribe('EVENT', '')!
	t1.publish(new_packet(packet_type_event, '', Dyn({
		'event': Dyn('x')
	})))!
	assert handler2.cmds.len == 0
	assert t1.bus.deliveries == 0
	assert t2.bus.deliveries == 0
}

fn test_fake_balanced_subscriptions_are_noop() {
	mut t, _ := fake_tr6_transporter('node-1')
	t.connect(none)!
	// В fake.js subscribeBalancedRequest/Event — пустые Promise.resolve().
	t.subscribe_balanced_request('users.get')!
	t.subscribe_balanced_event('group', 'user.created')!
	assert t.subscriptions.len == 0
	assert t.bus.subscriptions.len == 0
}

fn test_fake_reset_and_unknown_delivery() {
	mut bus := new_fake_bus()
	mut t := new_transporter_fake_with_bus(bus)
	t.init(Dyn(FakeTr6Transit{
		node: 'node-1'
	}))
	t.connect(none)!
	t.subscribe('EVENT', '')!
	assert bus.subscriptions.len == 1

	t.reset()
	assert !t.connected
	assert t.subscriptions.len == 0
	assert bus.subscriptions.len == 0
}
