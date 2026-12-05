module volfram

// Тесты порта `src/middlewares/context-tracker.js`:
//   * при выключенном трекинге обёртки не создаются;
//   * внутри обработчика виден id контекста и его снимок;
//   * после успеха и после ошибки контекст снимается, активных контекстов нет;
//   * посторонние ключи сессии сохраняются;
//   * вложенный вызов восстанавливает внешний контекст;
//   * event-обёртка и `wait_for_active_contexts` работают.

fn ct_ctx_id_handler() ActionHandler {
	return fn (ctx &Context) !AnyValue {
		return any_value(ctx.id)
	}
}

fn ct_failing_handler() ActionHandler {
	return fn (ctx &Context) !AnyValue {
		return IError(moleculer_error('boom', 500, 'CT', map[string]Dyn{}))
	}
}

// case: unit/middlewares/context-tracker.spec.js#01-should-register-hooks
fn test_context_tracker_registers_hooks() {
	mut storage := new_async_storage(Dyn(0))
	mw := context_tracker_middleware(storage)
	assert mw.name == 'ContextTracker'
	assert mw.local_action != unsafe { nil }
	assert mw.remote_action != unsafe { nil }
	assert mw.local_event != unsafe { nil }
	assert mw.has_hooks()
}

fn test_tracker_options_defaults() {
	opts := ContextTrackerOptions{}
	assert opts.enabled
	assert opts.shutdown_timeout_ms == 5000
}

// case: unit/middlewares/context-tracker.spec.js#02-should-not-wrap-handler-if-tracking-is-disabled
fn test_disabled_tracker_does_not_wrap() {
	mut storage := new_async_storage(Dyn(0))
	mw := context_tracker_middleware_with_options(storage, ContextTrackerOptions{
		enabled: false
	})
	assert !mw.has_hooks()
	h := mw.wrap_local_action(ct_ctx_id_handler(), Dyn(0))
	r := h(&Context{
		id: 'plain'
	}) or { panic('обработчик без трекинга не должен падать') }
	assert as_string(r.value) == 'plain'
	assert active_contexts(storage) == 0
}

// case: unit/middlewares/context-tracker.spec.js#03-should-wrap-handler-if-tracking-is-enabled
fn test_context_visible_inside_handler_and_cleared_after() {
	mut storage := new_async_storage(Dyn(0))
	mw := context_tracker_middleware(storage)
	inside := fn [storage] (ctx &Context) !AnyValue {
		id := tracked_context_id(storage) or { return IError(moleculer_error('no ctx id', 500, 'CT', map[string]Dyn{})) }
		info := current_context(storage) or { return IError(moleculer_error('no ctx', 500, 'CT', map[string]Dyn{})) }
		snap_id := info['id'] or { Dyn('') }
		return any_value('${id}|${as_string(snap_id)}')
	}
	h := mw.wrap_local_action(inside, Dyn('posts.find'))
	r := h(&Context{
		id: 'ctx-1'
	}) or { panic('контекст должен быть виден') }
	assert as_string(r.value) == 'ctx-1|ctx-1'
	assert active_contexts(storage) == 0
	assert !is_context_tracked(storage, 'ctx-1')
	if _ := current_context(storage) {
		assert false, 'сессия должна быть очищена после обработчика'
	}
}

fn test_session_keys_preserved_after_call() {
	mut storage := new_async_storage(Dyn(0))
	storage.set_session_data(map[string]Dyn{'request_id': Dyn('req-9')})
	mw := context_tracker_middleware(storage)
	inside := fn [storage] (ctx &Context) !AnyValue {
		data := storage.get_session_data() or { map[string]Dyn{} }
		rid := data['request_id'] or { Dyn('') }
		cid := data['ctx_id'] or { Dyn('') }
		return any_value('${as_string(rid)}|${as_string(cid)}')
	}
	h := mw.wrap_local_action(inside, Dyn(0))
	r := h(&Context{
		id: 'ctx-2'
	}) or { panic('вызов не должен падать') }
	assert as_string(r.value) == 'req-9|ctx-2'
	data := storage.get_session_data() or { map[string]Dyn{} }
	assert as_string(data['request_id'] or { Dyn('') }) == 'req-9'
	assert 'ctx' !in data
	assert 'ctx_id' !in data
}

fn test_context_cleared_after_error() {
	mut storage := new_async_storage(Dyn(0))
	mw := context_tracker_middleware(storage)
	h := mw.wrap_local_action(ct_failing_handler(), Dyn(0))
	h(&Context{
		id: 'ctx-3'
	}) or {
		assert err.msg() == 'boom'
		assert active_contexts(storage) == 0
		assert !is_context_tracked(storage, 'ctx-3')
		if _ := current_context(storage) {
			assert false, 'после ошибки контекст должен быть снят'
		}
		return
	}
	assert false, 'обработчик обязан вернуть ошибку'
}

fn test_nested_call_restores_outer_context() {
	mut storage := new_async_storage(Dyn(0))
	mw := context_tracker_middleware(storage)
	inner_handler := fn [storage] (ctx &Context) !AnyValue {
		return any_value(tracked_context_id(storage) or { '' })
	}
	inner := mw.wrap_local_action(inner_handler, Dyn(0))
	outer := fn [storage, inner] (ctx &Context) !AnyValue {
		before := tracked_context_id(storage) or { '' }
		r := inner(&Context{
			id: 'inner'
		}) or { return err }
		after := tracked_context_id(storage) or { '' }
		return any_value('${before}>${as_string(r.value)}>${after}')
	}
	h := mw.wrap_local_action(outer, Dyn(0))
	r := h(&Context{
		id: 'outer'
	}) or { panic('вложенный вызов не должен падать') }
	assert as_string(r.value) == 'outer>inner>outer'
	assert active_contexts(storage) == 0
}

fn test_event_wrapper_tracks_context() {
	mut storage := new_async_storage(Dyn(0))
	mw := context_tracker_middleware(storage)
	inside := fn [storage] (ctx &Context) !AnyValue {
		return any_value(tracked_context_id(storage) or { '' })
	}
	h := mw.local_event(inside, Dyn('post.created'))
	r := h(&Context{
		id:         'ev-1'
		event_name: 'post.created'
	}) or { panic('event-обёртка не должна падать') }
	assert as_string(r.value) == 'ev-1'
	assert active_contexts(storage) == 0
}

fn test_active_contexts_and_wait() {
	mut storage := new_async_storage(Dyn(0))
	assert active_contexts(storage) == 0
	assert wait_for_active_contexts(storage, 10)
	// Имитируем «зависший» контекст в чужой сессии.
	storage.store[99] = AsyncStorageItem{
		data:  map[string]Dyn{'ctx': Dyn(map[string]Dyn{'id': Dyn('stuck')}), 'ctx_id': Dyn('stuck')}
		owner: 99
	}
	assert active_contexts(storage) == 1
	assert is_context_tracked(storage, 'stuck')
	assert !is_context_tracked(storage, 'other')
	assert !wait_for_active_contexts(storage, 10)
	storage.store.delete(99)
	assert wait_for_active_contexts(storage, 10)
	assert active_contexts(storage) == 0
}
