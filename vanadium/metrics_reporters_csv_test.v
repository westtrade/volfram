module vanadium

// Тесты для vanadium/metrics_reporters_csv.v (порт src/metrics/reporters/csv.js).

import os

fn csv_test_dir(name string) string {
	d := os.join_path('.tmp', 'agents', 'mr4', 'csvtest', name)
	os.rmdir_all(d) or {}
	return d
}

fn csv_labels(pairs []string) map[string]Dyn {
	mut m := map[string]Dyn{}
	mut i := 0
	for i + 1 < pairs.len {
		m[pairs[i]] = Dyn(pairs[i + 1])
		i += 2
	}
	return m
}

fn csv_counter_item(name string, value f64, labels map[string]Dyn, timestamp i64) MetricReportItem {
	mut label_names := []string{}
	for key in metric_report_sorted_keys(labels) {
		label_names << key
	}
	mut values := []MetricReportValue{}
	values << MetricReportValue{
		value:     value
		has_value: true
		labels:    labels
		timestamp: timestamp
	}
	return MetricReportItem{
		name:        name
		typ:         metric_type_counter
		label_names: label_names
		values:      values
	}
}

// CsvTestNamer — своё имя файла (JS: opts.filenameFormatter).
struct CsvTestNamer {}

fn (n CsvTestNamer) format(metric_name string, metric &MetricReportItem, value &MetricReportValue) string {
	return '/custom/${metric_name}.txt'
}

// CsvTestRow — своё форматирование строки (JS: opts.rowFormatter).
struct CsvTestRow {}

fn (f CsvTestRow) format(headers []string, data []string, metric &MetricReportItem, value &MetricReportValue) CsvRow {
	mut h := headers.clone()
	mut d := data.clone()
	h << 'Extra'
	d << 'x'
	return CsvRow{
		headers: h
		data:    d
	}
}

fn test_csv_defaults() {
	r := new_csv_reporter(none)
	assert r.opts.folder == './reports/metrics'
	assert r.opts.delimiter == ','
	assert r.opts.row_delimiter == '\n'
	assert r.opts.mode == csv_mode_metric
	assert r.opts.interval == 5
	assert r.opts.types.len == 0
	assert !r.started
	assert csv_mode_metric == 'metric'
	assert csv_mode_label == 'label'
	assert !r.has_changes()
}

fn test_csv_labels_to_str() {
	r := new_csv_reporter(none)
	assert r.labels_to_str(map[string]Dyn{}) == ''
	assert r.labels_to_str(csv_labels(['app', 'my app'])) == 'app=my_app'
	assert r.labels_to_str(csv_labels(['zone', 'eu-1', 'app', 'web'])) == 'app=web--zone=eu-1'
	assert r.labels_to_str(csv_labels(['k', 'a|b&c:d'])) == 'k=abcd'
	assert r.labels_to_str(csv_labels(['k', 'v@1.2'])) == 'k=v1.2'
	assert r.labels_to_str(csv_labels(['n', 'x'])) == 'n=x'
	// Числовые метки берутся из Dyn.
	assert r.labels_to_str(csv_labels(['port', '3000'])) == 'port=3000'
}

fn test_csv_filenames() {
	r := new_csv_reporter(CsvReporterOptions{ folder: '/tmp/csv-x' })
	item := MetricReportItem{
		name: 'req.total'
		typ:  metric_type_counter
	}
	value := MetricReportValue{
		labels: csv_labels(['app', 'x'])
	}
	assert r.get_filename(item, value, 'req_total') == '/tmp/csv-x/req_total.csv'

	rl := new_csv_reporter(CsvReporterOptions{
		folder: '/tmp/csv-x'
		mode:   csv_mode_label
	})
	assert rl.get_filename(item, value, 'req_total') == '/tmp/csv-x/req_total/req_total--app=x.csv'
	plain := MetricReportValue{}
	assert rl.get_filename(item, plain, 'req_total') == '/tmp/csv-x/req_total/req_total.csv'

	rn := new_csv_reporter(CsvReporterOptions{
		folder:             '/tmp/csv-x'
		filename_formatter: CsvTestNamer{}
	})
	assert rn.get_filename(item, value, 'req_total') == '/custom/req_total.txt'

	// Неизвестный режим: JS вернул бы undefined.
	rb := new_csv_reporter(CsvReporterOptions{
		folder: '/tmp/csv-x'
		mode:   'bogus'
	})
	assert rb.get_filename(item, value, 'req_total') == ''
}

fn test_csv_flush_writes_and_appends() {
	dir := csv_test_dir('append')
	mut r := new_csv_reporter(CsvReporterOptions{ folder: dir })
	mut c := new_metric_counter(MetricBaseOptions{
		name: 'req.total'
		typ:  metric_type_counter
	})
	labels := csv_labels(['app', 'web'])
	r.metric_changed(&c.MetricBase, Dyn(i64(3)), labels, 1700000000000)
	assert r.has_changes()
	assert r.changed_keys() == ['req.total|app=web']

	mut items := []MetricReportItem{}
	items << csv_counter_item('req.total', 3, labels, 1700000000000)
	files := r.flush(items)
	assert files.len == 1
	assert !r.has_changes()
	assert os.exists(files[0])
	content := os.read_file(files[0]) or { '' }
	assert content == 'Timestamp,Metric,Label app,Value\n1700000000000,req.total,web,3\n'

	// Второе значение: заголовок не дублируется, строка дописывается.
	r.metric_changed(&c.MetricBase, Dyn(i64(5)), labels, 1700000005000)
	items2 := [csv_counter_item('req.total', 5, labels, 1700000005000)]
	files2 := r.flush(items2)
	assert files2.len == 1
	assert files2[0] == files[0]
	content2 := os.read_file(files[0]) or { '' }
	assert content2 == 'Timestamp,Metric,Label app,Value\n1700000000000,req.total,web,3\n1700000005000,req.total,web,5\n'
	assert content2.count('\n') == 3
}

fn test_csv_flush_only_changed() {
	dir := csv_test_dir('changed')
	mut r := new_csv_reporter(CsvReporterOptions{ folder: dir })
	mut items := []MetricReportItem{}
	items << csv_counter_item('req.total', 1, map[string]Dyn{}, 1700000000000)

	// Нет изменений — flush ничего не пишет и не создаёт файл.
	files := r.flush(items)
	assert files.len == 0
	assert !os.exists(os.join_path(dir, 'req.total.csv'))

	// Изменение без меток: ключ `имя|`.
	mut c := new_metric_counter(MetricBaseOptions{
		name: 'req.total'
		typ:  metric_type_counter
	})
	r.metric_changed(&c.MetricBase, Dyn(i64(1)), map[string]Dyn{}, 1700000000000)
	assert r.changed_keys() == ['req.total|']
	files2 := r.flush(items)
	assert files2.len == 1
	content := os.read_file(files2[0]) or { '' }
	assert content == 'Timestamp,Metric,Value\n1700000000000,req.total,1\n'

	// После flush изменения очищены — повторный flush молчит.
	assert r.flush(items).len == 0
}

fn test_csv_histogram_row() {
	dir := csv_test_dir('histogram')
	mut r := new_csv_reporter(CsvReporterOptions{ folder: dir })
	mut labels := map[string]Dyn{}
	labels['app'] = Dyn('api')
	mut h := new_metric_histogram(MetricHistogramOptions{
		MetricBaseOptions: MetricBaseOptions{
			name:        'req.duration'
			typ:         metric_type_histogram
			label_names: ['app']
		}
	})
	r.metric_changed(&h.MetricBase, Dyn(f64(0.12)), labels, 1700000000000)

	mut buckets := map[string]i64{}
	buckets['0.1'] = 1
	buckets['1'] = 2
	mut quantiles := map[string]f64{}
	quantiles['50'] = 0.12
	mut values := []MetricReportValue{}
	values << MetricReportValue{
		labels:        labels
		timestamp:     1700000000000
		count:         2
		sum:           0.27
		last_value:    0.12
		has_last_value: true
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
		name:        'req.duration'
		typ:         metric_type_histogram
		label_names: ['app']
		values:      values
	}
	files := r.flush(items)
	assert files.len == 1
	content := os.read_file(files[0]) or { '' }
	lines := content.split_into_lines()
	assert lines.len == 2
	assert lines[0] == 'Timestamp,Metric,Label app,Count,Sum,Bucket_0.1,Bucket_1,Min,Mean,Var,StdDev,Max,Quantile_50'
	assert lines[1] == '1700000000000,req.duration,api,2,0.27,1,2,0.05,0.135,0.0025,0.05,0.22,0.12'
}

fn test_csv_info_null_skipped() {
	dir := csv_test_dir('info')
	mut r := new_csv_reporter(CsvReporterOptions{ folder: dir })
	mut i := new_metric_info(MetricBaseOptions{
		name: 'app.version'
		typ:  metric_type_info
	})
	r.metric_changed(&i.MetricBase, Dyn('1.0.0'), map[string]Dyn{}, 1700000000000)

	mut values := []MetricReportValue{}
	// null-значение (has_raw = false) пропускается, как `item.value == null` в JS.
	values << MetricReportValue{
		timestamp: 1700000000000
	}
	// Пустая строка пишется пустым полем.
	values << MetricReportValue{
		timestamp: 1700000000001
		raw:       Dyn('')
		has_raw:   true
	}
	values << MetricReportValue{
		timestamp: 1700000000002
		raw:       Dyn('2.0.1')
		has_raw:   true
	}
	mut items := []MetricReportItem{}
	items << MetricReportItem{
		name:   'app.version'
		typ:    metric_type_info
		values: values
	}
	files := r.flush(items)
	assert files.len == 1
	content := os.read_file(files[0]) or { '' }
	lines := content.split_into_lines()
	assert lines.len == 3
	assert lines[0] == 'Timestamp,Metric,Value'
	assert lines[1] == '1700000000001,app.version,'
	assert lines[2] == '1700000000002,app.version,2.0.1'
}

fn test_csv_types_filter() {
	dir := csv_test_dir('types')
	mut r := new_csv_reporter(CsvReporterOptions{
		folder: dir
		types:  [metric_type_histogram]
	})
	mut c := new_metric_counter(MetricBaseOptions{
		name: 'req.total'
		typ:  metric_type_counter
	})
	labels := map[string]Dyn{}
	r.metric_changed(&c.MetricBase, Dyn(i64(1)), labels, 1700000000000)
	mut items := []MetricReportItem{}
	items << csv_counter_item('req.total', 1, labels, 1700000000000)
	assert r.flush(items).len == 0
	assert !os.exists(os.join_path(dir, 'req.total.csv'))
}

fn test_csv_row_formatter() {
	dir := csv_test_dir('rowfmt')
	mut r := new_csv_reporter(CsvReporterOptions{
		folder:        dir
		row_formatter: CsvTestRow{}
	})
	mut c := new_metric_counter(MetricBaseOptions{
		name: 'req.total'
		typ:  metric_type_counter
	})
	labels := map[string]Dyn{}
	r.metric_changed(&c.MetricBase, Dyn(i64(7)), labels, 1700000000000)
	mut items := []MetricReportItem{}
	items << csv_counter_item('req.total', 7, labels, 1700000000000)
	files := r.flush(items)
	assert files.len == 1
	content := os.read_file(files[0]) or { '' }
	assert content == 'Timestamp,Metric,Value,Extra\n1700000000000,req.total,7,x\n'
}

fn test_csv_custom_delimiters_and_dirs() {
	dir := csv_test_dir('delims')
	mut r := new_csv_reporter(CsvReporterOptions{
		folder:        dir
		delimiter:     ';'
		row_delimiter: '\r\n'
	})
	mut c := new_metric_counter(MetricBaseOptions{
		name: 'req.total'
		typ:  metric_type_counter
	})
	labels := map[string]Dyn{}
	r.metric_changed(&c.MetricBase, Dyn(i64(2)), labels, 1700000000000)
	mut items := []MetricReportItem{}
	items << csv_counter_item('req.total', 2, labels, 1700000000000)
	files := r.flush(items)
	assert files.len == 1
	content := os.read_file(files[0]) or { '' }
	assert content == 'Timestamp;Metric;Value\r\n1700000000000;req.total;2\r\n'
	assert r.drain_logs() == ['Write metrics values to CSV files...']
	assert r.drain_errors().len == 0
}
