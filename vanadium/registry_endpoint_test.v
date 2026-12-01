module vanadium

// Поведенческие тесты для Endpoint (порт `src/registry/endpoint.js`).

fn endpoint_node(id string, local bool) &Node {
	mut n := new_node(id)
	n.local = local
	return n
}

fn test_new_endpoint_copies_node_fields() {
	n := endpoint_node('node-1', true)
	ep := new_endpoint(Dyn(0), Dyn(0), n)

	assert ep.id == 'node-1'
	assert ep.node.id == n.id
	assert ep.local
	assert ep.state
	assert ep.is_available()
}

fn test_available_and_unavailable_change_state() {
	mut n := endpoint_node('node-1', false)
	mut ep := new_endpoint(Dyn(0), Dyn(0), n)
	assert ep.local == false

	ep.unavailable()
	assert !ep.state
	assert !ep.is_available()

	ep.available()
	assert ep.state
	assert ep.is_available()
}

fn test_next_action_first_returns_first_available() {
	mut n1 := endpoint_node('node-1', false)
	mut n2 := endpoint_node('node-2', false)
	mut e1 := new_endpoint(Dyn(0), Dyn(0), n1)
	mut e2 := new_endpoint(Dyn(0), Dyn(0), n2)
	mut cursor := new_endpoint(Dyn(0), Dyn(0), n1)
	candidates := [e1, e2]

	picked := cursor.next_action(candidates, .first) or {
		assert false
		return
	}
	assert picked.id == 'node-1'

	// Недоступный первый эндпоинт пропускается.
	e1.unavailable()
	picked2 := cursor.next_action(candidates, .first) or {
		assert false
		return
	}
	assert picked2.id == 'node-2'
}

fn test_next_action_round_robin_cycles() {
	mut n1 := endpoint_node('node-1', false)
	mut n2 := endpoint_node('node-2', false)
	mut n3 := endpoint_node('node-3', false)
	mut e1 := new_endpoint(Dyn(0), Dyn(0), n1)
	mut e2 := new_endpoint(Dyn(0), Dyn(0), n2)
	mut e3 := new_endpoint(Dyn(0), Dyn(0), n3)
	mut cursor := new_endpoint(Dyn(0), Dyn(0), n1)
	candidates := [e1, e2, e3]

	first := cursor.next_action(candidates, .round_robin) or { return }
	second := cursor.next_action(candidates, .round_robin) or { return }
	third := cursor.next_action(candidates, .round_robin) or { return }
	fourth := cursor.next_action(candidates, .round_robin) or { return }

	assert first.id == 'node-1'
	assert second.id == 'node-2'
	assert third.id == 'node-3'
	// Счётчик прошёл полный круг — снова первый.
	assert fourth.id == 'node-1'
	assert cursor.rr_index == 4
}

fn test_next_event_skips_unavailable() {
	mut n1 := endpoint_node('node-1', false)
	mut n2 := endpoint_node('node-2', false)
	mut e1 := new_endpoint(Dyn(0), Dyn(0), n1)
	mut e2 := new_endpoint(Dyn(0), Dyn(0), n2)
	mut cursor := new_endpoint(Dyn(0), Dyn(0), n1)
	candidates := [e1, e2]

	e1.unavailable()
	picked := cursor.next_event(candidates, .first) or {
		assert false
		return
	}
	assert picked.id == 'node-2'
}

fn test_next_action_returns_none_without_available() {
	mut n1 := endpoint_node('node-1', false)
	mut e1 := new_endpoint(Dyn(0), Dyn(0), n1)
	mut cursor := new_endpoint(Dyn(0), Dyn(0), n1)
	candidates := [e1]

	e1.unavailable()
	picked := cursor.next_action(candidates, .first) or { return }
	assert picked.id == ''
}

fn test_select_endpoint_random_stays_within_candidates() {
	mut n1 := endpoint_node('node-1', false)
	mut n2 := endpoint_node('node-2', false)
	mut e1 := new_endpoint(Dyn(0), Dyn(0), n1)
	mut e2 := new_endpoint(Dyn(0), Dyn(0), n2)
	candidates := [e1, e2]

	for _ in 0 .. 20 {
		picked, _ := select_endpoint(candidates, .random, 0) or { return }
		assert picked.id in ['node-1', 'node-2']
	}
}

fn test_destroy_and_update_are_noops() {
	mut n := endpoint_node('node-1', false)
	mut ep := new_endpoint(Dyn(0), Dyn(0), n)
	ep.destroy()
	ep.update()
	// Пустые в JS методы не меняют состояние эндпоинта.
	assert ep.state
	assert ep.id == 'node-1'
}
