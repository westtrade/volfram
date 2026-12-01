module vanadium

// Тесты порта `src/validators/index.js` (vanadium/validators_index.v):
// список имён, resolve по строке/объекту/экземпляру, ошибка неизвестного
// имени, передача `paramName` в конструкторы.

fn test_validator_names_sorted_and_complete() {
	names := validator_names()
	assert names.len == 2
	assert names[0] == 'Base'
	assert names[1] == 'Fastest'
	mut prev := ''
	for n in names {
		assert n > prev
		prev = n
	}
}

fn test_resolve_validator_by_name() {
	r1 := resolve_validator(Dyn('fastest')) or { assert false, err.msg(); return }
	assert r1.value is FastestValidator

	r2 := resolve_validator(Dyn('FASTEST')) or { assert false; return }
	assert r2.value is FastestValidator

	r3 := resolve_validator(Dyn('base')) or { assert false; return }
	assert r3.value is ValidatorBase
}

fn test_resolve_validator_unknown_name_errors() {
	resolve_validator(Dyn('joi')) or {
		// В JS сообщение с заглавной `V`: `Invalid Validator type 'joi'.`
		assert err.msg() == "Invalid Validator type 'joi'."
		assert err.code() == 500
		return
	}
	assert false, 'ожидалась ошибка INVALID_VALIDATOR'
}

fn test_resolve_validator_defaults_to_fastest() {
	r := resolve_validator(Dyn(42)) or { assert false; return }
	assert r.value is FastestValidator

	empty := map[string]Dyn{}
	r2 := resolve_validator(Dyn(empty)) or { assert false; return }
	assert r2.value is FastestValidator
}

fn test_resolve_validator_object_with_type() {
	mut cfg := map[string]Dyn{}
	cfg['type'] = Dyn('base')
	r := resolve_validator(Dyn(cfg)) or { assert false, err.msg(); return }
	assert r.value is ValidatorBase

	mut bad := map[string]Dyn{}
	bad['type'] = Dyn('yup')
	resolve_validator(Dyn(bad)) or {
		assert err.msg() == "Invalid Validator type 'yup'."
		return
	}
	assert false, 'неизвестный type обязан давать ошибку'
}

fn test_resolve_validator_object_bad_type_errors() {
	mut cfg := map[string]Dyn{}
	cfg['type'] = Dyn(true)
	resolve_validator(Dyn(cfg)) or {
		assert err.msg() == "Invalid Validator type 'true'."
		return
	}
	assert false, 'нестроковый type обязан давать ошибку'
}

fn test_resolve_validator_returns_instance_as_is() {
	inst := new_fastest_validator(none)
	wrapped := Dyn(inst)
	r := resolve_validator(wrapped) or { assert false; return }
	assert r.value is FastestValidator

	base := new_validator_base(none)
	r2 := resolve_validator(Dyn(base)) or { assert false; return }
	assert r2.value is ValidatorBase
}

fn test_resolve_validator_object_param_name() {
	mut opts := map[string]Dyn{}
	opts['paramName'] = Dyn('payload')
	mut cfg := map[string]Dyn{}
	cfg['type'] = Dyn('fastest')
	cfg['options'] = Dyn(opts)

	r := resolve_validator(Dyn(cfg)) or { assert false, err.msg(); return }
	assert r.value is FastestValidator
	s := r.value as FastestValidator
	assert s.opts.param_name == 'payload'
	assert s.ValidatorBase.opts.param_name == 'payload'
}

fn test_resolve_validator_base_param_name() {
	mut opts := map[string]Dyn{}
	opts['paramName'] = Dyn('body')
	mut cfg := map[string]Dyn{}
	cfg['type'] = Dyn('base')
	cfg['options'] = Dyn(opts)

	r := resolve_validator(Dyn(cfg)) or { assert false, err.msg(); return }
	assert r.value is ValidatorBase
	s := r.value as ValidatorBase
	assert s.opts.param_name == 'body'
}

fn test_new_validator_by_name_defaults() {
	r := new_validator_by_name('fastest', none) or { assert false; return }
	assert r.value is FastestValidator
	s := r.value as FastestValidator
	// `paramName` по умолчанию — 'params'.
	assert s.opts.param_name == 'params'

	new_validator_by_name('unknown', none) or {
		assert err.msg() == "Invalid Validator type 'unknown'."
		return
	}
	assert false, 'ожидалась ошибка для неизвестного имени'
}

fn test_is_validator_instance() {
	assert is_validator_instance(Dyn(new_fastest_validator(none)))
	assert is_validator_instance(Dyn(new_validator_base(none)))
	assert !is_validator_instance(Dyn('Fastest'))
	assert !is_validator_instance(Dyn(0))
}

fn test_resolved_fastest_validator_validates() {
	r := resolve_validator(Dyn('fastest')) or { assert false; return }
	s := r.value as FastestValidator
	mut schema := map[string]Dyn{}
	mut rule := map[string]Dyn{}
	rule['type'] = Dyn('number')
	schema['n'] = Dyn(rule)

	mut params := map[string]Dyn{}
	params['n'] = Dyn(5)
	ok := s.validate(params, schema) or { assert false, err.msg(); return }
	assert ok

	mut bad_params := map[string]Dyn{}
	bad_params['n'] = Dyn('x')
	s.validate(bad_params, schema) or {
		// ValidationError из fastest-валидатора.
		assert err.msg() == 'Parameters validation error!'
		return
	}
	assert false, 'ожидалась ошибка валидации'
}
