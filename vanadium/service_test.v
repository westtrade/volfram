module vanadium

// Тесты порта `references/moleculer/src/service.js`.

struct FakeBrokerState {
mut:
	added          []string
	registered     []string
	hooks          []string
	logger_names   []string
	created_called bool
}

struct FakeBroker {
	state &FakeBrokerState
}

fn (b FakeBroker) node_id() string {
	return 'node-1'
}

fn (b FakeBroker) get_logger(name string, bindings map[string]Dyn) Dyn {
	unsafe {
		b.state.logger_names << name
	}
	return Dyn(0)
}

fn (b FakeBroker) dependency_timeout() i64 {
	return 1000
}

fn (b FakeBroker) dependency_interval() i64 {
	return 100
}

fn (b FakeBroker) call_middleware_hook_sync(hook string, svc Dyn, schema Dyn) {
	unsafe {
		b.state.hooks << 'sync:${hook}'
	}
}

fn (b FakeBroker) call_middleware_hook(hook string, svc Dyn, reverse bool) ! {
	unsafe {
		b.state.hooks << hook
	}
}

fn (b FakeBroker) add_local_service(svc Dyn) ! {
	unsafe {
		b.state.added << 'svc'
	}
}

fn (b FakeBroker) register_local_service(spec ServiceSpecification) ! {
	unsafe {
		b.state.registered << spec.full_name
	}
}

fn (b FakeBroker) wait_for_services(names []string, timeout i64, interval i64, logger Dyn) ! {
	unsafe {
		b.state.hooks << 'wait:${names.join(',')}'
	}
}

fn (b FakeBroker) wrap_local_action(handler ActionHandler, action Dyn) ActionHandler {
	return handler
}

fn (b FakeBroker) wrap_local_method(handler ServiceMethod, method Dyn) ServiceMethod {
	return handler
}

fn (b FakeBroker) create_private_action_endpoint(action Dyn) Dyn {
	return Dyn(0)
}

fn (b FakeBroker) create_context(ep Dyn, params Dyn, opts CallingOptions) &Context {
	mut ctx := context_create(none, none, params, opts)
	return ctx
}

fn new_fake_broker() FakeBroker {
	return FakeBroker{
		state: &FakeBrokerState{}
	}
}

fn add_action_handler() ActionHandler {
	return fn (ctx &Context) !AnyValue {
		return any_value(42)
	}
}

fn test_service_minimal() {
	broker := new_fake_broker()
	mut svc := new_service(broker, ServiceSchema{
		name: 'math'
	}) or { panic('err') }
	assert svc.name == 'math'
	assert svc.full_name == 'math'
	assert svc.actions.len == 0
}

fn test_versioned_full_name_prefixes_numeric_version() {
	assert get_versioned_full_name('math', '1') == 'v1.math'
	assert get_versioned_full_name('math', '1.2') == 'v1.2.math'
	assert get_versioned_full_name('math', 'beta') == 'beta.math'
	assert get_versioned_full_name('math', '') == 'math'
}

fn test_service_with_version() {
	broker := new_fake_broker()
	mut svc := new_service(broker, ServiceSchema{
		name:    'math'
		version: '2'
	}) or { panic('err') }
	assert svc.full_name == 'v2.math'
}

fn test_no_version_prefix_setting() {
	broker := new_fake_broker()
	mut svc := new_service(broker, ServiceSchema{
		name:     'math'
		version:  '2'
		settings: {
			'\$noVersionPrefix': Dyn(true)
		}
	}) or { panic('err') }
	assert svc.full_name == 'math'
}

fn test_empty_name_is_error() {
	broker := new_fake_broker()
	new_service(broker, ServiceSchema{}) or {
		assert err.msg().contains("Service name can't be empty")
		assert err.code() == 500
		return
	}
	assert false, 'пустое имя обязано быть ошибкой'
}

fn test_action_registration() {
	broker := new_fake_broker()
	mut svc := new_service(broker, ServiceSchema{
		name:    'math'
		actions: {
			'add': ServiceActionInput{
				handler: add_action_handler()
			}
		}
	}) or { panic('err') }

	assert 'add' in svc.actions
	assert svc.service_specification.actions.len == 1
	action := svc.service_specification.actions['math.add'] or { panic('нет действия') }
	assert action.name == 'math.add'
	assert action.raw_name == 'add'

	ctx := context_create(none, none, map[string]Dyn{}, CallingOptions{})
	r := svc.actions['add'](ctx) or { panic('err') }
	assert as_int(r.value) == 42
}

fn test_action_without_service_prefix() {
	broker := new_fake_broker()
	mut svc := new_service(broker, ServiceSchema{
		name:     'math'
		settings: {
			'\$noServiceNamePrefix': Dyn(true)
		}
		actions:  {
			'add': ServiceActionInput{
				handler: add_action_handler()
			}
		}
	}) or { panic('err') }
	assert 'add' in svc.service_specification.actions
}

fn test_action_cache_inherited_from_settings() {
	broker := new_fake_broker()
	mut svc := new_service(broker, ServiceSchema{
		name:     'math'
		settings: {
			'\$cache': Dyn(true)
		}
		actions:  {
			'add': ServiceActionInput{
				handler: add_action_handler()
			}
		}
	}) or { panic('err') }
	action := svc.service_specification.actions['math.add'] or { panic('нет действия') }
	assert action.cache
}

fn test_missing_action_handler_is_error() {
	broker := new_fake_broker()
	new_service(broker, ServiceSchema{
		name:    'math'
		actions: {
			'add': ServiceActionInput{}
		}
	}) or {
		assert err.msg().contains('Missing action handler')
		return
	}
	assert false, 'действие без обработчика обязано быть ошибкой'
}

fn test_forbidden_method_name_is_error() {
	broker := new_fake_broker()
	new_service(broker, ServiceSchema{
		name:    'math'
		methods: {
			'broker': fn (args []Dyn) !AnyValue {
				return any_value(0)
			}
		}
	}) or {
		assert err.msg().contains('Invalid method name')
		return
	}
	assert false, 'запрещённое имя метода обязано быть ошибкой'
}

fn test_event_registration_and_emit() {
	broker := new_fake_broker()
	mut svc := new_service(broker, ServiceSchema{
		name:   'math'
		events: {
			'user.created': ServiceEventInput{
				handler: fn (ctx &Context) !AnyValue {
					return any_value(as_string(ctx.params))
				}
			}
		}
	}) or { panic('err') }

	assert 'user.created' in svc.events
	r := svc.emit_local_event_handler('user.created', Dyn('bob'), CallingOptions{}) or {
		panic('err')
	}
	assert as_string(r.value) == 'bob'
}

fn test_emit_unknown_event_is_error() {
	broker := new_fake_broker()
	svc := new_service(broker, ServiceSchema{
		name: 'math'
	}) or { panic('err') }
	svc.emit_local_event_handler('nope', Dyn(0), CallingOptions{}) or {
		assert err.msg().contains("No 'nope' registered local event handler")
		assert err.code() == 500
		return
	}
	assert false, 'неизвестное событие обязано быть ошибкой'
}

fn test_created_hook_called_on_init() {
	broker := new_fake_broker()
	state := broker.state
	mut svc := new_service(broker, ServiceSchema{
		name:    'math'
		created: [
			fn [state] (arg Dyn) ! {
				unsafe {
					state.created_called = true
				}
			},
		]
	}) or { panic('err') }
	assert state.created_called
	assert 'sync:serviceCreating' in state.hooks
	assert 'sync:serviceCreated' in state.hooks
}

fn test_start_and_stop_call_hooks_in_order() {
	broker := new_fake_broker()
	state := broker.state
	mut svc := new_service(broker, ServiceSchema{
		name: 'math'
	}) or { panic('err') }

	svc.start_service() or { panic('err') }
	assert 'serviceStarting' in state.hooks
	assert 'serviceStarted' in state.hooks
	assert state.registered.len == 1
	assert state.registered[0] == 'math'

	svc.stop_service() or { panic('err') }
	assert 'serviceStopping' in state.hooks
	assert 'serviceStopped' in state.hooks
}

fn test_started_hooks_run_before_registration() {
	broker := new_fake_broker()
	state := broker.state
	mut svc := new_service(broker, ServiceSchema{
		name:    'math'
		started: [
			fn [state] (arg Dyn) ! {
				unsafe {
					state.hooks << 'user_started'
				}
			},
		]
	}) or { panic('err') }
	svc.start_service() or { panic('err') }
	user_idx := state.hooks.index('user_started')
	started_idx := state.hooks.index('serviceStarted')
	assert user_idx >= 0
	assert started_idx > user_idx
}

fn test_public_settings_strips_secure_keys() {
	broker := new_fake_broker()
	svc := new_service(broker, ServiceSchema{
		name: 'math'
	}) or { panic('err') }
	settings := map[string]Dyn{
		'public':        Dyn('yes')
		'secret':        Dyn('no')
		'\$secureSettings': Dyn(['secret'])
	}
	public := svc.get_public_settings(settings)
	assert 'public' in public
	assert 'secret' !in public
	assert '\$secureSettings' !in public
}

fn test_mixins_merge_settings_and_actions() {
	broker := new_fake_broker()
	mut svc := new_service(broker, ServiceSchema{
		name:     'math'
		settings: {
			'level': Dyn(2)
		}
		mixins:   [
			ServiceSchema{
				settings: {
					'level': Dyn(1)
					'extra': Dyn('mixin')
				}
				actions:  {
					'fromMixin': ServiceActionInput{
						handler: add_action_handler()
					}
				}
			},
		]
		actions:  {
			'add': ServiceActionInput{
				handler: add_action_handler()
			}
		}
	}) or { panic('err') }

	assert as_int(svc.settings['level']) == 2
	assert as_string(svc.settings['extra']) == 'mixin'
	assert 'math.add' in svc.service_specification.actions
	assert 'math.fromMixin' in svc.service_specification.actions
}

fn test_merge_schemas_deep_merges_metadata() {
	broker := new_fake_broker()
	svc := new_service(broker, ServiceSchema{
		name: 'math'
	}) or { panic('err') }
	mixin := ServiceSchema{
		metadata: {
			'a': Dyn(map[string]Dyn{
				'x': Dyn(1)
			})
		}
	}
	own := ServiceSchema{
		metadata: {
			'a': Dyn(map[string]Dyn{
				'y': Dyn(2)
			})
		}
	}
	merged := svc.merge_schemas(mixin, own)
	a := as_map(merged.metadata['a'])
	assert as_int(a['x']) == 1
	assert as_int(a['y']) == 2
}

fn test_merge_schemas_dependencies_are_uniq() {
	broker := new_fake_broker()
	svc := new_service(broker, ServiceSchema{
		name: 'math'
	}) or { panic('err') }
	merged := svc.merge_schemas(ServiceSchema{
		dependencies: ['a', 'b']
	}, ServiceSchema{
		dependencies: ['b', 'c']
	})
	assert merged.dependencies.len == 3
	assert 'a' in merged.dependencies
	assert 'b' in merged.dependencies
	assert 'c' in merged.dependencies
}
