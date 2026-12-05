module volfram

// Порт `src/registry/discoverers/base.js` из MoleculerJS v0.15.2.
//
// BaseDiscoverer — абстрактный механизм обнаружения узлов: хранит опции,
// подписывается на события транспорта, гоняет три таймера (heartbeat, проверка
// «просроченных» узлов, удаление давно offline-узлов) и реализует обработку
// входящих HEARTBEAT/INFO/DISCONNECT.
//
// Отличия от оригинала, неизбежные в V:
//   * `Registry`, `ServiceBroker`, `Transit` и `LoggerBase` ещё не портированы
//     (этот файл — уровень 0 плана), поэтому всё общение с ними идёт через
//     `DiscovererHooks`. TODO(port): после порта registry.v/broker.v заменить
//     хуки прямыми вызовами (`registry.nodes`, `broker.transit`, `logger.warn`).
//   * `init(registry)` в JS достаёт брокер/логгер/транзит из реестра; здесь
//     заполняется только `registry`, остальное — через поля и хуки.
//   * В JS подписка на `$transporter.connected`/`$transporter.disconnected`
//     идёт в `broker.localBus`; шина брокера не портирована, поэтому события
//     принимает `emit()` самого DiscovererBase (см. `on`/`emit`).
//   * `setInterval` заменён на `go`-поток с `time.new_timer` и каналом остановки
//     (`stop_heartbeat`): `time.new_ticker` в V 0.5.2 отсутствует.
//   * `Promise` → синхронные методы с `!`.
//   * Добавлено поле `warnings`: `logger.warn` ещё не портирован, поэтому
//     предупреждения складываются в массив (удобно и для тестов).
//     TODO(port): заменить на `logger.warn(...)`.

import rand
import time

// DiscovererHandler — обработчик локального события (аналог слушателя EventEmitter).
pub type DiscovererHandler = fn ()

// DiscovererHooks — точки подключения к ещё не портированным Registry/Transit.
// Все хуки опциональны: без них поведение деградирует до локального (описано в
// комментариях методов).
pub struct DiscovererHooks {
pub mut:
	// nodes — аналог `registry.nodes.toArray()`.
	nodes ?fn () []&Node
	// node — прямой O(1) lookup; если не задан, используется совместимый nodes.
	node ?fn (node_id string) ?&Node
	// disconnect_node — аналог `registry.nodes.disconnected(nodeID, isUnexpected)`.
	disconnect_node ?fn (node_id string, is_unexpected bool) bool
	// delete_node — аналог `registry.nodes.delete(nodeID)`.
	delete_node ?fn (node_id string) bool
	// get_cpu_usage — аналог `broker.getCpuUsage` (Promise → значение).
	get_cpu_usage ?fn () f64
	// send_heartbeat — аналог `transit.sendHeartbeat(localNode)`.
	send_heartbeat ?fn (node &Node) !
	// send_disconnect — аналог `transit.sendDisconnectPacket()`.
	send_disconnect ?fn () !
	// process_node_info — аналог `broker.registry.processNodeInfo(payload)`.
	process_node_info ?fn (payload map[string]Dyn) !
	// discover_node — реализация абстрактного `discoverNode(nodeID)` наследника.
	discover_node ?fn (node_id string) !
	// discover_all_nodes — реализация `discoverAllNodes()` наследника.
	discover_all_nodes ?fn () !
	// send_local_node_info — реализация `sendLocalNodeInfo(nodeID)` наследника.
	send_local_node_info ?fn (node_id string) !
}

// not_implemented_error — аналог `Error("Not implemented")` абстрактных методов JS.
// В актуальном `errors.v` `MoleculerError` уже реализует `IError` (методы
// `msg()`/`code()`), поэтому обёртка не нужна.
fn not_implemented_error(method string) IError {
	return IError(moleculer_error('Not implemented', 500, 'NOT_IMPLEMENTED', {
		'discoverer': Dyn('DiscovererBase')
		'method':     Dyn(method)
	}))
}

// DiscovererOpts — опции обнаружения (аналог `this.opts`).
// Время — в секундах, как в MoleculerJS.
pub struct DiscovererOpts {
pub mut:
	heartbeat_interval            int // 0 — таймеры выключены (в JS null)
	heartbeat_timeout             int
	disable_heartbeat_checks      bool
	disable_offline_node_removing bool
	clean_offline_nodes_timeout   int // по умолчанию 600 с (10 минут)
}

// new_discoverer_opts — применяет умолчания JS-конструктора к переданным опциям.
pub fn new_discoverer_opts(opts DiscovererOpts) DiscovererOpts {
	mut out := opts
	if out.clean_offline_nodes_timeout == 0 {
		out.clean_offline_nodes_timeout = 10 * 60
	}
	return out
}

// DiscovererBase — базовый обнаружитель.
pub struct DiscovererBase {
pub mut:
	opts    DiscovererOpts
	hooks   DiscovererHooks
	registry Dyn // TODO(port): &Registry
	broker   Dyn // TODO(port): &ServiceBroker
	transit  Dyn // TODO(port): &Transit
	logger   Dyn // TODO(port): &LoggerBase
	// local_node — указатель на локальный `Node` (в JS `registry.nodes.localNode`).
	local_node &Node = unsafe { nil }
	// heartbeat_running — запущен ли фоновый поток таймеров.
	heartbeat_running bool
	// hb_jitter_ms — случайная поправка к первому heartbeat (мс).
	// Считается в вызывающем потоке: PRNG `rand` в V потоколокальный, и вызов
	// `rand.intn` из чужого `go`-потока может упасть на непроинициализированном
	// PRNG (`interface method rand__PRNG.u32 not implemented`).
	hb_jitter_ms int
	// stop_heartbeat — канал остановки фонового потока.
	stop_heartbeat chan bool
	// subscribers — подписчики локальных событий (аналог `broker.localBus`).
	subscribers map[string][]DiscovererHandler
	// warnings — предупреждения, пока логгер не портирован.
	warnings []string
}

// new_discoverer_base — конструктор Discoverer.
// `registry`/`broker`/`transit`/`logger` получают заглушку `Dyn(0)`: в V поле
// интерфейсного типа должно быть инициализировано явно. TODO(port): заменить
// на реальные ссылки, когда появятся registry.v/broker.v/transit.v/loggers/.
pub fn new_discoverer_base(opts DiscovererOpts) &DiscovererBase {
	return &DiscovererBase{
		opts:        new_discoverer_opts(opts)
		registry:    Dyn(0)
		broker:      Dyn(0)
		transit:     Dyn(0)
		logger:      Dyn(0)
		subscribers: map[string][]DiscovererHandler{}
		warnings:    []string{}
	}
}

// init — инициализация обнаружителя реестром.
// В JS здесь же берутся broker/logger/transit и heartbeat-настройки из опций
// брокера; TODO(port): сделать это после порта registry.v и broker.v.
pub fn (mut d DiscovererBase) init(registry Dyn) {
	d.registry = registry

	// Если реестр узлов уже доступен через хук, находим локальный узел.
	if d.local_node == unsafe { nil } {
		for node in d.nodes_list() {
			if node.local {
				d.local_node = node
				break
			}
		}
	}

	d.register_moleculer_metrics()
}

// stop — остановить таймеры и клиенты обнаружителя (в JS возвращает Promise).
pub fn (mut d DiscovererBase) stop() {
	d.stop_heartbeat_timers()
}

// register_moleculer_metrics — регистрация метрик Transit.
// TODO(port): метрики (`metrics/`) не портированы, в JS метод тоже пустой.
pub fn (mut d DiscovererBase) register_moleculer_metrics() {}

// start_heartbeat_timers — запуск трёх периодических задач:
// heartbeat, проверка просроченных heartbeat и удаление offline-узлов.
// В JS — три `setInterval(...).unref()`; здесь — один `go`-поток с тремя таймерами.
pub fn (mut d DiscovererBase) start_heartbeat_timers() {
	d.stop_heartbeat_timers()

	if d.opts.heartbeat_interval > 0 {
		// JS: `heartbeatInterval * 1000 + (Math.round(Math.random() * 1000) - 500)`,
		// чтобы heartbeat'ы узлов не приходили одновременно.
		d.hb_jitter_ms = (rand.intn(1001) or { 500 }) - 500
		d.heartbeat_running = true
		d.stop_heartbeat = chan bool{cap: 1}
		go d.heartbeat_loop()
	}
}

// stop_heartbeat_timers — остановка фонового потока таймеров.
pub fn (mut d DiscovererBase) stop_heartbeat_timers() {
	if d.heartbeat_running {
		d.stop_heartbeat <- true
		d.heartbeat_running = false
	}
}

// disable_heartbeat — выключить встроенный heartbeat (используется TCP-транспортом).
pub fn (mut d DiscovererBase) disable_heartbeat() {
	d.opts.heartbeat_interval = 0
	d.stop_heartbeat_timers()
}

// heartbeat_loop — тело фонового потока таймеров.
fn (mut d DiscovererBase) heartbeat_loop() {
	hb_interval := time.Duration(d.opts.heartbeat_interval) * time.second
	jitter := time.Duration(d.hb_jitter_ms) * time.millisecond
	mut hb_timer := time.new_timer(hb_interval + jitter)

	check_interval := if d.opts.heartbeat_timeout > 0 {
		time.Duration(d.opts.heartbeat_timeout) * time.second
	} else {
		// Таймаут не задан — проверка фактически выключена, но таймер нужен
		// для select; час — заведомо больше любого разумного интервала.
		3600 * time.second
	}
	mut check_timer := time.new_timer(check_interval)

	offline_interval := 60 * time.second // JS: 60 * 1000, раз в минуту
	mut offline_timer := time.new_timer(offline_interval)

	defer {
		hb_timer.stop()
		check_timer.stop()
		offline_timer.stop()
	}

	for {
		select {
			_ := <-d.stop_heartbeat {
				return
			}
			_ := <-hb_timer.c {
				hb_timer.stop()
				d.beat() or {}
				hb_timer = time.new_timer(hb_interval)
			}
			_ := <-check_timer.c {
				check_timer.stop()
				d.check_remote_nodes()
				check_timer = time.new_timer(check_interval)
			}
			_ := <-offline_timer.c {
				offline_timer.stop()
				d.check_offline_nodes()
				offline_timer = time.new_timer(offline_interval)
			}
		}
	}
}

// beat — отправить heartbeat: сначала обновить локальный CPU, затем послать пакет.
// В JS: `localNode.updateLocalInfo(broker.getCpuUsage).then(() => sendHeartbeat())`.
pub fn (mut d DiscovererBase) beat() ! {
	if fn_cpu := d.hooks.get_cpu_usage {
		if d.local_node != unsafe { nil } {
			d.local_node.update_local_info(fn_cpu)
		}
	}
	d.send_heartbeat()!
}

// check_remote_nodes — проверить, что от всех удалённых узлов пришёл heartbeat.
// Просроченные узлы помечаются отключёнными (`registry.nodes.disconnected`).
pub fn (mut d DiscovererBase) check_remote_nodes() {
	// В JS таймер проверки создаётся только при заданном `heartbeatTimeout`
	// (`startHeartbeatTimers`), поэтому без таймаута проверки не выполняются.
	if d.opts.disable_heartbeat_checks || d.opts.heartbeat_timeout <= 0 {
		return
	}

	now := node_uptime()
	nodes := d.nodes_list()
	for i in 0 .. nodes.len {
		mut node := nodes[i]
		if node.local || !node.available {
			continue
		}
		if node.last_heartbeat_time == 0 {
			// Первый heartbeat ещё не получен — просто запоминаем время.
			node.last_heartbeat_time = now
			continue
		}

		if now - node.last_heartbeat_time > d.opts.heartbeat_timeout {
			d.log_warn("Heartbeat is not received from '${node.id}' node.")
			d.node_disconnected(node.id, true)
		}
	}
}

// check_offline_nodes — удалить узлы, которые offline дольше cleanOfflineNodesTimeout.
pub fn (mut d DiscovererBase) check_offline_nodes() {
	if d.opts.disable_offline_node_removing || d.opts.clean_offline_nodes_timeout <= 0 {
		return
	}

	now := node_uptime()
	nodes := d.nodes_list()
	for i in 0 .. nodes.len {
		mut node := nodes[i]
		if node.local || node.available {
			continue
		}
		if node.last_heartbeat_time == 0 {
			// Первого heartbeat не было — считаем точкой отсчёта текущее время.
			node.last_heartbeat_time = now
			continue
		}

		if now - node.last_heartbeat_time > d.opts.clean_offline_nodes_timeout {
			d.log_warn("Removing offline '${node.id}' node from registry because it hasn't submitted heartbeat signal for 10 minutes.")
			d.remove_node(node.id)
		}
	}
}

// heartbeat_received — получен HEARTBEAT от удалённого узла.
// Если узел неизвестен, переподключился, сменил `seq` или `instanceID`,
// запрашивается свежий INFO (`discover_node`), иначе обновляется heartbeat-время.
pub fn (mut d DiscovererBase) heartbeat_received(node_id string, payload map[string]Dyn) ! {
	mut found := false
	mut node := &Node(unsafe { nil })
	if lookup := d.hooks.node {
		if n := lookup(node_id) {
			node = n
			found = true
		}
	} else {
		nodes := d.nodes_list()
		for i in 0 .. nodes.len {
			if nodes[i].id == node_id {
				node = nodes[i]
				found = true
				break
			}
		}
	}

	if !found {
		// Неизвестный узел — запросить INFO.
		d.discover_node(node_id)!
		return
	}

	if !node.available {
		// Узел переподключился — запросить свежий INFO.
		d.discover_node(node_id)!
		return
	}

	seq := node_optional_int(payload, 'seq')
	if seq != none && node.seq != (seq or { 0 }) {
		// На удалённом узле изменились сервисы — запросить новый INFO.
		d.discover_node(node_id)!
		return
	}

	instance := node_optional_str(payload, 'instanceID')
	if instance != none && !node.instance_id.starts_with(instance or { '' }) {
		// Узел перезапустился — запросить новый INFO.
		d.discover_node(node_id)!
		return
	}

	node.heartbeat(payload)
}

// process_remote_node_info — обработать INFO от удалённого узла.
pub fn (mut d DiscovererBase) process_remote_node_info(node_id string, payload map[string]Dyn) ! {
	// TODO(port): в JS — `broker.registry.processNodeInfo(payload)`.
	if fn_info := d.hooks.process_node_info {
		fn_info(payload)!
	}
}

// send_heartbeat — отправить локальный heartbeat удалённым узлам.
pub fn (mut d DiscovererBase) send_heartbeat() ! {
	// В JS: `if (!this.transit) return Promise.resolve()`.
	if d.local_node == unsafe { nil } {
		return
	}
	if fn_send := d.hooks.send_heartbeat {
		fn_send(d.local_node)!
	}
	// TODO(port): заменить на `transit.sendHeartbeat(local_node)`.
}

// discover_node — обнаружить новый/старый узел по nodeID.
// В JS абстрактный метод бросает `Error("Not implemented")`.
pub fn (mut d DiscovererBase) discover_node(node_id string) ! {
	if fn_discover := d.hooks.discover_node {
		fn_discover(node_id)!
		return
	}
	return not_implemented_error('discoverNode')
}

// discover_all_nodes — обнаружить все узлы (после подключения транспорта).
pub fn (mut d DiscovererBase) discover_all_nodes() ! {
	if fn_discover := d.hooks.discover_all_nodes {
		fn_discover()!
		return
	}
	return not_implemented_error('discoverAllNodes')
}

// send_local_node_info — локальный реестр изменился, нужно уведомить удалённые узлы.
pub fn (mut d DiscovererBase) send_local_node_info(node_id string) ! {
	if fn_send := d.hooks.send_local_node_info {
		fn_send(node_id)!
		return
	}
	return not_implemented_error('sendLocalNodeInfo')
}

// local_node_disconnected — локальный узел отключился.
pub fn (mut d DiscovererBase) local_node_disconnected() ! {
	// В JS: `if (!this.transit) return Promise.resolve()`.
	if fn_disconnect := d.hooks.send_disconnect {
		fn_disconnect()!
	}
	// TODO(port): заменить на `transit.sendDisconnectPacket()`.
}

// remote_node_disconnected — удалённый узел отключился (пришёл DISCONNECT).
pub fn (mut d DiscovererBase) remote_node_disconnected(node_id string, is_unexpected bool) ! {
	d.node_disconnected(node_id, is_unexpected)
}

// ---- локальная шина событий (замена broker.localBus) ----

// on — подписаться на локальное событие.
pub fn (mut d DiscovererBase) on(event string, handler DiscovererHandler) {
	if d.subscribers.len == 0 {
		d.subscribers = map[string][]DiscovererHandler{}
	}
	d.subscribers[event] << handler
}

// emit — испустить локальное событие.
// События транспорта обрабатываются встроенными обработчиками — в JS их
// регистрирует `init` через `broker.localBus.on(...)`.
pub fn (mut d DiscovererBase) emit(event string) {
	match event {
		'$transporter.connected' {
			d.start_heartbeat_timers()
		}
		'$transporter.disconnected' {
			d.stop_heartbeat_timers()
		}
		else {}
	}

	if handlers := d.subscribers[event] {
		for handler in handlers {
			handler()
		}
	}
}

// ---- внутренние помощники ----

// nodes_list — снимок узлов реестра (в JS `registry.nodes.toArray()`).
fn (d &DiscovererBase) nodes_list() []&Node {
	if fn_nodes := d.hooks.nodes {
		return fn_nodes()
	}
	return []&Node{}
}

// node_disconnected — пометить узел отключённым.
fn (mut d DiscovererBase) node_disconnected(node_id string, is_unexpected bool) {
	if fn_disconnect := d.hooks.disconnect_node {
		fn_disconnect(node_id, is_unexpected)
		return
	}
	// Запасной вариант без Registry: правим узел напрямую.
	nodes := d.nodes_list()
	for i in 0 .. nodes.len {
		mut node := nodes[i]
		if node.id == node_id {
			node.disconnected()
		}
	}
}

// remove_node — удалить узел из реестра.
fn (mut d DiscovererBase) remove_node(node_id string) {
	if fn_delete := d.hooks.delete_node {
		fn_delete(node_id)
		return
	}
	// TODO(port): без Registry удалить узел из каталога нельзя — только пометить.
	nodes := d.nodes_list()
	for i in 0 .. nodes.len {
		mut node := nodes[i]
		if node.id == node_id {
			node.disconnected()
		}
	}
}

// log_warn — предупреждение обнаружителя.
// TODO(port): заменить на `logger.warn(...)` после порта loggers/.
fn (mut d DiscovererBase) log_warn(msg string) {
	d.warnings << msg
}
