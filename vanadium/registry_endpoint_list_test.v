module vanadium

// Тесты порта `src/registry/endpoint-list.js`.

fn mk_node(id string, local bool) &Node {
	mut n := new_node(id)
	n.local = local
	return n
}

fn mk_service(node &Node, name string) &ServiceItem {
	return new_service_item(node, {
		'name': Dyn(name)
	}, node.local)
}

fn mk_action(name string) map[string]Dyn {
	return {
		'name': Dyn(name)
	}
}

fn mk_list(name string, kind EndpointListKind, strategy EndpointStrategy) &EndpointList {
	return new_endpoint_list(Dyn(0), Dyn(0), name, 'users', kind, strategy, none)
}

fn endpoint_ids(list []&Endpoint) []string {
	mut out := []string{cap: list.len}
	for ep in list {
		out << ep.id
	}
	return out
}

fn test_new_list_defaults() {
	l := mk_list('create', .action, .round_robin)

	assert l.count() == 0
	assert !l.has_local()
	assert !l.has_available()
	assert !l.internal
	if _ := l.get_first() {
		assert false
	}

	// `$`-префикс делает список служебным (JS: name.startsWith("$")).
	internal := mk_list('$node.services', .action, .first)
	assert internal.internal
}

fn test_add_and_update_existing() {
	mut l := mk_list('create', .action, .first)
	node := mk_node('node-1', false)
	service := mk_service(node, 'users')

	ep := l.add(node, service, mk_action('create'))
	assert l.count() == 1
	assert ep.id == 'node-1'
	assert as_string(l.data_of(ep)['name'] or { Dyn('') }) == 'create'
	assert l.service_of(ep).name == 'users'

	// Повторный add того же узла/сервиса обновляет эндпоинт, а не дублирует.
	service2 := mk_service(node, 'users')
	ep2 := l.add(node, service2, mk_action('create2'))
	assert l.count() == 1
	assert voidptr(ep2) == voidptr(ep)
	assert as_string(l.data_of(ep)['name'] or { Dyn('') }) == 'create2'
	assert voidptr(l.service_of(ep)) == voidptr(service2)

	// Другой сервис того же узла — отдельный эндпоинт.
	node2 := mk_node('node-2', false)
	other := mk_service(node2, 'posts')
	l.add(node2, other, mk_action('create'))
	assert l.count() == 2
}

fn test_local_endpoints() {
	mut l := mk_list('create', .action, .first)
	local_node := mk_node('local', true)
	remote_node := mk_node('remote', false)

	l.add(remote_node, mk_service(remote_node, 'users'), mk_action('create'))
	assert !l.has_local()
	if _ := l.next_local(Dyn(0)) {
		assert false
	}

	ep := l.add(local_node, mk_service(local_node, 'users'), mk_action('create'))
	assert l.has_local()
	assert l.has_available()

	local := l.next_local(Dyn(0)) or {
		assert false
		return
	}
	assert voidptr(local) == voidptr(ep)
	assert local.id == 'local'
}

fn test_next_single_endpoint() {
	mut l := mk_list('create', .action, .first)
	node := mk_node('node-1', false)
	ep := l.add(node, mk_service(node, 'users'), mk_action('create'))

	// Единственный доступный эндпоинт выбирается без стратегии.
	first := l.next(Dyn(0)) or {
		assert false
		return
	}
	assert voidptr(first) == voidptr(ep)

	ep.unavailable()
	if _ := l.next(Dyn(0)) {
		assert false
	}
}

fn test_next_round_robin_cycles() {
	mut l := mk_list('create', .action, .round_robin)
	for i in 1 .. 4 {
		node := mk_node('node-${i}', false)
		l.add(node, mk_service(node, 'users'), mk_action('create'))
	}

	mut picked := []string{}
	for _ in 0 .. 4 {
		ep := l.next(Dyn(0)) or {
			assert false
			return
		}
		picked << ep.id
	}
	assert picked == ['node-1', 'node-2', 'node-3', 'node-1']
}

fn test_next_prefer_local() {
	mut l := mk_list('create', .action, .round_robin)
	l.prefer_local = true

	remote1 := mk_node('remote-1', false)
	remote2 := mk_node('remote-2', false)
	local := mk_node('local', true)
	l.add(remote1, mk_service(remote1, 'users'), mk_action('create'))
	l.add(remote2, mk_service(remote2, 'users'), mk_action('create'))
	l.add(local, mk_service(local, 'users'), mk_action('create'))

	// registry.opts.preferLocal === true: локальный узел выбирается всегда.
	for _ in 0 .. 3 {
		ep := l.next(Dyn(0)) or {
			assert false
			return
		}
		assert ep.id == 'local'
	}
}

fn test_next_internal_list_uses_local() {
	mut l := mk_list('$node.services', .action, .first)
	remote := mk_node('remote', false)
	local := mk_node('local', true)
	l.add(remote, mk_service(remote, 'users'), mk_action('create'))
	l.add(local, mk_service(local, 'users'), mk_action('create'))

	// Служебный список всегда обслуживается локальным узлом.
	ep := l.next(Dyn(0)) or {
		assert false
		return
	}
	assert ep.id == 'local'
}

fn test_has_available_and_lookup_by_node_id() {
	mut l := mk_list('create', .action, .first)
	n1 := mk_node('node-1', false)
	n2 := mk_node('node-2', false)
	ep1 := l.add(n1, mk_service(n1, 'users'), mk_action('create'))
	ep2 := l.add(n2, mk_service(n2, 'users'), mk_action('create'))

	assert l.has_available()
	found := l.get_endpoint_by_node_id('node-2') or {
		assert false
		return
	}
	assert voidptr(found) == voidptr(ep2)
	assert l.has_node_id('node-1')
	assert !l.has_node_id('node-9')

	// Недоступный узел getEndpointByNodeID не возвращает, но hasNodeID — да.
	ep2.unavailable()
	if _ := l.get_endpoint_by_node_id('node-2') {
		assert false
	}
	assert l.has_node_id('node-2')
	assert l.has_available()
	assert voidptr(ep1) != voidptr(ep2)
}

fn test_remove_by_service_and_node() {
	mut l := mk_list('create', .action, .first)
	node := mk_node('node-1', true)
	users := mk_service(node, 'users')
	posts := mk_service(node, 'posts')
	users_ep := l.add(node, users, mk_action('create'))
	l.add(node, posts, mk_action('create'))
	assert l.count() == 2
	assert l.has_local()

	// removeByService: сервис сравнивается по идентичности объекта.
	l.remove_by_service(users)
	assert l.count() == 1
	assert !l.has(users_ep)
	assert l.has_local() // эндпоинт posts того же локального узла остался
	assert l.local_endpoints.len == 1

	l.remove_by_node_id('node-1')
	assert l.count() == 0
	assert !l.has_local()
	assert !l.has_available()
}

fn test_select_invalid_on_empty() {
	mut l := mk_list('create', .action, .first)

	mut got_error := false
	l.select([]&Endpoint{}, Dyn(0)) or {
		got_error = true
		assert err.code() == 500
		assert err.msg() == 'Strategy returned an invalid endpoint.'
	}
	assert got_error
}

fn test_endpoint_name_and_helpers() {
	mut l := mk_list('create', .action, .first)
	node := mk_node('node-1', false)
	service := mk_service(node, 'users')
	ep := l.add(node, service, mk_action('create'))

	// ActionEndpoint: `${nodeID}:${action.name}`.
	assert l.endpoint_name(ep) == 'node-1:create'
	assert l.has(ep)
	assert l.get_endpoints().len == 1
	assert endpoint_ids(l.get_endpoints()) == ['node-1']

	// EventEndpoint имени не задаёт — остаётся nodeID.
	event_list := mk_list('user.created', .event, .first)
	event_node := mk_node('node-2', false)
	event_ep := event_list.add(event_node, mk_service(event_node, 'users'), {
		'name': Dyn('user.created')
	})
	assert event_list.endpoint_name(event_ep) == 'node-2'
}
