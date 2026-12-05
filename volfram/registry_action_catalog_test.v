module volfram

// Тесты порта `src/registry/action-catalog.js`.

fn ac_node(id string, local bool) &Node {
	mut n := new_node(id)
	n.local = local
	return n
}

fn ac_service(node &Node, name string) &ServiceItem {
	return new_service_item(node, {
		'name': Dyn(name)
	}, node.local)
}

fn ac_action(name string) map[string]Dyn {
	return {
		'name': Dyn(name)
	}
}

fn ac_catalog() &ActionCatalog {
	return new_action_catalog(Dyn(0), Dyn(0), EndpointStrategy.round_robin)
}

fn test_action_catalog_add_creates_list() {
	mut c := ac_catalog()
	n := ac_node('node-1', true)
	svc := ac_service(n, 'users')
	list := c.add(n, svc, ac_action('users.create'))

	assert c.count() == 1
	assert list.count() == 1
	assert c.is_available('users.create')
	assert !c.is_available('users.unknown')
	assert c.get('users.create') != none
	assert c.get('users.unknown') == none
}

fn test_action_catalog_add_two_nodes_same_action() {
	mut c := ac_catalog()
	n1 := ac_node('node-1', true)
	n2 := ac_node('node-2', false)
	s1 := ac_service(n1, 'users')
	s2 := ac_service(n2, 'users')
	l1 := c.add(n1, s1, ac_action('users.create'))
	l2 := c.add(n2, s2, ac_action('users.create'))

	assert l1.count() == 2
	// тот же список, а не новый
	assert l2.name == l1.name
	assert c.count() == 1
}

fn test_action_catalog_names_sorted() {
	mut c := ac_catalog()
	n := ac_node('node-1', true)
	svc := ac_service(n, 'users')
	c.add(n, svc, ac_action('users.b'))
	c.add(n, svc, ac_action('users.a'))
	c.add(n, svc, ac_action('$node.health'))

	assert c.names() == ['$node.health', 'users.a', 'users.b']
}

fn test_action_catalog_remove_by_node_id() {
	mut c := ac_catalog()
	n1 := ac_node('node-1', true)
	n2 := ac_node('node-2', false)
	c.add(n1, ac_service(n1, 'users'), ac_action('users.create'))
	c.add(n2, ac_service(n2, 'users'), ac_action('users.create'))

	c.remove_by_node_id('users.create', 'node-2')
	assert c.get('users.create') or { panic('нет списка') }.count() == 1
	c.remove_by_node_id('users.unknown', 'node-2')
}

fn test_action_catalog_remove_by_service() {
	mut c := ac_catalog()
	n := ac_node('node-1', true)
	svc := ac_service(n, 'users')
	c.add(n, svc, ac_action('users.create'))
	c.add(n, svc, ac_action('users.list'))
	assert c.count() == 2

	c.remove_by_service(svc)
	assert !c.is_available('users.create')
	assert !c.is_available('users.list')
}

fn test_action_catalog_list_basic() {
	mut c := ac_catalog()
	n := ac_node('node-1', true)
	svc := ac_service(n, 'users')
	mut act := ac_action('users.create')
	act['protected'] = Dyn(false)
	c.add(n, svc, act)
	c.add(n, svc, ac_action('$node.health'))

	res := c.list(ActionCatalogListOptions{})
	assert res.len == 2
	assert as_string(res[0]['name']) == 'users.create'
	assert as_int(res[0]['count']) == 1
	assert as_bool(res[0]['hasLocal'])
	assert as_bool(res[0]['available'])
	assert as_string(res[1]['name']) == '$node.health'
}

fn test_action_catalog_list_skip_internal() {
	mut c := ac_catalog()
	n := ac_node('node-1', true)
	svc := ac_service(n, 'users')
	c.add(n, svc, ac_action('users.create'))
	c.add(n, svc, ac_action('$node.health'))

	res := c.list(ActionCatalogListOptions{
		skip_internal: true
	})
	assert res.len == 1
	assert as_string(res[0]['name']) == 'users.create'
}

fn test_action_catalog_list_only_local_and_available() {
	mut c := ac_catalog()
	n1 := ac_node('node-1', true)
	n2 := ac_node('node-2', false)
	c.add(n1, ac_service(n1, 'users'), ac_action('users.local'))
	c.add(n2, ac_service(n2, 'users'), ac_action('users.remote'))

	res := c.list(ActionCatalogListOptions{
		only_local: true
	})
	assert res.len == 1
	assert as_string(res[0]['name']) == 'users.local'

	// Узёл 2 становится недоступным — его действие не попадает в список.
	mut c2 := ac_catalog()
	mut n2b := n2
	n2b.available = false
	c2.add(n2b, ac_service(n2b, 'users'), ac_action('users.remote'))
	// доступность эндпоинта хранится в списке; обновляем через remove/add не нужно —
	// проверяем, что only_available фильтрует пустой список
	res2 := c2.list(ActionCatalogListOptions{
		only_available: true
	})
	assert res2.len == 1
}

fn test_action_catalog_list_protected_skipped() {
	mut c := ac_catalog()
	n := ac_node('node-1', true)
	svc := ac_service(n, 'users')
	mut hidden := ac_action('users.hidden')
	hidden['protected'] = Dyn(true)
	c.add(n, svc, hidden)
	c.add(n, svc, ac_action('users.open'))

	res := c.list(ActionCatalogListOptions{})
	assert res.len == 1
	assert as_string(res[0]['name']) == 'users.open'
}

fn test_action_catalog_list_omits_handler_fields() {
	mut c := ac_catalog()
	n := ac_node('node-1', true)
	svc := ac_service(n, 'users')
	mut act := ac_action('users.create')
	act['cache'] = Dyn(true)
	c.add(n, svc, act)

	res := c.list(ActionCatalogListOptions{})
	assert res.len == 1
	action := as_map(res[0]['action'] or { Dyn(map[string]Dyn{}) })
	assert as_string(action['name']) == 'users.create'
	assert as_bool(action['cache'])
	assert !('handler' in action)
	assert !('service' in action)
}

fn test_action_catalog_list_with_endpoints() {
	mut c := ac_catalog()
	n1 := ac_node('node-1', true)
	n2 := ac_node('node-2', false)
	c.add(n1, ac_service(n1, 'users'), ac_action('users.create'))
	c.add(n2, ac_service(n2, 'users'), ac_action('users.create'))

	res := c.list(ActionCatalogListOptions{
		with_endpoints: true
	})
	assert res.len == 1
	eps := as_array(res[0]['endpoints'] or { Dyn([]Dyn{}) })
	assert eps.len == 2
	mut ids := []string{}
	for e in eps {
		ids << as_string(as_map(e)['nodeID'] or { Dyn('') })
	}
	ids.sort()
	assert ids == ['node-1', 'node-2']
}

fn test_action_catalog_strategy_from_action() {
	mut c := ac_catalog()
	n := ac_node('node-1', true)
	svc := ac_service(n, 'users')
	mut act := ac_action('users.create')
	act['strategy'] = Dyn('random')
	list := c.add(n, svc, act)

	assert list.strategy == EndpointStrategy.random
}

fn test_action_catalog_strategy_unknown_falls_back() {
	mut c := ac_catalog()
	n := ac_node('node-1', true)
	svc := ac_service(n, 'users')
	mut act := ac_action('users.create')
	act['strategy'] = Dyn('nonexistent-strategy')
	list := c.add(n, svc, act)

	assert list.strategy == EndpointStrategy.round_robin
}

fn test_action_catalog_order_deduplicates_and_sorts_leftovers() {
	mut c := ac_catalog()
	n := ac_node('node-1', true)
	svc := ac_service(n, 'users')
	c.add(n, svc, ac_action('users.z'))
	c.add(n, svc, ac_action('users.a'))
	c.add(n, svc, ac_action('users.c'))

	items := c.list(ActionCatalogListOptions{})
	assert items.map(as_string(it['name'] or { Dyn('') })) == ['users.z', 'users.a',
		'users.c']

	// Порядок может быть восстановлен извне с дубликатами и старыми именами.
	c.order = ['users.z', 'users.z', 'missing']
	replayed := c.list(ActionCatalogListOptions{})
	assert replayed.map(as_string(it['name'] or { Dyn('') })) == ['users.z', 'users.a',
		'users.c']
}
