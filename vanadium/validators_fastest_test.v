module vanadium

// Тесты порта `src/validators/fastest.js`.
//
// Оригинал целиком делегирует npm-пакету `fastest-validator`; в V реализовано
// подмножество правил (см. шапку `vanadium/validators_fastest.v`). Тесты
// проверяют именно это подмножество и контракт Moleculer: `compile()` даёт
// checker, `validate()` при провале бросает `ValidationError` с массивом ошибок.

fn fast_schema() map[string]Dyn {
	mut s := map[string]Dyn{}
	s['name'] = Dyn(map[string]Dyn{
		'type': Dyn('string')
		'min':  Dyn(2)
		'max':  Dyn(5)
	})
	s['age'] = Dyn(map[string]Dyn{
		'type':     Dyn('number')
		'min':      Dyn(18)
		'optional': Dyn(true)
	})
	s['active'] = Dyn(map[string]Dyn{
		'type':  Dyn('boolean')
		'min':   Dyn(0)
		'optional': Dyn(true)
	})
	return s
}

fn fast_errors(errs []map[string]Dyn) []string {
	mut out := []string{}
	for e in errs {
		out << as_string(e['type'])
	}
	out.sort()
	return out
}

fn test_fastest_validate_ok() {
	v := new_fastest_validator(none)
	mut params := map[string]Dyn{}
	params['name'] = Dyn('Vlad')
	assert v.validate(params, fast_schema())!
}

fn test_fastest_validate_required() {
	v := new_fastest_validator(none)
	errs := fastest_validate(map[string]Dyn{}, fast_schema())
	assert fast_errors(errs) == ['required']
	assert as_string(errs[0]['field']) == 'name'
	assert as_string(errs[0]['message']) == "The 'name' field is required."
}

fn test_fastest_validate_string_type() {
	v := new_fastest_validator(none)
	mut params := map[string]Dyn{}
	params['name'] = Dyn(42)
	errs := fastest_validate(params, fast_schema())
	assert fast_errors(errs) == ['string']
}

fn test_fastest_validate_string_length() {
	v := new_fastest_validator(none)
	mut params := map[string]Dyn{}
	params['name'] = Dyn('a')
	assert fast_errors(fastest_validate(params, fast_schema())) == ['stringMin']
	params['name'] = Dyn('abcdef')
	assert fast_errors(fastest_validate(params, fast_schema())) == ['stringMax']
	params['name'] = Dyn('abc')
	assert fast_errors(fastest_validate(params, fast_schema())).len == 0
}

fn test_fastest_validate_number_range() {
	v := new_fastest_validator(none)
	mut params := map[string]Dyn{}
	params['name'] = Dyn('abc')
	params['age'] = Dyn(17)
	assert fast_errors(fastest_validate(params, fast_schema())) == ['numberMin']
	params['age'] = Dyn(100)
	assert fast_errors(fastest_validate(params, fast_schema())).len == 0
}

fn test_fastest_validate_boolean_type() {
	mut params := map[string]Dyn{}
	params['name'] = Dyn('abc')
	params['active'] = Dyn('yes')
	assert fast_errors(fastest_validate(params, fast_schema())) == ['boolean']
	params['active'] = Dyn(true)
	assert fast_errors(fastest_validate(params, fast_schema())).len == 0
}

fn test_fastest_validate_enum() {
	mut values := []Dyn{}
	values << Dyn('admin')
	values << Dyn('user')
	mut enum_rule := map[string]Dyn{}
	enum_rule['type'] = Dyn('enum')
	enum_rule['values'] = Dyn(values)
	mut schema := map[string]Dyn{}
	schema['role'] = Dyn(enum_rule)
	mut params := map[string]Dyn{}
	params['role'] = Dyn('user')
	assert fastest_validate(params, schema).len == 0
	params['role'] = Dyn('root')
	errs := fastest_validate(params, schema)
	assert fast_errors(errs) == ['enum']
}

fn test_fastest_validate_array_items() {
	mut schema := map[string]Dyn{}
	schema['tags'] = Dyn(map[string]Dyn{
		'type':  Dyn('array')
		'min':   Dyn(1)
		'items': Dyn(map[string]Dyn{
			'type': Dyn('string')
		})
	})
	mut params := map[string]Dyn{}
	mut tags := []Dyn{}
	tags << Dyn('a')
	tags << Dyn('b')
	params['tags'] = Dyn(tags)
	assert fastest_validate(params, schema).len == 0
	mut empty_tags := []Dyn{}
	params['tags'] = Dyn(empty_tags)
	assert fast_errors(fastest_validate(params, schema)) == ['arrayMin']
	mut mixed := []Dyn{}
	mixed << Dyn('a')
	mixed << Dyn(2)
	params['tags'] = Dyn(mixed)
	errs := fastest_validate(params, schema)
	assert errs.len == 1
	assert as_string(errs[0]['field']) == 'tags[1]'
	assert as_string(errs[0]['type']) == 'string'
}

fn test_fastest_validate_nested_object() {
	mut schema := map[string]Dyn{}
	schema['user'] = Dyn(map[string]Dyn{
		'type': Dyn('object')
		'props': Dyn(map[string]Dyn{
			'name': Dyn(map[string]Dyn{
				'type': Dyn('string')
			})
		})
	})
	mut params := map[string]Dyn{}
	params['user'] = Dyn(map[string]Dyn{
		'name': Dyn('Vlad')
	})
	assert fastest_validate(params, schema).len == 0
	params['user'] = Dyn(map[string]Dyn{})
	errs := fastest_validate(params, schema)
	assert errs.len == 1
	assert as_string(errs[0]['field']) == 'user.name'
}

fn test_fastest_validate_nullable_and_default() {
	mut schema := map[string]Dyn{}
	schema['note'] = Dyn(map[string]Dyn{
		'type':     Dyn('string')
		'nullable': Dyn(true)
	})
	schema['count'] = Dyn(map[string]Dyn{
		'type':    Dyn('number')
		'default': Dyn(5)
	})
	mut params := map[string]Dyn{}
	params['note'] = null_value()
	assert fastest_validate(params, schema).len == 0
	// `nullable` не делает поле необязательным (как и в fastest-validator):
	// отсутствие `note` — ошибка `required`, а `default` у `count` ошибки не даёт.
	mut empty := map[string]Dyn{}
	empty['note'] = Dyn('ok')
	assert fastest_validate(empty, schema).len == 0
	assert fastest_validate(map[string]Dyn{}, schema).len == 1
}

fn test_fastest_validate_raises_validation_error() {
	v := new_fastest_validator(none)
	mut params := map[string]Dyn{}
	params['name'] = Dyn(42)
	// validate бросает ошибку — проверяем через or.
	v.validate(params, fast_schema()) or {
		assert err.msg().contains('Parameters validation error!')
		return
	}
	assert false
}

fn test_fastest_compile_checker() {
	v := new_fastest_validator(none)
	checker := v.compile(Dyn(fast_schema()))
	assert checker.run != unsafe { nil }
	mut params := map[string]Dyn{}
	params['name'] = Dyn('Vlad')
	res := checker.run(params, ValidatorCheckContext{})!
	assert res.valid
	params['name'] = Dyn('')
	res2 := checker.run(params, ValidatorCheckContext{})!
	assert !res2.valid
	assert res2.errors.len == 1
}

fn test_fastest_convert_schema_passthrough() {
	v := new_fastest_validator(none)
	schema := fast_schema()
	conv := v.convert_schema_to_moleculer(schema)!
	assert conv.len == schema.len
	assert 'name' in conv
}

fn test_fastest_multi_type() {
	mut str_rule := map[string]Dyn{}
	str_rule['type'] = Dyn('string')
	mut num_rule := map[string]Dyn{}
	num_rule['type'] = Dyn('number')
	mut rules := []Dyn{}
	rules << Dyn(str_rule)
	rules << Dyn(num_rule)
	mut rule := map[string]Dyn{}
	rule['type'] = Dyn('multi')
	rule['rules'] = Dyn(rules)
	mut schema := map[string]Dyn{}
	schema['id'] = Dyn(rule)

	mut params := map[string]Dyn{}
	params['id'] = Dyn('abc')
	assert fastest_validate(params, schema).len == 0
	params['id'] = Dyn(12)
	assert fastest_validate(params, schema).len == 0
	params['id'] = Dyn(true)
	assert fastest_validate(params, schema).len == 1
}

fn test_fastest_middleware_validates_params() {
	v := new_fastest_validator(none)
	mw := v.middleware_with(Dyn(0), fn [v] (schema Dyn) ValidatorChecker {
		return v.compile(schema)
	})
	assert mw.name == 'Validator'
	// Собираем описание действия со схемой и оборачиваем обработчик.
	mut def := map[string]Dyn{}
	def['name'] = Dyn('math.add')
	def['params'] = Dyn(fast_schema())
	inner := fn (ctx &Context) !AnyValue {
		return any_value(Dyn('ok'))
	}
	wrapped := mw.local_action(inner, Dyn(def))
	mut ctx := Context{}
	ctx.params = Dyn(map[string]Dyn{})
	wrapped(ctx) or {
		assert err.msg() == 'Parameters validation error!'
		return
	}
	assert false
}
