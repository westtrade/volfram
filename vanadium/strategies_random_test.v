module vanadium

// Тесты порта `src/strategies/random.js`: равномерность выбора, фильтрация
// недоступных эндпоинтов, ошибка на пустом списке, работа с произвольными
// элементами (как в JS-спеках) и сохранение полей базовой стратегии.

fn random_test_endpoint(id string, available bool) Dyn {
	mut node := new_node(id)
	node.hostname = 'host-${id}'
	mut ep := new_endpoint(Dyn(0), Dyn(0), node)
	if !available {
		ep.unavailable()
	}
	return strategy_any_endpoint(ep)
}

fn random_test_id(res AnyValue) string {
	ep := res.value as Endpoint
	return ep.id
}

fn test_random_strategy_fields_and_opts() {
	strategy := new_random_strategy(Dyn('registry'), Dyn('broker'), none)
	registry := strategy.registry as string
	broker := strategy.broker as string
	assert registry == 'registry'
	assert broker == 'broker'
	assert strategy.opts.len == 0
}

fn test_random_strategy_returns_item_from_list() {
	strategy := new_random_strategy(Dyn(0), Dyn(0), none)
	list := [random_test_endpoint('a', true), random_test_endpoint('b', true)]
	for _ in 0 .. 20 {
		id := random_test_id(strategy.select_endpoint(list, Dyn(0))!)
		assert id == 'a' || id == 'b'
	}
}

fn test_random_strategy_covers_all_endpoints() {
	strategy := new_random_strategy(Dyn(0), Dyn(0), none)
	list := [random_test_endpoint('a', true), random_test_endpoint('b', true)]
	mut seen_a := false
	mut seen_b := false
	for _ in 0 .. 200 {
		id := random_test_id(strategy.select_endpoint(list, Dyn(0))!)
		if id == 'a' {
			seen_a = true
		}
		if id == 'b' {
			seen_b = true
		}
	}
	assert seen_a, 'за 200 попыток эндпоинт a обязан встретиться'
	assert seen_b, 'за 200 попыток эндпоинт b обязан встретиться'
}

fn test_random_strategy_single_endpoint() {
	strategy := new_random_strategy(Dyn(0), Dyn(0), none)
	list := [random_test_endpoint('only', true)]
	for _ in 0 .. 5 {
		assert random_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'only'
	}
}

fn test_random_strategy_filters_unavailable() {
	strategy := new_random_strategy(Dyn(0), Dyn(0), none)
	list := [random_test_endpoint('down', false), random_test_endpoint('up', true)]
	for _ in 0 .. 30 {
		assert random_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'up'
	}
}

fn test_random_strategy_all_unavailable_is_error() {
	strategy := new_random_strategy(Dyn(0), Dyn(0), none)
	list := [random_test_endpoint('down1', false), random_test_endpoint('down2', false)]
	strategy.select_endpoint(list, Dyn(0)) or {
		assert err.msg() == 'No available endpoints'
		assert err.code() == 500
		return
	}
	assert false, 'все эндпоинты недоступны — ожидалась ошибка'
}

fn test_random_strategy_empty_list_is_error() {
	strategy := new_random_strategy(Dyn(0), Dyn(0), none)
	strategy.select_endpoint([]Dyn{}, Dyn(0)) or {
		assert err.code() == 500
		return
	}
	assert false, 'пустой список — ожидалась ошибка'
}

fn test_random_strategy_accepts_generic_items() {
	// Как в спеке оригинала: список не обязан состоять из Endpoint.
	strategy := new_random_strategy(Dyn(0), Dyn(0), none)
	list := [Dyn('alpha'), Dyn(42)]
	for _ in 0 .. 20 {
		res := strategy.select_endpoint(list, Dyn('ctx'))!
		if res.value is string {
			assert res.value == 'alpha'
		} else {
			assert res.value is int
		}
	}
}
