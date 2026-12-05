module volfram

// Порт `src/metrics/reporters/console.js` из MoleculerJS.
//
// Что перенесено:
// - опции `ConsoleReporterOptions` (`interval`, `colors`, `onlyChanges`, плюс
//   `verbose` — добавление порта), дефолты как в JS (`_.defaultsDeep`);
// - `labelsToStr()` — `{key: value}` с ANSI-раскраской (kleur.gray/magenta);
// - `print()` → `print_metrics()`: заголовок/подвал `[ METRICS START (n) ]`,
//   имя метрики, `<no values>`, значения counter/gauge/info (+rate),
//   строка гистограммы (Count | бакеты | Min/Mean/Var/StdDev/Max | квантили |
//   Rate), очистка `lastChanges`;
// - `metricChanged()` → `metric_changed()`: набор «изменённых» имён метрик.
//
// Отличия от JS (см. также docs/porting-guide.md):
// - `setInterval` не заводится: в V-порте нет планировщика, `print_metrics()`
//   вызывается вызывающим кодом. `init()` лишь помечает репортёр запущенным.
//   TODO(port): таймер, когда появится общий планировщик задач брокера.
// - `registry.list({includes, excludes})` заменён входным срезом
//   `[]MetricReportItem` (реестр метрик ещё не портирован). Фильтр по
//   includes/excludes применяется здесь же через `match_metric_name()`.
// - `this.logger.info(...)` заменён буфером `lines` + флаг `opts.verbose`
//   для печати в stdout: в JS-версии логгер всегда есть, в V его роль играет
//   буфер, который тесты проверяют напрямую.
// - `kleur` заменён мини-хелпером `metric_ansi()`; `\x1b[36m\x1b[1m` из kleur
//   записывается как эквивалентное `\x1b[36;1m`.
// - `metric_changed()` в V не может переопределить базовый метод с другой
//   сигнатурой (`IError`), поэтому это отдельный метод репортёра; базовый
//   `MetricBaseReporter.metric_changed` остаётся доступным через `r.MetricBaseReporter`.
// - Ключи меток сортируются: карты в V неупорядочены, а JS печатает их в
//   порядке вставки (детерминизм важнее точного порядка).
// - `metric.values.size === 0` → `metric.values.len == 0`.
//
// В этом файле также лежит общий каркас группы репортёров (модель
// `MetricReportItem`/`MetricReportValue` и конвертеры из конкретных метрик):
// он нужен всем шести репортёрам, а в JS эту роль играет `registry.list()`.

// ============================================================================
// Общий каркас группы репортёров
// ============================================================================

// MetricReportValue — одно значение метрики для набора меток.
//
// В JS это элемент `metric.values` (Map), у которого поля зависят от типа
// метрики: `{ value, labels, timestamp, rate? }` у counter/gauge/info и
// `{ labels, count, sum, lastValue, buckets?, quantiles?, min, mean, variance,
// stdDev, max, rate? }` у гистограммы. В V один общий тип с флагами `has_*`
// (они заменяют `null`).
pub struct MetricReportValue {
pub mut:
	// value — значение counter/gauge (JS: `item.value`).
	value     f64
	has_value bool
	// rate — вычисленная скорость (JS: `item.rate`; `null` → has_rate=false).
	rate     f64
	has_rate bool
	labels   map[string]Dyn
	timestamp i64

	// --- гистограмма ---
	count          i64
	sum            f64
	last_value     f64
	has_last_value bool
	buckets        map[string]i64
	has_buckets    bool
	quantiles      map[string]f64
	has_quantiles  bool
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

	// --- info ---
	// raw — «сырое» значение info: строка, число, bool и т.д.
	raw     Dyn
	has_raw bool
}

// MetricReportItem — метрика в виде, который ожидают репортёры.
//
// Заменяет элемент `registry.list()` (JS: сам объект метрики с полями
// `name/type/description/unit/labelNames/values`). `typ` — потому что `type`
// в V ключевое слово.
pub struct MetricReportItem {
pub mut:
	name        string
	typ         string
	description string
	unit        string
	label_names []string
	values      []MetricReportValue
}

// metric_report_value_from_base_snapshot — базовый снимок → значение репорта.
fn metric_report_value_from_base_snapshot(sv MetricBaseSnapshotValue) MetricReportValue {
	return MetricReportValue{
		value:     sv.value
		has_value: true
		labels:    sv.labels.clone()
		timestamp: sv.timestamp
	}
}

// metric_report_item_from_base — снимок `MetricBase` → элемент репорта.
//
// Для «голой» базы значения берутся из `snapshot()`, rate — из `get_rate()`,
// если он включён (`enable_rate`). В JS так работают абстрактные типы;
// конкретные типы имеют свои конвертеры ниже.
pub fn metric_report_item_from_base(mut metric MetricBase) MetricReportItem {
	mut values := []MetricReportValue{}
	for sv in metric.snapshot() {
		mut value := metric_report_value_from_base_snapshot(sv)
		if metric.rate_enabled {
			if rate := metric.get_rate(sv.labels) {
				value.rate = rate
				value.has_rate = true
			}
		}
		values << value
	}
	return MetricReportItem{
		name:        metric.name
		typ:         metric.typ
		description: metric.description
		unit:        metric.unit
		label_names: metric.label_names.clone()
		values:      values
	}
}

// metric_report_item_from_counter — снимок счётчика → элемент репорта.
pub fn metric_report_item_from_counter(mut metric MetricCounter) MetricReportItem {
	mut values := []MetricReportValue{}
	for sv in metric.snapshot() {
		values << MetricReportValue{
			value:     sv.value
			has_value: true
			labels:    sv.labels.clone()
			timestamp: sv.timestamp
			rate:      sv.rate
			has_rate:  sv.has_rate
		}
	}
	return MetricReportItem{
		name:        metric.name
		typ:         metric.typ
		description: metric.description
		unit:        metric.unit
		label_names: metric.label_names.clone()
		values:      values
	}
}

// metric_report_item_from_gauge — снимок gauge → элемент репорта.
pub fn metric_report_item_from_gauge(mut metric MetricGauge) MetricReportItem {
	mut values := []MetricReportValue{}
	for sv in metric.snapshot() {
		values << MetricReportValue{
			value: sv.value
			// `gauge.set(null, …)` в JS даёт `value: null`, а `val(null)` в
			// Prometheus печатает `NaN`
			// (`references/moleculer/src/metrics/reporters/prometheus.js:185`).
			has_value: !(sv.has_raw && is_null(sv.raw))
			labels:    sv.labels.clone()
			timestamp: sv.timestamp
			rate:      sv.rate
			has_rate:  sv.has_rate
			// Нечисловое значение gauge (JS `gauge.set({action: "posts"})`):
			// statsd печатает его как есть — `[object Object]`.
			raw:     sv.raw
			has_raw: sv.has_raw
		}
	}
	return MetricReportItem{
		name:        metric.name
		typ:         metric.typ
		description: metric.description
		unit:        metric.unit
		label_names: metric.label_names.clone()
		values:      values
	}
}

// metric_report_item_from_info — снимок info → элемент репорта.
//
// `raw` хранит исходное значение (строка/число/…), `value` — числовая
// проекция (для строк всегда 0.0: в JS `item.value` у info не число).
pub fn metric_report_item_from_info(mut metric MetricInfo) MetricReportItem {
	mut values := []MetricReportValue{}
	for sv in metric.snapshot() {
		mut value := MetricReportValue{
			labels:    sv.labels.clone()
			timestamp: sv.timestamp
			raw:       sv.value
			has_raw:   true
		}
		if sv.value is f64 {
			value.value = sv.value
			value.has_value = true
		}
		values << value
	}
	return MetricReportItem{
		name:        metric.name
		typ:         metric.typ
		description: metric.description
		unit:        metric.unit
		label_names: metric.label_names.clone()
		values:      values
	}
}

// metric_report_item_from_histogram — снимок гистограммы → элемент репорта.
pub fn metric_report_item_from_histogram(metric &MetricHistogram) MetricReportItem {
	mut values := []MetricReportValue{}
	for sv in metric.generate_snapshot() {
		values << MetricReportValue{
			labels:         sv.labels.clone()
			timestamp:      sv.timestamp
			count:          sv.count
			sum:            sv.sum
			last_value:     sv.last_value
			has_last_value: sv.has_last_value
			buckets:        sv.buckets.clone()
			has_buckets:    sv.has_buckets
			quantiles:      sv.quantiles.clone()
			has_quantiles:  sv.has_quantiles
			min:            sv.min
			has_min:        sv.has_min
			mean:           sv.mean
			has_mean:       sv.has_mean
			variance:       sv.variance
			has_variance:   sv.has_variance
			std_dev:        sv.std_dev
			has_std_dev:    sv.has_std_dev
			max:            sv.max
			has_max:        sv.has_max
			rate:           sv.rate
			has_rate:       sv.has_rate
		}
	}
	return MetricReportItem{
		name:        metric.name
		typ:         metric.typ
		description: metric.description
		unit:        metric.unit
		label_names: metric.label_names.clone()
		values:      values
	}
}

// metric_report_label_value — значение метки в строку как JS `"" + value`:
// строка — как есть (без кавычек), числа — `String(number)`, bool — true/false.
pub fn metric_report_label_value(value Dyn) string {
	if value is string {
		return value
	}
	if value is NullValue {
		// JS: `"" + null` → 'null'. Без этой ветки метка печаталась как
		// `Dyn(volfram.NullValue{})` — внутреннее представление порта.
		return 'null'
	}
	if value is bool {
		return if value { 'true' } else { 'false' }
	}
	if value is int {
		return '${value}'
	}
	if value is i64 {
		return '${value}'
	}
	if value is i32 {
		return '${value}'
	}
	if value is i16 {
		return '${value}'
	}
	if value is i8 {
		return '${value}'
	}
	if value is u64 {
		return '${value}'
	}
	if value is u32 {
		return '${value}'
	}
	if value is u16 {
		return '${value}'
	}
	if value is u8 {
		return '${value}'
	}
	if value is f64 {
		return metric_number_str(value)
	}
	if value is f32 {
		return metric_number_str(f64(value))
	}
	if value is map[string]Dyn {
		// JS `String({})` → '[object Object]'. Gauge принимает значение любого
		// типа, и StatsD-строка печатает его именно так
		// (`references/moleculer/test/unit/metrics/reporters/statsd.spec.js:322`).
		return '[object Object]'
	}
	return '${value}'
}

// metric_report_sorted_keys — отсортированные ключи карты (JS полагается на
// порядок вставки; карты V неупорядочены, поэтому порядок фиксируется).
pub fn metric_report_sorted_keys[V](m map[string]V) []string {
	mut keys := m.keys()
	keys.sort()
	return keys
}

// metric_report_sorted_numeric_keys — ключи-числа (границы бакетов, квантили)
// в числовом порядке: JS сортирует целочисленные ключи объекта именно так,
// а строковая сортировка дала бы `0.1 < 0.05`.
pub fn metric_report_sorted_numeric_keys(keys []string) []string {
	mut out := keys.clone()
	out.sort_with_compare(fn (a &string, b &string) int {
		av := a.f64()
		bv := b.f64()
		if av < bv {
			return -1
		}
		if av > bv {
			return 1
		}
		return 0
	})
	return out
}

// metric_fixed_or_dash — число с двумя знаками или `-` для отсутствующего
// (JS: `item.min != null ? item.min.toFixed(2) : "-"`).
pub fn metric_fixed_or_dash(value f64, has_value bool) string {
	return if has_value { '${value:.2f}' } else { '-' }
}

// metric_pluralize_unit — замена `registry.pluralizeUnit(unit)`.
// JS: `GHz` не склоняется, остальные единицы получают `s`.
pub fn metric_pluralize_unit(unit string) string {
	if unit == '' {
		return ''
	}
	if unit == unit_ghz {
		return unit
	}
	return unit + 's'
}

// metric_ansi — обёртка строки в ANSI SGR-код (замена kleur).
fn metric_ansi(code string, text string, enabled bool) string {
	if !enabled {
		return text
	}
	return '\x1b[${code}m' + text + '\x1b[0m'
}

// ============================================================================
// ConsoleReporter
// ============================================================================

// ConsoleReporterOptions — опции консольного репортёра
// (JS: ConsoleReporterOptions; базовые поля — из BaseReporter).
pub struct ConsoleReporterOptions {
	MetricReporterOpts
pub mut:
	// interval — период печати в секундах (JS: `interval: 5`).
	interval int = 5
	// colors — раскрашивать вывод (JS: `colors: true`).
	colors bool = true
	// only_changes — печатать только изменённые метрики (JS: `onlyChanges: true`).
	only_changes bool = true
	// verbose — добавление порта: печатать строки в stdout, а не только в буфер.
	verbose bool
}

// ConsoleReporter — консольный репортёр метрик (JS: class ConsoleReporter).
pub struct ConsoleReporter {
	MetricBaseReporter
pub mut:
	opts         ConsoleReporterOptions
	// last_changes — имена изменённых метрик (JS: `new Set()`).
	last_changes map[string]bool
	// lines — буфер напечатанных строк (замена `this.logger.info`).
	lines []string
	// started — был ли `init()` с включённым интервалом.
	started bool
}

// new_console_reporter — конструктор (JS: `new ConsoleReporter(opts)`).
pub fn new_console_reporter(opts ?ConsoleReporterOptions) ConsoleReporter {
	o := opts or { ConsoleReporterOptions{} }
	return ConsoleReporter{
		MetricBaseReporter: new_metric_base_reporter(o.MetricReporterOpts)
		opts:               o
		last_changes:       map[string]bool{}
		lines:              []string{}
	}
}

// init — инициализация репортёра (JS: init(registry)).
//
// JS заводит `setInterval(() => this.print(), interval * 1000)`; в V
// планировщика нет — `print_metrics()` вызывается вручную.
pub fn (mut r ConsoleReporter) init(registry Dyn) {
	r.MetricBaseReporter.init(registry)
	if r.opts.interval > 0 {
		// TODO(port): setInterval(() => this.print(), interval * 1000).
		r.started = true
	}
}

// stop — остановить репортёр (в JS переопределения нет, таймер чистит база).
pub fn (mut r ConsoleReporter) stop() {
	r.started = false
	r.MetricBaseReporter.stop()
}

// labels_to_str — метки в строку (JS: labelsToStr).
//
// `{}` для пустых меток; ключи сортируются (карты V неупорядочены).
pub fn (r &ConsoleReporter) labels_to_str(labels map[string]Dyn) string {
	c := r.opts.colors
	if labels.len == 0 {
		return metric_ansi('90', '{}', c)
	}
	mut parts := []string{}
	for key in metric_report_sorted_keys(labels) {
		parts << metric_ansi('90', r.format_label_name(key), c) + ': ' + metric_ansi('35',
			metric_report_label_value(labels[key]), c)
	}
	return metric_ansi('90', '{', c) + parts.join(', ') + metric_ansi('90', '}', c)
}

// value_to_str — значение counter/gauge/info в строку для вывода.
fn (r &ConsoleReporter) value_to_str(value MetricReportValue) string {
	c := r.opts.colors
	if value.has_raw {
		// JS: item.value === "" → <empty string>, иначе само значение.
		// Локальная копия: смарткаст поля структуры в составном условии
		// V 0.5.2 не доводит до C (получается `string == Dyn`).
		raw := value.raw
		if raw is string {
			if raw == '' {
				return metric_ansi('90', '<empty string>', c)
			}
			return metric_ansi('32;1', raw, c)
		}
		return metric_ansi('32;1', metric_report_label_value(raw), c)
	}
	return metric_ansi('32;1', metric_number_str(value.value), c)
}

// histogram_to_str — строка гистограммы (JS: ветка TYPE_HISTOGRAM в print()).
fn (r &ConsoleReporter) histogram_to_str(value MetricReportValue) string {
	mut parts := []string{}
	parts << 'Count: ${value.count}'
	if value.has_buckets {
		for bucket in metric_report_sorted_numeric_keys(value.buckets.keys()) {
			parts << '${bucket}: ${value.buckets[bucket]}'
		}
	}
	if value.has_quantiles {
		parts << 'Min: ' + metric_fixed_or_dash(value.min, value.has_min)
		parts << 'Mean: ' + metric_fixed_or_dash(value.mean, value.has_mean)
		parts << 'Var: ' + metric_fixed_or_dash(value.variance, value.has_variance)
		parts << 'StdDev: ' + metric_fixed_or_dash(value.std_dev, value.has_std_dev)
		parts << 'Max: ' + metric_fixed_or_dash(value.max, value.has_max)
		for key in metric_report_sorted_numeric_keys(value.quantiles.keys()) {
			parts << '${key}: ' + metric_fixed_or_dash(value.quantiles[key], true)
		}
	}
	if value.has_rate {
		parts << 'Rate: ${value.rate:.2f}'
	}
	return metric_ansi('32;1', parts.join(' | '), r.opts.colors)
}

// print_metrics — напечатать метрики (JS: print()).
//
// Возвращает напечатанные строки и складывает их в `lines`. При
// `opts.only_changes` печатаются только метрики из `last_changes`; после
// печати набор очищается — как в JS.
pub fn (mut r ConsoleReporter) print_metrics(items []MetricReportItem) []string {
	mut list := []MetricReportItem{}
	for item in items {
		if !r.match_metric_name(item.name) {
			continue
		}
		if r.opts.only_changes && !(item.name in r.last_changes) {
			continue
		}
		list << item
	}
	if list.len == 0 {
		return []string{}
	}

	c := r.opts.colors
	mut out := []string{}
	out << metric_ansi('90', '------------------- [ METRICS START (${list.len}) ] -------------------', c)
	for metric in list {
		out << metric_ansi('36;1', r.format_metric_name(metric.name), c) + ' ' + metric_ansi('90',
			'(${metric.typ})', c)
		if metric.values.len == 0 {
			out << metric_ansi('90', '  <no values>', c)
		} else {
			unit := if metric.unit != '' {
				metric_ansi('90', metric_pluralize_unit(metric.unit), c)
			} else {
				''
			}
			for value in metric.values {
				label_str := r.labels_to_str(value.labels)
				mut val := ''
				if metric.typ == metric_type_histogram {
					val = r.histogram_to_str(value)
				} else {
					val = r.value_to_str(value)
					if value.has_rate {
						val = val + metric_ansi('90', ' | Rate: ', c) + metric_ansi('32;1',
							'${value.rate:.2f}', c)
					}
				}
				out << '  ${label_str}: ${val} ${unit}'
			}
		}
		out << ''
	}
	out << metric_ansi('90', '-------------------- [ METRICS END (${list.len}) ] --------------------', c)

	r.last_changes.clear()
	r.lines << out
	if r.opts.verbose {
		for line in out {
			println(line)
		}
	}
	return out
}

// metric_changed — метрика изменилась (JS: metricChanged(metric)).
//
// В V это отдельный метод: базовый `metric_changed` возвращает `IError`
// и переопределить его другой сигнатурой нельзя.
pub fn (mut r ConsoleReporter) metric_changed(metric &MetricBase, value Dyn, labels map[string]Dyn, timestamp i64) {
	if !r.match_metric_name(metric.name) {
		return
	}
	r.last_changes[metric.name] = true
}

// has_changes — есть ли изменённые метрики с прошлой печати.
pub fn (r &ConsoleReporter) has_changes() bool {
	return r.last_changes.len > 0
}

// changed_names — отсортированный список изменённых метрик (для тестов/логов).
pub fn (r &ConsoleReporter) changed_names() []string {
	return metric_report_sorted_keys(r.last_changes)
}

// drain_lines — забрать накопленный буфер и очистить его.
pub fn (mut r ConsoleReporter) drain_lines() []string {
	lines := r.lines.clone()
	r.lines.clear()
	return lines
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MetricReportValue) str() string {
	return 'MetricReportValue'
}
