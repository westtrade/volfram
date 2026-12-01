module vanadium

// Тесты порта `src/metrics/reporters/base.js`.
// Запуск (v test сломан): mkdir -p .tmp/build &&
//   v -o .tmp/build/metrics_reporters_base_test vanadium/metrics_reporters_base_test.v &&
//   ./.tmp/build/metrics_reporters_base_test

// MetricProbeUpper — форматтер имён (JS: metricNameFormatter/labelNameFormatter).
struct MetricProbeUpper {}

fn (u MetricProbeUpper) format(name string) string {
	return name.to_upper()
}

// MetricProbeRegistry — заглушка `MetricRegistry` (контракт `MetricRegistryRef`).
struct MetricProbeRegistry {
	broker_name string
	logger_name string
}

fn (r MetricProbeRegistry) ref_broker() Dyn {
	return Dyn(r.broker_name)
}

fn (r MetricProbeRegistry) ref_logger() Dyn {
	return Dyn(r.logger_name)
}

fn probe_metric() MetricBase {
	return new_metric_base(MetricBaseOptions{
		typ:         'counter'
		name:        'test.counter'
		description: 'Test counter'
		label_names: ['a']
	})
}

fn probe_labels() map[string]Dyn {
	mut m := map[string]Dyn{}
	m['a'] = Dyn('x')
	return m
}

fn test_defaults() {
	r := new_metric_base_reporter(none)
	assert r.includes_list().len == 0
	assert r.excludes_list().len == 0
	assert r.opts.metric_name_prefix == ''
	assert r.opts.metric_name_suffix == ''
	assert r.opts.metric_name_formatter == none
	assert r.opts.label_name_formatter == none
	assert r.dirty.len == 0
	// без фильтров пропускается любое имя
	assert r.match_metric_name('any.metric')
}

fn test_string_includes_becomes_array() {
	// JS: if (_.isString(this.opts.includes)) this.opts.includes = [this.opts.includes]
	r := new_metric_base_reporter(MetricReporterOpts{
		includes: Dyn('test.*')
	})
	assert r.includes_list() == ['test.*']
	assert r.match_metric_name('test.counter')
	assert !r.match_metric_name('other.metric')
}

fn test_includes_array_and_excludes() {
	mut inc := []string{}
	inc << 'test.*'
	inc << 'api.*'
	mut exc := []string{}
	exc << 'test.secret'
	r := new_metric_base_reporter(MetricReporterOpts{
		includes: Dyn(inc)
		excludes: Dyn(exc)
	})
	assert r.includes_list().len == 2
	assert r.match_metric_name('test.counter')
	assert r.match_metric_name('api.requests')
	assert !r.match_metric_name('db.query')
	// exclude перебивает include
	assert !r.match_metric_name('test.secret')
}

fn test_format_metric_and_label_names() {
	r := new_metric_base_reporter(MetricReporterOpts{
		metric_name_prefix: 'mol.'
		metric_name_suffix: '.total'
	})
	assert r.format_metric_name('requests') == 'mol.requests.total'
	assert r.format_label_name('service') == 'service'
	// с форматтерами
	r2 := new_metric_base_reporter(MetricReporterOpts{
		metric_name_prefix:    'x.'
		metric_name_formatter: MetricProbeUpper{}
		label_name_formatter:  MetricProbeUpper{}
	})
	assert r2.format_metric_name('requests') == 'X.REQUESTS'
	assert r2.format_label_name('service') == 'SERVICE'
}

fn test_init_and_stop() {
	mut r := new_metric_base_reporter(none)
	r.init(MetricProbeRegistry{
		broker_name: 'broker-1'
		logger_name: 'logger-1'
	})
	// JS: this.broker = registry.broker; this.logger = registry.logger
	assert as_string(r.broker) == 'broker-1'
	assert as_string(r.logger) == 'logger-1'
	r.stop()
	// явная привязка (дополнение порта)
	mut r2 := new_metric_base_reporter(none)
	r2.init_with(Dyn(0), Dyn('b2'), Dyn('l2'))
	assert as_string(r2.broker) == 'b2'
	assert as_string(r2.logger) == 'l2'
}

fn test_metric_changed_not_implemented() {
	mut r := new_metric_base_reporter(none)
	m := probe_metric()
	// JS: throw new Error("Not implemented method!")
	err := r.metric_changed(&m, Dyn(1), probe_labels(), 123)
	assert err.msg() == 'Not implemented method!'
	assert err.code() == 500
}

fn test_dirty_collection() {
	mut r := new_metric_base_reporter(none)
	assert !r.is_dirty('test.counter')
	r.mark_dirty('test.counter')
	r.mark_dirty('api.requests')
	assert r.is_dirty('test.counter')
	assert r.dirty_metrics() == ['api.requests', 'test.counter']
	r.clear_dirty()
	assert r.dirty_metrics().len == 0
}

fn test_generate_metrics_payload() {
	r := new_metric_base_reporter(MetricReporterOpts{
		metric_name_prefix:   'mol.'
		label_name_formatter: MetricProbeUpper{}
	})
	mut m := probe_metric()
	m.set_value(3.5, probe_labels(), 111)
	payload := r.generate_metrics_payload([m])
	assert payload.len == 1
	assert payload[0].name == 'mol.test.counter'
	assert payload[0].typ == 'counter'
	assert payload[0].values.len == 1
	assert payload[0].values[0].value == 3.5
	assert payload[0].values[0].timestamp == 111
	assert as_string(payload[0].values[0].labels['A']) == 'x'
}

fn test_generate_payload_filters_and_dirty_only() {
	r := new_metric_base_reporter(MetricReporterOpts{
		includes: Dyn('test.*')
	})
	mut m := probe_metric()
	m.set_value(1.0, probe_labels(), 1)
	mut other := new_metric_base(MetricBaseOptions{
		typ:  'gauge'
		name: 'db.size'
	})
	other.set_value(2.0, map[string]Dyn{}, 2)
	payload := r.generate_metrics_payload([m, other])
	assert payload.len == 1
	assert payload[0].name == 'test.counter'
	// process_metrics(only_changes: true) — только помеченные dirty
	mut r2 := new_metric_base_reporter(none)
	r2.mark_dirty('test.counter')
	changed := r2.process_metrics([m, other], true)
	assert changed.len == 1
	assert changed[0].name == 'test.counter'
	all := r2.process_metrics([m, other], false)
	assert all.len == 2
	// send() базы возвращает собранное, ничего не отправляя
	sent := r2.send([m]) or { panic(err) }
	assert sent.len == 1
}
