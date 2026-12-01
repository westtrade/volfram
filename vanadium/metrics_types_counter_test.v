module vanadium

// Тесты `vanadium/metrics_types_counter.v` (порт src/metrics/types/counter.js).
//
// Проверяется поведение JS-класса `CounterMetric` (наследник `GaugeMetric`):
// тип `counter` независимо от opts, increment через set (без уведомления при
// неизменном значении), запрет decrement, reset/resetAll с timestamp,
// фильтрация меток по `labelNames`, снимок, экспорт в объект.

fn counter_test_opts() MetricBaseOptions {
	return MetricBaseOptions{
		typ:         metric_type_gauge // конструктор всё равно ставит counter
		name:        'test.counter'
		description: 'Test counter'
		label_names: ['action']
		unit:        unit_request
	}
}

fn counter_test_labels(action string) map[string]Dyn {
	return map[string]Dyn{
		'action': Dyn(action)
	}
}

// counter_watch — подписать метрику на `changed` и вернуть канал событий.
// Событие кодируется строкой `метка\x01значение\x01timestamp` (структуры в
// `_test.v` V не переносит в C, поэтому плоская строка).
fn counter_watch(mut c MetricCounter) chan string {
	ch := chan string{cap: 16}
	c.changed_cb = MetricChangedFn(fn [ch] (metric_name string, value Dyn, labels map[string]Dyn, timestamp i64) {
		mut v := 0.0
		if value is f64 {
			v = value
		}
		mut action := ''
		if item := labels['action'] {
			action = as_string(item)
		}
		ch <- '${action}\x01${v}\x01${timestamp}'
	})
	return ch
}

// test_counter_constructor — тип всегда counter, поля базы сохранены.
fn test_counter_constructor() {
	c := new_metric_counter(counter_test_opts())
	assert c.typ == metric_type_counter
	assert c.name == 'test.counter'
	assert c.description == 'Test counter'
	assert c.unit == unit_request
	assert c.label_names == ['action']
	assert c.values.len == 0
}

// test_counter_increment — increment добавляет к текущему значению; разные
// наборы меток независимы.
fn test_counter_increment() {
	mut c := new_metric_counter(counter_test_opts())
	l1 := counter_test_labels('a')
	l2 := counter_test_labels('b')

	item := c.increment(l1, 1.0, 1000)
	assert item.value == 1.0
	assert item.timestamp == 1000
	c.increment(l1, 3.0, 1001)
	assert c.get(l1) or { panic('l1 missing') }.value == 4.0
	assert c.get(l1) or { panic('l1 missing') }.timestamp == 1001
	c.increment(l2, 2.0, 1002)
	assert c.get(l2) or { panic('l2 missing') }.value == 2.0
	assert c.get(l1) or { panic('l1 missing') }.value == 4.0
	assert c.values.len == 2
}

// test_counter_increment_zero_no_change — increment 0 к неизменному значению
// не обновляет timestamp и не уведомляет (как gauge.set).
fn test_counter_increment_zero_no_change() {
	mut c := new_metric_counter(counter_test_opts())
	l := counter_test_labels('a')
	c.set(5.0, l, 1000)
	before := c.get(l) or { panic('missing') }
	c.increment(l, 0.0, 2000)
	after := c.get(l) or { panic('missing') }
	assert after.value == 5.0
	assert after.timestamp == 1000
	assert after.timestamp == before.timestamp
}

// test_counter_decrement_error — decrement в JS бросает; здесь IError.
fn test_counter_decrement_error() {
	mut c := new_metric_counter(counter_test_opts())
	l := counter_test_labels('a')
	c.increment(l, 2.0, 1000)

	err := c.decrement(l, 1.0, 1001)
	assert err.msg() == "Counter can't be decreased."
	assert err.code() == 500
	// Значение не изменилось.
	assert c.get(l) or { panic('missing') }.value == 2.0
}

// test_counter_reset — reset выставляет 0 и новый timestamp; повторный reset
// нулевого значения timestamp не двигает.
fn test_counter_reset() {
	mut c := new_metric_counter(counter_test_opts())
	l := counter_test_labels('a')
	c.set(5.0, l, 12345)

	c.reset(l, 23456)
	item := c.get(l) or { panic('missing') }
	assert item.value == 0.0
	assert item.timestamp == 23456

	c.reset(l, 34567)
	again := c.get(l) or { panic('missing') }
	assert again.value == 0.0
	assert again.timestamp == 23456
}

// test_counter_reset_all — все наборы получают 0 и общий timestamp.
fn test_counter_reset_all() {
	mut c := new_metric_counter(counter_test_opts())
	l1 := counter_test_labels('a')
	l2 := counter_test_labels('b')
	c.set(3.0, l1, 1000)
	c.set(7.0, l2, 1001)

	c.reset_all(34567)
	assert c.get(l1) or { panic('missing') }.value == 0.0
	assert c.get(l1) or { panic('missing') }.timestamp == 34567
	assert c.get(l2) or { panic('missing') }.value == 0.0
	assert c.get(l2) or { panic('missing') }.timestamp == 34567
}

// test_counter_snapshot — ключи снимка = хэш меток (строка в кавычках),
// порядок детерминирован сортировкой.
fn test_counter_snapshot() {
	mut c := new_metric_counter(counter_test_opts())
	c.set(1.0, counter_test_labels('a'), 1000)
	c.set(2.0, counter_test_labels('b'), 1001)

	snap := c.snapshot()
	assert snap.len == 2
	// hashing_labels для label_names ['action'] даёт '"a"' и '"b"'.
	assert snap[0].key == '"a"'
	assert snap[1].key == '"b"'
	assert snap[0].value == 1.0
	assert snap[1].value == 2.0
	assert snap[1].timestamp == 1001
	assert snap[0].has_rate == false
	assert as_string(snap[0].labels['action']) == 'a'
}

// test_counter_changed_events — реестр уведомляется на set/increment/reset,
// resetAll шлёт одно событие со значением 0.
fn test_counter_changed_events() {
	mut c := new_metric_counter(counter_test_opts())
	ch := counter_watch(mut c)
	l := counter_test_labels('a')

	c.increment(l, 1.0, 1000)
	c.increment(l, 3.0, 1001)
	c.reset(l, 1002)
	c.reset_all(1003)

	mut events := []string{}
	for _ in 0 .. 4 {
		mut raw := ''
		if ch.try_pop(mut raw) == .success {
			events << raw
		}
	}
	assert events.len == 4
	assert events[0] == 'a\x011.0\x011000'
	assert events[1] == 'a\x014.0\x011001'
	assert events[2] == 'a\x010.0\x011002'
	// resetAll: без меток, значение 0, общий timestamp.
	assert events[3] == '\x010.0\x011003'
}

// test_counter_set_any_and_to_object — запись через `Dyn` и экспорт в объект.
fn test_counter_set_any_and_to_object() {
	mut c := new_metric_counter(counter_test_opts())
	l := counter_test_labels('a')
	c.set_any(Dyn(4.0), l, 1000)
	assert c.get(l) or { panic('missing') }.value == 4.0
	assert c.has(l)
	assert c.get(counter_test_labels('zzz')) == none

	obj := c.to_object()
	assert as_string(obj['type']) == metric_type_counter
	assert as_string(obj['name']) == 'test.counter'
	assert obj['values'] is []MetricCounterSnapshotValue
}
