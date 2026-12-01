module vanadium

// Тесты поведения `middlewares_action_hook.v`
// (порт `src/middlewares/action-hook.js`).
//
// Проверяем контракт JS-spec `test/unit/middlewares/action-hook.spec.js`:
// порядок before/after/error-хуков, глобальный `"*"`, шаблоны с `|` и `*`,
// хуки сервиса и действия, замену результата и проброс/восстановление ошибки.

// ---- журнал шагов ----
//
// Замыкания в V не пишут обратно в захваченную переменную, поэтому журнал
// живёт в куче, а замыкания держат указатель.

@[heap]
struct AhFlow {
mut:
	steps []string
}

fn (mut f AhFlow) add(step string) {
	f.steps << step
}

fn (f &AhFlow) joined() string {
	return f.steps.join(',')
}

fn ah_ctx(first int) &Context {
	mut params := map[string]Dyn{}
	params['first'] = Dyn(first)
	mut meta := map[string]Dyn{}
	meta['user'] = Dyn('john')
	return &Context{
		id:     'ctx-1'
		params: Dyn(params)
		meta:   meta
	}
}

fn ah_clone_map(src map[string]Dyn) map[string]Dyn {
	mut out := map[string]Dyn{}
	for k, v in src {
		out[k] = v
	}
	return out
}

fn ah_ok_handler(flow &AhFlow, out map[string]Dyn) ActionHandler {
	return fn [flow, out] (ctx &Context) !AnyValue {
		p := as_map(ctx.params)
		first := as_int(p['first'] or { Dyn(0) })
		second := as_int(p['second'] or { Dyn(0) })
		flow.add('handler-${first}-${second}')
		return any_value(Dyn(out))
	}
}

// ---- 1. без хуков обработчик не оборачивается ----

fn test_action_hook_without_hooks_returns_handler() {
	mw := action_hook_middleware()
	assert mw.name == 'ActionHook'
	assert mw.local_action != unsafe { nil }
	assert mw.remote_action == unsafe { nil }

	flow := &AhFlow{}
	handler := ah_ok_handler(flow, map[string]Dyn{'a': Dyn(100)})
	wrapped := mw.wrap_local_action(handler, Dyn(ActionHookTarget{
		name: 'find'
	}))
	// Пустое описание — тот же обработчик (JS: `return handler`).
	assert voidptr(wrapped) == voidptr(handler)

	res := wrapped(ah_ctx(1)) or { panic(err) }
	assert as_int(as_map(res.value)['a'] or { Dyn(0) }) == 100
	assert flow.joined() == 'handler-1-0'
}

// ---- 2. порядок before/after: сервис `*`, шаблон, действие ----

fn test_action_hook_order_and_result_replacement() {
	flow := &AhFlow{}
	mut sh := ActionHooks{}
	sh.add_before('*', fn [flow] (ctx &Context) ?Dyn {
		flow.add('before-all')
		mut p := ah_clone_map(as_map(ctx.params))
		p['hundred'] = Dyn(100)
		return none
	})
	sh.add_before('find', fn [flow] (ctx &Context) ?Dyn {
		flow.add('before-find')
		mut p := ah_clone_map(as_map(ctx.params))
		p['second'] = Dyn(2)
		return none
	})
	sh.add_after('find', fn [flow] (ctx &Context, res Dyn) !AnyValue {
		flow.add('after-find')
		mut m := ah_clone_map(as_map(res))
		m['b'] = Dyn(200)
		return any_value(Dyn(m))
	})
	sh.add_after('*', fn [flow] (ctx &Context, res Dyn) !AnyValue {
		flow.add('after-all')
		mut m := ah_clone_map(as_map(res))
		m['x'] = Dyn(999)
		return any_value(Dyn(m))
	})

	mut ah := ActionHooks{}
	ah.add_before('*', fn [flow] (ctx &Context) ?Dyn {
		flow.add('before-action')
		return none
	})
	ah.add_after('*', fn [flow] (ctx &Context, res Dyn) !AnyValue {
		flow.add('after-action')
		mut m := ah_clone_map(as_map(res))
		m['c'] = Dyn(300)
		return any_value(Dyn(m))
	})

	mw := action_hook_middleware()
	wrapped := mw.wrap_local_action(ah_ok_handler(flow, map[string]Dyn{'a': Dyn(100)}),
		Dyn(ActionHookTarget{
		name:          'find'
		service_hooks: sh
		action_hooks:  ah
	}))
	res := wrapped(ah_ctx(1)) or { panic(err) }

	assert flow.joined() == 'before-all,before-find,before-action,handler-1-0,after-action,after-find,after-all'
	m := as_map(res.value)
	assert as_int(m['a'] or { Dyn(0) }) == 100
	assert as_int(m['b'] or { Dyn(0) }) == 200
	assert as_int(m['c'] or { Dyn(0) }) == 300
	assert as_int(m['x'] or { Dyn(0) }) == 999
}

// ---- 3. несколько хуков на шаблон и альтернативы через `|` ----

fn test_action_hook_multiple_hooks_and_alternatives() {
	flow := &AhFlow{}
	mut sh := ActionHooks{}
	sh.add_before('find', fn [flow] (ctx &Context) ?Dyn {
		flow.add('find-1')
		return none
	})
	sh.add_before('find', fn [flow] (ctx &Context) ?Dyn {
		flow.add('find-2')
		return none
	})
	sh.add_before('find|invalid', fn [flow] (ctx &Context) ?Dyn {
		flow.add('alt')
		return none
	})
	sh.add_before('invalid1|invalid2', fn [flow] (ctx &Context) ?Dyn {
		flow.add('never')
		return none
	})
	sh.add_before('fin*', fn [flow] (ctx &Context) ?Dyn {
		flow.add('wildcard')
		return none
	})

	mw := action_hook_middleware()
	wrapped := mw.wrap_local_action(ah_ok_handler(flow, map[string]Dyn{}),
		Dyn(ActionHookTarget{
		name:          'find'
		service_hooks: sh
	}))
	wrapped(ah_ctx(1)) or { panic(err) }
	assert flow.joined() == 'find-1,find-2,alt,wildcard,handler-1-0'
}

// ---- 4. before-хук может вернуть значение и прервать вызов (расширение) ----

fn test_action_hook_before_can_short_circuit() {
	flow := &AhFlow{}
	mut sh := ActionHooks{}
	sh.add_before('*', fn [flow] (ctx &Context) ?Dyn {
		flow.add('before')
		return Dyn('short')
	})
	sh.add_after('*', fn [flow] (ctx &Context, res Dyn) !AnyValue {
		flow.add('after')
		return any_value(Dyn('${as_string(res)}-after'))
	})

	mw := action_hook_middleware()
	wrapped := mw.wrap_local_action(ah_ok_handler(flow, map[string]Dyn{}),
		Dyn(ActionHookTarget{
		name:          'find'
		service_hooks: sh
	}))
	res := wrapped(ah_ctx(1)) or { panic(err) }
	// Обработчик не вызван, after-хук выполняется как обычно.
	assert flow.joined() == 'before,after'
	assert as_string(res.value) == 'short-after'
}

// ---- 5. ошибка: действие → сервис → `*`, ошибка пробрасывается ----

fn test_action_hook_error_chain() {
	flow := &AhFlow{}
	mut sh := ActionHooks{}
	sh.add_error('find', fn [flow] (ctx &Context, err IError) !AnyValue {
		flow.add('error-find')
		return IError(ah_with_data(err, 'a', 100))
	})
	sh.add_error('*', fn [flow] (ctx &Context, err IError) !AnyValue {
		flow.add('error-all')
		return IError(ah_with_data(err, 'x', 999))
	})
	mut ah := ActionHooks{}
	ah.add_error('*', fn [flow] (ctx &Context, err IError) !AnyValue {
		flow.add('error-action')
		return IError(err)
	})

	mw := action_hook_middleware()
	handler := fn [flow] (ctx &Context) !AnyValue {
		flow.add('handler')
		return IError(moleculer_error('Simple error', 500, 'SIMPLE', map[string]Dyn{}))
	}
	wrapped := mw.wrap_local_action(handler, Dyn(ActionHookTarget{
		name:          'find'
		service_hooks: sh
		action_hooks:  ah
	}))
	if _ := wrapped(ah_ctx(1)) {
		assert false, 'expected an error'
	} else {
		assert err.msg() == 'Simple error'
		merr := err as MoleculerError
		assert as_int(merr.data['a'] or { Dyn(0) }) == 100
		assert as_int(merr.data['x'] or { Dyn(0) }) == 999
	}
	assert flow.joined() == 'handler,error-action,error-find,error-all'
}

// ah_with_data — копия ошибки с дополнительным полем data (JS: `err.a = 100`).
fn ah_with_data(err IError, key string, value int) MoleculerError {
	mut merr := if err is MoleculerError {
		err
	} else {
		moleculer_error(err.msg(), 500, 'SIMPLE', map[string]Dyn{})
	}
	mut data := map[string]Dyn{}
	for k, v in merr.data {
		data[k] = v
	}
	data[key] = Dyn(value)
	merr.data = data
	return merr
}

// ---- 6. error-хук может восстановить вызов ----

fn test_action_hook_error_recovery() {
	mut ah := ActionHooks{}
	ah.add_error('*', fn (ctx &Context, err IError) !AnyValue {
		return any_value(Dyn('recovered:${err.msg()}'))
	})

	mw := action_hook_middleware()
	handler := fn (ctx &Context) !AnyValue {
		return IError(moleculer_error('boom', 500, 'BOOM', map[string]Dyn{}))
	}
	wrapped := mw.wrap_local_action(handler, Dyn(ActionHookTarget{
		name:         'find'
		action_hooks: ah
	}))
	res := wrapped(ah_ctx(1)) or { panic(err) }
	assert as_string(res.value) == 'recovered:boom'
}

// ---- 7. ошибка after-хука уходит в error-хуки ----

fn test_action_hook_after_error_goes_to_error_hooks() {
	flow := &AhFlow{}
	mut ah := ActionHooks{}
	ah.add_after('*', fn [flow] (ctx &Context, res Dyn) !AnyValue {
		flow.add('after')
		return IError(moleculer_error('after failed', 500, 'AFTER', map[string]Dyn{}))
	})
	ah.add_error('*', fn [flow] (ctx &Context, err IError) !AnyValue {
		flow.add('error')
		return any_value(Dyn('caught:${err.msg()}'))
	})

	mw := action_hook_middleware()
	wrapped := mw.wrap_local_action(ah_ok_handler(flow, map[string]Dyn{}),
		Dyn(ActionHookTarget{
		name:         'find'
		action_hooks: ah
	}))
	res := wrapped(ah_ctx(1)) or { panic(err) }
	assert flow.joined() == 'handler-1-0,after,error'
	assert as_string(res.value) == 'caught:after failed'
}

// ---- 8. JS-форма описания действия: rawName, service.schema.hooks, hooks ----

fn test_action_hook_map_action_description() {
	flow := &AhFlow{}
	mut sh := ActionHooks{}
	sh.add_before('find-*', fn [flow] (ctx &Context) ?Dyn {
		flow.add('before-raw')
		return none
	})
	mut ah := ActionHooks{}
	ah.add_before('*', fn [flow] (ctx &Context) ?Dyn {
		flow.add('before-action')
		return none
	})

	mut schema := map[string]Dyn{}
	schema['hooks'] = Dyn(sh)
	mut service := map[string]Dyn{}
	service['schema'] = Dyn(schema)
	mut action := map[string]Dyn{}
	action['name'] = Dyn('posts.find-post')
	action['rawName'] = Dyn('find-post')
	action['hooks'] = Dyn(ah)
	action['service'] = Dyn(service)

	target := resolve_action_hook_target(Dyn(action))
	assert target.name == 'find-post'
	assert target.service_hooks.before.len == 1
	assert target.action_hooks.before.len == 1

	mw := action_hook_middleware()
	wrapped := mw.wrap_local_action(ah_ok_handler(flow, map[string]Dyn{}), Dyn(action))
	wrapped(ah_ctx(1)) or { panic(err) }
	// Шаблон `find-*` сверяется с rawName, как `action.rawName || action.name`.
	assert flow.joined() == 'before-raw,before-action,handler-1-0'
}

// ---- 9. шаблоны: `*` не глобальный, `**`, альтернативы ----

fn test_action_hook_pattern_matching() {
	assert hook_pattern_matches('find', 'find')
	assert hook_pattern_matches('find', 'find|list')
	assert hook_pattern_matches('find', 'fin*')
	assert hook_pattern_matches('find', '**')
	assert !hook_pattern_matches('find', 'list')
	assert !hook_pattern_matches('find', '*')
	assert !hook_pattern_matches('find-post', 'find')

	mut h := ActionHooks{}
	h.add_before('*', fn (ctx &Context) ?Dyn {
		return none
	})
	h.add_before('find|list', fn (ctx &Context) ?Dyn {
		return none
	})
	h.add_before('list', fn (ctx &Context) ?Dyn {
		return none
	})
	assert h.before_hooks('find').len == 2 // `*` + `find|list`
	assert h.before_hooks('list').len == 3 // `*` + `find|list` + `list`
	assert h.matched_before_patterns('find') == ['*', 'find|list']
	assert h.is_empty() == false
	assert ActionHooks{}.is_empty()
}

// ---- 10. логгер получает debug-сообщение только при наличии хуков ----

@[heap]
struct AhLog {
mut:
	lines []string
}

fn (mut l AhLog) log(level string, message string) {
	l.lines << '${level}:${message}'
}

fn test_action_hook_logs_when_hooks_exist() {
	log := &AhLog{}
	mut sh := ActionHooks{}
	sh.add_before('find', fn (ctx &Context) ?Dyn {
		return none
	})
	mw := action_hook_middleware_with_logger(log.log)
	wrapped := mw.wrap_local_action(ah_ok_handler(&AhFlow{}, map[string]Dyn{}),
		Dyn(ActionHookTarget{
		name:          'find'
		service_hooks: sh
	}))
	wrapped(ah_ctx(1)) or { panic(err) }
	assert log.lines.len == 1
	assert log.lines[0].contains('debug:')
	assert log.lines[0].contains("'find'")

	// Без хуков — ни одного лога.
	mw2 := action_hook_middleware_with_logger(log.log)
	plain := mw2.wrap_local_action(ah_ok_handler(&AhFlow{}, map[string]Dyn{}),
		Dyn(ActionHookTarget{
		name: 'find'
	}))
	plain(ah_ctx(1)) or { panic(err) }
	assert log.lines.len == 1
}
