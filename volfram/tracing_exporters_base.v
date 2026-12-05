module volfram

// Порт `src/tracing/exporters/base.js` из MoleculerJS v0.15.2.
//
// Базовый экспортёр трейсов: хранит опции и ссылку на трейсер, объявляет хуки
// жизненного цикла (`init`/`stop`/`spanStarted`/`spanFinished`) и реализует
// общую часть, нужную всем конкретным экспортёрам (Jaeger/Zipkin/Datadog/
// Console/Event/NewRelic):
//
//   * `init(tracer)`: `tracer`, `broker = tracer.broker`,
//     `logger = opts.logger || tracer.logger`;
//   * `flattenTags(obj, convertToString = false, path = "")`: вложенные теги →
//     плоская карта с путями через точку; при `safetyTags` объект сначала
//     прогоняется через `safetyObject`; `undefined` пропускается, `null`
//     сохраняется; при `convertToString` значения приводятся к строке;
//   * `errorToObject(err)`: `_.pick(err, tracer.opts.errorFields)`;
//   * `stop`, `spanStarted`, `spanFinished` в JS — пустые методы.
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * наследования нет: конкретные экспортёры встраивают `BaseTraceExporter`;
//   * вместо объекта-трейсера — интерфейс `TraceExporterTracer` (три метода:
//     брокер, логгер, `errorFields`): в V нельзя прочитать произвольное поле
//     из `Dyn`, а функции/поля-функции дают битый C;
//   * абстрактные методы (`stop`, `span_started`, `span_finished`,
//     `send_span`) возвращают `IError` с сообщением оригинала
//     «Not implemented method!» и `type: NOT_IMPLEMENTED`, как в
//     `serializers_base.v`; в JS они молча ничего не делают. В `data`
//     добавлено имя метода, чтобы было видно, что не переопределено;
//     вызывающий может отфильтровать такие ошибки через
//     `is_not_implemented_error`;
//   * `send_span` — расширение порта: в `base.js` его нет, но именно этот
//     метод реализуют конкретные экспортёры (Jaeger `_sendSpan`, Zipkin
//     `sendSpan`), поэтому он объявлен здесь как абстрактный;
//   * у методов V нет аргументов по умолчанию → `flatten_tags(obj)` и
//     `flatten_tags_with(obj, convert_to_string, path)`;
//   * `undefined` в V нет (отсутствие ключа в `map[string]Dyn`), `null`
//     представлен маркером `NullValue` (`null_value()`/`is_null`), поэтому
//     `"c.h": null` из спека даёт маркер, а не `nil`;
//   * `_.pick` по объекту ошибки заменён разбором `MoleculerError` (у V-ошибки
//     те же поля, но с snake_case: `error_code` → `code`, `typ` → `type`);
//   * `Object.keys` по массиву в JS даёт индексы — здесь `[]Dyn` обходится
//     так же (ключи «0», «1», …), чтобы форма тегов совпадала;
//   * `safetyObject` в порте помечает циклы строкой `[Circular]` на глубине
//     20 (в JS JSON-обход просто выбрасывает циклическое свойство), поэтому
//     при `safetyTags` в результате остаются маркеры глубины; рекурсия
//     `flatten_tags` дополнительно ограничена `trace_flatten_max_depth`,
//     чтобы вывод не разрастался;
//   * `String(o)` для объекта в JS — `"[object Object]"`, для массива — через
//     запятую; здесь так же (`trace_to_string`).
//
// TODO(port): когда появится `tracer.v`, заменить `TraceExporterTracer` на
// `&Tracer` и вызывать хуки из `Tracer.spanStarted/spanFinished`
// (`if span.sampled { … }`).

// trace_flatten_max_depth — предел рекурсии `flatten_tags` (в JS ограничения
// нет: циклы уже выброшены `safetyObject`).
pub const trace_flatten_max_depth = 20

// TraceExporterTracer — то, что базовому экспортёру нужно от трейсера
// (JS: `tracer.broker`, `tracer.logger`, `tracer.opts.errorFields`).
pub interface TraceExporterTracer {
	broker_ref() Dyn
	logger_ref() Dyn
	error_fields() []string
}

// BaseTraceExporter — базовый экспортёр трейсов.
@[heap]
pub struct BaseTraceExporter {
pub mut:
	// opts — опции экспортёра; по умолчанию `safetyTags: false`.
	opts map[string]Dyn
	// tracer — трейсер, инициализировавший экспортёр.
	tracer ?TraceExporterTracer
	// broker — `tracer.broker` (в JS `this.broker`).
	broker Dyn
	// logger — `opts.logger || tracer.logger`.
	logger Dyn
}

// new_base_trace_exporter — конструктор `new BaseTraceExporter(opts)`.
// `_.defaultsDeep(opts, { safetyTags: false })` из JS.
pub fn new_base_trace_exporter(opts ?map[string]Dyn) BaseTraceExporter {
	mut o := map[string]Dyn{}
	if v := opts {
		o = v.clone()
	}
	defaults := map[string]Dyn{
		'safetyTags': Dyn(false)
	}
	defaults_deep(mut o, defaults)
	return BaseTraceExporter{
		opts: o
	}
}

// init — инициализация экспортёра трейсером (`init(tracer)` из JS).
// В JS здесь ещё сохранялся `broker.Promise`; в V промисов нет.
pub fn (mut e BaseTraceExporter) init(tracer TraceExporterTracer) {
	e.tracer = tracer
	e.broker = tracer.broker_ref()
	// JS: `this.logger = this.opts.logger || this.tracer.logger` — `null` в
	// опциях считается отсутствующим, и логгер берётся у трейсера
	// (у console-экспортёра в опциях ровно `logger: null`).
	lg := e.opts['logger'] or { null_value() }
	e.logger = if is_null(lg) { tracer.logger_ref() } else { lg }
}

// stop — остановить экспортёр. В JS — пустой метод, здесь абстрактный:
// конкретный экспортёр обязан переопределить.
pub fn (e &BaseTraceExporter) stop() ! {
	_ = e
	return IError(trace_exporter_not_implemented('stop'))
}

// span_started — спан начат (`spanStarted`). Абстрактный метод.
pub fn (e &BaseTraceExporter) span_started(span &Span) ! {
	_ = e
	_ = span
	return IError(trace_exporter_not_implemented('span_started'))
}

// span_finished — спан завершён (`spanFinished`). Абстрактный метод.
pub fn (e &BaseTraceExporter) span_finished(span &Span) ! {
	_ = e
	_ = span
	return IError(trace_exporter_not_implemented('span_finished'))
}

// send_span — отправить завершённый спан во внешнюю систему. Расширение
// порта: в `base.js` метода нет, но его реализуют конкретные экспортёры.
pub fn (e &BaseTraceExporter) send_span(span &Span) ! {
	_ = e
	_ = span
	return IError(trace_exporter_not_implemented('send_span'))
}

// flatten_tags — плоские теги объекта (`flattenTags(obj)` из JS:
// `convertToString = false`, `path = ""`).
// `none` — объект ложный (`null`/`undefined` в JS).
pub fn (e &BaseTraceExporter) flatten_tags(obj Dyn) ?map[string]Dyn {
	return e.flatten_tags_with(obj, false, '')
}

// flatten_tags_with — `flattenTags(obj, convertToString, path)` из JS.
pub fn (e &BaseTraceExporter) flatten_tags_with(obj Dyn, convert_to_string bool, path string) ?map[string]Dyn {
	return e.flatten_tags_depth(obj, convert_to_string, path, 0)
}

// flatten_tags_depth — рекурсивный обход с ограничением глубины.
fn (e &BaseTraceExporter) flatten_tags_depth(obj Dyn, convert_to_string bool, path string, depth int) ?map[string]Dyn {
	if trace_is_falsy(obj) {
		return none
	}
	if depth > trace_flatten_max_depth {
		return none
	}

	value := if e.safety_tags() { safety_object(obj) } else { obj }

	mut res := map[string]Dyn{}
	if value is map[string]Dyn {
		for k, o in value {
			pp := if path != '' { '${path}.${k}' } else { k }
			e.flatten_child(mut res, o, convert_to_string, pp, depth)
		}
	} else if value is []Dyn {
		for i, o in value {
			pp := if path != '' { '${path}.${i}' } else { '${i}' }
			e.flatten_child(mut res, o, convert_to_string, pp, depth)
		}
	}
	return res
}

// flatten_child — добавить в результат одно свойство объекта.
fn (e &BaseTraceExporter) flatten_child(mut res map[string]Dyn, o Dyn, convert_to_string bool, pp string, depth int) {
	if o is map[string]Dyn || o is []Dyn {
		if nested := e.flatten_tags_depth(o, convert_to_string, pp, depth + 1) {
			for nk, nv in nested {
				res[nk] = nv
			}
		}
		return
	}
	res[pp] = if convert_to_string { Dyn(trace_to_string(o)) } else { o }
}

// error_to_object — ошибка → объект из `tracer.opts.errorFields`
// (`errorToObject(err)` из JS). `none` — ошибки нет.
pub fn (e &BaseTraceExporter) error_to_object(err Dyn) ?map[string]Dyn {
	if trace_is_falsy(err) {
		return none
	}

	mut src := map[string]Dyn{}
	if err is MoleculerError {
		src = moleculer_error_fields(err)
	} else if err is map[string]Dyn {
		src = err.clone()
	} else {
		// JS: `isObject(err)` для строки/числа ложно → null.
		return none
	}

	mut out := map[string]Dyn{}
	for field in e.error_fields() {
		if field in src {
			out[field] = src[field]
		}
	}
	return out
}

// safety_tags — опция `safetyTags`.
pub fn (e &BaseTraceExporter) safety_tags() bool {
	v := e.opts['safetyTags'] or { return false }
	if v is bool {
		return v
	}
	return false
}

// error_fields — поля ошибки из `tracer.opts.errorFields`.
//
// Если трейсер не подключён (экспортёр собран напрямую, как в проигрывателе),
// берётся дефолт трейсера: эталон читает `this.tracer.opts.errorFields`, а
// `errorFields` заполняется `defaultsDeep` ещё в опциях трейсера
// (`references/moleculer/src/tracing/tracer.js:63`). Пустой список выбрасывал
// `error` из события целиком.
fn (e &BaseTraceExporter) error_fields() []string {
	if t := e.tracer {
		return t.error_fields()
	}
	return tracer_default_error_fields
}

// ---- хелперы ----

// trace_exporter_not_implemented — ошибка «метод не переопределён».
fn trace_exporter_not_implemented(method string) MoleculerError {
	mut data := map[string]Dyn{}
	data['method'] = Dyn(method)
	return moleculer_error('Not implemented method!', 500, 'NOT_IMPLEMENTED', data)
}

// is_not_implemented_error — ошибка означает «абстрактный метод не
// переопределён» (такие ошибки трейсер может игнорировать).
pub fn is_not_implemented_error(err IError) bool {
	return err.code() == 500 && err.msg() == 'Not implemented method!'
}

// trace_is_falsy — JS-ложность значения (`!obj`): null, undefined, 0, '',
// false. Пустые объект и массив в JS истинны.
pub fn trace_is_falsy(v Dyn) bool {
	if v is NullValue {
		return true
	}
	if v is bool {
		return !v
	}
	if v is int {
		return v == 0
	}
	if v is i64 {
		return v == 0
	}
	if v is f64 {
		return v == 0.0
	}
	if v is string {
		return v == ''
	}
	return false
}

// trace_to_string — `String(o)` из JS.
pub fn trace_to_string(v Dyn) string {
	if v is string {
		return v
	}
	if v is int {
		return '${v}'
	}
	if v is i64 {
		return '${v}'
	}
	if v is f64 {
		return '${v}'
	}
	if v is bool {
		return '${v}'
	}
	if v is NullValue {
		return 'null'
	}
	if v is map[string]Dyn {
		return '[object Object]'
	}
	if v is []Dyn {
		mut parts := []string{cap: v.len}
		for item in v {
			parts << trace_to_string(item)
		}
		return parts.join(',')
	}
	return ''
}

// moleculer_error_fields — поля `MoleculerError` в JS-именах (для `_.pick`).
// `data`/`type`/`nodeID`/`stack` попадают только при непустом значении:
// в V нет `undefined`, а в JS `_.pick` скопировал бы ключ со `undefined`.
fn moleculer_error_fields(err MoleculerError) map[string]Dyn {
	mut out := map[string]Dyn{}
	out['name'] = Dyn(err.name)
	out['message'] = Dyn(err.message)
	out['code'] = Dyn(err.error_code)
	out['retryable'] = Dyn(err.retryable)
	if err.typ != '' {
		out['type'] = Dyn(err.typ)
	}
	if err.data.len > 0 {
		out['data'] = Dyn(err.data)
	}
	if err.node_id != '' {
		out['nodeID'] = Dyn(err.node_id)
	}
	if err.stack != '' {
		out['stack'] = Dyn(err.stack)
	}
	return out
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &BaseTraceExporter) str() string {
	return 'BaseTraceExporter'
}
