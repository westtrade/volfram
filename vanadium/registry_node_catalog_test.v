module vanadium

// Тесты для `vanadium/registry_node_catalog.v` (порт `src/registry/node-catalog.js`).
//
// Проверяется поведение, а не только компиляция: регистрация/поиск/удаление,
// локальный узел, фильтры `list`, JSON-снимок, колбэки on_add/on_update/on_remove.
// В JS-тестах вместо колбэков проверяли `broker.broadcastLocal` — здесь его роль
// играют поля-колбэки, поэтому счётчики собираются в `NodeCatalogRecorder`.

struct NodeCatalogRecorder {
mut:
	added   []string
	updated []string
	removed []string
}

fn node_catalog_node(id string) &Node {
	return new_node(id)
}

fn node_catalog_absent(cat &NodeCatalog, id string) bool {
	if _ := cat.get(id) {
		return false
	}
	return true
}

fn test_node_catalog_empty() {
	cat := new_node_catalog()
	assert cat.count() == 0
	assert cat.online_count() == 0
	assert cat.local_node == unsafe { nil }
	assert cat.ids().len == 0
	assert node_catalog_absent(cat, 'node-1')
}

fn test_node_catalog_add_has_get() {
	mut cat := new_node_catalog()
	cat.add('node-1', node_catalog_node('node-1'))
	cat.add('node-2', node_catalog_node('node-2'))

	assert cat.count() == 2
	assert cat.has('node-1')
	assert cat.has('node-2')
	assert !cat.has('node-99')

	if node := cat.get('node-2') {
		assert node.id == 'node-2'
	} else {
		assert false, 'node-2 must exist'
	}
	assert node_catalog_absent(cat, 'node-99')
}

fn test_node_catalog_add_replaces_and_notifies_update() {
	mut rec := &NodeCatalogRecorder{}
	mut cat := new_node_catalog()
	cat.on_add = fn [rec] (n &Node) {
		unsafe {
			rec.added << n.id
		}
	}
	cat.on_update = fn [rec] (n &Node) {
		unsafe {
			rec.updated << n.id
		}
	}

	first := node_catalog_node('node-1')
	mut second := node_catalog_node('node-1')
	second.hostname = 'replaced'
	cat.add('node-1', first)
	cat.add('node-1', second)

	assert cat.count() == 1
	assert rec.added == ['node-1']
	assert rec.updated == ['node-1']
	if node := cat.get('node-1') {
		assert node.hostname == 'replaced'
	} else {
		assert false, 'node-1 must exist'
	}
}

fn test_node_catalog_remove() {
	mut rec := &NodeCatalogRecorder{}
	mut cat := new_node_catalog()
	cat.on_remove = fn [rec] (id string) {
		unsafe {
			rec.removed << id
		}
	}
	cat.add('node-1', node_catalog_node('node-1'))

	assert cat.remove('node-1')
	assert !cat.remove('node-1')
	assert cat.count() == 0
	assert !cat.has('node-1')
	assert rec.removed == ['node-1']
}

fn test_node_catalog_local_node() {
	mut cat := new_node_catalog()
	local := node_catalog_node('local-1')
	cat.add_local_node(local)

	assert cat.is_local_node('local-1')
	assert !cat.is_local_node('node-2')
	assert cat.count() == 1
	if node := cat.get('local-1') {
		assert node.local
	} else {
		assert false, 'local node must exist'
	}
	assert cat.local_node != unsafe { nil }
	assert cat.local_node.id == 'local-1'

	assert cat.remove_local_node()
	assert !cat.is_local_node('local-1')
	assert cat.count() == 0
	assert !cat.remove_local_node()
}

fn test_node_catalog_online_count() {
	mut cat := new_node_catalog()
	mut offline := node_catalog_node('node-off')
	offline.available = false
	cat.add('node-on', node_catalog_node('node-on'))
	cat.add('node-off', offline)

	assert cat.count() == 2
	assert cat.online_count() == 1
}

fn test_node_catalog_list_default() {
	mut cat := new_node_catalog()
	mut node := node_catalog_node('node-1')
	node.hostname = 'host-1'
	node.port = 8080
	node.ip_list = ['10.0.0.1', '10.0.0.2']
	node.seq = 3
	cat.add('node-1', node)

	items := cat.list(NodeCatalogListOptions{})
	assert items.len == 1
	item := items[0]
	assert as_string(item['id']) == 'node-1'
	assert as_string(item['hostname']) == 'host-1'
	assert as_int(item['port']) == 8080
	assert as_int(item['seq']) == 3
	assert as_bool(item['available'])
	assert as_bool(item['local']) == false
	// `rawInfo` не выводится никогда, `services` — только по флагу.
	assert 'rawInfo' !in item
	assert 'services' !in item
	ips := as_array(item['ipList'] or { Dyn(0) })
	assert ips.len == 2
	assert as_string(ips[0]) == '10.0.0.1'
}

fn test_node_catalog_list_only_available() {
	mut cat := new_node_catalog()
	mut offline := node_catalog_node('node-off')
	offline.available = false
	cat.add('node-on', node_catalog_node('node-on'))
	cat.add('node-off', offline)

	items := cat.list(NodeCatalogListOptions{
		only_available: true
	})
	assert items.len == 1
	assert as_string(items[0]['id']) == 'node-on'
}

fn test_node_catalog_list_with_services() {
	mut cat := new_node_catalog()
	mut node := node_catalog_node('node-1')
	mut svc := map[string]Dyn{}
	svc['name'] = Dyn('users')
	node.services << svc
	cat.add('node-1', node)

	items := cat.list(NodeCatalogListOptions{
		with_services: true
	})
	assert items.len == 1
	services := as_array(items[0]['services'] or { Dyn(0) })
	assert services.len == 1
	schema := as_map(services[0])
	assert as_string(schema['name']) == 'users'
}

fn test_node_catalog_to_array_sorted() {
	mut cat := new_node_catalog()
	cat.add('node-b', node_catalog_node('node-b'))
	cat.add('node-a', node_catalog_node('node-a'))

	nodes := cat.to_array()
	assert nodes.len == 2
	// Порядок детерминирован: id отсортированы.
	assert nodes[0].id == 'node-a'
	assert nodes[1].id == 'node-b'
	assert cat.ids() == ['node-a', 'node-b']
}

fn test_node_catalog_to_json() {
	mut cat := new_node_catalog()
	mut node := node_catalog_node('node-1')
	node.hostname = 'host-1'
	node.metadata = map[string]Dyn{}
	node.metadata['region'] = Dyn('eu-west')
	cat.add('node-1', node)

	text := cat.to_json()
	parsed := json_decode_any(text) or {
		assert false, 'to_json must return valid JSON: ${text}'
		return
	}
	if parsed is []Dyn {
		assert parsed.len == 1
		item := as_map(parsed[0])
		assert as_string(item['id']) == 'node-1'
		assert as_string(item['hostname']) == 'host-1'
		metadata := as_map(item['metadata'])
		assert as_string(metadata['region']) == 'eu-west'
	} else {
		assert false, 'to_json must encode an array'
	}
}

fn test_node_catalog_callback_order() {
	mut rec := &NodeCatalogRecorder{}
	mut cat := new_node_catalog()
	cat.on_add = fn [rec] (n &Node) {
		unsafe {
			rec.added << n.id
		}
	}
	cat.on_update = fn [rec] (n &Node) {
		unsafe {
			rec.updated << n.id
		}
	}
	cat.on_remove = fn [rec] (id string) {
		unsafe {
			rec.removed << id
		}
	}

	cat.add('node-1', node_catalog_node('node-1'))
	cat.add('node-1', node_catalog_node('node-1'))
	cat.remove('node-1')

	assert rec.added == ['node-1']
	assert rec.updated == ['node-1']
	assert rec.removed == ['node-1']
}
