module vanadium

// Тесты порта `src/strategies/base.js`: поля конструктора, opts || {}
// и поведение базового select (ошибка «Not implemented method!»).

fn test_defaults() {
	base := new_strategy_base(Dyn('registry'), Dyn('broker'), none)
	registry := base.registry as string
	broker := base.broker as string
	assert registry == 'registry'
	assert broker == 'broker'
	// opts || {} — пустые опции дают пустую карту.
	assert base.opts.len == 0
}

fn test_opts_are_preserved() {
	opts := map[string]Dyn{
		'sampleCount': Dyn(5)
		'lowLatency':  Dyn(true)
	}
	base := new_strategy_base(Dyn(0), Dyn(0), opts)
	assert base.opts.len == 2
	count := base.opts['sampleCount'] as int
	low := base.opts['lowLatency'] as bool
	assert count == 5
	assert low
}

fn test_select_endpoint_not_implemented() {
	base := new_strategy_base(Dyn(0), Dyn(0), none)
	base.select_endpoint([]Dyn{}, Dyn(0)) or {
		assert err.msg() == 'Not implemented method!'
		assert err.code() == 500
		return
	}
	assert false, 'select_endpoint базовой стратегии обязан вернуть ошибку'
}

fn test_select_endpoint_error_is_moleculer_error() {
	base := new_strategy_base(Dyn(0), Dyn(0), none)
	list := [Dyn(1)]
	base.select_endpoint(list, Dyn('ctx')) or {
		// msg()/code() делают MoleculerError совместимым с IError.
		assert err.msg() == 'Not implemented method!'
		assert err.code() == 500
		return
	}
	assert false
}
