module volfram

import math

// Тесты `volfram/metrics_types_base.v` (порт src/metrics/types/base.js).

fn base_test_opts() MetricBaseOptions {
	return MetricBaseOptions{
		typ:         metric_type_counter
		name:        'test.total'
		description: 'Test metric'
		label_names: ['action', 'node']
		unit:        unit_request
	}
}

fn base_test_labels() map[string]Dyn {
	return map[string]Dyn{
		'action': Dyn('find')
		'node':   Dyn('n1')
	}
}

fn test_metric_base_constructor() {
	b := new_metric_base(base_test_opts())
	assert b.typ == metric_type_counter
	assert b.name == 'test.total'
	assert b.description == 'Test metric'
	assert b.label_names == ['action', 'node']
	assert b.unit == unit_request
	assert b.aggregator == ''
	assert b.values.len == 0
	assert b.dirty
	assert !b.has_snapshot
}

fn test_metric_base_aggregator_fallback() {
	mut opts := base_test_opts()
	opts.default_aggregator = 'sum'
	b := new_metric_base(opts)
	assert b.aggregator == 'sum'

	opts.aggregator = 'avg'
	b2 := new_metric_base(opts)
	assert b2.aggregator == 'avg'
}

fn test_metric_base_hashing_labels() {
	b := new_metric_base(base_test_opts())

	assert b.hashing_labels(map[string]Dyn{}) == '|'
	assert b.hashing_labels(base_test_labels()) == '"find"|"n1"'
	assert b.hashing_labels(map[string]Dyn{
		'action': Dyn(10)
		'node':   Dyn(2)
	}) == '10|2'
	assert b.hashing_labels(map[string]Dyn{'action': Dyn(10.5)}) == '10.5|'
	assert b.hashing_labels(map[string]Dyn{'action': Dyn(true)}) == 'true|'
	// Неподдерживаемый тип значения даёт пустую часть.
	unsupported := [1, 2]
	assert b.hashing_labels(map[string]Dyn{'action': Dyn(unsupported)}) == '|'

	// Без labelNames хеш всегда пустой.
	opts := MetricBaseOptions{
		typ:  metric_type_gauge
		name: 'plain'
	}
	b2 := new_metric_base(opts)
	assert b2.hashing_labels(base_test_labels()) == ''
}

fn test_metric_base_set_and_get() {
	mut b := new_metric_base(base_test_opts())
	labels := map[string]Dyn{
		'action': Dyn('find')
		'node':   Dyn('n1')
		'extra':  Dyn('ignored')
	}

	v := b.set_value(3.5, labels, 1000)
	assert v.value == 3.5
	assert v.timestamp == 1000
	assert v.labels.len == 2
	assert 'extra' !in v.labels
	assert (v.labels['action'] or { Dyn('') }) == Dyn('find')

	got := b.get(labels) or { panic('метрика должна существовать') }
	assert got.value == 3.5
	assert got.timestamp == 1000
	assert b.has(labels)
	assert !b.has(map[string]Dyn{'action': Dyn('other'), 'node': Dyn('n1')})
	assert b.get(map[string]Dyn{'action': Dyn('other')}) == none
}

fn test_metric_base_observe_is_set() {
	mut b := new_metric_base(base_test_opts())
	labels := base_test_labels()
	b.observe(7.0, labels, 1000)
	assert (b.get(labels) or { panic('x') }).value == 7.0
}

fn test_metric_base_increment_decrement() {
	mut b := new_metric_base(base_test_opts())
	labels := base_test_labels()

	b.increment(labels, 2.0, 1000)
	b.increment(labels, 3.0, 2000)
	assert (b.get(labels) or { panic('x') }).value == 5.0

	b.decrement(labels, 1.5, 3000)
	assert (b.get(labels) or { panic('x') }).value == 3.5

	// increment без предварительного значения стартует с нуля.
	other := map[string]Dyn{'action': Dyn('other'), 'node': Dyn('n2')}
	b.increment(other, 4.0, 4000)
	assert (b.get(other) or { panic('x') }).value == 4.0
}

fn test_metric_base_reset() {
	mut b := new_metric_base(base_test_opts())
	labels := base_test_labels()
	b.set_value(9.0, labels, 1000)

	b.reset(labels, 2000)
	got := b.get(labels) or { panic('x') }
	assert got.value == 0.0
	assert got.timestamp == 2000

	// reset несуществующего набора создаёт его с нулём.
	new_labels := map[string]Dyn{'action': Dyn('reset'), 'node': Dyn('n3')}
	b.reset(new_labels, 3000)
	assert (b.get(new_labels) or { panic('x') }).value == 0.0
}

fn test_metric_base_reset_all() {
	mut b := new_metric_base(base_test_opts())
	b.set_value(1.0, map[string]Dyn{'action': Dyn('a'), 'node': Dyn('n1')}, 1000)
	b.set_value(2.0, map[string]Dyn{'action': Dyn('b'), 'node': Dyn('n2')}, 1000)

	b.reset_all(5000)
	assert b.values.len == 2
	for _, item in b.values {
		assert item.value == 0.0
		assert item.timestamp == 5000
	}
}

fn test_metric_base_clear() {
	mut b := new_metric_base(base_test_opts())
	b.set_value(1.0, base_test_labels(), 1000)
	assert b.values.len == 1

	b.clear()
	assert b.values.len == 0
	assert b.snapshot().len == 0
}

fn test_metric_base_snapshot_cache() {
	mut b := new_metric_base(base_test_opts())
	labels := base_test_labels()

	b.set_value(1.0, labels, 1000)
	assert b.dirty
	s1 := b.snapshot()
	assert s1.len == 1
	assert s1[0].value == 1.0
	assert s1[0].labels.len == 2
	assert s1[0].timestamp == 1000
	assert !b.dirty
	assert b.has_snapshot

	// Повторный snapshot отдаётся из кеша (dirty=false).
	s2 := b.snapshot()
	assert s2.len == 1
	assert s2[0].value == 1.0

	// Новое значение помечает снимок устаревшим.
	b.set_value(2.0, labels, 2000)
	assert b.dirty
	s3 := b.snapshot()
	assert s3.len == 1
	assert s3[0].value == 2.0
	assert s3[0].timestamp == 2000
}

fn test_metric_base_changed_callback() {
	ch := chan i64{cap: 10}
	mut b := new_metric_base(base_test_opts())
	b.changed_cb = MetricChangedFn(fn [ch] (metric_name string, value Dyn, labels map[string]Dyn, timestamp i64) {
		ch <- timestamp
	})

	b.set_value(1.0, base_test_labels(), 1234)
	got := <-ch
	assert got == 1234

	// То же значение — уведомления нет.
	b.set_value(1.0, base_test_labels(), 5678)
	select {
		_ := <-ch {
			assert false, 'changed не должен вызываться при том же значении'
		}
		else {}
	}

	// Другое значение — снова уведомление.
	b.set_value(2.0, base_test_labels(), 9999)
	got2 := <-ch
	assert got2 == 9999
}

fn test_metric_base_timestamp_default() {
	mut b := new_metric_base(base_test_opts())
	labels := base_test_labels()
	v := b.set_value(1.0, labels, 0)
	assert v.timestamp > 0
}

fn test_metric_base_to_object() {
	mut b := new_metric_base(base_test_opts())
	obj := b.to_object()

	assert as_string(obj['type'] or { Dyn('') }) == 'counter'
	assert as_string(obj['name'] or { Dyn('') }) == 'test.total'
	assert as_string_list(obj['labelNames'] or { Dyn(0) }) == ['action', 'node']
	assert as_string(obj['unit'] or { Dyn('') }) == unit_request
	assert as_int(obj['values'] or { Dyn(0) }) == 0
}

fn test_ordered_keys_deduplicates_and_sorts_leftovers() {
	assert ordered_keys(['b', 'a', 'b', 'missing', 'a'], ['left-z', 'b', 'left-a', 'a',
		'b']) == ['b', 'a', 'left-a', 'left-z']
}

fn test_metric_base_order_index_reset_clear_and_direct_keys() {
	mut b := new_metric_base(base_test_opts())
	labels_a := map[string]Dyn{'action': Dyn('a')}
	labels_b := map[string]Dyn{'action': Dyn('b')}
	hash_a := b.hashing_labels(labels_a)
	hash_b := b.hashing_labels(labels_b)

	b.set_value(1.0, labels_b, 1000)
	b.set_value(2.0, labels_a, 1000)
	b.set_value(3.0, labels_b, 2000)
	assert b.value_order == [hash_b, hash_a]
	b.reset(labels_b, 3000)
	assert b.value_order == [hash_b, hash_a]

	b.values['replay-z'] = MetricBaseValue{value: 9.0}
	b.values['replay-a'] = MetricBaseValue{value: 8.0}
	assert b.ordered_hashes() == [hash_b, hash_a, 'replay-a', 'replay-z']

	// Старые clear() подтипов очищают карту и срез, но не знают об индексе.
	b.values = map[string]MetricBaseValue{}
	b.value_order = []string{}
	b.set_value(4.0, labels_b, 4000)
	assert b.value_order == [hash_b]
	b.clear()
	b.set_value(5.0, labels_a, 5000)
	assert b.value_order == [hash_a]

	// Восстановленный порядок с дубликатами индексируется один раз и не растёт.
	b.value_order = [hash_a, hash_a]
	b.value_order_set = map[string]bool{}
	b.value_order_scanned = 0
	b.note_value(hash_b)
	b.note_value(hash_b)
	assert b.value_order == [hash_a, hash_a, hash_b]
	assert b.value_order_scanned == 3
}

fn test_metric_base_raw_gauge_typed_map_and_array_semantics() {
	mut b := new_metric_base(MetricBaseOptions{name: 'raw'})
	labels := map[string]Dyn{}

	b.set_value_any(Dyn(true), labels, 1000)
	changed_type := b.set_value_any(Dyn('true'), labels, 2000)
	assert changed_type.timestamp == 2000

	original := map[string]Dyn{
		'flag':  Dyn(true)
		'items': Dyn([Dyn(1), Dyn('2')])
	}
	b.set_value_any(Dyn(original), labels, 3000)
	equivalent := map[string]Dyn{
		'items': Dyn([Dyn(1), Dyn('2')])
		'flag':  Dyn(true)
	}
	assert metric_raw_equal(Dyn(original), Dyn(equivalent))
	changed_nested := map[string]Dyn{
		'flag':  Dyn('true')
		'items': Dyn([Dyn(1), Dyn('2')])
	}
	assert !metric_raw_equal(Dyn(original), Dyn(changed_nested))
	unchanged := b.set_value_any(Dyn(equivalent), labels, 4000)
	assert unchanged.timestamp == 3000
	assert metric_raw_equal(Dyn(original['flag'] or { Dyn(false) }), Dyn(true))
	assert !metric_raw_equal(Dyn(true), Dyn('true'))
	nested_type_change := b.set_value_any(Dyn(changed_nested), labels, 5000)
	assert nested_type_change.timestamp == 5000

	b.set_value_any(Dyn([1, 2]), labels, 6000)
	unchanged_array := b.set_value_any(Dyn([1, 2]), labels, 7000)
	assert unchanged_array.timestamp == 6000
	changed_array := b.set_value_any(Dyn([1, 3]), labels, 8000)
	assert changed_array.timestamp == 8000
}

fn test_metric_base_numeric_update_clears_raw_value() {
	mut b := new_metric_base(MetricBaseOptions{name: 'raw'})
	labels := map[string]Dyn{}
	b.set_value_any(Dyn('secret'), labels, 1000)
	numeric := b.set_value_any(Dyn(0), labels, 2000)
	assert numeric.timestamp == 2000
	assert !numeric.has_raw
	assert !b.snapshot()[0].has_raw

	b.set_value_any(Dyn('again'), labels, 3000)
	numeric_nonzero := b.set_value_any(Dyn(7), labels, 4000)
	assert numeric_nonzero.value == 7.0
	assert !numeric_nonzero.has_raw

	b.set_value_any(Dyn('reset'), labels, 5000)
	b.reset(labels, 6000)
	assert !b.values[''].has_raw
	b.set_value_any(Dyn('reset-all'), labels, 7000)
	b.reset_all(8000)
	assert !b.values[''].has_raw
}

fn test_metric_base_raw_gauge_nan_always_changes() {
	mut b := new_metric_base(MetricBaseOptions{name: 'nan'})
	labels := map[string]Dyn{}
	b.set_value_any(Dyn(math.nan()), labels, 1000)
	item := b.set_value_any(Dyn(math.nan()), labels, 2000)
	assert item.timestamp == 2000
	assert math.is_nan(item.value)
}
