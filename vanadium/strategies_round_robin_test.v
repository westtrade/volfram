module vanadium

// Тесты порта `src/strategies/round-robin.js`: порядок выдачи, сброс счётчика
// при смене длины списка, пропуск недоступных эндпоинтов, ошибка на пустом
// списке и значения счётчика (сверено со спекой оригинала).

fn rr_test_endpoint(id string, available bool) Dyn {
	mut node := new_node(id)
	node.hostname = 'host-${id}'
	mut ep := new_endpoint(Dyn(0), Dyn(0), node)
	if !available {
		ep.unavailable()
	}
	return strategy_any_endpoint(ep)
}

fn rr_test_id(res AnyValue) string {
	ep := res.value as Endpoint
	return ep.id
}

fn test_round_robin_initial_state() {
	strategy := new_round_robin_strategy(Dyn('registry'), Dyn('broker'), none)
	assert strategy.counter == 0
	registry := strategy.registry as string
	assert registry == 'registry'
	assert strategy.opts.len == 0
}

fn test_round_robin_returns_in_order() {
	mut strategy := new_round_robin_strategy(Dyn(0), Dyn(0), none)
	list := [rr_test_endpoint('a', true), rr_test_endpoint('b', true)]

	assert rr_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'a'
	assert strategy.counter == 1
	assert rr_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'b'
	assert strategy.counter == 2
	// Как в спеке: после сброса счётчик равен 1, а не 0.
	assert rr_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'a'
	assert strategy.counter == 1
	assert rr_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'b'
	assert strategy.counter == 2
}

fn test_round_robin_three_endpoints_cycle() {
	mut strategy := new_round_robin_strategy(Dyn(0), Dyn(0), none)
	list := [
		rr_test_endpoint('a', true),
		rr_test_endpoint('b', true),
		rr_test_endpoint('c', true),
	]
	assert rr_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'a'
	assert rr_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'b'
	assert rr_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'c'
	assert rr_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'a'
}

fn test_round_robin_skips_unavailable() {
	mut strategy := new_round_robin_strategy(Dyn(0), Dyn(0), none)
	list := [
		rr_test_endpoint('a', true),
		rr_test_endpoint('down', false),
		rr_test_endpoint('c', true),
	]
	// Недоступный выпадает из круга: a, c, a, c.
	assert rr_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'a'
	assert rr_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'c'
	assert rr_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'a'
	assert rr_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'c'
}

fn test_round_robin_resets_when_list_shrinks() {
	mut strategy := new_round_robin_strategy(Dyn(0), Dyn(0), none)
	big := [
		rr_test_endpoint('a', true),
		rr_test_endpoint('b', true),
		rr_test_endpoint('c', true),
	]
	assert rr_test_id(strategy.select_endpoint(big, Dyn(0))!) == 'a'
	assert rr_test_id(strategy.select_endpoint(big, Dyn(0))!) == 'b'
	assert strategy.counter == 2

	// Счётчик больше длины нового списка — сбрасывается в 0.
	small := [rr_test_endpoint('c', true)]
	assert rr_test_id(strategy.select_endpoint(small, Dyn(0))!) == 'c'
	assert strategy.counter == 1
}

fn test_round_robin_empty_list_is_error() {
	mut strategy := new_round_robin_strategy(Dyn(0), Dyn(0), none)
	strategy.counter = 7
	strategy.select_endpoint([]Dyn{}, Dyn(0)) or {
		assert err.msg() == 'No available endpoints'
		assert err.code() == 500
		// Как в JS, счётчик сбрасывается перед обращением к списку.
		assert strategy.counter == 0
		return
	}
	assert false, 'пустой список — ожидалась ошибка'
}

fn test_round_robin_all_unavailable_is_error() {
	mut strategy := new_round_robin_strategy(Dyn(0), Dyn(0), none)
	list := [rr_test_endpoint('down1', false), rr_test_endpoint('down2', false)]
	strategy.select_endpoint(list, Dyn(0)) or {
		assert err.code() == 500
		return
	}
	assert false, 'все эндпоинты недоступны — ожидалась ошибка'
}

fn test_round_robin_opts_are_preserved() {
	opts := map[string]Dyn{
		'foo': Dyn('bar')
	}
	strategy := new_round_robin_strategy(Dyn(0), Dyn(0), opts)
	assert strategy.opts.len == 1
	foo := strategy.opts['foo'] as string
	assert foo == 'bar'
}
