module vanadium

// Тесты порта `src/strategies/cpu-usage.js`: значения опций по умолчанию,
// выбор минимальной загрузки CPU, «горячий» порог lowCpuUsage, отсутствие
// данных (cpu = 0), приоритет endpoint_cpu, фильтрация недоступных,
// ошибка на пустом списке и связь с сэмплером `CpuUsage` через
// `Node.update_local_info`.

fn cpu_test_endpoint(id string, cpu int, available bool) Dyn {
	mut node := new_node(id)
	node.hostname = 'host-${id}'
	node.cpu = cpu
	mut ep := new_endpoint(Dyn(0), Dyn(0), node)
	if !available {
		ep.unavailable()
	}
	return strategy_any_endpoint(ep)
}

fn cpu_test_id(res AnyValue) string {
	ep := res.value as Endpoint
	return ep.id
}

fn test_cpu_usage_defaults() {
	strategy := new_cpu_usage_strategy(Dyn(0), Dyn(0), none)
	assert (strategy.opts['sampleCount'] as int) == 3
	assert (strategy.opts['lowCpuUsage'] as int) == 10
	assert strategy.endpoint_cpu.len == 0
}

fn test_cpu_usage_options_override_defaults() {
	opts := map[string]Dyn{
		'sampleCount': Dyn(5)
		'lowCpuUsage': Dyn(30)
	}
	strategy := new_cpu_usage_strategy(Dyn(0), Dyn(0), opts)
	assert (strategy.opts['sampleCount'] as int) == 5
	assert (strategy.opts['lowCpuUsage'] as int) == 30
}

fn test_cpu_usage_picks_lowest() {
	strategy := new_cpu_usage_strategy(Dyn(0), Dyn(0), none)
	list := [cpu_test_endpoint('a', 50, true), cpu_test_endpoint('b', 20, true)]
	for _ in 0 .. 3 {
		assert cpu_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'b'
	}
}

fn test_cpu_usage_low_cpu_short_circuit() {
	// 5 % ниже lowCpuUsage = 10 — эндпоинт возвращается сразу.
	strategy := new_cpu_usage_strategy(Dyn(0), Dyn(0), none)
	list := [cpu_test_endpoint('a', 50, true), cpu_test_endpoint('b', 5, true)]
	assert cpu_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'b'
}

fn test_cpu_usage_first_below_threshold_wins() {
	// Как в JS: проверка идёт по порядку, поэтому при lowCpuUsage = 30
	// первый же эндпоинт с cpu < 30 (25) возвращается, хотя у второго 5.
	opts := map[string]Dyn{
		'lowCpuUsage': Dyn(30)
	}
	strategy := new_cpu_usage_strategy(Dyn(0), Dyn(0), opts)
	list := [cpu_test_endpoint('a', 25, true), cpu_test_endpoint('b', 5, true)]
	assert cpu_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'a'
}

fn test_cpu_usage_ignores_unknown_cpu() {
	// 0 — «не измеряли»: такой эндпоинт не участвует в сравнении.
	strategy := new_cpu_usage_strategy(Dyn(0), Dyn(0), none)
	list := [cpu_test_endpoint('unknown', 0, true), cpu_test_endpoint('known', 32, true)]
	for _ in 0 .. 3 {
		assert cpu_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'known'
	}
}

fn test_cpu_usage_without_data_is_random() {
	strategy := new_cpu_usage_strategy(Dyn(0), Dyn(0), none)
	list := [cpu_test_endpoint('a', 0, true), cpu_test_endpoint('b', 0, true)]
	for _ in 0 .. 20 {
		id := cpu_test_id(strategy.select_endpoint(list, Dyn(0))!)
		assert id == 'a' || id == 'b'
	}
}

fn test_cpu_usage_endpoint_cpu_overrides_node() {
	mut strategy := new_cpu_usage_strategy(Dyn(0), Dyn(0), none)
	list := [cpu_test_endpoint('a', 90, true), cpu_test_endpoint('b', 80, true)]
	// Метрика эндпоинта приоритетнее node.cpu: a становится «холодным».
	strategy.set_endpoint_cpu('a', 4)
	assert cpu_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'a'
}

fn test_cpu_usage_filters_unavailable() {
	strategy := new_cpu_usage_strategy(Dyn(0), Dyn(0), none)
	list := [cpu_test_endpoint('down', 1, false), cpu_test_endpoint('up', 50, true)]
	for _ in 0 .. 10 {
		assert cpu_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'up'
	}
}

fn test_cpu_usage_empty_list_is_error() {
	strategy := new_cpu_usage_strategy(Dyn(0), Dyn(0), none)
	strategy.select_endpoint([]Dyn{}, Dyn(0)) or {
		assert err.msg() == 'No available endpoints'
		assert err.code() == 500
		return
	}
	assert false, 'пустой список — ожидалась ошибка'
}

fn test_cpu_usage_uses_sampler_value() {
	// Сэмплер `CpuUsage` пишет в Node.cpu через update_local_info; стратегия
	// читает уже готовое значение и выбирает менее загруженный узел.
	mut hot := new_node('hot')
	hot.hostname = 'host-hot'
	hot.cpu = 60

	mut cold := new_node('cold')
	cold.hostname = 'host-cold'
	cold.update_local_info(fn () f64 {
		return 35.0
	})
	assert cold.cpu == 35

	list := [strategy_any_endpoint(new_endpoint(Dyn(0), Dyn(0), hot)),
		strategy_any_endpoint(new_endpoint(Dyn(0), Dyn(0), cold))]
	strategy := new_cpu_usage_strategy(Dyn(0), Dyn(0), none)
	assert cpu_test_id(strategy.select_endpoint(list, Dyn(0))!) == 'cold'
}
