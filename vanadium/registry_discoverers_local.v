module vanadium

// Порт `src/registry/discoverers/local.js` из MoleculerJS v0.15.2.
//
// LocalDiscoverer — встроенный обнаружитель узлов. В JS он почти пустой: всё
// наследует от `BaseDiscoverer` и переопределяет три метода, которые просто
// делегируют транспорту (`transit.discoverNode`, `transit.discoverNodes`,
// `transit.sendNodeInfo` + `transit.tx.makeBalancedSubscriptions`).
//
// Отличия от оригинала, неизбежные в V:
//   * Наследования нет — `DiscovererBase` встроен (embedding). V пробрасывает
//     поля, но не методы, поэтому публичный API базы (`stop`, `beat`,
//     `send_heartbeat`, `on`/`emit`, обработка heartbeat и т.д.) продублирован
//     тонкими обёртками, которые вызывают `d.DiscovererBase.<метод>`.
//   * `Transit`, `ServiceBroker` и `Registry` ещё не портированы, поэтому
//     транспорт задаётся хуками-функциями (`discover_node_fn`,
//     `discover_nodes_fn`, `send_node_info_fn`,
//     `make_balanced_subscriptions_fn`, `get_local_node_info_fn`) — так же, как
//     в `registry_discoverers_base.v`. TODO(port): заменить на `d.transit.*` и
//     `d.broker.get_local_node_info()` после порта transit.v/broker.v.
//   * В JS наличие транспорта проверяется как `if (!this.transit)`; здесь —
//     `has_transit()`: есть ли хотя бы один транспортный хук. Без хуков все три
//     метода — no-op (как `Promise.resolve()` в JS).
//   * `sendLocalNodeInfo(nodeID)` в JS передаёт `nodeID` как `undefined`;
//     в V «не указан» — пустая строка. Она же попадает в `send_node_info_fn`.
//   * В JS унаследованный `heartbeatReceived` вызывает переопределённый
//     `this.discoverNode()`; в V встроенные методы вызывают свою реализацию,
//     поэтому конструктор прокидывает `discover_node` в `hooks.discover_node`
//     базового типа. Иначе `heartbeat_received` на LocalDiscoverer падал бы
//     с «Not implemented».
//   * `disable_balancer` — поле вместо `broker.options.disableBalancer`
//     (брокер не портирован).

// LocalDiscoverer — встроенный (локальный) обнаружитель.
pub struct LocalDiscoverer {
pub mut:
	DiscovererBase
	// discover_node_fn — аналог `transit.discoverNode(nodeID)`.
	discover_node_fn ?fn (node_id string) !
	// discover_nodes_fn — аналог `transit.discoverNodes()`.
	discover_nodes_fn ?fn () !
	// send_node_info_fn — аналог `transit.sendNodeInfo(info, nodeID)`.
	// Пустой `node_id` означает «всем узлам» (в JS `undefined`).
	send_node_info_fn ?fn (info map[string]Dyn, node_id string) !
	// make_balanced_subscriptions_fn — аналог `transit.tx.makeBalancedSubscriptions()`.
	make_balanced_subscriptions_fn ?fn () !
	// get_local_node_info_fn — аналог `broker.getLocalNodeInfo()`.
	get_local_node_info_fn           ?fn () map[string]Dyn
	// disable_balancer — аналог `broker.options.disableBalancer`.
	disable_balancer bool
}

// new_local_discoverer — конструктор `new LocalDiscoverer(opts)`.
pub fn new_local_discoverer(opts DiscovererOpts) &LocalDiscoverer {
	mut d := &LocalDiscoverer{
		DiscovererBase: new_discoverer_base(opts)
	}
	// В JS унаследованный `heartbeatReceived` вызывает переопределённый
	// `this.discoverNode()` через динамическую диспетчеризацию; в V встроенные
	// методы зовут свою реализацию, поэтому прокидываем `discover_node` в хук
	// базового типа. Иначе `heartbeat_received` падал бы с «Not implemented».
	d.hooks.discover_node = fn [d] (node_id string) ! {
		// Захват по значению (указатель) + mutable-копия: `[mut d]` захватил бы
		// ссылку на переменную кадра конструктора, а замыкание живёт дольше.
		mut me := d
		me.discover_node(node_id)!
	}
	return d
}

// init — инициализация реестром (JS `init(registry)` → `super.init(registry)`).
pub fn (mut d LocalDiscoverer) init(registry Dyn) {
	d.DiscovererBase.init(registry)
}

// has_transit — есть ли подключённый транспорт (JS `!!this.transit`).
pub fn (d &LocalDiscoverer) has_transit() bool {
	if _ := d.discover_node_fn {
		return true
	}
	if _ := d.discover_nodes_fn {
		return true
	}
	if _ := d.send_node_info_fn {
		return true
	}
	return false
}

// discover_node — обнаружить новый/старый узел (JS `discoverNode(nodeID)`).
// Без транспорта — no-op, как `Promise.resolve()` в JS.
pub fn (mut d LocalDiscoverer) discover_node(node_id string) ! {
	if !d.has_transit() {
		return
	}
	if f := d.discover_node_fn {
		f(node_id)!
	}
}

// discover_all_nodes — обнаружить все узлы после подключения транспорта
// (JS `discoverAllNodes()` → `transit.discoverNodes()`).
pub fn (mut d LocalDiscoverer) discover_all_nodes() ! {
	if !d.has_transit() {
		return
	}
	if f := d.discover_nodes_fn {
		f()!
	}
}

// send_local_node_info — локальный реестр изменился, уведомить удалённые узлы
// (JS `sendLocalNodeInfo(nodeID)`). Если `node_id` пуст и балансировщик
// выключен, сначала создаются сбалансированные подписки — как в JS.
pub fn (mut d LocalDiscoverer) send_local_node_info(node_id string) ! {
	if !d.has_transit() {
		return
	}

	info := d.local_node_info()

	if node_id == '' && d.disable_balancer {
		if f := d.make_balanced_subscriptions_fn {
			f()!
		}
	}

	if f := d.send_node_info_fn {
		f(info, node_id)!
	}
}

// local_node_info — снимок локального узла для INFO-пакета
// (JS `broker.getLocalNodeInfo()`). Без хука — пустая карта.
fn (d &LocalDiscoverer) local_node_info() map[string]Dyn {
	if f := d.get_local_node_info_fn {
		return f()
	}
	return map[string]Dyn{}
}

// ---- обёртки над унаследованным API DiscovererBase ----

// stop — остановить таймеры и клиенты (JS `stop()`).
pub fn (mut d LocalDiscoverer) stop() {
	d.DiscovererBase.stop()
}

// send_heartbeat — отправить локальный heartbeat (JS `sendHeartbeat()`).
pub fn (mut d LocalDiscoverer) send_heartbeat() ! {
	d.DiscovererBase.send_heartbeat()!
}

// beat — обновить CPU локального узла и отправить heartbeat (JS `beat()`).
pub fn (mut d LocalDiscoverer) beat() ! {
	d.DiscovererBase.beat()!
}

// on — подписаться на локальное событие (в JS `broker.localBus.on`).
pub fn (mut d LocalDiscoverer) on(event string, handler DiscovererHandler) {
	d.DiscovererBase.on(event, handler)
}

// emit — испустить локальное событие (в JS `broker.localBus.emit`).
pub fn (mut d LocalDiscoverer) emit(event string) {
	d.DiscovererBase.emit(event)
}

// heartbeat_received — обработка HEARTBEAT удалённого узла.
pub fn (mut d LocalDiscoverer) heartbeat_received(node_id string, payload map[string]Dyn) ! {
	d.DiscovererBase.heartbeat_received(node_id, payload)!
}

// check_remote_nodes — проверка просроченных heartbeat.
pub fn (mut d LocalDiscoverer) check_remote_nodes() {
	d.DiscovererBase.check_remote_nodes()
}

// check_offline_nodes — удаление давно offline-узлов.
pub fn (mut d LocalDiscoverer) check_offline_nodes() {
	d.DiscovererBase.check_offline_nodes()
}

// start_heartbeat_timers — запуск периодических задач.
pub fn (mut d LocalDiscoverer) start_heartbeat_timers() {
	d.DiscovererBase.start_heartbeat_timers()
}

// stop_heartbeat_timers — остановка периодических задач.
pub fn (mut d LocalDiscoverer) stop_heartbeat_timers() {
	d.DiscovererBase.stop_heartbeat_timers()
}

// disable_heartbeat — выключить встроенный heartbeat (TCP-транспорт).
pub fn (mut d LocalDiscoverer) disable_heartbeat() {
	d.DiscovererBase.disable_heartbeat()
}

// local_node_disconnected — локальный узел отключился (JS `localNodeDisconnected`).
pub fn (mut d LocalDiscoverer) local_node_disconnected() ! {
	d.DiscovererBase.local_node_disconnected()!
}

// remote_node_disconnected — удалённый узел отключился (JS `remoteNodeDisconnected`).
pub fn (mut d LocalDiscoverer) remote_node_disconnected(node_id string, is_unexpected bool) ! {
	d.DiscovererBase.remote_node_disconnected(node_id, is_unexpected)!
}

// process_remote_node_info — обработка INFO удалённого узла.
pub fn (mut d LocalDiscoverer) process_remote_node_info(node_id string, payload map[string]Dyn) ! {
	d.DiscovererBase.process_remote_node_info(node_id, payload)!
}
