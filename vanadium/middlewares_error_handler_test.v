module vanadium

// Тесты порта `src/middlewares/error-handler.js`:
//   * успешный вызов проходит насквозь и не трогает errorHandler;
//   * обычная ошибка превращается в MoleculerError с кодом 500;
//   * исходная MoleculerError сохраняет свой код/имя/тип;
//   * контекст прикрепляется к ошибке;
//   * глобальный обработчик вызывается и его результат/ошибка возвращаются;
//   * event- и remote-обёртки работают так же, как action-обёртки.

fn eh_action_ctx() &Context {
	return &Context{
		id:         'ctx-1'
		request_id: 'req-1'
		action:     Dyn('posts.find')
		service:    Dyn(map[string]Dyn{'full_name': Dyn('posts')})
	}
}

fn eh_event_ctx() &Context {
	return &Context{
		id:         'ev-1'
		request_id: 'req-1'
		event:      Dyn('post.created')
		event_name: 'post.created'
		service:    Dyn(map[string]Dyn{'name': Dyn('posts')})
	}
}

fn eh_ok_handler() ActionHandler {
	return fn (ctx &Context) !AnyValue {
		return any_value(42)
	}
}

fn eh_generic_fail_handler() ActionHandler {
	return fn (ctx &Context) !AnyValue {
		return error('boom')
	}
}

fn eh_moleculer_fail_handler() ActionHandler {
	return fn (ctx &Context) !AnyValue {
		return IError(moleculer_client_error('bad request', 422, 'VALIDATION', map[string]Dyn{}))
	}
}

// eh_inspecting_hook — глобальный обработчик, который «съедает» ошибку и
// возвращает строку с её кодом, id контекста, именем сервиса и цели.
fn eh_inspecting_hook(err MoleculerError, ctx &Context, service ?Dyn, target ?Dyn) !AnyValue {
	mut sname := ''
	if s := service {
		sname = any_display_name(s)
	}
	mut tname := ''
	if t := target {
		tname = any_display_name(t)
	}
	return any_value('handled:${err.code()}:${ctx.id}:${sname}:${tname}')
}

// eh_rejecting_hook — глобальный обработчик, который возвращает свою ошибку.
fn eh_rejecting_hook(err MoleculerError, ctx &Context, service ?Dyn, target ?Dyn) !AnyValue {
	return IError(moleculer_error('hook rejected', 503, 'HOOK', map[string]Dyn{}))
}

fn test_error_handler_registers_hooks() {
	mw := error_handler_middleware()
	assert mw.name == 'ErrorHandler'
	assert mw.local_action != unsafe { nil }
	assert mw.remote_action != unsafe { nil }
	assert mw.local_event != unsafe { nil }
	// remoteEvent в оригинале не задан.
	assert mw.remote_event == unsafe { nil }
	assert mw.has_hooks()
}

fn test_success_passes_through() {
	mw := error_handler_middleware()
	h := mw.wrap_local_action(eh_ok_handler(), Dyn('posts.find'))
	r := h(eh_action_ctx()) or { panic('успешный обработчик не должен падать') }
	assert as_int(r.value) == 42
}

fn test_generic_error_becomes_moleculer_error_500() {
	mw := error_handler_middleware()
	h := mw.wrap_local_action(eh_generic_fail_handler(), Dyn('posts.find'))
	ctx := eh_action_ctx()
	h(ctx) or {
		assert err.code() == 500
		assert err.msg() == 'boom'
		if err is MoleculerError {
			assert err.name == 'MoleculerError'
			assert err.typ == 'ERR_HANDLER'
			// Контекст прикреплён: короткий id и снимок.
			raw_id := err.data['ctx_id'] or { Dyn('') }
			assert as_string(raw_id) == 'ctx-1'
			raw_ctx := err.data['ctx'] or { Dyn(0) }
			if raw_ctx is map[string]Dyn {
				snap_id := raw_ctx['id'] or { Dyn('') }
				assert as_string(snap_id) == 'ctx-1'
				snap_action := raw_ctx['action'] or { Dyn('') }
				assert as_string(snap_action) == 'posts.find'
			} else {
				assert false, 'data[ctx] должен быть снимком контекста'
			}
		} else {
			assert false, 'ошибка должна быть MoleculerError'
		}
		return
	}
	assert false, 'обработчик обязан вернуть ошибку'
}

fn test_moleculer_error_keeps_code_and_type() {
	mw := error_handler_middleware()
	h := mw.wrap_local_action(eh_moleculer_fail_handler(), Dyn('posts.find'))
	h(eh_action_ctx()) or {
		assert err.code() == 422
		assert err.msg() == 'bad request'
		if err is MoleculerError {
			assert err.name == 'MoleculerClientError'
			assert err.typ == 'VALIDATION'
		}
		return
	}
	assert false, 'обработчик обязан вернуть ошибку'
}

fn test_custom_hook_handles_error() {
	mw := error_handler_middleware_with_hook(eh_inspecting_hook)
	h := mw.wrap_local_action(eh_generic_fail_handler(), Dyn('posts.find'))
	r := h(eh_action_ctx()) or { panic('хук должен обработать ошибку') }
	assert as_string(r.value) == 'handled:500:ctx-1:posts:posts.find'
}

fn test_custom_hook_error_propagates() {
	mw := error_handler_middleware_with_hook(eh_rejecting_hook)
	h := mw.wrap_local_action(eh_generic_fail_handler(), Dyn('posts.find'))
	h(eh_action_ctx()) or {
		assert err.code() == 503
		assert err.msg() == 'hook rejected'
		return
	}
	assert false, 'ошибка хука должна вернуться вызывающему'
}

fn test_hook_not_called_on_success() {
	// Хук всегда падает; если он не вызывается на успехе, результат дойдёт.
	mw := error_handler_middleware_with_hook(eh_rejecting_hook)
	h := mw.wrap_local_action(eh_ok_handler(), Dyn('posts.find'))
	r := h(eh_action_ctx()) or { panic('хук не должен вызываться при успехе') }
	assert as_int(r.value) == 42
}

fn test_remote_action_wrapped() {
	mw := error_handler_middleware()
	h := mw.wrap_remote_action(eh_generic_fail_handler(), Dyn('posts.find'))
	h(eh_action_ctx()) or {
		assert err.code() == 500
		return
	}
	assert false, 'remoteAction обязан оборачивать обработчик'
}

fn test_event_error_converted_and_hook_gets_event() {
	mw := error_handler_middleware_with_hook(eh_inspecting_hook)
	h := mw.local_event(eh_generic_fail_handler(), Dyn('post.created'))
	r := h(eh_event_ctx()) or { panic('хук должен обработать ошибку события') }
	assert as_string(r.value) == 'handled:500:ev-1:posts:post.created'
}

fn test_event_generic_error_has_500_and_context() {
	mw := error_handler_middleware()
	h := mw.local_event(eh_generic_fail_handler(), Dyn('post.created'))
	h(eh_event_ctx()) or {
		assert err.code() == 500
		if err is MoleculerError {
			raw_id := err.data['ctx_id'] or { Dyn('') }
			assert as_string(raw_id) == 'ev-1'
		}
		return
	}
	assert false, 'event-обёртка обязана вернуть ошибку'
}
