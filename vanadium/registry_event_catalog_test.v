module vanadium

// Тесты порта `src/registry/event-catalog.js`.

fn ec_node(id string, local bool) &Node {
	mut n := new_node(id)
	n.local = local
	return n
}

fn ec_service(node &Node, name string) &ServiceItem {
	return new_service_item(node, {
		'name': Dyn(name)
	}, node.local)
}

fn ec_event(name string, group string) map[string]Dyn {
	mut e := map[string]Dyn{}
	e['name'] = Dyn(name)
	if group != '' {
		e['group'] = Dyn(group)
	}
	return e
}

fn ec_catalog() &EventCatalog {
	return new_event_catalog(Dyn(0), Dyn(0), EndpointStrategy.round_robin)
}

fn test_event_catalog_add_default_group_is_service_name() {
	mut c := ec_catalog()
	n := ec_node('node-1', true)
	svc := ec_service(n, 'users')
	list := c.add(n, svc, ec_event('user.created', ''))

	assert list.group == 'users'
	assert list.name == 'user.created'
	assert c.count() == 1
	assert list.count() == 1
}

fn test_event_catalog_add_explicit_group() {
	mut c := ec_catalog()
	n := ec_node('node-1', true)
	svc := ec_service(n, 'users')
	list := c.add(n, svc, ec_event('user.created', 'audit'))

	assert list.group == 'audit'
	assert c.get('user.created', 'audit') != none
	assert c.get('user.created', 'users') == none
}

fn test_event_catalog_same_name_different_groups_two_lists() {
	mut c := ec_catalog()
	n := ec_node('node-1', true)
	svc := ec_service(n, 'users')
	c.add(n, svc, ec_event('user.created', 'g1'))
	c.add(n, svc, ec_event('user.created', 'g2'))

	assert c.count() == 2
	assert c.groups_for('user.created') == ['g1', 'g2']
}

fn test_event_catalog_groups_for_wildcard() {
	// Направление как в JS `match(text, pattern)`: конкретное имя события
	// ищется среди ЗАРЕГИСТРИРОВАННЫХ масок (`list.name` — шаблон).
	mut c := ec_catalog()
	n := ec_node('node-1', true)
	svc := ec_service(n, 'users')
	c.add(n, svc, ec_event('user.*', 'g1'))
	c.add(n, svc, ec_event('user.updated', 'g2'))
	c.add(n, svc, ec_event('**', 'g3'))

	assert c.groups_for('user.created') == ['g1', 'g3']
	assert c.groups_for('user.updated') == ['g1', 'g2', 'g3']
	assert c.groups_for('order.created') == ['g3']

	// Отдельный каталог без `**`, иначе шаблон «всё» перекрывает отрицание.
	mut c2 := ec_catalog()
	c2.add(n, svc, ec_event('user.*', 'g1'))
	assert c2.groups_for('nothing') == []
}

fn test_event_catalog_all_endpoints() {
	mut c := ec_catalog()
	n1 := ec_node('node-1', true)
	n2 := ec_node('node-2', false)
	c.add(n1, ec_service(n1, 'users'), ec_event('user.created', 'g1'))
	c.add(n2, ec_service(n2, 'users'), ec_event('user.created', 'g1'))

	eps := c.all_endpoints('user.created', [])
	assert eps.len == 2
	mut ids := []string{}
	for ep in eps {
		ids << ep.id
	}
	ids.sort()
	assert ids == ['node-1', 'node-2']

	// фильтр по группе
	assert c.all_endpoints('user.created', ['other']).len == 0
	assert c.all_endpoints('user.created', ['g1']).len == 2
}

fn test_event_catalog_all_endpoints_dedup_by_id() {
	mut c := ec_catalog()
	n1 := ec_node('node-1', true)
	c.add(n1, ec_service(n1, 'users'), ec_event('user.created', 'g1'))
	c.add(n1, ec_service(n1, 'users'), ec_event('user.created', 'g2'))

	// один и тот же узел в двух группах — в результате один эндпоинт
	assert c.all_endpoints('user.created', []).len == 1
}

fn test_event_catalog_balanced_endpoints() {
	mut c := ec_catalog()
	n1 := ec_node('node-1', true)
	c.add(n1, ec_service(n1, 'users'), ec_event('user.created', 'g1'))

	res := c.get_balanced_endpoints('user.created', [], Dyn(0))
	assert res.len == 1
	assert res[0].group == 'g1'
	assert res[0].endpoint.id == 'node-1'

	assert c.get_balanced_endpoints('unknown', [], Dyn(0)).len == 0
	assert c.get_balanced_endpoints('user.created', ['nope'], Dyn(0)).len == 0
}

fn test_event_catalog_balanced_endpoints_wildcard() {
	// Как и `groups_for`, маска берётся из зарегистрированного имени.
	mut c := ec_catalog()
	n := ec_node('node-1', true)
	svc := ec_service(n, 'users')
	c.add(n, svc, ec_event('user.*', 'g1'))
	c.add(n, svc, ec_event('user.updated', 'g2'))

	res := c.get_balanced_endpoints('user.created', [], Dyn(0))
	assert res.len == 1
	assert res[0].group == 'g1'

	res2 := c.get_balanced_endpoints('user.updated', [], Dyn(0))
	assert res2.len == 2
}

fn test_event_catalog_remove_by_node_id() {
	mut c := ec_catalog()
	n1 := ec_node('node-1', true)
	n2 := ec_node('node-2', false)
	c.add(n1, ec_service(n1, 'users'), ec_event('user.created', 'g1'))
	c.add(n2, ec_service(n2, 'users'), ec_event('user.created', 'g1'))

	c.remove_by_node_id('user.created', 'node-2')
	assert c.get('user.created', 'g1') or { panic('нет списка') }.count() == 1
	c.remove_by_node_id('unknown', 'node-2')
}

fn test_event_catalog_remove_by_service() {
	mut c := ec_catalog()
	n := ec_node('node-1', true)
	svc := ec_service(n, 'users')
	c.add(n, svc, ec_event('user.created', 'g1'))
	c.add(n, svc, ec_event('user.updated', 'g2'))

	c.remove_by_service(svc)
	assert c.get('user.created', 'g1') or { panic('нет списка') }.count() == 0
	assert c.get('user.updated', 'g2') or { panic('нет списка') }.count() == 0
}

fn test_event_catalog_list() {
	mut c := ec_catalog()
	n := ec_node('node-1', true)
	svc := ec_service(n, 'users')
	c.add(n, svc, ec_event('user.created', 'g1'))
	c.add(n, svc, ec_event('user.updated', 'g2'))

	res := c.list(EventCatalogListOptions{})
	assert res.len == 2
	assert as_string(res[0]['name']) == 'user.created'
	assert as_string(res[0]['group']) == 'g1'
	assert as_int(res[0]['count']) == 1
	assert as_bool(res[0]['hasLocal'])
	assert as_bool(res[0]['available'])
}

fn test_event_catalog_list_with_endpoints() {
	mut c := ec_catalog()
	n := ec_node('node-1', true)
	c.add(n, ec_service(n, 'users'), ec_event('user.created', 'g1'))

	res := c.list(EventCatalogListOptions{
		with_endpoints: true
	})
	assert res.len == 1
	eps := as_array(res[0]['endpoints'] or { Dyn([]Dyn{}) })
	assert eps.len == 1
	assert as_string(as_map(eps[0])['nodeID'] or { Dyn('') }) == 'node-1'
}

fn test_event_catalog_list_skip_internal_and_local() {
	mut c := ec_catalog()
	n1 := ec_node('node-1', true)
	n2 := ec_node('node-2', false)
	c.add(n1, ec_service(n1, 'users'), ec_event('$internal.event', 'g1'))
	c.add(n2, ec_service(n2, 'users'), ec_event('remote.event', 'g2'))

	res := c.list(EventCatalogListOptions{
		skip_internal: true
	})
	assert res.len == 1
	assert as_string(res[0]['name']) == 'remote.event'

	res_local := c.list(EventCatalogListOptions{
		only_local: true
	})
	assert res_local.len == 1
	assert as_string(res_local[0]['name']) == '$internal.event'
}

fn test_event_catalog_emit_local_services_single() {
	mut c := ec_catalog()
	n := ec_node('node-1', true)
	svc := ec_service(n, 'users')
	list := c.add(n, svc, ec_event('user.created', 'g1'))
	eps := list.get_endpoints()
	// Захват `[mut arr]` в V 0.5.2 не сохраняет мутации — используем heap-рекордер.
	rec := &EcRecorder{}
	c.set_handler(list, eps[0], fn [rec] (ctx &Context) !AnyValue {
		unsafe {
			rec.items << ctx.event_name
		}
		return any_value(Dyn('ok'))
	})

	mut ctx := new_context(none, none)
	ctx.event_name = 'user.created'
	ctx.event_type = 'emit'
	ctx.node_id = 'node-1'
	assert c.emit_local_services(&ctx)!
	assert rec.items == ['user.created']
}

fn test_event_catalog_emit_local_services_broadcast() {
	mut c := ec_catalog()
	n := ec_node('node-1', true)
	svc := ec_service(n, 'users')
	list := c.add(n, svc, ec_event('user.created', 'g1'))
	eps := list.get_endpoints()
	rec := &EcCounter{}
	c.set_handler(list, eps[0], fn [rec] (ctx &Context) !AnyValue {
		unsafe {
			rec.n++
		}
		return any_value(Dyn('ok'))
	})

	mut ctx := new_context(none, none)
	ctx.event_name = 'user.created'
	ctx.event_type = 'broadcast'
	assert c.emit_local_services(&ctx)!
	assert rec.n == 1
}

fn test_event_catalog_emit_local_services_group_filter() {
	mut c := ec_catalog()
	n := ec_node('node-1', true)
	svc := ec_service(n, 'users')
	l1 := c.add(n, svc, ec_event('user.created', 'g1'))
	l2 := c.add(n, svc, ec_event('user.created', 'g2'))
	rec := &EcRecorder{}
	c.set_handler(l1, l1.get_endpoints()[0], fn [rec] (ctx &Context) !AnyValue {
		unsafe {
			rec.items << 'g1'
		}
		return any_value(Dyn('ok'))
	})
	c.set_handler(l2, l2.get_endpoints()[0], fn [rec] (ctx &Context) !AnyValue {
		unsafe {
			rec.items << 'g2'
		}
		return any_value(Dyn('ok'))
	})

	mut ctx := new_context(none, none)
	ctx.event_name = 'user.created'
	ctx.event_type = 'broadcast'
	ctx.event_groups = ['g2']
	assert c.emit_local_services(&ctx)!
	assert rec.items == ['g2']
}

fn test_event_catalog_emit_local_services_propagates_error() {
	mut c := ec_catalog()
	n := ec_node('node-1', true)
	svc := ec_service(n, 'users')
	list := c.add(n, svc, ec_event('user.created', 'g1'))
	c.set_handler(list, list.get_endpoints()[0], fn (ctx &Context) !AnyValue {
		return IError(moleculer_error('boom', 500, 'TEST', map[string]Dyn{}))
	})

	mut ctx := new_context(none, none)
	ctx.event_name = 'user.created'
	ctx.event_type = 'emit'
	if _ := c.emit_local_services(&ctx) {
		assert false, 'ожидалась ошибка обработчика'
	} else {
		assert true
	}
}

// EcRecorder — heap-рекордер для замыканий: захват `[mut arr]` в V 0.5.2
// не сохраняет мутации, а указатель на структуру, захваченный по значению, — да.
struct EcRecorder {
mut:
	items []string
}

// EcCounter — то же для счётчика.
struct EcCounter {
mut:
	n int
}
