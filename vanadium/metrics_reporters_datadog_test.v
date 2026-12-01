module vanadium

// Тесты для vanadium/metrics_reporters_datadog.v
// (порт src/metrics/reporters/datadog.js).

fn dd_counter(name string, values []MetricReportValue) MetricReportItem {
	return MetricReportItem{
		name:   name
		typ:    metric_type_counter
		values: values
	}
}

fn dd_value(value f64, labels map[string]Dyn) MetricReportValue {
	return MetricReportValue{
		value:     value
		has_value: true
		labels:    labels
	}
}

fn test_datadog_requires_api_key() {
	if _ := new_datadog_reporter(DatadogReporterOptions{}) {
		// Ключ есть в окружении — проверяем, что конструктор прошёл.
		assert true
	} else {
		assert err.msg().contains('Datadog API key is missing')
		assert err.code() == 500
	}
	// Явный ключ всегда работает.
	r := new_datadog_reporter(DatadogReporterOptions{
		api_key: 'abc123'
	}) or { panic('unexpected error') }
	assert r.opts.api_key == 'abc123'
}

fn test_datadog_defaults_and_url() {
	r := new_datadog_reporter(DatadogReporterOptions{
		api_key: 'k'
	}) or { panic('unexpected error') }
	assert r.opts.base_url == 'https://api.datadoghq.com/api/'
	assert r.opts.api_version == 'v1'
	assert r.opts.path == '/series'
	assert r.opts.interval == 10
	assert r.opts.host != ''
	assert r.api_url() == 'https://api.datadoghq.com/api/v1/series?api_key=k'
	assert !r.started

	r2 := new_datadog_reporter(DatadogReporterOptions{
		api_key: 'k'
		host:    'my-host'
		base_url: 'http://localhost:8080/'
		api_version: 'v2'
		path: '/api/series'
	}) or { panic('unexpected error') }
	assert r2.api_url() == 'http://localhost:8080/v2/api/series?api_key=k'
	assert r2.opts.host == 'my-host'
}

fn test_datadog_counter_series_json() {
	mut default_labels := map[string]Dyn{}
	default_labels['namespace'] = Dyn('dev')
	r := new_datadog_reporter(DatadogReporterOptions{
		api_key:        'k'
		host:           'node-1'
		default_labels: default_labels
	}) or { panic('unexpected error') }
	mut labels := map[string]Dyn{}
	labels['app'] = Dyn('web')
	mut values := []MetricReportValue{}
	values << dd_value(3, labels)
	mut items := []MetricReportItem{}
	items << dd_counter('req.total', values)

	series := r.generate_series_at(items, 1700000000123)
	assert series.len == 1
	assert series[0].metric == 'req.total'
	assert series[0].typ == 'gauge'
	assert series[0].host == 'node-1'
	assert series[0].tags == ['namespace:dev', 'app:web']
	assert series[0].timestamp == 1700000000
	assert series[0].value == 3

	body := r.payload_json(series)
	assert body.contains('"series"')
	assert body.contains('"metric":"req.total"')
	assert body.contains('"type":"gauge"')
	assert body.contains('"points":[[1700000000,3]]')
	assert body.contains('"tags":["namespace:dev","app:web"]')
	assert body.contains('"host":"node-1"')
}

fn test_datadog_histogram_series() {
	r := new_datadog_reporter(DatadogReporterOptions{
		api_key: 'k'
		host:    'h'
	}) or { panic('unexpected error') }
	mut buckets := map[string]i64{}
	buckets['0.1'] = 1
	buckets['1'] = 2
	mut quantiles := map[string]f64{}
	quantiles['50'] = 0.12
	mut values := []MetricReportValue{}
	values << MetricReportValue{
		count:         2
		sum:           0.27
		buckets:       buckets
		has_buckets:   true
		quantiles:     quantiles
		has_quantiles: true
		min:           0.05
		has_min:       true
		mean:          0.135
		has_mean:      true
		variance:      0.0025
		has_variance:  true
		std_dev:       0.05
		has_std_dev:   true
		max:           0.22
		has_max:       true
	}
	mut items := []MetricReportItem{}
	items << MetricReportItem{
		name:   'req.duration'
		typ:    metric_type_histogram
		values: values
	}
	series := r.generate_series_at(items, 1700000000000)
	mut names := []string{}
	for s in series {
		names << s.metric
	}
	assert names == [
		'req.duration.bucket_0.1',
		'req.duration.bucket_1',
		'req.duration.bucket_inf',
		'req.duration.q50',
		'req.duration.sum',
		'req.duration.count',
		'req.duration.min',
		'req.duration.mean',
		'req.duration.variance',
		'req.duration.stddev',
		'req.duration.max',
	]
	// Все серии гистограммы имеют тип rate.
	for s in series {
		assert s.typ == 'rate'
	}
}

fn test_datadog_skips_datetime_and_flush() {
	mut r := new_datadog_reporter(DatadogReporterOptions{
		api_key: 'k'
		host:    'h'
	}) or { panic('unexpected error') }
	mut values := []MetricReportValue{}
	values << dd_value(1, map[string]Dyn{})
	mut items := []MetricReportItem{}
	items << dd_counter('os.datetime.unix', values)
	items << dd_counter('req.total', values)
	assert r.generate_series_at(items, 1700000000000).len == 1

	// flush: тело уходит в журнал, url запоминается.
	body := r.flush(items) or { panic('expected body') }
	assert body.contains('req.total')
	assert r.uploads.len == 1
	assert r.last_url.contains('api_key=k')
	assert r.drain_logs() == ['Metrics are uploaded to DataDog. Status: dry-run']

	// Пустой список — отправлять нечего.
	assert r.flush([]MetricReportItem{}) == none
	assert r.uploads.len == 1

	// excludes учитываются.
	mut r2 := new_datadog_reporter(DatadogReporterOptions{
		api_key: 'k'
		host:    'h'
		MetricReporterOpts: MetricReporterOpts{
			excludes: ['req.*']
		}
	}) or { panic('unexpected error') }
	assert r2.generate_series_at(items, 1700000000000).len == 0
}

fn test_datadog_posix_timestamp_and_tags() {
	assert posix_timestamp(1700000000123) == 1700000000
	assert posix_timestamp(1700000000999) == 1700000000
	assert posix_timestamp(0) == 0

	r := new_datadog_reporter(DatadogReporterOptions{
		api_key: 'k'
		host:    'h'
	}) or { panic('unexpected error') }
	assert r.labels_to_tags(map[string]Dyn{}) == []string{}
	mut labels := map[string]Dyn{}
	labels['path'] = Dyn('c:\\x')
	assert r.labels_to_tags(labels) == ['path:c:\\\\x']
	assert r.escape_label_value(Dyn('a"b')) == 'a\\"b'
	assert r.escape_label_value(Dyn(i64(2))) == '2'
}
