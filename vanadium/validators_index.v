module vanadium

// Порт `src/validators/index.js` из MoleculerJS v0.15.2.
//
// В оригинале это реестр классов валидаторов:
//
//   const Validators = { Base, Fastest };
//   function resolve(opt) { ... }        // строка / объект / экземпляр → экземпляр
//   function register(name, value) { ... }
//
// Порт:
//   * `validator_names()` — известные имена (отсортированы);
//   * `new_validator_by_name(name, opts)` — фабрика по имени
//     (`new Validators[n](opts)`), имя сравнивается без учёта регистра;
//   * `resolve_validator(opt)` — порт `resolve`: строка-имя → экземпляр,
//     `{type, options}` → экземпляр, готовый экземпляр → он же, иначе `Fastest`;
//   * `is_validator_instance(v)` — аналог `isInheritedClass(opt, Validators.Base)`.
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * наследования нет — `FastestValidator` встраивает `ValidatorBase`,
//     «экземпляр» проверяется перечислением структур;
//   * `resolve` возвращает `!AnyValue`, а не `!Dyn`: структурированная ошибка
//     в `!Dyn` упаковывается как значение (см. `result.v`);
//   * ошибка неизвестного имени — `MoleculerError` с типом `INVALID_VALIDATOR`
//     (в JS — `BrokerOptionsError`/`BROKER_OPTIONS_ERROR`); текст сообщения
//     дословный из оригинала: `Invalid Validator type '<name>'.` (с заглавной
//     `V` — так в исходнике);
//   * опции валидатора в JS — произвольный объект, который `fastest-validator`
//     получает как `new FastestValidator(opts)`; в V это
//     `FastestValidatorOptions`, поэтому из `opt.options` читается только
//     `paramName` (остальные ключи fastest-validator относятся к его
//     собственной конфигурации, см. `validators_fastest.v`);
//   * `register(name, value)` не перенесён: в V нет глобального изменяемого
//     реестра (см. TODO(port)).
//
// Общий хелпер `index_value_name` (печать значения из конфига в тексте ошибки)
// объявлен в `serializers_index.v` — index-файлы всегда собираются вместе.
//
// TODO(port): `register(name, value)` — пользовательские валидаторы по имени.
// Понадобится реестр в `ServiceBroker`, глобальное состояние запрещено.

// validator_names — имена, известные `resolve_validator`, по возрастанию.
pub fn validator_names() []string {
	mut names := []string{}
	names << 'Base'
	names << 'Fastest'
	return names
}

// validator_canonical_name — каноническое имя по имени без учёта регистра
// (порт `getByName`).
fn validator_canonical_name(name string) ?string {
	match name.to_lower() {
		'base' { return 'Base' }
		'fastest' { return 'Fastest' }
		else { return none }
	}
}

// is_validator_instance — значение уже является валидатором
// (порт `isObject(opt) && isInheritedClass(opt, Validators.Base)`).
pub fn is_validator_instance(v Dyn) bool {
	return v is ValidatorBase || v is FastestValidator
}

// invalid_validator_error — `Invalid Validator type '<name>'.` (заглавная V — как в JS).
fn invalid_validator_error(name string) MoleculerError {
	return moleculer_error("Invalid Validator type '${name}'.", 500, 'INVALID_VALIDATOR', {
		'type': Dyn(name)
	})
}

// validator_options — `opt.options` → `FastestValidatorOptions`.
//
// В JS объект опций уходит в `fastest-validator` целиком; в V переносится
// только `paramName` (`param_name`), потому что остальные настройки — это
// правила самого пакета, а не Moleculer.
fn validator_options(m map[string]Dyn) FastestValidatorOptions {
	mut o := FastestValidatorOptions{}
	o.param_name = as_string(m['paramName'] or { Dyn('') })
	if o.param_name == '' {
		o.param_name = 'params'
	}
	return o
}

// new_validator_by_name — создать валидатор по имени (`new Validators[n](opts)`).
//
// Имя сравнивается без учёта регистра. Неизвестное имя — `INVALID_VALIDATOR`.
pub fn new_validator_by_name(name string, opts ?FastestValidatorOptions) !AnyValue {
	canonical := validator_canonical_name(name) or {
		return IError(invalid_validator_error(name))
	}
	match canonical {
		'Base' {
			mut o := ValidatorOpts{}
			if x := opts {
				o.param_name = x.param_name
			}
			return any_value(Dyn(new_validator_base(o)))
		}
		'Fastest' { return any_value(Dyn(new_fastest_validator(opts))) }
		else { return IError(invalid_validator_error(name)) }
	}
}

// resolve_validator — порт `resolve(opt)`.
//
//   * готовый валидатор возвращается как есть;
//   * строка — имя (`'Fastest'`, `'base'`), без учёта регистра;
//   * объект `{type, options}` — имя из `type` (по умолчанию `'Fastest'`) и
//     опции из `options`;
//   * всё остальное (как и в JS) — `FastestValidator`.
//
// Ошибка: `INVALID_VALIDATOR`, сообщение — `Invalid Validator type '<name>'.`
pub fn resolve_validator(opt Dyn) !AnyValue {
	if is_validator_instance(opt) {
		return any_value(opt)
	}
	if opt is string {
		return new_validator_by_name(opt, none)
	}
	if opt is map[string]Dyn {
		// `opt.type || "Fastest"` из JS.
		typ := opt['type'] or { Dyn('Fastest') }
		if typ is string {
			opts := validator_options(as_map(opt['options'] or { Dyn(0) }))
			return new_validator_by_name(typ, opts)
		}
		return IError(invalid_validator_error(index_value_name(typ)))
	}
	return new_validator_by_name('Fastest', none)
}
