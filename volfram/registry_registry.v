module volfram

// Порт `src/registry/registry.js` из MoleculerJS v0.15.2.
//
// Registry — сердце реестра: он держит каталоги узлов/сервисов/действий/событий,
// регистрирует локальные и удалённые сервисы, генерирует INFO-пакеты и считает
// метрики реестра.
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * `service-broker.js` ещё не портирован, поэтому брокер — не объект, а
//     контракт `RegistryBroker`: поля-данные (`nodeID`, `instanceID`, `started`,
//     `metadata`, `options.registry`) плюс необязательные колбэки-швы для того,
//     что в JS вызывается напрямую (`servicesChanged`, `broadcastLocal`,
//     `middlewares.wrapHandler`, `metrics.register/set`, `ServiceFactory
//     .getVersionedFullName`, `transit.removePendingRequestByNodeID`);
//   * логгера нет — сообщения складываются в буферы `infos`, `debugs`,
//     `warnings` (как в остальных файлах пакета);
//   * `processNodeInfo` и `disconnected` в JS живут в `node-catalog.js`, но
//     V-порт каталога их не содержит (см. его TODO(port)), поэтому здесь они
//     реализованы как методы `Registry` (`process_node_info`, `disconnect_node`)
//     поверх `NodeCatalog`;
//   * `localNodeInfoInvalidated` в JS — `false | true | "seq"`; здесь это два
//     поля: `local_node_info_invalidated` и `local_node_info_seq`;
//   * метрики пишутся в `metric_samples` (и, если задан колбэк, в брокер):
//     `metrics/registry.js` не портирован, поэтому проверять значения можно
//     без брокера;
//   * `handler`/`remoteHandler` — функции, а `Dyn` не хранит функции, поэтому
//     в схемы действий/событий они не кладутся; вместо этого вызывается шов
//     `wrap_action_handler` (в JS — `broker.middlewares.wrapHandler`);
//   * порядок обхода действий/событий — по имени, а не порядок вставки, чтобы
//     результат был детерминированным;
//   * `unregister_service(full_name, node_id ?string)`: в JS `nodeID` можно не
//     передавать (берётся `broker.nodeID`), здесь это optional-аргумент;
//   * `create_private_action_endpoint` принимает сервис вторым аргументом: в JS
//     он берётся из `action.service`, но указатель `&ServiceItem` из `Dyn` не
//     достать;
//   * `get_node_info` возвращает `?map[string]Dyn` (в JS — `null`);
//   * `process_node_info` возвращает `?&Node` (в JS — `null` без `sender`).
//
// TODO(port): `createLocalNode` в `node-catalog.js` заполняет `ipList`
// (`getIpList`), `hostname` (`os.hostname`) и `client` (версии Node/Moleculer) —
// этих хелперов в порте нет; поля остаются пустыми.
// TODO(port): `disableBalancer` + `remoteHandler` — см. `register_actions`.
// TODO(port): `broker.getCpuUsage` (`cpu-usage.js`) — см. `get_cpu_usage`.

// RegistryMetricSample — одно значение метрики реестра (расширение порта:
// заменяет вызов `metrics.set` из `metrics/registry.js`, который не портирован).
pub struct RegistryMetricSample {
pub mut:
	name   string
	value  f64
	labels map[string]Dyn
}

// RegistryBroker — контракт брокера для реестра (в JS — сам `ServiceBroker`).
//
// Поля-данные дублируют то, что реестр читает у брокера; колбэки — швы для
// вызовов, которые появятся вместе с `service-broker.js`. Колбэк не задан —
// вызов просто пропускается.
pub struct RegistryBroker {
pub mut:
	node_id     string
	instance_id string
	// started — аналог `broker.started` (влияет на состав INFO-пакета).
	started bool
	// metrics_enabled — аналог `broker.isMetricsEnabled()`.
	metrics_enabled bool
	// has_transit — аналог `!!broker.transit`.
	has_transit bool
	// balancer_disabled — аналог `broker.options.disableBalancer`.
	balancer_disabled bool
	metadata          map[string]Dyn
	// registry_options — аналог `broker.options.registry`.
	registry_options map[string]Dyn

	// services_changed — `broker.servicesChanged(local)`.
	services_changed ?fn (local bool)
	// get_versioned_full_name — `ServiceFactory.getVersionedFullName(name, version)`.
	get_versioned_full_name ?fn (name string, version Dyn) string
	// register_metric — `metrics.register(definition)`.
	register_metric ?fn (definition map[string]Dyn)
	// set_metric — `metrics.set(name, value, labels)`.
	set_metric ?fn (name string, value f64, labels map[string]Dyn)
	// broadcast_local — `broker.broadcastLocal(event, payload, groups, sender)`.
	broadcast_local ?fn (event string, payload map[string]Dyn, groups []string, sender string)
	// wrap_action_handler — `broker.middlewares.wrapHandler(kind, handler, action)`;
	// получает и возвращает схему действия (в JS — саму функцию-handler).
	wrap_action_handler ?fn (kind string, action map[string]Dyn, service &ServiceItem) map[string]Dyn
	// remove_pending_requests — `transit.removePendingRequestByNodeID(nodeID)`.
	remove_pending_requests ?fn (node_id string)
}

// new_registry_broker — контракт брокера с пустыми картами и заданным `nodeID`.
pub fn new_registry_broker(node_id string) RegistryBroker {
	return RegistryBroker{
		node_id:          node_id
		metadata:         map[string]Dyn{}
		registry_options: map[string]Dyn{}
	}
}

// Registry — реестр сервисов, узлов, действий и событий.
pub struct Registry {
pub mut:
	broker RegistryBroker
	// opts — копия `broker.options.registry`.
	opts map[string]Dyn
	// nodes/services/actions/events — каталоги (в JS создаются в конструкторе).
	nodes    &NodeCatalog    = unsafe { nil }
	services &ServiceCatalog = unsafe { nil }
	actions  &ActionCatalog  = unsafe { nil }
	events   &EventCatalog   = unsafe { nil }
	// discoverer — обнаружение узлов (в JS — экземпляр `Discoverers.Base`).
	discoverer DiscovererRef
	// strategy — выбранная стратегия балансировки (в JS — класс-конструктор).
	strategy      EndpointStrategy = .round_robin
	// strategy_name — каноническое имя стратегии для логов (`StrategyFactory.name`).
	strategy_name string
	// prefer_local — аналог `opts.preferLocal`, переносится в списки эндпоинтов.
	prefer_local bool

	// local_node_info_invalidated — аналог `localNodeInfoInvalidated` (true/false).
	local_node_info_invalidated bool
	// local_node_info_seq — аналог значения `"seq"`: при регенерации увеличить
	// `seq` локального узла.
	local_node_info_seq bool

	// infos/debugs/warnings — буферы логгера.
	infos    []string
	debugs   []string
	warnings []string

	// registered_metrics — определения, отданные в `metrics.register`.
	registered_metrics []map[string]Dyn
	// metric_samples — значения, отданные в `metrics.set`.
	metric_samples []RegistryMetricSample
}

// as_dyn — реестр как `Dyn` (для каталогов и обнаружений).
pub fn (r &Registry) as_dyn() Dyn {
	return Dyn(r)
}

// new_registry — конструктор `new Registry(broker)`.
//
// Ошибки: неизвестная стратегия (`INVALID_STRATEGY`) и неизвестное
// обнаружение (`INVALID_DISCOVERER`) — в JS обе бросаются из конструктора.
pub fn new_registry(broker RegistryBroker) !&Registry {
	mut opts := map[string]Dyn{}
	if broker.registry_options.len > 0 {
		opts = broker.registry_options.clone()
	}

	// this.StrategyFactory = Strategies.resolve(this.opts.strategy);
	strategy_raw := opts['strategy'] or { Dyn(0) }
	resolved_strategy := resolve_strategy(strategy_raw) or {
		return IError(invalid_strategy_error(index_value_name(strategy_raw)))
	}
	strategy := registry_strategy_from_value(resolved_strategy.value) or {
		return IError(invalid_strategy_error(index_value_name(strategy_raw)))
	}

	// this.discoverer = Discoverers.resolve(this.opts.discoverer);
	discoverer := resolve_discoverer_ref(opts['discoverer'] or { Dyn(0) })!

	mut r := &Registry{
		broker:        broker
		opts:          opts
		nodes:         new_node_catalog()
		services:      new_service_catalog()
		actions:       new_action_catalog(Dyn(0), Dyn(0), strategy)
		events:        new_event_catalog(Dyn(0), Dyn(0), strategy)
		discoverer:    discoverer
		strategy:      strategy
		strategy_name: registry_strategy_type_name(resolved_strategy.value)
		prefer_local:  as_bool(opts['preferLocal'] or { Dyn(false) })
	}

	// Каталоги создаются раньше, чем известен `&Registry`, поэтому ссылка на
	// реестр проставляется сразу после конструирования.
	handle := r.as_dyn()
	r.actions.registry = handle
	r.events.registry = handle
	// TODO(port): `broker` в каталогах — это `&ServiceBroker`; до его появления
	// эндпоинты получают `Dyn(0)`.
	strategy_opts := map_field(opts, 'strategyOptions')
	r.actions.default_strategy_opts = strategy_opts
	r.events.default_strategy_opts = strategy_opts

	// NodeCatalog.createLocalNode(): узел с id брокера.
	mut local := new_node(broker.node_id)
	local.local = true
	local.instance_id = broker.instance_id
	local.metadata = broker.metadata
	local.seq = 1
	r.nodes.add_local_node(local)

	r.infos << 'Strategy: ${r.strategy_name}'
	r.infos << 'Discoverer: ${r.discoverer.name()}'

	// В JS конструктор сразу регистрирует метрики и публикует их значения.
	r.register_moleculer_metrics()
	r.update_metrics()
	return r
}

// ---- стратегия ----

// registry_strategy_from_value — значение из `opts.strategy` → `EndpointStrategy`.
//
// Строки разбирает `catalog_resolve_strategy` (как `ActionCatalog`); экземпляры
// стратегий различаются по типу, потому что в V нет конструктора-значения.
fn registry_strategy_from_value(v Dyn) ?EndpointStrategy {
	if v is string {
		return catalog_resolve_strategy(v)
	}
	if v is RandomStrategy {
		return .random
	}
	if v is RoundRobinStrategy {
		return .round_robin
	}
	if v is CpuUsageStrategy || v is LatencyStrategy || v is ShardStrategy {
		return .first
	}
	return none
}

// registry_strategy_type_name — имя стратегии для лога (`StrategyFactory.name`).
fn registry_strategy_type_name(v Dyn) string {
	if v is RandomStrategy {
		return 'Random'
	}
	if v is RoundRobinStrategy {
		return 'RoundRobin'
	}
	if v is CpuUsageStrategy {
		return 'CpuUsage'
	}
	if v is LatencyStrategy {
		return 'Latency'
	}
	if v is ShardStrategy {
		return 'Shard'
	}
	if v is string {
		return v as string
	}
	return ''
}

// ---- жизненный цикл ----

// init — `init()`: связать швы обнаружения с реестром и запустить обнаружение.
pub fn (mut r Registry) init() ! {
	r.wire_discoverer_hooks()
	r.discoverer.init(r.as_dyn())
}

// stop — `stop()`: остановить обнаружение.
pub fn (mut r Registry) stop() {
	r.discoverer.stop()
}

// wire_discoverer_hooks — заполняет `DiscovererHooks` замыканиями на реестр.
//
// В JS обнаружение обращается к `registry.nodes`, `registry.processNodeInfo` и
// `broker.transit` напрямую; в V это швы-колбэки.
fn (mut r Registry) wire_discoverer_hooks() {
	handle := r.as_dyn()
	if r.discoverer.local != unsafe { nil } {
		mut d := r.discoverer.local
		d.hooks = registry_wire_hooks(r, d.hooks)
		d.registry = handle
		return
	}
	if r.discoverer.base != unsafe { nil } {
		mut d := r.discoverer.base
		d.hooks = registry_wire_hooks(r, d.hooks)
		d.registry = handle
	}
}

// registry_wire_hooks — собрать `DiscovererHooks`, сохранив те швы, которые уже
// выставил сам обнаружитель (`discoverNode`, `sendHeartbeat` и т.д.).
//
// Хуки собираются ОДНИМ литералом структуры: присваивание замыканий по одному
// полю (`d.hooks.nodes = fn ...`) в V 0.5.2 генерирует битый C —
// `closure__closure_try_destroy((void*)(__field_closure_5))`.
fn registry_wire_hooks(r &Registry, base DiscovererHooks) DiscovererHooks {
	return DiscovererHooks{
		nodes:                fn [r] () []&Node { return r.nodes.to_array() }
		process_node_info:    fn [r] (payload map[string]Dyn) ! { r.process_node_info(payload) or {} }
		disconnect_node:      fn [r] (node_id string, is_unexpected bool) bool { return r.disconnect_node(node_id, is_unexpected) }
		delete_node:          fn [r] (node_id string) bool { return r.nodes.remove(node_id) }
		get_cpu_usage:        fn [r] () f64 { return r.get_cpu_usage() }
		send_heartbeat:       base.send_heartbeat
		send_disconnect:      base.send_disconnect
		discover_node:        base.discover_node
		discover_all_nodes:   base.discover_all_nodes
		send_local_node_info: base.send_local_node_info
	}
}

// get_cpu_usage — аналог `broker.getCpuUsage()`.
//
// TODO(port): `cpu-usage.js` не портирован — средняя загрузка неизвестна,
// поэтому возвращается 0.
pub fn (r &Registry) get_cpu_usage() f64 {
	return 0.0
}

// ---- регистрация локального сервиса ----

// register_local_service — `registerLocalService(svc)`.
//
// Регистрирует сервис локального узла, его действия и события; повторная
// регистрация игнорируется.
pub fn (mut r Registry) register_local_service(svc &ServiceItem) {
	if r.services.has(svc.full_name, r.broker.node_id) {
		return
	}
	local := r.nodes.local_node
	if local == unsafe { nil } {
		r.warnings << "Local node is missing, '${svc.full_name}' service is not registered."
		return
	}

	service := r.services.add(local, registry_service_schema(svc), true)

	if svc.actions.len > 0 {
		r.register_actions(local, service, svc.actions)
	}
	if svc.events.len > 0 {
		r.register_events(local, service, svc.events)
	}

	// this.nodes.localNode.services.push(service);
	mut node := local
	node.services << registry_service_schema(service)

	// this.localNodeInfoInvalidated = "seq";
	r.invalidate_local_node_info(true)

	r.infos << "'${svc.name}' service is registered."
	r.services_changed(true)
	r.update_metrics()
}

// ---- регистрация сервисов удалённого узла ----

// register_services — `registerServices(node, serviceList)`.
//
// Регистрирует/обновляет сервисы из INFO-пакета узла и удаляет те, которых в
// пакете больше нет.
pub fn (mut r Registry) register_services(node &Node, service_list []map[string]Dyn) {
	mut present := map[string]bool{}

	for raw in service_list {
		// Явная поверхностная копия: `clone()` алиасит данные исходной карты.
		mut svc := map[string]Dyn{}
		for key, value in raw {
			svc[key] = value
		}
		if str_field(svc, 'fullName') == '' {
			// svc.fullName = broker.ServiceFactory.getVersionedFullName(name, version)
			svc['fullName'] = Dyn(r.versioned_full_name(str_field(svc, 'name'),
				svc['version'] or { Dyn(0) }))
		}
		full_name := str_field(svc, 'fullName')
		present[full_name] = true

		mut prev_actions := map[string]Dyn{}
		mut prev_events := map[string]Dyn{}
		mut service := unsafe { &ServiceItem(nil) }
		mut is_update := false
		if existing := r.services.get(full_name, node.id) {
			service = existing
			is_update = true
		} else {
			service = r.services.add(node, svc, false)
		}
		if is_update {
			prev_actions = service.actions.clone()
			prev_events = service.events.clone()
			service.update(svc)
		}

		actions := map_field(svc, 'actions')
		if actions.len > 0 {
			r.register_actions(node, service, actions)
		}
		// Удаляем действия, которых не стало в новой схеме.
		for action_name, _ in prev_actions {
			if action_name !in actions {
				r.unregister_action(node, action_name)
			}
		}

		events := map_field(svc, 'events')
		if events.len > 0 {
			r.register_events(node, service, events)
		}
		for event_name, _ in prev_events {
			if event_name !in events {
				r.unregister_event(node, event_name)
			}
		}
	}

	// Удаляем сервисы этого узла, которых нет в новом списке.
	// В JS сравниваются объекты узлов (`service.node != node`); здесь — id.
	mut stale := []&ServiceItem{}
	for service in r.services.services {
		if service.node == unsafe { nil } || service.node.id != node.id {
			continue
		}
		if !present[service.full_name] {
			stale << service
		}
	}
	for service in stale {
		r.unregister_service(service.full_name, node.id)
	}

	r.services_changed(false)
	r.update_metrics()
}

// ---- действия ----

// check_action_visibility — `checkActionVisibility(action, node)`.
pub fn (r &Registry) check_action_visibility(action map[string]Dyn, node &Node) bool {
	visibility := action['visibility'] or { Dyn(0) }
	if visibility is string {
		v := visibility as string
		if v == 'published' || v == 'public' {
			return true
		}
		if v == 'protected' && node.local {
			return true
		}
		return false
	}
	return true
}

// register_actions — `registerActions(node, service, actions)`.
pub fn (mut r Registry) register_actions(node &Node, service &ServiceItem, actions map[string]Dyn) {
	mut names := actions.keys()
	names.sort()
	for name in names {
		raw := actions[name] or { continue }
		action := as_map(raw)
		if !r.check_action_visibility(action, node) {
			continue
		}

		// const serviceAction = { ...action };
		mut service_action := action.clone()

		if node.local {
			service_action = r.wrap_handler('localAction', service_action, service)
		} else if r.broker.has_transit {
			service_action = r.wrap_handler('remoteAction', service_action, service)
		}
		// TODO(port): `broker.options.disableBalancer` + `serviceAction.remoteHandler`
		// (`transit.request.bind`) — fn-значение в `Dyn` не помещается.

		mut list := r.actions.add(node, service, service_action)
		// В JS `preferLocal` живёт в `EndpointList` и читается из `registry.opts`.
		list.prefer_local = r.prefer_local
		// service.addAction(serviceAction)
		// `service` — указатель из каталога; `unsafe` нужен, потому что V не
		// знает, что `ServiceItem` лежит в куче.
		unsafe {
			service.add_action(service_action)
		}
	}
}

// create_private_action_endpoint — `createPrivateActionEndpoint(action)`.
//
// В JS сервис берётся из `action.service`; в V указатель `&ServiceItem` из `Dyn`
// не достать, поэтому он передаётся явно.
pub fn (r &Registry) create_private_action_endpoint(action map[string]Dyn, service &ServiceItem) &ActionEndpoint {
	return new_action_endpoint(r.as_dyn(), Dyn(0), r.nodes.local_node, service, action)
}

// has_service — `hasService(fullName, nodeID)`.
// has_service — `hasService(fullName, nodeID)`; узел не задан — любой
// (`hasService("test")` в JS передаёт `undefined`, а не пустую строку).
pub fn (r &Registry) has_service(full_name string, node_id ?string) bool {
	return r.services.has(full_name, node_id)
}

// get_action_endpoints — `getActionEndpoints(actionName)`.
pub fn (r &Registry) get_action_endpoints(action_name string) ?&EndpointList {
	return r.actions.get(action_name)
}

// get_action_endpoint_by_node_id — `getActionEndpointByNodeId(actionName, nodeID)`.
pub fn (r &Registry) get_action_endpoint_by_node_id(action_name string, node_id string) ?&Endpoint {
	list := r.actions.get(action_name) or { return none }
	return list.get_endpoint_by_node_id(node_id)
}

// ---- удаление ----

// unregister_service — `unregisterService(fullName, nodeID)`.
//
// Без `node_id` используется `broker.nodeID` (в JS `nodeID = nodeID || ...`).
pub fn (mut r Registry) unregister_service(full_name string, node_id ?string) {
	id := node_id or { r.broker.node_id }
	r.services.remove(full_name, id)

	if id == r.broker.node_id {
		// Чистим сервисы локального узла.
		local := r.nodes.local_node
		if local != unsafe { nil } {
			mut kept := []map[string]Dyn{}
			for item in local.services {
				if str_field(item, 'fullName') != full_name {
					kept << item
				}
			}
			mut node := local
			node.services = kept
		}
		r.invalidate_local_node_info(true)
	}
}

// unregister_services_by_node — `unregisterServicesByNode(nodeID)`.
pub fn (mut r Registry) unregister_services_by_node(node_id string) {
	r.services.remove_all_by_node_id(node_id)
}

// unregister_action — `unregisterAction(node, actionName)`.
pub fn (mut r Registry) unregister_action(node &Node, action_name string) {
	r.actions.remove_by_node_id(action_name, node.id)
}

// ---- события ----

// register_events — `registerEvents(node, service, events)`.
pub fn (mut r Registry) register_events(node &Node, service &ServiceItem, events map[string]Dyn) {
	mut names := events.keys()
	names.sort()
	for name in names {
		raw := events[name] or { continue }
		event := as_map(raw)

		// const serviceEvent = { ...event };
		mut service_event := event.clone()

		if node.local {
			service_event = r.wrap_handler('localEvent', service_event, service)
		}

		r.events.add(node, service, service_event)
		// service.addEvent(serviceEvent)
		unsafe {
			service.add_event(service_event)
		}
	}
}

// unregister_event — `unregisterEvent(node, eventName)`.
pub fn (mut r Registry) unregister_event(node &Node, event_name string) {
	r.events.remove_by_node_id(event_name, node.id)
}

// ---- INFO-пакеты ----

// regenerate_local_raw_info — `regenerateLocalRawInfo(incSeq, isStopping)`.
pub fn (mut r Registry) regenerate_local_raw_info(inc_seq bool, is_stopping bool) map[string]Dyn {
	local := r.nodes.local_node
	if local == unsafe { nil } {
		return map[string]Dyn{}
	}
	mut node := local
	if inc_seq {
		node.seq++
	}

	// _.pick(node, ["ipList", "hostname", "instanceID", "client", "config",
	//                "port", "seq", "metadata"])
	mut raw := map[string]Dyn{}
	raw['ipList'] = Dyn(node_catalog_strings(node.ip_list))
	raw['hostname'] = Dyn(node.hostname)
	raw['instanceID'] = Dyn(node.instance_id)
	raw['client'] = Dyn(node.client)
	raw['config'] = Dyn(node.config)
	raw['port'] = Dyn(node.port)
	raw['seq'] = Dyn(node.seq)
	raw['metadata'] = Dyn(node.metadata)

	mut services := []Dyn{}
	if !is_stopping && (r.broker.started || inc_seq) {
		for svc in r.services.get_local_node_services() {
			services << Dyn(svc)
		}
	}
	raw['services'] = Dyn(services)

	// node.rawInfo = utils.safetyObject(rawInfo, this.broker.options)
	safe := as_map(safety_object(Dyn(raw)))
	node.raw_info = safe
	return safe
}

// get_local_node_info — `getLocalNodeInfo(force)`.
pub fn (mut r Registry) get_local_node_info(force bool) map[string]Dyn {
	local := r.nodes.local_node
	if local == unsafe { nil } {
		return map[string]Dyn{}
	}
	if !force && local.raw_info.len > 0 && !r.local_node_info_invalidated {
		return local.raw_info
	}

	inc_seq := r.local_node_info_seq
	res := r.regenerate_local_raw_info(inc_seq, false)
	r.debugs << 'Local Node info regenerated.'
	r.local_node_info_invalidated = false
	r.local_node_info_seq = false
	return res
}

// get_node_info — `getNodeInfo(nodeID)`.
pub fn (mut r Registry) get_node_info(node_id string) ?map[string]Dyn {
	node := r.nodes.get(node_id) or { return none }
	if node.local {
		return r.get_local_node_info(false)
	}
	return node.raw_info
}

// process_node_info — `nodes.processNodeInfo(payload)`.
//
// Обрабатывает INFO-пакет узла: создаёт узел, обновляет его, регистрирует
// сервисы и рассылает локальные события `$node.*`.
//
// Возвращает `none`, если в пакете нет `sender` (в JS — `null` + warn).
pub fn (mut r Registry) process_node_info(payload map[string]Dyn) ?&Node {
	node_id := str_field(payload, 'sender')
	if node_id == '' {
		r.warnings << "Missing 'sender' in processNodeInfo. Skipping..."
		return none
	}

	mut is_new := false
	mut node := new_node(node_id)
	if existing := r.nodes.get(node_id) {
		node = existing
	} else {
		is_new = true
		r.nodes.add(node_id, node)
	}

	mut is_reconnected := false
	if !is_new && !node.available {
		is_reconnected = true
		node.last_heartbeat_time = node_uptime()
		node.connect()
	}

	need_register := node.update(payload, is_reconnected)
	if need_register && ('services' in payload) {
		r.register_services(node, node.services)
	}

	if is_new {
		r.broadcast_local('$node.connected', {
			'node':        Dyn(node)
			'reconnected': Dyn(false)
		}, []string{}, '')
		r.infos << "Node '${node_id}' connected."
		r.update_metrics()
	} else if is_reconnected {
		r.broadcast_local('$node.connected', {
			'node':        Dyn(node)
			'reconnected': Dyn(true)
		}, []string{}, '')
		r.infos << "Node '${node_id}' reconnected."
		r.update_metrics()
	} else {
		r.broadcast_local('$node.updated', {
			'node': Dyn(node)
		}, []string{}, '')
		r.debugs << "Node '${node_id}' updated."
	}
	return node
}

// disconnect_node — `nodes.disconnected(nodeID, isUnexpected)`.
//
// Возвращает `true`, если узел действительно был онлайн и отключён.
pub fn (mut r Registry) disconnect_node(node_id string, is_unexpected bool) bool {
	existing := r.nodes.get(node_id) or { return false }
	if !existing.available {
		return false
	}
	mut node := existing
	node.disconnected()

	r.unregister_services_by_node(node.id)
	r.broadcast_local('$node.disconnected', {
		'node':       Dyn(node)
		'unexpected': Dyn(is_unexpected)
	}, []string{}, '')
	r.services_changed(false)
	r.update_metrics()

	if is_unexpected {
		r.warnings << "Node '${node.id}' disconnected unexpectedly."
	} else {
		r.infos << "Node '${node.id}' disconnected."
	}
	if f := r.broker.remove_pending_requests {
		f(node_id)
	}
	return true
}

// ---- списки ----

// get_node_list — `getNodeList(opts)`.
pub fn (r &Registry) get_node_list(opts NodeCatalogListOptions) []map[string]Dyn {
	return r.nodes.list(opts)
}

// get_service_list — `getServiceList(opts)`.
pub fn (r &Registry) get_service_list(opts ServiceCatalogListOptions) []map[string]Dyn {
	return r.services.list(opts)
}

// get_action_list — `getActionList(opts)`.
pub fn (r &Registry) get_action_list(opts ActionCatalogListOptions) []map[string]Dyn {
	return r.actions.list(opts)
}

// get_event_list — `getEventList(opts)`.
pub fn (r &Registry) get_event_list(opts EventCatalogListOptions) []map[string]Dyn {
	return r.events.list(opts)
}

// get_node_raw_list — `getNodeRawList()`.
pub fn (r &Registry) get_node_raw_list() []map[string]Dyn {
	mut out := []map[string]Dyn{}
	for node in r.nodes.to_array() {
		out << node.raw_info.clone()
	}
	return out
}

// ---- метрики ----

// register_moleculer_metrics — `registerMoleculerMetrics()`.
//
// В JS — `this.metrics.register({...})`; здесь определения складываются в
// `registered_metrics` и, если задан колбэк, уходят в брокер.
pub fn (mut r Registry) register_moleculer_metrics() {
	if !r.broker.metrics_enabled {
		return
	}
	defs := [
		registry_metric_definition(moleculer_registry_nodes_total, 'Number of registered nodes',
			[]),
		registry_metric_definition(moleculer_registry_nodes_online_total, 'Number of online nodes',
			[]),
		registry_metric_definition(moleculer_registry_services_total, 'Number of registered services',
			[]),
		registry_metric_definition(moleculer_registry_service_endpoints_total, 'Number of service endpoints',
			['service']),
		registry_metric_definition(moleculer_registry_actions_total, 'Number of registered actions',
			[]),
		registry_metric_definition(moleculer_registry_action_endpoints_total, 'Number of action endpoints',
			['action']),
		registry_metric_definition(moleculer_registry_events_total, 'Number of registered events',
			[]),
		registry_metric_definition(moleculer_registry_event_endpoints_total, 'Number of event endpoints',
			['event']),
	]
	for def in defs {
		r.registered_metrics << def
		if f := r.broker.register_metric {
			f(def)
		}
	}
}

// update_metrics — `updateMetrics()`.
pub fn (mut r Registry) update_metrics() {
	if !r.broker.metrics_enabled {
		return
	}
	r.set_metric(moleculer_registry_nodes_total, f64(r.nodes.count()), map[string]Dyn{})
	r.set_metric(moleculer_registry_nodes_online_total, f64(r.nodes.online_count()),
		map[string]Dyn{})

	services := r.services.list(ServiceCatalogListOptions{
		grouping: true
	})
	r.set_metric(moleculer_registry_services_total, f64(services.len), map[string]Dyn{})
	for svc in services {
		nodes := as_array(svc['nodes'] or { Dyn(0) })
		r.set_metric(moleculer_registry_service_endpoints_total, f64(nodes.len), {
			'service': svc['fullName'] or { Dyn('') }
		})
	}

	actions := r.actions.list(ActionCatalogListOptions{
		with_endpoints: true
	})
	r.set_metric(moleculer_registry_actions_total, f64(actions.len), map[string]Dyn{})
	for item in actions {
		endpoints := as_array(item['endpoints'] or { Dyn(0) })
		r.set_metric(moleculer_registry_action_endpoints_total, f64(endpoints.len), {
			'action': item['name'] or { Dyn('') }
		})
	}

	events := r.events.list(EventCatalogListOptions{
		with_endpoints: true
	})
	r.set_metric(moleculer_registry_events_total, f64(events.len), map[string]Dyn{})
	for item in events {
		endpoints := as_array(item['endpoints'] or { Dyn(0) })
		r.set_metric(moleculer_registry_event_endpoints_total, f64(endpoints.len), {
			'event': item['name'] or { Dyn('') }
		})
	}
}

// set_metric — `metrics.set(name, value, labels)`.
fn (mut r Registry) set_metric(name string, value f64, labels map[string]Dyn) {
	r.metric_samples << RegistryMetricSample{
		name:   name
		value:  value
		labels: labels
	}
	if f := r.broker.set_metric {
		f(name, value, labels)
	}
}

// registry_metric_definition — описание метрики для `metrics.register`.
fn registry_metric_definition(name string, description string, label_names []string) map[string]Dyn {
	mut labels := []Dyn{}
	for label in label_names {
		labels << Dyn(label)
	}
	mut def := map[string]Dyn{}
	def['name'] = Dyn(name)
	def['type'] = Dyn(metric_type_gauge)
	def['description'] = Dyn(description)
	def['labelNames'] = Dyn(labels)
	return def
}

// ---- внутренние швы ----

// invalidate_local_node_info — `localNodeInfoInvalidated = true | "seq"`.
fn (mut r Registry) invalidate_local_node_info(inc_seq bool) {
	r.local_node_info_invalidated = true
	r.local_node_info_seq = inc_seq
}

// services_changed — `broker.servicesChanged(local)`.
fn (r &Registry) services_changed(local bool) {
	if f := r.broker.services_changed {
		f(local)
	}
}

// broadcast_local — `broker.broadcastLocal(event, payload, groups, sender)`.
fn (r &Registry) broadcast_local(event string, payload map[string]Dyn, groups []string, sender string) {
	if f := r.broker.broadcast_local {
		f(event, payload, groups, sender)
	}
}

// wrap_handler — `broker.middlewares.wrapHandler(kind, handler, action)`.
//
// В V handler-функции в схемах нет, поэтому шов получает и возвращает схему:
// так middleware может, например, добавить поля или подменить метаданные.
fn (r &Registry) wrap_handler(kind string, action map[string]Dyn, service &ServiceItem) map[string]Dyn {
	if f := r.broker.wrap_action_handler {
		return f(kind, action, service)
	}
	return action
}

// versioned_full_name — `ServiceFactory.getVersionedFullName(name, version)`.
fn (r &Registry) versioned_full_name(name string, version Dyn) string {
	if f := r.broker.get_versioned_full_name {
		return f(name, version)
	}
	num := as_int(version)
	if num > 0 {
		return 'v${num}.${name}'
	}
	text := as_string(version)
	if text != '' {
		return '${text}.${name}'
	}
	return name
}

// registry_service_schema — `ServiceItem` → схема сервиса (для каталога/INFO).
fn registry_service_schema(svc &ServiceItem) map[string]Dyn {
	mut m := map[string]Dyn{}
	m['name'] = Dyn(svc.name)
	m['fullName'] = Dyn(svc.full_name)
	m['version'] = svc.version_raw
	m['settings'] = svc.settings_raw
	m['metadata'] = Dyn(svc.metadata)
	m['actions'] = Dyn(svc.actions)
	m['events'] = Dyn(svc.events)
	return m
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &RegistryMetricSample) str() string {
	return 'RegistryMetricSample'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &RegistryBroker) str() string {
	return 'RegistryBroker'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &Registry) str() string {
	return 'Registry'
}
