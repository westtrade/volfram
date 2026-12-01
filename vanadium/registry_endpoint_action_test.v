module vanadium

// Тесты порта `src/registry/endpoint-action.js`.

// action_name_of — имя действия из схемы (в JS `action.name`).
fn action_name_of(m map[string]Dyn) string {
	return as_string(m['name'] or { Dyn('') })
}

fn action_schema(name string) map[string]Dyn {
	return {
		'name':   Dyn(name)
		'params': Dyn(map[string]Dyn{})
	}
}

fn test_action_endpoint_new_fields() {
	mut node := new_node('node-1')
	node.local = true
	service := new_service_item(node, {
		'name': Dyn('users')
	}, true)
	action := action_schema('create')

	ep := new_action_endpoint(Dyn(0), Dyn(0), node, service, action)

	// JS: this.id = node.id; this.local = node.local; this.name = `${id}:${action.name}`
	assert ep.id == 'node-1'
	assert ep.local
	assert ep.is_available()
	assert ep.name == 'node-1:create'
	assert voidptr(ep.service) == voidptr(service)
	assert voidptr(ep.node) == voidptr(node)
	// Схема действия скопирована.
	assert action_name_of(ep.action) == 'create'
}

fn test_action_endpoint_name_uses_action_name() {
	node := new_node('node-42')
	service := new_service_item(node, {
		'name': Dyn('posts')
	}, false)
	ep := new_action_endpoint(Dyn(0), Dyn(0), node, service, action_schema('list'))

	assert ep.name == 'node-42:list'
	assert !ep.local
}

fn test_action_endpoint_update_replaces_action() {
	node := new_node('node-1')
	service := new_service_item(node, {
		'name': Dyn('users')
	}, true)
	first := action_schema('create')
	mut ep := new_action_endpoint(Dyn(0), Dyn(0), node, service, first)

	mut second := action_schema('remove')
	ep.update(second)

	// JS: this.action = action.
	assert action_name_of(ep.action) == 'remove'
	// Копия: изменение исходной карты не влияет на эндпоинт.
	second['name'] = Dyn('patched')
	assert action_name_of(ep.action) == 'remove'
	// Имя при этом не пересчитывается — как в JS (`update` меняет только action).
	assert ep.name == 'node-1:create'
}

fn test_action_endpoint_availability() {
	node := new_node('node-1')
	service := new_service_item(node, {
		'name': Dyn('users')
	}, true)
	mut ep := new_action_endpoint(Dyn(0), Dyn(0), node, service, action_schema('create'))

	assert ep.is_available()
	ep.unavailable()
	assert !ep.is_available()
	ep.available()
	assert ep.is_available()

	// JS `destroy()` базового Endpoint пустой — доступность не меняется.
	ep.destroy()
	assert ep.is_available()
}

fn test_action_endpoint_service_is_shared() {
	node := new_node('node-1')
	service := new_service_item(node, {
		'name': Dyn('users')
		'version': Dyn('2')
	}, true)
	ep := new_action_endpoint(Dyn(0), Dyn(0), node, service, action_schema('create'))

	// service не копируется: в JS `this.service = service`.
	assert ep.service.full_name == '2.users'
	assert voidptr(ep.service.node) == voidptr(node)
}
