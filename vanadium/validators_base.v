module vanadium

// Порт `src/validators/base.js` из MoleculerJS.
//
// Абстрактный валидатор: хранит опции (`paramName`, по умолчанию `"params"`),
// объявляет абстрактные `compile`/`validate`/`convertSchemaToMoleculer` и
// реализует главное — `middleware()`: middleware-модуль `"Validator"`, который
// оборачивает `localAction`/`localEvent` проверкой схемы параметров и при
// провале отдаёт `ValidationError("Parameters validation error!")`.
//
// Отличия от оригинала, неизбежные в V:
//   * наследования нет — конкретные валидаторы (fastest-validator, Joi) встраивают
//     `ValidatorBase` и передают свою функцию компиляции в `middleware_with()`;
//     `middleware()` использует абстрактный `compile` (для базового класса он
//     возвращает checker с ошибкой `Abstract method`);
//   * `check()` в JS возвращает `true` либо массив ошибок; в V — типизированный
//     `ValidatorResult{valid, errors}` (проверять `res === true` в V неудобно и
//     небезопасно);
//   * `broker.Promise.reject(new ValidationError(...))` → `IError(validation_error(...))`;
//   * JS кладёт массив ошибок в `data` ошибки; `MoleculerError.data` в V —
//     `map[string]Dyn`, поэтому массив лежит под ключом `errors`
//     (`err.data['errors']`), а `nodeID` и `action`/`event` дописаны в каждый
//     элемент — как `Object.assign(data, additionalInfo)` в оригинале;
//   * `check.async` сохранён в `ValidatorChecker.is_async` для совместимости
//     формы, но в V не нужен: проверки синхронные.

// ValidatorOpts — опции валидатора (порт `ValidatorOptions`).
pub struct ValidatorOpts {
pub mut:
	// param_name — имя поля в описании действия/события со схемой
	// (JS `paramName`, по умолчанию `"params"`).
	param_name string = 'params'
}

// ValidatorCheckContext — второй аргумент функции проверки
// (JS `{ meta: ctx }`).
pub struct ValidatorCheckContext {
pub mut:
	meta Dyn
}

// ValidatorResult — результат проверки параметров.
//
// JS-контракт: `true` (успех) либо массив объектов-ошибок. В V:
// `valid = true` либо `valid = false` + `errors`.
pub struct ValidatorResult {
pub mut:
	valid  bool
	errors []map[string]Dyn
}

// valid_result — успешный результат проверки.
pub fn valid_result() ValidatorResult {
	return ValidatorResult{
		valid: true
	}
}

// invalid_result — провал проверки со списком ошибок.
pub fn invalid_result(errors []map[string]Dyn) ValidatorResult {
	return ValidatorResult{
		valid:  false
		errors: errors
	}
}

// CheckerFn — скомпилированная функция проверки
// (порт `CheckerFunction`: `(params, { meta }) => true | Error[]`).
pub type CheckerFn = fn (params map[string]Dyn, vctx ValidatorCheckContext) !ValidatorResult

// CompileFn — функция компиляции схемы в checker (порт `compile(schema)`).
//
// Схема передаётся как `Dyn` (а не `map[string]Dyn`): в V 0.5.2 передача
// суженного `map[string]Dyn` в параметр типа `Dyn` генерирует битый C, а
// конкретные валидаторы всё равно приводят схему сами (`as_map`).
pub type CompileFn = fn (schema Dyn) ValidatorChecker

// ValidatorChecker — скомпилированный checker + его флаг асинхронности.
pub struct ValidatorChecker {
pub mut:
	// is_async — JS `check.async`. В V проверки синхронные; поле сохранено,
	// чтобы форма результата `compile()` совпадала с оригиналом.
	is_async bool
	run      CheckerFn = unsafe { nil }
}

// ValidatorBase — базовый валидатор (порт `class BaseValidator`).
pub struct ValidatorBase {
pub mut:
	// broker — брокер; `Dyn`, пока `ServiceBroker` не портирован.
	broker Dyn
	opts   ValidatorOpts
}

// new_validator_base — конструктор `new BaseValidator(opts)`:
// `_.defaultsDeep(opts, { paramName: "params" })`.
pub fn new_validator_base(opts ?ValidatorOpts) ValidatorBase {
	mut o := ValidatorOpts{}
	if x := opts {
		o = x
	}
	if o.param_name == '' {
		o.param_name = 'params'
	}
	return ValidatorBase{
		opts: o
	}
}

// init — запомнить брокера (`validator.init(broker)`).
pub fn (mut v ValidatorBase) init(broker Dyn) {
	v.broker = broker
}

// compile — скомпилировать схему в checker. Абстрактный метод: в базовом
// классе, как и в JS (`throw new Error("Abstract method")`), отдаёт ошибку.
pub fn (v &ValidatorBase) compile(schema Dyn) ValidatorChecker {
	_ = schema
	_ = v
	return ValidatorChecker{
		run: fn (params map[string]Dyn, vctx ValidatorCheckContext) !ValidatorResult {
			_ = params
			_ = vctx
			return IError(moleculer_error('Abstract method', 500, 'NOT_IMPLEMENTED',
				map[string]Dyn{}))
		}
	}
}

// validate — проверить параметры по схеме. Абстрактный метод.
pub fn (v &ValidatorBase) validate(params map[string]Dyn, schema map[string]Dyn) !bool {
	_ = params
	_ = schema
	_ = v
	return IError(moleculer_error('Abstract method', 500, 'NOT_IMPLEMENTED',
		map[string]Dyn{}))
}

// convert_schema_to_moleculer — привести схему конкретного валидатора к формату
// Moleculer (fastest-validator). Абстрактный метод.
pub fn (v &ValidatorBase) convert_schema_to_moleculer(schema map[string]Dyn) !map[string]Dyn {
	_ = schema
	_ = v
	return IError(moleculer_error('Abstract method', 500, 'NOT_IMPLEMENTED',
		map[string]Dyn{}))
}

// middleware — middleware-модуль `"Validator"` (порт `middleware(broker)`).
//
// Использует абстрактный `compile`; конкретный валидатор должен вызывать
// `middleware_with(broker, свой_compile)`.
pub fn (v &ValidatorBase) middleware(broker Dyn) Middleware {
	return v.middleware_with(broker, fn [v] (schema Dyn) ValidatorChecker {
		return v.compile(schema)
	})
}

// middleware_with — тот же middleware, но с явной функцией компиляции.
//
// Нужен из-за отсутствия виртуальных методов: в JS `middleware()` вызывает
// `self.compile(...)` и попадает в переопределение наследника; в V наследник
// передаёт свой `compile` сюда.
pub fn (v &ValidatorBase) middleware_with(broker Dyn, compile CompileFn) Middleware {
	_ = broker // JS использует broker только для `Promise.reject`; в V — IError.
	return Middleware{
		name:         'Validator'
		local_action: fn [v, compile] (handler ActionHandler, action Dyn) ActionHandler {
			return v.wrap_handler(handler, action, compile, false)
		}
		local_event:  fn [v, compile] (handler ActionHandler, event Dyn) EventHandler {
			wrapped := v.wrap_handler(handler, event, compile, true)
			return fn [wrapped] (ctx &Context) !AnyValue {
				return wrapped(ctx)
			}
		}
	}
}

// wrap_handler — общая часть `localAction`/`localEvent` (порт
// `validatorMiddleware`): если в описании есть схема, оборачивает обработчик
// проверкой параметров.
fn (v &ValidatorBase) wrap_handler(handler ActionHandler, def Dyn, compile CompileFn, is_event bool) ActionHandler {
	def_map := as_map(def)
	schema_v := def_map[v.opts.param_name] or { return handler }
	// `is_map` вместо `is`-сужения: после `x is T` V 0.5.2 сужает тип, и
	// передача суженной карты в параметр `Dyn` даёт битый C.
	if !is_map(schema_v) {
		return handler
	}
	checker := compile(schema_v)
	if checker.run == unsafe { nil } {
		return handler
	}
	return fn [handler, checker, def, is_event] (ctx &Context) !AnyValue {
		// JS: `check(ctx.params != null ? ctx.params : {}, { meta: ctx })`.
		// В V `Context.params` не optional: незаданные параметры — `Dyn(0)`,
		// поэтому пустую карту даёт только проверка `is_map`.
		mut params := map[string]Dyn{}
		if is_map(ctx.params) {
			params = as_map(ctx.params)
		}
		res := checker.run(params, ValidatorCheckContext{
			meta: ctx
		})!
		if res.valid {
			return handler(ctx)
		}
		// JS: `res.map(data => Object.assign(data, additionalInfo))`.
		mut errs := []Dyn{}
		for e in res.errors {
			// Ручная копия: `.clone()` на карте из `[]map[string]Dyn` оставляет
			// алиас на неизменяемое значение (V 0.5.2).
			mut item := map[string]Dyn{}
			for k, val in e {
				item[k] = val
			}
			item['nodeID'] = Dyn(ctx.node_id)
			if is_event {
				item['event'] = Dyn(def_name(def))
			} else {
				item['action'] = Dyn(def_name(def))
			}
			errs << Dyn(item)
		}
		mut data := map[string]Dyn{}
		data['errors'] = Dyn(errs)
		return IError(validation_error('Parameters validation error!', '', data))
	}
}

// def_name — имя действия/события из его описания (`def.name`).
fn def_name(def Dyn) string {
	if def is map[string]Dyn {
		return as_string(def['name'] or { Dyn('') })
	}
	return ''
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &ValidatorCheckContext) str() string {
	return 'ValidatorCheckContext'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &ValidatorBase) str() string {
	return 'ValidatorBase'
}
