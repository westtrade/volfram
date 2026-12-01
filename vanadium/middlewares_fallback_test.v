module vanadium

// Тесты порта `src/middlewares/fallback.js`:
//   * успешный вызов не трогает fallback;
//   * fallbackResponse из опций вызова (значение и функция) перекрывает
//     fallback действия, ставит `fallback_result` и метрику;
//   * `action.fallback` строкой разрешается через `resolver`, функцией — через
//     `FallbackResponse`; не-функция даёт MoleculerError с текстом из JS;
//   * fallback-массив — расширение порта: берётся первый разрешимый;
//   * без `action.service` ошибка возвращается как есть;
//   * ошибка fallback-обработчика пробрасывается;
//   * `created()` помечает регистрацию метрики, описание метрики — как в JS.

@[heap]
struct FallbackTestRecorder {
mut:
	logs    []string
	metas   []map[string]Dyn
	metrics []map[string]Dyn
}

fn (r &FallbackTestRecorder) log(message string, meta map[string]Dyn) {
	unsafe {
		r.logs << message
		r.metas << meta.clone()
	}
}

fn (r &FallbackTestRecorder) metric(name string, labels map[string]Dyn, value f64) {
	_ = name
	_ = value
	unsafe {
		r.metrics << labels.clone()
	}
}

// fallback_test_state — состояние middleware без resolver.
fn fallback_test_state(r &FallbackTestRecorder) &FallbackMiddleware {
	return &FallbackMiddleware{
		logger:  r.log
		metrics: r.metric
	}
}

// fallback_test_state_with_resolver — состояние middleware с resolver.
fn fallback_test_state_with_resolver(r &FallbackTestRecorder, resolver FallbackMethodResolver) &FallbackMiddleware {
	return &FallbackMiddleware{
		logger:   r.log
		metrics:  r.metric
		resolver: resolver
	}
}

fn fallback_test_ctx() &Context {
	return &Context{
		id:         'ctx-1'
		request_id: 'req-1'
		params:     Dyn(0)
	}
}

fn fallback_test_action() Dyn {
	mut m := map[string]Dyn{}
	m['name'] = Dyn('posts.find')
	m['service'] = Dyn(map[string]Dyn{'fullName': Dyn('posts')})
	return Dyn(m)
}

fn fallback_test_action_with_fallback(raw Dyn) Dyn {
	mut m := map[string]Dyn{}
	m['name'] = Dyn('posts.find')
	m['service'] = Dyn(map[string]Dyn{'fullName': Dyn('posts')})
	m['fallback'] = raw
	return Dyn(m)
}

fn fallback_test_ok() ActionHandler {
	return fn (ctx &Context) !AnyValue {
		return any_value(Dyn('ok'))
	}
}

fn fallback_test_fail() ActionHandler {
	return fn (ctx &Context) !AnyValue {
		return IError(moleculer_error('db down', 500, 'DB_ERROR', map[string]Dyn{}))
	}
}

fn test_fallback_passes_success_through() {
	r := &FallbackTestRecorder{}
	state := fallback_test_state(r)
	handler := fallback_local_action(state, fallback_test_ok(), fallback_test_action())
	ctx := fallback_test_ctx()
	res := handler(ctx) or {
		assert false, 'unexpected error: ${err}'
		return
	}
	assert as_string(res.value) == 'ok'
	assert r.logs.len == 0
	assert r.metrics.len == 0
	assert !fallback_result(ctx)
	assert state.fallback_count() == 0
}

fn test_fallback_context_response_value() {
	r := &FallbackTestRecorder{}
	state := fallback_test_state(r)
	handler := fallback_local_action(state, fallback_test_fail(), fallback_test_action())
	mut ctx := fallback_test_ctx()
	ctx.options.fallback_res = Dyn('cached')
	res := handler(ctx) or {
		assert false, 'unexpected error: ${err}'
		return
	}
	assert as_string(res.value) == 'cached'
	assert r.logs.len == 1
	assert r.logs[0].contains("posts.find")
	assert as_string(r.metas[0]['err'] or { Dyn('') }) == 'db down'
	assert r.metrics.len == 1
	assert as_string(r.metrics[0]['action'] or { Dyn('') }) == 'posts.find'
	assert fallback_result(ctx)
	assert state.fallback_count() == 1
}

fn test_fallback_context_response_function() {
	r := &FallbackTestRecorder{}
	state := fallback_test_state(r)
	handler := fallback_local_action(state, fallback_test_fail(), fallback_test_action())
	mut ctx := fallback_test_ctx()
	ctx.options.fallback_res = Dyn(fallback_response_fn(fn (c &Context, err IError) !AnyValue {
		_ = c
		assert fallback_error_message(err) == 'db down'
		return any_value(Dyn('ctx-fn'))
	}))
	res := handler(ctx) or {
		assert false, 'unexpected error: ${err}'
		return
	}
	assert as_string(res.value) == 'ctx-fn'
	assert fallback_result(ctx)
}

fn test_fallback_action_string_resolved_by_resolver() {
	r := &FallbackTestRecorder{}
	resolver := fn (service Dyn, method_name string) ?FallbackHandler {
		assert method_name == 'onError'
		// `service` здесь — сам объект сервиса, поэтому `fullName` читаем напрямую
		// (`action_service_name` ждёт описание действия с полем `service`).
		assert action_str(service, 'fullName') == 'posts'
		return fn (c &Context, err IError) !AnyValue {
			_ = c
			assert fallback_error_message(err) == 'db down'
			return any_value(Dyn('resolved'))
		}
	}
	state := fallback_test_state_with_resolver(r, resolver)
	handler := fallback_local_action(state, fallback_test_fail(), fallback_test_action_with_fallback(Dyn('onError')))
	ctx := fallback_test_ctx()
	res := handler(ctx) or {
		assert false, 'unexpected error: ${err}'
		return
	}
	assert as_string(res.value) == 'resolved'
	assert r.metrics.len == 1
	assert as_string(r.metrics[0]['service'] or { Dyn('') }) == 'posts'
	assert as_string(r.metrics[0]['action'] or { Dyn('') }) == 'posts.find'
	assert fallback_result(ctx)
}

fn test_fallback_action_function() {
	r := &FallbackTestRecorder{}
	state := fallback_test_state(r)
	handler := fallback_local_action(state, fallback_test_fail(), fallback_test_action_with_fallback(Dyn(fallback_response_fn(fn (c &Context, err IError) !AnyValue {
		_ = c
		_ = err
		return any_value(Dyn('action-fn'))
	}))))
	ctx := fallback_test_ctx()
	res := handler(ctx) or {
		assert false, 'unexpected error: ${err}'
		return
	}
	assert as_string(res.value) == 'action-fn'
	assert r.metrics.len == 1
}

fn test_fallback_action_invalid_name() {
	r := &FallbackTestRecorder{}
	state := fallback_test_state(r)
	handler := fallback_local_action(state, fallback_test_fail(), fallback_test_action_with_fallback(Dyn('missing')))
	ctx := fallback_test_ctx()
	handler(ctx) or {
		assert err is MoleculerError
		e := err as MoleculerError
		assert e.error_code == 500
		assert e.message.contains("The 'fallback' of 'posts.find' action is not a Function or valid method name: missing")
		assert r.metrics.len == 0
		assert !fallback_result(ctx)
		return
	}
	assert false, 'expected invalid fallback error'
}

fn test_fallback_action_array_picks_first_resolvable() {
	r := &FallbackTestRecorder{}
	resolver := fn (service Dyn, method_name string) ?FallbackHandler {
		_ = service
		if method_name == 'second' {
			return fn (c &Context, err IError) !AnyValue {
				_ = c
				_ = err
				return any_value(Dyn('second'))
			}
		}
		return none
	}
	state := fallback_test_state_with_resolver(r, resolver)
	mut candidates := []Dyn{}
	candidates << Dyn('first')
	candidates << Dyn('second')
	handler := fallback_local_action(state, fallback_test_fail(), fallback_test_action_with_fallback(Dyn(candidates)))
	ctx := fallback_test_ctx()
	res := handler(ctx) or {
		assert false, 'unexpected error: ${err}'
		return
	}
	assert as_string(res.value) == 'second'
}

fn test_fallback_action_without_service_keeps_error() {
	r := &FallbackTestRecorder{}
	state := fallback_test_state(r)
	mut action_map := map[string]Dyn{}
	action_map['name'] = Dyn('posts.find')
	action_map['fallback'] = Dyn('onError')
	handler := fallback_local_action(state, fallback_test_fail(), Dyn(action_map))
	ctx := fallback_test_ctx()
	handler(ctx) or {
		assert err is MoleculerError
		assert (err as MoleculerError).message == 'db down'
		assert r.logs.len == 0
		return
	}
	assert false, 'expected original error'
}

fn test_fallback_context_response_wins_over_action() {
	r := &FallbackTestRecorder{}
	state := fallback_test_state(r)
	handler := fallback_local_action(state, fallback_test_fail(), fallback_test_action_with_fallback(Dyn(fallback_response_fn(fn (c &Context, err IError) !AnyValue {
		_ = c
		_ = err
		return any_value(Dyn('action-fn'))
	}))))
	mut ctx := fallback_test_ctx()
	ctx.options.fallback_res = Dyn('ctx-value')
	res := handler(ctx) or {
		assert false, 'unexpected error: ${err}'
		return
	}
	assert as_string(res.value) == 'ctx-value'
}

fn test_fallback_handler_error_propagates() {
	r := &FallbackTestRecorder{}
	state := fallback_test_state(r)
	handler := fallback_local_action(state, fallback_test_fail(), fallback_test_action_with_fallback(Dyn(fallback_response_fn(fn (c &Context, err IError) !AnyValue {
		_ = c
		_ = err
		return IError(moleculer_error('fallback broke', 502, 'FALLBACK', map[string]Dyn{}))
	}))))
	ctx := fallback_test_ctx()
	handler(ctx) or {
		assert err is MoleculerError
		assert (err as MoleculerError).message == 'fallback broke'
		return
	}
	assert false, 'expected fallback error'
}

fn test_fallback_created_marks_registration() {
	r := &FallbackTestRecorder{}
	state := fallback_test_state(r)
	mw := fallback_middleware_from(state)
	assert !state.registration()
	mw.created(Dyn(0)) or { assert false, 'created failed: ${err}' }
	assert state.registration()
	reg := fallback_metric_registration()
	assert reg.name == moleculer_request_fallback_total
	assert reg.typ == 'counter'
	assert reg.label_names.len == 2
	assert reg.description == 'Number of fallbacked requests'
}

fn test_fallback_remote_action_wraps_too() {
	r := &FallbackTestRecorder{}
	state := fallback_test_state(r)
	handler := fallback_remote_action(state, fallback_test_fail(), fallback_test_action_with_fallback(Dyn(fallback_response_fn(fn (c &Context, err IError) !AnyValue {
		_ = c
		_ = err
		return any_value(Dyn('remote-fn'))
	}))))
	ctx := fallback_test_ctx()
	res := handler(ctx) or {
		assert false, 'unexpected error: ${err}'
		return
	}
	assert as_string(res.value) == 'remote-fn'
}
