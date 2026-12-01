module vanadium

// Тесты `middlewares_validator.v` (порт `src/middlewares/validator.js`).
//
// JS-контракт: `ValidatorMiddleware(broker)` возвращает
// `broker.validator.middleware(broker)`, если валидатор есть и у него есть
// функция `middleware`, иначе `null`. Проверяем все три ветки плюс то, что
// полученный middleware действительно проверяет параметры (логика живёт в
// `validators_base.v` и здесь только вызывается).

fn vd_ctx(params map[string]Dyn) &Context {
	return &Context{
		id:     'ctx-v'
		node_id: 'node-1'
		params: Dyn(params)
	}
}

fn vd_ok_handler() ActionHandler {
	return fn (ctx &Context) !AnyValue {
		return any_value(Dyn('ok'))
	}
}

// vd_compile — «конкретный» compile конкретного валидатора: требует поле
// `name` строкой (аналог fastest-validator схемы `{ name: "string" }`).
fn vd_compile(schema Dyn) ValidatorChecker {
	_ = schema
	return ValidatorChecker{
		run: fn (params map[string]Dyn, vctx ValidatorCheckContext) !ValidatorResult {
			_ = vctx
			name := params['name'] or { Dyn(0) }
			if name is string && name != '' {
				return valid_result()
			}
			mut e := map[string]Dyn{}
			e['type'] = Dyn('required')
			e['field'] = Dyn('name')
			mut errs := []map[string]Dyn{}
			errs << e
			return invalid_result(errs)
		}
	}
}

// ---- 1. валидатора нет — middleware не создаётся (JS: `return null`) ----

fn test_validator_middleware_without_validator() {
	assert validator_middleware(Dyn(0)) == none
	assert validator_middleware(Dyn(map[string]Dyn{})) == none
	assert validator_middleware(Dyn('broker')) == none
	assert has_validator(Dyn(0)) == false
	assert validator_middleware_or_none(Dyn(0)).len == 0
}

// ---- 2. брокер-карта с базовым валидатором ----

fn test_validator_middleware_from_broker_map() {
	mut broker := map[string]Dyn{}
	broker['validator'] = Dyn(new_validator_base(none))

	assert has_validator(Dyn(broker))
	mw := validator_middleware(Dyn(broker)) or { panic('expected middleware') }
	assert mw.name == 'Validator'
	assert mw.local_action != unsafe { nil }
	assert mw.local_event != unsafe { nil }
	assert validator_middleware_or_none(Dyn(broker)).len == 1
}

// ---- 3. брокер-карта с «методом middleware» валидатора ----

fn test_validator_middleware_from_function() {
	mut broker := map[string]Dyn{}
	broker['validator'] = Dyn(validator_ref_from_fn(vd_middleware_fn))

	assert has_validator(Dyn(broker))
	mw := validator_middleware(Dyn(broker)) or { panic('expected middleware') }
	assert mw.name == 'ValidatorCustom'
	ref := validator_of(Dyn(broker)) or { panic('expected a validator ref') }
	assert validator_middleware_from(ref, Dyn(broker)) != none
}

fn vd_middleware_fn(broker Dyn) Middleware {
	_ = broker
	return Middleware{
		name: 'ValidatorCustom'
	}
}

// ---- 4. nil-функция не считается валидатором ----

fn test_validator_middleware_rejects_nil_function() {
	mut broker := map[string]Dyn{}
	broker['validator'] = Dyn(validator_ref_from_fn(ValidatorMiddlewareFn(unsafe { nil })))
	assert has_validator(Dyn(broker)) == false
	assert validator_middleware(Dyn(broker)) == none
}

// ---- 5. middleware действительно проверяет параметры ----

fn test_validator_middleware_validates_params() {
	v := new_validator_base(none)
	mw := v.middleware_with(Dyn(0), vd_compile)

	mut schema := map[string]Dyn{}
	schema['name'] = Dyn('string')
	mut def := map[string]Dyn{}
	def['name'] = Dyn('greet')
	def['params'] = Dyn(schema)

	wrapped := mw.wrap_local_action(vd_ok_handler(), Dyn(def))

	// Валидные параметры — обработчик вызывается.
	res := wrapped(vd_ctx(map[string]Dyn{'name': Dyn('john')})) or { panic(err) }
	assert as_string(res.value) == 'ok'

	// Невалидные — `ValidationError("Parameters validation error!")`.
	if _ := wrapped(vd_ctx(map[string]Dyn{})) {
		assert false, 'expected a validation error'
	} else {
		assert err.msg() == 'Parameters validation error!'
		assert err.code() == 422
		merr := err as MoleculerError
		assert merr.data['errors'] != none
	}
}

// ---- 6. без схемы обработчик не оборачивается ----

fn test_validator_middleware_without_schema_passthrough() {
	v := new_validator_base(none)
	mw := v.middleware_with(Dyn(0), vd_compile)
	handler := vd_ok_handler()

	mut def := map[string]Dyn{}
	def['name'] = Dyn('greet')
	wrapped := mw.wrap_local_action(handler, Dyn(def))
	assert voidptr(wrapped) == voidptr(handler)
}

// ---- 7. базовый валидатор: абстрактный compile даёт ошибку ----

fn test_validator_base_abstract_compile() {
	v := new_validator_base(none)
	mw := v.middleware(Dyn(0))
	mut schema := map[string]Dyn{}
	schema['name'] = Dyn('string')
	mut def := map[string]Dyn{}
	def['name'] = Dyn('greet')
	def['params'] = Dyn(schema)

	wrapped := mw.wrap_local_action(vd_ok_handler(), Dyn(def))
	if _ := wrapped(vd_ctx(map[string]Dyn{'name': Dyn('john')})) {
		assert false, 'expected abstract method error'
	} else {
		assert err.msg() == 'Abstract method'
	}
}

// ---- 8. явный валидатор без брокера и paramName ----

fn test_validator_middleware_from_and_param_name() {
	opts := ValidatorOpts{
		param_name: 'query'
	}
	v := new_validator_base(opts)
	ref := validator_of(Dyn(v)) or { panic('expected a validator ref') }
	mw := validator_middleware_from(ref, Dyn(0)) or { panic('expected middleware') }
	assert mw.name == 'Validator'

	// Схема лежит под `query`, а не под `params`.
	mut schema := map[string]Dyn{}
	schema['name'] = Dyn('string')
	mut def := map[string]Dyn{}
	def['name'] = Dyn('search')
	def['query'] = Dyn(schema)
	wrapped := mw.wrap_local_action(vd_ok_handler(), Dyn(def))

	if _ := wrapped(vd_ctx(map[string]Dyn{})) {
		assert false, 'expected abstract method error'
	} else {
		assert err.msg() == 'Abstract method'
	}

	// Неизвестный тип валидатора — `none`.
	assert validator_of(Dyn(42)) == none
	assert validator_middleware(Dyn(42)) == none
}
