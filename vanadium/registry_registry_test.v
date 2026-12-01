module vanadium

// Тесты порта `src/registry/registry.js` (vanadium/registry_registry.v):
// конструктор и опции, регистрация локальных и удалённых сервисов, действия и
// события, видимость, INFO-пакеты узлов, отключение узла, списки и метрики.

// Recorder — буфер мест, куда `Registry` отдаёт события и метрики.
@[heap]
struct Recorder {
mut:
	events  []string
	locals  []bool
	defs    []map[string]Dyn
	samples []string
	removed []string
}

fn new_recorder() &Recorder {
	return &Recorder{}
}

// test_broker — контракт брокера с записью вызовов.
fn make_test_broker(rec &Recorder) RegistryBroker {
	mut broker := new_registry_broker('node-1')
	broker.instance_id = 'inst-1'
	broker.started = true
	broker.has_transit = true
	broker.metadata = {
		'region': Dyn('eu')
	}
	broker.services_changed = fn [rec] (local bool) {
		mut target := rec
		target.locals << local
	}
	broker.broadcast_local = fn [rec] (event string, payload map[string]Dyn, groups []string, sender string) {
		mut target := rec
		target.events << event
	}
	broker.register_metric = fn [rec] (definition map[string]Dyn) {
		mut target := rec
		target.defs << definition
	}
	broker.set_metric = fn [rec] (name string, value f64, labels map[string]Dyn) {
		mut target := rec
		target.samples << '${name}=${value}'
	}
	return broker
}

// service_schema — схема сервиса в том виде, в каком её отдаёт Service.toJSON.
fn service_schema(name string, version string, actions map[string]Dyn, events map[string]Dyn) map[string]Dyn {
	mut svc := map[string]Dyn{}
	svc['name'] = Dyn(name)
	svc['version'] = Dyn(version)
	svc['fullName'] = Dyn(service_full_name_from(name, version))
	svc['settings'] = Dyn(map[string]Dyn{})
	svc['metadata'] = Dyn(map[string]Dyn{})
	svc['actions'] = Dyn(actions)
	svc['events'] = Dyn(events)
	return svc
}

fn action_schema(name string) map[string]Dyn {
	mut a := map[string]Dyn{}
	a['name'] = Dyn(name)
	return a
}

fn test_new_registry_creates_catalogs_and_local_node() {
	rec := new_recorder()
	mut r := new_registry(make_test_broker(rec)) or {
		assert false, err.msg()
		return
	}

	assert r.nodes != unsafe { nil }
	assert r.services != unsafe { nil }
	assert r.actions != unsafe { nil }
	assert r.events != unsafe { nil }

	local := r.nodes.local_node
	assert local != unsafe { nil }
	assert local.id == 'node-1'
	assert local.local
	assert local.available
	assert local.instance_id == 'inst-1'
	assert local.seq == 1
	assert r.nodes.count() == 1
	assert r.get_node_list(NodeCatalogListOptions{}).len == 1

	// Логи конструктора: выбранная стратегия и обнаружение.
	assert r.infos.len == 2
	assert r.infos[0] == 'Strategy: RoundRobin'
	assert r.infos[1] == 'Discoverer: Local'
	assert r.strategy == .round_robin
	assert r.strategy_name == 'RoundRobin'
	assert r.discoverer.name() == 'Local'
}

fn test_new_registry_strategy_and_prefer_local_from_options() {
	rec := new_recorder()
	mut broker := make_test_broker(rec)
	broker.registry_options = {
		'strategy':    Dyn('random')
		'preferLocal': Dyn(true)
	}
	mut r := new_registry(broker) or { assert false, err.msg(); return }
	assert r.strategy == .random
	assert r.strategy_name == 'Random'
	assert r.prefer_local
}

fn test_new_registry_invalid_strategy_errors() {
	rec := new_recorder()
	mut broker := make_test_broker(rec)
	broker.registry_options = {
		'strategy': Dyn('fastest')
	}
	new_registry(broker) or {
		assert err.msg() == "Invalid strategy type 'fastest'."
		assert err.code() == 500
		return
	}
	assert false, 'ожидалась ошибка INVALID_STRATEGY'
}

fn test_new_registry_invalid_discoverer_errors() {
	rec := new_recorder()
	mut broker := make_test_broker(rec)
	broker.registry_options = {
		'discoverer': Dyn('consul')
	}
	new_registry(broker) or {
		assert err.msg() == "Invalid Discoverer type 'consul'."
		return
	}
	assert false, 'ожидалась ошибка INVALID_DISCOVERER'
}

fn test_register_local_service_registers_actions_and_events() {
	rec := new_recorder()
	mut r := new_registry(make_test_broker(rec)) or { assert false, err.msg(); return }

	mut actions := map[string]Dyn{}
	actions['users.list'] = Dyn(action_schema('users.list'))
	mut events := map[string]Dyn{}
	mut ev := map[string]Dyn{}
	ev['name'] = Dyn('user.created')
	events['user.created'] = Dyn(ev)

	svc := new_service_item(r.nodes.local_node, service_schema('users', '', actions, events), true)
	r.register_local_service(svc)

	assert r.has_service('users', 'node-1')
	assert r.services.count() == 1
	assert r.actions.count() == 1
	assert r.events.count() == 1

	list := r.get_action_endpoints('users.list') or { assert false, 'нет действия'; return }
	assert list.count() == 1
	assert list.has_local()

	ep := r.get_action_endpoint_by_node_id('users.list', 'node-1') or {
		assert false, 'нет эндпоинта'
		return
	}
	assert ep.local
	assert ep.node.id == 'node-1'

	// Лог регистрации и уведомление брокера.
	assert r.infos.contains("'users' service is registered.")
	assert rec.locals.len == 1
	assert rec.locals[0]
	// `localNodeInfoInvalidated = "seq"`.
	assert r.local_node_info_invalidated
	assert r.local_node_info_seq
}

fn test_register_local_service_is_idempotent() {
	rec := new_recorder()
	mut r := new_registry(make_test_broker(rec)) or { assert false, err.msg(); return }
	mut actions := map[string]Dyn{}
	actions['greet'] = Dyn(action_schema('greet'))
	svc := new_service_item(r.nodes.local_node, service_schema('greeter', '', actions,
		map[string]Dyn{}), true)

	r.register_local_service(svc)
	r.register_local_service(svc)

	// Повторная регистрация игнорируется — как `if (this.services.has(...)) return`.
	assert r.services.count() == 1
	assert r.actions.count() == 1
	assert rec.locals.len == 1
}

fn test_check_action_visibility() {
	rec := new_recorder()
	r := new_registry(make_test_broker(rec)) or { assert false, err.msg(); return }
	local := r.nodes.local_node
	remote := new_node('node-2')

	// Отсутствие visibility считается публичным.
	assert r.check_action_visibility(map[string]Dyn{}, local)
	assert r.check_action_visibility(map[string]Dyn{}, remote)

	mut pub_action := map[string]Dyn{}
	pub_action['visibility'] = Dyn('published')
	assert r.check_action_visibility(pub_action, remote)
	pub_action['visibility'] = Dyn('public')
	assert r.check_action_visibility(pub_action, remote)

	// `protected` виден только локальному узлу.
	mut prot := map[string]Dyn{}
	prot['visibility'] = Dyn('protected')
	assert r.check_action_visibility(prot, local)
	assert !r.check_action_visibility(prot, remote)

	mut priv := map[string]Dyn{}
	priv['visibility'] = Dyn('private')
	assert !r.check_action_visibility(priv, local)
	assert !r.check_action_visibility(priv, remote)
}

fn test_register_services_remote_node_and_updates() {
	rec := new_recorder()
	mut r := new_registry(make_test_broker(rec)) or { assert false, err.msg(); return }
	remote := new_node('node-2')

	mut actions := map[string]Dyn{}
	actions['math.add'] = Dyn(action_schema('math.add'))
	actions['math.sub'] = Dyn(action_schema('math.sub'))
	mut services := []map[string]Dyn{}
	services << service_schema('math', '', actions, map[string]Dyn{})
	r.register_services(remote, services)

	assert r.has_service('math', 'node-2')
	assert r.actions.count() == 2
	assert rec.locals.len == 1
	assert !rec.locals[0] // `servicesChanged(false)` для удалённого узла

	// Новая схема без `math.sub` — действие должно исчезнуть.
	mut actions2 := map[string]Dyn{}
	actions2['math.add'] = Dyn(action_schema('math.add'))
	mut services2 := []map[string]Dyn{}
	services2 << service_schema('math', '', actions2, map[string]Dyn{})
	r.register_services(remote, services2)
	assert r.actions.count() == 1
	if _ := r.get_action_endpoints('math.sub') {
		assert false, 'действие math.sub должно быть удалено'
	}
	if _ := r.get_action_endpoints('math.add') {
	} else {
		assert false, 'действие math.add должно остаться'
	}
}

fn test_register_services_removes_stale_services() {
	rec := new_recorder()
	mut r := new_registry(make_test_broker(rec)) or { assert false, err.msg(); return }
	remote := new_node('node-2')

	mut services := []map[string]Dyn{}
	services << service_schema('a', '', map[string]Dyn{}, map[string]Dyn{})
	services << service_schema('b', '', map[string]Dyn{}, map[string]Dyn{})
	r.register_services(remote, services)
	assert r.services.count() == 2

	// Узел прислал список только с `a` — сервис `b` удаляется.
	mut only_a := []map[string]Dyn{}
	only_a << service_schema('a', '', map[string]Dyn{}, map[string]Dyn{})
	r.register_services(remote, only_a)
	assert r.services.count() == 1
	assert r.has_service('a', 'node-2')
	assert !r.has_service('b', 'node-2')
}

fn test_versioned_service_names() {
	rec := new_recorder()
	mut r := new_registry(make_test_broker(rec)) or { assert false, err.msg(); return }
	remote := new_node('node-2')

	mut services := []map[string]Dyn{}
	mut svc := service_schema('users', 'v2', map[string]Dyn{}, map[string]Dyn{})
	svc['fullName'] = Dyn('') // fullName вычисляет реестр
	services << svc
	r.register_services(remote, services)

	// `getVersionedFullName(name, version)` → `v2.users`.
	assert r.has_service('v2.users', 'node-2')
	assert !r.has_service('users', 'node-2')
}

fn test_unregister_service_and_by_node() {
	rec := new_recorder()
	mut r := new_registry(make_test_broker(rec)) or { assert false, err.msg(); return }

	mut actions := map[string]Dyn{}
	actions['svc.act'] = Dyn(action_schema('svc.act'))
	svc := new_service_item(r.nodes.local_node, service_schema('svc', '', actions,
		map[string]Dyn{}), true)
	r.register_local_service(svc)

	r.unregister_service('svc')
	assert !r.has_service('svc', 'node-1')
	// Локальный узел тоже очищен.
	assert r.nodes.local_node.services.len == 0

	// Удаление всех сервисов узла: сначала регистрируем на двух узлах.
	remote := new_node('node-2')
	mut services := []map[string]Dyn{}
	services << service_schema('x', '', map[string]Dyn{}, map[string]Dyn{})
	r.register_services(remote, services)
	assert r.services.count() == 1

	r.unregister_services_by_node('node-2')
	assert r.services.count() == 0
}

fn test_local_node_info_regeneration() {
	rec := new_recorder()
	mut r := new_registry(make_test_broker(rec)) or { assert false, err.msg(); return }

	info := r.get_local_node_info(false)
	assert as_string(info['instanceID'] or { Dyn('') }) == 'inst-1'
	assert r.debugs.contains('Local Node info regenerated.')

	mut seq_before := r.nodes.local_node.seq
	// Без изменений и без force — тот же объект, регенерации нет.
	info2 := r.get_local_node_info(false)
	assert as_int(info2['seq'] or { Dyn(0) }) == seq_before

	// После регистрации сервиса `localNodeInfoInvalidated = "seq"` — при
	// следующей регенерации seq растёт.
	mut actions := map[string]Dyn{}
	actions['a'] = Dyn(action_schema('a'))
	svc := new_service_item(r.nodes.local_node, service_schema('svc', '', actions,
		map[string]Dyn{}), true)
	r.register_local_service(svc)
	seq_before = r.nodes.local_node.seq
	info3 := r.get_local_node_info(false)
	assert r.nodes.local_node.seq == seq_before + 1
	assert as_int(info3['seq'] or { Dyn(0) }) == seq_before + 1

	// `regenerateLocalRawInfo` возвращает `services` только для живого брокера.
	raw := r.regenerate_local_raw_info(true, false)
	services := as_array(raw['services'] or { Dyn(0) })
	assert services.len == 1

	// При остановке список сервисов пуст.
	mut broker := make_test_broker(rec)
	broker.started = false
	mut r2 := new_registry(broker) or { assert false, err.msg(); return }
	raw2 := r2.regenerate_local_raw_info(false, true)
	assert as_array(raw2['services'] or { Dyn(0) }).len == 0
}

fn test_get_node_info_and_raw_list() {
	rec := new_recorder()
	mut r := new_registry(make_test_broker(rec)) or { assert false, err.msg(); return }

	// Неизвестный узел — `null` в JS, `none` в V.
	if _ := r.get_node_info('missing') {
		assert false, 'неизвестный узел должен давать none'
	}

	// Локальный узел отдаёт свежий INFO.
	info := r.get_node_info('node-1') or { assert false, 'нет узла'; return }
	assert as_string(info['instanceID'] or { Dyn('') }) == 'inst-1'

	remote := new_node('node-2')
	mut raw := map[string]Dyn{}
	raw['sender'] = Dyn('node-2')
	raw['hostname'] = Dyn('host-2')
	r.nodes.add('node-2', remote)
	mut node := remote
	node.update(raw, false)

	info2 := r.get_node_info('node-2') or { assert false, 'нет узла'; return }
	assert as_string(info2['hostname'] or { Dyn('') }) == 'host-2'

	list := r.get_node_raw_list()
	assert list.len == 2
}

fn test_process_node_info_connects_new_node() {
	rec := new_recorder()
	mut r := new_registry(make_test_broker(rec)) or { assert false, err.msg(); return }

	// Без `sender` — предупреждение и `null`/`none`.
	if _ := r.process_node_info(map[string]Dyn{}) {
		assert false, 'без sender узла быть не должно'
	}
	assert r.warnings.contains("Missing 'sender' in processNodeInfo. Skipping...")

	mut payload := map[string]Dyn{}
	payload['sender'] = Dyn('node-2')
	payload['instanceID'] = Dyn('inst-2')
	payload['hostname'] = Dyn('host-2')
	payload['seq'] = Dyn(1)
	mut services := []Dyn{}
	mut svc := service_schema('math', '', map[string]Dyn{}, map[string]Dyn{})
	services << Dyn(svc)
	payload['services'] = Dyn(services)

	node := r.process_node_info(payload) or { assert false, 'узел не создан'; return }
	assert node.id == 'node-2'
	assert r.nodes.count() == 2
	assert r.has_service('math', 'node-2')
	assert rec.events.contains('$node.connected')
	assert r.infos.contains("Node 'node-2' connected.")

	// Повторный INFO без изменений — `$node.updated`.
	mut payload2 := payload.clone()
	payload2['seq'] = Dyn(1)
	r.process_node_info(payload2)
	assert rec.events.contains('$node.updated')
	assert r.debugs.contains("Node 'node-2' updated.")
}

fn test_disconnect_node() {
	rec := new_recorder()
	mut broker := make_test_broker(rec)
	broker.remove_pending_requests = fn [rec] (node_id string) {
		mut target := rec
		target.removed << node_id
	}
	mut r := new_registry(broker) or { assert false, err.msg(); return }

	mut payload := map[string]Dyn{}
	payload['sender'] = Dyn('node-2')
	payload['instanceID'] = Dyn('inst-2')
	payload['seq'] = Dyn(1)
	mut services := []Dyn{}
	services << Dyn(service_schema('math', '', map[string]Dyn{}, map[string]Dyn{}))
	payload['services'] = Dyn(services)
	r.process_node_info(payload)
	assert r.has_service('math', 'node-2')

	assert r.disconnect_node('node-2', true)
	assert !r.has_service('math', 'node-2')
	assert rec.events.contains('$node.disconnected')
	assert r.warnings.contains("Node 'node-2' disconnected unexpectedly.")
	assert rec.removed == ['node-2']

	// Повторное отключение — уже offline, `false`.
	// (`disconnected` в JS возвращает undefined; здесь — признак работы.)
	assert !r.disconnect_node('node-2', true)
	// Неизвестный узел тоже не отключается.
	assert !r.disconnect_node('nope', false)
}

fn test_registry_strategy_variants() {
	rec := new_recorder()
	// Экземпляр стратегии вместо строки.
	rr := new_round_robin_strategy(Dyn(0), Dyn(0), none)
	assert registry_strategy_from_value(Dyn(rr)) or { .first } == .round_robin
	assert registry_strategy_type_name(Dyn(rr)) == 'RoundRobin'
	rand := new_random_strategy(Dyn(0), Dyn(0), none)
	assert registry_strategy_from_value(Dyn(rand)) or { .first } == .random
	assert registry_strategy_type_name(Dyn(rand)) == 'Random'
	assert registry_strategy_from_value(Dyn(0)) == none
	_ = rec
}

fn test_metrics_registration_and_update() {
	rec := new_recorder()
	mut broker := make_test_broker(rec)
	broker.metrics_enabled = true
	mut r := new_registry(broker) or { assert false, err.msg(); return }

	// 8 метрик реестра, как в `registerMoleculerMetrics`.
	assert rec.defs.len == 8
	assert r.registered_metrics.len == 8
	mut names := []string{}
	for d in rec.defs {
		names << as_string(d['name'] or { Dyn('') })
		assert as_string(d['type'] or { Dyn('') }) == metric_type_gauge
	}
	assert names.contains(moleculer_registry_nodes_total)
	assert names.contains(moleculer_registry_actions_total)

	// Значения опубликованы в конструкторе.
	assert rec.samples.len > 0
	mut has_nodes := false
	for s in rec.samples {
		if s.starts_with('${moleculer_registry_nodes_total}=') {
			has_nodes = true
		}
	}
	assert has_nodes

	// Выключенные метрики не регистрируются.
	rec2 := new_recorder()
	mut broker2 := make_test_broker(rec2)
	broker2.metrics_enabled = false
	new_registry(broker2) or { assert false, err.msg() }
	assert rec2.defs.len == 0
	assert rec2.samples.len == 0
}

fn test_lists_and_private_endpoint() {
	rec := new_recorder()
	mut r := new_registry(make_test_broker(rec)) or { assert false, err.msg(); return }

	mut actions := map[string]Dyn{}
	actions['sum'] = Dyn(action_schema('sum'))
	svc := new_service_item(r.nodes.local_node, service_schema('calc', '', actions,
		map[string]Dyn{}), true)
	r.register_local_service(svc)

	acts := r.get_action_list(ActionCatalogListOptions{})
	assert acts.len == 1
	assert as_string(acts[0]['name'] or { Dyn('') }) == 'sum'

	svcs := r.get_service_list(ServiceCatalogListOptions{})
	assert svcs.len == 1

	// Приватное действие не имеет узла-эндпоинта (`createPrivateActionEndpoint`).
	mut private_action := map[string]Dyn{}
	private_action['name'] = Dyn('sum')
	ep := r.create_private_action_endpoint(private_action, svc)
	assert ep.local
	assert ep.service.full_name == 'calc'

	// Списки событий пусты, но вызов работает.
	assert r.get_event_list(EventCatalogListOptions{}).len == 0
}

fn test_registry_init_and_stop_are_safe() {
	rec := new_recorder()
	mut r := new_registry(make_test_broker(rec)) or { assert false, err.msg(); return }
	// Обнаружение Local: init/stop не должны падать без транспорта.
	r.init() or { assert false, 'init: ${err.msg()}'; return }
	r.stop()
	assert r.warnings.len == 0
}
