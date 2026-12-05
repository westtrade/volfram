// Резолверы группы `metrics/` для дифференциального проигрывателя: те же
// вызовы, что записаны из MoleculerJS 0.15.2, прогоняются через порт `volfram`
// и сравниваются по канонической сериализации.
//
// Главная особенность группы — состояние. Почти каждый метод метрики читает
// или меняет поля экземпляра (`values`, `dirty`, `lastSnapshot`, `labelNames`),
// а реестр — карту `store`. Захват (`scripts/parity/recorder.js`) пишет снимок
// получателя в `self`, поэтому состояние здесь восстанавливается из него:
// `met_*_from_self` собирают структуру порта с теми же значениями, а метод
// вызывается на ней. Единственное, что восстановить нельзя, — `store` реестра:
// его значения это экземпляры классов, и `encode` кладёт имя поля в
// `self_omitted`. Поэтому операции, которым нужен непустой `store`
// (`list`, `getMetric`, `hasMetric` на включённом реестре), расходятся
// осознанно.
//
// Модули `metrics/index.js` и `metrics/types/index.js` — реэкспорты: те же
// классы записаны под короткими именами (`Base#setDirty` вместо
// `BaseMetric#setDirty`). `met_op` приводит имя операции к каноническому, чтобы
// одна ветка `match` обслуживала оба модуля.
module main

import os
import volfram

// group_metrics_mods — модули группы. Строка обязана быть одной строкой:
// `scripts/parity/build_impls.py` читает объявление построчно.
const group_metrics_mods = ['metrics/commons.js', 'metrics/index.js', 'metrics/rates.js', 'metrics/registry.js', 'metrics/reporters/base.js', 'metrics/reporters/console.js', 'metrics/reporters/csv.js', 'metrics/reporters/datadog.js', 'metrics/reporters/event.js', 'metrics/reporters/index.js', 'metrics/reporters/prometheus.js', 'metrics/reporters/statsd.js', 'metrics/types/base.js', 'metrics/types/counter.js', 'metrics/types/gauge.js', 'metrics/types/histogram.js', 'metrics/types/index.js', 'metrics/types/info.js']

// ---------------------------------------------------------------------------
// Разбор аргументов и снимка `self`
// ---------------------------------------------------------------------------

// met_obj — объект как карта; всё остальное (`undefined`, `null`) — пустая.
fn met_obj(v volfram.Dyn) map[string]volfram.Dyn {
	if v is map[string]volfram.Dyn {
		return v
	}
	return map[string]volfram.Dyn{}
}

// met_list — массив; всё остальное — пустой.
fn met_list(v volfram.Dyn) []volfram.Dyn {
	if v is []volfram.Dyn {
		return v
	}
	return []volfram.Dyn{}
}

// met_num — число (`f64`/`int`/`i64`) или none.
fn met_num(v volfram.Dyn) ?f64 {
	if v is f64 {
		return v
	}
	if v is int {
		return f64(v)
	}
	if v is i64 {
		return f64(v)
	}
	return none
}

// met_str — строка; `undefined`/`null` и прочее дают пустую.
fn met_str(v volfram.Dyn) string {
	if v is string {
		return v
	}
	return ''
}

// met_bool — булево поле снимка; отсутствующее даёт `def`.
fn met_bool(v volfram.Dyn, def bool) bool {
	if v is bool {
		return v
	}
	return def
}

// met_int — целое поле снимка.
fn met_int(v volfram.Dyn, def i64) i64 {
	if n := met_num(v) {
		return i64(n)
	}
	return def
}

// met_field — поле снимка; отсутствующее — `undefined`.
fn met_field(m map[string]volfram.Dyn, key string) volfram.Dyn {
	if v := m[key] {
		return v
	}
	return Undef{}
}

// met_is_map — лежит ли в `Dyn` карта.
//
// Отдельная функция нужна из-за дефекта cgen: `if v is map[string]Dyn { f(v) }`
// передаёт в `f` смарткаст-тип (`map`), а `f` ждёт `Dyn` — cc падает с
// `incompatible type for argument 1`.
fn met_is_map(v volfram.Dyn) bool {
	return v is map[string]volfram.Dyn
}

// met_labels — метки вызова: объект как карта, `undefined`/`null` — пустая.
fn met_labels(v volfram.Dyn) map[string]volfram.Dyn {
	return met_obj(v)
}

// met_undefined — JS `undefined` в форме порта.
fn met_undefined() volfram.Dyn {
	return Undef{}
}

// met_null — JS `null` в форме порта.
fn met_null() volfram.Dyn {
	return volfram.Dyn(volfram.null_value())
}

// met_str_list — массив строк (`labelNames`, `types`, `includes`).
fn met_str_list(v volfram.Dyn) []string {
	mut out := []string{}
	for item in met_list(v) {
		if item is string {
			out << item
		}
	}
	return out
}

// met_opt_str_list — список строк из опции, которая может быть и строкой.
fn met_opt_str_list(v volfram.Dyn) []string {
	if v is string {
		return [v]
	}
	return met_str_list(v)
}

// met_op — каноническое имя операции.
//
// `metrics/index.js` и `metrics/types/index.js` реэкспортируют классы под
// короткими именами, поэтому `Base#setDirty` и `BaseMetric#setDirty` — одна и
// та же операция порта. Приведение здесь, а не в каждой ветке `match`, чтобы
// `dispatch` оставался плоским.
fn met_op(op string) string {
	if !op.contains('#') {
		return op
	}
	parts := op.split('#')
	class := parts[0]
	name := parts[1]
	// `Base` — это и базовая метрика (`BaseMetric`), и базовый репортёр
	// (`MetricBaseReporter`); реэкспорты `metrics/types/index.js` и
	// `metrics/reporters/index.js` используют одно и то же короткое имя,
	// поэтому класс уточняется по имени метода.
	canon := match class {
		'Base' {
			// `clearDirty`/`markDirty`/`isDirty` есть у обоих классов, но в
			// захвате они приходят только у метрик — их относим к `BaseMetric`.
			if name in ['matchMetricName', 'formatMetricName', 'formatLabelName', 'processMetrics',
				'generateMetricsPayload', 'metricChanged', 'init', 'stop', 'send'] {
				'MetricBaseReporter'
			} else {
				'BaseMetric'
			}
		}
		'Gauge' { 'GaugeMetric' }
		'Counter' { 'CounterMetric' }
		'Info' { 'InfoMetric' }
		'Histogram' { 'HistogramMetric' }
		'HistrogramMetric' { 'HistogramMetric' } // опечатка в реэкспорте metrics/index.js
		'BaseReporter', 'MetricBaseReporter' { 'MetricBaseReporter' }
		'Console' { 'ConsoleReporter' }
		'CSV' { 'CSVReporter' }
		'Datadog' { 'DatadogReporter' }
		'Event' { 'EventReporter' }
		'Prometheus' { 'PrometheusReporter' }
		'StatsD' { 'StatsDReporter' }
		else { class }
	}
	return '${canon}#${name}'
}

// ---------------------------------------------------------------------------
// Состояние метрики из `self`
// ---------------------------------------------------------------------------

// met_base_options — базовые опции из снимка метрики.
fn met_base_options(self map[string]volfram.Dyn) volfram.MetricBaseOptions {
	return volfram.MetricBaseOptions{
		typ:         met_str(met_field(self, 'type'))
		name:        met_str(met_field(self, 'name'))
		description: met_str(met_field(self, 'description'))
		label_names: met_str_list(met_field(self, 'labelNames'))
		unit:        met_str(met_field(self, 'unit'))
		aggregator:  met_str(met_field(self, 'aggregator'))
	}
}

// met_i64_map_dyn — `map[string]i64` → `map[string]Dyn`.
//
// Прямой каст `Dyn(map[string]i64)` V не принимает: `Dyn` — sum type, и
// числовая карта упаковывается в `?Dyn`, что печатается как `[?Dyn({...})]`.
fn met_i64_map_dyn(m map[string]i64) map[string]volfram.Dyn {
	mut out := map[string]volfram.Dyn{}
	for key, value in m {
		out[key] = volfram.Dyn(value)
	}
	return out
}

// met_f64_map_dyn — `map[string]f64` → `map[string]Dyn`.
fn met_f64_map_dyn(m map[string]f64) map[string]volfram.Dyn {
	mut out := map[string]volfram.Dyn{}
	for key, value in m {
		out[key] = volfram.Dyn(value)
	}
	return out
}

// met_f64_dyn_list — `[]f64` → `[]Dyn` (прямой каст даёт `?Dyn`).
fn met_f64_dyn_list(items []f64) []volfram.Dyn {
	mut out := []volfram.Dyn{cap: items.len}
	for item in items {
		out << volfram.Dyn(item)
	}
	return out
}

// met_f64_list — массив чисел (`buckets`, `quantiles`).
fn met_f64_list(v volfram.Dyn) []f64 {
	mut out := []f64{}
	for item in met_list(v) {
		if n := met_num(item) {
			out << n
		}
	}
	return out
}

// met_quantile_window_from_dyn — окно квантилей из снимка инстанса.
//
// В JS окно (`TimeWindowQuantiles`) живёт внутри значения и держит
// наблюдения в кольцевом буфере; `toObject()` его не отдаёт, поэтому
// захват кодирует собственные поля окна отдельным маркером
// (`scripts/parity/recorder.js`, ветка `TimeWindowQuantiles`).
fn met_quantile_window_from_dyn(v volfram.Dyn) ?volfram.MetricTimeWindowQuantiles {
	if v is Undef {
		return none
	}
	m := met_obj(v)
	if m.len == 0 {
		return none
	}
	quantiles := met_f64_list(met_field(m, 'quantiles'))
	age_buckets := met_int(met_field(m, 'ageBuckets'), 10)
	max_age := met_num(met_field(m, 'maxAgeSeconds')) or { 60 }
	mut q := volfram.new_metric_time_window_quantiles(quantiles, max_age, age_buckets)
	ring := met_field(m, 'ringBuckets')
	if ring is []volfram.Dyn {
		mut buckets := []volfram.MetricQuantileBucket{cap: ring.len}
		for item in ring {
			bm := met_obj(item)
			mut b := volfram.MetricQuantileBucket{
				count: i64(met_int(met_field(bm, 'count'), 0))
			}
			for s in met_f64_list(met_field(bm, 'samples')) {
				b.samples << s
			}
			buckets << b
		}
		if buckets.len > 0 {
			q.ring_buckets = buckets
			q.age_buckets = buckets.len
			// `-1` — законное состояние ДО первой ротации: конструктор JS
			// ставит его и сразу вызывает `rotate()`, но в снимке середины
			// работы значение уже сдвинуто. Восстанавливаем как есть, иначе
			// `rotate()` уходит на шаг вперёд.
			q.current_bucket = met_int(met_field(m, 'currentBucket'), 0)
			if q.current_bucket < -1 || q.current_bucket >= buckets.len {
				q.current_bucket = 0
			}
		}
	}
	q.dirty = true
	q.has_snapshot = false
	return q
}

// met_histogram_value_from_dyn — элемент `values` гистограммы.
fn met_histogram_value_from_dyn(v volfram.Dyn) volfram.MetricHistogramValue {
	m := met_obj(v)
	mut bucket_values := map[string]i64{}
	for key, item in met_obj(met_field(m, 'bucketValues')) {
		bucket_values[key] = i64(met_int(item, 0))
	}
	last := met_field(m, 'lastValue')
	mut out := volfram.MetricHistogramValue{
		labels:        met_labels(met_field(m, 'labels'))
		count:         i64(met_int(met_field(m, 'count'), 0))
		sum:           met_num(met_field(m, 'sum')) or { 0 }
		has_last_value: last !is Undef && last !is volfram.NullValue
		timestamp:     met_int(met_field(m, 'timestamp'), 0)
		bucket_values: bucket_values
		has_buckets:   bucket_values.len > 0
	}
	if out.has_last_value {
		out.last_value = met_num(last) or { 0 }
	}
	if qv := met_quantile_window_from_dyn(met_field(m, 'quantileValues')) {
		out.quantile_values = qv
		out.has_quantiles = true
	}
	// `rate` — объект модуля `metrics/rates` (`{rate, ...}`); в снимок идёт
	// только число (`if (item.rate) snapshot.rate = item.rate.rate`,
	// references/moleculer/src/metrics/types/histogram.js:183-184).
	if r := met_num(met_field(met_obj(met_field(m, 'rate')), 'rate')) {
		out.rate = r
		out.has_rate = true
	}
	return out
}

// met_value_from_dyn — элемент `values` (JS `{value, labels, timestamp}`).
fn met_value_from_dyn(v volfram.Dyn) volfram.MetricBaseValue {
	m := met_obj(v)
	raw := met_field(m, 'value')
	mut out := volfram.MetricBaseValue{
		value:     met_num(raw) or { 0 }
		labels:    met_labels(met_field(m, 'labels'))
		timestamp: met_int(met_field(m, 'timestamp'), 0)
	}
	// В JS gauge хранит значение любого типа (объект, строка, null).
	if met_num(raw) == none {
		out.raw = raw
		out.has_raw = true
	}
	return out
}

// met_snapshot_value_from_dyn — элемент `lastSnapshot`.
fn met_snapshot_value_from_dyn(v volfram.Dyn) volfram.MetricBaseSnapshotValue {
	m := met_obj(v)
	raw := met_field(m, 'value')
	mut out := volfram.MetricBaseSnapshotValue{
		value:     met_num(raw) or { 0 }
		labels:    met_labels(met_field(m, 'labels'))
		timestamp: met_int(met_field(m, 'timestamp'), 0)
	}
	if met_num(raw) == none {
		out.raw = raw
		out.has_raw = true
	}
	return out
}

// met_fill_base — перенести в `MetricBase` состояние из снимка.
//
// `new_metric_base` даёт значения по умолчанию (в том числе `dirty = true`),
// поэтому все наблюдаемые поля перезаписываются явно.
fn met_fill_base(mut b volfram.MetricBase, self map[string]volfram.Dyn) {
	b.typ = met_str(met_field(self, 'type'))
	b.name = met_str(met_field(self, 'name'))
	b.description = met_str(met_field(self, 'description'))
	b.label_names = met_str_list(met_field(self, 'labelNames'))
	b.unit = met_str(met_field(self, 'unit'))
	b.aggregator = met_str(met_field(self, 'aggregator'))
	b.dirty = met_bool(met_field(self, 'dirty'), true)
	ls := met_field(self, 'lastSnapshot')
	if ls is []volfram.Dyn {
		mut snapshot := []volfram.MetricBaseSnapshotValue{cap: ls.len}
		for item in ls {
			snapshot << met_snapshot_value_from_dyn(item)
		}
		b.last_snapshot = snapshot
		b.has_snapshot = true
	}
	mut values := map[string]volfram.MetricBaseValue{}
	for key, item in met_obj(met_field(self, 'values')) {
		// В `values` спеки кладут литерал (`item.values.set(hash, 12345)` в
		// `references/moleculer/test/unit/metrics/types/base.spec.js:142`), а
		// `met_value_from_dyn` ждёт объект значения: без этой ветки литерал
		// превращался в «не задано», и `get` отдавал `undefined`.
		mut mv := met_value_from_dyn(item)
		// Литерал — любое значение без полей элемента (`12345`,
		// `{action: "posts"}`): в JS `item.value` тогда сам литерал.
		if !met_is_value_object(met_obj(item)) {
			mv.raw = item
			mv.has_raw = true
		}
		values[key] = mv
		b.note_value(key)
	}
	b.values = values
	// Rate-счётчики в JS живут внутри элементов (`item.rate`), а в порте —
	// в `MetricBase.rates`. Снимок уже содержит вычисленную скорость, но
	// при восстановлении она не пересчитывается (зависит от часов), поэтому
	// переносим её как есть.
	mut rates := map[string]volfram.MetricRates{}
	for key, item in met_obj(met_field(self, 'values')) {
		im := met_obj(item)
		if rv := met_num(met_field(im, 'rate')) {
			mut r := volfram.new_metric_rates(key, met_labels(met_field(im, 'labels')), 1, none)
			r.rate = rv
			r.last_value = met_num(met_field(im, 'lastValue')) or { 0 }
			r.last_tick_time = met_int(met_field(im, 'timestamp'), 0)
			rates[key] = r
		}
	}
	if rates.len > 0 {
		b.rates = rates
		b.rate_enabled = true
	}
}



// met_rates_from_self — `MetricRates` с состоянием из снимка получателя.
fn met_rates_from_self(self volfram.Dyn) volfram.MetricRates {
	m := met_obj(self)
	mut r := volfram.new_metric_rates('', met_labels(met_field(m, 'labels')),
		met_num(met_field(m, 'min')) or { 1 }, none)
	r.rate = met_num(met_field(m, 'rate')) or { 0 }
	r.last_value = met_num(met_field(m, 'lastValue')) or { 0 }
	r.last_tick_time = met_int(met_field(m, 'lastTickTime'), 0)
	if v := met_num(met_field(m, 'value')) {
		r.value = v
		r.has_value = true
	}
	return r
}


// met_report_item_from_dyn — метрика в форме `registry.list()` (JS) → структура репортёра.
fn met_report_item_from_dyn(v volfram.Dyn) volfram.MetricReportItem {
	m := met_obj(v)
	mut item := volfram.MetricReportItem{
		name:        met_str(met_field(m, 'name'))
		typ:         met_str(met_field(m, 'type'))
		description: met_str(met_field(m, 'description'))
		unit:        met_str(met_field(m, 'unit'))
		label_names: met_str_list(met_field(m, 'labelNames'))
	}
	vals := met_field(m, 'values')
	if vals is []volfram.Dyn {
		for x in vals {
			item.values << met_report_value_from_dyn(x)
		}
	}
	return item
}

// met_report_value_from_dyn — значение метрики (`values[i]`) → структура репортёра.
//
// У info «значение» — это сырое значение (`raw`), у counter/gauge — число.
fn met_report_value_from_dyn(v volfram.Dyn) volfram.MetricReportValue {
	m := met_obj(v)
	mut rv := volfram.MetricReportValue{
		labels:    met_labels(met_field(m, 'labels'))
		timestamp: met_int(met_field(m, 'timestamp'), 0)
	}
	if x := met_num(met_field(m, 'rate')) {
		rv.rate = x
		rv.has_rate = true
	}
	if x := met_num(met_field(m, 'count')) {
		rv.count = i64(x)
	}
	if x := met_num(met_field(m, 'sum')) {
		rv.sum = x
	}
	if x := met_num(met_field(m, 'lastValue')) {
		rv.last_value = x
		rv.has_last_value = true
	}
	if x := met_num(met_field(m, 'min')) {
		rv.min = x
		rv.has_min = true
	}
	if x := met_num(met_field(m, 'mean')) {
		rv.mean = x
		rv.has_mean = true
	}
	if x := met_num(met_field(m, 'variance')) {
		rv.variance = x
		rv.has_variance = true
	}
	if x := met_num(met_field(m, 'stdDev')) {
		rv.std_dev = x
		rv.has_std_dev = true
	}
	if x := met_num(met_field(m, 'max')) {
		rv.max = x
		rv.has_max = true
	}
	// info/gauge: значение не число — это «сырое» значение (строка, объект,
	// `null`). Gauge принимает значение любого типа (`registry.set(name, value)`
	// в `references/moleculer/test/unit/metrics/reporters/statsd.spec.js:295`),
	// и репортёр печатает его через `String(value)`.
	raw := met_field(m, 'value')
	if x := met_num(raw) {
		rv.value = x
		rv.has_value = true
	} else if raw !is Undef {
		rv.raw = raw
		rv.has_raw = true
	}
	return rv
}

// met_report_items — список метрик для `flush()`/`print()`/`sendEvent()`.
//
// Эталонные методы берут его из реестра: `this.registry.list({types,
// includes, excludes})` (`references/moleculer/src/metrics/reporters/csv.js:132-137`).
// Реестр восстанавливается из снимка `self.registry`.
fn met_report_items(self volfram.Dyn) []volfram.MetricReportItem {
	sm := met_obj(self)
	reg := met_registry_from_self(met_field(sm, 'registry'))
	ropts := met_obj(met_field(sm, 'opts'))
	return reg.list(volfram.MetricListOptions{
		types:    met_opt_str_list(met_field(ropts, 'types'))
		includes: met_opt_str_list(met_field(ropts, 'includes'))
		excludes: met_opt_str_list(met_field(ropts, 'excludes'))
	})
}

// met_reporter — репортёр нужного типа с опциями из снимка получателя.
//
// В JS репортёры — наследники `MetricBaseReporter`, а в снимке у них есть
// только `opts` и `lastChanges`; поэтому экземпляр собирается конструктором
// по имени, а не копированием полей.
fn met_reporter(kind string, self volfram.Dyn) !volfram.AnyValue {
	mut opts := met_obj(met_field(met_obj(self), 'opts')).clone()
	if kind == 'Console' {
		// `kleur` красит вывод только когда stdout — терминал; в захвате
		// (jest без TTY) цвета выключены, и эталон возвращает строки без
		// escape-последовательностей.
		opts['colors'] = volfram.Dyn(false)
	}
	return volfram.new_reporter_by_name(kind, opts)!
}

// met_metric_from_self — метрика нужного типа с восстановленным состоянием.
//
// В JS `BaseMetric` — абстрактный класс, а в `store` лежат наследники; тип
// берётся из поля `type` снимка, потому что один и тот же снимок приходит и
// для `BaseMetric#…`, и для `GaugeMetric#…` (последний — просто реэкспорт).
fn met_metric_from_self(self volfram.Dyn) volfram.MetricRegistryEntry {
	m := met_obj(self)
	typ := met_str(met_field(m, 'type'))
	mut entry := volfram.MetricRegistryEntry{
		typ: typ
	}
	if typ == 'gauge' {
		mut g := volfram.new_metric_gauge(volfram.MetricGaugeOptions{
			MetricBaseOptions: met_base_options(m)
			rate:              met_field(m, 'rate') !is Undef
		})
		met_fill_base(mut g.MetricBase, m)
		entry.gauge = g
	} else if typ == 'counter' {
		mut c := volfram.new_metric_counter(met_base_options(m))
		met_fill_base(mut c.MetricBase, m)
		entry.counter = c
		// В JS `CounterMetric extends GaugeMetric`, поэтому `set`, `increment`,
		// `reset`, `resetAll`, `generateSnapshot` и `get` приходят из гейджа.
		// Захват приписывает такие вызовы `GaugeMetric#…`, а `type` в снимке —
		// `counter`; без этого слота ветки `GaugeMetric#…` работали на пустой
		// структуре (пустые метки и значения).
		mut g := volfram.new_metric_gauge(volfram.MetricGaugeOptions{
			MetricBaseOptions: met_base_options(m)
			rate:              met_field(m, 'rate') !is Undef
		})
		met_fill_base(mut g.MetricBase, m)
		entry.gauge = g
	} else if typ == 'histogram' {
		// Границы/квантили — поля инстанса, в снимок они попадают, а в
		// `MetricBaseOptions` их нет: без них `createBucketValues()` и
		// `generateSnapshot()` дают пустые словари.
		buckets := met_f64_list(met_field(m, 'buckets'))
		quantiles := met_f64_list(met_field(m, 'quantiles'))
		mut h := volfram.new_metric_histogram(volfram.MetricHistogramOptions{
			MetricBaseOptions: met_base_options(m)
			buckets:           buckets
		})
		met_fill_base(mut h.MetricBase, m)
		h.buckets = buckets
		h.has_buckets = buckets.len > 0
		h.quantiles = quantiles
		h.has_quantiles = quantiles.len > 0
		h.max_age_seconds = met_num(met_field(m, 'maxAgeSeconds')) or { 60 }
		h.age_buckets = met_int(met_field(m, 'ageBuckets'), 10)
		mut values := map[string]volfram.MetricHistogramValue{}
		for key, item in met_obj(met_field(m, 'values')) {
			values[key] = met_histogram_value_from_dyn(item)
		}
		h.values = values
		// `snapshot()` гистограммы кешируется: при `dirty == false` JS
		// возвращает `lastSnapshot` как есть, не пересчитывая по значениям
		// (references/moleculer/src/metrics/types/histogram.js:359-360).
		// Окно квантилей в снимке получателя отсутствует, поэтому пересчёт
		// давал другие mean/variance/quantiles — кеш нужно восстановить.
		if !met_bool(met_field(m, 'dirty'), true) {
			ls := met_field(m, 'lastSnapshot')
			if ls is []volfram.Dyn {
				mut snap := []volfram.MetricHistogramSnapshotValue{cap: ls.len}
				for item in ls {
					snap << met_histogram_snapshot_from_dyn(item)
				}
				h.histogram_snapshot = snap
				h.has_histogram_snapshot = true
			}
		}
		entry.histogram = h
	} else if typ == 'info' {
		mut i := volfram.new_metric_info(met_base_options(m))
		met_fill_base(mut i.MetricBase, m)
		mut values := map[string]volfram.MetricInfoValue{}
		for key, item in met_obj(met_field(m, 'values')) {
			vm := met_obj(item)
			values[key] = volfram.MetricInfoValue{
				value:     met_field(vm, 'value')
				labels:    met_labels(met_field(vm, 'labels'))
				timestamp: met_int(met_field(vm, 'timestamp'), 0)
			}
		}
		i.values = values
		entry.info = i
	} else {
		mut b := volfram.new_metric_base(met_base_options(m))
		met_fill_base(mut b, m)
		// У базового типа нет поля под запись целиком, поэтому состояние
		// хранится в counter-слоте: `met_base_of` читает его оттуда.
		mut c := volfram.new_metric_counter(met_base_options(m))
		c.MetricBase = b
		entry.counter = c
	}
	return entry
}

// met_base_of — `MetricBase` записи (у любого типа это встроенное поле).
fn met_base_of(entry volfram.MetricRegistryEntry) volfram.MetricBase {
	if entry.typ == 'gauge' {
		return entry.gauge.MetricBase
	}
	if entry.typ == 'counter' {
		return entry.counter.MetricBase
	}
	if entry.typ == 'histogram' {
		return entry.histogram.MetricBase
	}
	if entry.typ == 'info' {
		return entry.info.MetricBase
	}
	return entry.counter.MetricBase
}

// ---------------------------------------------------------------------------
// Результаты в форме JS
// ---------------------------------------------------------------------------

// met_value_dyn — `{value, labels, timestamp}` (JS: значение метрики).
fn met_value_dyn(v volfram.MetricBaseValue) volfram.Dyn {
	mut m := map[string]volfram.Dyn{}
	m['value'] = if v.has_raw { v.raw } else { volfram.Dyn(v.value) }
	m['labels'] = volfram.Dyn(v.labels)
	m['timestamp'] = volfram.Dyn(v.timestamp)
	return m
}

// met_info_value_dyn — то же для info (значение произвольного типа).
fn met_info_value_dyn(v volfram.MetricInfoValue) volfram.Dyn {
	mut m := map[string]volfram.Dyn{}
	// `MetricInfoNull` — внутренний «нет значения» (после `reset`); в JS там
	// лежит обычный `null`, и в снимок он должен попадать как `null`.
	m['value'] = if v.value is volfram.MetricInfoNull { met_null() } else { v.value }
	m['labels'] = volfram.Dyn(v.labels)
	m['timestamp'] = volfram.Dyn(v.timestamp)
	return m
}

// met_snapshot_dyn — массив `{value, labels, timestamp}` без `key`.
//
// В JS `snapshot()` у базовых типов отдаёт массив без ключа, а
// `toObject().values` — тоже без ключа; `key` появляется только у
// `generateSnapshot()` наследников.
fn met_snapshot_dyn(items []volfram.MetricBaseSnapshotValue) volfram.Dyn {
	mut out := []volfram.Dyn{cap: items.len}
	for item in items {
		mut m := map[string]volfram.Dyn{}
		m['value'] = if item.has_raw { item.raw } else { volfram.Dyn(item.value) }
		m['labels'] = volfram.Dyn(item.labels)
		m['timestamp'] = volfram.Dyn(item.timestamp)
		out << volfram.Dyn(m)
	}
	return out
}

// met_metric_object — `toObject()` метрики по её состоянию.
//
// Порт уже умеет `to_object()` для каждого типа, но у info значения
// произвольные, а у базового типа снимок строится из `values`; поэтому
// результат собирается здесь одинаково для всех четырёх типов.
fn met_metric_object(entry volfram.MetricRegistryEntry) volfram.Dyn {
	mut m := map[string]volfram.Dyn{}
	if entry.typ == 'gauge' {
		m['type'] = volfram.Dyn(entry.gauge.typ)
		m['name'] = volfram.Dyn(entry.gauge.name)
		m['description'] = met_optional_str(entry.gauge.description)
		m['labelNames'] = volfram.Dyn(met_str_dyn_list(entry.gauge.label_names))
		m['unit'] = met_optional_str(entry.gauge.unit)
		mut g := entry.gauge
		m['values'] = met_gauge_snapshot_dyn(g.snapshot())
		return m
	}
	if entry.typ == 'counter' {
		m['type'] = volfram.Dyn(entry.counter.typ)
		m['name'] = volfram.Dyn(entry.counter.name)
		m['description'] = met_optional_str(entry.counter.description)
		m['labelNames'] = volfram.Dyn(met_str_dyn_list(entry.counter.label_names))
		m['unit'] = met_optional_str(entry.counter.unit)
		mut c := entry.counter
		m['values'] = met_counter_snapshot_dyn(c.snapshot())
		return m
	}
	if entry.typ == 'histogram' {
		m['type'] = volfram.Dyn(entry.histogram.typ)
		m['name'] = volfram.Dyn(entry.histogram.name)
		m['description'] = met_optional_str(entry.histogram.description)
		m['labelNames'] = volfram.Dyn(met_str_dyn_list(entry.histogram.label_names))
		m['unit'] = met_optional_str(entry.histogram.unit)
		mut h := entry.histogram
		m['values'] = met_histogram_snapshot_dyn(h.snapshot())
		return m
	}
	m['type'] = volfram.Dyn(entry.info.typ)
	m['name'] = volfram.Dyn(entry.info.name)
	m['description'] = met_optional_str(entry.info.description)
	m['labelNames'] = volfram.Dyn(met_str_dyn_list(entry.info.label_names))
	m['unit'] = met_optional_str(entry.info.unit)
	mut i := entry.info
	m['values'] = met_info_snapshot_dyn(i.snapshot())
	return m
}

// met_optional_str — поле, которого в JS может не быть.
//
// В JS `description`/`unit` — `undefined`, когда не заданы; в порте это пустая
// строка. `undefined` возвращается как есть, чтобы `canon_map_union` в
// `main.v` (сравнение по объединению ключей) увидел одинаковый набор полей.
fn met_optional_str(s string) volfram.Dyn {
	// В JS `description`/`unit` не заданы, пока их не передали, и в POJO
	// остаются `undefined`. Порт хранит `''`; пустая строка здесь означает
	// ровно «не задано», иначе `toObject()` расходится с эталоном.
	if s == '' {
		return met_undefined()
	}
	return volfram.Dyn(s)
}

// met_str_dyn_list — `[]string` → `[]Dyn`.
//
// `volfram.Dyn(labelNames)` упаковывает `[]string` в `?Dyn`: интерфейс `Dyn`
// объявлен через sum type, и прямой каст слайса строк V не принимает.
fn met_str_dyn_list(items []string) []volfram.Dyn {
	mut out := []volfram.Dyn{cap: items.len}
	for item in items {
		out << volfram.Dyn(item)
	}
	return out
}

// met_gauge_snapshot_dyn — снимок gauge/counter: `{key, value, labels, timestamp}`
// плюс `rate`, если rate включён.
fn met_gauge_snapshot_dyn(items []volfram.MetricGaugeSnapshotValue) volfram.Dyn {
	mut out := []volfram.Dyn{cap: items.len}
	for item in items {
		mut m := map[string]volfram.Dyn{}
		m['key'] = volfram.Dyn(item.key)
		m['value'] = if item.has_raw { item.raw } else { volfram.Dyn(item.value) }
		m['labels'] = volfram.Dyn(item.labels)
		m['timestamp'] = volfram.Dyn(item.timestamp)
		if item.has_rate {
			m['rate'] = volfram.Dyn(item.rate)
		}
		out << volfram.Dyn(m)
	}
	return out
}

// met_counter_snapshot_dyn — снимок counter.
fn met_counter_snapshot_dyn(items []volfram.MetricCounterSnapshotValue) volfram.Dyn {
	mut out := []volfram.Dyn{cap: items.len}
	for item in items {
		mut m := map[string]volfram.Dyn{}
		m['key'] = volfram.Dyn(item.key)
		m['value'] = volfram.Dyn(item.value)
		m['labels'] = volfram.Dyn(item.labels)
		m['timestamp'] = volfram.Dyn(item.timestamp)
		if item.has_rate {
			m['rate'] = volfram.Dyn(item.rate)
		}
		out << volfram.Dyn(m)
	}
	return out
}

// met_info_snapshot_dyn — снимок info.
fn met_info_snapshot_dyn(items []volfram.MetricInfoSnapshotValue) volfram.Dyn {
	mut out := []volfram.Dyn{cap: items.len}
	for item in items {
		mut m := map[string]volfram.Dyn{}
		m['key'] = volfram.Dyn(item.key)
		m['value'] = item.value
		m['labels'] = volfram.Dyn(item.labels)
		m['timestamp'] = volfram.Dyn(item.timestamp)
		out << volfram.Dyn(m)
	}
	return out
}

// met_histogram_snapshot_dyn — снимок histogram.
fn met_histogram_snapshot_dyn(items []volfram.MetricHistogramSnapshotValue) volfram.Dyn {
	mut out := []volfram.Dyn{cap: items.len}
	for item in items {
		out << volfram.Dyn(met_histogram_value_map(item))
	}
	return out
}

// met_histogram_snapshot_from_dyn — элемент `lastSnapshot` обратно в снимок.
//
// Нужен для восстановления кеша `HistogramMetric.snapshot()`: при
// `dirty == false` JS отдаёт `lastSnapshot` не пересчитывая
// (references/moleculer/src/metrics/types/histogram.js:359-360), а окно
// квантилей в провод не едет вовсе — пересчёт по восстановленным значениям
// даёт другие mean/quantiles.
fn met_histogram_snapshot_from_dyn(v volfram.Dyn) volfram.MetricHistogramSnapshotValue {
	m := met_obj(v)
	mut out := volfram.MetricHistogramSnapshotValue{
		key:       met_str(met_field(m, 'key'))
		labels:    met_labels(met_field(m, 'labels'))
		count:     i64(met_int(met_field(m, 'count'), 0))
		sum:       met_num(met_field(m, 'sum')) or { 0 }
		timestamp: met_int(met_field(m, 'timestamp'), 0)
		buckets:   map[string]i64{}
		quantiles: map[string]f64{}
	}
	last := met_field(m, 'lastValue')
	if last !is Undef && last !is volfram.NullValue {
		if x := met_num(last) {
			out.last_value = x
			out.has_last_value = true
		}
	}
	b := met_field(m, 'buckets')
	if b !is Undef {
		for key, item in met_obj(b) {
			out.buckets[key] = i64(met_int(item, 0))
		}
		out.has_buckets = out.buckets.len > 0
	}
	q := met_field(m, 'quantiles')
	if q !is Undef {
		for key, item in met_obj(q) {
			out.quantiles[key] = met_num(item) or { 0 }
		}
		out.has_quantiles = out.quantiles.len > 0
	}
	for field, target in {
		'min':      'min'
		'mean':     'mean'
		'variance': 'variance'
		'stdDev':   'std_dev'
		'max':      'max'
	} {
		raw := met_field(m, field)
		if raw is Undef || raw is volfram.NullValue {
			continue
		}
		x := met_num(raw) or { continue }
		match target {
			'min' { out.min = x; out.has_min = true }
			'mean' { out.mean = x; out.has_mean = true }
			'variance' { out.variance = x; out.has_variance = true }
			'std_dev' { out.std_dev = x; out.has_std_dev = true }
			'max' { out.max = x; out.has_max = true }
			else {}
		}
	}
	if r := met_num(met_field(m, 'rate')) {
		out.rate = r
		out.has_rate = true
	}
	return out
}

// met_histogram_value_map — элемент снимка гистограммы.
//
// В JS `generateItemSnapshot` собирает плоский объект
// `{key, labels, count, sum, lastValue, timestamp}` и добавляет `buckets`,
// поля квантильного снимка (`Object.assign`) и `rate` — только если они есть
// у метрики. Порт хранит то же в одной структуре с флагами `has_*`.
fn met_histogram_value_map(item volfram.MetricHistogramSnapshotValue) map[string]volfram.Dyn {
	mut m := map[string]volfram.Dyn{}
	m['key'] = volfram.Dyn(item.key)
	m['labels'] = volfram.Dyn(item.labels)
	m['count'] = volfram.Dyn(item.count)
	m['sum'] = volfram.Dyn(item.sum)
	if item.has_last_value {
		m['lastValue'] = volfram.Dyn(item.last_value)
	} else {
		m['lastValue'] = met_null()
	}
	m['timestamp'] = volfram.Dyn(item.timestamp)
	if item.has_buckets {
		m['buckets'] = volfram.Dyn(met_i64_map_dyn(item.buckets))
	}
	if item.has_quantiles {
		m['quantiles'] = volfram.Dyn(met_f64_map_dyn(item.quantiles))
		m['min'] = volfram.Dyn(item.min)
		m['mean'] = volfram.Dyn(item.mean)
		m['variance'] = volfram.Dyn(item.variance)
		m['stdDev'] = volfram.Dyn(item.std_dev)
		m['max'] = volfram.Dyn(item.max)
	}
	if item.has_rate {
		m['rate'] = volfram.Dyn(item.rate)
	}
	return m
}


// met_quantile_window_map — окно квантилей в том же виде, что кодирует захват.
//
// В JS значение гистограммы ДЕРЖИТ окно (`item.quantileValues`), поэтому
// `observe()` возвращает объект вместе с ним, а `toObject()` — нет
// (`references/moleculer/src/metrics/types/histogram.js:164-185`).
fn met_quantile_window_map(q volfram.MetricTimeWindowQuantiles) map[string]volfram.Dyn {
	mut ring := []volfram.Dyn{cap: q.ring_buckets.len}
	for b in q.ring_buckets {
		mut bm := map[string]volfram.Dyn{}
		bm['count'] = volfram.Dyn(b.count)
		mut samples := []volfram.Dyn{cap: b.samples.len}
		for v in b.samples {
			samples << volfram.Dyn(v)
		}
		bm['samples'] = volfram.Dyn(samples)
		ring << volfram.Dyn(bm)
	}
	mut quantiles := []volfram.Dyn{cap: q.quantiles.len}
	for v in q.quantiles {
		quantiles << volfram.Dyn(v)
	}
	mut m := map[string]volfram.Dyn{}
	m['ageBuckets'] = volfram.Dyn(q.age_buckets)
	m['currentBucket'] = volfram.Dyn(q.current_bucket)
	m['maxAgeSeconds'] = volfram.Dyn(q.max_age_seconds)
	m['quantiles'] = volfram.Dyn(quantiles)
	m['ringBuckets'] = volfram.Dyn(ring)
	return m
}

// met_histogram_item_map — элемент `values` гистограммы в плоском виде.
//
// Отличие от `met_histogram_value_map`: у хранимого значения нет `key`
// (он — ключ карты), поэтому `key` подставляет вызывающий.
fn met_histogram_item_map(item volfram.MetricHistogramValue) map[string]volfram.Dyn {
	mut m := map[string]volfram.Dyn{}
	m['labels'] = volfram.Dyn(item.labels)
	m['count'] = volfram.Dyn(item.count)
	m['sum'] = volfram.Dyn(item.sum)
	if item.has_last_value {
		m['lastValue'] = volfram.Dyn(item.last_value)
	} else {
		m['lastValue'] = met_null()
	}
	m['timestamp'] = volfram.Dyn(item.timestamp)
	if item.has_buckets {
		// У ХРАНИМОГО значения поле называется `bucketValues`
		// (`references/moleculer/src/metrics/types/histogram.js:200`); `buckets`
		// — это уже форма снимка (`generateItemSnapshot`, там же :174).
		m['bucketValues'] = volfram.Dyn(met_i64_map_dyn(item.bucket_values))
	}
	// Окно квантилей — часть самого значения, поэтому `observe()` его
	// возвращает вместе с остальными полями.
	if item.has_quantiles {
		m['quantileValues'] = volfram.Dyn(met_quantile_window_map(item.quantile_values))
	}
	return m
}

// met_quantile_bucket_from_dyn — бакет кольцевого буфера из снимка
// (`{count, samples}`).
fn met_quantile_bucket_from_dyn(v volfram.Dyn) volfram.MetricQuantileBucket {
	m := met_obj(v)
	mut b := volfram.MetricQuantileBucket{
		count: i64(met_int(met_field(m, 'count'), 0))
	}
	for s in met_f64_list(met_field(m, 'samples')) {
		b.samples << s
	}
	return b
}

// met_quantile_bucket_map — бакет обратно в плоскую карту.
fn met_quantile_bucket_map(b volfram.MetricQuantileBucket) map[string]volfram.Dyn {
	mut m := map[string]volfram.Dyn{}
	m['count'] = volfram.Dyn(b.count)
	m['samples'] = volfram.Dyn(met_f64_dyn_list(b.samples))
	return m
}

// met_quantile_snapshot_dyn — снимок окна квантилей в терминах провода.
// Отсутствующие значения в JS — `null` (флаги `has_*`), поэтому пишутся
// именно `null`, а не ноль.
fn met_quantile_snapshot_dyn(s volfram.MetricQuantileSnapshot) volfram.Dyn {
	mut m := map[string]volfram.Dyn{}
	m['min'] = if s.has_min { volfram.Dyn(s.min) } else { met_null() }
	m['mean'] = if s.has_mean { volfram.Dyn(s.mean) } else { met_null() }
	m['variance'] = if s.has_variance { volfram.Dyn(s.variance) } else { met_null() }
	m['stdDev'] = if s.has_std_dev { volfram.Dyn(s.std_dev) } else { met_null() }
	m['max'] = if s.has_max { volfram.Dyn(s.max) } else { met_null() }
	mut q := map[string]volfram.Dyn{}
	for key, value in s.quantiles {
		q[key] = volfram.Dyn(value)
	}
	m['quantiles'] = volfram.Dyn(q)
	return volfram.Dyn(m)
}

// met_quantile_state — состояние окна, которое видно на проводе и меняется
// от вызовов. `metric` не пишется: его восстановление из снимка — отдельная
// работа (`met_metric_from_self`), а сравнение идёт по возвращённым ключам.
fn met_quantile_state(q volfram.MetricTimeWindowQuantiles, last volfram.Dyn) map[string]volfram.Dyn {
	mut m := map[string]volfram.Dyn{}
	m['ageBuckets'] = volfram.Dyn(q.age_buckets)
	m['currentBucket'] = volfram.Dyn(q.current_bucket)
	m['maxAgeSeconds'] = volfram.Dyn(q.max_age_seconds)
	m['dirty'] = volfram.Dyn(q.dirty)
	mut ring := []volfram.Dyn{cap: q.ring_buckets.len}
	for b in q.ring_buckets {
		ring << volfram.Dyn(met_quantile_bucket_map(b))
	}
	m['ringBuckets'] = volfram.Dyn(ring)
	if !(last is Undef) {
		m['lastSnapshot'] = last
	}
	return m
}

// met_quantile_last_snapshot — `lastSnapshot` из снимка окна, как есть.
fn met_quantile_last_snapshot(self volfram.Dyn) volfram.Dyn {
	m := met_obj(self)
	return met_field(m, 'lastSnapshot')
}

// met_snapshot_for — `snapshot()` конкретного типа метрики.
//
// В JS `snapshot()` определён в базовом классе, но вызывает абстрактный
// `generateSnapshot()` наследника, поэтому снимок зависит от `type`, а не от
// того, через какое имя класса вызван метод.
fn met_snapshot_for(mut entry volfram.MetricRegistryEntry) volfram.Dyn {
	if entry.typ == 'gauge' {
		return met_gauge_snapshot_dyn(entry.gauge.snapshot())
	}
	if entry.typ == 'counter' {
		return met_counter_snapshot_dyn(entry.counter.snapshot())
	}
	if entry.typ == 'histogram' {
		return met_histogram_snapshot_dyn(entry.histogram.snapshot())
	}
	if entry.typ == 'info' {
		return met_info_snapshot_dyn(entry.info.snapshot())
	}
	mut b := met_base_of(entry)
	return met_snapshot_dyn(b.snapshot())
}

// met_ts_index — позиция аргумента `timestamp` у метода метрики (-1 — нет).
//
// В JS `timestamp` необязателен, и при его отсутствии метрика подставляет
// `Date.now()`. Восстановить это время из записи нельзя: в аргументах его нет,
// а в снимке `self` лежит уже посчитанное значение. Поэтому такие вызовы
// помечаются недетерминированными, а не считаются расхождением.
fn met_ts_index(op string) int {
	return match op {
		'GaugeMetric#set', 'GaugeMetric#increment', 'GaugeMetric#decrement', 'InfoMetric#set',
		'HistogramMetric#observe', 'CounterMetric#decrement', 'BaseMetric#changed' { 2 }
		'GaugeMetric#reset', 'InfoMetric#reset', 'HistogramMetric#reset' { 1 }
		'HistogramMetric#resetItem' { 1 }
		'GaugeMetric#resetAll', 'InfoMetric#resetAll', 'HistogramMetric#resetAll' { 0 }
		else { -1 }
	}
}

// is_nondeterministic_state_metrics — вызовы, которые нельзя сверить, потому
// что нужное состояние не попало в снимок.
//
// Захват не умеет разворачивать `Map` с инстансами: `store` реестра и
// `values` гистограммы попадают в `self_omitted`. Для таких записей V считает
// по пустому состоянию, и любое расхождение говорит о потере данных при
// захвате, а не о поведении порта.
pub fn is_nondeterministic_state_metrics(mod string, op string, self volfram.Dyn) bool {
	_ = mod
	m := met_obj(self)
	o := met_op(op)
	if o in ['MetricRegistry#set', 'MetricRegistry#increment', 'MetricRegistry#decrement',
		'MetricRegistry#list'] {
		return met_field(m, 'store') is Undef
	}
	// Отчёты строятся по `registry.list()`, а реестр в снимке отчёта приходит
	// без `store` (в `o`): метрики, которые он перечисляет, неизвестны.
	if met_field(m, 'registry') is map[string]volfram.Dyn {
		reg := met_obj(met_field(m, 'registry'))
		if met_field(reg, 'store') is Undef {
			return o in ['StatsDReporter#generateStatsDSeries', 'StatsD#generateStatsDSeries',
				'PrometheusReporter#generatePrometheusMetrics',
				'Prometheus#generatePrometheusMetrics', 'DatadogReporter#generateDatadogMetrics',
				'Datadog#generateDatadogMetrics', 'CSVReporter#write', 'CSV#write']
		}
	}
	if met_str(met_field(m, 'type')) == 'histogram' && met_field(m, 'values') is Undef {
		return o in ['HistogramMetric#generateSnapshot', 'BaseMetric#snapshot', 'BaseMetric#toObject']
	}
	// Метрики процесса (`process.arguments`, `process.memory.*`, …) описывают
	// ТЕКУЩИЙ процесс: у V это значения V, у эталона — node. Сверять их
	// нечего, порт обязан собирать свои.
	if met_str(met_field(m, 'name')).starts_with('process.') {
		return o in ['BaseMetric#snapshot', 'BaseMetric#toObject', 'InfoMetric#snapshot',
			'InfoMetric#toObject', 'GaugeMetric#snapshot', 'GaugeMetric#toObject',
			'CounterMetric#snapshot', 'CounterMetric#toObject']
	}
	return false
}

// is_nondeterministic_wire_metrics — вызов опирается на функцию из настроек.
//
// Порт получает настройки снимком, а функция проводом не передаётся: в `opts`
// остаётся только имя ключа в `o` (`metricNameFormatter`,
// `labelNameFormatter`, `filenameFormatter`, `rowFormatter`). Что она
// возвращает — неизвестно, поэтому результат несверяем: в спеке
// `metricNameFormatter: name => name.toUpperCase()` даёт
// `MOL_MOLECULER_NODE_TYPE_VALUE` (`references/moleculer/test/unit/metrics/reporters/base.spec.js`),
// а порт обязан вернуть ровно `metricNamePrefix + name + metricNameSuffix`.
pub fn is_nondeterministic_wire_metrics(mod string, op string, self volfram.Dyn) bool {
	_ = mod
	m := met_obj(self)
	opts := met_field(m, 'opts')
	if opts is Undef || opts is volfram.NullValue {
		return false
	}
	om := met_obj(opts)
	for name in omitted_of(om) {
		if name in ['metricNameFormatter', 'labelNameFormatter', 'filenameFormatter', 'rowFormatter'] {
			return true
		}
	}
	return false
}

// is_nondeterministic_metrics — вызовы, которые нельзя сверить побайтно.
//
// Хук вызывается проигрывателем (`build_impls.py` собирает `is_nondeterministic_args`
// по соглашению об имени) до вызова резолвера, поэтому видит только аргументы.
pub fn is_nondeterministic_metrics(mod string, op string, args []volfram.Dyn) bool {
	// `ConsoleReporter#log` возвращает результат `this.logger.info(...)`, а в
	// спеках это мок, который отдаёт растущий счётчик вызовов (1, 2, 3, …).
	// Значение зависит от порядка вызовов в спеке, а не от аргументов.
	if met_op(op) == 'ConsoleReporter#log' {
		return true
	}
	idx := met_ts_index(met_op(op))
	if idx < 0 {
		return false
	}
	if args.len <= idx {
		return true
	}
	if _ := met_num(args[idx]) {
		return false
	}
	return true
}

// ---------------------------------------------------------------------------
// Реестр
// ---------------------------------------------------------------------------

// met_registry_from_self — реестр с опциями и флагом dirty из снимка.
//
// `store` не восстанавливается: его значения — экземпляры классов, и захват
// кладёт поле в `self_omitted`. Методы, которым он нужен, получают пустую
// карту и честно расходятся с эталоном.
fn met_registry_from_self(self volfram.Dyn) volfram.MetricRegistry {
	m := met_obj(self)
	opts := volfram.metrics_options_from_dyn(met_field(m, 'opts'))
	mut r := volfram.new_metric_registry(met_str(met_field(m, 'nodeID')), opts.registry_options())
	r.dirty = met_bool(met_field(m, 'dirty'), true)
	// `store` — `Map<name, Metric>`, recorder разворачивает метрики через
	// `toObject()` (маркер `{t:"obj"}`). Без восстановления любая операция
	// `set`/`increment`/`list` падала бы на «метрика не зарегистрирована».
	met_restore_store(mut r, m)
	return r
}

// met_restore_store — наполнить `store` реестра из снимка `self`.
fn met_restore_store(mut r volfram.MetricRegistry, self map[string]volfram.Dyn) {
	store := met_field(self, 'store')
	if store !is map[string]volfram.Dyn {
		return
	}
	for name, obj in store {
		om := met_obj(obj)
		mut opts := met_base_options(om)
		if opts.name == '' {
			opts.name = name
		}
		mut entry := r.register_entry(opts) or {
			if os.getenv('MET_DEBUG') != '' {
				eprintln('DBG register failed name=${name}: ${err}')
			}
			continue
		}
		if os.getenv('MET_DEBUG') != '' {
			eprintln('DBG restore name=${name} labelNames=${entry.gauge.label_names}')
		}
		met_fill_entry_values(mut entry, om)
	}
}

// met_fill_entry_values — перенести `values` из `toObject()` в запись реестра.
//
// Форма из `toObject()` — массив с ключом (`[{key, labels, timestamp, value}]`),
// в отличие от `self.values` (карта по хешу меток).
fn met_fill_entry_values(mut entry volfram.MetricRegistryEntry, obj map[string]volfram.Dyn) {
	values := met_field(obj, 'values')
	// `toObject()` отдаёт массив, где ключ лежит в поле `key`
	// (`references/moleculer/src/metrics/types/base.js:174-184`), но спеки
	// кладут в `values` произвольную `Map` — тогда ключ это ключ самой карты
	// (`item.values.set(hash, 12345)` в
	// `references/moleculer/test/unit/metrics/types/base.spec.js:142-148`).
	if values is []volfram.Dyn {
		// `toObject()` гистограммы отдаёт ГОТОВЫЙ снимок, а он у неё
		// кешируется: `snapshot()` при `dirty == false` возвращает
		// `lastSnapshot` без пересчёта
		// (`references/moleculer/src/metrics/types/histogram.js:359-360`).
		// Пересчёт по восстановленным значениям невозможен: окно квантилей
		// в снимок не входит, и mean/quantiles/min/max получаются другими.
		if entry.typ == 'histogram' {
			mut snap := []volfram.MetricHistogramSnapshotValue{cap: values.len}
			for item in values {
				snap << met_histogram_snapshot_from_dyn(item)
			}
			entry.histogram.histogram_snapshot = snap
			entry.histogram.has_histogram_snapshot = true
			// `toObject()` в эталоне сам зовёт `snapshot()`, а тот после
			// пересчёта снимает `dirty` (`clearDirty()`), поэтому к моменту
			// следующего вызова кеш считается свежим.
			entry.histogram.dirty = false
		}
		for item in values {
			met_fill_one_value(mut entry, met_str(met_field(met_obj(item), 'key')), item)
		}
	} else if values is map[string]volfram.Dyn {
		for key, item in values {
			met_fill_one_value(mut entry, key, item)
		}
	}
}

// met_series_map — серия Datadog в проводном виде (`points` — пара [ts, value]).
fn met_series_map(s volfram.DatadogSeries) map[string]volfram.Dyn {
	tags := s.tags.map(volfram.Dyn(it))
	return map[string]volfram.Dyn{
		'metric': volfram.Dyn(s.metric)
		'type':   volfram.Dyn(s.typ)
		'points': volfram.Dyn([
			volfram.Dyn([volfram.Dyn(s.timestamp), volfram.Dyn(s.value)]),
		])
		'tags': volfram.Dyn(tags)
		'host': volfram.Dyn(s.host)
	}
}

// met_fill_rate — восстановить rate-счётчик элемента из снимка.
//
// В JS скорость живёт в самом элементе (`item.rate`, объект `MetricRate`),
// а в порте — в `MetricBase.rates` по хешу меток. Значение уже вычислено
// эталоном (пересчёт зависел бы от часов), поэтому переносится как есть.
fn met_fill_rate(mut b volfram.MetricBase, key string, item map[string]volfram.Dyn) {
	rate := met_num(met_field(item, 'rate')) or { return }
	mut r := volfram.new_metric_rates(key, met_labels(met_field(item, 'labels')), 1, none)
	r.rate = rate
	r.last_value = met_num(met_field(item, 'lastValue')) or { 0 }
	r.last_tick_time = met_int(met_field(item, 'timestamp'), 0)
	b.rates[key] = r
	b.rate_enabled = true
}

// met_is_value_object — карта в `values` описывает значение, а не литерал.
//
// `toObject()` отдаёт элементы вида `{key, labels, timestamp, value}`; всё
// остальное спеки кладут в `values` как обычное значение
// (`item.values.set(hash, 12345)`, `registry.set("test.gauge-total",
// {action: "posts"}, null)`), и в JS `item.value` такого элемента — сам
// литерал.
fn met_is_value_object(m map[string]volfram.Dyn) bool {
	return 'value' in m || 'timestamp' in m || 'key' in m
}

// met_fill_one_value — перенести одно значение `values` в запись реестра.
fn met_fill_one_value(mut entry volfram.MetricRegistryEntry, key string, item volfram.Dyn) {
	im := met_obj(item)
	match entry.typ {
		'gauge' {
			// В `values` спеки кладут литерал (`item.values.set(hash, 12345)`,
			// `registry.set("test.gauge-total", {action:"posts"}, null)`),
			// а `met_value_from_dyn` ждёт объект значения — литерал (в том
			// числе карту без `value`/`timestamp`) сохраняем как `raw`,
			// иначе `generate_line` напечатает 0 вместо `[object Object]`.
			mut gv := met_value_from_dyn(dyn_map(met_obj(item)))
			if !met_is_value_object(im) {
				gv.raw = item
				gv.has_raw = true
			}
			entry.gauge.values[key] = gv
			entry.gauge.MetricBase.note_value(key)
			met_fill_rate(mut entry.gauge.MetricBase, key, im)
		}
		'counter' {
			mut cv := met_value_from_dyn(dyn_map(met_obj(item)))
			if !met_is_value_object(im) {
				cv.raw = item
				cv.has_raw = true
			}
			entry.counter.values[key] = cv
			entry.counter.MetricBase.note_value(key)
			met_fill_rate(mut entry.counter.MetricBase, key, im)
		}
		'info' {
			entry.info.MetricBase.note_value(key)
			entry.info.values[key] = volfram.MetricInfoValue{
				value:     met_field(im, 'value')
				labels:    met_labels(met_field(im, 'labels'))
				timestamp: met_int(met_field(im, 'timestamp'), 0)
			}
		}
		'histogram' {
			// `toObject()` отдаёт готовые числа, но НЕ окно квантилей:
			// в JS окно живёт в самом элементе и создаётся в `resetItem`.
			// Нулевое окно (`MetricTimeWindowQuantiles{}`) недопустимо —
			// `add()` в `observe()` полез бы в пустой кольцевой буфер,
			// поэтому окно восстанавливаем по параметрам гистограммы.
			mut hv := met_histogram_value_from_flat(im)
			if entry.histogram.has_quantiles && !hv.has_quantiles {
				hv.quantile_values = volfram.new_metric_time_window_quantiles(
					entry.histogram.quantiles, entry.histogram.max_age_seconds,
					entry.histogram.age_buckets)
			}
			entry.histogram.MetricBase.note_value(key)
			entry.histogram.values[key] = hv
			met_fill_rate(mut entry.histogram.MetricBase, key, im)
		}
		else {}
	}
}

// met_histogram_value_from_flat — элемент `toObject().values` гистограммы.
//
// В снимке `self` поле называется `bucketValues`, в `toObject()` — `buckets`.
fn met_histogram_value_from_flat(m map[string]volfram.Dyn) volfram.MetricHistogramValue {
	// Инлайн-`if` со смарткастом `Dyn` → `map` роняет cgen (в одну ветку
	// уходит разыменование, в другую — `Dyn`), поэтому ветвление явное.
	buckets_src := met_field(m, 'bucketValues')
	mut src := met_obj(met_field(m, 'buckets'))
	if buckets_src is map[string]volfram.Dyn {
		src = buckets_src.clone()
	}
	mut bucket_values := map[string]i64{}
	for key, item in src {
		bucket_values[key] = i64(met_int(item, 0))
	}
	last := met_field(m, 'lastValue')
	mut out := volfram.MetricHistogramValue{
		labels:         met_labels(met_field(m, 'labels'))
		count:          i64(met_int(met_field(m, 'count'), 0))
		sum:            met_num(met_field(m, 'sum')) or { 0 }
		has_last_value: last !is Undef && last !is volfram.NullValue
		timestamp:      met_int(met_field(m, 'timestamp'), 0)
		bucket_values:  bucket_values
		has_buckets:    bucket_values.len > 0
	}
	if out.has_last_value {
		out.last_value = met_num(last) or { 0 }
	}
	// Окно квантилей захват прикладывает к элементу `toObject()` отдельным
	// маркером (`scripts/parity/recorder.js`): без него `observe()`
	// восстановленной гистограммы теряет накопленные наблюдения.
	if qv := met_quantile_window_from_dyn(met_field(m, 'quantileValues')) {
		out.quantile_values = qv
		out.has_quantiles = true
	}
	// Скорость элемента: `generateItemSnapshot` печатает строку `_rate`
	// только когда она есть у элемента
	// (`references/moleculer/src/metrics/types/histogram.js:398-401`).
	if r := met_num(met_field(m, 'rate')) {
		out.rate = r
		out.has_rate = true
	}
	return out
}

// met_registry_state — наблюдаемое состояние реестра (для мутаторов).
fn met_registry_state(r &volfram.MetricRegistry) volfram.Dyn {
	mut m := map[string]volfram.Dyn{}
	m['dirty'] = volfram.Dyn(r.dirty)
	return m
}

// met_metric_type_error — исключение «операция не подходит типу метрики».
//
// Тексты дословно из `references/moleculer/src/metrics/registry.js`.
fn met_metric_type_error(message string) IError {
	return IError(volfram.moleculer_error(message, 500, 'METRIC_ERROR', map[string]volfram.Dyn{}))
}

// met_metric_not_registered — исключение «метрика не зарегистрирована».
fn met_metric_not_registered(name string) IError {
	return met_metric_type_error("The metric '${name}' is not registered.")
}

// met_registered_entry — запись из `store`; нет записи — исключение.
//
// В JS на отсутствующей метрике падает `TypeError` (`item` = `undefined`), то
// есть любое обращение к незарегистрированной метрике — исключение.
fn met_registered_entry(r &volfram.MetricRegistry, name string) !&volfram.MetricRegistryEntry {
	entry := r.store[name] or { return met_metric_not_registered(name) }
	return entry
}

// met_entry_value — значение метки после мутации.
//
// JS `set`/`increment`/`decrement` возвращают сам элемент хранилища
// (`{value, labels, timestamp}`), а не `undefined`: тесты сверяют именно его.
fn met_entry_value(entry &volfram.MetricRegistryEntry, labels map[string]volfram.Dyn) volfram.Dyn {
	match entry.typ {
		'counter' {
			v := entry.counter.get(labels) or { return met_undefined() }
			return met_value_dyn(v)
		}
		'gauge' {
			v := entry.gauge.get(labels) or { return met_undefined() }
			return met_value_dyn(v)
		}
		'info' {
			key := entry.info.hashing_labels(labels)
			v := entry.info.values[key] or { return met_undefined() }
			return met_info_value_dyn(v)
		}
		'histogram' {
			key := entry.histogram.hashing_labels(labels)
			v := entry.histogram.values[key] or { return met_undefined() }
			return met_histogram_item_map(v)
		}
		else {}
	}
	return met_undefined()
}

// ---------------------------------------------------------------------------
// Точка входа
// ---------------------------------------------------------------------------

fn op_metrics(op string, args []volfram.Dyn, self volfram.Dyn) !volfram.Dyn {
	name := met_op(op)
	match name {
		// impl: metrics/types/index.js|resolve
		// impl: metrics/reporters/index.js|resolve
		'resolve' {
			// `resolve` есть и у фабрики типов метрик, и у фабрики репортёров.
			// Различаем по аргументу: фабрика типов принимает только имя типа.
			type_name := met_str(arg(args, 0))
			if type_name in ['counter', 'gauge', 'histogram', 'info'] {
				mut types := volfram.new_metric_types()
				return volfram.Dyn(types.resolve(type_name)!)
			}
			return volfram.Dyn(volfram.resolve_reporter(arg(args, 0))!)
		}
		// impl: metrics/registry.js|MetricRegistry#isEnabled
		// impl: metrics/index.js|MetricRegistry#isEnabled
		'MetricRegistry#isEnabled' {
			r := met_registry_from_self(self)
			return volfram.Dyn(r.is_enabled())
		}
		// impl: metrics/registry.js|MetricRegistry#hasMetric
		// impl: metrics/index.js|MetricRegistry#hasMetric
		'MetricRegistry#hasMetric' {
			r := met_registry_from_self(self)
			return volfram.Dyn(r.has_metric(met_str(arg(args, 0))))
		}
		// impl: metrics/registry.js|MetricRegistry#getMetric
		// impl: metrics/index.js|MetricRegistry#getMetric
		'MetricRegistry#getMetric' {
			r := met_registry_from_self(self)
			if e := r.get_metric(met_str(arg(args, 0))) {
				return met_metric_object(e)
			}
			return met_null()
		}
		// impl: metrics/registry.js|MetricRegistry#register
		// impl: metrics/index.js|MetricRegistry#register
		'MetricRegistry#register' {
			mut r := met_registry_from_self(self)
			opts := met_obj(arg(args, 0))
			entry := r.register_entry(met_base_options(opts))!
			if !r.opts.enabled {
				// JS: `if (!this.opts.enabled) return null;` — после проверок.
				return met_null()
			}
			return met_metric_object(entry)
		}
		// impl: metrics/registry.js|MetricRegistry#increment
		// impl: metrics/index.js|MetricRegistry#increment
		'MetricRegistry#increment' {
			mut r := met_registry_from_self(self)
			if !r.opts.enabled {
				return met_null()
			}
			entry := met_registered_entry(&r, met_str(arg(args, 0)))!
			if !entry.supports_increment() {
				return met_metric_type_error('Invalid metric type. Incrementing works only with counter & gauge metric types.')
			}
			mut e := entry
			labels := met_labels(arg(args, 1))
			e.increment(labels, met_num(arg(args, 2)) or { 1 }, met_int(arg(args, 3), 0))!
			return met_entry_value(e, labels)
		}
		// impl: metrics/registry.js|MetricRegistry#decrement
		// impl: metrics/index.js|MetricRegistry#decrement
		'MetricRegistry#decrement' {
			mut r := met_registry_from_self(self)
			if !r.opts.enabled {
				return met_null()
			}
			entry := met_registered_entry(&r, met_str(arg(args, 0)))!
			if !entry.supports_decrement() {
				return met_metric_type_error('Invalid metric type. Decrementing works only with counter & gauge metric types.')
			}
			mut e := entry
			labels := met_labels(arg(args, 1))
			e.decrement(labels, met_num(arg(args, 2)) or { 1 }, met_int(arg(args, 3), 0))!
			return met_entry_value(e, labels)
		}
		// impl: metrics/registry.js|MetricRegistry#set
		// impl: metrics/index.js|MetricRegistry#set
		'MetricRegistry#set' {
			mut r := met_registry_from_self(self)
			if !r.opts.enabled {
				return met_null()
			}
			entry := met_registered_entry(&r, met_str(arg(args, 0)))!
			if !entry.supports_set() {
				return met_metric_type_error('Invalid metric type. Value setting works only with counter, gauge & info metric types.')
			}
			mut e := entry
			labels := met_labels(arg(args, 2))
			if os.getenv('MET_DEBUG') != '' {
				eprintln('DBG set name=${met_str(arg(args, 0))} labels=${labels} entry.labelNames=${entry.gauge.label_names} store.len=${r.store.len}')
			}
			e.set_value(arg(args, 1), labels, met_int(arg(args, 3), 0))!
			return met_entry_value(e, labels)
		}
		// impl: metrics/registry.js|MetricRegistry#observe
		// impl: metrics/index.js|MetricRegistry#observe
		'MetricRegistry#observe' {
			mut r := met_registry_from_self(self)
			if !r.opts.enabled {
				return met_null()
			}
			entry := met_registered_entry(&r, met_str(arg(args, 0)))!
			if !entry.supports_observe() {
				// JS бросает здесь обычный `Error`, а не MoleculerError. Тип
				// ошибки порт не воспроизводит (в V нет класса `Error`), но
				// факт исключения обязан совпасть — поэтому не возвращаем
				// объект-ошибку значением, а бросаем.
				return error('Invalid metric type. Observing works only with histogram metric type.')
			}
			// JS `MetricRegistry.observe` возвращает `item.observe(...)`, то есть
			// сам набор меток гистограммы. У `MetricRegistryEntry.observe` в порте
			// возвращаемого значения нет (метод только пишет в хранилище), поэтому
			// вызываем гистограмму напрямую: `supports_observe()` уже гарантировал,
			// что тип — histogram.
			mut e := entry
			item := e.histogram.observe(met_num(arg(args, 1)) or { 0 }, met_labels(arg(args, 2)),
				met_int(arg(args, 3), 0))
			return volfram.Dyn(met_histogram_item_map(item))
		}
		// impl: metrics/registry.js|MetricRegistry#reset
		// impl: metrics/index.js|MetricRegistry#reset
		'MetricRegistry#reset' {
			mut r := met_registry_from_self(self)
			if !r.opts.enabled {
				return met_null()
			}
			entry := met_registered_entry(&r, met_str(arg(args, 0)))!
			mut e := entry
			e.reset(met_labels(arg(args, 1)), met_int(arg(args, 2), 0))
			return met_undefined()
		}
		// impl: metrics/registry.js|MetricRegistry#resetAll
		// impl: metrics/index.js|MetricRegistry#resetAll
		'MetricRegistry#resetAll' {
			mut r := met_registry_from_self(self)
			if !r.opts.enabled {
				return met_null()
			}
			entry := met_registered_entry(&r, met_str(arg(args, 0)))!
			mut e := entry
			e.reset_all(met_int(arg(args, 1), 0))
			return met_undefined()
		}
		// impl: metrics/registry.js|MetricRegistry#changed
		// impl: metrics/index.js|MetricRegistry#changed
		'MetricRegistry#changed' {
			mut r := met_registry_from_self(self)
			r.dirty = true
			return met_undefined()
		}
		// impl: metrics/registry.js|MetricRegistry#init
		// impl: metrics/index.js|MetricRegistry#init
		'MetricRegistry#init' {
			return met_undefined()
		}
		// impl: metrics/registry.js|MetricRegistry#stop
		// impl: metrics/index.js|MetricRegistry#stop
		'MetricRegistry#stop' {
			return met_undefined()
		}
		// impl: metrics/registry.js|MetricRegistry#pluralizeUnit
		// impl: metrics/index.js|MetricRegistry#pluralizeUnit
		'MetricRegistry#pluralizeUnit' {
			unit := met_str(arg(args, 0))
			if unit == 'GHz' {
				return volfram.Dyn(unit)
			}
			return volfram.Dyn('${unit}s')
		}
		// impl: metrics/registry.js|MetricRegistry#list
		// impl: metrics/index.js|MetricRegistry#list
		'MetricRegistry#list' {
			// В JS `list()` отдаёт `metric.toObject()` того, что лежит в
			// `store`. Обычно это живая метрика, но в спеках туда кладут и
			// литералы (`store.set("test.counter", {name, type})`,
			// `references/moleculer/test/unit/metrics/registry.spec.js`), и
			// тогда `toObject()` — это сам литерал, без описания, меток и
			// `values`. Отличить их можно по `values`: `toObject` живой
			// метрики ВСЕГДА отдаёт это поле, даже пустым.
			r := met_registry_from_self(self)
			opts := met_obj(arg(args, 0))
			// В JS одиночная строка допускается наравне с массивом:
			// `opts.types != null ? (isString(opts.types) ? [opts.types] : opts.types) : null`
			// (`references/moleculer/src/metrics/registry.js:399-412`).
			types := met_opt_str_list(met_field(opts, 'types'))
			includes := met_opt_str_list(met_field(opts, 'includes'))
			excludes := met_opt_str_list(met_field(opts, 'excludes'))
			sm := met_obj(self)
			store := met_field(sm, 'store')
			mut out := []volfram.Dyn{}
			if store is map[string]volfram.Dyn {
				for key, raw in store {
					om := met_obj(raw)
					mut mname := met_str(met_field(om, 'name'))
					if mname == '' {
						mname = key
					}
					typ := met_str(met_field(om, 'type'))
					if types.len > 0 && typ !in types {
						continue
					}
					if includes.len > 0 && !met_any_match(mname, includes) {
						continue
					}
					if excludes.len > 0 && met_any_match(mname, excludes) {
						continue
					}
					if 'values' !in om {
						out << strip_omitted(volfram.Dyn(om))
						continue
					}
					entry := r.store[key] or { continue }
					out << met_metric_object(entry)
				}
			}
			return volfram.Dyn(out)
		}
		// ─── Метрики: базовый класс ───
		// impl: metrics/types/base.js|BaseMetric#setDirty
		// impl: metrics/types/index.js|Base#setDirty
		// impl: metrics/index.js|BaseMetric#setDirty
		'BaseMetric#setDirty' {
			mut entry := met_metric_from_self(self)
			mut b := met_base_of(entry)
			b.set_dirty()
			return met_undefined()
		}
		// impl: metrics/types/base.js|BaseMetric#clearDirty
		// impl: metrics/types/index.js|Base#clearDirty
		// impl: metrics/index.js|BaseMetric#clearDirty
		'BaseMetric#clearDirty' {
			mut entry := met_metric_from_self(self)
			mut b := met_base_of(entry)
			b.clear_dirty()
			return met_undefined()
		}
		// impl: metrics/types/base.js|BaseMetric#hashingLabels
		// impl: metrics/types/index.js|Base#hashingLabels
		// impl: metrics/index.js|BaseMetric#hashingLabels
		'BaseMetric#hashingLabels' {
			// JS: `labels == null` → '' (проверка раньше обхода labelNames).
			// Пустая карта и `null` в V неразличимы после декодирования,
			// поэтому случай проверяется по исходному значению аргумента.
			raw := arg(args, 0)
			if raw is Undef || raw is volfram.NullValue {
				return volfram.Dyn('')
			}
			mut entry := met_metric_from_self(self)
			b := met_base_of(entry)
			return volfram.Dyn(b.hashing_labels(met_labels(raw)))
		}
		// impl: metrics/types/base.js|BaseMetric#get
		// impl: metrics/types/index.js|Base#get
		// impl: metrics/index.js|BaseMetric#get
		'BaseMetric#get' {
			mut entry := met_metric_from_self(self)
			labels := met_labels(arg(args, 0))
			// У гистограммы значения лежат в своей карте: JS `values.get(hash)`
			// отдаёт элемент целиком (`bucketValues`, `quantileValues`, …),
			// а не пару `{value, timestamp}`.
			if entry.typ == 'histogram' {
				if v := entry.histogram.get(labels) {
					return volfram.Dyn(met_histogram_item_map(v))
				}
				return met_undefined()
			}
			if entry.typ == 'info' {
				if v := entry.info.get(labels) {
					return met_info_value_dyn(v)
				}
				return met_undefined()
			}
			mut b := met_base_of(entry)
			if v := b.get(labels) {
				// В JS `get(labels)` — это `values.get(hash)`: если в карту
				// положили литерал (`item.values.set(hash, 12345)` в
				// `references/moleculer/test/unit/metrics/types/base.spec.js:142`),
				// вернётся он сам, а не объект значения.
				if v.has_raw && met_num(v.raw) != none {
					return v.raw
				}
				return met_value_dyn(v)
			}
			return met_undefined()
		}
		// impl: metrics/types/base.js|BaseMetric#changed
		// impl: metrics/types/index.js|Base#changed
		// impl: metrics/index.js|BaseMetric#changed
		'BaseMetric#changed' {
			mut entry := met_metric_from_self(self)
			mut b := met_base_of(entry)
			b.changed(arg(args, 0), met_labels(arg(args, 1)), met_int(arg(args, 2), 0))
			return met_undefined()
		}
		// impl: metrics/types/base.js|BaseMetric#snapshot
		// impl: metrics/types/index.js|Base#snapshot
		// impl: metrics/index.js|BaseMetric#snapshot
		'BaseMetric#snapshot' {
			mut entry := met_metric_from_self(self)
			return met_snapshot_for(mut entry)
		}
		// impl: metrics/types/base.js|BaseMetric#toObject
		// impl: metrics/types/index.js|Base#toObject
		// impl: metrics/index.js|BaseMetric#toObject
		'BaseMetric#toObject' {
			mut entry := met_metric_from_self(self)
			return met_metric_object(&entry)
		}
		// impl: metrics/types/base.js|BaseMetric#clear
		'BaseMetric#clear' {
			mut entry := met_metric_from_self(self)
			mut b := met_base_of(entry)
			b.clear()
			return met_undefined()
		}
		// ─── Метрики: gauge ───
		// impl: metrics/types/gauge.js|GaugeMetric#set
		// impl: metrics/types/index.js|Gauge#set
		// impl: metrics/index.js|GaugeMetric#set
		'GaugeMetric#set' {
			mut entry := met_metric_from_self(self)
			mut g := entry.gauge
			v := g.set(met_num(arg(args, 0)) or { 0 }, met_labels(arg(args, 1)), met_int(arg(args, 2), 0))
			return met_value_dyn(v)
		}
		// impl: metrics/types/gauge.js|GaugeMetric#increment
		// impl: metrics/types/index.js|Gauge#increment
		// impl: metrics/index.js|GaugeMetric#increment
		'GaugeMetric#increment' {
			mut entry := met_metric_from_self(self)
			mut g := entry.gauge
			v := g.increment(met_labels(arg(args, 0)), met_num(arg(args, 1)) or { 1 }, met_int(arg(args, 2), 0))
			return met_value_dyn(v)
		}
		// impl: metrics/types/gauge.js|GaugeMetric#decrement
		// impl: metrics/types/index.js|Gauge#decrement
		// impl: metrics/index.js|GaugeMetric#decrement
		'GaugeMetric#decrement' {
			mut entry := met_metric_from_self(self)
			mut g := entry.gauge
			v := g.decrement(met_labels(arg(args, 0)), met_num(arg(args, 1)) or { 1 }, met_int(arg(args, 2), 0))
			return met_value_dyn(v)
		}
		// impl: metrics/types/gauge.js|GaugeMetric#reset
		'GaugeMetric#reset' {
			mut entry := met_metric_from_self(self)
			mut g := entry.gauge
			v := g.reset(met_labels(arg(args, 0)), met_int(arg(args, 1), 0))
			return met_value_dyn(v)
		}
		// impl: metrics/types/gauge.js|GaugeMetric#resetAll
		'GaugeMetric#resetAll' {
			mut entry := met_metric_from_self(self)
			mut g := entry.gauge
			g.reset_all(met_int(arg(args, 0), 0))
			return met_undefined()
		}
		// impl: metrics/types/gauge.js|GaugeMetric#generateSnapshot
		// impl: metrics/types/index.js|Gauge#generateSnapshot
		// impl: metrics/index.js|GaugeMetric#generateSnapshot
		'GaugeMetric#generateSnapshot' {
			mut entry := met_metric_from_self(self)
			mut g := entry.gauge
			return met_gauge_snapshot_dyn(g.generate_snapshot())
		}
		// ─── Метрики: counter ───
		// impl: metrics/types/counter.js|CounterMetric#decrement
		// impl: metrics/types/index.js|Counter#decrement
		// impl: metrics/index.js|CounterMetric#decrement
		'CounterMetric#decrement' {
			mut entry := met_metric_from_self(self)
			mut c := entry.counter
			err := c.decrement(met_labels(arg(args, 0)), met_num(arg(args, 1)) or { 1 }, met_int(arg(args, 2), 0))
			if err != none {
				return err
			}
			return met_undefined()
		}
		// ─── Метрики: info ───
		// impl: metrics/types/info.js|InfoMetric#set
		// impl: metrics/types/index.js|Info#set
		// impl: metrics/index.js|InfoMetric#set
		'InfoMetric#set' {
			mut entry := met_metric_from_self(self)
			mut i := entry.info
			v := i.set(arg(args, 0), met_labels(arg(args, 1)), met_int(arg(args, 2), 0))
			return met_info_value_dyn(v)
		}
		// impl: metrics/types/info.js|InfoMetric#generateSnapshot
		// impl: metrics/types/index.js|Info#generateSnapshot
		// impl: metrics/index.js|InfoMetric#generateSnapshot
		'InfoMetric#generateSnapshot' {
			mut entry := met_metric_from_self(self)
			mut i := entry.info
			return met_info_snapshot_dyn(i.generate_snapshot())
		}
		// impl: metrics/types/info.js|InfoMetric#reset
		'InfoMetric#reset' {
			mut entry := met_metric_from_self(self)
			mut i := entry.info
			v := i.reset(met_labels(arg(args, 0)), met_int(arg(args, 1), 0))
			return met_info_value_dyn(v)
		}
		// impl: metrics/types/info.js|InfoMetric#resetAll
		'InfoMetric#resetAll' {
			mut entry := met_metric_from_self(self)
			mut i := entry.info
			i.reset_all(met_int(arg(args, 0), 0))
			return met_undefined()
		}
		// ─── Метрики: histogram ───
		// impl: metrics/types/histogram.js|HistogramMetric#createBucketValues
		// impl: metrics/types/index.js|Histogram#createBucketValues
		// impl: metrics/index.js|HistrogramMetric#createBucketValues
		'HistogramMetric#createBucketValues' {
			mut entry := met_metric_from_self(self)
			h := entry.histogram
			mut m := map[string]volfram.Dyn{}
			for key, value in h.create_bucket_values() {
				m[key] = volfram.Dyn(value)
			}
			return volfram.Dyn(m)
		}
		// impl: metrics/types/histogram.js|HistogramMetric#generateSnapshot
		// impl: metrics/types/index.js|Histogram#generateSnapshot
		// impl: metrics/index.js|HistrogramMetric#generateSnapshot
		'HistogramMetric#generateSnapshot' {
			mut entry := met_metric_from_self(self)
			mut h := entry.histogram
			return met_histogram_snapshot_dyn(h.generate_snapshot())
		}
		// impl: metrics/types/histogram.js|HistogramMetric#observe
		'HistogramMetric#observe' {
			mut entry := met_metric_from_self(self)
			mut h := entry.histogram
			item := h.observe(met_num(arg(args, 0)) or { 0 }, met_labels(arg(args, 1)),
				met_int(arg(args, 2), 0))
			// JS возвращает сам элемент хранилища, а не undefined.
			return volfram.Dyn(met_histogram_item_map(item))
		}
		// impl: metrics/types/histogram.js|HistogramMetric#reset
		'HistogramMetric#reset' {
			mut entry := met_metric_from_self(self)
			mut h := entry.histogram
			h.reset(met_labels(arg(args, 0)), met_int(arg(args, 1), 0))
			return met_undefined()
		}
		// impl: metrics/types/histogram.js|HistogramMetric#resetAll
		'HistogramMetric#resetAll' {
			mut entry := met_metric_from_self(self)
			mut h := entry.histogram
			h.reset_all(met_int(arg(args, 0), 0))
			return met_undefined()
		}
		// impl: metrics/types/histogram.js|HistogramMetric.generateLinearBuckets
		'HistogramMetric.generateLinearBuckets' {
			return volfram.Dyn(met_f64_dyn_list(volfram.metric_generate_linear_buckets(met_num(arg(args, 0)) or { 0 }, met_num(arg(args, 1)) or { 0 }, int(met_num(arg(args, 2)) or { 0 }))))
		}
		// impl: metrics/types/histogram.js|HistogramMetric.generateExponentialBuckets
		'HistogramMetric.generateExponentialBuckets' {
			return volfram.Dyn(met_f64_dyn_list(volfram.metric_generate_exponential_buckets(met_num(arg(args, 0)) or { 0 }, met_num(arg(args, 1)) or { 0 }, int(met_num(arg(args, 2)) or { 0 }))))
		}
		// impl: metrics/types/histogram.js|HistogramMetric.Bucket#add
		'HistogramMetric.Bucket#add' {
			mut b := met_quantile_bucket_from_dyn(self)
			b.add(met_num(arg(args, 0)) or { 0 })
			return volfram.Dyn(met_quantile_bucket_map(b))
		}
		// impl: metrics/types/histogram.js|HistogramMetric.Bucket#clear
		'HistogramMetric.Bucket#clear' {
			mut b := met_quantile_bucket_from_dyn(self)
			b.clear()
			return volfram.Dyn(met_quantile_bucket_map(b))
		}
		// impl: metrics/types/histogram.js|HistogramMetric.TimeWindowQuantiles#setDirty
		'HistogramMetric.TimeWindowQuantiles#setDirty' {
			mut q := met_quantile_window_from_dyn(self) or {
				return volfram.Dyn(met_quantile_state(volfram.MetricTimeWindowQuantiles{},
					met_undefined()))
			}
			q.dirty = true
			return volfram.Dyn(met_quantile_state(q, met_quantile_last_snapshot(self)))
		}
		// impl: metrics/types/histogram.js|HistogramMetric.TimeWindowQuantiles#clearDirty
		'HistogramMetric.TimeWindowQuantiles#clearDirty' {
			mut q := met_quantile_window_from_dyn(self) or {
				return volfram.Dyn(met_quantile_state(volfram.MetricTimeWindowQuantiles{},
					met_undefined()))
			}
			q.dirty = false
			return volfram.Dyn(met_quantile_state(q, met_quantile_last_snapshot(self)))
		}
		// impl: metrics/types/histogram.js|HistogramMetric.TimeWindowQuantiles#add
		'HistogramMetric.TimeWindowQuantiles#add' {
			mut q := met_quantile_window_from_dyn(self) or {
				return volfram.Dyn(met_quantile_state(volfram.MetricTimeWindowQuantiles{},
					met_undefined()))
			}
			q.add(met_num(arg(args, 0)) or { 0 })
			return volfram.Dyn(met_quantile_state(q, met_quantile_last_snapshot(self)))
		}
		// impl: metrics/types/histogram.js|HistogramMetric.TimeWindowQuantiles#rotate
		'HistogramMetric.TimeWindowQuantiles#rotate' {
			mut q := met_quantile_window_from_dyn(self) or {
				return volfram.Dyn(met_quantile_state(volfram.MetricTimeWindowQuantiles{},
					met_undefined()))
			}
			q.rotate()
			return volfram.Dyn(met_quantile_state(q, met_quantile_last_snapshot(self)))
		}
		// impl: metrics/types/histogram.js|HistogramMetric.TimeWindowQuantiles#snapshot
		'HistogramMetric.TimeWindowQuantiles#snapshot' {
			mut q := met_quantile_window_from_dyn(self) or {
				return met_undefined()
			}
			return met_quantile_snapshot_dyn(q.snapshot())
		}
		// ─── Метрики: репортёры ───
		// impl: metrics/reporters/base.js|MetricBaseReporter#matchMetricName
		// impl: metrics/reporters/index.js|Base#matchMetricName
		'MetricBaseReporter#matchMetricName' {
			r := met_reporter('Base', self)!
			rv := r.value
			if rv is volfram.MetricBaseReporter {
				return volfram.Dyn(rv.match_metric_name(met_str(arg(args, 0))))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/base.js|MetricBaseReporter#formatMetricName
		// impl: metrics/reporters/index.js|Base#formatMetricName
		'MetricBaseReporter#formatMetricName' {
			r := met_reporter('Base', self)!
			rv := r.value
			if rv is volfram.MetricBaseReporter {
				return volfram.Dyn(rv.format_metric_name(met_str(arg(args, 0))))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/base.js|MetricBaseReporter#formatLabelName
		// impl: metrics/reporters/index.js|Base#formatLabelName
		'MetricBaseReporter#formatLabelName' {
			r := met_reporter('Base', self)!
			rv := r.value
			if rv is volfram.MetricBaseReporter {
				return volfram.Dyn(rv.format_label_name(met_str(arg(args, 0))))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/base.js|MetricBaseReporter#init
		// impl: metrics/reporters/index.js|Base#init
		'MetricBaseReporter#init' {
			mut r := met_reporter('Base', self)!
			rv := r.value
			if rv is volfram.MetricBaseReporter {
				mut rep := rv
				rep.init(met_field(met_obj(self), 'registry'))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/console.js|ConsoleReporter#labelsToStr
		// impl: metrics/reporters/index.js|Console#labelsToStr
		'ConsoleReporter#labelsToStr' {
			r := met_reporter('Console', self)!
			rv := r.value
			if rv is volfram.ConsoleReporter {
				return volfram.Dyn(rv.labels_to_str(met_labels(arg(args, 0))))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/console.js|ConsoleReporter#init
		// impl: metrics/reporters/index.js|Console#init
		'ConsoleReporter#init' {
			mut r := met_reporter('Console', self)!
			rv := r.value
			if rv is volfram.ConsoleReporter {
				mut rep := rv
				rep.init(met_field(met_obj(self), 'registry'))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/csv.js|CSVReporter#labelsToStr
		// impl: metrics/reporters/index.js|CSV#labelsToStr
		'CSVReporter#labelsToStr' {
			r := met_reporter('CSV', self)!
			rv := r.value
			if rv is volfram.CsvReporter {
				return volfram.Dyn(rv.labels_to_str(met_labels(arg(args, 0))))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/csv.js|CSVReporter#init
		// impl: metrics/reporters/index.js|CSV#init
		'CSVReporter#init' {
			mut r := met_reporter('CSV', self)!
			rv := r.value
			if rv is volfram.CsvReporter {
				mut rep := rv
				rep.init(met_field(met_obj(self), 'registry'))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/datadog.js|DatadogReporter#escapeLabelValue
		// impl: metrics/reporters/index.js|Datadog#escapeLabelValue
		'DatadogReporter#escapeLabelValue' {
			r := met_reporter('Datadog', self)!
			rv := r.value
			v := arg(args, 0)
			if rv is volfram.DatadogReporter {
				// В JS нестроковое значение возвращается как есть
				// (`if (typeof str == "string") … return str`), а метод порта
				// типизирован как `string`; поэтому нестроку отдаём напрямую.
				if v is string {
					return volfram.Dyn(rv.escape_label_value(v))
				}
				return v
			}
			return met_undefined()
		}
		// impl: metrics/reporters/datadog.js|DatadogReporter#labelsToTags
		// impl: metrics/reporters/index.js|Datadog#labelsToTags
		'DatadogReporter#labelsToTags' {
			r := met_reporter('Datadog', self)!
			rv := r.value
			if rv is volfram.DatadogReporter {
				mut tags := []volfram.Dyn{}
				for tag in rv.labels_to_tags(met_labels(arg(args, 0))) {
					tags << volfram.Dyn(tag)
				}
				return volfram.Dyn(tags)
			}
			return met_undefined()
		}
		// impl: metrics/reporters/datadog.js|DatadogReporter#posixTimestamp
		// impl: metrics/reporters/index.js|Datadog#posixTimestamp
		'DatadogReporter#posixTimestamp' {
			// JS: `Math.round(timestamp / 1000)`.
			ts := met_num(arg(args, 0)) or { 0 }
			return volfram.Dyn(i64(ts / 1000 + 0.5))
		}
		// impl: metrics/reporters/datadog.js|DatadogReporter#init
		// impl: metrics/reporters/index.js|Datadog#init
		'DatadogReporter#init' {
			mut r := met_reporter('Datadog', self)!
			rv := r.value
			if rv is volfram.DatadogReporter {
				mut rep := rv
				rep.init(met_field(met_obj(self), 'registry'))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/prometheus.js|PrometheusReporter#escapeLabelValue
		// impl: metrics/reporters/index.js|Prometheus#escapeLabelValue
		'PrometheusReporter#escapeLabelValue' {
			r := met_reporter('Prometheus', self)!
			rv := r.value
			v := arg(args, 0)
			if rv is volfram.PrometheusReporter {
				if v is string {
					return volfram.Dyn(rv.escape_label_value(v))
				}
				return v
			}
			return met_undefined()
		}
		// impl: metrics/reporters/prometheus.js|PrometheusReporter#labelsToStr
		// impl: metrics/reporters/index.js|Prometheus#labelsToStr
		'PrometheusReporter#labelsToStr' {
			r := met_reporter('Prometheus', self)!
			rv := r.value
			if rv is volfram.PrometheusReporter {
				return volfram.Dyn(rv.labels_to_str(met_labels(arg(args, 0)), met_labels(arg(args, 1))))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/statsd.js|StatsDReporter#escapeLabelValue
		// impl: metrics/reporters/index.js|StatsD#escapeLabelValue
		'StatsDReporter#escapeLabelValue' {
			r := met_reporter('StatsD', self)!
			rv := r.value
			v := arg(args, 0)
			if rv is volfram.StatsdReporter {
				if v is string {
					return volfram.Dyn(rv.escape_label_value(v))
				}
				return v
			}
			return met_undefined()
		}
		// impl: metrics/reporters/statsd.js|StatsDReporter#labelsToTags
		// impl: metrics/reporters/index.js|StatsD#labelsToTags
		'StatsDReporter#labelsToTags' {
			r := met_reporter('StatsD', self)!
			rv := r.value
			if rv is volfram.StatsdReporter {
				return volfram.Dyn(rv.labels_to_tags(met_labels(arg(args, 0))))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/statsd.js|StatsDReporter#init
		// impl: metrics/reporters/index.js|StatsD#init
		'StatsDReporter#init' {
			mut r := met_reporter('StatsD', self)!
			rv := r.value
			if rv is volfram.StatsdReporter {
				mut rep := rv
				rep.init(met_field(met_obj(self), 'registry'))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/event.js|EventReporter#init
		// impl: metrics/reporters/index.js|Event#init
		'EventReporter#init' {
			mut r := met_reporter('Event', self)!
			rv := r.value
			if rv is volfram.EventReporter {
				mut rep := rv
				rep.init(met_field(met_obj(self), 'registry'))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/statsd.js|StatsDReporter#generateStatDLine
		// impl: metrics/reporters/index.js|StatsD#generateStatDLine
		'StatsDReporter#generateStatDLine' {
			r := met_reporter('StatsD', self)!
			rv := r.value
			if rv is volfram.StatsdReporter {
				metric := met_report_item_from_dyn(arg(args, 0))
				value := met_report_value_from_dyn(arg(args, 1))
				mut last_value := 0.0
				mut has_last := false
				if l := met_num(arg(args, 2)) {
					last_value = l
					has_last = true
				}
				line := rv.generate_line(&metric, &value, last_value, has_last) or {
					return met_undefined()
				}
				return volfram.Dyn(line)
			}
			return met_undefined()
		}
		// ─── Метрики: скорости ───
		// impl: metrics/rates.js|MetricRate#update
		'MetricRate#update' {
			mut r := met_rates_from_self(self)
			r.update(met_num(arg(args, 0)) or { 0 })
			return met_undefined()
		}
		// impl: metrics/rates.js|MetricRate#tick
		'MetricRate#tick' {
			mut r := met_rates_from_self(self)
			r.tick()
			return met_undefined()
		}
		// impl: metrics/rates.js|MetricRate#reset
		'MetricRate#reset' {
			mut r := met_rates_from_self(self)
			r.reset()
			return met_undefined()
		}
		// impl: metrics/reporters/csv.js|CSVReporter#getFilename
		// impl: metrics/reporters/index.js|CSV#getFilename
		'CSVReporter#getFilename' {
			r := met_reporter('CSV', self)!
			rv := r.value
			if rv is volfram.CsvReporter {
				// `this.folder` появляется только в `init()` (JS:
				// `path.resolve(this.opts.folder)`), а `getFilename` читает
				// именно его; в опциях конструктора абсолютного пути нет.
				mut rep := rv
				folder := met_str(met_field(met_obj(self), 'folder'))
				if folder != '' {
					rep.folder = folder
				}
				metric_name := met_str(met_field(met_obj(arg(args, 0)), 'name'))
				value := volfram.MetricReportValue{
					labels: met_labels(met_field(met_obj(arg(args, 1)), 'labels'))
				}
				metric := volfram.MetricReportItem{
					name: metric_name
				}
				return volfram.Dyn(rep.get_filename(&metric, &value, metric_name))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/statsd.js|StatsDReporter#generateStatsDSeries
		// impl: metrics/reporters/index.js|StatsD#generateStatsDSeries
		'StatsDReporter#generateStatsDSeries' {
			// Серии строятся по `this.registry.list({types, includes, excludes})`
			// (`references/moleculer/src/metrics/reporters/statsd.js:130-146`).
			// Реестр восстанавливается из снимка `self.registry`: у отчёта он
			// приходит целиком, вместе с `store`.
			r := met_reporter('StatsD', self)!
			rv := r.value
			if rv is volfram.StatsdReporter {
				mut rep := rv
				sm := met_obj(self)
				reg := met_registry_from_self(met_field(sm, 'registry'))
				ropts := met_obj(met_field(sm, 'opts'))
				items := reg.list(volfram.MetricListOptions{
					types:    met_opt_str_list(met_field(ropts, 'types'))
					includes: met_opt_str_list(met_field(ropts, 'includes'))
					excludes: met_opt_str_list(met_field(ropts, 'excludes'))
				})
				return volfram.Dyn(met_str_dyn_list(rep.generate_series(items)))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/statsd.js|StatsDReporter#send
		// impl: metrics/reporters/index.js|StatsD#send
		'StatsDReporter#send' {
			mut r := met_reporter('StatsD', self)!
			rv := r.value
			if rv is volfram.StatsdReporter {
				mut rep := rv
				rep.send(ser_bytes(arg(args, 0)).bytestr())
			}
			return met_undefined()
		}
		// impl: metrics/reporters/statsd.js|StatsDReporter#sendChunks
		// impl: metrics/reporters/index.js|StatsD#sendChunks
		'StatsDReporter#sendChunks' {
			mut r := met_reporter('StatsD', self)!
			rv := r.value
			if rv is volfram.StatsdReporter {
				mut rep := rv
				rep.send_chunks(met_str_list(arg(args, 0)))
			}
			return met_undefined()
		}
		// impl: metrics/types/histogram.js|HistogramMetric#resetItem
		'HistogramMetric#resetItem' {
			mut entry := met_metric_from_self(self)
			mut h := entry.histogram
			src := met_obj(arg(args, 0))
			item := met_histogram_value_from_dyn(arg(args, 0))
			out := h.reset_item(item, met_int(arg(args, 1), 0))
			// JS `resetItem` меняет ПЕРЕДАННЫЙ объект: он выставляет только
			// `timestamp/sum/count/lastValue` и, если настроены, бакеты с
			// окном квантилей. Поля вроде `labels` остаются как были (или
			// отсутствуют, если элемент был `{}`).
			mut res := map[string]volfram.Dyn{}
			for k, v in src {
				res[k] = v
			}
			res['timestamp'] = volfram.Dyn(out.timestamp)
			res['sum'] = volfram.Dyn(out.sum)
			res['count'] = volfram.Dyn(out.count)
			res['lastValue'] = met_null()
			if out.has_buckets {
				mut b := map[string]volfram.Dyn{}
				for k, v in out.bucket_values {
					b[k] = volfram.Dyn(v)
				}
				res['bucketValues'] = volfram.Dyn(b)
			}
			if out.has_quantiles {
				res['quantileValues'] = volfram.Dyn(met_quantile_window_map(out.quantile_values))
			}
			return volfram.Dyn(res)
		}
		// impl: metrics/types/histogram.js|HistogramMetric#generateItemSnapshot
		// impl: metrics/types/index.js|Histogram#generateItemSnapshot
		// impl: metrics/index.js|HistrogramMetric#generateItemSnapshot
		'HistogramMetric#generateItemSnapshot' {
			// В JS (`references/moleculer/src/metrics/types/histogram.js:164-186`)
			// снимок одного набора собирается из элемента карты и `key`;
			// `buckets`/`quantiles`/`rate` добавляются только при наличии.
			entry := met_metric_from_self(self)
			h := entry.histogram
			item := met_histogram_value_from_dyn(arg(args, 0))
			key := met_str(arg(args, 1))
			return volfram.Dyn(met_histogram_value_map(h.generate_item_snapshot(item, key)))
		}
		// impl: metrics/reporters/csv.js|CSVReporter#flush
		// impl: metrics/reporters/index.js|CSV#flush
		'CSVReporter#flush' {
			// Эталон (`references/moleculer/src/metrics/reporters/csv.js:132-190`)
			// пишет файлы в `this.opts.folder` и возвращает `undefined`.
			// Каталог отчётов уводится в `.tmp`: сверяется только результат,
			// а писать в корень рабочего дерева незачем.
			mut r := met_reporter('CSV', self)!
			rv := r.value
			if rv is volfram.CsvReporter {
				mut rep := rv
				if !rep.opts.folder.starts_with('/') {
					rep.opts.folder = '.tmp/csvreports'
				}
				rep.flush(met_report_items(self))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/statsd.js|StatsDReporter#flush
		// impl: metrics/reporters/index.js|StatsD#flush
		'StatsDReporter#flush' {
			// Эталон (`references/moleculer/src/metrics/reporters/statsd.js:69-75`)
			// строит серии и отправляет их пачками; в порте `send` только
			// складывает пакеты в буфер, поэтому сеть не нужна.
			mut r := met_reporter('StatsD', self)!
			rv := r.value
			if rv is volfram.StatsdReporter {
				mut rep := rv
				rep.flush(met_report_items(self))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/event.js|EventReporter#sendEvent
		// impl: metrics/reporters/index.js|Event#sendEvent
		'EventReporter#sendEvent' {
			// Эталон (`references/moleculer/src/metrics/reporters/event.js:40-70`)
			// публикует событие со снимком реестра и возвращает `undefined`.
			mut r := met_reporter('Event', self)!
			rv := r.value
			if rv is volfram.EventReporter {
				mut rep := rv
				rep.send_event(met_report_items(self))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/console.js|ConsoleReporter#print
		// impl: metrics/reporters/index.js|Console#print
		'ConsoleReporter#print' {
			// Эталон (`references/moleculer/src/metrics/reporters/console.js:30-90`)
			// печатает строки в stdout и возвращает `undefined`; в порте
			// строки возвращает `print_metrics`, поэтому они лишь строятся.
			mut r := met_reporter('Console', self)!
			rv := r.value
			if rv is volfram.ConsoleReporter {
				mut rep := rv
				rep.print_metrics(met_report_items(self))
			}
			return met_undefined()
		}
		// impl: metrics/reporters/csv.js|CSVReporter#writeRow
		// impl: metrics/reporters/index.js|CSV#writeRow
		'CSVReporter#writeRow' {
			// Эталон (`references/moleculer/src/metrics/reporters/csv.js:95-130`)
			// дописывает строку в файл и возвращает `undefined`. Имя файла
			// уводится в `.tmp` по той же причине, что и у `flush`.
			mut r := met_reporter('CSV', self)!
			rv := r.value
			if rv is volfram.CsvReporter {
				mut rep := rv
				mut fname := met_str(arg(args, 0))
				if !fname.starts_with('/') {
					fname = '.tmp/csvreports/' + fname
				}
				rep.write_row(fname, met_str_list(arg(args, 1)), met_str_list(arg(args, 2))) or {}
			}
			return met_undefined()
		}
		// impl: metrics/reporters/prometheus.js|PrometheusReporter#generatePrometheusResponse
		// impl: metrics/reporters/index.js|Prometheus#generatePrometheusResponse
		'PrometheusReporter#generatePrometheusResponse', 'Prometheus#generatePrometheusResponse' {
			// Эталон (`references/moleculer/src/metrics/reporters/prometheus.js:206-215`)
			// собирает текст из `registry.list()`, отсортированного по имени.
			r := met_reporter('Prometheus', self)!
			rv := r.value
			if rv is volfram.PrometheusReporter {
				return volfram.Dyn(rv.generate_response(met_report_items(self)))
			}
			return volfram.Dyn('')
		}
		// impl: metrics/reporters/datadog.js|DatadogReporter#generateDatadogSeries
		// impl: metrics/reporters/index.js|Datadog#generateDatadogSeries
		'DatadogReporter#generateDatadogSeries', 'Datadog#generateDatadogSeries' {
			// Эталон (`references/moleculer/src/metrics/reporters/datadog.js:238-244`)
			// отдаёт массив серий `{metric, type, points, tags, host}`. Точки
			// содержат `Date.now()`, подменённый в спеке часами `lolex`,
			// поэтому результат считается недетерминируемым.
			r := met_reporter('Datadog', self)!
			rv := r.value
			if rv is volfram.DatadogReporter {
				mut out := []volfram.Dyn{}
				for series in rv.generate_series(met_report_items(self)) {
					out << volfram.Dyn(met_series_map(series))
				}
				return volfram.Dyn(out)
			}
			return volfram.Dyn([]volfram.Dyn{})
		}
		// impl: metrics/commons.js|registerCommonMetrics
		'registerCommonMetrics' {
			// Эталон (`references/moleculer/src/metrics/commons.js:22-40`)
			// регистрирует процессные метрики; результат — `undefined`.
			mut reg := volfram.new_metric_registry('', none)
			volfram.register_common_metrics(mut reg) or {}
			return met_undefined()
		}
		else {
			return error('нет резолвера для ${op}')
		}
	}
}

// is_nondeterministic_result_metrics — в результате подменённые часы.
//
// `generateDatadogSeries` берёт `Date.now()`, а спека ставит
// `lolex.install({ now: 12345678000 })` и ждёт точки `[[12345678, …]]`
// (`references/moleculer/test/unit/metrics/reporters/datadog.spec.js:187-239`).
// Значение часов проводом не передаётся.
fn is_nondeterministic_result_metrics(mod string, op string, args []volfram.Dyn, want volfram.Dyn) bool {
	_ = mod
	_ = args
	_ = want
	// Подменённые моком методы отсекает захват (`mocked` в
	// `scripts/parity/recorder.js`); здесь остаётся то, что видно по
	// самому результату: точки серий Datadog содержат `Date.now()`,
	// а спека подменяет часы `lolex.install({ now: 12345678000 })`
	// (`references/moleculer/test/unit/metrics/reporters/datadog.spec.js:191`).
	return op == 'DatadogReporter#generateDatadogSeries' || op == 'Datadog#generateDatadogSeries'
}

// met_any_match — хотя бы одна маска подходит к имени (`match` из JS).
fn met_any_match(name string, patterns []string) bool {
	for pattern in patterns {
		if met_match(name, pattern) {
			return true
		}
	}
	return false
}

// met_match — `match` из moleculer (`*` — любая подстрока).
fn met_match(name string, pattern string) bool {
	parts := pattern.split('*')
	if parts.len == 1 {
		return name == pattern
	}
	mut pos := 0
	for i, part in parts {
		if part == '' {
			continue
		}
		idx := name[pos..].index(part) or { return false }
		if i == 0 && idx != 0 {
			return false
		}
		pos += idx + part.len
	}
	if last := parts[parts.len - 1] {
		return last == '' || name.ends_with(last)
	}
	return true
}
