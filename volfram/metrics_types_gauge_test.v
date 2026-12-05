module volfram

// Тесты `volfram/metrics_types_gauge.v` (порт src/metrics/types/gauge.js).
//
// Проверяется поведение JS-класса `GaugeMetric`: set/get, обновление только
// при изменении значения, increment/decrement, reset/resetAll, снимок с key и
// rate, фильтрация меток по `labelNames`, экспорт в объект.

fn gauge_test_opts() MetricGaugeOptions {
	return MetricGaugeOptions{
		MetricBaseOptions: MetricBaseOptions{
			typ:         metric_type_gauge
			name:        'test.gauge'
			description: 'Test gauge'
			label_names: ['action', 'node']
			unit:        unit_request
		}
	}
}

fn gauge_test_labels() map[string]Dyn {
	return map[string]Dyn{
		'action': Dyn('find')
		'node':   Dyn('n1')
	}
}

// gauge_watch — подписать метрику на `changed` и вернуть канал событий.
// Событие кодируется строкой `имя\x01метка\x01значение\x01timestamp`:
// структуру в `_test.v` объявлять нельзя (V не переносит её тип в C), поэтому
// используется плоская строка. Колбэк не захватывает указатели (это роняет V),
// только канал.
fn gauge_watch(mut g MetricGauge) chan string {
	ch := chan string{cap: 16}
	g.changed_cb = MetricChangedFn(fn [ch] (metric_name string, value Dyn, labels map[string]Dyn, timestamp i64) {
		mut v := 0.0
		if value is f64 {
			v = value
		}
		mut action := ''
		if item := labels['action'] {
			action = as_string(item)
		}
		ch <- '${metric_name}\x01${action}\x01${v}\x01${timestamp}'
	})
	return ch
}

// gauge_next — следующее событие `changed` как [имя, метка, значение, timestamp];
// none, если очередь пуста.
fn gauge_next(ch chan string) ?[]string {
	mut raw := ''
	if ch.try_pop(mut raw) == .success {
		return raw.split('\x01')
	}
	return none
}

fn test_gauge_constructor() {
	g := new_metric_gauge(gauge_test_opts())
	assert g.typ == metric_type_gauge
	assert g.name == 'test.gauge'
	assert g.label_names == ['action', 'node']
	assert g.unit == unit_request
	assert g.values.len == 0
	assert !g.rate_enabled
	assert !g.has_gauge_snapshot
}

fn test_gauge_constructor_forces_type_and_enables_rate() {
	mut opts := gauge_test_opts()
	opts.typ = metric_type_counter
	opts.rate = true
	g := new_metric_gauge(opts)
	// JS: this.type = METRIC.TYPE_GAUGE — тип не берётся из opts.
	assert g.typ == metric_type_gauge
	// JS: this.rate = opts.rate.
	assert g.rate_enabled
	assert g.rate_min == 1.0
}

fn test_gauge_set_and_get() {
	mut g := new_metric_gauge(gauge_test_opts())

	// set(3) — набор без меток: ключ '|', labels пустые.
	item := g.set(3.0, map[string]Dyn{}, 0)
	assert item.value == 3.0
	assert item.labels.len == 0
	assert item.timestamp > 0
	if got := g.get(map[string]Dyn{}) {
		assert got.value == 3.0
	} else {
		assert false, 'value must exist'
	}

	// set(3, {action,node}) — второй набор меток.
	g.set(3.0, gauge_test_labels(), 0)
	if got := g.get(gauge_test_labels()) {
		assert got.value == 3.0
		assert got.labels['action'] == Dyn('find')
		assert got.labels['node'] == Dyn('n1')
	} else {
		assert false, 'value for declared labels must exist'
	}
	assert g.values.len == 2
	assert g.hashing_labels(gauge_test_labels()) == '"find"|"n1"'

	// Необъявленная метка отбрасывается pick-ом: набор совпадает с пустым,
	// значение перезаписывает его (в JS — так же).
	assert g.hashing_labels(map[string]Dyn{'a': Dyn(5)}) == '|'
	g.set(3.5, map[string]Dyn{'a': Dyn(5)}, 0)
	assert g.values.len == 2
	if got := g.get(map[string]Dyn{'a': Dyn(5)}) {
		assert got.value == 3.5
		assert got.labels.len == 0
	} else {
		assert false, 'value must exist'
	}

	// set(8, labels, 12345) — обновление существующего набора.
	g.set(8.0, gauge_test_labels(), 12345)
	if got := g.get(gauge_test_labels()) {
		assert got.value == 8.0
		assert got.timestamp == 12345
	} else {
		assert false, 'value must exist'
	}
}

fn test_gauge_set_keeps_timestamp_when_value_unchanged() {
	mut g := new_metric_gauge(gauge_test_opts())
	ch := gauge_watch(mut g)

	g.set(5.0, gauge_test_labels(), 1000)
	ev := gauge_next(ch) or { panic('changed must be called for new labels') }
	assert ev[1] == 'find'
	assert ev[2].f64() == 5.0
	assert ev[3].i64() == 1000

	// Повтор с тем же значением: JS не обновляет timestamp и не зовёт changed.
	g.set(5.0, gauge_test_labels(), 2000)
	if got := g.get(gauge_test_labels()) {
		assert got.timestamp == 1000
	}
	if _ := gauge_next(ch) {
		assert false, 'changed must not be called for same value'
	}
}

fn test_gauge_increment_and_decrement() {
	mut g := new_metric_gauge(gauge_test_opts())

	// increment() на пустой метрике: 0 + 1 = 1 (JS: value == null → 1).
	g.increment(map[string]Dyn{}, 1.0, 0)
	assert (g.get(map[string]Dyn{}) or { MetricBaseValue{} }).value == 1.0

	// increment(labels, 3) с пустого набора: 0 + 3 = 3.
	g.increment(gauge_test_labels(), 3.0, 0)
	assert (g.get(gauge_test_labels()) or { MetricBaseValue{} }).value == 3.0

	// И ещё раз на +1: 4.
	g.increment(gauge_test_labels(), 1.0, 0)
	assert (g.get(gauge_test_labels()) or { MetricBaseValue{} }).value == 4.0

	// decrement(labels, 2): 4 - 2 = 2.
	g.decrement(gauge_test_labels(), 2.0, 0)
	assert (g.get(gauge_test_labels()) or { MetricBaseValue{} }).value == 2.0

	// decrement() на пустом наборе: 0 - 1 = -1.
	other := map[string]Dyn{'node': Dyn('n2')}
	g.decrement(other, 1.0, 0)
	assert (g.get(other) or { MetricBaseValue{} }).value == -1.0
}

fn test_gauge_reset_and_reset_all() {
	mut g := new_metric_gauge(gauge_test_opts())
	ch := gauge_watch(mut g)
	g.set(3.0, map[string]Dyn{}, 0)
	g.set(3.0, gauge_test_labels(), 0)
	gauge_next(ch) or {}
	gauge_next(ch) or {}
	assert g.values.len == 2

	// reset(labels, 23456) — JS: set(0, labels, 23456).
	g.reset(gauge_test_labels(), 23456)
	if got := g.get(gauge_test_labels()) {
		assert got.value == 0.0
		assert got.timestamp == 23456
	} else {
		assert false, 'value must exist'
	}
	// Количество наборов не изменилось.
	assert g.values.len == 2
	ev := gauge_next(ch) or { panic('reset must call changed') }
	// changed получает исходные labels (JS: this.changed(value, labels, ts)).
	assert ev[1] == 'find'
	assert ev[2].f64() == 0.0
	assert ev[3].i64() == 23456

	// resetAll(34567): все значения в 0, changed зовётся один раз с ts.
	g.reset_all(34567)
	assert g.values.len == 2
	for hash in g.values.keys() {
		assert g.values[hash].value == 0.0
		assert g.values[hash].timestamp == 34567
	}
	all := gauge_next(ch) or { panic('reset_all must call changed once') }
	assert all[3].i64() == 34567
	assert all[2].f64() == 0.0
	if _ := gauge_next(ch) {
		assert false, 'changed must be called only once by reset_all'
	}
}

fn test_gauge_numeric_updates_and_clear_reset_raw_state() {
	mut g := new_metric_gauge(MetricGaugeOptions{MetricBaseOptions: MetricBaseOptions{name: 'raw'}})
	g.set_value_any(Dyn('raw'), map[string]Dyn{}, 1000)
	numeric := g.set_value_any(Dyn(0), map[string]Dyn{}, 2000)
	assert !numeric.has_raw
	assert !g.snapshot()[0].has_raw
	g.set_value_any(Dyn('again'), map[string]Dyn{}, 3000)
	g.reset_all(4000)
	assert !g.values[''].has_raw
	assert !g.snapshot()[0].has_raw

	g.clear()
	g.set(1.0, map[string]Dyn{}, 5000)
	assert g.value_order == ['']
	assert g.value_order_set['']
}

fn test_gauge_snapshot_contains_key_labels_and_rate() {
	mut opts := gauge_test_opts()
	opts.rate = true
	mut g := new_metric_gauge(opts)

	g.set(5.0, gauge_test_labels(), 1000)
	g.set(7.0, map[string]Dyn{}, 2000)
	// JS: rate.update(value) — счётчик обновляется на каждом set.
	if rate := g.get_rate(gauge_test_labels()) {
		assert rate >= 0.0
	} else {
		assert false, 'rate must exist'
	}

	snap := g.snapshot()
	assert snap.len == 2
	// Ключи отсортированы: '"' (0x22) раньше '|' (0x7c).
	assert snap[0].key == '"find"|"n1"'
	assert snap[0].value == 5.0
	assert snap[0].timestamp == 1000
	assert snap[0].has_rate
	assert snap[0].labels['action'] == Dyn('find')
	assert snap[0].labels['node'] == Dyn('n1')
	assert snap[1].key == '|'
	assert snap[1].value == 7.0
	assert snap[1].timestamp == 2000
	assert snap[1].has_rate

	// Снимок кешируется до следующего изменения.
	assert !g.dirty
	cached := g.snapshot()
	assert cached.len == 2
	assert cached[1].value == 7.0

	g.set(9.0, map[string]Dyn{}, 0)
	fresh := g.snapshot()
	assert fresh[1].value == 9.0
}

fn test_gauge_snapshot_without_rate() {
	mut g := new_metric_gauge(gauge_test_opts())
	g.set(1.0, map[string]Dyn{}, 0)
	snap := g.snapshot()
	assert snap.len == 1
	assert !snap[0].has_rate
	assert snap[0].rate == 0.0
}

fn test_gauge_get_all_matches_snapshot() {
	mut g := new_metric_gauge(gauge_test_opts())
	g.set(2.0, gauge_test_labels(), 0)
	all := g.get_all()
	assert all.len == 1
	assert all[0].value == 2.0
	assert all[0].key == '"find"|"n1"'
}

fn test_gauge_clear() {
	mut g := new_metric_gauge(gauge_test_opts())
	g.set(1.0, gauge_test_labels(), 0)
	assert g.values.len == 1
	g.clear()
	assert g.values.len == 0
	assert g.rates.len == 0
	assert !g.has(map[string]Dyn{'action': Dyn('find')})
}

fn test_gauge_to_object() {
	mut g := new_metric_gauge(gauge_test_opts())
	g.set(4.0, map[string]Dyn{}, 1000)
	obj := g.to_object()
	assert as_string(obj['type'] or { Dyn('') }) == metric_type_gauge
	assert as_string(obj['name'] or { Dyn('') }) == 'test.gauge'
	assert as_string(obj['description'] or { Dyn('') }) == 'Test gauge'
	assert as_string(obj['unit'] or { Dyn('') }) == unit_request
	labels := as_string_list(obj['labelNames'] or { Dyn([]Dyn{}) })
	assert labels.len == 2
	assert labels[0] == 'action'
	assert 'values' in obj
}

fn test_gauge_set_any_converts_values() {
	mut g := new_metric_gauge(gauge_test_opts())

	g.set_any(Dyn(5), map[string]Dyn{}, 0)
	assert (g.get(map[string]Dyn{}) or { MetricBaseValue{} }).value == 5.0

	g.set_any(Dyn(2.5), map[string]Dyn{}, 0)
	assert (g.get(map[string]Dyn{}) or { MetricBaseValue{} }).value == 2.5

	// Строка — НЕ число: эталон кладёт значение как есть
	// (`references/moleculer/src/metrics/types/gauge.js:84-110`, `item.value = value`),
	// поэтому в снимке `value` остаётся строкой, а не `3.5`. В порте `value`
	// числовое поле, нечисловое держится в `raw`.
	g.set_any(Dyn('3.5'), map[string]Dyn{}, 0)
	raw_item := g.get(map[string]Dyn{}) or { MetricBaseValue{} }
	assert raw_item.value == 0.0
	assert raw_item.has_raw
	assert as_string(raw_item.raw) == '3.5'

	// Нечисловое значение не роняет метрику — `value` остаётся 0.
	g.set_any(Dyn('nope'), map[string]Dyn{}, 0)
	no_num := g.get(map[string]Dyn{}) or { MetricBaseValue{} }
	assert no_num.value == 0.0
	assert no_num.has_raw
	assert as_string(no_num.raw) == 'nope'
}

fn test_gauge_unknown_labels_do_not_panic() {
	mut g := new_metric_gauge(gauge_test_opts())
	// Метки, которых нет в labelNames, и пустой набор — не паника.
	if _ := g.get(map[string]Dyn{'zzz': Dyn(1)}) {
		assert false, 'unknown labels must not exist'
	}
	assert !g.has(map[string]Dyn{'zzz': Dyn(1)})
	g.increment(map[string]Dyn{'zzz': Dyn(1)}, 2.0, 0)
	assert g.values.len == 1
	// Неизвестная метка не попадает в ключ и в сохранённые labels.
	assert (g.get(map[string]Dyn{'zzz': Dyn(1)}) or { MetricBaseValue{} }).labels.len == 0
	g.reset(map[string]Dyn{'zzz': Dyn(1)}, 0)
	assert (g.get(map[string]Dyn{'zzz': Dyn(1)}) or { MetricBaseValue{} }).value == 0.0
}
