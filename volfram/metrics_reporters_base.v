module volfram

// Порт `src/metrics/reporters/base.js` из MoleculerJS v0.15.2.
//
// MetricBaseReporter — база всех репортёров метрик: хранит опции
// (include/exclude-маски, префикс/суффикс имён и функции форматирования
// имён), привязку к реестру/брокеру/логгеру, решает, какие метрики
// отправлять (`matchMetricName`), форматирует имена метрик и меток, строит
// снимок значений и отсылает его. Конкретные репортёры (console, csv, datadog,
// event, prometheus, statsd) не портируются.
//
// Отличия от оригинала, неизбежные в V:
//   * наследования нет: конкретный репортёр встраивает `MetricBaseReporter`
//     и переопределяет `send()`; базовая `send()` только собирает данные и
//     возвращает их (в JS отправку делает наследник, например `statsd.js`);
//   * `MetricRegistry` ещё не портирован, поэтому `registry`/`broker`/`logger`
//     типизированы `Dyn`, а `init()` берёт брокера и логгер через
//     необязательный контракт `MetricRegistryRef` (методы с префиксом `ref_`).
//     TODO(port): сузить до `&MetricRegistry`/`&ServiceBroker`/`&BaseLogger`,
//     когда появятся `metrics_registry.v` и рабочий `broker.v`;
//   * `metricNameFormatter`/`labelNameFormatter` — функции в JS; в V функции
//     как значения в полях дают битый C, поэтому это однометодные интерфейсы
//     `MetricFormatter`;
//   * `includes`/`excludes` в JS — `string | string[]`; в V — `Dyn`
//     (строка или `[]string`), чтение через `includes_list()`/`excludes_list()`;
//   * `send`, `processMetrics`, `generateMetricsPayload` и «грязные»
//     коллекции в JS-базе отсутствуют (они в конкретных репортёрах, например
//     `statsd.js`/`event.js`); здесь добавлены как общий каркас — наследнику
//     остаётся переопределить `send()`. `metric_changed` в JS-базе —
//     `throw new Error("Not implemented method!")`, здесь возвращает
//     `moleculer_error(...)` с тем же кодом 500/`NOT_IMPLEMENTED`;
//   * добавлен `init_with(registry, broker, logger)` — удобно, когда реестр
//     ещё не реализует контракт (в JS роль играет `registry.broker`).

// MetricFormatter — функция форматирования имени (JS:
// `metricNameFormatter`/`labelNameFormatter`).
pub interface MetricFormatter {
	format(name string) string
}

// MetricRegistryRef — минимальный контракт `MetricRegistry` для `init()`:
// `init()` берёт `registry.broker` и `registry.logger`.
// TODO(port): заменить на `&MetricRegistry` после порта `metrics/registry.js`.
pub interface MetricRegistryRef {
	ref_broker() Dyn
	ref_logger() Dyn
}

// MetricReporterOpts — опции репортёра (JS: `ReporterOptions`).
pub struct MetricReporterOpts {
pub mut:
	// includes — маска(и) имён, которые надо отправлять (`null` — все).
	includes Dyn
	// excludes — маска(и) имён, которые надо пропускать.
	excludes Dyn
	// metric_name_prefix — префикс имени метрики (JS: `metricNamePrefix`).
	metric_name_prefix string
	// metric_name_suffix — суффикс имени метрики (JS: `metricNameSuffix`).
	metric_name_suffix string
	// metric_name_formatter — своё форматирование имени метрики.
	metric_name_formatter ?MetricFormatter
	// label_name_formatter — своё форматирование имени метки.
	label_name_formatter ?MetricFormatter
}

// default_metric_reporter_opts — умолчания JS: все поля `null`.
pub fn default_metric_reporter_opts() MetricReporterOpts {
	return MetricReporterOpts{
		includes: Dyn(0)
		excludes: Dyn(0)
	}
}

// MetricReporterValue — одно значение метрики в снимке
// (поля `MetricBaseValue` из metrics_types_base.v).
pub struct MetricReporterValue {
pub mut:
	value     f64
	labels    map[string]Dyn
	timestamp i64
}

// MetricReporterSnapshot — снимок метрики для отправки
// (поля `MetricBaseSnapshotValue` плюс тип и единица измерения).
pub struct MetricReporterSnapshot {
pub mut:
	name   string
	typ    string
	unit   string
	values []MetricReporterValue
}

// MetricBaseReporter — базовый репортёр (JS: class MetricBaseReporter).
pub struct MetricBaseReporter {
pub mut:
	opts     MetricReporterOpts
	registry Dyn
	broker   Dyn
	logger   Dyn
	// dirty — имена метрик, изменившихся с прошлой отправки (в JS-базе нет,
	// см. шапку; заполняется через `mark_dirty` из `metric_changed`).
	dirty map[string]bool
}

// new_metric_base_reporter — конструктор `new MetricBaseReporter(opts)`.
// Как и JS, строковые `includes`/`excludes` превращаются в массив из одного
// элемента (`_.isString` → `[value]`).
pub fn new_metric_base_reporter(opts ?MetricReporterOpts) MetricBaseReporter {
	mut o := default_metric_reporter_opts()
	if v := opts {
		o = v
	}
	if o.includes is string {
		inc := o.includes as string
		mut arr := []string{cap: 1}
		arr << inc
		o.includes = Dyn(arr)
	}
	if o.excludes is string {
		exc := o.excludes as string
		mut arr := []string{cap: 1}
		arr << exc
		o.excludes = Dyn(arr)
	}
	return MetricBaseReporter{
		opts:     o
		registry: Dyn(0)
		broker:   Dyn(0)
		logger:   Dyn(0)
		dirty:    map[string]bool{}
	}
}

// init — привязка к реестру (JS: `init(registry)`):
// `this.broker = registry.broker; this.logger = registry.logger`.
pub fn (mut r MetricBaseReporter) init(registry Dyn) {
	r.registry = registry
	if registry is MetricRegistryRef {
		r.broker = registry.ref_broker()
		r.logger = registry.ref_logger()
	}
}

// init_with — явная привязка (дополнение порта, см. шапку).
pub fn (mut r MetricBaseReporter) init_with(registry Dyn, broker Dyn, logger Dyn) {
	r.registry = registry
	r.broker = broker
	r.logger = logger
}

// stop — остановка репортёра. В JS возвращает `Promise.resolve()`; в V — no-op.
pub fn (r &MetricBaseReporter) stop() {
}

// includes_list — `includes` как список масок (пусто — фильтра нет).
pub fn (r &MetricBaseReporter) includes_list() []string {
	return mask_list(r.opts.includes)
}

// excludes_list — `excludes` как список масок (пусто — фильтра нет).
pub fn (r &MetricBaseReporter) excludes_list() []string {
	return mask_list(r.opts.excludes)
}

// mask_list — `string | string[]` из `Dyn` в список строк.
//
// Массив приходит и как `[]string`, и как `[]Dyn` (после разбора JSON или
// конфига): второй вариант раньше терялся, и `includes`/`excludes` из
// опций-карты молча переставали фильтровать.
fn mask_list(v Dyn) []string {
	mut res := []string{}
	if v is string {
		if v != '' {
			res << v
		}
		return res
	}
	if v is []string {
		for s in v {
			res << s
		}
		return res
	}
	if v is []Dyn {
		for item in v {
			if item is string {
				res << item
			}
		}
	}
	return res
}

// match_metric_name — пропускать ли метрику с таким именем
// (JS: `matchMetricName`): имя должно попасть хотя бы под одну `includes`-маску
// и не попасть ни под одну `excludes`-маску.
pub fn (r &MetricBaseReporter) match_metric_name(name string) bool {
	includes := r.includes_list()
	if includes.len > 0 {
		mut found := false
		for pattern in includes {
			matched := metric_mask_match(name, pattern)
			if matched {
				found = true
				break
			}
		}
		if !found {
			return false
		}
	}
	for pattern in r.excludes_list() {
		matched := metric_mask_match(name, pattern)
		if matched {
			return false
		}
	}
	return true
}

// metric_mask_match — обёртка над `match` из utils.v: обходит падение на
// шаблоне «prefix*», когда текст равен prefix (см. `logger_match`).
fn metric_mask_match(text string, pattern string) bool {
	if !pattern.contains('?') && pattern.ends_with('*') && text == pattern[..pattern.len - 1] {
		return true
	}
	return match(text, pattern)
}

// format_metric_name — имя метрики для отправки (JS: `formatMetricName`):
// префикс + имя + суффикс, затем `metricNameFormatter`, если задан.
pub fn (r &MetricBaseReporter) format_metric_name(name string) string {
	res := '${r.opts.metric_name_prefix}${name}${r.opts.metric_name_suffix}'
	if f := r.opts.metric_name_formatter {
		return f.format(res)
	}
	return res
}

// format_label_name — имя метки для отправки (JS: `formatLabelName`).
pub fn (r &MetricBaseReporter) format_label_name(name string) string {
	if f := r.opts.label_name_formatter {
		return f.format(name)
	}
	return name
}

// metric_changed — хук «метрика изменилась» (JS: `metricChanged`).
// В JS-базе бросает `Error("Not implemented method!")`; в V ошибку
// возвращает, а наследник может переопределить (например, пометить dirty).
pub fn (mut r MetricBaseReporter) metric_changed(metric &MetricBase, value Dyn, labels map[string]Dyn, timestamp i64) IError {
	_ = metric
	_ = value
	_ = labels
	_ = timestamp
	return IError(moleculer_error('Not implemented method!', 500, 'NOT_IMPLEMENTED', map[string]Dyn{}))
}

// mark_dirty — пометить метрику изменённой (дополнение порта, см. шапку).
pub fn (mut r MetricBaseReporter) mark_dirty(name string) {
	r.dirty[name] = true
}

// is_dirty — есть ли метрика в наборе изменённых.
pub fn (r &MetricBaseReporter) is_dirty(name string) bool {
	return r.dirty[name]
}

// dirty_metrics — имена изменённых метрик (отсортированы для детерминизма).
pub fn (r &MetricBaseReporter) dirty_metrics() []string {
	mut names := r.dirty.keys()
	names.sort()
	return names
}

// clear_dirty — очистить набор изменённых (JS: `this.dirty.clear()` в event.js).
pub fn (mut r MetricBaseReporter) clear_dirty() {
	r.dirty.clear()
}

// generate_metrics_payload — собрать снимки для отправки
// (дополнение порта, см. шапку; в JS это делает конкретный репортёр).
// Метрики, не прошедшие `match_metric_name`, пропускаются; имена метрики и
// меток прогоняются через форматтеры; берётся актуальный снимок значений.
pub fn (r &MetricBaseReporter) generate_metrics_payload(metrics []MetricBase) []MetricReporterSnapshot {
	mut res := []MetricReporterSnapshot{}
	for m in metrics {
		if !r.match_metric_name(m.name) {
			continue
		}
		mut mm := m
		values := mm.snapshot()
		mut out_values := []MetricReporterValue{}
		for v in values {
			mut labels := map[string]Dyn{}
			for k, val in v.labels {
				labels[r.format_label_name(k)] = val
			}
			out_values << MetricReporterValue{
				value:     v.value
				labels:    labels
				timestamp: v.timestamp
			}
		}
		res << MetricReporterSnapshot{
			name:   r.format_metric_name(m.name)
			typ:    m.typ
			unit:   m.unit
			values: out_values
		}
	}
	return res
}

// process_metrics — снимки метрик к отправке (дополнение порта).
// При `only_changes` обрабатываются только метрики из `dirty`.
pub fn (r &MetricBaseReporter) process_metrics(metrics []MetricBase, only_changes bool) []MetricReporterSnapshot {
	if !only_changes {
		return r.generate_metrics_payload(metrics)
	}
	mut picked := []MetricBase{}
	for m in metrics {
		if r.is_dirty(m.name) {
			picked << m
		}
	}
	return r.generate_metrics_payload(picked)
}

// send — отправить метрики (дополнение порта, см. шапку).
// База ничего не отправляет: собирает снимки и возвращает их; конкретный
// репортёр переопределяет метод. `only_changes` — отправлять только dirty.
pub fn (r &MetricBaseReporter) send(metrics []MetricBase) ![]MetricReporterSnapshot {
	return r.process_metrics(metrics, false)
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MetricReporterOpts) str() string {
	return 'MetricReporterOpts'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MetricReporterValue) str() string {
	return 'MetricReporterValue'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MetricBaseReporter) str() string {
	return 'MetricBaseReporter'
}
