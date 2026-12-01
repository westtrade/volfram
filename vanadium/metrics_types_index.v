module vanadium

// Порт `src/metrics/types/index.js` из MoleculerJS.
//
// В JS этот модуль — объект `Types` с конструкторами классов
// (`Base`, `Counter`, `Gauge`, `Histogram`, `Info`) и методами
// `getByName()`, `resolve()`, `register()`. В V классов-значений нет,
// поэтому реестр хранит «вид» метрики — строку, совпадающую с
// `metric_type_*` из metrics_constants.v (`metric_kind_base` для Base).
//
// Отличия от JS:
// - вместо модульного синглтона — структура `MetricTypes`: состояние не
//   протекает между тестами/брокерами (в JS `register()` мутирует общий
//   объект). `new_metric_types()` создаёт реестр с базовыми типами;
// - `resolve()` возвращает вид (`string`), а не класс; для известных типов
//   есть `metric_type_of()` → `MetricType` (enum из metrics_constants.v);
// - ошибка — `BrokerOptionsError`, как в JS: `Invalid metric type '<type>'.`
//   с `data = { type }`;
// - `getByName()` в JS возвращает `null` для пустого имени и `undefined`
//   для неизвестного — в V оба случая дают `none`;
// - имена ключей сохраняются как в JS (`Base`, `Counter`, ...), сравнение —
//   без учёта регистра, как `n.toLowerCase() == name.toLowerCase()`.

// metric_kind_base — вид базового типа (JS: ключ `Base`).
pub const metric_kind_base = 'base'

// metric_types_defaults — базовые типы реестра в порядке JS-файла.
pub const metric_types_defaults = ['Base', 'Counter', 'Gauge', 'Histogram', 'Info']

// MetricTypes — реестр типов метрик (JS: объект `Types`).
pub struct MetricTypes {
pub mut:
	// types — имя типа (как в JS: 'Base', 'Counter', ...) → вид метрики.
	types map[string]string
}

// new_metric_types — реестр с базовыми типами (JS: `Types` по умолчанию).
pub fn new_metric_types() MetricTypes {
	mut t := MetricTypes{
		types: map[string]string{}
	}
	t.register('Base', metric_kind_base)
	t.register('Counter', metric_type_counter)
	t.register('Gauge', metric_type_gauge)
	t.register('Histogram', metric_type_histogram)
	t.register('Info', metric_type_info)
	return t
}

// register — зарегистрировать тип (JS: register(name, value)).
//
// В JS `value` — класс; здесь — вид метрики. Имя сохраняется как передано.
pub fn (mut t MetricTypes) register(name string, value string) {
	t.types[name] = value
}

// names — имена типов по алфавиту (в JS — `Object.keys(Types)`).
pub fn (t &MetricTypes) names() []string {
	return metric_report_sorted_keys(t.types)
}

// kinds — все зарегистрированные виды без повторов, по алфавиту.
pub fn (t &MetricTypes) kinds() []string {
	mut seen := map[string]bool{}
	mut kinds := []string{}
	for _, kind in t.types {
		if kind in seen {
			continue
		}
		seen[kind] = true
		kinds << kind
	}
	kinds.sort()
	return kinds
}

// get_by_name — вид типа по имени без учёта регистра (JS: getByName).
//
// Пустое имя или неизвестный тип → `none` (в JS — null/undefined).
pub fn (t &MetricTypes) get_by_name(name string) ?string {
	if name == '' {
		return none
	}
	lower := name.to_lower()
	for key in metric_report_sorted_keys(t.types) {
		if key.to_lower() == lower {
			return t.types[key]
		}
	}
	return none
}

// has_type — зарегистрировано ли имя (без учёта регистра).
pub fn (t &MetricTypes) has_type(name string) bool {
	return t.get_by_name(name) != none
}

// resolve — вид типа по имени или ошибка (JS: resolve(type)).
//
// Неизвестный тип → `BrokerOptionsError("Invalid metric type '<type>'.", {type})`.
pub fn (t &MetricTypes) resolve(name string) !string {
	kind := t.get_by_name(name) or {
		mut data := map[string]Dyn{}
		data['type'] = Dyn(name)
		return IError(broker_options_error("Invalid metric type '${name}'.", data))
	}
	return kind
}

// metric_type_of — enum-тип для известных видов (Counter/Gauge/Histogram/Info).
//
// `Base` (вид `metric_kind_base`) и пользовательские виды дают `none`.
pub fn (t &MetricTypes) metric_type_of(name string) ?MetricType {
	kind := t.get_by_name(name) or { return none }
	return metric_type_from_str(kind)
}

// resolve_metric_type — сразу enum (JS: `resolve()` + использование класса).
pub fn (t &MetricTypes) resolve_metric_type(name string) !MetricType {
	kind := t.resolve(name)!
	typ := metric_type_from_str(kind) or {
		mut data := map[string]Dyn{}
		data['type'] = Dyn(name)
		return IError(broker_options_error("Invalid metric type '${name}'.", data))
	}
	return typ
}
