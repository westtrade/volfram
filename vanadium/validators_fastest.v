module vanadium

import regex

// Порт `src/validators/fastest.js` из MoleculerJS.
//
// В оригинале класс `FastestValidator` оборачивает npm-пакет `fastest-validator`:
// `compile()` компилирует схему, `validate()` проверяет параметры и бросает
// `ValidationError("Parameters validation error!", null, res)`.
//
// В V внешних зависимостей нет, поэтому здесь реализовано **подмножество**
// правил fastest-validator, достаточное для схем действий Moleculer:
//
//   * типы: `any`, `string`, `number`, `boolean`, `array`, `object`, `enum`,
//     `multi` (union правил);
//   * модификаторы: `optional`, `nullable`, `default`, `convert`;
//   * ограничения: `min`/`max`/`length` (для строк, чисел и массивов),
//     `pattern` (регулярка строки), `enum`/`values` (для `enum`),
//     `items` (схема элементов массива), `props` (схема полей объекта),
//     `strict` (неизвестные ключи объекта);
//   * сообщения — английские строки в формате fastest-validator
//     (`The 'x' field is required.` и т. п.).
//
// Не поддержано (TODO(port)): `custom`-функции проверки, `$$strict`/`$$root`
// (просто игнорируются, как и в оригинале), `date`, `email`, `url`, `uuid`,
// `regexp`-типы, асинхронные проверки, `messages`-локализация, `defaults`.
// Схема с неподдерживаемым `type` не валидируется по этому полю (ошибок не даёт).

// FastestValidatorOptions — опции (порт `FastestValidatorOptions`).
pub struct FastestValidatorOptions {
pub mut:
	param_name                       string = 'params'
	use_new_custom_checker_function  bool   = true
}

// FastestValidator — валидатор параметров (порт `class FastestValidator`).
pub struct FastestValidator {
pub mut:
	ValidatorBase
	opts FastestValidatorOptions
}

// new_fastest_validator — конструктор `new FastestValidator(opts)`.
pub fn new_fastest_validator(opts ?FastestValidatorOptions) FastestValidator {
	mut o := FastestValidatorOptions{}
	if x := opts {
		o = x
	}
	if o.param_name == '' {
		o.param_name = 'params'
	}
	return FastestValidator{
		ValidatorBase: new_validator_base(ValidatorOpts{
			param_name: o.param_name
		})
		opts:          o
	}
}

// compile — скомпилировать схему в checker (порт `compile(schema)`).
// В JS схема клонируется, потому что fastest-validator её мутирует; в V схема
// не мутируется, поэтому копия не нужна.
pub fn (v &FastestValidator) compile(schema Dyn) ValidatorChecker {
	return ValidatorChecker{
		is_async: false
		run:      fn [schema] (params map[string]Dyn, vctx ValidatorCheckContext) !ValidatorResult {
			_ = vctx
			errs := fastest_validate(params, as_map(schema))
			if errs.len == 0 {
				return valid_result()
			}
			return invalid_result(errs)
		}
	}
}

// validate — проверить параметры по схеме (порт `validate(params, schema)`).
// При ошибке — `ValidationError("Parameters validation error!")`.
pub fn (v &FastestValidator) validate(params map[string]Dyn, schema map[string]Dyn) !bool {
	errs := fastest_validate(params, schema)
	if errs.len > 0 {
		mut err_dyn := []Dyn{cap: errs.len}
		for e in errs {
			err_dyn << Dyn(e)
		}
		mut data := map[string]Dyn{}
		data['errors'] = Dyn(err_dyn)
		return IError(validation_error('Parameters validation error!', '', data))
	}
	return true
}

// convert_schema_to_moleculer — в fastest-validator схема уже в формате
// Moleculer, поэтому возвращается как есть.
pub fn (v &FastestValidator) convert_schema_to_moleculer(schema map[string]Dyn) !map[string]Dyn {
	return schema
}

// ── Движок проверки ────────────────────────────────────────────────────────

fn fastest_err(typ string, field string, message string) map[string]Dyn {
	mut e := map[string]Dyn{}
	e['type'] = Dyn(typ)
	e['field'] = Dyn(field)
	e['message'] = Dyn(message)
	return e
}

fn field_label(field string) string {
	if field == '' {
		return 'root'
	}
	return field
}

fn join_field(parent string, key string) string {
	if parent == '' {
		return key
	}
	return '${parent}.${key}'
}

// fastest_validate — проверка параметров по схеме; возвращает список ошибок
// (пустой список — успех).
pub fn fastest_validate(params map[string]Dyn, schema map[string]Dyn) []map[string]Dyn {
	mut errs := []map[string]Dyn{}
	fastest_check_object(params, schema, '', mut errs)
	return errs
}

fn fastest_check_object(params map[string]Dyn, schema map[string]Dyn, prefix string, mut errs []map[string]Dyn) {
	mut keys := schema.keys()
	keys.sort()
	for key in keys {
		if key.starts_with('$$') {
			continue
		}
		rule := schema[key]
		field := join_field(prefix, key)
		if !is_map(rule) {
			// Правило-не-карта: трактуем как `{ type: <строка> }`.
			if rule is string {
				mut r := map[string]Dyn{}
				r['type'] = rule
				fastest_check_value(params[key] or { null_value() }, r, field, key in params,
					mut errs)
			}
			continue
		}
		fastest_check_value(params[key] or { null_value() }, as_map(rule), field, key in params,
			mut errs)
	}
}

fn rule_str(rule map[string]Dyn, key string) string {
	return as_string(rule[key] or { Dyn('') })
}

fn rule_bool(rule map[string]Dyn, key string) bool {
	return as_bool(rule[key] or { Dyn(false) })
}

fn rule_int(rule map[string]Dyn, key string, has bool) int {
	if !has {
		return 0
	}
	return as_int(rule[key] or { Dyn(0) })
}

// fastest_check_value — проверка одного значения по правилу.
fn fastest_check_value(value Dyn, rule map[string]Dyn, field string, present bool, mut errs []map[string]Dyn) {
	mut typ := rule_str(rule, 'type')
	if typ == '' {
		typ = 'any'
	}

	// `default`: при отсутствии поля подставляется значение по умолчанию,
	// поэтому проверка считается пройденной.
	if !present {
		if 'default' in rule {
			return
		}
		if rule_bool(rule, 'optional') {
			return
		}
		// `nullable` без `optional` не отменяет обязательность в fastest-validator.
		errs << fastest_err('required', field, "The '${field_label(field)}' field is required.")
		return
	}

	if value is NullValue {
		if rule_bool(rule, 'nullable') || rule_bool(rule, 'optional') {
			return
		}
		errs << fastest_err('required', field, "The '${field_label(field)}' field is required.")
		return
	}

	convert := rule_bool(rule, 'convert')

	match typ {
		'any' {
			return
		}
		'multi' {
			rules := as_array(rule['rules'] or { Dyn([]Dyn{}) })
			mut first_errs := []map[string]Dyn{}
			for r in rules {
				mut local := []map[string]Dyn{}
				fastest_check_value(value, as_map(r), field, true, mut local)
				if local.len == 0 {
					return
				}
				if first_errs.len == 0 {
					first_errs = local.clone()
				}
			}
			for e in first_errs {
				errs << e
			}
			return
		}
		'string' {
			mut s := ''
			if value is string {
				s = value
			} else if convert {
				s = as_string(value)
			} else {
				errs << fastest_err('string', field,
					"The '${field_label(field)}' field must be a string.")
				return
			}
			check_string_limits(s, rule, field, mut errs)
			return
		}
		'number' {
			mut n := f64(0)
			if value is int || value is f64 {
				n = as_f64(value)
			} else if convert {
				as_text := as_string(value)
				if as_text.len > 0 && as_text.f64() != 0 {
					n = as_text.f64()
				} else {
					errs << fastest_err('number', field,
						"The '${field_label(field)}' field must be a number.")
					return
				}
			} else {
				errs << fastest_err('number', field,
					"The '${field_label(field)}' field must be a number.")
				return
			}
			check_number_limits(n, rule, field, mut errs)
			return
		}
		'boolean' {
			if value is bool {
				return
			}
			if convert {
				as_text := as_string(value)
				if as_text == 'true' || as_text == 'false' || as_text == '1' || as_text == '0' {
					return
				}
			}
			errs << fastest_err('boolean', field,
				"The '${field_label(field)}' field must be a boolean.")
			return
		}
		'array' {
			if !is_array(value) {
				errs << fastest_err('array', field,
					"The '${field_label(field)}' field must be an array.")
				return
			}
			items := as_array(value)
			check_array_limits(items.len, rule, field, mut errs)
			if 'items' in rule {
				item_rule := rule['items']
				for i, item in items {
					item_field := '${field}[${i}]'
					if is_map(item_rule) {
						fastest_check_value(item, as_map(item_rule), item_field, true, mut errs)
					} else if item_rule is string {
						mut r := map[string]Dyn{}
						r['type'] = item_rule
						fastest_check_value(item, r, item_field, true, mut errs)
					}
				}
			}
			return
		}
		'object' {
			if !is_map(value) {
				errs << fastest_err('object', field,
					"The '${field_label(field)}' field must be an object.")
				return
			}
			obj := as_map(value)
			if 'props' in rule {
				props := as_map(rule['props'])
				fastest_check_object(obj, props, field, mut errs)
				if rule_bool(rule, 'strict') {
					mut prop_keys := props.keys()
					prop_keys.sort()
					mut obj_keys := obj.keys()
					obj_keys.sort()
					for k in obj_keys {
						if !(k in props) && !k.starts_with('$$') {
							errs << fastest_err('objectStrict', join_field(field, k),
								"The object '${field_label(field)}' does not allow the '${k}' property.")
						}
					}
				}
			}
			return
		}
		'enum' {
			values := rule['values'] or { rule['enum'] or { Dyn([]Dyn{}) } }
			allowed := as_array(values)
			for a in allowed {
				if is_equal(value, a) {
					return
				}
			}
			errs << fastest_err('enum', field,
				"The '${field_label(field)}' field value '${as_string(value)}' does not match one of the allowed values.")
			return
		}
		else {
			// Неизвестный тип (custom, date, email, …) не проверяется.
			return
		}
	}
}

fn check_string_limits(s string, rule map[string]Dyn, field string, mut errs []map[string]Dyn) {
	label := field_label(field)
	if 'length' in rule {
		want := rule_int(rule, 'length', true)
		if s.len != want {
			errs << fastest_err('stringLength', field,
				"The '${label}' field length must be ${want} characters long.")
			return
		}
	}
	if 'min' in rule {
		want := rule_int(rule, 'min', true)
		if s.len < want {
			errs << fastest_err('stringMin', field,
				"The '${label}' field length must be greater than or equal to ${want} characters long.")
		}
	}
	if 'max' in rule {
		want := rule_int(rule, 'max', true)
		if s.len > want {
			errs << fastest_err('stringMax', field,
				"The '${label}' field length must be less than or equal to ${want} characters long.")
		}
	}
	if 'pattern' in rule {
		pattern := rule_str(rule, 'pattern')
		if pattern.len > 0 && !fastest_regex_match(s, pattern) {
			errs << fastest_err('stringPattern', field,
				"The '${label}' field fails to match the required pattern.")
		}
	}
}

fn check_number_limits(n f64, rule map[string]Dyn, field string, mut errs []map[string]Dyn) {
	label := field_label(field)
	if 'min' in rule {
		want := as_f64(rule['min'] or { Dyn(0) })
		if n < want {
			errs << fastest_err('numberMin', field,
				"The '${label}' field must be greater than or equal to ${want}.")
		}
	}
	if 'max' in rule {
		want := as_f64(rule['max'] or { Dyn(0) })
		if n > want {
			errs << fastest_err('numberMax', field,
				"The '${label}' field must be less than or equal to ${want}.")
		}
	}
	if 'length' in rule {
		// fastest-validator: `length` для числа — точное значение.
		want := f64(rule_int(rule, 'length', true))
		if n != want {
			errs << fastest_err('numberLength', field,
				"The '${label}' field must be equal to ${want}.")
		}
	}
}

fn check_array_limits(n int, rule map[string]Dyn, field string, mut errs []map[string]Dyn) {
	label := field_label(field)
	if 'length' in rule {
		want := rule_int(rule, 'length', true)
		if n != want {
			errs << fastest_err('arrayLength', field,
				"The '${label}' field must contain ${want} items.")
		}
	}
	if 'min' in rule {
		want := rule_int(rule, 'min', true)
		if n < want {
			errs << fastest_err('arrayMin', field,
				"The '${label}' field must contain at least ${want} items.")
		}
	}
	if 'max' in rule {
		want := rule_int(rule, 'max', true)
		if n > want {
			errs << fastest_err('arrayMax', field,
				"The '${label}' field must contain less than or equal to ${want} items.")
		}
	}
}

// fastest_regex_match — проверка строки регулярным выражением (`pattern`).
// Отдельный хелпер: `regex` импортируется в каждом файле модуля отдельно.
fn fastest_regex_match(s string, pattern string) bool {
	mut re := regex.regex_opt(pattern) or { return true }
	return re.matches_string(s)
}
