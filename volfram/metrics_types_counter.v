module volfram

// Порт `src/metrics/types/counter.js` из MoleculerJS v0.15.2.
//
// `CounterMetric` — монотонно растущая метрика. В JS она наследует
// `GaugeMetric`, поэтому получает `set/get/increment/reset/resetAll/snapshot`
// и необязательный rate, а своего добавляет только тип (`counter`) и запрет
// `decrement` (`throw new Error("Counter can't be decreased.")`).
//
// В V наследования нет, поэтому `MetricCounter` встраивает `MetricBase`
// (см. `metrics_types_base.v`): оттуда приходят `values`, `rates`, `dirty`,
// `hashing_labels`, `changed`, `set_value`, `increment`, `enable_rate`.
// Gauge-совместимые операции (`set`, `reset`, `reset_all`, `snapshot` с ключом
// набора меток и rate) повторены здесь с тем же поведением, что в
// `metrics_types_gauge.v`.
//
// Отличия от оригинала:
//   * `decrement` не бросает исключение, а возвращает `IError`
//     (`moleculer_error("Counter can't be decreased.", 500, …)`) — в V throw
//     заменён значением ошибки;
//   * конструктор принимает `MetricBaseOptions` (контракт порта), поэтому
//     rate включается не опцией `rate: true` из GaugeMetricOptions, а вызовом
//     унаследованного `enable_rate(min)`;
//   * `set`/`increment`/`reset` возвращают `MetricBaseValue` (в JS — элемент
//     `values`); rate доступен через `get_rate()`;
//   * `resetAll` в JS уведомляет реестр без значения и меток; здесь —
//     `changed(Dyn(0.0), {}, ts)` (у `Dyn` в V нет `nil`);
//   * добавлены `get_all` (алиас `snapshot`), `has` и `set_any` (для
//     `MetricHandle` из `metrics_commons.v`).

// MetricCounterSnapshotValue — элемент снимка (JS: GaugeMetricSnapshot,
// унаследованный counter'ом). `has_rate`/`rate` появляются только при
// включённом rate.
pub struct MetricCounterSnapshotValue {
pub mut:
	key       string
	value     f64
	labels    map[string]Dyn
	timestamp i64
	has_rate  bool
	rate      f64
}

// MetricCounter — counter-метрика (JS: class CounterMetric extends GaugeMetric).
pub struct MetricCounter {
	MetricBase
pub mut:
	counter_snapshot     []MetricCounterSnapshotValue
	has_counter_snapshot bool
}

// new_metric_counter — конструктор `new CounterMetric(opts, registry)`.
// Второй аргумент JS (registry) заменён колбэком `changed_cb` в базе.
pub fn new_metric_counter(opts MetricBaseOptions) MetricCounter {
	mut c := MetricCounter{
		MetricBase:           new_metric_base(opts)
		counter_snapshot:     []MetricCounterSnapshotValue{}
		has_counter_snapshot: false
	}
	// JS: this.type = METRIC.TYPE_COUNTER — тип всегда counter, что бы ни
	// лежало в opts.type.
	c.MetricBase.typ = metric_type_counter
	return c
}

// set — установить значение (JS: GaugeMetric.set(value, labels, timestamp)).
//
// Существующий набор меток обновляется только при изменении значения;
// новый — создаётся и всегда уведомляет реестр.
pub fn (mut c MetricCounter) set(value f64, labels map[string]Dyn, timestamp i64) MetricBaseValue {
	return c.set_value(value, labels, timestamp)
}

// increment — увеличить значение (JS: GaugeMetric.increment(labels, value, ts)).
// В JS `value == null` означает +1; в V вызывающий передаёт `1.0` сам.
pub fn (mut c MetricCounter) increment(labels map[string]Dyn, value f64, timestamp i64) MetricBaseValue {
	return c.MetricBase.increment(labels, value, timestamp)
}

// decrement — в JS всегда бросает `Error("Counter can't be decreased.")`;
// в V возвращает ошибку `IError`.
pub fn (mut c MetricCounter) decrement(labels map[string]Dyn, value f64, timestamp i64) IError {
	return IError(moleculer_error("Counter can't be decreased.", 500, 'COUNTER_DECREMENT',
		map[string]Dyn{}))
}

// reset — сбросить набор меток в 0 (JS: reset → set(0, labels, timestamp)).
// Через `set`, поэтому сброс уже нулевого значения не обновляет timestamp
// и не уведомляет реестр (как в gauge).
pub fn (mut c MetricCounter) reset(labels map[string]Dyn, timestamp i64) MetricBaseValue {
	return c.set(0.0, labels, timestamp)
}

// reset_all — сбросить все значения (JS: resetAll(timestamp)).
//
// Все наборы получают 0 и общий timestamp, реестр уведомляется один раз.
// Rate-счётчики, как и в JS, не сбрасываются.
pub fn (mut c MetricCounter) reset_all(timestamp i64) {
	ts := metric_timestamp_or_now(timestamp)
	mut hashes := c.MetricBase.values.keys()
	hashes.sort()
	for hash in hashes {
		mut item := c.MetricBase.values[hash]
		item.value = 0.0
		item.timestamp = ts
		c.MetricBase.values[hash] = item
	}
	// JS: this.changed(null, null, timestamp).
	c.changed(Dyn(0.0), map[string]Dyn{}, ts)
}

// clear — удалить все наборы меток (JS: BaseMetric.clear()).
// Rate-объекты в JS живут внутри элементов, поэтому чистим и карту rate.
pub fn (mut c MetricCounter) clear() {
	c.MetricBase.values = map[string]MetricBaseValue{}
	c.MetricBase.value_order = []string{}
	c.MetricBase.rates = map[string]MetricRates{}
	c.changed(Dyn(0.0), map[string]Dyn{}, 0)
}

// get — значение по меткам; none, если набора ещё нет (JS: get(labels)).
pub fn (c &MetricCounter) get(labels map[string]Dyn) ?MetricBaseValue {
	return c.MetricBase.get(labels)
}

// has — есть ли значение для набора меток (расширение порта).
pub fn (c &MetricCounter) has(labels map[string]Dyn) bool {
	return c.MetricBase.has(labels)
}

// get_all — снимок всех значений (в JS метода нет; алиас `snapshot`).
pub fn (mut c MetricCounter) get_all() []MetricCounterSnapshotValue {
	return c.snapshot()
}

// snapshot — снимок с кешированием по флагу dirty (JS: snapshot()).
pub fn (mut c MetricCounter) snapshot() []MetricCounterSnapshotValue {
	if !c.dirty && c.has_counter_snapshot {
		return c.counter_snapshot
	}
	c.counter_snapshot = c.generate_snapshot()
	c.has_counter_snapshot = true
	c.clear_dirty()
	return c.counter_snapshot
}

// generate_snapshot — снимок из текущих значений (JS: generateSnapshot()).
//
// Порядок в JS задаётся `Map` (порядок вставки), поэтому ключи берутся из
// `ordered_hashes()` — карта V порядок не хранит.
pub fn (c &MetricCounter) generate_snapshot() []MetricCounterSnapshotValue {
	hashes := c.MetricBase.ordered_hashes()
	mut out := []MetricCounterSnapshotValue{cap: hashes.len}
	for hash in hashes {
		item := c.MetricBase.values[hash]
		mut sv := MetricCounterSnapshotValue{
			key:       hash
			value:     item.value
			labels:    item.labels.clone()
			timestamp: item.timestamp
		}
		if hash in c.MetricBase.rates {
			sv.has_rate = true
			sv.rate = c.MetricBase.rates[hash].rate
		}
		out << sv
	}
	return out
}

// to_object — экспорт в POJO (JS: BaseMetric.toObject() с полиморфным
// `this.snapshot()`, то есть со снимком counter'а).
pub fn (mut c MetricCounter) to_object() map[string]Dyn {
	return {
		'type':        Dyn(c.typ)
		'name':        Dyn(c.name)
		'description': Dyn(c.description)
		'labelNames':  Dyn(c.label_names)
		'unit':        Dyn(c.unit)
		'values':      Dyn(c.snapshot())
	}
}

// set_any — установить значение из `Dyn` (нужно для `MetricHandle`:
// `register_counter(...).set_any(...)` в `register_common_metrics`).
// Числа приводятся к f64; нечисловое значение даёт 0 (`metric_any_to_f64`).
pub fn (mut c MetricCounter) set_any(value Dyn, labels map[string]Dyn, timestamp i64) {
	c.set(metric_any_to_f64(value), labels, timestamp)
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MetricCounterSnapshotValue) str() string {
	return 'MetricCounterSnapshotValue'
}
