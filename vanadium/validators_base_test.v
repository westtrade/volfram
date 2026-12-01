module vanadium

// Тесты порта `src/validators/base.js` (vanadium/validators_base.v).

// make_compile — CompileFn, который либо пропускает, либо отклоняет параметры.
fn make_compile(fail bool) CompileFn {
	return fn [fail] (schema Dyn) ValidatorChecker {
		_ = schema
		return ValidatorChecker{
			run: fn [fail] (params map[string]Dyn, vctx ValidatorCheckContext) !ValidatorResult {
				_ = params
				_ = vctx
				if fail {
					mut e := map[string]Dyn{}
					e['field'] = Dyn('name')
					e['type'] = Dyn('required')
					return invalid_result([e])
				}
				return valid_result()
			}
		}
	}
}

// make_handler — обработчик, возвращающий число полученных параметров.
fn make_handler() ActionHandler {
	return fn (ctx &Context) !AnyValue {
		mut n := 0
		if is_map(ctx.params) {
			n = as_map(ctx.params).len
		}
		return any_value(Dyn(n))
	}
}

// make_action — описание действия/события со схемой в поле `params`.
fn make_action(name string) map[string]Dyn {
	mut action := map[string]Dyn{}
	action['name'] = Dyn(name)
	mut schema := map[string]Dyn{}
	schema['name'] = Dyn('string')
	action['params'] = Dyn(schema)
	return action
}

fn test_opts_defaults() {
	v := new_validator_base()
	assert v.opts.param_name == 'params'
	assert v.broker is string == false

	v2 := new_validator_base(ValidatorOpts{
		param_name: 'event'
	})
	assert v2.opts.param_name == 'event'

	// Пустое имя поля откатывается к дефолту, как _.defaultsDeep.
	v3 := new_validator_base(ValidatorOpts{
		param_name: ''
	})
	assert v3.opts.param_name == 'params'
}

fn test_init_sets_broker() {
	mut v := new_validator_base()
	v.init(Dyn('broker-1'))
	assert as_string(v.broker) == 'broker-1'
}

fn test_abstract_methods() {
	v := new_validator_base()

	checker := v.compile(map[string]Dyn{})
	mut msg := ''
	_ := checker.run(map[string]Dyn{}, ValidatorCheckContext{
		meta: Dyn(0)
	}) or {
		msg = err.msg()
		valid_result()
	}
	assert msg == 'Abstract method'

	msg = ''
	_ := v.validate(map[string]Dyn{}, map[string]Dyn{}) or { msg = err.msg() }
	assert msg == 'Abstract method'

	msg = ''
	_ := v.convert_schema_to_moleculer(map[string]Dyn{}) or { msg = err.msg() }
	assert msg == 'Abstract method'
}

fn test_middleware_shape() {
	v := new_validator_base()
	mw := v.middleware(Dyn('broker'))
	assert mw.name == 'Validator'
	assert mw.local_action != unsafe { nil }
	assert mw.local_event != unsafe { nil }
	assert mw.has_hooks()
}

fn test_passthrough_without_schema() {
	v := new_validator_base()
	// compile не должен вызываться, если схемы нет.
	never := fn (schema Dyn) ValidatorChecker {
		assert false, 'compile не должен вызываться без схемы'
		return ValidatorChecker{}
	}
	mw := v.middleware_with(Dyn('broker'), never)
	handler := make_handler()

	mut action := map[string]Dyn{}
	action['name'] = Dyn('no.schema')
	wrapped := mw.local_action(handler, Dyn(action))
	mut ctx := Context{
		node_id: 'node-1'
	}
	res := wrapped(&ctx)!
	assert as_int(res.value) == 0

	// Схема не объект (строка) — тоже passthrough.
	action['params'] = Dyn('not-a-schema')
	wrapped2 := mw.local_action(handler, Dyn(action))
	res2 := wrapped2(&ctx)!
	assert as_int(res2.value) == 0
}

fn test_action_valid_params_calls_handler() {
	v := new_validator_base()
	mw := v.middleware_with(Dyn('broker'), make_compile(false))
	handler := make_handler()
	wrapped := mw.local_action(handler, Dyn(make_action('math.add')))

	mut params := map[string]Dyn{}
	params['a'] = Dyn(1)
	params['b'] = Dyn(2)
	mut ctx := Context{
		node_id: 'node-1'
		params:  Dyn(params)
	}
	res := wrapped(&ctx)!
	assert as_int(res.value) == 2
}

fn test_action_invalid_params_returns_validation_error() {
	v := new_validator_base()
	mw := v.middleware_with(Dyn('broker'), make_compile(true))
	handler := make_handler()
	wrapped := mw.local_action(handler, Dyn(make_action('math.add')))

	mut ctx := Context{
		node_id: 'node-7'
		params:  Dyn(map[string]Dyn{})
	}
	_ := wrapped(&ctx) or {
		e := err as MoleculerError
		assert e.name == 'ValidationError'
		assert e.code() == 422
		assert e.typ == 'VALIDATION_ERROR'
		assert e.message == 'Parameters validation error!'
		errs := as_array(e.data['errors'])
		assert errs.len == 1
		first := as_map(errs[0])
		assert as_string(first['field']) == 'name'
		assert as_string(first['type']) == 'required'
		// Object.assign(data, { nodeID, action: ctx.action.name })
		assert as_string(first['nodeID']) == 'node-7'
		assert as_string(first['action']) == 'math.add'
		assert 'event' !in first
		any_value(Dyn(0))
	}
}

fn test_event_invalid_params_has_event_name() {
	v := new_validator_base()
	mw := v.middleware_with(Dyn('broker'), make_compile(true))
	handler := make_handler()
	wrapped := mw.local_event(handler, Dyn(make_action('user.created')))

	mut ctx := Context{
		node_id: 'node-2'
	}
	_ := wrapped(&ctx) or {
		e := err as MoleculerError
		errs := as_array(e.data['errors'])
		first := as_map(errs[0])
		assert as_string(first['nodeID']) == 'node-2'
		assert as_string(first['event']) == 'user.created'
		assert 'action' !in first
		any_value(Dyn(0))
	}
}

fn test_custom_param_name() {
	v := new_validator_base(ValidatorOpts{
		param_name: 'data'
	})
	mw := v.middleware_with(Dyn('broker'), make_compile(false))
	handler := make_handler()

	// Схема лежит в `data`, а не в `params`.
	mut action := map[string]Dyn{}
	action['name'] = Dyn('custom')
	mut schema := map[string]Dyn{}
	schema['x'] = Dyn('number')
	action['data'] = Dyn(schema)

	wrapped := mw.local_action(handler, Dyn(action))
	mut params := map[string]Dyn{}
	params['x'] = Dyn(5)
	mut ctx := Context{
		node_id: 'node-3'
		params:  Dyn(params)
	}
	res := wrapped(&ctx)!
	assert as_int(res.value) == 1

	// Без схемы в `data` — passthrough.
	wrapped2 := mw.local_action(handler, Dyn(map[string]Dyn{}))
	res2 := wrapped2(&ctx)!
	assert as_int(res2.value) == 1
}

fn test_missing_params_passed_as_empty_map() {
	v := new_validator_base()
	mw := v.middleware_with(Dyn('broker'), fn (schema Dyn) ValidatorChecker {
		_ = schema
		return ValidatorChecker{
			run: fn (params map[string]Dyn, vctx ValidatorCheckContext) !ValidatorResult {
				// ctx.params == null → в checker уходит {}.
				assert params.len == 0
				assert vctx.meta is Context
				return valid_result()
			}
		}
	})
	handler := make_handler()
	wrapped := mw.local_action(handler, Dyn(make_action('a.b')))
	mut ctx := Context{
		node_id: 'node-4'
	}
	res := wrapped(&ctx)!
	assert as_int(res.value) == 0
}

fn test_base_middleware_uses_abstract_compile() {
	// middleware() базового класса компилирует абстрактным compile →
	// checker возвращает NOT_IMPLEMENTED.
	v := new_validator_base()
	mw := v.middleware(Dyn('broker'))
	handler := make_handler()
	wrapped := mw.local_action(handler, Dyn(make_action('a.b')))
	mut ctx := Context{
		node_id: 'node-5'
		params:  Dyn(map[string]Dyn{})
	}
	_ := wrapped(&ctx) or {
		e := err as MoleculerError
		assert e.message == 'Abstract method'
		assert e.typ == 'NOT_IMPLEMENTED'
		any_value(Dyn(0))
	}
}
