module vanadium

import os

// Тесты точки входа метрик: `Metrics` из `metrics_index.v`
// (порт `src/metrics/index.js` из MoleculerJS v0.15.2).

// index_test_options — опции без процессных метрик: тесты не зависят от /proc
// и не спят на замере CPU (`metrics_commons.v`).
fn index_test_options() MetricsOptions {
	mut o := default_metrics_options()
	o.collect_process_metrics = false
	return o
}

fn test_metrics_default_options() {
	o := default_metrics_options()
	assert o.enabled
	assert o.collect_process_metrics
	assert o.collect_interval == metric_registry_default_collect_interval
	assert o.collect_interval == 5
	assert o.default_aggregator == 'sum'
	assert o.default_buckets.len == metric_histogram_default_buckets.len
	assert o.default_quantiles.len == metric_histogram_default_quantiles.len
	assert o.default_max_age_seconds == metric_registry_default_max_age_seconds
	assert o.default_age_buckets == metric_registry_default_age_buckets
	assert o.default_label_name == metric_registry_default_label_name
}

fn test_metrics_options_from_dyn_bool() {
	// JS: `metrics: true` / `metrics: false`.
	on := metrics_options_from_dyn(Dyn(true))
	assert on.enabled
	assert on.collect_process_metrics

	off := metrics_options_from_dyn(Dyn(false))
	assert !off.enabled
	assert !off.collect_process_metrics
	// Остальные опции остаются дефолтными (JS: `_.defaultsDeep`).
	assert off.collect_interval == metric_registry_default_collect_interval
	assert off.default_aggregator == 'sum'
}

fn test_metrics_options_from_dyn_map() {
	mut raw := map[string]Dyn{}
	raw['enabled'] = Dyn(true)
	raw['collectProcessMetrics'] = Dyn(false)
	raw['collectInterval'] = Dyn(10)
	// Литералы массивов в `Dyn` в V 0.5.2 боксятся пустыми — собираем значения
	// в переменные (см. «Отличия от оригинала» в metrics_index.v).
	mut buckets := []f64{}
	buckets << 1.0
	buckets << 5.0
	buckets << 25.0
	mut quantiles := []f64{}
	quantiles << 0.5
	quantiles << 0.99
	raw['defaultBuckets'] = Dyn(buckets)
	raw['defaultQuantiles'] = Dyn(quantiles)
	raw['defaultMaxAgeSeconds'] = Dyn(120.0)
	raw['defaultAgeBuckets'] = Dyn(20)
	raw['defaultAggregator'] = Dyn('max')
	raw['defaultLabelName'] = Dyn('node')
	raw['defaultLabelValue'] = Dyn('node-1')
	raw['reporter'] = Dyn('Console')

	o := metrics_options_from_dyn(Dyn(raw))
	assert o.enabled
	assert !o.collect_process_metrics
	assert o.collect_interval == 10
	assert o.default_buckets.len == 3
	assert o.default_buckets[1] == 5.0
	assert o.default_quantiles.len == 2
	assert o.default_quantiles[1] == 0.99
	assert o.default_max_age_seconds == 120.0
	assert o.default_age_buckets == 20
	assert o.default_aggregator == 'max'
	assert o.default_label_name == 'node'
	assert o.default_label_value == 'node-1'
	assert as_string(o.reporter) == 'Console'
}

fn test_metrics_options_registry_options() {
	o := MetricsOptions{
		enabled:                 true
		collect_process_metrics: false
		collect_interval:        7
		reporter:                Dyn('CSV')
		default_buckets:         [1.0, 2.0]
		default_quantiles:       [0.5]
		default_aggregator:      'avg'
		default_label_name:      'nodeID'
		default_label_value:     'n1'
	}
	r := o.registry_options()
	assert r.enabled
	assert !r.collect_process_metrics
	assert r.collect_interval == 7
	assert r.default_buckets == [1.0, 2.0]
	assert r.default_quantiles == [0.5]
	assert r.default_aggregator == 'avg'
	assert r.default_label_value == 'n1'
	assert as_string(r.reporter) == 'CSV'
}

fn test_metrics_init_registers_common_metrics() {
	mut opts := default_metrics_options()
	opts.collect_process_metrics = true
	mut m := new_metrics('node-1', opts)
	assert !m.started
	assert m.node_id == 'node-1'

	m.init() or { panic('init: ${err}') }
	assert m.started
	assert m.is_enabled()
	// Стандартные метрики процесса/ОС зарегистрированы (`metrics_commons.v`).
	assert m.registry.has_metric(process_pid)
	assert m.registry.has_metric(process_uptime)
	assert m.registry.has_metric(process_memory_rss)
	assert m.registry.has_metric(os_memory_total)
	assert m.registry.store.len > 10
	// Значение PID записано сразу при регистрации.
	entry := m.registry.get_metric(process_pid) or { panic('process.pid missing') }
	pid := entry.info.get(map[string]Dyn{}) or { panic('process.pid value missing') }
	assert as_int(pid.value) == os.getpid()
	// Логи реестра перенесены в буфер фасада.
	assert m.infos.any(it == 'Metrics: Enabled')
	assert m.infos.any(it.contains('Metrics initialized (node: node-1)'))
	assert m.registry.infos.len == 0
	// Повторный init — no-op.
	before := m.registry.store.len
	m.init() or { panic('second init: ${err}') }
	assert m.registry.store.len == before
}

fn test_metrics_init_disabled() {
	mut opts := default_metrics_options()
	opts.enabled = false
	opts.collect_process_metrics = true
	mut m := new_metrics('node-2', opts)
	m.init() or { panic('init: ${err}') }
	assert m.started
	assert !m.is_enabled()
	// Выключенный реестр ничего не регистрирует (JS: `if (!opts.enabled) return null`).
	assert m.registry.store.len == 0
	assert !m.registry.has_metric(process_pid)
	// И не пишет в лог (JS: `"Metrics: Enabled"` только при enabled).
	assert m.infos.len == 0
}

fn test_metrics_init_with_reporter() {
	mut opts := index_test_options()
	opts.reporter = Dyn('Console')
	mut m := new_metrics('node-3', opts)
	m.init() or { panic('init: ${err}') }
	assert m.registry.reporters.len == 1
	assert m.infos.any(it == 'Metric reporter(s): Console')
	// Остановка отвязывает репортёров.
	m.stop()
	assert !m.started
	assert m.registry.reporters.len == 0
}

fn test_metrics_middleware_api() {
	mut m := new_metrics('node-4', index_test_options())
	// Фасад реализует `MetricsMiddlewareAPI` (главный критерий интеграции).
	mut api := MetricsMiddlewareAPI(&m)
	api.register(MetricBaseOptions{
		typ:  'counter'
		name: 'test.mw.requests'
	}) or { panic('register: ${err}') }
	api.increment('test.mw.requests', map[string]Dyn{}, 2.0)
	api.increment('test.mw.requests', map[string]Dyn{}, 3.0)

	items := m.collect()
	assert items.len == 1
	assert items[0].name == 'test.mw.requests'
	assert items[0].typ == metric_type_counter
	assert items[0].values.len == 1
	assert items[0].values[0].value == 5.0

	// Ошибка типа не роняет процесс: попадает в буфер warnings реестра.
	api.observe('test.mw.requests', 1.0, map[string]Dyn{})
	assert m.registry.warnings.len == 1
	assert m.registry.warnings[0].contains('Observing works only with histogram')

	// И `MetricRegistryAPI` (`register_*` + `set`) — для `metrics_commons.v`.
	mut rapi := MetricRegistryAPI(&m)
	rapi.set('test.mw.requests', Dyn(9.0), map[string]Dyn{}, 0) or { panic('set: ${err}') }
	assert m.collect()[0].values[0].value == 9.0
	mut handle := rapi.register_histogram(MetricBaseOptions{
		name: 'test.mw.duration'
	}) or { panic('histogram: ${err}') }
	handle.set_any(Dyn(4.0), map[string]Dyn{}, 0)
	assert m.registry.has_metric('test.mw.duration')
	hist := m.registry.get_metric('test.mw.duration') or { panic('missing') }
	assert hist.histogram.snapshot().len == 1
}

fn test_metrics_poll() {
	mut opts := default_metrics_options()
	opts.collect_process_metrics = true
	opts.collect_interval = 5
	mut m := new_metrics('node-5', opts)
	m.init() or { panic('init: ${err}') }
	// `poll` заменяет `setInterval(collectInterval)`.
	assert m.poll(1_000)
	assert m.registry.last_poll_ms == 1_000
	assert !m.poll(2_000)
	assert !m.poll(5_999)
	assert m.poll(6_000)
	assert !m.poll(6_000)

	// Без `collectProcessMetrics` тик ничего не делает.
	mut off := new_metrics('node-6', index_test_options())
	off.init() or { panic('init off: ${err}') }
	assert !off.poll(1_000)
}

fn test_metric_class_names_and_mapping() {
	names := metric_class_names()
	assert names.len == 5
	assert names[0] == 'BaseMetric'
	assert names[1] == 'CounterMetric'
	assert names[2] == 'GaugeMetric'
	// Опечатка из JS-оригинала сохранена.
	assert names[3] == 'HistrogramMetric'
	assert names[4] == 'InfoMetric'
	assert metric_class_to_type('CounterMetric') or { '' } == metric_type_counter
	assert metric_class_to_type('GaugeMetric') or { '' } == metric_type_gauge
	assert metric_class_to_type('HistrogramMetric') or { '' } == metric_type_histogram
	assert metric_class_to_type('histogrammetric') or { '' } == metric_type_histogram
	assert metric_class_to_type('InfoMetric') or { '' } == metric_type_info
	assert metric_class_to_type('BaseMetric') or { '' } == metric_kind_base
	assert metric_class_to_type('Nope') == none
}

fn test_metrics_new_from_js_options() {
	// JS: `new MetricRegistry(broker, broker.options.metrics)`.
	mut m := new_metrics_from(Dyn('broker'), Dyn(false))
	assert !m.is_enabled()
	assert m.node_id == ''
	assert m.registry.opts.collect_interval == metric_registry_default_collect_interval
	m.init() or { panic('init: ${err}') }
	assert m.registry.store.len == 0
}
