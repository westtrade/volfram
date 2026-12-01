module vanadium

// Тесты порта `src/strategies/latency.js`: значения опций по умолчанию,
// учёт хостов (hostMap), среднее по последним замерам (processPong),
// удаление хоста, выбор «горячего»/минимального эндпоинта, случайный выбор
// без данных, фильтрация недоступных и заглушки сетевой части.

fn latency_test_endpoint(id string, hostname string, available bool) Dyn {
	mut node := new_node(id)
	node.hostname = hostname
	mut ep := new_endpoint(Dyn(0), Dyn(0), node)
	if !available {
		ep.unavailable()
	}
	return strategy_any_endpoint(ep)
}

fn latency_test_id(res AnyValue) string {
	ep := res.value as Endpoint
	return ep.id
}

fn latency_test_node(id string, hostname string) &Node {
	mut node := new_node(id)
	node.hostname = hostname
	return node
}

fn test_latency_defaults() {
	strategy := new_latency_strategy(Dyn(0), Dyn(0), none)
	assert (strategy.opts['sampleCount'] as int) == 5
	assert (strategy.opts['lowLatency'] as int) == 10
	assert (strategy.opts['collectCount'] as int) == 5
	assert (strategy.opts['pingInterval'] as int) == 10
	assert strategy.host_map.len == 0
	assert strategy.host_avg_latency.len == 0
	assert !strategy.broker_stopped
}

fn test_latency_options_override_defaults() {
	opts := map[string]Dyn{
		'sampleCount':  Dyn(15)
		'lowLatency':   Dyn(20)
		'collectCount': Dyn(10)
		'pingInterval': Dyn(15)
	}
	strategy := new_latency_strategy(Dyn(0), Dyn(0), opts)
	assert (strategy.opts['sampleCount'] as int) == 15
	assert (strategy.opts['lowLatency'] as int) == 20
	assert (strategy.opts['collectCount'] as int) == 10
	assert (strategy.opts['pingInterval'] as int) == 15
}

fn test_latency_get_host_latency_and_add_node() {
	mut strategy := new_latency_strategy(Dyn(0), Dyn(0), none)
	n1 := latency_test_node('n1', 'host-a')
	info := strategy.get_host_latency(n1)
	assert info.node_list == ['n1']
	assert info.historic_latency.len == 0
	assert strategy.host_map.len == 1

	// Повторный узел не дублируется.
	strategy.add_node(n1)
	assert info.node_list == ['n1']

	// Второй узел того же хоста добавляется в тот же hostMap.
	n2 := latency_test_node('n2', 'host-a')
	strategy.add_node(n2)
	assert info.node_list == ['n1', 'n2']
	assert strategy.host_map.len == 1
}

fn test_latency_process_pong_average_and_shift() {
	mut strategy := new_latency_strategy(Dyn(0), Dyn(0), none)
	node := latency_test_node('n1', 'host-a')

	strategy.process_pong(node, 20) or { assert false }
	strategy.process_pong(node, 40) or { assert false }
	strategy.process_pong(node, 180) or { assert false }
	strategy.process_pong(node, 10) or { assert false }

	// 4 замера + новый: (20+40+180+10+30)/5 = 56.
	avg := strategy.process_pong(node, 30) or { 0.0 }
	assert avg == 56
	assert strategy.host_avg_latency['host-a'] == 56

	// История не растёт: старейший замер вытесняется.
	avg2 := strategy.process_pong(node, 25) or { 0.0 }
	assert avg2 == 57 // (40+180+10+30+25)/5
	info := strategy.host_map['host-a'] or { unsafe { nil } }
	assert info.historic_latency.len == 5
}

fn test_latency_remove_host_map() {
	mut strategy := new_latency_strategy(Dyn(0), Dyn(0), none)
	n1 := latency_test_node('n1', 'host-a')
	n2 := latency_test_node('n2', 'host-a')
	strategy.add_node(n1)
	strategy.add_node(n2)

	// Узел не последний — запись хоста остаётся, hostname не возвращается.
	host := strategy.remove_host_map(n1) or { '' }
	assert host == ''
	assert strategy.host_map.len == 1

	// Последний узел — запись удаляется, hostname возвращается для emit.
	host2 := strategy.remove_host_map(n2) or { '' }
	assert host2 == 'host-a'
	assert 'host-a' !in strategy.host_map
}

fn test_latency_update_and_remove_host_latency() {
	mut strategy := new_latency_strategy(Dyn(0), Dyn(0), none)
	assert 'host-a' !in strategy.host_avg_latency

	strategy.update_latency('host-a', 100)
	strategy.update_latency('host-b', 50)
	assert strategy.host_avg_latency['host-a'] == 100
	assert strategy.host_avg_latency['host-b'] == 50

	strategy.remove_host_latency('host-a')
	assert 'host-a' !in strategy.host_avg_latency
	assert strategy.host_avg_latency['host-b'] == 50
}

fn test_latency_select_low_latency_short_circuit() {
	mut strategy := new_latency_strategy(Dyn(0), Dyn(0), none)
	strategy.update_latency('a', 20)
	strategy.update_latency('b', 5) // ниже lowLatency = 10
	strategy.update_latency('c', 100)
	list := [
		latency_test_endpoint('a', 'a', true),
		latency_test_endpoint('b', 'b', true),
		latency_test_endpoint('c', 'c', true),
	]
	assert latency_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'b'
}

fn test_latency_select_minimum_above_threshold() {
	mut strategy := new_latency_strategy(Dyn(0), Dyn(0), none)
	strategy.update_latency('a', 50)
	strategy.update_latency('b', 20)
	strategy.update_latency('c', 100)
	list := [
		latency_test_endpoint('a', 'a', true),
		latency_test_endpoint('b', 'b', true),
		latency_test_endpoint('c', 'c', true),
	]
	assert latency_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'b'
}

fn test_latency_select_without_data_is_random() {
	mut strategy := new_latency_strategy(Dyn(0), Dyn(0), none)
	list := [
		latency_test_endpoint('a', 'a', true),
		latency_test_endpoint('b', 'b', true),
		latency_test_endpoint('c', 'c', true),
	]
	for _ in 0 .. 20 {
		id := latency_test_id(strategy.select_endpoint(list, Dyn(0))!)
		assert id == 'a' || id == 'b' || id == 'c'
	}
}

fn test_latency_select_filters_unavailable() {
	mut strategy := new_latency_strategy(Dyn(0), Dyn(0), none)
	strategy.update_latency('down', 1) // самый низкий, но эндпоинт недоступен
	strategy.update_latency('up', 50)
	list := [
		latency_test_endpoint('down', 'down', false),
		latency_test_endpoint('up', 'up', true),
	]
	for _ in 0 .. 10 {
		assert latency_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'up'
	}
}

fn test_latency_select_endpoint_latency_extension() {
	mut strategy := new_latency_strategy(Dyn(0), Dyn(0), none)
	// У эндпоинта нет hostname, метрика задана по id эндпоинта.
	strategy.set_endpoint_latency('ep1', 3)
	list := [
		latency_test_endpoint('ep1', '', true),
		latency_test_endpoint('ep2', '', true),
	]
	assert latency_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'ep1'
}

fn test_latency_empty_list_is_error() {
	mut strategy := new_latency_strategy(Dyn(0), Dyn(0), none)
	strategy.select_endpoint([]Dyn{}, Dyn(0)) or {
		assert err.code() == 500
		return
	}
	assert false, 'пустой список — ожидалась ошибка'
}

fn test_latency_ping_targets_and_transit_stubs() {
	mut strategy := new_latency_strategy(Dyn(0), Dyn(0), none)
	strategy.add_node(latency_test_node('a1', 'host-a'))
	strategy.add_node(latency_test_node('a2', 'host-a'))
	strategy.add_node(latency_test_node('b1', 'host-b'))

	targets := strategy.ping_targets()
	assert targets.len == 2
	for t in targets {
		assert t in ['a1', 'a2', 'b1']
	}

	// TODO(port): transit/localBus не портированы — сетевые методы возвращают ошибку.
	strategy.discovery() or { assert err.code() == 500 }
	strategy.ping_hosts() or { assert err.code() == 500 }
}
