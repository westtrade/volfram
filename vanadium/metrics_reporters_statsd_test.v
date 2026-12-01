module vanadium

// Тесты для vanadium/metrics_reporters_statsd.v (порт src/metrics/reporters/statsd.js).

fn statsd_item(name string, typ string, values []MetricReportValue, label_names []string) MetricReportItem {
	return MetricReportItem{
		name:        name
		typ:         typ
		label_names: label_names
		values:      values
	}
}

fn statsd_line(r &StatsdReporter, item MetricReportItem, value MetricReportValue, last f64, has_last bool) string {
	return r.generate_line(item, &value, last, has_last) or { '<none>' }
}

fn statsd_value(value f64, labels map[string]Dyn) MetricReportValue {
	return MetricReportValue{
		value:     value
		has_value: true
		labels:    labels
	}
}

fn test_statsd_defaults() {
	r := new_statsd_reporter(none)
	assert r.opts.host == 'localhost'
	assert r.opts.port == 8125
	assert r.opts.max_payload_size == 1300
	assert r.opts.types.len == 0
	assert !r.started
	assert r.packets.len == 0
}

fn test_statsd_counter_gauge_info_lines() {
	r := new_statsd_reporter(none)
	mut labels := map[string]Dyn{}
	labels['app'] = Dyn('my app')
	mut values := []MetricReportValue{}
	values << statsd_value(3, labels)
	counter := statsd_item('req.total', metric_type_counter, values, ['app'])
	assert statsd_line(r, counter, values[0], 0, false) == 'req.total:3|c|#app:my app'

	mut gvalues := []MetricReportValue{}
	gvalues << statsd_value(1.5, map[string]Dyn{})
	gauge := statsd_item('mem.used', metric_type_gauge, gvalues, [])
	assert statsd_line(r, gauge, gvalues[0], 0, false) == 'mem.used:1.5|g'

	mut ivalues := []MetricReportValue{}
	ivalues << MetricReportValue{
		raw:     Dyn('1.0.0')
		has_raw: true
	}
	info := statsd_item('app.version', metric_type_info, ivalues, [])
	assert statsd_line(r, info, ivalues[0], 0, false) == 'app.version:"1.0.0"|s'

	// Числовое значение info не оборачивается в кавычки.
	mut nvalues := []MetricReportValue{}
	nvalues << MetricReportValue{
		raw:     Dyn(i64(7))
		has_raw: true
	}
	assert statsd_line(r, info, nvalues[0], 0, false) == 'app.version:7|s'
}

fn test_statsd_histogram_line_needs_last_value() {
	r := new_statsd_reporter(none)
	mut values := []MetricReportValue{}
	values << MetricReportValue{
		count: 2
	}
	hist := statsd_item('req.duration', metric_type_histogram, values, [])
	// Без lastValue строки нет (JS: undefined).
	assert statsd_line(r, hist, values[0], 0, false) == '<none>'
	assert statsd_line(r, hist, values[0], 0.12, true) == 'req.duration:0.12|ms'
	// В серии гистограммы не участвуют.
	assert r.generate_series([hist]).len == 0
}

fn test_statsd_series_and_filters() {
	mut r := new_statsd_reporter(StatsdReporterOptions{
		MetricReporterOpts: MetricReporterOpts{
			metric_name_prefix: 'x.'
			includes:           ['req.*']
		}
	})
	mut values := []MetricReportValue{}
	values << statsd_value(1, map[string]Dyn{})
	values << statsd_value(2, map[string]Dyn{})
	mut items := []MetricReportItem{}
	items << statsd_item('req.total', metric_type_counter, values, [])
	items << statsd_item('db.query', metric_type_counter, values, [])
	series := r.generate_series(items)
	assert series == ['x.req.total:1|c', 'x.req.total:2|c']

	packets := r.flush(items)
	assert packets.len == 1
	assert packets[0] == 'x.req.total:1|c\nx.req.total:2|c'
	assert r.sent_lines.len == 2
	assert r.drain_logs() == ['Metrics are uploaded to StatsD. Sent bytes: ${packets[0].len}']
}

fn test_statsd_chunks() {
	mut r := new_statsd_reporter(StatsdReporterOptions{
		max_payload_size: 10
	})
	mut items := []MetricReportItem{}
	for name in ['aaa', 'bbb', 'ccc'] {
		mut values := []MetricReportValue{}
		values << statsd_value(1, map[string]Dyn{})
		items << statsd_item(name, metric_type_counter, values, [])
	}
	packets := r.send_chunks(['aaa:1|c', 'bbb:1|c', 'ccc:1|c'])
	// Предел проверяется перед добавлением строки (как в JS): 7 + 7 = 14 > 10,
	// поэтому в первой пачке две строки.
	assert packets == ['aaa:1|c\nbbb:1|c', 'ccc:1|c']

	// Без предела — всё одним пакетом.
	mut r2 := new_statsd_reporter(StatsdReporterOptions{
		max_payload_size: 0
	})
	assert r2.send_chunks(['a:1|c', 'b:1|c']) == ['a:1|c\nb:1|c']
	assert r.flush(items).len == 2
}

fn test_statsd_metric_changed() {
	mut r := new_statsd_reporter(none)
	mut c := new_metric_counter(MetricBaseOptions{
		name: 'req.total'
		typ:  metric_type_counter
	})
	labels := map[string]Dyn{}
	c.increment(labels, 4, 0)
	r.metric_changed(&c.MetricBase, Dyn(f64(4)), labels, 1700000000000)
	assert r.packets.len == 1
	assert r.packets[0] == 'req.total:4|c'

	// Исключённые метрики не отправляются.
	mut r2 := new_statsd_reporter(StatsdReporterOptions{
		MetricReporterOpts: MetricReporterOpts{
			excludes: ['req.*']
		}
	})
	r2.metric_changed(&c.MetricBase, Dyn(f64(4)), labels, 1700000000000)
	assert r2.packets.len == 0
}

fn test_statsd_labels_escaping() {
	r := new_statsd_reporter(none)
	mut labels := map[string]Dyn{}
	labels['path'] = Dyn('c:\\temp')
	labels['q'] = Dyn('say "hi"')
	assert r.escape_label_value(Dyn('a"b')) == 'a\\"b'
	assert r.escape_label_value(Dyn(i64(5))) == '5'
	assert r.labels_to_tags(labels) == 'path:c:\\\\temp,q:say \\"hi\\"'
	assert r.labels_to_tags(map[string]Dyn{}) == ''
}
