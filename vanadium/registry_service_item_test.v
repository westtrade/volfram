module vanadium

// Поведенческие тесты для ServiceItem (порт `src/registry/service-item.js`).

fn service_schema(name string, version string, full_name string) map[string]Dyn {
	return {
		'name':     Dyn(name)
		'version':  Dyn(version)
		'fullName': Dyn(full_name)
		'settings': Dyn(map[string]Dyn{'$noVersionPrefix': Dyn(true)})
		'metadata': Dyn(map[string]Dyn{'owner': Dyn('core')})
	}
}

fn test_service_full_name_joins_version() {
	assert service_full_name_from('users', '2') == '2.users'
	assert service_full_name_from('users', '') == 'users'
}

fn test_new_service_item_reads_schema() {
	n := new_node('node-1')
	item := new_service_item(n, service_schema('users', '2', '2.users'), true)

	assert item.name == 'users'
	assert item.full_name == '2.users'
	assert item.version == '2'
	assert item.local
	assert item.actions.len == 0
	assert item.events.len == 0

	owner := item.metadata['owner'] or { Dyn(0) }
	assert owner is string
	assert owner as string == 'core'
}

fn test_new_service_item_builds_missing_full_name() {
	n := new_node('node-1')
	// В INFO-пакете `fullName` может отсутствовать — имя собирается по правилу Service.
	item := new_service_item(n, {
		'name':    Dyn('posts')
		'version': Dyn('3')
	}, false)

	assert item.full_name == '3.posts'
	assert !item.local

	item_without_version := new_service_item(n, {
		'name': Dyn('posts')
	}, false)
	assert item_without_version.full_name == 'posts'
}

fn test_equals_checks_full_name_and_node() {
	n1 := new_node('node-1')
	n2 := new_node('node-2')
	item := new_service_item(n1, service_schema('users', '2', '2.users'), true)

	assert item.equals('2.users', none)
	assert item.equals('2.users', 'node-1')
	assert !item.equals('2.users', 'node-2')
	assert !item.equals('users', none)

	// Сервис без узла совпадает только по имени.
	orphan := new_service_item(unsafe { nil }, service_schema('users', '2', '2.users'), false)
	assert orphan.equals('2.users', none)
	assert !orphan.equals('2.users', 'node-2')
	_ = n2
}

fn test_update_refreshes_properties() {
	n := new_node('node-1')
	mut item := new_service_item(n, service_schema('users', '2', '2.users'), true)

	item.update({
		'fullName': Dyn('3.users')
		'version':  Dyn('3')
		'settings': Dyn(map[string]Dyn{'maxCallLevel': Dyn(50)})
		'metadata': Dyn(map[string]Dyn{'owner': Dyn('platform')})
	})

	assert item.full_name == '3.users'
	assert item.version == '3'
	level := item.settings['maxCallLevel'] or { Dyn(0) }
	assert level is int
	assert level as int == 50
	owner := item.metadata['owner'] or { Dyn('') }
	assert owner is string
	assert owner as string == 'platform'

	// Имя сервиса update не трогает — в JS его тоже не переписывают.
	assert item.name == 'users'
}

fn test_add_action_and_event_keyed_by_name() {
	n := new_node('node-1')
	mut item := new_service_item(n, service_schema('users', '2', '2.users'), true)

	item.add_action({
		'name': Dyn('find')
	})
	item.add_action({
		'name': Dyn('create')
	})
	item.add_event({
		'name': Dyn('user.created')
	})

	assert item.actions.len == 2
	assert 'find' in item.actions
	assert 'create' in item.actions
	assert item.events.len == 1
	assert 'user.created' in item.events
}
