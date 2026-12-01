module vanadium

// Порт `src/metrics/index.js` из MoleculerJS v0.15.2.
//
// В оригинале `index.js` — только реэкспорт: `METRIC`, `MetricRegistry`,
// классы метрик (`BaseMetric`, `CounterMetric`, `GaugeMetric`,
// `HistrogramMetric`, `InfoMetric`) и `Reporters`. В порте роли распределены по
// файлам (`metrics_registry.v`, `metrics_types_*.v`, `metrics_reporters_*.v`),
// а этот файл — точка входа `Metrics`: то, чем в JS владеет брокер
// (`broker.metrics`). Фасад создаёт реестр по опциям брокера, поднимает и
// останавливает его, опрашивает процессные метрики (`metrics_commons.v`) и
// отдаёт реестр наружу.
//
// Отличия от оригинала:
// - `module.exports = { METRIC, MetricRegistry, ... }` → типы V плюс
//   `metrics_metric_class_names` с именами экспортов (порядок как в JS,
//   включая опечатку `HistrogramMetric` — она в оригинале);
// - брокер ещё не портирован: `Metrics` хранит `broker: Dyn` и `node_id`,
//   поэтому `init()` не принимает аргументов (JS: `new MetricRegistry(broker,
//   broker.options.metrics)`), а `new_metrics_from(broker, opts)` повторяет
//   JS-вызов с `Dyn`-опциями (`metrics: true` / карта);
// - `broker.metrics` — свойство в JS → аксессор `metrics()`; в JS middleware
//   берёт реестр как `broker.metrics`, здесь — `MetricsMiddlewareAPI(m)`
//   (фасад делегирует `increment/decrement/observe/register` в реестр);
// - `Metrics` реализует и `MetricRegistryAPI` (`register_*`, `set`), поэтому
//   `register_common_metrics(mut api)` из `metrics_commons.v` работает с
//   фасадом так же, как с реестром;
// - `setInterval` в `init()` → явный `poll(now_ms)` (см. `metrics_registry.v`);
// - логи реестра (`infos/warnings/debugs`) копируются в буферы фасада, чтобы
//   точка входа отдавала один поток сообщений (в JS — общий `logger`);
// - `stop()` синхронный (в JS возвращал `Promise.all`);
// - репортёры только поднимаются (`init`) и останавливаются (`stop`): push
//   `metricChanged` в реестре пока не включён (см. TODO в `metrics_registry.v`),
//   поэтому снимок забирают через `collect()`, а не через репортёрский `flush`.
//
// TODO(port): `broker.metrics` как поле брокера — после порта `service_broker.v`.
// TODO(port): подписка на события метрик (`$metrics.*`) — событий в порте нет.
// TODO(port): `Metrics.init(broker)` с реальным брокером (сейчас `node_id`).

// metrics_metric_class_names — имена классов метрик, которые экспортирует
// `index.js` (порядок и написание — как в оригинале, с `HistrogramMetric`).
pub const metrics_metric_class_names = ['BaseMetric', 'CounterMetric', 'GaugeMetric',
	'HistrogramMetric', 'InfoMetric']

// metric_class_names — копия списка экспортируемых классов метрик.
pub fn metric_class_names() []string {
	return metrics_metric_class_names.clone()
}

// metric_class_to_type — имя класса из `index.js` → вид метрики.
//
// Нужен для JS-конфигов, где тип метрики задают классом (`CounterMetric`).
// Опечатка оригинала `HistrogramMetric` принимается наравне с правильной.
pub fn metric_class_to_type(class_name string) ?string {
	match class_name.to_lower() {
		'basemetric' {
			return metric_kind_base
		}
		'countermetric' {
			return metric_type_counter
		}
		'gaugemetric' {
			return metric_type_gauge
		}
		'histrogrammetric', 'histogrammetric' {
			return metric_type_histogram
		}
		'infometric' {
			return metric_type_info
		}
		else {
			return none
		}
	}
}

// metrics_float_list — `Dyn` со списком чисел → `[]f64` (для бакетов/квантилей).
pub fn metrics_float_list(value Dyn) []f64 {
	mut out := []f64{}
	if value is []f64 {
		for x in value {
			out << x
		}
		return out
	}
	if value is []int {
		for x in value {
			out << f64(x)
		}
		return out
	}
	if value is []i64 {
		for x in value {
			out << f64(x)
		}
		return out
	}
	if value is []Dyn {
		for x in value {
			out << as_f64(x)
		}
		return out
	}
	if value is int {
		out << f64(value)
	} else if value is f64 {
		out << value
	}
	return out
}

// ─── Опции точки входа ───

// MetricsOptions — опции `Metrics` (JS: `broker.options.metrics`).
pub struct MetricsOptions {
pub mut:
	// enabled — включён ли сбор метрик.
	enabled bool = true
	// collect_process_metrics — собирать ли стандартные метрики процесса/ОС
	// (в JS — `NODE_ENV !== "test"`).
	collect_process_metrics bool = true
	// collect_interval — период `poll()`, секунды.
	collect_interval int = metric_registry_default_collect_interval
	// reporter — `false`/имя/карта/массив — как в JS.
	reporter Dyn
	// default_buckets — бакеты гистограмм по умолчанию (мс).
	default_buckets []f64
	// default_quantiles — квантили гистограмм по умолчанию.
	default_quantiles []f64
	// default_max_age_seconds — окно квантилей по умолчанию.
	default_max_age_seconds f64 = metric_registry_default_max_age_seconds
	// default_age_buckets — число окон квантилей по умолчанию.
	default_age_buckets int = metric_registry_default_age_buckets
	// default_aggregator — агрегатор гистограмм по умолчанию.
	default_aggregator string = metric_registry_default_aggregator
	// default_label_name — метка для метрик без меток (см. `collect()`).
	default_label_name string = metric_registry_default_label_name
	// default_label_value — значение этой метки.
	default_label_value string
}

// default_metrics_options — опции по умолчанию.
pub fn default_metrics_options() MetricsOptions {
	return MetricsOptions{
		enabled:                 true
		collect_process_metrics: true
		collect_interval:        metric_registry_default_collect_interval
		reporter:                Dyn(0)
		default_buckets:         metric_histogram_default_buckets.clone()
		default_quantiles:       metric_histogram_default_quantiles.clone()
		default_max_age_seconds: metric_registry_default_max_age_seconds
		default_age_buckets:     metric_registry_default_age_buckets
		default_aggregator:      metric_registry_default_aggregator
		default_label_name:      metric_registry_default_label_name
	}
}

// metrics_options_from_dyn — нормализация опций (JS: `_.defaultsDeep`).
//
// Принимает `bool` (JS: `metrics: true`), карту с JS-ключами (`collectInterval`,
// `defaultBuckets`, `reporter`, ...) или готовые `MetricsOptions`.
pub fn metrics_options_from_dyn(opts Dyn) MetricsOptions {
	mut o := default_metrics_options()
	if opts is bool {
		o.enabled = opts
		if !opts {
			o.collect_process_metrics = false
		}
		return o
	}
	if opts is MetricsOptions {
		mut given := opts
		if given.collect_interval <= 0 {
			given.collect_interval = o.collect_interval
		}
		if given.default_buckets.len == 0 {
			given.default_buckets = o.default_buckets.clone()
		}
		if given.default_quantiles.len == 0 {
			given.default_quantiles = o.default_quantiles.clone()
		}
		if given.default_max_age_seconds <= 0 {
			given.default_max_age_seconds = o.default_max_age_seconds
		}
		if given.default_age_buckets <= 0 {
			given.default_age_buckets = o.default_age_buckets
		}
		if given.default_aggregator == '' {
			given.default_aggregator = o.default_aggregator
		}
		if given.default_label_name == '' {
			given.default_label_name = o.default_label_name
		}
		return given
	}
	if is_map(opts) {
		m := as_map(opts)
		if v := m['enabled'] {
			o.enabled = as_bool(v)
		}
		if v := m['collectProcessMetrics'] {
			o.collect_process_metrics = as_bool(v)
		}
		if v := m['collectInterval'] {
			o.collect_interval = as_int(v)
		}
		if v := m['reporter'] {
			o.reporter = v
		}
		if v := m['defaultBuckets'] {
			o.default_buckets = metrics_float_list(v)
		}
		if v := m['defaultQuantiles'] {
			o.default_quantiles = metrics_float_list(v)
		}
		if v := m['defaultMaxAgeSeconds'] {
			o.default_max_age_seconds = as_f64(v)
		}
		if v := m['defaultAgeBuckets'] {
			o.default_age_buckets = as_int(v)
		}
		if v := m['defaultAggregator'] {
			o.default_aggregator = as_string(v)
		}
		if v := m['defaultLabelName'] {
			o.default_label_name = as_string(v)
		}
		if v := m['defaultLabelValue'] {
			o.default_label_value = as_string(v)
		}
	}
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
	return o
}

// registry_options — опции фасада → опции реестра.
pub fn (o &MetricsOptions) registry_options() MetricRegistryOptions {
	return MetricRegistryOptions{
		enabled:                 o.enabled
		collect_process_metrics: o.collect_process_metrics
		collect_interval:        o.collect_interval
		reporter:                o.reporter
		default_buckets:         o.default_buckets
		default_quantiles:       o.default_quantiles
		default_max_age_seconds: o.default_max_age_seconds
		default_age_buckets:     o.default_age_buckets
		default_aggregator:      o.default_aggregator
		default_label_name:      o.default_label_name
		default_label_value:     o.default_label_value
	}
}

// ─── Фасад ───

// Metrics — точка входа метрик (в JS: `broker.metrics` + `index.js`).
@[heap]
pub struct Metrics {
pub mut:
	// broker — брокер (JS: `this.broker`); `Dyn(0)`, пока брокера нет.
	broker Dyn
	// node_id — замена `broker.nodeID`.
	node_id string
	// registry — реестр метрик.
	registry MetricRegistry
	// started — поднят ли фасад (`init()` вызван, `stop()` — нет).
	started bool
	// infos — буфер info-логов реестра и фасада.
	infos []string
	// warnings — буфер warning-логов.
	warnings []string
	// debugs — буфер debug-логов.
	debugs []string
}

// new_metrics — конструктор фасада (JS: `new MetricRegistry(broker, opts)`).
pub fn new_metrics(node_id string, opts ?MetricsOptions) Metrics {
	mut o := opts or { default_metrics_options() }
	o = metrics_options_from_dyn(Dyn(o))
	mut m := Metrics{
		broker:   Dyn(0)
		node_id:  node_id
		infos:    []string{}
		warnings: []string{}
		debugs:   []string{}
	}
	m.registry = new_metric_registry(node_id, o.registry_options())
	return m
}

// new_metrics_from — конструктор с JS-подобными опциями (`true` / карта / ...).
pub fn new_metrics_from(broker Dyn, opts Dyn) Metrics {
	o := metrics_options_from_dyn(opts)
	mut m := new_metrics('', o)
	m.broker = broker
	return m
}

// init — поднять метрики (JS: `metrics.init()` в конструкторе брокера).
//
// Резолвит репортёров, регистрирует стандартные метрики процесса/ОС и делает
// первый снимок (`metrics_commons.v`). Повторный вызов — no-op.
pub fn (mut m Metrics) init() ! {
	if m.started {
		return
	}
	m.registry.init()!
	m.started = true
	m.collect_logs()
	if m.registry.is_enabled() {
		m.infos << 'Metrics initialized (node: ${m.node_id})'
	}
}

// stop — остановить репортёров и периодический сбор (JS: `metrics.stop()`).
pub fn (mut m Metrics) stop() {
	m.registry.stop()
	m.started = false
	m.collect_logs()
}

// collect_logs — перенести буферы реестра в буферы фасада.
fn (mut m Metrics) collect_logs() {
	if m.registry.infos.len > 0 {
		m.infos << m.registry.infos
		m.registry.infos = []string{}
	}
	if m.registry.warnings.len > 0 {
		m.warnings << m.registry.warnings
		m.registry.warnings = []string{}
	}
	if m.registry.debugs.len > 0 {
		m.debugs << m.registry.debugs
		m.registry.debugs = []string{}
	}
}

// poll — тик периодического сбора (замена `setInterval` в `init()`).
//
// `true`, если сбор выполнен (прошёл `collectInterval`).
pub fn (mut m Metrics) poll(now_ms i64) bool {
	done := m.registry.poll(now_ms)
	m.collect_logs()
	return done
}

// metrics — аксессор реестра (JS: `broker.metrics`).
pub fn (m &Metrics) metrics() &MetricRegistry {
	return &m.registry
}

// is_enabled — включён ли сбор.
pub fn (m &Metrics) is_enabled() bool {
	return m.registry.is_enabled()
}

// options — действующие опции реестра.
pub fn (m &Metrics) options() MetricRegistryOptions {
	return m.registry.opts
}

// collect — снимок всех метрик (делегат `MetricRegistry.collect`).
pub fn (mut m Metrics) collect() []MetricReportItem {
	return m.registry.collect()
}

// drain_infos — забрать накопленные info-логи фасада.
pub fn (mut m Metrics) drain_infos() []string {
	out := m.infos.clone()
	m.infos = []string{}
	return out
}

// drain_warnings — забрать накопленные warning-логи фасада.
pub fn (mut m Metrics) drain_warnings() []string {
	out := m.warnings.clone()
	m.warnings = []string{}
	return out
}

// ─── Контракты для middleware и `metrics_commons.v` ───

// increment — `MetricsMiddlewareAPI`.
pub fn (mut m Metrics) increment(name string, labels map[string]Dyn, value f64) {
	m.registry.increment(name, labels, value)
}

// decrement — `MetricsMiddlewareAPI`.
pub fn (mut m Metrics) decrement(name string, labels map[string]Dyn, value f64) {
	m.registry.decrement(name, labels, value)
}

// observe — `MetricsMiddlewareAPI`.
pub fn (mut m Metrics) observe(name string, value f64, labels map[string]Dyn) {
	m.registry.observe(name, value, labels)
}

// register — `MetricsMiddlewareAPI`.
pub fn (mut m Metrics) register(opts MetricBaseOptions) ! {
	m.registry.register(opts)!
}

// register_counter — `MetricRegistryAPI`.
pub fn (mut m Metrics) register_counter(opts MetricBaseOptions) !MetricHandle {
	return m.registry.register_counter(opts)
}

// register_gauge — `MetricRegistryAPI`.
pub fn (mut m Metrics) register_gauge(opts MetricBaseOptions) !MetricHandle {
	return m.registry.register_gauge(opts)
}

// register_histogram — `MetricRegistryAPI`.
pub fn (mut m Metrics) register_histogram(opts MetricBaseOptions) !MetricHandle {
	return m.registry.register_histogram(opts)
}

// register_info — `MetricRegistryAPI`.
pub fn (mut m Metrics) register_info(opts MetricBaseOptions) !MetricHandle {
	return m.registry.register_info(opts)
}

// set — `MetricRegistryAPI`.
pub fn (mut m Metrics) set(name string, value Dyn, labels map[string]Dyn, timestamp i64) ! {
	m.registry.set(name, value, labels, timestamp)!
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MetricsOptions) str() string {
	return 'MetricsOptions'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &Metrics) str() string {
	return 'Metrics'
}
