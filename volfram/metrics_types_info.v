module volfram

// Порт `src/metrics/types/info.js` из MoleculerJS v0.15.2.
//
// `InfoMetric` — метрика «информация»: значение произвольного типа (строка,
// число, bool, структура), привязанное к набору меток. В отличие от gauge,
// rate-счётчика у info нет, а `reset` пишет `null`.
//
// В V наследования нет, поэтому `MetricInfo` встраивает `MetricBase`
// (см. `metrics_types_base.v`), но перекрывает поле `values`: у базы значения
// числовые (`MetricBaseValue.value f64`), а info хранит `Dyn`. Карта базы при
// этом остаётся пустой — info никогда её не читает.
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * `null` из JS заменён структурой-маркером `MetricInfoNull`
//     (`metric_info_null()` / `is_metric_info_null()`): у `Dyn` в V нет `nil`;
//   * сравнение значений в `set` идёт через `is_equal` (`lodash.isEqual`):
//     в JS `value != item.value` — нестрогое сравнение, для скаляров
//     результат совпадает (см. `is_equal`);
//   * `resetAll` в JS вызывает `changed()` без аргументов; здесь —
//     `changed(metric_info_null(), {}, 0)`;
//   * `snapshot`/`generate_snapshot`/`to_object` перекрыты, потому что базовые
//     работают с `MetricBaseValue`;
//   * добавлены `get_all` (в JS метода нет; алиас `snapshot`) и `set_any`
//     (для `MetricRegistryAPI`, см. `metrics_commons.v`).

// MetricInfoNull — маркер «значение сброшено» (JS: `null`).
pub struct MetricInfoNull {}

// metric_info_null — значение-маркер `null` для info-метрик.
pub fn metric_info_null() Dyn {
	return Dyn(MetricInfoNull{})
}

// is_metric_info_null — проверка, что значение info — маркер `null`.
pub fn is_metric_info_null(value Dyn) bool {
	return value is MetricInfoNull
}

// MetricInfoValue — значение info для набора меток
// (JS: анонимный объект `{ value, labels, timestamp }`).
pub struct MetricInfoValue {
pub mut:
	value     Dyn
	labels    map[string]Dyn
	timestamp i64
}

// MetricInfoSnapshotValue — элемент снимка (JS: InfoMetricSnapshot).
pub struct MetricInfoSnapshotValue {
pub mut:
	key       string
	value     Dyn
	labels    map[string]Dyn
	timestamp i64
}

// MetricInfo — info-метрика (JS: class InfoMetric extends BaseMetric).
pub struct MetricInfo {
	MetricBase
pub mut:
	// values перекрывает `MetricBase.values` (там f64): у info значения
	// произвольные. Одноимённое поле базы остаётся пустым.
	values            map[string]MetricInfoValue
	info_snapshot     []MetricInfoSnapshotValue
	has_info_snapshot bool
}

// new_metric_info — конструктор `new InfoMetric(opts, registry)`.
// Второй аргумент JS (registry) заменён колбэком `changed_cb` в базе.
pub fn new_metric_info(opts MetricBaseOptions) MetricInfo {
	mut info := MetricInfo{
		MetricBase:        new_metric_base(opts)
		values:            map[string]MetricInfoValue{}
		info_snapshot:     []MetricInfoSnapshotValue{}
		has_info_snapshot: false
	}
	// JS: this.type = METRIC.TYPE_INFO — тип всегда info.
	info.MetricBase.typ = metric_type_info
	return info
}

// set — установить значение (JS: set(value, labels, timestamp)).
//
// Существующий набор обновляется только при изменении значения (иначе
// timestamp не трогается); новый — создаётся и всегда уведомляет реестр.
pub fn (mut i MetricInfo) set(value Dyn, labels map[string]Dyn, timestamp i64) MetricInfoValue {
	ts := metric_timestamp_or_now(timestamp)
	hash := i.hashing_labels(labels)

	if hash in i.values {
		mut item := i.values[hash]
		// JS: if (value != item.value) — нестрогое сравнение; is_equal
		// повторяет его для скаляров и сравнивает структуры по строке.
		if is_equal(item.value, value) {
			return item
		}
		item.value = value
		item.timestamp = ts
		i.values[hash] = item
		i.changed(value, labels, ts)
		return item
	}

	item := MetricInfoValue{
		value:     value
		labels:    metric_pick_labels(labels, i.label_names)
		timestamp: ts
	}
	i.values[hash] = item
	i.note_value(hash)
	i.changed(value, labels, ts)
	return item
}

// reset — сбросить набор меток в `null` (JS: reset(labels, timestamp) →
// set(null, ...)).
pub fn (mut i MetricInfo) reset(labels map[string]Dyn, timestamp i64) MetricInfoValue {
	return i.set(metric_info_null(), labels, timestamp)
}

// reset_all — сбросить все значения в `null` (JS: resetAll(timestamp)).
//
// Все наборы получают `null` и общий timestamp, реестр уведомляется один раз.
pub fn (mut i MetricInfo) reset_all(timestamp i64) {
	ts := metric_timestamp_or_now(timestamp)
	mut hashes := i.values.keys()
	hashes.sort()
	for hash in hashes {
		mut item := i.values[hash]
		item.value = metric_info_null()
		item.timestamp = ts
		i.values[hash] = item
	}
	// JS: this.changed() — без значения, меток и времени.
	i.changed(metric_info_null(), map[string]Dyn{}, 0)
}

// clear — удалить все наборы меток (JS: BaseMetric.clear()).
pub fn (mut i MetricInfo) clear() {
	i.values = map[string]MetricInfoValue{}
	i.MetricBase.value_order = []string{}
	i.changed(metric_info_null(), map[string]Dyn{}, 0)
}

// get — значение по меткам; none, если набора ещё нет (JS: get(labels)).
pub fn (i &MetricInfo) get(labels map[string]Dyn) ?MetricInfoValue {
	hash := i.hashing_labels(labels)
	if hash in i.values {
		return i.values[hash]
	}
	return none
}

// has — есть ли значение для набора меток (расширение порта).
pub fn (i &MetricInfo) has(labels map[string]Dyn) bool {
	return i.hashing_labels(labels) in i.values
}

// get_all — снимок всех значений (в JS метода нет; алиас `snapshot`).
pub fn (mut i MetricInfo) get_all() []MetricInfoSnapshotValue {
	return i.snapshot()
}

// snapshot — снимок с кешированием по флагу dirty (JS: snapshot()).
pub fn (mut i MetricInfo) snapshot() []MetricInfoSnapshotValue {
	if !i.dirty && i.has_info_snapshot {
		return i.info_snapshot
	}
	i.info_snapshot = i.generate_snapshot()
	i.has_info_snapshot = true
	i.clear_dirty()
	return i.info_snapshot
}

// generate_snapshot — снимок из текущих значений (JS: generateSnapshot()).
//
// Порядок в JS задаётся `Map` (порядок вставки), поэтому ключи берутся из
// `ordered_hashes()` — карта V порядок не хранит.
pub fn (i &MetricInfo) generate_snapshot() []MetricInfoSnapshotValue {
	hashes := ordered_keys(i.MetricBase.value_order, i.values.keys())
	mut out := []MetricInfoSnapshotValue{cap: hashes.len}
	for hash in hashes {
		item := i.values[hash]
		out << MetricInfoSnapshotValue{
			key:       hash
			value:     item.value
			labels:    item.labels.clone()
			timestamp: item.timestamp
		}
	}
	return out
}

// to_object — экспорт в POJO (JS: BaseMetric.toObject() с полиморфным
// `this.snapshot()`, то есть со снимком info).
pub fn (mut i MetricInfo) to_object() map[string]Dyn {
	return {
		'type':        Dyn(i.typ)
		'name':        Dyn(i.name)
		'description': Dyn(i.description)
		'labelNames':  Dyn(i.label_names)
		'unit':        Dyn(i.unit)
		'values':      Dyn(i.snapshot())
	}
}

// set_any — установить значение из `Dyn` (нужно для `MetricHandle`:
// `register_info(...).set_any(...)` в `register_common_metrics`).
pub fn (mut i MetricInfo) set_any(value Dyn, labels map[string]Dyn, timestamp i64) {
	i.set(value, labels, timestamp)
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MetricInfoValue) str() string {
	return 'MetricInfoValue'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MetricInfoSnapshotValue) str() string {
	return 'MetricInfoSnapshotValue'
}
