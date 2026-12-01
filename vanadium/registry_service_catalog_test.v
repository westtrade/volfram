module vanadium

// Тесты для `vanadium/registry_service_catalog.v` (порт `src/registry/service-catalog.js`).
//
// Проверяется поведение: регистрация по (name, version, node), поиск, удаление,
// снимок `list` со всеми флагами (включая grouping и фильтр internal `$`-сервисов),
// локальные сервисы и группы.

fn service_catalog_node(id string) &Node {
	return new_node(id)
}

fn service_catalog_schema(name string, version string) map[string]Dyn {
	mut schema := map[string]Dyn{}
	schema['name'] = Dyn(name)
	schema['version'] = Dyn(version)
	schema['fullName'] = Dyn(service_full_name_from(name, version))
	return schema
}

fn service_catalog_add(mut c ServiceCatalog, node_id string, name string, version string, local bool) &ServiceItem {
	return c.add(service_catalog_node(node_id), service_catalog_schema(name, version), local)
}

// service_catalog_find — элемент снимка по полному имени; пустая карта,
// если такого нет (проверка — `assert v1.len > 0` у вызывающего).
fn service_catalog_find(items []map[string]Dyn, full_name string) map[string]Dyn {
	mut found := map[string]Dyn{}
	for item in items {
		if as_string(item['fullName']) == full_name {
			found = item.clone()
		}
	}
	return found
}

fn test_service_catalog_empty() {
	cat := new_service_catalog()
	assert cat.count() == 0
	assert cat.get_all_services().len == 0
	assert cat.get_local_services().len == 0
	assert cat.list(ServiceCatalogListOptions{}).len == 0
}

fn test_service_catalog_add_has_get() {
	mut cat := new_service_catalog()
	item := service_catalog_add(mut cat, 'node-1', 'users', '1', false)

	assert item.full_name == '1.users'
	assert item.name == 'users'
	assert item.version == '1'
	assert !item.local
	assert item.node.id == 'node-1'
	assert cat.count() == 1
	assert cat.has('1.users', 'node-1')
	assert !cat.has('1.users', 'node-2')
	assert !cat.has('users', 'node-1')

	if found := cat.get('1.users', 'node-1') {
		assert found.node.id == 'node-1'
	} else {
		assert false, '1.users@node-1 must exist'
	}
	if _ := cat.get('1.users', 'node-9') {
		assert false, 'missing node must not resolve'
	}
}

fn test_service_catalog_name_version() {
	mut cat := new_service_catalog()
	service_catalog_add(mut cat, 'node-1', 'users', '1', false)
	service_catalog_add(mut cat, 'node-1', 'users', '2', false)
	service_catalog_add(mut cat, 'node-2', 'users', '1', false)

	assert cat.has_name_version('users', '1', 'node-1')
	assert cat.has_name_version('users', '1', 'node-2')
	assert !cat.has_name_version('users', '3', 'node-1')
	if svc := cat.get_by_name_version('users', '2', 'node-1') {
		assert svc.full_name == '2.users'
	} else {
		assert false, '2.users must exist'
	}
	if _ := cat.get_by_name_version('users', '1', 'node-3') {
		assert false, 'missing node must not resolve'
	}
	// node_id не задан — первый подходящий сервис.
	if any_node := cat.get_by_name_version('users', '1', none) {
		assert any_node.name == 'users'
	} else {
		assert false, 'any node lookup must resolve'
	}
}

fn test_service_catalog_by_name_and_all() {
	mut cat := new_service_catalog()
	service_catalog_add(mut cat, 'node-1', 'users', '1', false)
	service_catalog_add(mut cat, 'node-2', 'users', '2', true)
	service_catalog_add(mut cat, 'node-1', 'posts', '1', false)

	users := cat.get_services_by_name('users', none)
	assert users.len == 2
	users_v1 := cat.get_services_by_name('users', '1')
	assert users_v1.len == 1
	assert users_v1[0].full_name == '1.users'
	assert cat.get_services_by_name('missing', none).len == 0

	assert cat.get_all_services().len == 3
	local := cat.get_local_services()
	assert local.len == 1
	assert local[0].full_name == '2.users'
	assert local[0].local
}

fn test_service_catalog_remove() {
	mut cat := new_service_catalog()
	service_catalog_add(mut cat, 'node-1', 'users', '1', false)
	service_catalog_add(mut cat, 'node-2', 'users', '1', false)
	service_catalog_add(mut cat, 'node-1', 'posts', '1', false)

	// Удаление конкретного (fullName, node).
	assert cat.remove('1.users', 'node-1')
	assert !cat.remove('1.users', 'node-1')
	assert cat.count() == 2
	assert cat.has('1.users', 'node-2')

	// Удаление по name+version без node — первый попавшийся.
	assert cat.remove_by_name_version('users', '1', none)
	assert cat.count() == 1
	assert !cat.remove_by_name_version('users', '1', none)

	// Массовое удаление по узлу.
	service_catalog_add(mut cat, 'node-3', 'mail', '1', false)
	assert cat.remove_all_by_node_id('node-3') == 1
	assert cat.remove_all_by_node_id('node-3') == 0
	assert cat.count() == 1
	assert cat.has('1.posts', 'node-1')
}

fn test_service_catalog_list_default() {
	mut cat := new_service_catalog()
	mut schema := service_catalog_schema('users', '2')
	mut settings := map[string]Dyn{}
	settings['max'] = Dyn(10)
	schema['settings'] = Dyn(settings)
	mut metadata := map[string]Dyn{}
	metadata['owner'] = Dyn('team-a')
	schema['metadata'] = Dyn(metadata)
	cat.add(service_catalog_node('node-1'), schema, false)

	items := cat.list(ServiceCatalogListOptions{})
	assert items.len == 1
	item := items[0]
	assert as_string(item['name']) == 'users'
	assert as_string(item['version']) == '2'
	assert as_string(item['fullName']) == '2.users'
	assert as_string(item['nodeID']) == 'node-1'
	assert as_bool(item['local']) == false
	assert as_bool(item['available'])
	assert 'nodes' !in item
	assert 'actions' !in item
	assert 'events' !in item
	// settings/metadata попадают в снимок как есть.
	assert as_int(as_map(item['settings'])['max']) == 10
	assert as_string(as_map(item['metadata'])['owner']) == 'team-a'
}

fn test_service_catalog_list_grouping() {
	mut cat := new_service_catalog()
	service_catalog_add(mut cat, 'node-1', 'users', '1', false)
	service_catalog_add(mut cat, 'node-2', 'users', '1', false)
	service_catalog_add(mut cat, 'node-3', 'users', '2', false)

	items := cat.list(ServiceCatalogListOptions{
		grouping: true
	})
	assert items.len == 2
	v1 := service_catalog_find(items, '1.users')
	assert v1.len > 0, '1.users must be in grouped list'
	nodes := as_array(v1['nodes'] or { Dyn(0) })
	assert nodes.len == 2
	mut ids := []string{}
	for node in nodes {
		ids << as_string(node)
	}
	ids.sort()
	assert ids == ['node-1', 'node-2']
	assert 'nodeID' !in v1
	// Без grouping — три отдельные записи.
	flat := cat.list(ServiceCatalogListOptions{})
	assert flat.len == 3
}

fn test_service_catalog_list_with_actions_and_events() {
	mut cat := new_service_catalog()
	svc := service_catalog_add(mut cat, 'node-1', 'users', '1', false)

	mut find := map[string]Dyn{}
	find['name'] = Dyn('find')
	find['rest'] = Dyn(true)
	svc.add_action(find)
	mut hidden := map[string]Dyn{}
	hidden['name'] = Dyn('internal')
	hidden['protected'] = Dyn(true)
	svc.add_action(hidden)

	mut handlers := []Dyn{}
	handlers << Dyn('handler-1')
	mut ev := map[string]Dyn{}
	ev['name'] = Dyn('user.created')
	ev['handlers'] = Dyn(handlers)
	svc.add_event(ev)

	items := cat.list(ServiceCatalogListOptions{
		with_actions: true
		with_events:  true
	})
	assert items.len == 1
	item := items[0]

	actions := as_map(item['actions'] or { Dyn(0) })
	assert 'find' in actions
	assert 'internal' !in actions
	find_schema := as_map(actions['find'])
	assert as_bool(find_schema['rest'])
	// handler не должен утекать в снимок.
	assert 'handler' !in find_schema

	events := as_map(item['events'] or { Dyn(0) })
	assert 'user.created' in events
	ev_schema := as_map(events['user.created'])
	// `handlers` в JS не вырезается (omit только handler/remoteHandler/service).
	assert 'handlers' in ev_schema
}

fn test_service_catalog_list_filters() {
	mut cat := new_service_catalog()
	service_catalog_add(mut cat, 'node-1', 'users', '1', true)
	service_catalog_add(mut cat, 'node-2', 'posts', '1', false)
	mut offline := service_catalog_node('node-3')
	offline.available = false
	cat.add(offline, service_catalog_schema('mail', '1'), false)
	// Internal-сервис: имя начинается с `$`.
	service_catalog_add(mut cat, 'node-1', '$node', '', true)

	// only_local.
	local := cat.list(ServiceCatalogListOptions{
		only_local: true
	})
	assert local.len == 2
	for item in local {
		assert as_bool(item['local'])
	}

	// only_available отбрасывает недоступный узел.
	available := cat.list(ServiceCatalogListOptions{
		only_available: true
	})
	assert available.len == 3
	assert !service_catalog_contains(available, '1.mail')

	// skip_internal — opt-in, как в JS: по умолчанию `$`-сервисы остаются.
	all := cat.list(ServiceCatalogListOptions{})
	assert all.len == 4
	assert service_catalog_contains(all, '$node')
	skipped := cat.list(ServiceCatalogListOptions{
		skip_internal: true
	})
	assert skipped.len == 3
	assert !service_catalog_contains(skipped, '$node')
}

fn service_catalog_contains(items []map[string]Dyn, full_name string) bool {
	for item in items {
		if as_string(item['fullName']) == full_name {
			return true
		}
	}
	return false
}

fn test_service_catalog_local_node_services() {
	mut cat := new_service_catalog()
	svc := service_catalog_add(mut cat, 'node-1', 'users', '1', true)
	mut find := map[string]Dyn{}
	find['name'] = Dyn('find')
	svc.add_action(find)
	// Internal-событие локального сервиса остаётся в снимке (как в JS).
	mut handlers := []Dyn{}
	handlers << Dyn('h')
	mut internal_event := map[string]Dyn{}
	internal_event['name'] = Dyn('$services.changed')
	internal_event['handlers'] = Dyn(handlers)
	svc.add_event(internal_event)

	// Удалённый сервис в снимок не попадает.
	service_catalog_add(mut cat, 'node-2', 'posts', '1', false)

	items := cat.get_local_node_services()
	assert items.len == 1
	item := items[0]
	assert as_string(item['fullName']) == '1.users'
	actions := as_map(item['actions'] or { Dyn(0) })
	assert 'find' in actions
	events := as_map(item['events'] or { Dyn(0) })
	assert '$services.changed' in events
}

fn test_service_catalog_groups() {
	mut cat := new_service_catalog()
	service_catalog_add(mut cat, 'node-1', 'users', '1', false)
	service_catalog_add(mut cat, 'node-1', 'posts', '1', false)

	cat.register('group-a', '1.users')
	cat.register('group-a', '1.posts')
	cat.register('group-b', '1.users')

	assert cat.get_group_services('group-a').len == 2
	assert cat.get_group_services('missing').len == 0
	groups := cat.get_service_groups('1.users')
	assert groups.len == 2
	assert 'group-a' in groups
	assert 'group-b' in groups
	assert cat.get_service_groups('1.posts') == ['group-a']

	cat.unregister('group-a', '1.users')
	assert cat.get_group_services('group-a') == ['1.posts']
	assert cat.get_service_groups('1.users') == ['group-b']
	cat.unregister('group-b', '1.users')
	assert cat.get_service_groups('1.users').len == 0
	assert cat.get_service_groups('missing').len == 0
}

fn test_service_catalog_remove_cleans_groups() {
	mut cat := new_service_catalog()
	service_catalog_add(mut cat, 'node-1', 'users', '1', false)
	cat.register('group-a', '1.users')
	assert cat.get_service_groups('1.users') == ['group-a']

	assert cat.remove('1.users', 'node-1')
	assert cat.get_service_groups('1.users').len == 0
	assert cat.get_group_services('group-a').len == 0

	// remove_all_by_node_id тоже чистит группы.
	service_catalog_add(mut cat, 'node-2', 'posts', '1', false)
	cat.register('group-b', '1.posts')
	assert cat.remove_all_by_node_id('node-2') == 1
	assert cat.get_service_groups('1.posts').len == 0
}
