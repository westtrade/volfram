module vanadium

// Тесты `vanadium/metrics_registry.v` (порт src/metrics/registry.js).
//
// Проверяется поведение JS-класса `MetricRegistry`: опции по умолчанию и
// пользовательские, проверки `register()`, хранилище (`hasMetric`/`getMetric`),
// запись значений (`increment/decrement/set/observe`), снимки (`collect`/`list`),
// таймер, `reset/resetAll`, разрешение репортёров, `poll()` вместо
// `setInterval`, а также совместимость с `MetricRegistryAPI` (commons) и
// `MetricsMiddlewareAPI` (middleware).

// registry_test_options — реестр без процессных метрик и репортёров.
fn registry_test_options() MetricRegistryOptions {
	return MetricRegistryOptions{
		collect_process_metrics: false
	}
}

fn registry_test_counter(r &MetricRegistry, name string) MetricHandle {
	mut reg := unsafe { r }
	return reg.register_counter(MetricBaseOptions{
		name: name
	}) or { panic('register counter ${name} failed: ${err}') }
}

// ─── Конструктор ───

fn test_registry_default_options() {
	r := new_metric_registry('node-1', none)
	assert r.is_enabled()
	assert r.node_id == 'node-1'
	assert r.dirty
	assert r.store.len == 0
	assert r.order.len == 0
	assert r.reporters.len == 0
	assert !r.collect_timer_active
	// JS: collectInterval: 5, defaultBuckets (12), defaultQuantiles (5).
	assert r.opts.collect_interval == 5
	assert r.opts.default_buckets.len == 12
	assert r.opts.default_buckets[0] == 1.0
	assert r.opts.default_buckets[11] == 10000.0
	assert r.opts.default_quantiles == [0.5, 0.9, 0.95, 0.99, 0.999]
	assert r.opts.default_max_age_seconds == 60.0
	assert r.opts.default_age_buckets == 10
	assert r.opts.default_aggregator == 'sum'
	assert r.opts.default_label_name == 'nodeID'
	// JS: logger.info("Metrics: Enabled").
	assert r.infos == ['Metrics: Enabled']
	assert r.warnings.len == 0
}

fn test_registry_custom_options() {
	r := new_metric_registry('node-2', MetricRegistryOptions{
		enabled:                 false
		collect_process_metrics: false
		collect_interval:        15
		reporter:                Dyn('Prometheus')
		default_buckets:         [1.0, 2.0, 3.0, 4.0, 5.0]
		default_quantiles:       [0.1, 0.5, 0.9]
		default_max_age_seconds: 120.0
		default_age_buckets:     20
	})
	assert !r.is_enabled()
	assert r.opts.collect_interval == 15
	assert r.opts.default_buckets.len == 5
	assert r.opts.default_quantiles.len == 3
	assert r.opts.default_max_age_seconds == 120.0
	assert r.opts.default_age_buckets == 20
	// Выключенный реестр не пишет "Metrics: Enabled".
	assert r.infos.len == 0
}

// ─── register: проверки ───

fn test_registry_register_validation() {
	mut r := new_metric_registry('n', registry_test_options())

	r.register_entry(MetricBaseOptions{}) or {
		assert err.msg() == "The metric 'type' property is mandatory."
	}
	r.register_entry(MetricBaseOptions{
		typ: 'counter'
	}) or {
		assert err.msg() == "The metric 'name' property is mandatory."
	}
	r.register_entry(MetricBaseOptions{
		typ:  'counter'
		name: 'test!'
	}) or {
		assert err.msg() == "The metric 'name' is not valid: test!"
	}
	r.register_entry(MetricBaseOptions{
		typ:         'counter'
		name:        'test'
		label_names: ['label!']
	}) or {
		assert err.msg() == "The 'test' metric label name is not valid: label!"
	}
	r.register_entry(MetricBaseOptions{
		typ:  'unknow'
		name: 'test'
	}) or {
		assert err.msg() == "Invalid metric type 'unknow'."
		if err is MoleculerError {
			assert err.error_code == 500
			assert err.typ == metric_registry_type_invalid
		}
	}
	assert r.store.len == 0
	assert r.order.len == 0
}

fn test_registry_register_all_types() {
	mut r := new_metric_registry('n', registry_test_options())
	r.register_counter(MetricBaseOptions{
		name: 'test.counter'
	}) or { panic('counter: ${err}') }
	r.register_gauge(MetricBaseOptions{
		name: 'test.gauge'
	}) or { panic('gauge: ${err}') }
	r.register_histogram(MetricBaseOptions{
		name:        'test.histogram'
		label_names: ['x']
	}) or { panic('histogram: ${err}') }
	r.register_info(MetricBaseOptions{
		name: 'test.info'
	}) or { panic('info: ${err}') }

	assert r.store.len == 4
	assert r.order == ['test.counter', 'test.gauge', 'test.histogram', 'test.info']
	assert r.has_metric('test.counter')
	assert r.has_metric('test.gauge')
	assert r.has_metric('test.histogram')
	assert r.has_metric('test.info')
	assert !r.has_metric('test.missing')

	counter := r.get_metric('test.counter') or { panic('counter missing') }
	assert counter.typ == metric_type_counter
	gauge := r.get_metric('test.gauge') or { panic('gauge missing') }
	assert gauge.typ == metric_type_gauge
	histogram := r.get_metric('test.histogram') or { panic('histogram missing') }
	assert histogram.typ == metric_type_histogram
	info := r.get_metric('test.info') or { panic('info missing') }
	assert info.typ == metric_type_info
}

fn test_registry_register_disabled() {
	mut r := new_metric_registry('n', MetricRegistryOptions{
		enabled:                 false
		collect_process_metrics: false
	})
	mut handle := r.register_counter(MetricBaseOptions{
		name: 'test.counter'
	}) or { panic('register: ${err}') }
	// JS вернул бы null и не положил бы метрику в store.
	assert r.store.len == 0
	assert !r.has_metric('test.counter')
	// Экземпляр рабочий, но никуда не сохранён.
	handle.set_any(Dyn(5.0), map[string]Dyn{}, 0)
	assert r.collect().len == 0
}

// ─── Запись значений ───

fn test_registry_increment_and_set() {
	mut r := new_metric_registry('n', registry_test_options())
	r.register_counter(MetricBaseOptions{
		name: 'test.counter'
	}) or { panic('counter: ${err}') }
	r.register_gauge(MetricBaseOptions{
		name: 'test.gauge'
	}) or { panic('gauge: ${err}') }
	r.register_info(MetricBaseOptions{
		name: 'test.info'
	}) or { panic('info: ${err}') }

	r.increment_at('test.counter', map[string]Dyn{}, 2.0, 0) or { panic('inc: ${err}') }
	r.increment_at('test.counter', map[string]Dyn{}, 3.0, 0) or { panic('inc: ${err}') }
	r.decrement_at('test.gauge', map[string]Dyn{}, 4.0, 0) or { panic('dec: ${err}') }
	r.set('test.info', Dyn('hello'), map[string]Dyn{}, 0) or { panic('set: ${err}') }

	items := r.collect()
	assert items.len == 3
	assert items[0].name == 'test.counter'
	assert items[0].typ == metric_type_counter
	assert items[0].values.len == 1
	assert items[0].values[0].value == 5.0
	assert items[0].values[0].has_value

	assert items[1].name == 'test.gauge'
	assert items[1].values[0].value == -4.0

	assert items[2].name == 'test.info'
	assert items[2].values[0].has_raw
	raw := items[2].values[0].raw
	// `assert raw is string` + `raw == 'hello'` ломает cgen V 0.5.2
	// (`'string' has no member named '__v_sum_type_tag__'`), поэтому сравниваем
	// через `as_string`.
	assert raw is string
	assert as_string(raw) == 'hello'
	assert !r.dirty
}

fn test_registry_increment_invalid_types() {
	mut r := new_metric_registry('n', registry_test_options())
	r.register_counter(MetricBaseOptions{
		name: 'test.counter'
	}) or { panic('counter: ${err}') }
	r.register_histogram(MetricBaseOptions{
		name:        'test.histogram'
		label_names: ['x']
	}) or { panic('histogram: ${err}') }

	r.increment_at('test.histogram', map[string]Dyn{}, 1.0, 0) or {
		assert err.msg() == 'Invalid metric type. Incrementing works only with counter & gauge metric types.'
	}
	r.decrement_at('test.counter', map[string]Dyn{}, 1.0, 0) or {
		assert err.msg() == "Counter can't be decreased."
	}
	r.decrement_at('test.histogram', map[string]Dyn{}, 1.0, 0) or {
		assert err.msg() == 'Invalid metric type. Decrementing works only with gauge metric type.'
	}
	r.set('test.histogram', Dyn(1.0), map[string]Dyn{}, 0) or {
		assert err.msg() == 'Invalid metric type. Value setting works only with counter, gauge & info metric types.'
	}
	r.observe_at('test.counter', 1.0, map[string]Dyn{}, 0) or {
		assert err.msg() == 'Invalid metric type. Observing works only with histogram metric type.'
	}
	r.increment_at('test.missing', map[string]Dyn{}, 1.0, 0) or {
		assert err.msg() == "The metric 'test.missing' is not registered."
	}

	// Middleware-варианты без ошибки: пишут в warnings.
	assert r.warnings.len == 0
	r.increment('test.histogram', map[string]Dyn{}, 1.0)
	assert r.warnings.len == 1
	r.decrement('test.counter', map[string]Dyn{}, 1.0)
	assert r.warnings.len == 2
	r.observe('test.counter', 1.0, map[string]Dyn{})
	assert r.warnings.len == 3
}

fn test_registry_observe_histogram() {
	mut r := new_metric_registry('n', registry_test_options())
	r.register_histogram(MetricBaseOptions{
		name:        'test.histogram'
		label_names: ['x']
	}) or { panic('histogram: ${err}') }

	r.observe_at('test.histogram', 10.0, map[string]Dyn{}, 0) or { panic('obs: ${err}') }
	r.observe_at('test.histogram', 20.0, map[string]Dyn{}, 0) or { panic('obs: ${err}') }
	r.observe_at('test.histogram', 30.0, map[string]Dyn{}, 0) or { panic('obs: ${err}') }

	items := r.collect()
	assert items.len == 1
	assert items[0].typ == metric_type_histogram
	value := items[0].values[0]
	assert value.count == 3
	assert value.sum == 60.0
	assert value.min == 10.0
	assert value.max == 30.0
}

fn test_registry_handle_shares_state() {
	mut r := new_metric_registry('n', registry_test_options())
	mut handle := r.register_counter(MetricBaseOptions{
		name:        'shared.counter'
		label_names: ['k']
	}) or { panic('counter: ${err}') }
	// Хэндл из register* смотрит в ту же запись реестра (в JS — тот же объект).
	handle.set_any(Dyn(7.0), map[string]Dyn{'k': Dyn('v')}, 0)
	items := r.collect()
	assert items.len == 1
	assert items[0].values.len == 1
	assert items[0].values[0].value == 7.0
	// Сравнение `Dyn == Dyn` в V сравнивает интерфейсы по указателю, поэтому
	// разворачиваем значение через `as_string`.
	assert as_string(items[0].values[0].labels['k'] or { Dyn('') }) == 'v'
}

// ─── Снимки и фильтры ───

fn test_registry_collect_snapshot_fields() {
	mut r := new_metric_registry('n', registry_test_options())
	r.register_counter(MetricBaseOptions{
		name:        'test.requests'
		description: 'Number of requests'
		unit:        unit_request
		label_names: ['action']
	}) or { panic('counter: ${err}') }
	r.increment_at('test.requests', map[string]Dyn{'action': Dyn('find')}, 1.0, 12345) or {
		panic('inc: ${err}')
	}

	items := r.collect()
	assert items.len == 1
	item := items[0]
	assert item.name == 'test.requests'
	assert item.typ == metric_type_counter
	assert item.description == 'Number of requests'
	assert item.unit == unit_request
	assert item.label_names == ['action']
	assert item.values.len == 1
	assert item.values[0].value == 1.0
	assert item.values[0].timestamp == 12345
	assert as_string(item.values[0].labels['action'] or { Dyn('') }) == 'find'
}

fn test_registry_list_filters() {
	mut r := new_metric_registry('n', registry_test_options())
	r.register_counter(MetricBaseOptions{
		name: 'test.counter'
	}) or { panic('counter: ${err}') }
	r.register_gauge(MetricBaseOptions{
		name: 'test.gauge'
	}) or { panic('gauge: ${err}') }
	r.register_histogram(MetricBaseOptions{
		name: 'other.histogram'
	}) or { panic('histogram: ${err}') }

	assert r.list(none).len == 3
	// JS: types: "counter" (строка) — здесь срез.
	assert r.list(MetricListOptions{
		types: ['counter']
	}).len == 1
	assert r.list(MetricListOptions{
		types: ['gauge', 'histogram']
	}).len == 2
	// JS: includes/excludes — маски `utils.match`.
	assert r.list(MetricListOptions{
		includes: ['test.*']
	}).len == 2
	assert r.list(MetricListOptions{
		excludes: ['test.*']
	}).len == 1
	assert r.list(MetricListOptions{
		includes: ['test.*']
		excludes: ['*.counter']
	}).len == 1
	assert r.list(MetricListOptions{
		types: ['info']
	}).len == 0
}

// ─── reset ───

fn test_registry_reset() {
	mut r := new_metric_registry('n', registry_test_options())
	r.register_counter(MetricBaseOptions{
		name:        'test.counter'
		label_names: ['action']
	}) or { panic('counter: ${err}') }
	r.register_histogram(MetricBaseOptions{
		name:        'test.histogram'
		label_names: ['x']
	}) or { panic('histogram: ${err}') }

	r.increment_at('test.counter', map[string]Dyn{'action': Dyn('a')}, 3.0, 0) or {
		panic('inc: ${err}')
	}
	r.reset_at('test.counter', map[string]Dyn{'action': Dyn('a')}, 0) or { panic('reset: ${err}') }
	counter := r.get_metric('test.counter') or { panic('counter missing') }
	// JS: `reset` обнуляет значение, но НЕ удаляет набор меток из `values`
	// (в отличие от `clear`), поэтому серия остаётся со значением 0.
	assert counter.counter.snapshot().len == 1
	assert counter.counter.snapshot()[0].value == 0.0

	r.observe_at('test.histogram', 1.0, map[string]Dyn{'x': Dyn(1)}, 0) or { panic('obs: ${err}') }
	r.observe_at('test.histogram', 2.0, map[string]Dyn{'x': Dyn(2)}, 0) or { panic('obs: ${err}') }
	histogram := r.get_metric('test.histogram') or { panic('histogram missing') }
	assert histogram.histogram.snapshot().len == 2
	r.reset_all_at('test.histogram', 0) or { panic('reset_all: ${err}') }
	// `reset_all` обнуляет счётчики, но наборы меток остаются (JS-семантика).
	assert histogram.histogram.snapshot().len == 2
	assert histogram.histogram.snapshot()[0].count == 0
}

// ─── Таймер ───

fn test_registry_timer() {
	mut r := new_metric_registry('n', registry_test_options())
	r.register_gauge(MetricBaseOptions{
		name: 'test.gauge'
	}) or { panic('gauge: ${err}') }
	r.register_histogram(MetricBaseOptions{
		name:        'test.histogram'
		label_names: ['x']
	}) or { panic('histogram: ${err}') }
	r.register_counter(MetricBaseOptions{
		name: 'test.counter'
	}) or { panic('counter: ${err}') }

	mut gauge_timer := r.timer('test.gauge', map[string]Dyn{'a': Dyn(5)}, 0) or {
		panic('timer gauge: ${err}')
	}
	duration := gauge_timer.stop()
	assert duration >= 0.0
	gauge := r.get_metric('test.gauge') or { panic('gauge missing') }
	assert gauge.gauge.snapshot().len == 1
	assert gauge.gauge.snapshot()[0].value >= 0.0

	mut histogram_timer := r.timer('test.histogram', map[string]Dyn{}, 0) or {
		panic('timer histogram: ${err}')
	}
	histogram_timer.stop()
	histogram := r.get_metric('test.histogram') or { panic('histogram missing') }
	assert histogram.histogram.snapshot()[0].count == 1

	// JS: "Invalid metric type. Timing works only with histogram or gauge metric types".
	r.timer('test.counter', map[string]Dyn{}, 0) or {
		assert err.msg() == 'Invalid metric type. Timing works only with histogram or gauge metric types'
	}
	r.timer('test.missing', map[string]Dyn{}, 0) or {
		assert err.msg() == "The metric 'test.missing' is not registered."
	}
}

// ─── Репортёры и жизненный цикл ───

fn test_registry_init_with_reporter() {
	mut r := new_metric_registry('node-3', MetricRegistryOptions{
		collect_process_metrics: false
		reporter:                Dyn('Event')
	})
	r.init() or { panic('init: ${err}') }
	assert r.reporters.len == 1
	assert r.infos == ['Metrics: Enabled', 'Metric reporter(s): Event']
	assert !r.collect_timer_active

	// Остановка: репортёры отвязаны.
	r.stop()
	assert r.reporters.len == 0
	assert !r.collect_timer_active
}

fn test_registry_init_multiple_reporters() {
	mut r := new_metric_registry('node-4', MetricRegistryOptions{
		collect_process_metrics: false
	})
	mut list := []Dyn{}
	list << Dyn('Event')
	list << Dyn(false) // JS: `_.compact` выбрасывает false
	mut console_opts := map[string]Dyn{}
	console_opts['type'] = Dyn('Console')
	list << Dyn(console_opts)
	r.opts.reporter = Dyn(list)

	r.init() or { panic('init: ${err}') }
	assert r.reporters.len == 2
	assert r.infos[1] == 'Metric reporter(s): Event, Console'
}

fn test_registry_init_disabled_does_nothing() {
	mut r := new_metric_registry('n', MetricRegistryOptions{
		enabled:                 false
		collect_process_metrics: true
		reporter:                Dyn('Event')
	})
	r.init() or { panic('init: ${err}') }
	assert r.reporters.len == 0
	assert !r.collect_timer_active
	assert r.store.len == 0
}

// ─── poll вместо setInterval ───

fn test_registry_poll_interval() {
	mut r := new_metric_registry('n', MetricRegistryOptions{
		collect_process_metrics: true
		collect_interval:        5
	})
	// Первый тик — сбор выполняется, дальше ждём collectInterval.
	assert r.poll(1000)
	assert r.last_poll_ms == 1000
	assert !r.poll(2000)
	assert !r.poll(5999)
	assert r.poll(6000)
	assert !r.poll(6000)
}

fn test_registry_poll_disabled() {
	mut r := new_metric_registry('n', MetricRegistryOptions{
		collect_process_metrics: false
	})
	assert !r.poll(1000)
	assert r.last_poll_ms == 0

	mut disabled := new_metric_registry('n', MetricRegistryOptions{
		enabled:                 false
		collect_process_metrics: true
	})
	assert !disabled.poll(1000)
}

// ─── Совместимость с commons/middleware ───

fn test_registry_metric_registry_api() {
	mut r := new_metric_registry('node-5', registry_test_options())
	mut api := MetricRegistryAPI(&r)
	register_common_metrics(mut api) or { panic('register_common_metrics: ${err}') }

	assert r.has_metric(process_pid)
	assert r.has_metric(process_arguments)
	assert r.has_metric(process_memory_rss)
	// Стандартные метрики обновляются (commons.updateCommonMetrics).
	update_common_metrics(mut api) or { panic('update_common_metrics: ${err}') }
	pid := r.get_metric(process_pid) or { panic('pid metric missing') }
	assert pid.typ == metric_type_info
	assert pid.info.snapshot().len == 1
}

fn test_registry_metrics_middleware_api() {
	mut r := new_metric_registry('node-6', registry_test_options())
	mut api := MetricsMiddlewareAPI(&r)
	api.register(MetricBaseOptions{
		typ:  'counter'
		name: 'mw.requests'
	}) or { panic('register: ${err}') }
	api.increment('mw.requests', map[string]Dyn{'action': Dyn('a')}, 2.0)
	api.decrement('mw.requests', map[string]Dyn{'action': Dyn('a')}, 1.0)
	api.register(MetricBaseOptions{
		typ:  'histogram'
		name: 'mw.latency'
	}) or { panic('register: ${err}') }
	api.observe('mw.latency', 12.5, map[string]Dyn{})

	items := r.collect()
	assert items.len == 2
	assert items[0].values[0].value == 2.0
	assert items[1].values[0].count == 1

	// Middleware, собранный поверх реестра, видит тот же реестр.
	mw := new_metrics_middleware(&r, none)
	assert mw != unsafe { nil }
}

// ─── Вспомогательные функции ───

fn test_registry_name_validation() {
	assert metric_registry_name_valid('a')
	assert metric_registry_name_valid('_a')
	assert metric_registry_name_valid('moleculer.request.total')
	assert metric_registry_name_valid('process.cpu.utilization:rate')
	assert metric_registry_name_valid('a-b_c:d.e')
	assert !metric_registry_name_valid('')
	assert !metric_registry_name_valid('1a')
	assert !metric_registry_name_valid('a b')
	assert !metric_registry_name_valid('a/b')
	assert !metric_registry_name_valid('a!')

	assert metric_registry_label_name_valid('action')
	assert metric_registry_label_name_valid('a.b-c_d')
	assert !metric_registry_label_name_valid('1a')
	assert !metric_registry_label_name_valid('a:b')
	assert !metric_registry_label_name_valid('a!')
}

fn test_registry_pluralize_unit() {
	r := new_metric_registry('n', registry_test_options())
	assert r.pluralize_unit(unit_byte) == 'bytes'
	assert r.pluralize_unit(unit_request) == 'requests'
	assert r.pluralize_unit(unit_ghz) == unit_ghz
	assert r.pluralize_unit('') == ''
}
