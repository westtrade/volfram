module vanadium

// Тесты для vanadium/metrics_reporters_prometheus.v
// (порт src/metrics/reporters/prometheus.js).

fn prom_value(value f64, labels map[string]Dyn) MetricReportValue {
	return MetricReportValue{
		value:     value
		has_value: true
		labels:    labels
	}
}

fn prom_counter(name string, values []MetricReportValue) MetricReportItem {
	return MetricReportItem{
		name:   name
		typ:    metric_type_counter
		values: values
	}
}

fn test_prometheus_defaults() {
	r := new_prometheus_reporter(none)
	assert r.opts.port == 3030
	assert r.opts.path == '/metrics'
	// host по умолчанию '0.0.0.0' (JS: host null + port != 0).
	assert r.opts.host == '0.0.0.0'
	assert r.opts.default_labels.len == 0
	assert !r.started

	// port 0 → host не используется (автовыбор порта).
	r0 := new_prometheus_reporter(PrometheusReporterOptions{
		port: 0
	})
	assert r0.opts.host == ''

	// Явный host сохраняется.
	rh := new_prometheus_reporter(PrometheusReporterOptions{
		host: '127.0.0.1'
		port: 9091
	})
	assert rh.opts.host == '127.0.0.1'
	assert rh.opts.port == 9091
}

fn test_prometheus_counter_response() {
	r := new_prometheus_reporter(none)
	mut values := []MetricReportValue{}
	mut labels := map[string]Dyn{}
	labels['app'] = Dyn('web')
	values << MetricReportValue{
		value:     3
		has_value: true
		rate:      0.5
		has_rate:  true
		labels:    labels
	}
	mut items := []MetricReportItem{}
	items << prom_counter('req.total', values)
	body := r.generate_response(items)
	assert body == '# HELP req_total req.total\n# TYPE req_total counter\nreq_total{app="web"} 3\nreq_total_rate{app="web"} 0.5\n'
	assert body.ends_with('\n')
}

fn test_prometheus_gauge_default_labels_and_escape() {
	mut default_labels := map[string]Dyn{}
	default_labels['namespace'] = Dyn('dev')
	default_labels['nodeID'] = Dyn('node-1')
	r := new_prometheus_reporter(PrometheusReporterOptions{
		default_labels: default_labels
	})
	mut values := []MetricReportValue{}
	mut labels := map[string]Dyn{}
	labels['path'] = Dyn('c:\\tmp')
	values << prom_value(12.5, labels)
	mut items := []MetricReportItem{}
	items << MetricReportItem{
		name:        'mem.used'
		typ:         metric_type_gauge
		description: 'Used memory'
		values:      values
	}
	body := r.generate_response(items)
	assert body == '# HELP mem_used Used memory\n# TYPE mem_used gauge\nmem_used{namespace="dev",nodeID="node-1",path="c:\\\\tmp"} 12.5\n'
	// Нулевая ставка не попадает в ответ (JS: `if (item.rate)`).
	assert !body.contains('_rate')
}

fn test_prometheus_info_response() {
	r := new_prometheus_reporter(none)
	mut values := []MetricReportValue{}
	values << MetricReportValue{
		raw:     Dyn('1.2.3')
		has_raw: true
	}
	mut items := []MetricReportItem{}
	items << MetricReportItem{
		name:   'app.version'
		typ:    metric_type_info
		values: values
	}
	body := r.generate_response(items)
	assert body == '# HELP app_version app.version\n# TYPE app_version gauge\napp_version{value="1.2.3"} 1\n'
}

fn test_prometheus_histogram_response() {
	r := new_prometheus_reporter(none)
	mut buckets := map[string]i64{}
	buckets['0.1'] = 1
	buckets['1'] = 3
	mut quantiles := map[string]f64{}
	quantiles['50'] = 0.12
	quantiles['99'] = 0.4
	mut values := []MetricReportValue{}
	values << MetricReportValue{
		count:         3
		sum:           0.9
		buckets:       buckets
		has_buckets:   true
		quantiles:     quantiles
		has_quantiles: true
		min:           0.05
		has_min:       true
		mean:          0.3
		has_mean:      true
		variance:      0.01
		has_variance:  true
		std_dev:       0.1
		has_std_dev:   true
		max:           0.5
		has_max:       true
	}
	mut items := []MetricReportItem{}
	items << MetricReportItem{
		name:   'req.duration'
		typ:    metric_type_histogram
		unit:   'ms'
		values: values
	}
	body := r.generate_response(items)
	lines := body.split_into_lines()
	assert lines[0] == '# HELP req_duration req.duration (ms)'
	assert lines[1] == '# TYPE req_duration histogram'
	assert lines[2] == 'req_duration_bucket{le="0.1"} 1'
	assert lines[3] == 'req_duration_bucket{le="1"} 3'
	assert lines[4] == 'req_duration_bucket{le="+Inf"} 3'
	assert lines[5] == 'req_duration{quantile="50"} 0.12'
	assert lines[6] == 'req_duration{quantile="99"} 0.4'
	assert lines[7] == 'req_duration_sum 0.9'
	assert lines[8] == 'req_duration_count 3'
	assert lines[9] == 'req_duration_min 0.05'
	assert lines[10] == 'req_duration_mean 0.3'
	assert lines[11] == 'req_duration_variance 0.01'
	assert lines[12] == 'req_duration_stddev 0.1'
	assert lines[13] == 'req_duration_max 0.5'
	assert lines.len == 14
}

fn test_prometheus_skips_datetime_and_filters() {
	r := new_prometheus_reporter(none)
	mut values := []MetricReportValue{}
	values << prom_value(1, map[string]Dyn{})
	mut items := []MetricReportItem{}
	items << prom_counter('os.datetime.unix', values)
	items << prom_counter('db.query', values)
	items << prom_counter('req.total', values)
	body := r.generate_response(items)
	assert body.contains('req_total 1')
	// os.datetime* пропускается всегда (в JS — startsWith).
	assert !body.contains('os_datetime')
	assert body.contains('db_query 1')

	// excludes учитываются.
	rex := new_prometheus_reporter(PrometheusReporterOptions{
		MetricReporterOpts: MetricReporterOpts{
			excludes: ['db.*']
		}
	})
	body_ex := rex.generate_response(items)
	assert !body_ex.contains('db_query')
	assert body_ex.contains('req_total 1')

	// Имя с дефисом нормализуется в подчёркивание.
	mut items2 := []MetricReportItem{}
	items2 << prom_counter('my-metric', values)
	assert r.generate_response(items2).contains('# HELP my_metric my-metric')
}

fn test_prometheus_handler() {
	r := new_prometheus_reporter(none)
	mut values := []MetricReportValue{}
	values << prom_value(2, map[string]Dyn{})
	mut items := []MetricReportItem{}
	items << prom_counter('req.total', values)

	res := r.handle_request(items, '/metrics', '')
	assert res.status == 200
	assert res.headers['Content-Type'] == 'text/plain; version=0.0.4; charset=utf-8'
	assert res.body.contains('req_total 2')

	// gzip не поддерживается: Content-Encoding не выставляется (TODO(port)).
	res_gz := r.handle_request(items, '/metrics', 'gzip, deflate')
	assert res_gz.status == 200
	assert !('Content-Encoding' in res_gz.headers)

	not_found := r.handle_request(items, '/other', '')
	assert not_found.status == 404
	assert not_found.body == ''
}
