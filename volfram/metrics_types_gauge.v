module volfram

// Порт `src/metrics/types/gauge.js` из MoleculerJS v0.15.2.
//
// `GaugeMetric` — метрика «текущее значение»: `set`, `increment`, `decrement`,
// сброс одного набора меток и всех сразу, снимок с ключом набора меток и
// необязательный rate-счётчик (запросов/минуту).
//
// В V наследования нет, поэтому `MetricGauge` встраивает `MetricBase`
// (см. `metrics_types_base.v`): оттуда приходят `values`, `rates`, `dirty`,
// `hashing_labels`, `changed`, `set_value`, `enable_rate`, `tick_rates` и т.д.
// Своё у gauge — только специфичные для JS-класса операции и кеш снимка
// (снимок gauge содержит `key` и `rate`, поэтому база его не подменяет).
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * `rate` из `opts` включается сразу в конструкторе (`enable_rate(1.0)`) —
//     в JS это флаг `this.rate`, а объект `MetricRate` создаётся лениво на
//     каждый набор меток; здесь rate-счётчики лежат в `MetricBase.rates` по
//     тому же хешу меток;
//   * `set`/`increment`/`decrement` возвращают `MetricBaseValue` (в JS —
//     элемент `values` вместе с `rate`); rate доступен через `get_rate()`;
//   * `resetAll` в JS не трогает rate-счётчики — здесь тоже (в отличие от
//     обобщённого `MetricBase.reset_all`);
//   * `changed(null, null, timestamp)` из `resetAll` выражен как
//     `changed(Dyn(0.0), {}, timestamp)`: в V у `Dyn` нет `nil`, а `0` —
//     нейтральное значение для gauge (так же поступает `MetricBase.clear`);
//   * добавлены `get_all` (в JS метода нет; алиас `snapshot`) и `set_any`
//     (для `MetricRegistryAPI`, см. `metrics_commons.v`).

// MetricGaugeSnapshotValue — элемент снимка (JS: GaugeMetricSnapshot).
// `has_rate`/`rate` появляются только при включённом rate (в JS — поле
// `rate` есть не у каждого элемента).
pub struct MetricGaugeSnapshotValue {
pub mut:
	key       string
	value     f64
	labels    map[string]Dyn
	timestamp i64
	has_rate  bool
	rate      f64
	// raw/has_raw — нечисловое значение (JS `gauge.set` кладёт любое).
	raw     Dyn
	has_raw bool
}

// MetricGaugeOptions — опции gauge: `BaseMetricOptions` + `rate`
// (JS: GaugeMetricOptions extends BaseMetricOptions).
pub struct MetricGaugeOptions {
	MetricBaseOptions
pub mut:
	rate bool
}

// MetricGauge — gauge-метрика (JS: class GaugeMetric extends BaseMetric).
pub struct MetricGauge {
	MetricBase
pub mut:
	gauge_snapshot     []MetricGaugeSnapshotValue
	has_gauge_snapshot bool
}

// new_metric_gauge — конструктор `new GaugeMetric(opts, registry)`.
// Второй аргумент JS (registry) заменён колбэком `changed_cb` в базе.
pub fn new_metric_gauge(opts MetricGaugeOptions) MetricGauge {
	mut g := MetricGauge{
		MetricBase:         new_metric_base(opts.MetricBaseOptions)
		gauge_snapshot:     []MetricGaugeSnapshotValue{}
		has_gauge_snapshot: false
	}
	// JS: this.type = METRIC.TYPE_GAUGE — тип всегда gauge, что бы ни лежало
	// в opts.type.
	g.MetricBase.typ = metric_type_gauge
	// JS: this.rate = opts.rate.
	if opts.rate {
		g.enable_rate(1.0)
	}
	return g
}

// set — установить значение (JS: set(value, labels, timestamp)).
//
// Существующий набор меток обновляется только при изменении значения (иначе
// timestamp и rate не трогаются); новый — создаётся и всегда уведомляет
// реестр. Это же поведение даёт `MetricBase.set_value`.
pub fn (mut g MetricGauge) set(value f64, labels map[string]Dyn, timestamp i64) MetricBaseValue {
	return g.set_value(value, labels, timestamp)
}

// increment — увеличить значение (JS: increment(labels, value, timestamp)).
// В JS `value == null` означает +1; в V вызывающий передаёт `1.0` сам.
pub fn (mut g MetricGauge) increment(labels map[string]Dyn, value f64, timestamp i64) MetricBaseValue {
	return g.MetricBase.increment(labels, value, timestamp)
}

// decrement — уменьшить значение (JS: decrement(labels, value, timestamp)).
// В JS `value == null` означает -1; в V вызывающий передаёт `1.0` сам.
pub fn (mut g MetricGauge) decrement(labels map[string]Dyn, value f64, timestamp i64) MetricBaseValue {
	return g.MetricBase.decrement(labels, value, timestamp)
}

// reset — сбросить набор меток в 0 (JS: reset(labels, timestamp) → set(0, ...)).
// В отличие от `MetricBase.reset`, идёт через `set`, поэтому сброс уже
// нулевого значения не обновляет timestamp и не уведомляет реестр.
pub fn (mut g MetricGauge) reset(labels map[string]Dyn, timestamp i64) MetricBaseValue {
	return g.set(0.0, labels, timestamp)
}

// reset_all — сбросить все значения (JS: resetAll(timestamp)).
//
// Все наборы получают 0 и общий timestamp, реестр уведомляется один раз.
// Rate-счётчики, как и в JS, не сбрасываются.
pub fn (mut g MetricGauge) reset_all(timestamp i64) {
	ts := metric_timestamp_or_now(timestamp)
	mut hashes := g.MetricBase.values.keys()
	hashes.sort()
	for hash in hashes {
		mut item := g.MetricBase.values[hash]
		item.value = 0.0
		item.timestamp = ts
		item.raw = Dyn(0)
		item.has_raw = false
		g.MetricBase.values[hash] = item
	}
	// JS: this.changed(null, null, timestamp).
	g.changed(Dyn(0.0), map[string]Dyn{}, ts)
}

// clear — удалить все наборы меток (JS: BaseMetric.clear()).
// В JS rate-объекты живут внутри элементов, поэтому исчезают вместе с ними;
// здесь они лежат отдельно — чистим и карту rate-счётчиков.
pub fn (mut g MetricGauge) clear() {
	g.MetricBase.values = map[string]MetricBaseValue{}
	g.MetricBase.value_order = []string{}
	g.MetricBase.value_order_set = map[string]bool{}
	g.MetricBase.value_order_scanned = 0
	g.MetricBase.rates = map[string]MetricRates{}
	g.changed(Dyn(0.0), map[string]Dyn{}, 0)
}

// get — значение по меткам; none, если набора ещё нет (JS: get(labels)).
pub fn (g &MetricGauge) get(labels map[string]Dyn) ?MetricBaseValue {
	return g.MetricBase.get(labels)
}

// has — есть ли значение для набора меток (расширение порта).
pub fn (g &MetricGauge) has(labels map[string]Dyn) bool {
	return g.MetricBase.has(labels)
}

// get_all — снимок всех значений (в JS метода нет; алиас `snapshot`).
pub fn (mut g MetricGauge) get_all() []MetricGaugeSnapshotValue {
	return g.snapshot()
}

// snapshot — снимок с кешированием по флагу dirty (JS: snapshot()).
pub fn (mut g MetricGauge) snapshot() []MetricGaugeSnapshotValue {
	if !g.dirty && g.has_gauge_snapshot {
		return g.gauge_snapshot
	}
	g.gauge_snapshot = g.generate_snapshot()
	g.has_gauge_snapshot = true
	g.clear_dirty()
	return g.gauge_snapshot
}

// generate_snapshot — снимок из текущих значений (JS: generateSnapshot()).
//
// Порядок в JS задаётся `Map` (порядок вставки), поэтому ключи берутся из
// `ordered_hashes()` — карта V порядок не хранит.
pub fn (g &MetricGauge) generate_snapshot() []MetricGaugeSnapshotValue {
	hashes := g.MetricBase.ordered_hashes()
	mut out := []MetricGaugeSnapshotValue{cap: hashes.len}
	for hash in hashes {
		item := g.MetricBase.values[hash]
		mut sv := MetricGaugeSnapshotValue{
			key:       hash
			value:     item.value
			labels:    item.labels.clone()
			timestamp: item.timestamp
			raw:       item.raw
			has_raw:   item.has_raw
		}
		if hash in g.MetricBase.rates {
			rate := g.MetricBase.rates[hash]
			sv.has_rate = true
			sv.rate = rate.rate
		}
		out << sv
	}
	return out
}

// to_object — экспорт в POJO (JS: BaseMetric.toObject() с полиморфным
// `this.snapshot()`, то есть со снимком gauge).
pub fn (mut g MetricGauge) to_object() map[string]Dyn {
	return {
		'type':        Dyn(g.typ)
		'name':        Dyn(g.name)
		'description': Dyn(g.description)
		'labelNames':  Dyn(g.label_names)
		'unit':        Dyn(g.unit)
		'values':      Dyn(g.snapshot())
	}
}

// set_any — установить значение из `Dyn` (нужно для `MetricHandle`:
// `register_gauge(...).set_any(...)` в `register_common_metrics`).
// Числа приводятся к f64; нечисловое значение даёт 0 (см. `metric_any_to_f64`).
pub fn (mut g MetricGauge) set_any(value Dyn, labels map[string]Dyn, timestamp i64) MetricBaseValue {
	return g.MetricBase.set_value_any(value, labels, timestamp)
}

// metric_any_to_f64 — значение `Dyn` в f64 для числовых метрик.
// Строки разбираются как число (`'1.5'.f64()`), всё остальное — 0.
pub fn metric_any_to_f64(value Dyn) f64 {
	if value is f64 {
		return value
	}
	if value is f32 {
		return f64(value)
	}
	if value is int {
		return f64(value)
	}
	if value is i64 {
		return f64(value)
	}
	if value is i32 {
		return f64(value)
	}
	if value is i16 {
		return f64(value)
	}
	if value is i8 {
		return f64(value)
	}
	if value is u64 {
		return f64(value)
	}
	if value is u32 {
		return f64(value)
	}
	if value is u16 {
		return f64(value)
	}
	if value is u8 {
		return f64(value)
	}
	if value is string {
		return value.f64()
	}
	return 0.0
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MetricGaugeSnapshotValue) str() string {
	return 'MetricGaugeSnapshotValue'
}
