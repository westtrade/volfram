module vanadium

// Тесты контракта middleware (vanadium/middleware_types.v).

fn add_one_mw() Middleware {
	return Middleware{
		name: 'AddOne'
		local_action: fn (handler ActionHandler, action Dyn) ActionHandler {
			return fn [handler] (ctx &Context) !AnyValue {
				r := handler(ctx) or { return err }
				return any_value(as_int(r.value) + 1)
			}
		}
	}
}

fn double_mw() Middleware {
	return Middleware{
		name: 'Double'
		local_action: fn (handler ActionHandler, action Dyn) ActionHandler {
			return fn [handler] (ctx &Context) !AnyValue {
				r := handler(ctx) or { return err }
				return any_value(as_int(r.value) * 2)
			}
		}
	}
}

fn base_handler() ActionHandler {
	return fn (ctx &Context) !AnyValue {
		return any_value(10)
	}
}

fn test_empty_middleware_has_no_hooks() {
	mw := Middleware{name: 'Empty'}
	assert !mw.has_hooks()
}

fn test_has_hooks_detects_set_hook() {
	mw := add_one_mw()
	assert mw.has_hooks()
	assert mw.local_action != unsafe { nil }
	assert mw.remote_action == unsafe { nil }
}

fn test_wrap_applies_in_registration_order() {
	mut list := MiddlewareList{}
	list.add(add_one_mw())
	list.add(double_mw())
	h := list.wrap_handler(base_handler(), Dyn(0), false)
	r := h(&Context{}) or { panic('err') }
	// (10 + 1) * 2
	assert as_int(r.value) == 22
}

fn test_reverse_order_gives_other_result() {
	mut list := MiddlewareList{}
	list.add(double_mw())
	list.add(add_one_mw())
	h := list.wrap_handler(base_handler(), Dyn(0), false)
	r := h(&Context{}) or { panic('err') }
	// (10 * 2) + 1
	assert as_int(r.value) == 21
}

fn test_remote_hook_not_used_for_local() {
	mut list := MiddlewareList{}
	list.add(add_one_mw())
	h := list.wrap_handler(base_handler(), Dyn(0), true)
	r := h(&Context{}) or { panic('err') }
	// remoteAction не задан — обёртка не применяется
	assert as_int(r.value) == 10
}

// Примечание: изменяемый захват замыкания (`fn [mut x]` / `fn [x]` с `unsafe`) в V 0.5.2
// не пишет обратно, поэтому порядок хуков проверяется по первой вернувшейся ошибке.
fn hook_with_error(name string) LifecycleHook {
	return fn [name] (arg Dyn) ! {
		return IError(moleculer_error(name, 500, 'HOOK', map[string]Dyn{}))
	}
}

fn test_lifecycle_hooks_called_in_order() {
	mut list := MiddlewareList{}
	list.add(Middleware{
		name:    'H1'
		created: hook_with_error('h1')
	})
	list.add(Middleware{
		name:    'H2'
		created: hook_with_error('h2')
	})
	list.call_lifecycle('created', Dyn(0)) or {
		assert err.msg() == 'h1'
		return
	}
	assert false, 'первый хук обязан остановить цепочку'
}

fn test_lifecycle_hook_order_follows_registration() {
	mut list := MiddlewareList{}
	list.add(Middleware{
		name:    'H2'
		created: hook_with_error('h2')
	})
	list.add(Middleware{
		name:    'H1'
		created: hook_with_error('h1')
	})
	list.call_lifecycle('created', Dyn(0)) or {
		assert err.msg() == 'h2'
		return
	}
	assert false, 'порядок хуков должен совпадать с порядком регистрации'
}

fn test_unknown_lifecycle_hook_is_noop() {
	mut list := MiddlewareList{}
	list.add(add_one_mw())
	list.call_lifecycle('unknown_hook', Dyn(0)) or { panic('err') }
	assert true
}

fn test_error_from_hook_is_propagated() {
	mut list := MiddlewareList{}
	list.add(Middleware{
		name: 'Bad'
		started: fn (arg Dyn) ! {
			return IError(moleculer_error('boom', 500, 'BOOM', map[string]Dyn{}))
		}
	})
	list.call_lifecycle('started', Dyn(0)) or {
		assert err.msg() == 'boom'
		return
	}
	assert false, 'ошибка хука обязана дойти до вызывающего'
}
