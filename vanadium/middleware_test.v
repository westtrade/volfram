module vanadium

// Тесты порта `src/middleware.js` и `src/middlewares/index.js`.
//
// `MiddlewareHandler` — реестр middleware и применитель хуков. В JS хуки
// раскладываются по именам через `Object.keys(mw)`; в V — через
// `middleware_hook_names(mw)` (фиксированный список полей `Middleware`).
//
// Замыкания в V не видят мутации захваченного массива (`[mut arr]`), поэтому
// все записи порядка вызовов идут через указатель на heap-структуру.

@[heap]
struct MwTrace {
mut:
	items []string
}

fn mw_trace() &MwTrace {
	return &MwTrace{
		items: []string{}
	}
}

fn mw_marker(name string, trace &MwTrace) Middleware {
	return Middleware{
		name:         name
		local_action: fn [name, trace] (handler ActionHandler, def Dyn) ActionHandler {
			// Параметры внешней функции нельзя захватывать напрямую —
			// замыкание получает мусор (см. ловушку в `middlewares_metrics.v`).
			n := name
			tr := trace
			return fn [handler, n, tr] (ctx &Context) !AnyValue {
				unsafe {
					tr.items << 'before:${n}'
				}
				res := handler(ctx)!
				unsafe {
					tr.items << 'after:${n}'
				}
				return res
			}
		}
	}
}

fn mw_action(name string) Dyn {
	return Dyn({
		'name': Dyn(name)
	})
}

fn test_middleware_handler_empty() {
	mut h := new_middleware_handler()
	assert h.count() == 0
	assert !h.has_hook('local_action')
	assert h.hooks('local_action').len == 0
}

fn test_middleware_handler_add_registers_hooks() {
	mut h := new_middleware_handler()
	trace := mw_trace()
	h.add(mw_marker('A', trace))

	assert h.count() == 1
	assert h.has_hook('local_action')
	assert h.hook_count('local_action') == 1
	// хук не задан — не регистрируется
	assert !h.has_hook('started')
}

fn test_middleware_handler_wrap_order() {
	mut h := new_middleware_handler()
	trace := mw_trace()
	h.add(mw_marker('A', trace))
	h.add(mw_marker('B', trace))

	mut ctx := new_context(none, none)
	handler := h.wrap_handler('local_action', fn (ctx &Context) !AnyValue {
		return any_value(Dyn('ok'))
	}, mw_action('math.add'))
	res := handler(&ctx)!

	assert as_string(res.value) == 'ok'
	assert trace.items.len == 4
	// последний зарегистрированный — внешний (как reduce в JS)
	assert trace.items[0] == 'before:B'
	assert trace.items[1] == 'before:A'
	assert trace.items[2] == 'after:A'
	assert trace.items[3] == 'after:B'
}

fn test_middleware_handler_wrap_event() {
	mut h := new_middleware_handler()
	calls := mw_trace()
	h.add(Middleware{
		name:        'Ev'
		local_event: fn [calls] (handler EventHandler, def Dyn) EventHandler {
			unsafe {
				calls.items << 'wrap'
			}
			return handler
		}
	})

	mut ctx := new_context(none, none)
	handler := h.wrap_event_handler('local_event', fn (ctx &Context) !AnyValue {
		return any_value(Dyn(1))
	}, Dyn({
		'name': Dyn('user.created')
	}))
	handler(&ctx)!

	assert calls.items.len == 1
	assert calls.items[0] == 'wrap'
	assert h.has_hook('local_event')
}

fn test_middleware_handler_call_handlers_order() {
	mut h := new_middleware_handler()
	order := mw_trace()
	for name in ['X', 'Y', 'Z'] {
		h.add(Middleware{
			name:    name
			started: fn [name, order] (arg Dyn) ! {
				unsafe {
					order.items << name
				}
			}
		})
	}

	h.call_handlers('started', Dyn('broker'), false)!
	assert order.items.len == 3
	assert order.items[0] == 'X'
	assert order.items[1] == 'Y'
	assert order.items[2] == 'Z'

	rev := mw_trace()
	mut h2 := new_middleware_handler()
	for name in ['X', 'Y'] {
		h2.add(Middleware{
			name:    name
			stopped: fn [name, rev] (arg Dyn) ! {
				unsafe {
					rev.items << name
				}
			}
		})
	}
	h2.call_handlers('stopped', Dyn(''), true)!
	assert rev.items.len == 2
	assert rev.items[0] == 'Y'
	assert rev.items[1] == 'X'
}

fn test_middleware_handler_call_handlers_error_stops() {
	mut h := new_middleware_handler()
	after := mw_trace()
	h.add(Middleware{
		name:    'Fails'
		started: fn (arg Dyn) ! {
			return IError(moleculer_error('boom', 500, 'TEST', map[string]Dyn{}))
		}
	})
	h.add(Middleware{
		name:    'After'
		started: fn [after] (arg Dyn) ! {
			unsafe {
				after.items << 'ran'
			}
		}
	})

	if _ := h.call_handlers('started', Dyn(''), false) {
		assert false, 'ожидалась ошибка'
	}
	assert after.items.len == 0, 'цепочка должна прерваться на ошибке'
}

fn test_middleware_handler_service_hooks() {
	mut h := new_middleware_handler()
	seen := mw_trace()
	h.add(Middleware{
		name:            'Svc'
		service_created: fn [seen] (svc Dyn) ! {
			unsafe {
				seen.items << 'created'
			}
		}
		service_started: fn [seen] (svc Dyn) ! {
			unsafe {
				seen.items << 'started'
			}
		}
	})

	h.call_service_handlers('service_created', Dyn('svc'), false)!
	h.call_service_handlers('service_started', Dyn('svc'), false)!
	assert seen.items.len == 2
	assert seen.items[0] == 'created'
	assert seen.items[1] == 'started'
}

fn test_middleware_handler_interceptor() {
	mut h := new_middleware_handler()
	// перехватчик подменяет middleware: добавляет имя с префиксом
	h.set_interceptor('local_action', fn (mw Middleware, hook string) Middleware {
		_ = hook
		return Middleware{
			name:         'Wrapped(' + mw.name + ')'
			local_action: mw.local_action
		}
	})
	trace := mw_trace()
	h.add(mw_marker('A', trace))

	hooks := h.hooks('local_action')
	assert hooks.len == 1
	assert hooks[0].name == 'Wrapped(A)'
}

fn test_middleware_handler_add_named() {
	mut h := new_middleware_handler()
	h.add_named('Timeout')!
	assert h.count() == 1
	assert h.has_hook('local_action')

	if _ := h.add_named('NoSuchMiddleware') {
		assert false, 'ожидалась ошибка для неизвестного имени'
	}
}

fn test_middleware_handler_add_dyn_string() {
	mut h := new_middleware_handler()
	h.add_dyn(Dyn('ActionHook'))!
	assert h.count() == 1

	if _ := h.add_dyn(Dyn(42)) {
		assert false, 'ожидалась ошибка для неверного типа'
	}
}

fn test_middleware_handler_add_factory() {
	mut h := new_middleware_handler()
	h.add_factory(fn (b BrokerAPI) Middleware {
		_ = b
		return Middleware{
			name: 'FromFactory'
		}
	}, none_broker_api())
	assert h.count() == 1
	assert h.list.items[0].name == 'FromFactory'
}

fn test_middleware_handler_wrap_method() {
	mut h := new_middleware_handler()
	h.add(Middleware{
		name:    'Caller'
		methods: {
			'call': fn (next MethodHandler) MethodHandler {
				inner := next
				return fn [inner] (args []Dyn) !Dyn {
					res := inner(args)!
					return Dyn('wrapped:' + as_string(res))
				}
			}
		}
	})

	base := MethodHandler(fn (args []Dyn) !Dyn {
		return Dyn('base')
	})
	wrapped := h.wrap_method('call', base, false)
	res := wrapped([]Dyn{})!
	assert as_string(res) == 'wrapped:base'
}

fn test_middleware_registry_names() {
	r := new_middleware_registry()
	assert r.count() == 19
	names := r.names()
	assert names.len == 19
	assert r.has('ActionHook')
	assert r.has('Transmit.Encryption')
	assert r.has('Debugging.TransitLogger')
	// порядок `builtin_middleware_names` — порядок JS-объекта
	js_order := builtin_middleware_names()
	assert js_order.len == 19
	assert js_order[0] == 'ActionHook'
	assert js_order[18] == 'Debugging.ActionLogger'
}

fn test_middleware_registry_resolve_all() {
	r := new_middleware_registry()
	for name in builtin_middleware_names() {
		factory := r.get(name) or {
			assert false, 'не найдена фабрика ${name}'
			continue
		}
		mw := factory(none_broker_api())
		assert mw.name != '', 'middleware ${name} без имени'
	}
}

fn test_middleware_registry_register_overrides() {
	mut r := new_middleware_registry()
	r.register('Timeout', fn (_ BrokerAPI) Middleware {
		return Middleware{
			name: 'MyTimeout'
		}
	})
	factory := r.get('Timeout') or {
		assert false, 'нет фабрики'
		return
	}
	assert factory(none_broker_api()).name == 'MyTimeout'
	assert r.count() == 19
}

fn test_resolve_builtin_unknown() {
	assert resolve_builtin('Nope') == none
	factory := resolve_builtin('Retry') or {
		assert false, 'нет Retry'
		return
	}
	assert factory(none_broker_api()).name == 'Retry'
}

fn test_middleware_hook_names_full() {
	mw := Middleware{
		name:                'All'
		local_action:        fn (h ActionHandler, d Dyn) ActionHandler {
			return h
		}
		created:             fn (a Dyn) ! {}
		stopped:             fn (a Dyn) ! {}
		transit_send:        fn (a Dyn) ! {}
		transporter_receive: fn (a Dyn) ! {}
	}
	names := middleware_hook_names(&mw)
	assert names.len == 5
	assert 'local_action' in names
	assert 'created' in names
	assert 'stopped' in names
	assert 'transit_send' in names
	assert 'transporter_receive' in names
}

fn test_middleware_from_hooks_keeps_name_and_created() {
	called := mw_trace()
	hooks := MiddlewareHooks{
		name:    'FromHooks'
		created: fn [called] (broker Dyn) {
			unsafe {
				called.items << as_string(broker)
			}
		}
	}
	mw := middleware_from_hooks(hooks)
	assert mw.name == 'FromHooks'
	mw.created(Dyn('broker'))!
	assert called.items.len == 1
	assert called.items[0] == 'broker'
}

fn test_null_broker_errors() {
	b := none_broker_api()
	assert b.node_id_str() == ''
	if _ := b.call_action('x', Dyn(0), CallingOptions{}) {
		assert false, 'ожидалась ошибка'
	}
}
