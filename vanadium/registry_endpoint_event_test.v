module vanadium

// Тесты порта `src/registry/endpoint-event.js`.

fn event_schema(name string) map[string]Dyn {
	return {
		'name':  Dyn(name)
		'group': Dyn('users')
	}
}

fn event_schema_name(m map[string]Dyn) string {
	return as_string(m['name'] or { Dyn('') })
}

fn test_event_endpoint_new_fields() {
	mut node := new_node('node-7')
	node.local = true
	service := new_service_item(node, {
		'name': Dyn('users')
	}, true)
	event := event_schema('user.created')

	ep := new_event_endpoint(Dyn(0), Dyn(0), node, service, event)

	// JS: this.id = node.id; this.local = node.local; this.service/event.
	assert ep.id == 'node-7'
	assert ep.local
	assert ep.is_available()
	assert voidptr(ep.service) == voidptr(service)
	assert voidptr(ep.node) == voidptr(node)
	assert event_schema_name(ep.event) == 'user.created'
}

fn test_event_endpoint_has_no_name_field() {
	// В отличие от ActionEndpoint, EventEndpoint не добавляет поле `name`
	// (в JS `this.name` остаётся значением базового Endpoint — пустым).
	// В V отсутствие поля проверяется компилятором, поэтому тест фиксирует
	// остальные свойства события.
	node := new_node('node-1')
	service := new_service_item(node, {
		'name': Dyn('users')
	}, false)
	ep := new_event_endpoint(Dyn(0), Dyn(0), node, service, event_schema('user.updated'))

	assert ep.id == 'node-1'
	assert !ep.local
	assert event_schema_name(ep.event) == 'user.updated'
	assert as_string(ep.event['group'] or { Dyn('') }) == 'users'
}

fn test_event_endpoint_update_replaces_event() {
	node := new_node('node-1')
	service := new_service_item(node, {
		'name': Dyn('users')
	}, true)
	mut ep := new_event_endpoint(Dyn(0), Dyn(0), node, service, event_schema('user.created'))

	mut second := event_schema('user.removed')
	ep.update(second)

	assert event_schema_name(ep.event) == 'user.removed'
	// Копия: правка исходной карты не меняет эндпоинт.
	second['name'] = Dyn('patched')
	assert event_schema_name(ep.event) == 'user.removed'
}

fn test_event_endpoint_availability() {
	node := new_node('node-1')
	service := new_service_item(node, {
		'name': Dyn('users')
	}, true)
	mut ep := new_event_endpoint(Dyn(0), Dyn(0), node, service, event_schema('user.created'))

	ep.unavailable()
	assert !ep.is_available()
	ep.available()
	assert ep.is_available()
}
