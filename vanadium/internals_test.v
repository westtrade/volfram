module vanadium

// Тесты порта `src/internals.js` (vanadium/internals.v).

struct InternalsMockBackend {
mut:
	metrics_enabled bool
	last_params     map[string]Dyn
	calls           []string
}

fn (mut m InternalsMockBackend) get_node_list(params map[string]Dyn) AnyValue {
	m.calls << 'list'
	m.last_params = params
	mut nodes := []Dyn{}
	mut n := map[string]Dyn{}
	n['id'] = Dyn('node-1')
	nodes << Dyn(n)
	return any_value(Dyn(nodes))
}

fn (mut m InternalsMockBackend) get_service_list(params map[string]Dyn) AnyValue {
	m.calls << 'services'
	m.last_params = params
	mut services := []Dyn{}
	mut s := map[string]Dyn{}
	s['name'] = Dyn('math')
	services << Dyn(s)
	return any_value(Dyn(services))
}

fn (mut m InternalsMockBackend) get_action_list(params map[string]Dyn) AnyValue {
	m.calls << 'actions'
	m.last_params = params
	mut list := []Dyn{}
	list << Dyn('math.add')
	return any_value(Dyn(list))
}

fn (mut m InternalsMockBackend) get_event_list(params map[string]Dyn) AnyValue {
	m.calls << 'events'
	m.last_params = params
	mut list := []Dyn{}
	list << Dyn('user.created')
	return any_value(Dyn(list))
}

fn (mut m InternalsMockBackend) get_health() AnyValue {
	m.calls << 'health'
	mut h := map[string]Dyn{}
	h['ok'] = Dyn(true)
	return any_value(Dyn(h))
}

fn (mut m InternalsMockBackend) get_broker_options() AnyValue {
	m.calls << 'options'
	mut o := map[string]Dyn{}
	o['namespace'] = Dyn('test')
	return any_value(Dyn(o))
}

fn (mut m InternalsMockBackend) list_metrics(params map[string]Dyn) AnyValue {
	m.calls << 'metrics'
	m.last_params = params
	mut res := map[string]Dyn{}
	res['count'] = Dyn(2)
	return any_value(Dyn(res))
}

fn (mut m InternalsMockBackend) is_metrics_enabled() bool {
	return m.metrics_enabled
}

fn internals_ctx(params map[string]Dyn) Context {
	return Context{
		params: Dyn(params)
	}
}

fn test_node_schema_has_all_actions() {
	mut backend := InternalsMockBackend{}
	s := node_schema(&backend)
	assert s.name == '$node'
	for name in ['list', 'services', 'actions', 'events', 'health', 'options', 'metrics'] {
		assert name in s.actions, 'нет действия ${name}'
	}
	assert s.actions.len == 7
	// Все действия служебные: кеш и трейсинг выключены.
	for _, a in s.actions {
		assert !a.cache
	}
}

fn test_node_schema_params_defaults() {
	mut backend := InternalsMockBackend{}
	s := node_schema(&backend)

	list := s.actions['list'].params
	assert as_map(list['withServices'])['default'] == Dyn(false)
	assert as_map(list['onlyAvailable'])['default'] == Dyn(false)

	services := s.actions['services'].params
	assert as_map(services['grouping'])['default'] == Dyn(true)
	assert as_map(services['onlyLocal'])['default'] == Dyn(false)

	actions := s.actions['actions'].params
	assert 'withEndpoints' in actions
	events := s.actions['events'].params
	assert 'withEndpoints' in events

	metrics := s.actions['metrics'].params
	assert as_map(metrics['types'])['type'] == Dyn('multi')
	assert as_array(as_map(metrics['types'])['rules']).len == 2
}

fn test_node_action_list_calls_backend() {
	mut backend := InternalsMockBackend{}
	s := node_schema(&backend)
	ctx := internals_ctx({
		'withServices': Dyn(true)
	})
	res := s.actions['list'].handler(&ctx)!
	arr := as_array(res.value)
	assert arr.len == 1
	assert as_map(arr[0])['id'] == Dyn('node-1')
	assert backend.calls == ['list']
	assert backend.last_params['withServices'] == Dyn(true)
}

fn test_node_action_services_actions_events() {
	mut backend := InternalsMockBackend{}
	s := node_schema(&backend)

	ctx := internals_ctx(map[string]Dyn{})
	res := s.actions['services'].handler(&ctx)!
	assert as_array(res.value).len == 1

	res2 := s.actions['actions'].handler(&ctx)!
	assert as_array(res2.value).len == 1

	res3 := s.actions['events'].handler(&ctx)!
	assert as_array(res3.value).len == 1

	assert backend.calls == ['services', 'actions', 'events']
}

fn test_node_action_health() {
	mut backend := InternalsMockBackend{}
	s := node_schema(&backend)
	ctx := internals_ctx(map[string]Dyn{})
	res := s.actions['health'].handler(&ctx)!
	assert as_map(res.value)['ok'] == Dyn(true)
}

fn test_node_action_options_returns_safe_object() {
	mut backend := InternalsMockBackend{}
	s := node_schema(&backend)
	ctx := internals_ctx(map[string]Dyn{})
	res := s.actions['options'].handler(&ctx)!
	assert as_map(res.value)['namespace'] == Dyn('test')
}

fn test_node_action_metrics_disabled() {
	mut backend := InternalsMockBackend{}
	backend.metrics_enabled = false
	s := node_schema(&backend)
	ctx := internals_ctx(map[string]Dyn{})

	s.actions['metrics'].handler(&ctx) or {
		assert err.msg() == 'Metrics feature is disabled'
		assert err.code() == 400
		return
	}
	assert false, 'ожидалась ошибка METRICS_DISABLED'
}

fn test_node_action_metrics_enabled() {
	mut backend := InternalsMockBackend{}
	backend.metrics_enabled = true
	s := node_schema(&backend)
	ctx := internals_ctx({
		'types': Dyn('counter')
	})
	res := s.actions['metrics'].handler(&ctx)!
	assert as_map(res.value)['count'] == Dyn(2)
	assert backend.last_params['types'] == Dyn('counter')
}

fn test_internals_params_of_handles_non_map() {
	ctx := Context{
		params: Dyn('not-a-map')
	}
	assert internals_params_of(&ctx).len == 0
}

// str — обязателен: без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn (взрыв памяти компилятора).
fn (x &InternalsMockBackend) str() string {
	return 'InternalsMockBackend'
}
