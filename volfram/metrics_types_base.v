module volfram

import math
import time

// Порт `src/metrics/types/base.js` из MoleculerJS.
//
// `BaseMetric` в JS — абстрактный класс: он держит имя/тип/метки/unit/агрегатор,
// кеш снимка, флаг dirty и карту значений по хешу меток, а конкретные операции
// (`reset`, `resetAll`, `generateSnapshot`) объявлены абстрактными.
//
// В V наследования нет, поэтому:
// - `MetricBase` — обычная структура, которую типы-наследники встраивают
//   (`CounterMetric { MetricBase ... }`) либо используют напрямую;
// - абстрактные методы получили рабочие обобщённые реализации (значение по
//   меткам, сброс, снимок из `values`) — так база полезна сама по себе и
//   покрывается тестами;
// - `registry` заменён колбэком `changed_cb` (см. `MetricChangedFn`): реестр
//   метрик появится отдельным файлом, и ему достаточно передать колбэк;
// - `opts.type` переименовано в `typ` (`type` — ключевое слово V), `labelNames`
//   в `label_names`;
// - добавлены `observe`, `set_value`, `increment`, `decrement`, `get_snapshot`
//   как обобщение операций подтипов (в JS они живут в counter/gauge/histogram).

// MetricChangedFn — уведомление реестра об изменении метрики.
// Заменяет `this.registry.changed(this, value, labels, timestamp)`.
pub type MetricChangedFn = fn (metric_name string, value Dyn, labels map[string]Dyn, timestamp i64)

// MetricBaseOptions — опции метрики (JS: BaseMetricOptions).
pub struct MetricBaseOptions {
pub mut:
	typ         string // JS: type
	name        string
	description string
	label_names []string // JS: labelNames
	unit        string
	aggregator  string
	// default_aggregator — замена `registry.opts.defaultAggregator`:
	// используется, если `aggregator` не задан.
	default_aggregator string
}

// MetricBaseValue — значение метрики для набора меток.
// В JS это анонимный объект `{ value, labels, timestamp }` (+ `rate` у gauge).
pub struct MetricBaseValue {
pub mut:
	value     f64
	labels    map[string]Dyn
	timestamp i64
	// raw/has_raw — значение, не приводимое к числу.
	//
	// В JS `gauge.set(value, ...)` кладёт в элемент ЛЮБОЕ значение
	// (`references/moleculer/src/metrics/types/gauge.js`), а снимок отдаёт его
	// как есть. Числовое значение живёт в `value` (его читают счётчики и
	// репортёры), нечисловое — здесь.
	raw     Dyn
	has_raw bool
}

// MetricBaseSnapshotValue — элемент снимка (JS: `{ value, labels, timestamp }`).
pub struct MetricBaseSnapshotValue {
pub mut:
	value     f64
	labels    map[string]Dyn
	timestamp i64
	raw       Dyn
	has_raw   bool
}

// MetricBase — базовая метрика (JS: class BaseMetric).
pub struct MetricBase {
pub mut:
	typ         string // JS: this.type
	name        string
	description string
	label_names []string
	unit        string
	aggregator  string

	// last_snapshot/has_snapshot — кеш последнего снимка (JS: lastSnapshot = null).
	last_snapshot []MetricBaseSnapshotValue
	has_snapshot  bool

	dirty bool

	// values — карта значений по хешу меток (JS: Map<string, object>).
	values map[string]MetricBaseValue

	// value_order — порядок вставки ключей `values`. В JS это `Map`, и
	// `generateSnapshot()`/`list()` обходят её в порядке вставки; карта V
	// порядок не хранит, поэтому он ведётся отдельно.
	value_order []string
	// value_order_set — O(1)-индекс принадлежности для `note_value`.
	value_order_set map[string]bool
	// value_order_scanned — длина уже проиндексированного префикса.
	value_order_scanned int

	// rates — rate-счётчики по хешу меток для подтипов с `rate: true`
	// (в JS объект MetricRate живёт внутри элемента values).
	rates        map[string]MetricRates
	rate_enabled bool
	rate_min     f64

	// changed_cb — замена ссылки на registry.
	changed_cb ?MetricChangedFn
}

// new_metric_base — конструктор (JS: new BaseMetric(opts, registry)).
pub fn new_metric_base(opts MetricBaseOptions) MetricBase {
	aggregator := if opts.aggregator != '' { opts.aggregator } else { opts.default_aggregator }
	return MetricBase{
		typ:          opts.typ
		name:         opts.name
		description:  opts.description
		label_names:  opts.label_names.clone()
		unit:         opts.unit
		aggregator:   aggregator
		last_snapshot: []MetricBaseSnapshotValue{}
		has_snapshot: false
		dirty:        true
		values:       map[string]MetricBaseValue{}
		rates:        map[string]MetricRates{}
		rate_enabled: false
		rate_min:     1.0
		changed_cb:   none
	}
}

// set_dirty — поднять флаг dirty (JS: setDirty()).
pub fn (mut b MetricBase) set_dirty() {
	b.dirty = true
}

// clear_dirty — снять флаг dirty (JS: clearDirty()).
pub fn (mut b MetricBase) clear_dirty() {
	b.dirty = false
}

// get — значение по меткам; none, если такого набора ещё нет (JS: get(labels)).
pub fn (b &MetricBase) get(labels map[string]Dyn) ?MetricBaseValue {
	hash := b.hashing_labels(labels)
	if hash in b.values {
		return b.values[hash]
	}
	return none
}

// has — есть ли значение для набора меток (расширение порта).
pub fn (b &MetricBase) has(labels map[string]Dyn) bool {
	hash := b.hashing_labels(labels)
	return hash in b.values
}

// note_value — запомнить порядок вставки ключа `values` (JS: порядок `Map`).
pub fn (mut b MetricBase) note_value(hash string) {
	// Подтипы исторически очищают публичный срез напрямую. Восстанавливаем
	// индекс после очистки/переназначения и доиндексируем только новый суффикс.
	if b.value_order.len == 0 || b.value_order_scanned > b.value_order.len {
		b.value_order_set = map[string]bool{}
		b.value_order_scanned = 0
	}
	for b.value_order_scanned < b.value_order.len {
		key := b.value_order[b.value_order_scanned]
		b.value_order_set[key] = true
		b.value_order_scanned++
	}
	if hash !in b.value_order_set {
		b.value_order << hash
		b.value_order_set[hash] = true
		b.value_order_scanned = b.value_order.len
	}
}

// ordered_hashes — ключи `values` в порядке вставки.
//
// В JS `values` — `Map`, и `generateSnapshot()` обходит её в порядке
// вставки (`references/moleculer/src/metrics/types/base.js:174-184`).
// Ключи, которых нет в `value_order` (заполнение снимком из проигрывателя
// или прямой доступ к карте), дописываются в конце по возрастанию, чтобы
// снимок оставался детерминированным.
pub fn (b &MetricBase) ordered_hashes() []string {
	return ordered_keys(b.value_order, b.values.keys())
}

// ordered_keys — порядок вставки для карты, которая лежит не в `MetricBase`.
//
// У `MetricInfo` и `MetricHistogram` значения хранятся в собственной карте
// (`info.values`, `histogram.values`), а порядок вставки ведётся общий —
// `MetricBase.value_order`. Ключи без записи в порядке дописываются по
// возрастанию.
pub fn ordered_keys(order []string, keys []string) []string {
	mut remaining := map[string]bool{}
	for key in keys {
		remaining[key] = true
	}
	mut out := []string{cap: keys.len}
	for key in order {
		if key in remaining {
			out << key
			remaining.delete(key)
		}
	}
	if remaining.len > 0 {
		mut rest := remaining.keys()
		rest.sort()
		out << rest
	}
	return out
}

// reset — сбросить значение по меткам в 0 (JS: reset(labels, timestamp)).
// В JS метод абстрактный; здесь — обобщённая реализация для базы.
pub fn (mut b MetricBase) reset(labels map[string]Dyn, timestamp i64) {
	ts := metric_timestamp_or_now(timestamp)
	hash := b.hashing_labels(labels)
	mut item := b.values[hash] or { MetricBaseValue{
		value:     0.0
		labels:    metric_pick_labels(labels, b.label_names)
		timestamp: ts
	} }
	item.value = 0.0
	item.timestamp = ts
	item.raw = Dyn(0)
	item.has_raw = false
	b.values[hash] = item
	b.note_value(hash)
	if b.rate_enabled && hash in b.rates {
		mut rate := b.rates[hash]
		rate.reset()
		b.rates[hash] = rate
	}
	b.changed(Dyn(0.0), labels, ts)
}

// reset_all — сбросить все значения (JS: resetAll(timestamp)).
pub fn (mut b MetricBase) reset_all(timestamp i64) {
	ts := metric_timestamp_or_now(timestamp)
	mut hashes := b.values.keys()
	hashes.sort()
	for hash in hashes {
		mut item := b.values[hash]
		item.value = 0.0
		item.timestamp = ts
		item.raw = Dyn(0)
		item.has_raw = false
		b.values[hash] = item
		if b.rate_enabled && hash in b.rates {
			mut rate := b.rates[hash]
			rate.reset()
			b.rates[hash] = rate
		}
	}
	b.changed(Dyn(0.0), map[string]Dyn{}, ts)
}

// clear — очистить все значения (JS: clear()).
// В JS вызов `changed()` идёт без аргументов (value/labels/timestamp = undefined);
// здесь передаются 0.0, пустые метки и 0 — уведомление о факте сброса.
pub fn (mut b MetricBase) clear() {
	b.values = map[string]MetricBaseValue{}
	b.value_order = []string{}
	b.value_order_set = map[string]bool{}
	b.value_order_scanned = 0
	b.changed(Dyn(0.0), map[string]Dyn{}, 0)
}

// hashing_labels — хеш значений меток; ключ карты `values`
// (JS: hashingLabels(labels)).
//
// Числа → как есть, строки → в кавычках, булевы → 'true'/'false',
// отсутствующее/неподходящее значение → ''. Метки соединяются '|'.
pub fn (b &MetricBase) hashing_labels(labels map[string]Dyn) string {
	if b.label_names.len == 0 {
		return ''
	}
	mut parts := []string{cap: b.label_names.len}
	for name in b.label_names {
		// В JS отсутствующая метка даёт пустую часть, а пустая строка — '""'.
		if name in labels {
			parts << metric_label_part(labels[name])
		} else {
			parts << ''
		}
	}
	return parts.join('|')
}

// snapshot — снимок значений с кешированием по флагу dirty
// (JS: snapshot(): если !dirty && lastSnapshot → вернуть кеш).
pub fn (mut b MetricBase) snapshot() []MetricBaseSnapshotValue {
	if !b.dirty && b.has_snapshot {
		return b.last_snapshot
	}
	b.last_snapshot = b.generate_snapshot()
	b.has_snapshot = true
	b.clear_dirty()
	return b.last_snapshot
}

// get_snapshot — синоним snapshot() (в задании порта упомянут как getSnapshot).
pub fn (mut b MetricBase) get_snapshot() []MetricBaseSnapshotValue {
	return b.snapshot()
}

// generate_snapshot — построить снимок из текущих значений
// (JS: абстрактный generateSnapshot()).
//
// Порядок в JS задаётся `Map` (порядок вставки), поэтому ключи берутся из
// `ordered_hashes()` — карта V порядок не хранит.
pub fn (b &MetricBase) generate_snapshot() []MetricBaseSnapshotValue {
	hashes := b.ordered_hashes()
	mut out := []MetricBaseSnapshotValue{cap: hashes.len}
	for hash in hashes {
		item := b.values[hash]
		out << MetricBaseSnapshotValue{
			value:     item.value
			labels:    item.labels.clone()
			timestamp: item.timestamp
			raw:       item.raw
			has_raw:   item.has_raw
		}
	}
	return out
}

// changed — метрика изменилась: поднять dirty и уведомить реестр
// (JS: changed(value, labels, timestamp)).
pub fn (mut b MetricBase) changed(value Dyn, labels map[string]Dyn, timestamp i64) {
	b.set_dirty()
	if cb := b.changed_cb {
		cb(b.name, value, labels, timestamp)
	}
}

// to_object — экспорт в POJO (JS: toObject()).
pub fn (mut b MetricBase) to_object() map[string]Dyn {
	return {
		'type':        Dyn(b.typ)
		'name':        Dyn(b.name)
		'description': Dyn(b.description)
		'labelNames':  Dyn(b.label_names)
		'unit':        Dyn(b.unit)
		'values':      Dyn(b.snapshot())
	}
}

// ---- обобщённые операции значения (в JS живут в подтипах) ----

// observe — записать значение по меткам (аналог histogram.observe для базы).
pub fn (mut b MetricBase) observe(value f64, labels map[string]Dyn, timestamp i64) MetricBaseValue {
	return b.set_value(value, labels, timestamp)
}

// set_value — установить значение (аналог gauge.set для базы).
pub fn (mut b MetricBase) set_value(value f64, labels map[string]Dyn, timestamp i64) MetricBaseValue {
	ts := metric_timestamp_or_now(timestamp)
	hash := b.hashing_labels(labels)

	if hash !in b.values {
		// Новый набор меток: как в gauge.set — создаём и всегда уведомляем.
		item := MetricBaseValue{
			value:     value
			labels:    metric_pick_labels(labels, b.label_names)
			timestamp: ts
		}
		b.update_rate(hash, value)
		b.values[hash] = item
		b.note_value(hash)
		b.changed(Dyn(value), labels, ts)
		return item
	}

	mut item := b.values[hash]
	// Существующий набор: если значение не изменилось — ничего не делаем
	// (JS gauge.set обновляет timestamp и уведомляет только при изменении).
	if !item.has_raw && item.value == value {
		return item
	}
	item.value = value
	item.timestamp = ts
	item.raw = Dyn(0)
	item.has_raw = false
	b.update_rate(hash, value)
	b.values[hash] = item
	b.changed(Dyn(value), labels, ts)
	return item
}

// metric_is_number — числовой ли `Dyn` (см. `metric_any_to_f64`).
pub fn metric_is_number(value Dyn) bool {
	return value is f64 || value is f32 || value is int || value is i64 || value is i32
		|| value is i16 || value is i8 || value is u64 || value is u32 || value is u16 || value is u8
}

// metric_raw_equal — сравнение нечисловых значений gauge без JSON-кодирования.
// Интерфейсное равенство сохраняет тип; контейнеры сравниваются рекурсивно.
fn metric_raw_map_equal(a map[string]Dyn, b map[string]Dyn) bool {
	if a.len != b.len {
		return false
	}
	for key, av in a {
		bv := b[key] or { return false }
		if !metric_raw_equal(av, bv) {
			return false
		}
	}
	return true
}

fn metric_raw_array_equal(a []Dyn, b []Dyn) bool {
	if a.len != b.len {
		return false
	}
	for i in 0 .. a.len {
		if !metric_raw_equal(a[i], b[i]) {
			return false
		}
	}
	return true
}

fn metric_raw_equal(a Dyn, b Dyn) bool {
	if a is map[string]Dyn {
		return b is map[string]Dyn && metric_raw_map_equal(a, b)
	}
	if a is []Dyn {
		return b is []Dyn && metric_raw_array_equal(a, b)
	}
	// Не используем `Dyn == Dyn`: V сравнивает весь интерфейс и для некоторых
	// типов пытается сгенерировать недопустимое сравнение C-структур.
	if a is string {
		return b is string && a == b
	}
	if a is bool {
		return b is bool && a == b
	}
	if a is int {
		return b is int && a == b
	}
	if a is i64 {
		return b is i64 && a == b
	}
	if a is i32 {
		return b is i32 && a == b
	}
	if a is i16 {
		return b is i16 && a == b
	}
	if a is i8 {
		return b is i8 && a == b
	}
	if a is u64 {
		return b is u64 && a == b
	}
	if a is u32 {
		return b is u32 && a == b
	}
	if a is u16 {
		return b is u16 && a == b
	}
	if a is u8 {
		return b is u8 && a == b
	}
	if a is f64 {
		return b is f64 && a == b
	}
	if a is f32 {
		return b is f32 && a == b
	}
	if a is []string {
		return b is []string && a == b
	}
	if a is []int {
		return b is []int && a == b
	}
	if a is []i64 {
		return b is []i64 && a == b
	}
	if a is []f64 {
		return b is []f64 && a == b
	}
	if a is []bool {
		return b is []bool && a == b
	}
	if a is NullValue {
		return b is NullValue
	}
	if a is MetricInfoNull {
		return b is MetricInfoNull
	}
	return false
}

// set_value_any — set со значением произвольного типа (JS `gauge.set`).
//
// Числовое значение уходит в `set_value`, нечисловое хранится в `raw`:
// в JS оно попадает в снимок без преобразования.
pub fn (mut b MetricBase) set_value_any(value Dyn, labels map[string]Dyn, timestamp i64) MetricBaseValue {
	if metric_is_number(value) {
		return b.set_value(metric_any_to_f64(value), labels, timestamp)
	}
	ts := metric_timestamp_or_now(timestamp)
	hash := b.hashing_labels(labels)

	if hash !in b.values {
		item := MetricBaseValue{
			value:     0.0
			labels:    metric_pick_labels(labels, b.label_names)
			timestamp: ts
			raw:       value
			has_raw:   true
		}
		// В JS rate-счётчик создаётся вместе с элементом (`item.rate =
		// new MetricRate(...)`), поэтому снимок gauge показывает `rate: 0`
		// даже у нечислового значения.
		b.update_rate(hash, 0.0)
		b.values[hash] = item
		b.note_value(hash)
		b.changed(value, labels, ts)
		return item
	}

	mut item := b.values[hash]
	if item.has_raw && metric_raw_equal(item.raw, value) {
		return item
	}
	item.value = 0.0
	item.raw = value
	item.has_raw = true
	item.timestamp = ts
	b.values[hash] = item
	b.changed(value, labels, ts)
	return item
}

// enable_rate — включить rate-счётчик (в JS: опция `rate: true` у gauge).
// После включения каждый set_value обновляет rate для своего набора меток.
pub fn (mut b MetricBase) enable_rate(min f64) {
	b.rate_enabled = true
	b.rate_min = min
}

// update_rate — внутреннее обновление rate-счётчика набора меток.
fn (mut b MetricBase) update_rate(hash string, value f64) {
	if !b.rate_enabled {
		return
	}
	if hash !in b.rates {
		b.rates[hash] = new_metric_rates(b.name, map[string]Dyn{}, b.rate_min, none)
	}
	mut rate := b.rates[hash]
	rate.update(value)
	b.rates[hash] = rate
}

// get_rate — текущий rate набора меток (запросов/минуту); none, если
// rate не включён или набор меток не наблюдался.
pub fn (b &MetricBase) get_rate(labels map[string]Dyn) ?f64 {
	hash := b.hashing_labels(labels)
	if hash !in b.rates {
		return none
	}
	rate := b.rates[hash]
	return rate.rate
}

// tick_rates — тик всех rate-счётчиков (в JS — setInterval внутри MetricRate).
pub fn (mut b MetricBase) tick_rates(now i64) {
	mut hashes := b.rates.keys()
	hashes.sort()
	for hash in hashes {
		mut rate := b.rates[hash]
		rate.tick_at(now)
		b.rates[hash] = rate
	}
}

// increment — увеличить значение (аналог counter.increment/gauge.increment).
pub fn (mut b MetricBase) increment(labels map[string]Dyn, value f64, timestamp i64) MetricBaseValue {
	cur := b.get(labels) or { MetricBaseValue{ value: 0.0 } }
	return b.set_value(cur.value + value, labels, timestamp)
}

// decrement — уменьшить значение (аналог gauge.decrement).
pub fn (mut b MetricBase) decrement(labels map[string]Dyn, value f64, timestamp i64) MetricBaseValue {
	cur := b.get(labels) or { MetricBaseValue{ value: 0.0 } }
	return b.set_value(cur.value - value, labels, timestamp)
}

// ---- helpers ----

// metric_timestamp_or_now — `timestamp == null ? Date.now() : timestamp`.
// В V отсутствие времени кодируется нулём.
fn metric_timestamp_or_now(timestamp i64) i64 {
	return if timestamp == 0 { time.now().unix_milli() } else { timestamp }
}

// metric_pick_labels — оставить только объявленные имена меток
// (JS: lodash.pick(labels, this.labelNames)).
fn metric_pick_labels(labels map[string]Dyn, names []string) map[string]Dyn {
	mut out := map[string]Dyn{}
	for name in names {
		if v := labels[name] {
			out[name] = v
		}
	}
	return out
}

// metric_label_part — одно значение метки в строку по правилам JS
// hashingLabels: число → как есть, строка → в кавычках, bool → 'true'/'false',
// всё остальное → ''.
fn metric_label_part(v Dyn) string {
	// Смарткасты вместо `as`: в V 0.5.2 `as` на interface-значениях
	// (особенно на массивах и картах) генерирует битый C.
	if v is string {
		return '"' + v + '"'
	}
	if v is bool {
		return if v { 'true' } else { 'false' }
	}
	if v is int {
		return '${v}'
	}
	if v is i64 {
		return '${v}'
	}
	if v is i32 {
		return '${v}'
	}
	if v is i16 {
		return '${v}'
	}
	if v is i8 {
		return '${v}'
	}
	if v is u64 {
		return '${v}'
	}
	if v is u32 {
		return '${v}'
	}
	if v is u16 {
		return '${v}'
	}
	if v is u8 {
		return '${v}'
	}
	if v is f64 {
		return metric_number_str(v)
	}
	if v is f32 {
		return metric_number_str(f64(v))
	}
	return ''
}

// metric_number_str — число в строку как JS `String(number)`:
// целые без '.0', дробные — как есть.
fn metric_number_str(f f64) string {
	if f == math.trunc(f) && math.abs(f) < 1e15 {
		return '${i64(f)}'
	}
	return '${f}'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MetricBaseValue) str() string {
	return 'MetricBaseValue'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MetricBaseSnapshotValue) str() string {
	return 'MetricBaseSnapshotValue'
}
