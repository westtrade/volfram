module volfram

// Тесты `volfram/metrics_types_histogram.v` (порт
// src/metrics/types/histogram.js).
//
// Проверяется: конструктор и типы, бакеты (явные, `true`-дефолтные,
// линейные, экспоненциальные), observe (count/sum/lastValue/накопительные
// бакеты), квантили со скользящим окном (min/mean/variance/stdDev/max),
// снимок с кешем, reset/resetAll, ротация кольцевого буфера.

import math

fn hist_test_opts() MetricHistogramOptions {
	return MetricHistogramOptions{
		MetricBaseOptions: MetricBaseOptions{
			typ:         metric_type_histogram
			name:        'test.histogram'
			description: 'Test histogram'
			label_names: ['action']
			unit:        unit_request
		}
	}
}

fn hist_test_labels(action string) map[string]Dyn {
	return map[string]Dyn{
		'action': Dyn(action)
	}
}

fn hist_opts_with_buckets(bounds []f64) MetricHistogramOptions {
	mut o := hist_test_opts()
	o.buckets = bounds
	return o
}

fn hist_bounds() []f64 {
	mut b := []f64{}
	b << 1.0
	b << 2.0
	b << 5.0
	b << 8.0
	b << 10.0
	b << 20.0
	return b
}

fn hist_opts_with_quantiles() MetricHistogramOptions {
	mut o := hist_test_opts()
	mut q := []f64{}
	q << 0.1
	q << 0.5
	q << 0.9
	o.quantiles = q
	o.max_age_seconds = 60.0
	o.age_buckets = 10
	return o
}

fn hist_observe_sample(mut h MetricHistogram, labels map[string]Dyn) {
	h.observe(2.0, labels, 1000)
	h.observe(8.0, labels, 1001)
	h.observe(3.0, labels, 1002)
	h.observe(6.0, labels, 1003)
	h.observe(5.0, labels, 1004)
}

fn hist_feq(a f64, b f64) bool {
	return math.abs(a - b) < 1e-9
}

// test_histogram_constructor — дефолты: бакетов и квантилей нет, тип
// гистограммы выставляется конструктором, а не опциями.
fn test_histogram_constructor() {
	h := new_metric_histogram(hist_test_opts())
	assert h.typ == metric_type_histogram
	assert h.name == 'test.histogram'
	assert h.description == 'Test histogram'
	assert h.unit == unit_request
	assert h.has_buckets == false
	assert h.buckets.len == 0
	assert h.has_quantiles == false
	assert h.quantiles.len == 0
	assert h.values.len == 0
}

// test_histogram_explicit_buckets_sorted — массив бакетов сортируется.
fn test_histogram_explicit_buckets_sorted() {
	mut b := []f64{}
	b << 13.0
	b << 3.0
	b << 7.0
	b << 9.0
	b << 1.0
	h := new_metric_histogram(hist_opts_with_buckets(b))
	assert h.has_buckets
	assert h.buckets.len == 5
	assert hist_feq(h.buckets[0], 1.0)
	assert hist_feq(h.buckets[1], 3.0)
	assert hist_feq(h.buckets[2], 7.0)
	assert hist_feq(h.buckets[3], 9.0)
	assert hist_feq(h.buckets[4], 13.0)
}

// test_histogram_default_buckets — `buckets: true` даёт дефолтный список
// из registry.js (1 … 10000).
fn test_histogram_default_buckets() {
	mut o := hist_test_opts()
	o.use_default_buckets = true
	h := new_metric_histogram(o)
	assert h.has_buckets
	assert h.buckets.len == 12
	assert hist_feq(h.buckets[0], 1.0)
	assert hist_feq(h.buckets[11], 10000.0)
}

// test_histogram_linear_buckets — `start + i * width`.
fn test_histogram_linear_buckets() {
	mut o := hist_test_opts()
	o.has_linear_buckets = true
	o.linear_buckets = MetricLinearBuckets{
		start: 1.0
		width: 4.0
		count: 5
	}
	h := new_metric_histogram(o)
	assert h.buckets.len == 5
	assert hist_feq(h.buckets[0], 1.0)
	assert hist_feq(h.buckets[1], 5.0)
	assert hist_feq(h.buckets[2], 9.0)
	assert hist_feq(h.buckets[3], 13.0)
	assert hist_feq(h.buckets[4], 17.0)
}

// test_histogram_exponential_buckets — `start * factor^i`.
fn test_histogram_exponential_buckets() {
	mut o := hist_test_opts()
	o.has_exponential_buckets = true
	o.exponential_buckets = MetricExponentialBuckets{
		start:  1.0
		factor: 2.5
		count:  4
	}
	h := new_metric_histogram(o)
	assert h.buckets.len == 4
	assert hist_feq(h.buckets[0], 1.0)
	assert hist_feq(h.buckets[1], 2.5)
	assert hist_feq(h.buckets[2], 6.25)
	assert hist_feq(h.buckets[3], 15.625)
}

// test_histogram_observe — count/sum/lastValue и накопительные бакеты
// (значение попадает в счётчик каждой границы не меньше себя).
fn test_histogram_observe() {
	mut h := new_metric_histogram(hist_opts_with_buckets(hist_bounds()))
	labels := map[string]Dyn{
		'action': Dyn('find')
		'extra':  Dyn('dropped')
	}
	hist_observe_sample(mut h, labels)

	item := h.get(labels) or { panic('histogram item not found') }
	assert item.count == 5
	assert hist_feq(item.sum, 24.0)
	assert item.has_last_value
	assert hist_feq(item.last_value, 5.0)
	assert item.timestamp == 1004
	// labelNames фильтрует метки, как `_.pick` в JS.
	assert item.labels.len == 1
	assert as_string(item.labels['action']) == 'find'
	// Бакеты накопительные: 1 → 0, 2 → 1, 5 → 3, 8/10/20 → 5.
	assert item.bucket_values['1'] == 0
	assert item.bucket_values['2'] == 1
	assert item.bucket_values['5'] == 3
	assert item.bucket_values['8'] == 5
	assert item.bucket_values['10'] == 5
	assert item.bucket_values['20'] == 5
	assert h.has(labels)
}

// test_histogram_quantiles_snapshot — статистика окна и квантили в снимке.
fn test_histogram_quantiles_snapshot() {
	mut h := new_metric_histogram(hist_opts_with_quantiles())
	labels := hist_test_labels('find')
	hist_observe_sample(mut h, labels)

	snap := h.snapshot()
	assert snap.len == 1
	sv := snap[0]
	assert sv.count == 5
	assert hist_feq(sv.sum, 24.0)
	assert sv.has_last_value
	assert hist_feq(sv.last_value, 5.0)
	assert sv.has_min
	assert hist_feq(sv.min, 2.0)
	assert sv.has_max
	assert hist_feq(sv.max, 8.0)
	assert sv.has_mean
	assert hist_feq(sv.mean, 4.8)
	assert sv.has_variance
	assert hist_feq(sv.variance, 5.7)
	assert sv.has_std_dev
	assert hist_feq(sv.std_dev, math.sqrt(5.7))
	assert sv.has_quantiles
	// JS: samples[Math.ceil(q * n) - 1] по отсортированным [2,3,5,6,8].
	assert hist_feq(sv.quantiles['0.1'], 2.0)
	assert hist_feq(sv.quantiles['0.5'], 5.0)
	assert hist_feq(sv.quantiles['0.9'], 8.0)
}

// test_histogram_snapshot_cache — повторный снимок берётся из кеша и
// инвалидируется новым наблюдением.
fn test_histogram_snapshot_cache() {
	mut h := new_metric_histogram(hist_opts_with_buckets(hist_bounds()))
	labels := hist_test_labels('find')
	h.observe(4.0, labels, 1000)

	first := h.snapshot()
	assert first.len == 1
	assert first[0].count == 1
	second := h.snapshot()
	assert second.len == first.len
	assert second[0].count == 1

	h.observe(6.0, labels, 1001)
	third := h.snapshot()
	assert third[0].count == 2
	assert hist_feq(third[0].sum, 10.0)
	assert hist_feq(third[0].last_value, 6.0)
}

// test_histogram_reset — reset обнуляет один набор меток, resetAll — все.
fn test_histogram_reset() {
	mut h := new_metric_histogram(hist_opts_with_buckets(hist_bounds()))
	l1 := hist_test_labels('a')
	l2 := hist_test_labels('b')
	h.observe(3.0, l1, 1000)
	h.observe(7.0, l2, 1001)

	h.reset(l1, 123456)
	item := h.get(l1) or { panic('reset item missing') }
	assert item.count == 0
	assert hist_feq(item.sum, 0.0)
	assert item.has_last_value == false
	assert item.timestamp == 123456
	assert item.bucket_values['20'] == 0
	// Второй набор не тронут.
	assert h.get(l2) or { panic('l2 missing') }.count == 1

	h.reset_all(23456)
	assert h.get(l2) or { panic('l2 missing') }.timestamp == 23456
	assert h.get(l2) or { panic('l2 missing') }.count == 0
}

// test_histogram_window_rotation — ротация кольцевого буфера очищает старые
// бакеты (замена setTimeout из JS явным `rotate`).
fn test_histogram_window_rotation() {
	mut o := hist_test_opts()
	mut q := []f64{}
	q << 0.5
	o.quantiles = q
	o.max_age_seconds = 60.0
	o.age_buckets = 4
	mut h := new_metric_histogram(o)
	labels := hist_test_labels('find')
	hist_observe_sample(mut h, labels)

	snap := h.snapshot()
	assert snap[0].has_mean
	assert hist_feq(snap[0].mean, 4.8)

	item := h.get(labels) or { panic('item missing') }
	mut qv := item.quantile_values
	// Полный оборот окна — все бакеты очищены.
	for _ in 0 .. 4 {
		qv.rotate()
	}
	empty := qv.snapshot()
	assert empty.has_min == false
	assert empty.has_mean == false
	assert empty.has_max == false
	assert empty.quantiles.len == 0
}

// test_histogram_to_object_and_set_any — экспорт в объект и запись через
// `Dyn` (путь `MetricHandle`).
fn test_histogram_to_object_and_set_any() {
	mut h := new_metric_histogram(hist_opts_with_buckets(hist_bounds()))
	labels := hist_test_labels('find')
	h.set_any(Dyn(4.0), labels, 1000)

	item := h.get(labels) or { panic('item missing') }
	assert item.count == 1
	assert hist_feq(item.last_value, 4.0)

	obj := h.to_object()
	assert as_string(obj['type']) == metric_type_histogram
	assert as_string(obj['name']) == 'test.histogram'
	assert obj['values'] is []MetricHistogramSnapshotValue
	assert h.create_bucket_values().len == 6
}

fn test_histogram_observe_order_reset_clear_and_direct_values() {
	mut opts := hist_test_opts()
	opts.label_names = ['key']
	mut h := new_metric_histogram(opts)
	labels_a := map[string]Dyn{'key': Dyn('a')}
	labels_b := map[string]Dyn{'key': Dyn('b')}
	hash_a := h.hashing_labels(labels_a)
	hash_b := h.hashing_labels(labels_b)

	h.observe(1.0, labels_b, 1000)
	h.observe(2.0, labels_a, 1000)
	h.observe(3.0, labels_b, 2000)
	assert h.MetricBase.value_order == [hash_b, hash_a]
	h.reset(labels_b, 3000)
	assert h.MetricBase.value_order == [hash_b, hash_a]

	h.values['replay-z'] = MetricHistogramValue{count: 1}
	h.values['replay-a'] = MetricHistogramValue{count: 1}
	snapshot := h.generate_snapshot()
	assert snapshot.map(it.key) == [hash_b, hash_a, 'replay-a', 'replay-z']

	h.clear()
	h.observe(4.0, labels_a, 4000)
	assert h.MetricBase.value_order == [hash_a]
	assert h.values.len == 1
	assert h.values[hash_a].count == 1
}
