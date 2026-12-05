module volfram

// Тесты `volfram/metrics_types_info.v` (порт src/metrics/types/info.js).
//
// Проверяется поведение JS-класса `InfoMetric`: set/get произвольных значений,
// обновление только при изменении, reset/resetAll в `null`, снимок с key и
// labels, кеширование снимка, экспорт в объект.

fn info_test_opts() MetricBaseOptions {
	return MetricBaseOptions{
		typ:         metric_type_info
		name:        'test.info'
		description: 'Test info'
		label_names: ['action', 'node']
		unit:        unit_request
	}
}

fn info_test_labels() map[string]Dyn {
	return map[string]Dyn{
		'action': Dyn('find')
		'node':   Dyn('n1')
	}
}

// info_watch — подписать метрику на `changed` и вернуть канал событий.
// Событие — плоская строка `имя\x01метка\x01значение\x01timestamp`: структуру
// в `_test.v` объявлять нельзя (V не переносит её тип в C), поэтому строка.
fn info_watch(mut i MetricInfo) chan string {
	ch := chan string{cap: 16}
	i.changed_cb = MetricChangedFn(fn [ch] (metric_name string, value Dyn, labels map[string]Dyn, timestamp i64) {
		mut action := ''
		if item := labels['action'] {
			action = as_string(item)
		}
		mut text := ''
		if value is string {
			text = value
		}
		ch <- '${metric_name}\x01${action}\x01${text}\x01${timestamp}'
	})
	return ch
}

// info_next — следующее событие `changed` как [имя, метка, текст, timestamp].
fn info_next(ch chan string) ?[]string {
	mut raw := ''
	if ch.try_pop(mut raw) == .success {
		return raw.split('\x01')
	}
	return none
}

fn test_info_constructor() {
	i := new_metric_info(info_test_opts())
	assert i.typ == metric_type_info
	assert i.name == 'test.info'
	assert i.label_names == ['action', 'node']
	assert i.unit == unit_request
	assert i.values.len == 0
	assert !i.has_info_snapshot
	// У info нет rate-счётчика (в JS его тоже нет).
	assert !i.rate_enabled
}

fn test_info_constructor_forces_type() {
	mut opts := info_test_opts()
	opts.typ = metric_type_counter
	i := new_metric_info(opts)
	// JS: this.type = METRIC.TYPE_INFO — тип не берётся из opts.
	assert i.typ == metric_type_info
}

fn test_info_set_and_get() {
	mut i := new_metric_info(info_test_opts())

	// set('John') — набор без меток: ключ '|'.
	item := i.set(Dyn('John'), map[string]Dyn{}, 0)
	assert as_string(item.value) == 'John'
	assert item.labels.len == 0
	assert item.timestamp > 0
	if got := i.get(map[string]Dyn{}) {
		assert as_string(got.value) == 'John'
	} else {
		assert false, 'value must exist'
	}

	// set('Jane', labels) — второй набор, метки сохраняются.
	i.set(Dyn('Jane'), info_test_labels(), 0)
	if got := i.get(info_test_labels()) {
		assert as_string(got.value) == 'Jane'
		assert got.labels['action'] == Dyn('find')
		assert got.labels['node'] == Dyn('n1')
	} else {
		assert false, 'value for labels must exist'
	}
	assert i.values.len == 2

	// set('Adam', labels, 12345) — обновление существующего набора.
	i.set(Dyn('Adam'), info_test_labels(), 12345)
	if got := i.get(info_test_labels()) {
		assert as_string(got.value) == 'Adam'
		assert got.timestamp == 12345
	} else {
		assert false, 'value must exist'
	}

	// Значения не обязаны быть строками: число, bool, структура.
	i.set(Dyn(42), map[string]Dyn{'action': Dyn('count')}, 0)
	assert as_int(i.get(map[string]Dyn{'action': Dyn('count')}) or { MetricInfoValue{} }.value) == 42
	i.set(Dyn(true), map[string]Dyn{'action': Dyn('flag')}, 0)
	assert as_bool(i.get(map[string]Dyn{'action': Dyn('flag')}) or { MetricInfoValue{} }.value)
}

fn test_info_set_keeps_timestamp_when_value_unchanged() {
	mut i := new_metric_info(info_test_opts())
	ch := info_watch(mut i)

	i.set(Dyn('John'), info_test_labels(), 1000)
	ev := info_next(ch) or { panic('changed must be called for new labels') }
	assert ev[1] == 'find'
	assert ev[2] == 'John'
	assert ev[3].i64() == 1000

	// Повтор с тем же значением: timestamp и changed не трогаются.
	i.set(Dyn('John'), info_test_labels(), 2000)
	if got := i.get(info_test_labels()) {
		assert got.timestamp == 1000
	}
	if _ := info_next(ch) {
		assert false, 'changed must not be called for same value'
	}

	// Другое значение — обновление и уведомление.
	i.set(Dyn('Jane'), info_test_labels(), 3000)
	if got := i.get(info_test_labels()) {
		assert as_string(got.value) == 'Jane'
		assert got.timestamp == 3000
	}
	ev2 := info_next(ch) or { panic('changed must be called for new value') }
	assert ev2[2] == 'Jane'
	assert ev2[3].i64() == 3000
}

fn test_info_reset_and_reset_all() {
	mut i := new_metric_info(info_test_opts())
	ch := info_watch(mut i)
	i.set(Dyn('John'), map[string]Dyn{}, 0)
	i.set(Dyn('Jane'), info_test_labels(), 0)
	info_next(ch) or {}
	info_next(ch) or {}
	assert i.values.len == 2

	// reset(labels, 23456) — JS: set(null, labels, 23456).
	i.reset(info_test_labels(), 23456)
	if got := i.get(info_test_labels()) {
		assert is_metric_info_null(got.value)
		assert got.timestamp == 23456
	} else {
		assert false, 'value must exist'
	}
	assert i.values.len == 2
	ev := info_next(ch) or { panic('reset must call changed') }
	assert ev[1] == 'find'
	assert ev[2] == ''

	// resetAll(34567): все значения в null, changed зовётся один раз.
	i.reset_all(34567)
	assert i.values.len == 2
	for hash in i.values.keys() {
		assert is_metric_info_null(i.values[hash].value)
		assert i.values[hash].timestamp == 34567
	}
	if _ := info_next(ch) {
		// JS: this.changed() без аргументов.
	} else {
		assert false, 'reset_all must call changed once'
	}
	if _ := info_next(ch) {
		assert false, 'changed must be called only once by reset_all'
	}
}

fn test_info_snapshot_contains_key_labels_and_timestamp() {
	mut i := new_metric_info(info_test_opts())
	i.set(Dyn('John'), map[string]Dyn{}, 1000)
	i.set(Dyn('Jane'), info_test_labels(), 2000)

	snap := i.snapshot()
	assert snap.len == 2
	// Порядок — порядок ВСТАВКИ, как обход `Map` в JS
	// (`references/moleculer/src/metrics/types/base.js`, `generateSnapshot`
	// идёт по `this.values`); первый `set` был без меток, значит `'|'`.
	assert snap[0].key == '|'
	assert as_string(snap[0].value) == 'John'
	assert snap[0].timestamp == 1000
	assert snap[1].key == '"find"|"n1"'
	assert as_string(snap[1].value) == 'Jane'
	assert snap[1].timestamp == 2000
	assert snap[1].labels['action'] == Dyn('find')
	assert snap[1].labels['node'] == Dyn('n1')

	// Снимок кешируется до следующего изменения.
	assert !i.dirty
	cached := i.snapshot()
	assert cached.len == 2
	assert as_string(cached[0].value) == 'John'

	i.set(Dyn('Jim'), map[string]Dyn{}, 0)
	fresh := i.snapshot()
	assert as_string(fresh[0].value) == 'Jim'
}

fn test_info_snapshot_after_reset_is_null() {
	mut i := new_metric_info(info_test_opts())
	i.set(Dyn('John'), map[string]Dyn{}, 0)
	i.reset(map[string]Dyn{}, 500)
	snap := i.snapshot()
	assert snap.len == 1
	assert is_metric_info_null(snap[0].value)
	assert snap[0].timestamp == 500
}

fn test_info_get_all_matches_snapshot() {
	mut i := new_metric_info(info_test_opts())
	i.set(Dyn('John'), info_test_labels(), 0)
	all := i.get_all()
	assert all.len == 1
	assert all[0].key == '"find"|"n1"'
	assert as_string(all[0].value) == 'John'
}

fn test_info_clear() {
	mut i := new_metric_info(info_test_opts())
	i.set(Dyn('John'), info_test_labels(), 0)
	assert i.values.len == 1
	i.clear()
	assert i.values.len == 0
	assert !i.has(info_test_labels())
}

fn test_info_to_object() {
	mut i := new_metric_info(info_test_opts())
	i.set(Dyn('John'), map[string]Dyn{}, 1000)
	obj := i.to_object()
	assert as_string(obj['type'] or { Dyn('') }) == metric_type_info
	assert as_string(obj['name'] or { Dyn('') }) == 'test.info'
	assert as_string(obj['description'] or { Dyn('') }) == 'Test info'
	assert as_string(obj['unit'] or { Dyn('') }) == unit_request
	labels := as_string_list(obj['labelNames'] or { Dyn([]Dyn{}) })
	assert labels.len == 2
	assert labels[0] == 'action'
	assert 'values' in obj
}

fn test_info_unknown_labels_do_not_panic() {
	mut i := new_metric_info(info_test_opts())
	// Метки вне labelNames хешируются как пустой набор и отбрасываются pick-ом.
	if _ := i.get(map[string]Dyn{'zzz': Dyn(1)}) {
		assert false, 'unknown labels must not exist'
	}
	assert !i.has(map[string]Dyn{'zzz': Dyn(1)})
	assert i.hashing_labels(map[string]Dyn{'zzz': Dyn(1)}) == '|'
	i.set(Dyn('x'), map[string]Dyn{'zzz': Dyn(1)}, 0)
	assert i.values.len == 1
	if got := i.get(map[string]Dyn{}) {
		assert got.labels.len == 0
	} else {
		assert false, 'value must exist'
	}
	i.reset(map[string]Dyn{'zzz': Dyn(1)}, 0)
	assert is_metric_info_null((i.get(map[string]Dyn{}) or { MetricInfoValue{} }).value)
}

fn test_info_set_any() {
	mut i := new_metric_info(info_test_opts())
	i.set_any(Dyn(7), map[string]Dyn{}, 0)
	assert as_int((i.get(map[string]Dyn{}) or { MetricInfoValue{} }).value) == 7
	i.set_any(Dyn('text'), map[string]Dyn{}, 0)
	assert as_string((i.get(map[string]Dyn{}) or { MetricInfoValue{} }).value) == 'text'
}
