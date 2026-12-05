module volfram

import time

// Порт `src/metrics/registry.js` из MoleculerJS v0.15.2.
//
// `MetricRegistry` — центральное хранилище метрик брокера: регистрация
// (`register*`), запись значений (`increment/decrement/set/observe`), снимки
// для репортёров (`collect()` / `list()`), подписка репортёров и периодический
// сбор процессных метрик (`poll(now_ms)` вместо `setInterval`).
//
// Отличия от оригинала:
// - брокер ещё не портирован: конструктор принимает `node_id` (JS:
//   `broker.nodeID`), логгер заменён буферами `infos/debugs/warnings`;
// - `setInterval` заменён явным `poll(now_ms i64) bool` (см. ниже) — тот же
//   интервал `collectInterval`, но тик приходит снаружи; `collect()` отдаёт
//   снимок, который в JS собирали репортёры через `registry.list()`;
// - `store` — `map[string]&MetricRegistryEntry`: в V нет наследования, поэтому
//   одна запись хранит структуры всех четырёх типов и поле `typ` (в JS —
//   `Map<string, BaseMetric>` с полиморфными экземплярами);
// - `changed()` не рассылает `metricChanged` репортёрам: в порте репортёры
//   работают по запросу (`collect()` → `[]MetricReportItem`), push-цикла нет;
//   TODO(port) — вернуть push, когда у всех репортёров появится общий
//   интерфейс (сейчас `metric_changed` у `MetricBaseReporter` возвращает
//   `IError`, а у конкретных репортёров — ничего);
// - регулярные выражения имён (`/^[a-zA-Z_][a-zA-Z0-9-_:.]*$/` и меток
//   `/^[a-zA-Z_][a-zA-Z0-9-_.]*$/`) заменены посимвольной проверкой с теми же
//   наборами символов — без зависимости от `regex`;
// - ошибки — `MoleculerError` с типом `INVALID_METRIC`, тексты дословно из JS
//   (`The metric 'type' property is mandatory.`, `Invalid metric type 'x'.`, …);
// - `register()` (интерфейс middleware) принимает `MetricBaseOptions`; для
//   gauge/histogram с расширенными опциями есть `register_gauge_with()` и
//   `register_histogram_with()`;
// - `timer()` возвращает `MetricTimer` со `stop() f64` вместо замыкания
//   (в JS — `timeEnd()`); длительность в мс, как `process.hrtime()/1e6`;
// - выключенный реестр (`enabled: false`) не пишет в `store`, но `register*`
//   возвращает рабочий (не сохранённый) экземпляр — в JS возвращался `null`,
//   а `MetricHandle` в V не может быть `none`;
// - `defaultLabelName/defaultLabelValue` оставлены в опциях для совместимости
//   со старыми конфигами: в 0.15.2 они не используются (метку `nodeID`
//   собирают репортёры Prometheus/Datadog из `registry.broker.nodeID`);
// - неизвестное имя метрики в `increment/decrement/...` даёт ошибку
//   `The metric 'x' is not registered.` (в JS падал `TypeError` на `null`);
// - дефолтные бакеты/квантили берутся из `metrics_types_histogram.v`
//   (`metric_histogram_default_buckets/quantiles`), чтобы не дублировать
//   значения из JS.
//
// TODO(port): push-уведомления репортёров (`metricChanged`); `register()` с
// произвольной картой опций (`Dyn`, как `opts` в JS); процессные метрики на
// не-Linux платформах (см. `metrics_commons.v`).

// metric_registry_type_invalid — тип `MoleculerError` для ошибок реестра.
pub const metric_registry_type_invalid = 'INVALID_METRIC'

// metric_registry_default_collect_interval — `opts.collectInterval` (секунды).
pub const metric_registry_default_collect_interval = 5

// metric_registry_default_max_age_seconds — `opts.defaultMaxAgeSeconds`.
pub const metric_registry_default_max_age_seconds = 60.0

// metric_registry_default_age_buckets — `opts.defaultAgeBuckets`.
pub const metric_registry_default_age_buckets = 10

// metric_registry_default_aggregator — `opts.defaultAggregator`.
pub const metric_registry_default_aggregator = 'sum'

// metric_registry_default_label_name — `opts.defaultLabelName` (не используется
// в 0.15.2, см. шапку файла).
pub const metric_registry_default_label_name = 'nodeID'

// ─── Опции ───

// MetricRegistryOptions — опции реестра (JS: MetricRegistryOptions).
//
// Имена полей — snake_case от JS-ключей; `reporter` принимает `false`/`nil`,
// строку-имя, `[]Dyn` или `map[string]Dyn` (`{type, options}`) — как в JS.
pub struct MetricRegistryOptions {
pub mut:
	enabled                 bool = true
	collect_process_metrics bool = true
	collect_interval        int  = metric_registry_default_collect_interval
	// reporter — `false`/`nil` — без репортёров (JS: `reporter: false`).
	reporter                Dyn
	default_buckets         []f64
	default_quantiles       []f64
	default_max_age_seconds f64 = metric_registry_default_max_age_seconds
	default_age_buckets     int = metric_registry_default_age_buckets
	default_aggregator      string = metric_registry_default_aggregator
	// default_label_name/default_label_value — из старых версий, см. шапку.
	default_label_name  string = metric_registry_default_label_name
	default_label_value string
}

// MetricListOptions — фильтры `list()` (JS: `{ types, includes, excludes }`).
//
// В JS `types` — строка или массив, `includes/excludes` — маска или массив
// масок; здесь всё типизировано срезами строк.
pub struct MetricListOptions {
pub mut:
	types    []string
	includes []string
	excludes []string
}

// ─── Проверки имён ───

// metric_registry_name_valid — имя метрики (JS: `/^[a-zA-Z_][a-zA-Z0-9-_:.]*$/`).
pub fn metric_registry_name_valid(name string) bool {
	if name.len == 0 {
		return false
	}
	first := name[0]
	if !((first >= `a` && first <= `z`) || (first >= `A` && first <= `Z`) || first == `_`) {
		return false
	}
	for i := 1; i < name.len; i++ {
		c := name[i]
		ok := (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`)
			|| c == `-` || c == `_` || c == `:` || c == `.`
		if !ok {
			return false
		}
	}
	return true
}

// metric_registry_label_name_valid — имя метки
// (JS: `/^[a-zA-Z_][a-zA-Z0-9-_.]*$/`, без двоеточия).
pub fn metric_registry_label_name_valid(name string) bool {
	if name.len == 0 {
		return false
	}
	first := name[0]
	if !((first >= `a` && first <= `z`) || (first >= `A` && first <= `Z`) || first == `_`) {
		return false
	}
	for i := 1; i < name.len; i++ {
		c := name[i]
		ok := (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`)
			|| c == `-` || c == `_` || c == `.`
		if !ok {
			return false
		}
	}
	return true
}

// metric_registry_error — структурированная ошибка реестра.
fn metric_registry_error(message string, typ string, data map[string]Dyn) IError {
	return IError(moleculer_error(message, 500, typ, data))
}

// ─── Запись реестра ───

// MetricRegistryEntry — одна метрика любого типа (замена полиморфного
// `BaseMetric` из `store` в JS).
//
// Заполнено ровно одно поле, соответствующее `typ`; остальные — нулевые
// структуры (обращение к ним — ошибка вызывающего).
pub struct MetricRegistryEntry {
pub mut:
	typ       string
	counter   MetricCounter
	gauge     MetricGauge
	histogram MetricHistogram
	info      MetricInfo
}

// name — имя метрики.
pub fn (e &MetricRegistryEntry) name() string {
	if e.typ == metric_type_counter {
		return e.counter.name
	}
	if e.typ == metric_type_gauge {
		return e.gauge.name
	}
	if e.typ == metric_type_histogram {
		return e.histogram.name
	}
	if e.typ == metric_type_info {
		return e.info.name
	}
	return ''
}

// set_any — запись значения «как есть» (интерфейс `MetricHandle`).
pub fn (mut e MetricRegistryEntry) set_any(value Dyn, labels map[string]Dyn, timestamp i64) {
	if e.typ == metric_type_counter {
		e.counter.set_any(value, labels, timestamp)
		return
	}
	if e.typ == metric_type_gauge {
		e.gauge.set_any(value, labels, timestamp)
		return
	}
	if e.typ == metric_type_histogram {
		e.histogram.set_any(value, labels, timestamp)
		return
	}
	if e.typ == metric_type_info {
		e.info.set_any(value, labels, timestamp)
	}
}

// supports_increment — `isFunction(item.increment)` из JS.
pub fn (e &MetricRegistryEntry) supports_increment() bool {
	return e.typ == metric_type_counter || e.typ == metric_type_gauge
}

// supports_decrement — `isFunction(item.decrement)` из JS.
pub fn (e &MetricRegistryEntry) supports_decrement() bool {
	return e.typ == metric_type_gauge
}

// supports_set — `isFunction(item.set)` из JS (info тоже умеет `set`).
pub fn (e &MetricRegistryEntry) supports_set() bool {
	return e.typ == metric_type_counter || e.typ == metric_type_gauge || e.typ == metric_type_info
}

// supports_observe — `isFunction(item.observe)` из JS.
pub fn (e &MetricRegistryEntry) supports_observe() bool {
	return e.typ == metric_type_histogram
}

// increment — увеличить значение (counter/gauge).
pub fn (mut e MetricRegistryEntry) increment(labels map[string]Dyn, value f64, timestamp i64) ! {
	if e.typ == metric_type_counter {
		e.counter.increment(labels, value, timestamp)
		return
	}
	if e.typ == metric_type_gauge {
		e.gauge.increment(labels, value, timestamp)
		return
	}
	return metric_registry_error('Invalid metric type. Incrementing works only with counter & gauge metric types.',
		metric_registry_type_invalid, map[string]Dyn{})
}

// decrement — уменьшить значение (только gauge).
pub fn (mut e MetricRegistryEntry) decrement(labels map[string]Dyn, value f64, timestamp i64) ! {
	if e.typ == metric_type_gauge {
		e.gauge.decrement(labels, value, timestamp)
		return
	}
	if e.typ == metric_type_counter {
		// JS: counter.decrement бросает `Counter can't be decreased.`
		return metric_registry_error("Counter can't be decreased.", metric_registry_type_invalid,
			map[string]Dyn{})
	}
	return metric_registry_error('Invalid metric type. Decrementing works only with gauge metric type.',
		metric_registry_type_invalid, map[string]Dyn{})
}

// set_value — установить значение (counter/gauge/info).
pub fn (mut e MetricRegistryEntry) set_value(value Dyn, labels map[string]Dyn, timestamp i64) ! {
	if e.typ == metric_type_counter {
		e.counter.set(metric_any_to_f64(value), labels, timestamp)
		return
	}
	if e.typ == metric_type_gauge {
		// В JS `gauge.set(value, ...)` хранит значение любого типа: в спеке
		// реестра встречается `set("test.gauge-total", {action:"posts"})`.
		e.gauge.set_any(value, labels, timestamp)
		return
	}
	if e.typ == metric_type_info {
		e.info.set(value, labels, timestamp)
		return
	}
	return metric_registry_error('Invalid metric type. Value setting works only with counter, gauge & info metric types.',
		metric_registry_type_invalid, map[string]Dyn{})
}

// observe — записать наблюдение (только histogram).
pub fn (mut e MetricRegistryEntry) observe(value f64, labels map[string]Dyn, timestamp i64) ! {
	if e.typ == metric_type_histogram {
		e.histogram.observe(value, labels, timestamp)
		return
	}
	return metric_registry_error('Invalid metric type. Observing works only with histogram metric type.',
		metric_registry_type_invalid, map[string]Dyn{})
}

// reset — сбросить набор меток.
pub fn (mut e MetricRegistryEntry) reset(labels map[string]Dyn, timestamp i64) {
	if e.typ == metric_type_counter {
		e.counter.reset(labels, timestamp)
		return
	}
	if e.typ == metric_type_gauge {
		e.gauge.reset(labels, timestamp)
		return
	}
	if e.typ == metric_type_histogram {
		e.histogram.reset(labels, timestamp)
		return
	}
	if e.typ == metric_type_info {
		e.info.reset(labels, timestamp)
	}
}

// reset_all — сбросить все наборы меток.
pub fn (mut e MetricRegistryEntry) reset_all(timestamp i64) {
	if e.typ == metric_type_counter {
		e.counter.reset_all(timestamp)
		return
	}
	if e.typ == metric_type_gauge {
		e.gauge.reset_all(timestamp)
		return
	}
	if e.typ == metric_type_histogram {
		e.histogram.reset_all(timestamp)
		return
	}
	if e.typ == metric_type_info {
		e.info.reset_all(timestamp)
	}
}

// to_object — сериализация метрики (JS: `metric.toObject()`).
pub fn (mut e MetricRegistryEntry) to_object() map[string]Dyn {
	if e.typ == metric_type_counter {
		return e.counter.to_object()
	}
	if e.typ == metric_type_gauge {
		return e.gauge.to_object()
	}
	if e.typ == metric_type_histogram {
		return e.histogram.to_object()
	}
	if e.typ == metric_type_info {
		return e.info.to_object()
	}
	return map[string]Dyn{}
}

// report_item — снимок для репортёров (замена `registry.list()` в JS).
pub fn (mut e MetricRegistryEntry) report_item() MetricReportItem {
	if e.typ == metric_type_counter {
		return metric_report_item_from_counter(mut e.counter)
	}
	if e.typ == metric_type_gauge {
		return metric_report_item_from_gauge(mut e.gauge)
	}
	if e.typ == metric_type_histogram {
		return metric_report_item_from_histogram(&e.histogram)
	}
	if e.typ == metric_type_info {
		return metric_report_item_from_info(mut e.info)
	}
	return MetricReportItem{
		name:   e.name()
		typ:    e.typ
		values: []MetricReportValue{}
	}
}

// ─── Таймер ───

// MetricTimer — замена замыкания `timeEnd` из JS.
//
// `timer()` проверяет тип сразу (как JS), `stop()` пишет длительность в мс и
// возвращает её; повторный `stop()` возвращает 0.
pub struct MetricTimer {
mut:
	registry  &MetricRegistry = unsafe { nil }
	name      string
	labels    map[string]Dyn
	timestamp i64
	start     i64
	stopped   bool
}

// stop — остановить таймер и записать длительность в мс.
pub fn (mut t MetricTimer) stop() f64 {
	if t.stopped {
		return 0.0
	}
	t.stopped = true
	duration := f64(time.ticks()-t.start) / 1_000_000.0
	if t.registry == unsafe { nil } {
		return duration
	}
	entry := t.registry.store[t.name] or { return duration }
	mut e := entry
	if e.typ == metric_type_histogram {
		e.observe(duration, t.labels, t.timestamp) or {}
	} else if e.typ == metric_type_gauge {
		e.set_value(Dyn(duration), t.labels, t.timestamp) or {}
	}
	t.registry.dirty = true
	return duration
}

// ─── Реестр ───

// MetricRegistry — реестр метрик (JS: class MetricRegistry).
pub struct MetricRegistry {
pub mut:
	opts MetricRegistryOptions
	// store — метрики по имени (JS: `Map<string, BaseMetric>`).
	store map[string]&MetricRegistryEntry
	// order — порядок регистрации (JS: порядок вставки в Map).
	order []string
	// dirty — флаг «были изменения с прошлого снимка» (JS: `this.dirty`).
	dirty bool = true
	// node_id — замена `broker.nodeID`.
	node_id string
	// namespace — замена `broker.namespace` (для репортёров).
	namespace string
	// logger_name — замена `broker.getLogger("metrics")`.
	logger_name string = 'metrics'
	// reporters — инициализированные репортёры (JS: `this.reporter`).
	reporters []Dyn
	// collect_timer_active — замена `this.collectTimer` (JS: объект таймера).
	collect_timer_active bool
	// last_poll_ms — время последнего `poll()` (для интервала).
	last_poll_ms i64
	// Буферы логов (JS: logger.info/debug/warn).
	infos    []string
	debugs   []string
	warnings []string
}

// new_metric_registry — конструктор (JS: `new MetricRegistry(broker, opts)`).
//
// `node_id` заменяет `broker.nodeID`; незаполненные опции получают значения
// по умолчанию (JS: `_.defaultsDeep`).
pub fn new_metric_registry(node_id string, opts ?MetricRegistryOptions) MetricRegistry {
	mut o := opts or { MetricRegistryOptions{} }
	if o.collect_interval <= 0 {
		o.collect_interval = metric_registry_default_collect_interval
	}
	if o.default_buckets.len == 0 {
		o.default_buckets = metric_histogram_default_buckets.clone()
	}
	if o.default_quantiles.len == 0 {
		o.default_quantiles = metric_histogram_default_quantiles.clone()
	}
	if o.default_max_age_seconds <= 0 {
		o.default_max_age_seconds = metric_registry_default_max_age_seconds
	}
	if o.default_age_buckets <= 0 {
		o.default_age_buckets = metric_registry_default_age_buckets
	}
	if o.default_aggregator == '' {
		o.default_aggregator = metric_registry_default_aggregator
	}
	if o.default_label_name == '' {
		o.default_label_name = metric_registry_default_label_name
	}
	mut r := MetricRegistry{
		opts:      o
		store:     map[string]&MetricRegistryEntry{}
		order:     []string{}
		dirty:     true
		node_id:   node_id
		reporters: []Dyn{}
		infos:     []string{}
		debugs:    []string{}
		warnings:  []string{}
	}
	if r.opts.enabled {
		r.infos << 'Metrics: Enabled'
	}
	return r
}

// is_enabled — включён ли сбор (JS: isEnabled()).
pub fn (r &MetricRegistry) is_enabled() bool {
	return r.opts.enabled
}

// has_metric — есть ли метрика в хранилище (JS: hasMetric()).
pub fn (r &MetricRegistry) has_metric(name string) bool {
	if !r.opts.enabled {
		return false
	}
	r.store[name] or { return false }
	return true
}

// get_metric — метрика по имени или `none` (JS: getMetric() → item/null).
pub fn (r &MetricRegistry) get_metric(name string) ?&MetricRegistryEntry {
	if !r.opts.enabled {
		return none
	}
	entry := r.store[name] or { return none }
	return entry
}

// validate_opts — проверки `register()` из JS (тексты дословно).
fn (r &MetricRegistry) validate_opts(name string, typ string, label_names []string) ! {
	if typ == '' {
		return metric_registry_error("The metric 'type' property is mandatory.",
			metric_registry_type_invalid, map[string]Dyn{})
	}
	if name == '' {
		return metric_registry_error("The metric 'name' property is mandatory.",
			metric_registry_type_invalid, map[string]Dyn{})
	}
	if !metric_registry_name_valid(name) {
		return metric_registry_error("The metric 'name' is not valid: ${name}",
			metric_registry_type_invalid, map[string]Dyn{'name': Dyn(name)})
	}
	for label_name in label_names {
		if !metric_registry_label_name_valid(label_name) {
			return metric_registry_error("The '${name}' metric label name is not valid: ${label_name}",
				metric_registry_type_invalid, map[string]Dyn{
					'name':  Dyn(name)
					'label': Dyn(label_name)
				})
		}
	}
	if _ := metric_type_from_str(typ) {
		return
	}
	return metric_registry_error("Invalid metric type '${typ}'.", metric_registry_type_invalid,
		map[string]Dyn{'type': Dyn(typ)})
}

// put_entry — сохранить запись (выключенный реестр не пишет в store).
fn (mut r MetricRegistry) put_entry(entry &MetricRegistryEntry) &MetricRegistryEntry {
	if r.opts.enabled {
		name := entry.name()
		if name !in r.store {
			r.order << name
		}
		r.store[name] = entry
		r.dirty = true
	}
	return entry
}

// build_entry — создать метрику нужного типа по базовым опциям.
fn (r &MetricRegistry) build_entry(typ string, opts MetricBaseOptions) &MetricRegistryEntry {
	mut o := opts
	o.typ = typ
	mut entry := &MetricRegistryEntry{
		typ: typ
	}
	if typ == metric_type_counter {
		entry.counter = new_metric_counter(o)
	} else if typ == metric_type_gauge {
		gauge_opts := MetricGaugeOptions{
			MetricBaseOptions: o
		}
		entry.gauge = new_metric_gauge(gauge_opts)
	} else if typ == metric_type_histogram {
		entry.histogram = new_metric_histogram(r.histogram_options(o))
	} else if typ == metric_type_info {
		entry.info = new_metric_info(o)
	}
	return entry
}

// histogram_options — базовые опции + дефолты реестра для гистограммы.
pub fn (r &MetricRegistry) histogram_options(opts MetricBaseOptions) MetricHistogramOptions {
	mut o := MetricHistogramOptions{
		MetricBaseOptions:       opts
		default_buckets:         r.opts.default_buckets
		default_quantiles:       r.opts.default_quantiles
		default_max_age_seconds: r.opts.default_max_age_seconds
		default_age_buckets:     r.opts.default_age_buckets
	}
	o.typ = metric_type_histogram
	// JS: `buckets`/`quantiles` по умолчанию `true` — брать дефолтные.
	o.use_default_buckets = true
	o.use_default_quantiles = true
	return o
}

// register_entry — порт `register(opts)`: проверки, создание, сохранение.
pub fn (mut r MetricRegistry) register_entry(opts MetricBaseOptions) !&MetricRegistryEntry {
	r.validate_opts(opts.name, opts.typ, opts.label_names)!
	typ := opts.typ.to_lower()
	entry := r.build_entry(typ, opts)
	return r.put_entry(entry)
}

// register — регистрация без возврата (интерфейс `MetricsMiddlewareAPI`).
//
// В JS `register` возвращает экземпляр; здесь результат доступен через
// `register_entry`, а этот метод нужен middleware.
pub fn (mut r MetricRegistry) register(opts MetricBaseOptions) ! {
	r.register_entry(opts)!
}

// register_counter — counter (интерфейс `MetricRegistryAPI`).
pub fn (mut r MetricRegistry) register_counter(opts MetricBaseOptions) !MetricHandle {
	mut o := opts
	o.typ = metric_type_counter
	entry := r.register_entry(o)!
	return MetricHandle(entry)
}

// register_gauge — gauge (интерфейс `MetricRegistryAPI`).
pub fn (mut r MetricRegistry) register_gauge(opts MetricBaseOptions) !MetricHandle {
	mut o := opts
	o.typ = metric_type_gauge
	entry := r.register_entry(o)!
	return MetricHandle(entry)
}

// register_histogram — histogram с дефолтами реестра.
pub fn (mut r MetricRegistry) register_histogram(opts MetricBaseOptions) !MetricHandle {
	mut o := opts
	o.typ = metric_type_histogram
	entry := r.register_entry(o)!
	return MetricHandle(entry)
}

// register_info — info (интерфейс `MetricRegistryAPI`).
pub fn (mut r MetricRegistry) register_info(opts MetricBaseOptions) !MetricHandle {
	mut o := opts
	o.typ = metric_type_info
	entry := r.register_entry(o)!
	return MetricHandle(entry)
}

// register_gauge_with — gauge с расширенными опциями (JS: `rate`).
pub fn (mut r MetricRegistry) register_gauge_with(opts MetricGaugeOptions) !MetricHandle {
	r.validate_opts(opts.name, metric_type_gauge, opts.label_names)!
	mut o := opts
	o.typ = metric_type_gauge
	mut entry := &MetricRegistryEntry{
		typ: metric_type_gauge
	}
	entry.gauge = new_metric_gauge(o)
	r.put_entry(entry)
	return MetricHandle(entry)
}

// register_histogram_with — histogram с расширенными опциями (бакеты, квантили).
pub fn (mut r MetricRegistry) register_histogram_with(opts MetricHistogramOptions) !MetricHandle {
	r.validate_opts(opts.name, metric_type_histogram, opts.label_names)!
	mut o := opts
	o.typ = metric_type_histogram
	mut entry := &MetricRegistryEntry{
		typ: metric_type_histogram
	}
	entry.histogram = new_metric_histogram(o)
	r.put_entry(entry)
	return MetricHandle(entry)
}

// not_registered_error — ошибка «метрики нет в реестре».
fn (r &MetricRegistry) not_registered_error(name string) IError {
	return metric_registry_error("The metric '${name}' is not registered.",
		metric_registry_type_invalid, map[string]Dyn{'name': Dyn(name)})
}

// increment — увеличить на `value` (интерфейс `MetricsMiddlewareAPI`).
pub fn (mut r MetricRegistry) increment(name string, labels map[string]Dyn, value f64) {
	r.increment_at(name, labels, value, 0) or { r.warnings << err.msg() }
}

// increment_at — `increment` с явной меткой времени (JS: `increment(name, labels, value, timestamp)`).
pub fn (mut r MetricRegistry) increment_at(name string, labels map[string]Dyn, value f64, timestamp i64) ! {
	if !r.opts.enabled {
		return
	}
	entry := r.store[name] or { return r.not_registered_error(name) }
	mut e := entry
	e.increment(labels, value, timestamp)!
	r.dirty = true
}

// decrement — уменьшить на `value` (интерфейс `MetricsMiddlewareAPI`).
pub fn (mut r MetricRegistry) decrement(name string, labels map[string]Dyn, value f64) {
	r.decrement_at(name, labels, value, 0) or { r.warnings << err.msg() }
}

// decrement_at — `decrement` с меткой времени.
pub fn (mut r MetricRegistry) decrement_at(name string, labels map[string]Dyn, value f64, timestamp i64) ! {
	if !r.opts.enabled {
		return
	}
	entry := r.store[name] or { return r.not_registered_error(name) }
	mut e := entry
	e.decrement(labels, value, timestamp)!
	r.dirty = true
}

// observe — записать наблюдение (интерфейс `MetricsMiddlewareAPI`).
pub fn (mut r MetricRegistry) observe(name string, value f64, labels map[string]Dyn) {
	r.observe_at(name, value, labels, 0) or { r.warnings << err.msg() }
}

// observe_at — `observe` с меткой времени.
pub fn (mut r MetricRegistry) observe_at(name string, value f64, labels map[string]Dyn, timestamp i64) ! {
	if !r.opts.enabled {
		return
	}
	entry := r.store[name] or { return r.not_registered_error(name) }
	mut e := entry
	e.observe(value, labels, timestamp)!
	r.dirty = true
}

// set — установить значение (интерфейс `MetricRegistryAPI`).
pub fn (mut r MetricRegistry) set(name string, value Dyn, labels map[string]Dyn, timestamp i64) ! {
	if !r.opts.enabled {
		return
	}
	entry := r.store[name] or { return r.not_registered_error(name) }
	mut e := entry
	e.set_value(value, labels, timestamp)!
	r.dirty = true
}

// reset — сбросить набор меток (JS: reset(name, labels, timestamp)).
pub fn (mut r MetricRegistry) reset(name string, labels map[string]Dyn) ! {
	r.reset_at(name, labels, 0)!
}

// reset_at — `reset` с меткой времени.
pub fn (mut r MetricRegistry) reset_at(name string, labels map[string]Dyn, timestamp i64) ! {
	if !r.opts.enabled {
		return
	}
	entry := r.store[name] or { return r.not_registered_error(name) }
	mut e := entry
	e.reset(labels, timestamp)
	r.dirty = true
}

// reset_all — сбросить все наборы меток (JS: resetAll(name, timestamp)).
pub fn (mut r MetricRegistry) reset_all(name string) ! {
	r.reset_all_at(name, 0)!
}

// reset_all_at — `reset_all` с меткой времени.
pub fn (mut r MetricRegistry) reset_all_at(name string, timestamp i64) ! {
	if !r.opts.enabled {
		return
	}
	entry := r.store[name] or { return r.not_registered_error(name) }
	mut e := entry
	e.reset_all(timestamp)
	r.dirty = true
}

// timer — запустить таймер (JS: `timer(name, labels, timestamp)`).
//
// В отличие от JS, тип проверяется сразу: `Invalid metric type. Timing works
// only with histogram or gauge metric types`.
pub fn (mut r MetricRegistry) timer(name string, labels map[string]Dyn, timestamp i64) !MetricTimer {
	if r.opts.enabled && name != '' {
		entry := r.store[name] or { return r.not_registered_error(name) }
		if !entry.supports_observe() && !entry.supports_set() {
			return metric_registry_error('Invalid metric type. Timing works only with histogram or gauge metric types',
				metric_registry_type_invalid, map[string]Dyn{'name': Dyn(name)})
		}
	}
	return MetricTimer{
		registry:  &r
		name:      name
		labels:    labels
		timestamp: timestamp
		start:     time.ticks()
	}
}

// timer_now — `timer` без метки времени (JS: timestamp не задан).
pub fn (mut r MetricRegistry) timer_now(name string, labels map[string]Dyn) !MetricTimer {
	return r.timer(name, labels, 0)
}

// changed — уведомление об изменении (JS: changed(metric, value, labels, timestamp)).
//
// В порте только поднимает `dirty`: репортёры забирают снимок сами.
pub fn (mut r MetricRegistry) changed(name string, value Dyn, labels map[string]Dyn, timestamp i64) {
	r.dirty = true
	if name == '' {
		return
	}
	r.debugs << 'Metric changed: ${name}'
}

// pluralize_unit — склонение единицы (JS: pluralizeUnit(unit)).
pub fn (r &MetricRegistry) pluralize_unit(unit string) string {
	return metric_pluralize_unit(unit)
}

// list — снимки метрик с фильтрами (JS: `list({ types, includes, excludes })`).
pub fn (mut r MetricRegistry) list(opts ?MetricListOptions) []MetricReportItem {
	o := opts or { MetricListOptions{} }
	mut types := []string{}
	for t in o.types {
		types << t.to_lower()
	}
	mut items := []MetricReportItem{}
	for name in r.order {
		entry := r.store[name] or { continue }
		if types.len > 0 && entry.typ !in types {
			continue
		}
		if o.includes.len > 0 {
			mut included := false
			for pattern in o.includes {
				if volfram.match(name, pattern) {
					included = true
					break
				}
			}
			if !included {
				continue
			}
		}
		if o.excludes.len > 0 {
			mut excluded := false
			for pattern in o.excludes {
				if volfram.match(name, pattern) {
					excluded = true
					break
				}
			}
			if excluded {
				continue
			}
		}
		mut e := entry
		items << e.report_item()
	}
	return items
}

// collect — снимок всех метрик (замена `registry.list()` из JS).
pub fn (mut r MetricRegistry) collect() []MetricReportItem {
	items := r.list(none)
	r.dirty = false
	return items
}

// reporter_options — нормализация `opts.reporter` в список (JS: массив + compact).
pub fn metric_registry_reporter_options(raw Dyn) []Dyn {
	mut out := []Dyn{}
	if raw is string {
		out << raw
		return out
	}
	if raw is []Dyn {
		for item in raw {
			if item is bool {
				if item {
					out << item
				}
				continue
			}
			out << item
		}
		return out
	}
	if is_map(raw) {
		// V 0.5.2: `out << raw` для smartcast-карты генерирует битый C
		// (`*(map*)(raw._object)` как инициализатор `Dyn`), поэтому бокс явный
		// через `is_map`/`as_map` (без smartcast).
		out << Dyn(as_map(raw))
		return out
	}
	return out
}

// reporter_label — имя репортёра для сообщения `Metric reporter(s): ...`.
fn metric_registry_reporter_label(opt Dyn) string {
	if opt is string {
		return opt
	}
	if opt is map[string]Dyn {
		typ := opt['type'] or { Dyn(0) }
		if typ is string {
			return typ
		}
	}
	return index_value_name(opt)
}

// MetricReporterHandle — минимальный общий контракт репортёров.
//
// В JS репортёры наследуют `BaseReporter`; в V общего интерфейса не было,
// поэтому он объявлен здесь (нужен только `init` и `stop`).
pub interface MetricReporterHandle {
mut:
	init(registry Dyn)
	stop()
}

// metric_registry_reporter_handle — привести `Dyn` к `MetricReporterHandle`.
fn metric_registry_reporter_handle(raw Dyn) ?MetricReporterHandle {
	if raw is MetricReporterHandle {
		return raw
	}
	return none
}

// init — инициализация реестра (JS: `init()`).
//
// Резолвит репортёров, вызывает `init(this)`, регистрирует стандартные метрики
// и делает первый снимок процессных метрик. Периодический сбор — `poll()`.
pub fn (mut r MetricRegistry) init() ! {
	if !r.opts.enabled {
		return
	}
	mut labels := []string{}
	for opt in metric_registry_reporter_options(r.opts.reporter) {
		resolved := resolve_reporter(opt)!
		handle := metric_registry_reporter_handle(resolved.value) or {
			return metric_registry_error("Invalid metric reporter type '${index_value_name(resolved.value)}'.",
				metric_registry_type_invalid, map[string]Dyn{})
		}
		mut rep := handle
		rep.init(Dyn(r))
		r.reporters << Dyn(rep)
		labels << metric_registry_reporter_label(opt)
	}
	if labels.len > 0 {
		r.infos << 'Metric reporter(s): ${labels.join(', ')}'
	}
	if r.opts.collect_process_metrics {
		r.collect_timer_active = true
		register_common_metrics(mut r)!
		update_common_metrics(mut r)!
	}
}

// poll — тик периодического сбора (замена `setInterval`).
//
// Возвращает `true`, если сбор выполнен (интервал `collectInterval` истёк).
// `now_ms` — текущее время в мс (в тестах подставляется вручную).
pub fn (mut r MetricRegistry) poll(now_ms i64) bool {
	if !r.opts.enabled || !r.opts.collect_process_metrics {
		return false
	}
	interval := i64(r.opts.collect_interval) * 1000
	if r.last_poll_ms != 0 && now_ms-r.last_poll_ms < interval {
		return false
	}
	r.last_poll_ms = now_ms
	r.update_process_metrics() or { r.warnings << err.msg() }
	return true
}

// update_process_metrics — снимок стандартных метрик (JS: updateCommonMetrics).
pub fn (mut r MetricRegistry) update_process_metrics() ! {
	update_common_metrics(mut r)!
}

// stop — остановить репортёров и таймер (JS: `stop()`).
pub fn (mut r MetricRegistry) stop() {
	for rep in r.reporters {
		if rep is MetricReporterHandle {
			mut handle := rep
			handle.stop()
		}
	}
	r.reporters = []Dyn{}
	r.collect_timer_active = false
}

// ref_broker — замена `registry.broker` для репортёров (`MetricRegistryRef`).
pub fn (r &MetricRegistry) ref_broker() Dyn {
	return Dyn(MetricRegistryBrokerRef{
		node_id:   r.node_id
		namespace: r.namespace
	})
}

// ref_logger — замена `registry.logger` для репортёров (`MetricRegistryRef`).
pub fn (r &MetricRegistry) ref_logger() Dyn {
	return Dyn(r.logger_name)
}

// MetricRegistryBrokerRef — минимум «брокера», который читают репортёры
// (`broker.nodeID`, `broker.namespace`).
pub struct MetricRegistryBrokerRef {
pub:
	node_id   string
	namespace string
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MetricRegistryOptions) str() string {
	return 'MetricRegistryOptions'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MetricTimer) str() string {
	return 'MetricTimer'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MetricRegistry) str() string {
	return 'MetricRegistry'
}
