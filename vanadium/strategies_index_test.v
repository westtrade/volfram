module vanadium

// Тесты порта `src/strategies/index.js` (vanadium/strategies_index.v):
// список имён, resolve по строке/объекту/экземпляру, ошибка неизвестного
// имени, фабрика экземпляров и поведение выбранной стратегии.
//
// В JS `resolve` возвращает КЛАСС; в V тип — не значение, поэтому
// `resolve_strategy` возвращает каноническое имя, а `resolve_strategy_instance`
// делает и выбор, и `new`.

fn test_strategy_names_sorted_and_complete() {
	names := strategy_names()
	assert names.len == 6
	assert names[0] == 'Base'
	assert names[1] == 'CpuUsage'
	assert names[2] == 'Latency'
	assert names[3] == 'Random'
	assert names[4] == 'RoundRobin'
	assert names[5] == 'Shard'
	mut prev := ''
	for n in names {
		assert n > prev
		prev = n
	}
}

fn test_resolve_strategy_by_name_is_case_insensitive() {
	r1 := resolve_strategy(Dyn('roundrobin')) or { assert false, err.msg(); return }
	assert as_string(r1.value) == 'RoundRobin'

	r2 := resolve_strategy(Dyn('RANDOM')) or { assert false; return }
	assert as_string(r2.value) == 'Random'

	r3 := resolve_strategy(Dyn('cpuusage')) or { assert false; return }
	assert as_string(r3.value) == 'CpuUsage'

	r4 := resolve_strategy(Dyn('Latency')) or { assert false; return }
	assert as_string(r4.value) == 'Latency'

	r5 := resolve_strategy(Dyn('shard')) or { assert false; return }
	assert as_string(r5.value) == 'Shard'

	r6 := resolve_strategy(Dyn('base')) or { assert false; return }
	assert as_string(r6.value) == 'Base'
}

fn test_resolve_strategy_unknown_name_errors() {
	resolve_strategy(Dyn('weighted')) or {
		assert err.msg() == "Invalid strategy type 'weighted'."
		assert err.code() == 500
		return
	}
	assert false, 'ожидалась ошибка INVALID_STRATEGY'
}

fn test_resolve_strategy_defaults_to_round_robin() {
	// Хвост resolve: `return Strategies.RoundRobin`.
	r := resolve_strategy(Dyn(1)) or { assert false; return }
	assert as_string(r.value) == 'RoundRobin'

	// Объект без type: `opt.type || "RoundRobin"`.
	empty := map[string]Dyn{}
	r2 := resolve_strategy(Dyn(empty)) or { assert false; return }
	assert as_string(r2.value) == 'RoundRobin'
}

fn test_resolve_strategy_object_with_type() {
	mut cfg := map[string]Dyn{}
	cfg['type'] = Dyn('random')
	r := resolve_strategy(Dyn(cfg)) or { assert false, err.msg(); return }
	assert as_string(r.value) == 'Random'

	mut bad := map[string]Dyn{}
	bad['type'] = Dyn('magic')
	resolve_strategy(Dyn(bad)) or {
		assert err.msg() == "Invalid strategy type 'magic'."
		return
	}
	assert false, 'неизвестный type обязан давать ошибку'
}

fn test_resolve_strategy_object_bad_type_errors() {
	mut cfg := map[string]Dyn{}
	cfg['type'] = Dyn(7)
	resolve_strategy(Dyn(cfg)) or {
		assert err.msg() == "Invalid strategy type '7'."
		return
	}
	assert false, 'нестроковый type обязан давать ошибку'
}

fn test_resolve_strategy_returns_instance_as_is() {
	inst := new_random_strategy(Dyn(0), Dyn(0), none)
	wrapped := Dyn(inst)
	r := resolve_strategy(wrapped) or { assert false; return }
	assert r.value is RandomStrategy
}

fn test_new_strategy_by_name_creates_concrete_types() {
	r1 := new_strategy_by_name('RoundRobin', Dyn('reg'), Dyn('broker'), none) or {
		assert false, err.msg()
		return
	}
	assert r1.value is RoundRobinStrategy

	r2 := new_strategy_by_name('random', Dyn(0), Dyn(0), none) or { assert false; return }
	assert r2.value is RandomStrategy

	r3 := new_strategy_by_name('CpuUsage', Dyn(0), Dyn(0), none) or { assert false; return }
	assert r3.value is CpuUsageStrategy

	r4 := new_strategy_by_name('latency', Dyn(0), Dyn(0), none) or { assert false; return }
	assert r4.value is LatencyStrategy

	r5 := new_strategy_by_name('Shard', Dyn(0), Dyn(0), none) or { assert false; return }
	assert r5.value is ShardStrategy

	r6 := new_strategy_by_name('base', Dyn(0), Dyn(0), none) or { assert false; return }
	assert r6.value is StrategyBase

	new_strategy_by_name('nope', Dyn(0), Dyn(0), none) or {
		assert err.msg() == "Invalid strategy type 'nope'."
		return
	}
	assert false, 'ожидалась ошибка для неизвестного имени'
}

fn test_new_strategy_by_name_passes_registry_and_opts() {
	mut opts := map[string]Dyn{}
	opts['sampleCount'] = Dyn(7)
	r := new_strategy_by_name('CpuUsage', Dyn('REG'), Dyn('BRK'), opts) or {
		assert false
		return
	}
	s := r.value as CpuUsageStrategy
	assert as_string(s.registry) == 'REG'
	assert as_string(s.broker) == 'BRK'
	assert as_int(s.opts['sampleCount'] or { Dyn(0) }) == 7
}

fn test_resolve_strategy_instance_builds_and_selects() {
	// `resolve` + `new` одним вызовом — то, что делает брокер.
	r := resolve_strategy_instance(Dyn('roundrobin'), Dyn(0), Dyn(0)) or {
		assert false, err.msg()
		return
	}
	assert r.value is RoundRobinStrategy
	mut s := r.value as RoundRobinStrategy

	mut list := []Dyn{}
	list << Dyn('a')
	list << Dyn('b')
	first := s.select_endpoint(list, Dyn(0)) or { assert false; return }
	second := s.select_endpoint(list, Dyn(0)) or { assert false; return }
	third := s.select_endpoint(list, Dyn(0)) or { assert false; return }
	assert as_string(first.value) == 'a'
	assert as_string(second.value) == 'b'
	assert as_string(third.value) == 'a'
}

fn test_resolve_strategy_instance_passes_object_options() {
	mut opts := map[string]Dyn{}
	opts['sampleCount'] = Dyn(2)
	mut cfg := map[string]Dyn{}
	cfg['type'] = Dyn('cpuusage')
	cfg['options'] = Dyn(opts)

	r := resolve_strategy_instance(Dyn(cfg), Dyn(0), Dyn(0)) or { assert false, err.msg(); return }
	assert r.value is CpuUsageStrategy
	s := r.value as CpuUsageStrategy
	assert as_int(s.opts['sampleCount'] or { Dyn(0) }) == 2
}

fn test_resolve_strategy_instance_returns_instance() {
	inst := new_random_strategy(Dyn(0), Dyn(0), none)
	r := resolve_strategy_instance(Dyn(inst), Dyn(0), Dyn(0)) or { assert false; return }
	assert r.value is RandomStrategy
}

fn test_is_strategy_instance() {
	assert is_strategy_instance(Dyn(new_random_strategy(Dyn(0), Dyn(0), none)))
	assert is_strategy_instance(Dyn(new_strategy_base(Dyn(0), Dyn(0), none)))
	assert !is_strategy_instance(Dyn('RoundRobin'))
	assert !is_strategy_instance(Dyn(3))
}
