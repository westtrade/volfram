module vanadium

// Тесты порта `src/metrics/reporters/console.js` (vanadium/metrics_reporters_console.v).

fn console_test_item(name string, typ string, values []MetricReportValue) MetricReportItem {
	return MetricReportItem{
		name:   name
		typ:    typ
		values: values
	}
}

fn console_test_value(value f64) MetricReportValue {
	return MetricReportValue{
		value:     value
		has_value: true
		labels:    map[string]Dyn{}
		timestamp: 1700000000000
	}
}

fn test_console_labels_to_str_plain() {
	// JS: labelsToStr → `{key: value}`, kleur.gray/magenta при colors=true.
	mut r := new_console_reporter(ConsoleReporterOptions{
		colors: false
	})
	assert r.labels_to_str(map[string]Dyn{}) == '{}'

	mut labels := map[string]Dyn{}
	labels['service'] = Dyn('users')
	labels['nodeID'] = Dyn('node-1')
	// Ключи сортируются (карты V неупорядочены).
	assert r.labels_to_str(labels) == '{nodeID: node-1, service: users}'
}

fn test_console_labels_to_str_colored() {
	// JS: kleur.gray('{') + gray(key) + ': ' + magenta(value).
	mut r := new_console_reporter(ConsoleReporterOptions{
		colors: true
	})
	mut labels := map[string]Dyn{}
	labels['service'] = Dyn('users')
	out := r.labels_to_str(labels)
	assert out.starts_with('\x1b[90m{')
	assert out.contains('\x1b[35musers')
	assert out.ends_with('\x1b[90m}\x1b[0m')
}

fn test_console_print_metrics_basic() {
	// JS: print() → заголовок, имя (type), значения, подвал.
	mut r := new_console_reporter(ConsoleReporterOptions{
		colors:       false
		only_changes: false
	})
	items := [
		console_test_item('req.total', metric_type_counter, [console_test_value(3.0)]),
	]
	lines := r.print_metrics(items)
	assert lines.len == 5
	assert lines[0] == '------------------- [ METRICS START (1) ] -------------------'
	assert lines[1] == 'req.total (counter)'
	assert lines[2] == '  {}: 3 '
	assert lines[3] == ''
	assert lines[4] == '-------------------- [ METRICS END (1) ] --------------------'
	// Строки складываются в буфер (замена this.logger.info).
	assert r.lines.len == 5
	assert r.drain_lines().len == 5
	assert r.lines.len == 0
}

fn test_console_print_metrics_empty_list_prints_nothing() {
	// JS: if (list.length === 0) return;
	mut r := new_console_reporter(ConsoleReporterOptions{
		colors:       false
		only_changes: false
	})
	assert r.print_metrics([]MetricReportItem{}).len == 0
}

fn test_console_only_changes_filters_and_clears() {
	// JS: onlyChanges=true → печатаются только метрики из lastChanges,
	// после печати набор очищается.
	mut r := new_console_reporter(ConsoleReporterOptions{
		colors:       false
		only_changes: true
	})
	items := [
		console_test_item('a.total', metric_type_counter, [console_test_value(1.0)]),
		console_test_item('b.total', metric_type_counter, [console_test_value(2.0)]),
	]
	// Ничего не изменилось — пусто.
	assert r.print_metrics(items).len == 0

	mut metric := new_metric_counter(MetricBaseOptions{
		name: 'b.total'
		typ:  metric_type_counter
	})
	r.metric_changed(&metric.MetricBase, Dyn(1.0), map[string]Dyn{}, 0)
	assert r.has_changes()
	assert r.changed_names() == ['b.total']

	lines := r.print_metrics(items)
	assert lines[0] == '------------------- [ METRICS START (1) ] -------------------'
	assert lines[1] == 'b.total (counter)'
	assert !r.has_changes()
}

fn test_console_includes_filter() {
	// JS: registry.list({includes, excludes}) + matchMetricName.
	mut r := new_console_reporter(ConsoleReporterOptions{
		MetricReporterOpts: MetricReporterOpts{
			includes: Dyn('req.*')
		}
		colors:       false
		only_changes: false
	})
	items := [
		console_test_item('req.total', metric_type_counter, [console_test_value(1.0)]),
		console_test_item('db.total', metric_type_counter, [console_test_value(2.0)]),
	]
	lines := r.print_metrics(items)
	assert lines[1] == 'req.total (counter)'
	assert !lines.join('\n').contains('db.total')
}

fn test_console_metric_name_formatting() {
	// JS: formatMetricName() из BaseReporter применяется при печати.
	mut r := new_console_reporter(ConsoleReporterOptions{
		MetricReporterOpts: MetricReporterOpts{
			metric_name_prefix: 'mol.'
		}
		colors:       false
		only_changes: false
	})
	lines := r.print_metrics([
		console_test_item('req.total', metric_type_counter, [console_test_value(1.0)]),
	])
	assert lines[1] == 'mol.req.total (counter)'
}

fn test_console_info_empty_string_and_rate() {
	// JS: item.value === "" → <empty string>; item.rate != null → ' | Rate: 1.23'.
	mut r := new_console_reporter(ConsoleReporterOptions{
		colors:       false
		only_changes: false
	})
	empty := MetricReportItem{
		name:   'build.info'
		typ:    metric_type_info
		values: [
			MetricReportValue{
				labels:    map[string]Dyn{}
				raw:       Dyn('')
				has_raw:   true
				timestamp: 1
			},
		]
	}
	lines := r.print_metrics([empty])
	assert lines[2] == '  {}: <empty string> '

	with_rate := MetricReportValue{
		value:    5.0
		has_value: true
		labels:   map[string]Dyn{}
		rate:     1.234
		has_rate: true
	}
	lines2 := r.print_metrics([
		console_test_item('g', metric_type_gauge, [with_rate]),
	])
	assert lines2[2] == '  {}: 5 | Rate: 1.23 '
}

fn test_console_histogram_line() {
	// JS: Count | бакеты | Min/Mean/Var/StdDev/Max | квантили | Rate.
	mut r := new_console_reporter(ConsoleReporterOptions{
		colors:       false
		only_changes: false
	})
	mut buckets := map[string]i64{}
	buckets['0.1'] = 1
	buckets['0.05'] = 0
	mut quantiles := map[string]f64{}
	quantiles['0.5'] = 0.05
	quantiles['0.99'] = 0.09
	value := MetricReportValue{
		labels:         map[string]Dyn{}
		timestamp:      1
		count:          2
		sum:            0.15
		last_value:     0.1
		has_last_value: true
		buckets:        buckets
		has_buckets:    true
		quantiles:      quantiles
		has_quantiles:  true
		min:            0.05
		has_min:        true
		mean:           0.075
		has_mean:       true
		variance:       0.000625
		has_variance:   true
		std_dev:        0.025
		has_std_dev:    true
		max:            0.1
		has_max:        true
	}
	lines := r.print_metrics([
		console_test_item('latency', metric_type_histogram, [value]),
	])
	assert lines[2] == '  {}: Count: 2 | 0.05: 0 | 0.1: 1 | Min: 0.05 | Mean: 0.08 | Var: 0.00 | StdDev: 0.03 | Max: 0.10 | 0.5: 0.05 | 0.99: 0.09 '
}

fn test_console_no_values() {
	// JS: metric.values.size === 0 → '  <no values>'.
	mut r := new_console_reporter(ConsoleReporterOptions{
		colors:       false
		only_changes: false
	})
	lines := r.print_metrics([
		console_test_item('empty.total', metric_type_counter, []MetricReportValue{}),
	])
	assert lines[2] == '  <no values>'
}

fn test_console_unit_pluralized() {
	// JS: registry.pluralizeUnit(unit) — 'byte' → 'bytes', 'GHz' не меняется.
	assert metric_pluralize_unit('byte') == 'bytes'
	assert metric_pluralize_unit('second') == 'seconds'
	assert metric_pluralize_unit('GHz') == 'GHz'
	assert metric_pluralize_unit('') == ''

	mut r := new_console_reporter(ConsoleReporterOptions{
		colors:       false
		only_changes: false
	})
	lines := r.print_metrics([
		MetricReportItem{
			name:   'mem.used'
			typ:    metric_type_gauge
			unit:   'byte'
			values: [console_test_value(1024.0)]
		},
	])
	assert lines[2] == '  {}: 1024 bytes'
}

fn test_console_converters_from_metric_types() {
	// Конвертеры заменяют registry.list(): снимок метрики → MetricReportItem.
	mut counter := new_metric_counter(MetricBaseOptions{
		name: 'req.total'
		typ:  metric_type_counter
	})
	counter.increment(map[string]Dyn{}, 1.0, 0)
	counter.increment(map[string]Dyn{}, 2.0, 0)
	counter_item := metric_report_item_from_counter(mut counter)
	assert counter_item.name == 'req.total'
	assert counter_item.typ == 'counter'
	assert counter_item.values.len == 1
	assert counter_item.values[0].value == 3.0

	mut gauge := new_metric_gauge(MetricGaugeOptions{
		MetricBaseOptions: MetricBaseOptions{
			name: 'cpu'
			typ:  metric_type_gauge
		}
	})
	gauge.set(42.5, map[string]Dyn{}, 0)
	gauge_item := metric_report_item_from_gauge(mut gauge)
	assert gauge_item.values[0].value == 42.5

	mut info := new_metric_info(MetricBaseOptions{
		name: 'build'
		typ:  metric_type_info
	})
	info.set(Dyn('v1.2.3'), map[string]Dyn{}, 0)
	info_item := metric_report_item_from_info(mut info)
	assert info_item.typ == 'info'
	assert info_item.values.len == 1
	raw := info_item.values[0].raw
	assert raw is string
	assert raw == 'v1.2.3'

	mut histogram := new_metric_histogram(MetricHistogramOptions{
		MetricBaseOptions: MetricBaseOptions{
			name: 'latency'
			typ:  metric_type_histogram
		}
		buckets:   [0.05, 0.1]
		quantiles: [0.5, 0.99]
	})
	histogram.observe(0.07, map[string]Dyn{}, 0)
	histogram.observe(0.09, map[string]Dyn{}, 0)
	hist_item := metric_report_item_from_histogram(&histogram)
	assert hist_item.typ == 'histogram'
	assert hist_item.values.len == 1
	assert hist_item.values[0].count == 2
	assert hist_item.values[0].has_buckets
	assert hist_item.values[0].buckets['0.05'] == 0
	assert hist_item.values[0].buckets['0.1'] == 2
}

fn test_console_init_and_stop() {
	// JS: init() заводит таймер при interval > 0 (в V — только флаг).
	mut r := new_console_reporter(ConsoleReporterOptions{
		interval: 5
	})
	assert !r.started
	r.init(Dyn(0))
	assert r.started
	r.stop()
	assert !r.started

	mut r0 := new_console_reporter(ConsoleReporterOptions{
		interval: 0
	})
	r0.init(Dyn(0))
	assert !r0.started
}
