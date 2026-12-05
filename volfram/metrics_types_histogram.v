module volfram

// Порт `src/metrics/types/histogram.js` из MoleculerJS v0.15.2.
//
// `HistogramMetric` — гистограмма наблюдений: `count`, `sum`, `lastValue`,
// необязательные бакеты (линейные, экспоненциальные, явный список или
// дефолтные), необязательные квантили со скользящим окном (`maxAgeSeconds` /
// `ageBuckets`) и необязательный rate-счётчик.
//
// В V наследования нет, поэтому `MetricHistogram` встраивает `MetricBase`
// (см. `metrics_types_base.v`), но перекрывает поле `values`: у базы значения
// числовые (`MetricBaseValue`), а у гистограммы — `MetricHistogramValue`
// (count/sum/lastValue/бакеты/квантили). Карта базы остаётся пустой.
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * `registry.opts.default*` заменены полями опций `default_buckets`,
//     `default_quantiles`, `default_max_age_seconds`, `default_age_buckets`
//     (реестр ещё не портирован); если они пусты — берутся константы
//     `metric_histogram_default_*`, совпадающие с дефолтами `registry.js`;
//   * `lastValue = null` выражено флагом `has_last_value`; снимок квантилей —
//     структурой `MetricQuantileSnapshot` с флагами `has_min`/`has_mean`/…;
//     `null`-значения JS в V отсутствуют;
//   * `setTimeout`-ротация кольцевого буфера заменена ленивой ротацией по
//     часам (`maybe_rotate`) внутри `add`/`snapshot` плюс публичный `rotate()`
//     для тестов; состояние в `?T`-полях не хранится (правило V №18);
//   * `resetItem` в JS мутирует элемент, здесь возвращает новое значение
//     (`MetricHistogramValue` — value-тип);
//   * `buckets: true` — флаг `use_default_buckets`, `quantiles: true` —
//     `use_default_quantiles` (в JS сравнение с `true`);
//   * статические `generateLinearBuckets`/`generateExponentialBuckets`
//     вынесены в свободные функции `metric_generate_linear_buckets` /
//     `metric_generate_exponential_buckets`;
//   * добавлены `get`/`has`/`get_all` (алиас `snapshot`) и `set_any` (для
//     `MetricHandle` из `metrics_commons.v`, где set = observe).

import math
import time

// metric_histogram_default_buckets — дефолтные границы бакетов
// (JS: `registry.opts.defaultBuckets` в `registry.js`, миллисекунды).
pub const metric_histogram_default_buckets = [1.0, 5.0, 10.0, 25.0, 50.0, 100.0, 250.0,
	500.0, 1000.0, 2500.0, 5000.0, 10000.0]

// metric_histogram_default_quantiles — дефолтные квантили
// (JS: `registry.opts.defaultQuantiles`).
pub const metric_histogram_default_quantiles = [0.5, 0.9, 0.95, 0.99, 0.999]

// metric_histogram_default_max_age_seconds — окно квантилей по умолчанию
// (JS: `registry.opts.defaultMaxAgeSeconds`).
pub const metric_histogram_default_max_age_seconds = 60.0

// metric_histogram_default_age_buckets — число бакетов окна по умолчанию
// (JS: `registry.opts.defaultAgeBuckets`).
pub const metric_histogram_default_age_buckets = 10

// MetricLinearBuckets — параметры линейных бакетов
// (JS: `opts.linearBuckets = { start, width, count }`).
pub struct MetricLinearBuckets {
pub mut:
	start f64
	width f64
	count int
}

// MetricExponentialBuckets — параметры экспоненциальных бакетов
// (JS: `opts.exponentialBuckets = { start, factor, count }`).
pub struct MetricExponentialBuckets {
pub mut:
	start  f64
	factor f64
	count  int
}

// MetricHistogramOptions — опции гистограммы: `BaseMetricOptions` + бакеты,
// квантили, окно и rate (JS: HistogramMetricOptions extends BaseMetricOptions).
pub struct MetricHistogramOptions {
	MetricBaseOptions
pub mut:
	// buckets — явный список границ (JS: `buckets: [..]`).
	buckets []f64
	// use_default_buckets — JS: `buckets: true`.
	use_default_buckets bool
	// linear_buckets + has_linear_buckets — JS: `linearBuckets: {…}`.
	linear_buckets     MetricLinearBuckets
	has_linear_buckets bool
	// exponential_buckets + has_exponential_buckets — JS: `exponentialBuckets: {…}`.
	exponential_buckets     MetricExponentialBuckets
	has_exponential_buckets bool

	// quantiles — явный список квантилей (JS: `quantiles: [..]`).
	quantiles []f64
	// use_default_quantiles — JS: `quantiles: true`.
	use_default_quantiles bool
	max_age_seconds       f64
	age_buckets           int
	rate                  bool

	// Замена `registry.opts.default*` (реестр не портирован).
	default_buckets         []f64
	default_quantiles       []f64
	default_max_age_seconds f64
	default_age_buckets     int
}

// MetricQuantileBucket — один бакет кольцевого буфера квантилей
// (JS: class Bucket).
pub struct MetricQuantileBucket {
pub mut:
	count   i64
	samples []f64
}

// add — добавить наблюдение в бакет (JS: Bucket.add).
pub fn (mut b MetricQuantileBucket) add(value f64) {
	b.samples << value
	b.count++
}

// clear — очистить бакет (JS: Bucket.clear).
pub fn (mut b MetricQuantileBucket) clear() {
	b.count = 0
	b.samples = []f64{}
}

// MetricQuantileSnapshot — снимок окна квантилей
// (JS: объект `{ min, mean, variance, stdDev, max, quantiles }`, где
// отсутствующие значения — `null`). Флаги `has_*` заменяют `null`.
pub struct MetricQuantileSnapshot {
pub mut:
	min          f64
	has_min      bool
	mean         f64
	has_mean     bool
	variance     f64
	has_variance bool
	std_dev      f64
	has_std_dev  bool
	max          f64
	has_max      bool
	// quantiles — квантиль → значение; ключ — число в строке (`'0.5'`).
	quantiles map[string]f64
}

// MetricTimeWindowQuantiles — скользящее окно квантилей
// (JS: class TimeWindowQuantiles).
//
// Кольцевой буфер из `age_buckets` бакетов; каждые
// `max_age_seconds / age_buckets` секунд текущий бакет очищается и курсор
// сдвигается. В JS сдвиг делает `setTimeout`, здесь — `maybe_rotate` по
// реальному времени (и `rotate()` явно).
pub struct MetricTimeWindowQuantiles {
pub mut:
	quantiles       []f64
	max_age_seconds f64
	age_buckets     int
	ring_buckets    []MetricQuantileBucket
	current_bucket  int
	// interval_ms — период ротации в миллисекундах.
	interval_ms    f64
	last_rotate_ms i64
	dirty          bool
	snapshot_cache MetricQuantileSnapshot
	has_snapshot   bool
}

// new_metric_time_window_quantiles — конструктор окна квантилей
// (JS: new TimeWindowQuantiles(metric, quantiles, maxAgeSeconds, ageBuckets)).
pub fn new_metric_time_window_quantiles(quantiles []f64, max_age_seconds f64, age_buckets int) MetricTimeWindowQuantiles {
	age := if age_buckets > 0 { age_buckets } else { metric_histogram_default_age_buckets }
	mut buckets := []MetricQuantileBucket{cap: age}
	for _ in 0 .. age {
		buckets << MetricQuantileBucket{
			samples: []f64{}
		}
	}
	mut q := MetricTimeWindowQuantiles{
		quantiles:       quantiles.clone()
		max_age_seconds: max_age_seconds
		age_buckets:     age
		ring_buckets:    buckets
		current_bucket:  -1
		interval_ms:     max_age_seconds * 1000.0 / f64(age)
		last_rotate_ms:  time.now().unix_milli()
		dirty:           true
		snapshot_cache:  MetricQuantileSnapshot{
			quantiles: map[string]f64{}
		}
		has_snapshot: false
	}
	// JS: constructor → this.rotate() — текущий бакет 0.
	q.rotate()
	return q
}

// rotate — сдвинуть кольцевой буфер на один шаг (JS: rotate()).
pub fn (mut q MetricTimeWindowQuantiles) rotate() {
	// Незаполненное окно (нулевое значение структуры) в JS недостижимо:
	// его всегда создаёт конструктор. В V такое значение может прийти из
	// восстановленного состояния, поэтому без буфера просто выходим —
	// иначе `% 0` и обращение к пустому массиву.
	if q.age_buckets <= 0 || q.ring_buckets.len == 0 {
		return
	}
	q.current_bucket = (q.current_bucket + 1) % q.age_buckets
	mut b := q.ring_buckets[q.current_bucket]
	b.clear()
	q.ring_buckets[q.current_bucket] = b
	q.last_rotate_ms = time.now().unix_milli()
	q.dirty = true
}

// maybe_rotate — выполнить все ротации, срок которых наступил к `now` (мс).
// Замена `setTimeout` из JS: без таймеров и без глобального состояния.
fn (mut q MetricTimeWindowQuantiles) maybe_rotate(now i64) {
	if q.interval_ms <= 0.0 {
		return
	}
	elapsed := now - q.last_rotate_ms
	if elapsed < i64(q.interval_ms) {
		return
	}
	steps := int(f64(elapsed) / q.interval_ms)
	if steps >= q.age_buckets {
		// Окно целиком устарело — очищаем все бакеты.
		for i in 0 .. q.age_buckets {
			mut b := q.ring_buckets[i]
			b.clear()
			q.ring_buckets[i] = b
		}
		q.current_bucket = (q.current_bucket + steps % q.age_buckets) % q.age_buckets
	} else {
		for _ in 0 .. steps {
			q.current_bucket = (q.current_bucket + 1) % q.age_buckets
			mut b := q.ring_buckets[q.current_bucket]
			b.clear()
			q.ring_buckets[q.current_bucket] = b
		}
	}
	q.last_rotate_ms += i64(f64(steps) * q.interval_ms)
	q.dirty = true
}

// add — добавить наблюдение в текущий бакет (JS: add(value)).
pub fn (mut q MetricTimeWindowQuantiles) add(value f64) {
	q.maybe_rotate(time.now().unix_milli())
	// Незаполненное окно — см. `rotate()`: наблюдение записывать некуда,
	// но и падать нельзя.
	if q.age_buckets <= 0 || q.ring_buckets.len == 0 {
		return
	}
	// Окно, восстановленное из снимка до первой ротации, держит `-1`
	// (см. `met_quantile_window_from_dyn`): писать некуда, пока бакет не
	// выбран. В JS такое состояние недостижимо — конструктор сразу ротирует.
	if q.current_bucket < 0 || q.current_bucket >= q.ring_buckets.len {
		q.rotate()
	}
	mut b := q.ring_buckets[q.current_bucket]
	b.add(value)
	q.ring_buckets[q.current_bucket] = b
	q.dirty = true
}

// snapshot — min/mean/variance/stdDev/max/квантили по всем бакетам окна
// (JS: snapshot()). Результат кешируется до следующего `add`/`rotate`.
pub fn (mut q MetricTimeWindowQuantiles) snapshot() MetricQuantileSnapshot {
	if !q.dirty && q.has_snapshot {
		return q.snapshot_cache
	}
	q.maybe_rotate(time.now().unix_milli())

	mut samples := []f64{}
	for b in q.ring_buckets {
		samples << b.samples
	}
	samples.sort()
	n := samples.len

	mut snap := MetricQuantileSnapshot{
		quantiles: map[string]f64{}
	}
	if n > 0 {
		mut total := 0.0
		for s in samples {
			total += s
		}
		mean := total / f64(n)
		snap.min = samples[0]
		snap.has_min = true
		snap.max = samples[n - 1]
		snap.has_max = true
		snap.mean = mean
		snap.has_mean = true
		if n > 1 {
			mut acc := 0.0
			for s in samples {
				d := s - mean
				acc += d * d
			}
			variance := acc / f64(n - 1)
			snap.variance = variance
			snap.has_variance = true
			// JS: variance ? Math.sqrt(variance) : null.
			if variance > 0.0 {
				snap.std_dev = math.sqrt(variance)
				snap.has_std_dev = true
			}
		}
		// JS: samples[Math.ceil(q * samples.length) - 1].
		for qv in q.quantiles {
			mut idx := int(math.ceil(qv * f64(n))) - 1
			if idx < 0 {
				idx = 0
			}
			if idx >= n {
				idx = n - 1
			}
			snap.quantiles[metric_number_str(qv)] = samples[idx]
		}
	}

	q.snapshot_cache = snap
	q.has_snapshot = true
	q.dirty = false
	return snap
}

// MetricHistogramValue — значение гистограммы для набора меток
// (JS: элемент `this.values`: `{ labels, count, sum, lastValue, timestamp,
// bucketValues?, quantileValues?, rate? }`).
pub struct MetricHistogramValue {
pub mut:
	labels map[string]Dyn
	count  i64
	sum    f64
	// last_value + has_last_value заменяют `lastValue = null`.
	last_value     f64
	has_last_value bool
	timestamp      i64
	// bucket_values — граница (в строке) → число наблюдений `<= границы`.
	bucket_values map[string]i64
	has_buckets   bool
	// quantile_values — окно квантилей набора меток.
	quantile_values MetricTimeWindowQuantiles
	has_quantiles   bool
	has_rate        bool
	rate            f64
}

// MetricHistogramSnapshotValue — элемент снимка (JS: HistogramMetricSnapshot).
// Квантили и статистика окна «расплющены» в элемент, как `Object.assign`
// в `generateItemSnapshot`; `has_*` заменяют `null`.
pub struct MetricHistogramSnapshotValue {
pub mut:
	key            string
	labels         map[string]Dyn
	count          i64
	sum            f64
	last_value     f64
	has_last_value bool
	timestamp      i64
	buckets        map[string]i64
	has_buckets    bool
	min            f64
	has_min        bool
	mean           f64
	has_mean       bool
	variance       f64
	has_variance   bool
	std_dev        f64
	has_std_dev    bool
	max            f64
	has_max        bool
	quantiles      map[string]f64
	has_quantiles  bool
	has_rate       bool
	rate           f64
}

// MetricHistogram — гистограмма (JS: class HistogramMetric extends BaseMetric).
pub struct MetricHistogram {
	MetricBase
pub mut:
	// values перекрывает `MetricBase.values` (там f64-значения): у гистограммы
	// значение — `MetricHistogramValue`. Одноимённое поле базы остаётся пустым.
	values map[string]MetricHistogramValue

	buckets         []f64
	has_buckets     bool
	quantiles       []f64
	has_quantiles   bool
	max_age_seconds f64
	age_buckets     int

	histogram_snapshot     []MetricHistogramSnapshotValue
	has_histogram_snapshot bool
}

// new_metric_histogram — конструктор `new HistogramMetric(opts, registry)`.
// Второй аргумент JS (registry) заменён колбэком `changed_cb` в базе.
pub fn new_metric_histogram(opts MetricHistogramOptions) MetricHistogram {
	mut h := MetricHistogram{
		MetricBase:             new_metric_base(opts.MetricBaseOptions)
		values:                 map[string]MetricHistogramValue{}
		buckets:                []f64{}
		has_buckets:            false
		quantiles:              []f64{}
		has_quantiles:          false
		max_age_seconds:        0.0
		age_buckets:            0
		histogram_snapshot:     []MetricHistogramSnapshotValue{}
		has_histogram_snapshot: false
	}
	// JS: this.type = METRIC.TYPE_HISTOGRAM — тип не берётся из opts.
	h.MetricBase.typ = metric_type_histogram

	// Бакеты: linearBuckets → exponentialBuckets → buckets[] → buckets: true.
	// Порядок ветвей — как в JS.
	if opts.has_linear_buckets {
		h.buckets = metric_generate_linear_buckets(opts.linear_buckets.start,
			opts.linear_buckets.width, opts.linear_buckets.count)
		h.has_buckets = true
	} else if opts.has_exponential_buckets {
		h.buckets = metric_generate_exponential_buckets(opts.exponential_buckets.start,
			opts.exponential_buckets.factor, opts.exponential_buckets.count)
		h.has_buckets = true
	} else if opts.buckets.len > 0 {
		h.buckets = opts.buckets.clone()
		h.has_buckets = true
	} else if opts.use_default_buckets {
		def := if opts.default_buckets.len > 0 {
			opts.default_buckets
		} else {
			metric_histogram_default_buckets
		}
		h.buckets = def.clone()
		h.has_buckets = true
	}
	if h.has_buckets {
		h.buckets.sort()
	}

	// Квантили: явный список → quantiles: true.
	if opts.quantiles.len > 0 {
		h.quantiles = opts.quantiles.clone()
		h.has_quantiles = true
	} else if opts.use_default_quantiles {
		def := if opts.default_quantiles.len > 0 {
			opts.default_quantiles
		} else {
			metric_histogram_default_quantiles
		}
		h.quantiles = def.clone()
		h.has_quantiles = true
	}
	if h.has_quantiles {
		h.quantiles.sort()
		// JS: opts.maxAgeSeconds || registry.opts.defaultMaxAgeSeconds.
		h.max_age_seconds = if opts.max_age_seconds > 0.0 {
			opts.max_age_seconds
		} else if opts.default_max_age_seconds > 0.0 {
			opts.default_max_age_seconds
		} else {
			metric_histogram_default_max_age_seconds
		}
		// JS: opts.ageBuckets || registry.opts.defaultAgeBuckets.
		h.age_buckets = if opts.age_buckets > 0 {
			opts.age_buckets
		} else if opts.default_age_buckets > 0 {
			opts.default_age_buckets
		} else {
			metric_histogram_default_age_buckets
		}
	}

	// JS: this.rate = opts.rate.
	if opts.rate {
		h.enable_rate(1.0)
	}
	return h
}

// observe — записать наблюдение (JS: observe(value, labels, timestamp)).
//
// Новый набор меток создаётся через `reset_item`; затем обновляются
// timestamp, sum, count, lastValue, бакеты, окно квантилей и rate.
pub fn (mut h MetricHistogram) observe(value f64, labels map[string]Dyn, timestamp i64) MetricHistogramValue {
	ts := metric_timestamp_or_now(timestamp)
	hash := h.hashing_labels(labels)

	is_new := hash !in h.values
	mut item := if !is_new {
		h.values[hash]
	} else {
		// JS: this.resetItem({ labels: _.pick(labels, labelNames) }, null).
		h.reset_item(MetricHistogramValue{
			labels: metric_pick_labels(labels, h.label_names)
		}, 0)
	}

	item.timestamp = ts
	item.sum += value
	item.count++
	item.last_value = value
	item.has_last_value = true

	if h.has_buckets {
		// JS: value <= bucket → bucketValues[bucket] += 1 (счётчики
		// накопительные, поэтому растут у всех границ не меньше значения).
		for bound in h.buckets {
			if value <= bound {
				key := metric_number_str(bound)
				item.bucket_values[key] = (item.bucket_values[key] or { i64(0) }) + 1
			}
		}
	}

	if h.has_quantiles {
		mut qv := item.quantile_values
		qv.add(value)
		item.quantile_values = qv
	}

	if h.rate_enabled {
		// JS: item.rate.update(item.count) — в rate идёт счётчик, не значение.
		h.update_rate(hash, f64(item.count))
		if hash in h.MetricBase.rates {
			item.has_rate = true
			item.rate = h.MetricBase.rates[hash].rate
		}
	}

	h.values[hash] = item
	if is_new {
		h.note_value(hash)
	}
	// JS: this.changed(value, labels, timestamp).
	h.changed(Dyn(value), labels, ts)
	return item
}

// create_bucket_values — карта «граница → 0» по текущим бакетам
// (JS: createBucketValues()).
pub fn (h &MetricHistogram) create_bucket_values() map[string]i64 {
	mut out := map[string]i64{}
	for bound in h.buckets {
		out[metric_number_str(bound)] = 0
	}
	return out
}

// generate_snapshot — снимок всех наборов меток (JS: generateSnapshot()).
//
// Порядок в JS задаётся `Map` (порядок вставки), поэтому ключи берутся из
// `ordered_hashes()` — карта V порядок не хранит.
pub fn (h &MetricHistogram) generate_snapshot() []MetricHistogramSnapshotValue {
	hashes := ordered_keys(h.MetricBase.value_order, h.values.keys())
	mut out := []MetricHistogramSnapshotValue{cap: hashes.len}
	for hash in hashes {
		out << h.generate_item_snapshot(h.values[hash], hash)
	}
	return out
}

// generate_item_snapshot — снимок одного набора меток
// (JS: generateItemSnapshot(item, key)).
pub fn (h &MetricHistogram) generate_item_snapshot(item MetricHistogramValue, key string) MetricHistogramSnapshotValue {
	mut sv := MetricHistogramSnapshotValue{
		key:            key
		labels:         item.labels.clone()
		count:          item.count
		sum:            item.sum
		last_value:     item.last_value
		has_last_value: item.has_last_value
		timestamp:      item.timestamp
		buckets:        map[string]i64{}
		quantiles:      map[string]f64{}
	}
	if h.has_buckets {
		sv.has_buckets = true
		for bound in h.buckets {
			k := metric_number_str(bound)
			sv.buckets[k] = item.bucket_values[k] or { i64(0) }
		}
	}
	if h.has_quantiles {
		sv.has_quantiles = true
		// Копия: `snapshot()` требует mut-получателя, а `item` неизменяем.
		mut qv := item.quantile_values
		qs := qv.snapshot()
		sv.quantiles = qs.quantiles.clone()
		sv.min = qs.min
		sv.has_min = qs.has_min
		sv.mean = qs.mean
		sv.has_mean = qs.has_mean
		sv.variance = qs.variance
		sv.has_variance = qs.has_variance
		sv.std_dev = qs.std_dev
		sv.has_std_dev = qs.has_std_dev
		sv.max = qs.max
		sv.has_max = qs.has_max
	}
	if item.has_rate {
		sv.has_rate = true
		sv.rate = item.rate
	}
	return sv
}

// reset_item — обнулить элемент (JS: resetItem(item, timestamp)).
//
// В JS мутирует `item`; здесь возвращает новое значение. `rate` не трогается —
// как и в оригинале (объект rate остаётся у элемента до его удаления).
pub fn (h &MetricHistogram) reset_item(item MetricHistogramValue, timestamp i64) MetricHistogramValue {
	mut out := MetricHistogramValue{
		labels:          item.labels.clone()
		count:           0
		sum:             0.0
		last_value:      0.0
		has_last_value:  false
		timestamp:       metric_timestamp_or_now(timestamp)
		bucket_values:   map[string]i64{}
		has_buckets:     h.has_buckets
		quantile_values: MetricTimeWindowQuantiles{}
		has_quantiles:   h.has_quantiles
		has_rate:        item.has_rate
		rate:            item.rate
	}
	if h.has_buckets {
		out.bucket_values = h.create_bucket_values()
	}
	if h.has_quantiles {
		out.quantile_values = new_metric_time_window_quantiles(h.quantiles, h.max_age_seconds,
			h.age_buckets)
	}
	return out
}

// reset — сбросить набор меток (JS: reset(labels, timestamp)).
// В JS, если набора нет, ничего не делает и не уведомляет реестр.
pub fn (mut h MetricHistogram) reset(labels map[string]Dyn, timestamp i64) {
	hash := h.hashing_labels(labels)
	if hash in h.values {
		item := h.values[hash]
		h.values[hash] = h.reset_item(item, timestamp)
		// JS: this.changed(null, labels, timestamp).
		h.changed(Dyn(0.0), labels, metric_timestamp_or_now(timestamp))
	}
}

// reset_all — сбросить все наборы (JS: resetAll(timestamp)).
pub fn (mut h MetricHistogram) reset_all(timestamp i64) {
	ts := metric_timestamp_or_now(timestamp)
	mut hashes := h.values.keys()
	hashes.sort()
	for hash in hashes {
		item := h.values[hash]
		h.values[hash] = h.reset_item(item, ts)
	}
	// JS: this.changed() — без значения, меток и времени.
	h.changed(Dyn(0.0), map[string]Dyn{}, 0)
}

// clear — удалить все наборы меток (JS: BaseMetric.clear()).
pub fn (mut h MetricHistogram) clear() {
	h.values = map[string]MetricHistogramValue{}
	h.MetricBase.value_order = []string{}
	h.MetricBase.value_order_set = map[string]bool{}
	h.MetricBase.value_order_scanned = 0
	h.MetricBase.values = map[string]MetricBaseValue{}
	h.MetricBase.rates = map[string]MetricRates{}
	h.changed(Dyn(0.0), map[string]Dyn{}, 0)
}

// get — значение по меткам; none, если набора ещё нет (JS: get(labels)).
pub fn (h &MetricHistogram) get(labels map[string]Dyn) ?MetricHistogramValue {
	hash := h.hashing_labels(labels)
	if hash in h.values {
		return h.values[hash]
	}
	return none
}

// has — есть ли значение для набора меток (расширение порта).
pub fn (h &MetricHistogram) has(labels map[string]Dyn) bool {
	return h.hashing_labels(labels) in h.values
}

// get_all — снимок всех значений (в JS метода нет; алиас `snapshot`).
pub fn (mut h MetricHistogram) get_all() []MetricHistogramSnapshotValue {
	return h.snapshot()
}

// snapshot — снимок с кешированием по флагу dirty (JS: snapshot()).
pub fn (mut h MetricHistogram) snapshot() []MetricHistogramSnapshotValue {
	if !h.dirty && h.has_histogram_snapshot {
		return h.histogram_snapshot
	}
	h.histogram_snapshot = h.generate_snapshot()
	h.has_histogram_snapshot = true
	h.clear_dirty()
	return h.histogram_snapshot
}

// to_object — экспорт в POJO (JS: BaseMetric.toObject() с полиморфным
// `this.snapshot()`, то есть со снимком гистограммы).
pub fn (mut h MetricHistogram) to_object() map[string]Dyn {
	return {
		'type':        Dyn(h.typ)
		'name':        Dyn(h.name)
		'description': Dyn(h.description)
		'labelNames':  Dyn(h.label_names)
		'unit':        Dyn(h.unit)
		'values':      Dyn(h.snapshot())
	}
}

// set_any — записать наблюдение из `Dyn` (нужно для `MetricHandle`:
// `register_histogram(...).set_any(...)` в `register_common_metrics`).
// Числа приводятся к f64; нечисловое значение даёт 0 (`metric_any_to_f64`).
pub fn (mut h MetricHistogram) set_any(value Dyn, labels map[string]Dyn, timestamp i64) {
	h.observe(metric_any_to_f64(value), labels, timestamp)
}

// metric_generate_linear_buckets — линейные границы
// `start + i * width` (JS: HistogramMetric.generateLinearBuckets).
pub fn metric_generate_linear_buckets(start f64, width f64, count int) []f64 {
	mut buckets := []f64{cap: if count > 0 { count } else { 0 }}
	for i in 0 .. count {
		buckets << start + f64(i) * width
	}
	return buckets
}

// metric_generate_exponential_buckets — экспоненциальные границы
// `start * factor^i` (JS: HistogramMetric.generateExponentialBuckets).
pub fn metric_generate_exponential_buckets(start f64, factor f64, count int) []f64 {
	mut buckets := []f64{cap: if count > 0 { count } else { 0 }}
	for i in 0 .. count {
		buckets << start * math.pow(factor, f64(i))
	}
	return buckets
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MetricHistogramValue) str() string {
	return 'MetricHistogramValue'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MetricHistogramSnapshotValue) str() string {
	return 'MetricHistogramSnapshotValue'
}
