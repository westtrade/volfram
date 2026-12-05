module volfram

// Порт `src/metrics/reporters/statsd.js` из MoleculerJS.
//
// Репортёр собирает строки формата StatsD (`name:value|c|g|s|ms`, теги
// `|#key:value,...`) и отправляет их UDP-пакетами не длиннее
// `max_payload_size`.
//
// Отличия от JS:
// - сетевой отправки нет (`dgram` в V-стандарте отсутствует): `send()` только
//   складывает готовый пакет в `packets` и пишет в `logs`. TODO(port):
//   отправить через UDP-сокет, когда появится транспорт;
// - вместо `setTimeout(() => this.sendChunks(rest), 100)` остаток пачки
//   обрабатывается циклом (порядок строк и границы пачек те же);
// - `registry.list({types, includes, excludes})` заменён срезом
//   `[]MetricReportItem`, фильтры `types`/`includes`/`excludes` применяются в
//   `generate_series`;
// - `generateStatDLine` возвращает `?string` (`none` — строку не отправлять);
//   в JS функция возвращала `undefined` для гистограммы без `lastValue`;
// - `metric.get(labels)` заменён значением из аргументов `metric_changed`;
// - порядок ключей меток фиксируется сортировкой (в JS — порядок вставки);
// - `this.defaultLabels` у statsd-репортёра в JS не задаётся, поэтому здесь
//   теги — только метки значения.

// StatsdReporterOptions — опции репортёра (JS: StatsDReporterOptions).
pub struct StatsdReporterOptions {
	MetricReporterOpts
pub mut:
	// host — адрес StatsD-сервера (JS: `host: 'localhost'`).
	host string = 'localhost'
	// port — UDP-порт (JS: `port: 8125`).
	port int = 8125
	// types — фильтр по типам метрик; пусто — все (JS: `types: null`).
	types []string
	// max_payload_size — предел длины UDP-пакета; 0 — без предела
	// (JS: `maxPayloadSize: 1300`).
	max_payload_size int = 1300
	// verbose — печатать служебные сообщения в stdout.
	verbose bool
}

// StatsdReporter — UDP/StatsD-репортёр (JS: class StatsDReporter).
pub struct StatsdReporter {
	MetricBaseReporter
pub mut:
	opts StatsdReporterOptions
	// packets — готовые пакеты (замена `dgram`-отправки).
	packets []string
	// sent_lines — все отправленные строки по порядку.
	sent_lines []string
	// logs — буфер debug/info-сообщений.
	logs []string
	// errors — буфер ошибок.
	errors []string
	// started — был ли `init()`.
	started bool
}

// new_statsd_reporter — конструктор (JS: `new StatsDReporter(opts)`).
pub fn new_statsd_reporter(opts ?StatsdReporterOptions) StatsdReporter {
	o := opts or { StatsdReporterOptions{} }
	return StatsdReporter{
		MetricBaseReporter: new_metric_base_reporter(o.MetricReporterOpts)
		opts:               o
		packets:            []string{}
		sent_lines:         []string{}
		logs:               []string{}
		errors:             []string{}
	}
}

// init — инициализация (JS: init(registry) сразу вызывает flush()).
pub fn (mut r StatsdReporter) init(registry Dyn) {
	r.MetricBaseReporter.init(registry)
	// JS: this.flush() — на старте реестр пуст, отправлять нечего.
	r.flush([]MetricReportItem{})
	r.started = true
}

// stop — остановить репортёр.
pub fn (mut r StatsdReporter) stop() {
	r.started = false
	r.MetricBaseReporter.stop()
}

// escape_label_value — экранирование значения метки (JS: escapeLabelValue).
//
// `\` → `\\`, `"` → `\"`; не-строки возвращаются как есть.
pub fn (r &StatsdReporter) escape_label_value(value Dyn) string {
	if value is string {
		return value.replace('\\', '\\\\').replace('"', '\\"')
	}
	return metric_report_label_value(value)
}

// labels_to_tags — метки в теги StatsD (JS: labelsToTags).
//
// `key:value` через запятую; пустые метки дают '' (суффикс `|#` не пишется).
pub fn (r &StatsdReporter) labels_to_tags(labels map[string]Dyn) string {
	if labels.len == 0 {
		return ''
	}
	mut parts := []string{}
	for key in metric_report_sorted_keys(labels) {
		parts << '${r.format_label_name(key)}:${r.escape_label_value(labels[key])}'
	}
	return parts.join(',')
}

// generate_line — одна строка StatsD (JS: generateStatDLine).
//
// `has_last_value` соответствует JS `lastValue != null` (гистограмма шлётся
// только по факту наблюдения).
pub fn (r &StatsdReporter) generate_line(metric &MetricReportItem, value &MetricReportValue, last_value f64, has_last_value bool) ?string {
	metric_name := r.format_metric_name(metric.name)
	mut line := ''
	match metric.typ {
		metric_type_counter {
			if value.has_raw {
				line = '${metric_name}:${metric_report_label_value(value.raw)}|c'
			} else if value.has_value {
				line = '${metric_name}:${metric_number_str(value.value)}|c'
			} else {
				return none
			}
		}
		metric_type_gauge {
			if value.has_raw {
				line = '${metric_name}:${metric_report_label_value(value.raw)}|g'
			} else if value.has_value {
				line = '${metric_name}:${metric_number_str(value.value)}|g'
			} else {
				return none
			}
		}
		metric_type_info {
			if !value.has_raw {
				return none
			}
			raw := value.raw
			val_str := if raw is string { '"${raw}"' } else { metric_report_label_value(raw) }
			line = '${metric_name}:${val_str}|s'
		}
		metric_type_histogram {
			if !has_last_value {
				return none
			}
			line = '${metric_name}:${metric_number_str(last_value)}|ms'
		}
		else {
			return none
		}
	}
	if metric.label_names.len > 0 {
		line += '|#' + r.labels_to_tags(value.labels)
	}
	return line
}

// generate_series — строки по всем метрикам (JS: generateStatsDSeries).
//
// Гистограммы сюда не попадают: у них нет `lastValue` (как в JS).
pub fn (r &StatsdReporter) generate_series(items []MetricReportItem) []string {
	mut series := []string{}
	for metric in items {
		if r.opts.types.len > 0 && metric.typ !in r.opts.types {
			continue
		}
		if !r.match_metric_name(metric.name) {
			continue
		}
		for value in metric.values {
			if line := r.generate_line(metric, value, 0, false) {
				series << line
			}
		}
	}
	return series
}

// send — «отправить» пакет (JS: send(buf) через dgram).
//
// TODO(port): dgram.createSocket('udp4').send(buf, 0, len, port, host).
pub fn (mut r StatsdReporter) send(payload string) {
	r.packets << payload
	r.sent_lines << payload.split('\n')
	r.logs << 'Metrics are uploaded to StatsD. Sent bytes: ${payload.len}'
	if r.opts.verbose {
		println(payload)
	}
}

// send_chunks — разбить строки на пачки и отправить (JS: sendChunks).
//
// В пачку добавляются строки, пока суммарная длина меньше `max_payload_size`
// (0 — без ограничения); граница может быть превышена последней строкой, как
// и в JS. Возвращает отправленные пакеты.
pub fn (mut r StatsdReporter) send_chunks(series []string) []string {
	mut packets := []string{}
	mut pending := series.clone()
	for pending.len > 0 {
		mut chunks := []string{}
		mut size := 0
		mut idx := 0
		for idx < pending.len && (r.opts.max_payload_size == 0 || size < r.opts.max_payload_size) {
			chunks << pending[idx]
			size += pending[idx].len
			idx++
		}
		if idx == 0 {
			break
		}
		pending = pending[idx..].clone()
		packet := chunks.join('\n')
		r.send(packet)
		packets << packet
	}
	return packets
}

// flush — собрать и отправить все строки (JS: flush()).
pub fn (mut r StatsdReporter) flush(items []MetricReportItem) []string {
	series := r.generate_series(items)
	if series.len == 0 {
		return []string{}
	}
	return r.send_chunks(series)
}

// metric_changed — метрика изменилась (JS: metricChanged(metric, value, labels)).
//
// Для счётчика/гейджа уходит текущее значение, для info — переданное значение,
// для гистограммы — наблюдённое значение (`|ms`).
pub fn (mut r StatsdReporter) metric_changed(metric &MetricBase, value Dyn, labels map[string]Dyn, timestamp i64) {
	if !r.match_metric_name(metric.name) {
		return
	}
	mut item := MetricReportItem{
		name:        metric.name
		typ:         metric.typ
		label_names: metric.label_names.clone()
	}
	mut rv := MetricReportValue{
		labels:    labels
		timestamp: timestamp
	}
	match metric.typ {
		metric_type_counter, metric_type_gauge {
			if current := metric.get(labels) {
				rv.value = current.value
				rv.has_value = true
			} else {
				rv.value = metric_any_to_f64(value)
				rv.has_value = true
			}
		}
		metric_type_info {
			rv.raw = value
			rv.has_raw = true
		}
		else {}
	}
	last := metric_any_to_f64(value)
	if line := r.generate_line(item, rv, last, true) {
		r.send(line)
	}
}

// drain_logs — забрать накопленные служебные сообщения.
pub fn (mut r StatsdReporter) drain_logs() []string {
	logs := r.logs.clone()
	r.logs.clear()
	return logs
}

// drain_errors — забрать накопленные ошибки.
pub fn (mut r StatsdReporter) drain_errors() []string {
	errors := r.errors.clone()
	r.errors.clear()
	return errors
}
