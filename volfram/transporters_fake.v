module volfram

// Порт `references/moleculer/src/transporters/fake.js` (MoleculerJS).
//
// Fake-транспорт — доставка пакетов в памяти процесса, без внешнего брокера.
// В JS это `global.bus` (EventEmitter2 с `wildcard: true`), общий на процесс:
// несколько брокеров в одном процессе видят сообщения друг друга.
//
// Отличия от оригинала:
// - Глобального состояния в V нет (`__global` требует `-enable-globals`),
//   поэтому шина — явный объект `FakeBus`. Она передаётся транспорту в опциях
//   (`FakeTransporterOptions.bus`): транспорты с одной шиной видят сообщения
//   друг друга, без опции каждый создаёт собственную шину (изоляция, как
//   отдельный процесс). Это единственное изменение контракта.
// - EventEmitter2 заменён `FakeBus`: точное совпадение темы (wildcard-шаблоны
//   fake.js не использует — только `on(topic)`/`emit(topic)`), подписка
//   адресуется числовым id, потому что интерфейсы в V нельзя сравнить.
// - `subscriptions` хранит `FakeSubscriptionRef{topic, id}` вместо
//   `{topic, handler}`; снятие подписки — по id (`bus.off(id)`).
// - `connect()` вызывает `on_connected(false)`; `disconnect()` снимает все
//   подписки и очищает список, как `bus.off(topic, handler)` в JS.
// - `send()` не возвращает ошибку (в JS её тоже нет): доставка выполняется
//   синхронно, ошибки обработчика пишутся в журнал `warnings`.
// - `subscribeBalancedRequest`/`subscribeBalancedEvent` — no-op, как в JS.
// - Ошибки обработчика входящего пакета не пробрасываются наружу (в JS
//   `receive()` возвращает Promise, который никто не ждёт); они попадают в
//   `warnings` базового класса.

//
// TODO(port):
// - wildcard-темы EventEmitter2 (`wildcard: true`) не поддержаны: fake.js
//   использует только точные темы, шаблоны не нужны. Если понадобятся —
//   добавить разбор шаблона в `FakeBus.emit`.
// - `maxListeners: 100` из JS — предупреждение EventEmitter2, в V аналога нет.

// FakeBusHandler — обработчик сообщения шины (JS: слушатель EventEmitter2).
pub interface FakeBusHandler {
	handle(data []u8)
}

// FakeSubscription — подписка на шине.
pub struct FakeSubscription {
pub:
	id      int
	topic   string
	handler FakeBusHandler
}

// FakeSubscriptionRef — запись о подписке транспорта (JS: `{ topic, handler }`).
pub struct FakeSubscriptionRef {
pub:
	topic string
	id    int
}

// FakeBus — общая шина в памяти (JS: `global.bus`).
//
// Список подписок один и упорядочен по времени регистрации, как у
// EventEmitter2; доставка идёт по снимку списка, поэтому снятие подписки
// изнутри обработчика не ломает текущий `emit`.
@[heap]
pub struct FakeBus {
pub mut:
	subscriptions []FakeSubscription
	next_id       int
	deliveries    int
}

// new_fake_bus — создать шину.
pub fn new_fake_bus() &FakeBus {
	return &FakeBus{}
}

// on — подписаться на тему, возвращает id подписки (JS: `bus.on(topic, cb)`).
pub fn (mut b FakeBus) on(topic string, handler FakeBusHandler) int {
	b.next_id++
	id := b.next_id
	b.subscriptions << FakeSubscription{
		id:      id
		topic:   topic
		handler: handler
	}
	return id
}

// off — снять подписку по id (JS: `bus.off(topic, handler)`).
pub fn (mut b FakeBus) off(id int) bool {
	for i, sub in b.subscriptions {
		if sub.id == id {
			b.subscriptions.delete(i)
			return true
		}
	}
	return false
}

// off_topic — снять все подписки темы; возвращает их количество.
pub fn (mut b FakeBus) off_topic(topic string) int {
	mut removed := 0
	mut i := b.subscriptions.len - 1
	for i >= 0 {
		if b.subscriptions[i].topic == topic {
			b.subscriptions.delete(i)
			removed++
		}
		i--
	}
	return removed
}

// emit — доставить данные всем подписчикам темы (JS: `bus.emit(topic, data)`).
//
// Возвращает число доставок. Обработчики вызываются по снимку списка:
// подписка/отписка внутри обработчика не влияет на текущую доставку.
pub fn (mut b FakeBus) emit(topic string, data []u8) int {
	mut targets := []FakeBusHandler{}
	for sub in b.subscriptions {
		if sub.topic == topic {
			targets << sub.handler
		}
	}
	for mut handler in targets {
		handler.handle(data)
	}
	b.deliveries += targets.len
	return targets.len
}

// listener_count — число подписчиков темы (JS: `bus.listenerCount(topic)`).
pub fn (b &FakeBus) listener_count(topic string) int {
	mut n := 0
	for sub in b.subscriptions {
		if sub.topic == topic {
			n++
		}
	}
	return n
}

// topics — темы с подписчиками, по алфавиту (карты в V неупорядочены).
pub fn (b &FakeBus) topics() []string {
	mut out := []string{}
	for sub in b.subscriptions {
		if sub.topic !in out {
			out << sub.topic
		}
	}
	out.sort()
	return out
}

// clear — снять все подписки и обнулить счётчики.
pub fn (mut b FakeBus) clear() {
	b.subscriptions = []FakeSubscription{}
	b.next_id = 0
	b.deliveries = 0
}

// transporter — создать транспорт на этой шине (удобно для тестов:
// несколько транспортов на одной шине видят сообщения друг друга).
pub fn (mut b FakeBus) transporter() &TransporterFake {
	return new_transporter_fake_with_bus(b)
}

// FakeTransporterOptions — опции fake-транспорта.
//
// `bus` — общая шина; если не задана, транспорт создаёт собственную
// (в JS шина всегда общая через `global.bus`, см. шапку файла).
pub struct FakeTransporterOptions {
pub mut:
	bus &FakeBus = unsafe { nil }
}

// FakeTopicHandler — слушатель шины, который передаёт байты в `receive(cmd, ...)`
// (JS: `const handler = msg => this.receive(cmd, msg)`).
struct FakeTopicHandler {
mut:
	t   &TransporterFake = unsafe { nil }
	cmd string
}

fn (mut h FakeTopicHandler) handle(data []u8) {
	h.t.receive(h.cmd, data) or { h.t.log_warn('Fake bus delivery error: ${err.msg()}') }
}

// FakeDriver — реализация абстрактных методов транспорта для `TransporterBase`.
struct FakeDriver {
mut:
	t &TransporterFake
}

fn (mut d FakeDriver) connect(error_handler ?TransporterErrorHandler) ! {
	_ = error_handler
	d.t.TransporterBase.on_connected(false)!
}

fn (mut d FakeDriver) disconnect() ! {
	d.t.connected = false
	for sub in d.t.subscriptions {
		d.t.bus.off(sub.id)
	}
	d.t.subscriptions = []FakeSubscriptionRef{}
}

fn (mut d FakeDriver) subscribe(cmd string, node_id string) ! {
	topic := d.t.get_topic_name(cmd, node_id)
	handler := &FakeTopicHandler{
		t:   d.t
		cmd: cmd
	}
	id := d.t.bus.on(topic, handler)
	d.t.subscriptions << FakeSubscriptionRef{
		topic: topic
		id:    id
	}
}

fn (mut d FakeDriver) subscribe_balanced_request(action string) ! {
	_ = action
}

fn (mut d FakeDriver) subscribe_balanced_event(event string, group string) ! {
	_ = event
	_ = group
}

fn (mut d FakeDriver) send(topic string, data []u8, meta Dyn) ! {
	_ = meta
	d.t.bus.emit(topic, data)
}

fn (mut d FakeDriver) publish(packet Packet) ! {
	d.t.publish(packet)!
}

// TransporterFake — fake-транспорт (порт `class FakeTransporter`).
@[heap]
pub struct TransporterFake {
	TransporterBase
pub mut:
	// bus — шина, общая для транспортов одного процесса (JS: `this.bus = global.bus`).
	bus &FakeBus = unsafe { nil }
	// subscriptions — подписки транспорта (JS: `this.subscriptions`).
	subscriptions []FakeSubscriptionRef
	// owns_bus — шина создана самим транспортом (а не передана в опциях).
	owns_bus bool
}

// new_transporter_fake — конструктор (JS: `new FakeTransporter(opts)`).
//
// `hasBuiltInBalancer = true` и `connected = false`, как в оригинале.
pub fn new_transporter_fake(opts ?FakeTransporterOptions) &TransporterFake {
	mut o := FakeTransporterOptions{}
	if x := opts {
		o = x
	}
	mut t := &TransporterFake{
		TransporterBase: *new_transporter_base(none)
	}
	if o.bus == unsafe { nil } {
		t.bus = new_fake_bus()
		t.owns_bus = true
	} else {
		t.bus = o.bus
	}
	t.has_built_in_balancer = true
	t.TransporterBase.driver = &FakeDriver{
		t: t
	}
	return t
}

// new_transporter_fake_with_bus — конструктор с явной общей шиной.
pub fn new_transporter_fake_with_bus(bus &FakeBus) &TransporterFake {
	return new_transporter_fake(FakeTransporterOptions{
		bus: bus
	})
}

// reset — снять подписки и очистить состояние (удобно в тестах).
pub fn (mut t TransporterFake) reset() {
	for sub in t.subscriptions {
		t.bus.off(sub.id)
	}
	t.subscriptions = []FakeSubscriptionRef{}
	t.connected = false
}
