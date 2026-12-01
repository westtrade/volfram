module vanadium

// Порт `src/metrics/reporters/datadog.js` из MoleculerJS.
//
// Репортёр собирает серии Datadog (`{metric, type, points, tags, host}`) и
// отправляет их на `POST {baseUrl}{apiVersion}{path}?api_key=...`.
//
// Отличия от JS:
// - HTTP-отправки нет (`fetch` в V-стандарте отсутствует): `flush()` собирает
//   JSON-тело и складывает его в `uploads` (журнал), `logger.debug` → `logs`.
//   TODO(port): POST через http-клиент, когда он появится в порте;
// - `apiKey` по умолчанию берётся из `DATADOG_API_KEY` (как в JS), проверка
//   ключа — в конструкторе: `new_datadog_reporter` возвращает `!DatadogReporter`
//   с `MoleculerError`, аналог `throw new MoleculerError(...)`;
// - `host` по умолчанию — `os.hostname()` (в JS `os.hostname()`);
// - `defaultLabels` в JS — функция от реестра (`registry.broker.namespace`,
//   `nodeID`); брокер ещё не портирован, поэтому здесь статическая карта
//   `default_labels`. TODO(port): подставлять namespace/nodeID из брокера;
// - `Date.now()` заменён параметром `now_ms` у `generate_series_at` (для
//   тестов); `generate_series` берёт текущее время;
// - `registry.store` заменён срезом `[]MetricReportItem`;
// - порядок меток/тегов/бакетов фиксируется сортировкой;
// - `metric.type` info не отправляется (в JS ветка закомментирована).

import json
import os
import time

// datadog_base_url — адрес API по умолчанию (JS: BASE_URL).
pub const datadog_base_url = 'https://api.datadoghq.com/api/'

// DatadogSeries — одна серия (JS: элемент массива `series`).
pub struct DatadogSeries {
pub mut:
	metric string
	// type — тип серии Datadog: gauge | rate | count (ключ JSON "type").
	typ    string @[json: 'type']
	// timestamp — POSIX-время точки в секундах (JS: points[0][0]).
	timestamp i64
	// value — значение точки (JS: points[0][1]).
	value f64
	tags   []string
	host   string
}

// to_json — серия в JSON Datadog (JS: элемент `series`).
//
// Точки собираются вручную (`"points":[[ts,value]]`): `[][]Dyn` в V 0.5.2
// кодируется пустой строкой, а `[][]f64` пишет timestamp как `1.7e+09`.
pub fn (s &DatadogSeries) to_json() string {
	tags := if s.tags.len > 0 { json.encode(s.tags) } else { '[]' }
	return '{"metric":${json.encode(s.metric)},"type":${json.encode(s.typ)},"points":[[${s.timestamp},${metric_number_str(s.value)}]],"tags":${tags},"host":${json.encode(s.host)}}'
}

// DatadogReporterOptions — опции репортёра (JS: DatadogReporterOptions).
pub struct DatadogReporterOptions {
	MetricReporterOpts
pub mut:
	// host — имя хоста в сериях; пусто → os.hostname()
	// (JS: `host: os.hostname()`).
	host string
	// base_url — база API (JS: `baseUrl: BASE_URL`).
	base_url string = datadog_base_url
	// api_version — версия API (JS: `apiVersion: 'v1'`).
	api_version string = 'v1'
	// path — путь серий (JS: `path: '/series'`).
	path string = '/series'
	// api_key — ключ API; пусто → DATADOG_API_KEY (JS: `process.env.DATADOG_API_KEY`).
	api_key string
	// default_labels — метки, добавляемые к каждой серии.
	default_labels map[string]Dyn
	// interval — период flush в секундах (JS: `interval: 10`).
	interval int = 10
	// verbose — печатать служебные сообщения в stdout.
	verbose bool
}

// DatadogReporter — Datadog-репортёр (JS: class DatadogReporter).
pub struct DatadogReporter {
	MetricBaseReporter
pub mut:
	opts DatadogReporterOptions
	// uploads — JSON-тела, которые ушли бы на сервер (замена fetch).
	uploads []string
	// last_url — адрес, на который шла бы отправка.
	last_url string
	// logs — буфер debug/warn-сообщений.
	logs []string
	// errors — буфер ошибок.
	errors []string
	// started — был ли `init()` с включённым интервалом.
	started bool
}

// new_datadog_reporter — конструктор (JS: `new DatadogReporter(opts)`).
//
// Без ключа API возвращает ошибку, как JS бросает `MoleculerError`.
pub fn new_datadog_reporter(opts ?DatadogReporterOptions) !DatadogReporter {
	mut o := opts or { DatadogReporterOptions{} }
	if o.host == '' {
		o.host = os.hostname() or { '' }
	}
	if o.api_key == '' {
		o.api_key = os.getenv('DATADOG_API_KEY')
	}
	if o.api_key == '' {
		return IError(moleculer_error('Datadog API key is missing. Set DATADOG_API_KEY environment variable.',
			500, 'MOLECULER_ERROR', map[string]Dyn{}))
	}
	return DatadogReporter{
		MetricBaseReporter: new_metric_base_reporter(o.MetricReporterOpts)
		opts:               o
		uploads:            []string{}
		logs:               []string{}
		errors:             []string{}
	}
}

// init — инициализация (JS: init(registry)): флаг таймера.
pub fn (mut r DatadogReporter) init(registry Dyn) {
	r.MetricBaseReporter.init(registry)
	if r.opts.interval > 0 {
		// TODO(port): setInterval(() => this.flush(), interval * 1000).unref().
		r.started = true
	}
}

// stop — остановить репортёр (JS: clearInterval).
pub fn (mut r DatadogReporter) stop() {
	r.started = false
	r.MetricBaseReporter.stop()
}

// api_url — адрес отправки (JS: `${baseUrl}${apiVersion}${path}?api_key=${apiKey}`).
pub fn (r &DatadogReporter) api_url() string {
	return '${r.opts.base_url}${r.opts.api_version}${r.opts.path}?api_key=${r.opts.api_key}'
}

// escape_label_value — экранирование значения метки (JS: escapeLabelValue).
pub fn (r &DatadogReporter) escape_label_value(value Dyn) string {
	if value is string {
		return value.replace('\\', '\\\\').replace('"', '\\"')
	}
	return metric_report_label_value(value)
}

// labels_to_tags — метки в теги Datadog (JS: labelsToTags).
//
// defaultLabels + метки значения, `key:value` списком.
pub fn (r &DatadogReporter) labels_to_tags(item_labels map[string]Dyn) []string {
	mut tags := []string{}
	// Порядок как в JS `Object.assign({}, defaultLabels, itemLabels)`: сначала
	// ключи defaultLabels, затем ключи только из меток значения.
	for key in metric_report_sorted_keys(r.opts.default_labels) {
		value := if key in item_labels { item_labels[key] } else { r.opts.default_labels[key] }
		tags << '${r.format_label_name(key)}:${r.escape_label_value(value)}'
	}
	for key in metric_report_sorted_keys(item_labels) {
		if key in r.opts.default_labels {
			continue
		}
		tags << '${r.format_label_name(key)}:${r.escape_label_value(item_labels[key])}'
	}
	return tags
}

// posix_timestamp — секунды из миллисекунд (JS: Math.floor(time / 1000)).
pub fn posix_timestamp(ms i64) i64 {
	return ms / 1000
}

// datadog_series — серия с одной точкой (JS: объект series.push).
fn (r &DatadogReporter) datadog_series(metric string, typ string, now i64, value f64, tags []string) DatadogSeries {
	return DatadogSeries{
		metric:    metric
		typ:       typ
		timestamp: now
		value:     value
		tags:      tags
		host:      r.opts.host
	}
}

// generate_series_at — серии на момент `now_ms` (JS: generateDatadogSeries).
//
// `os.datetime*` пропускается (слишком много меток), как в JS.
pub fn (r &DatadogReporter) generate_series_at(items []MetricReportItem, now_ms i64) []DatadogSeries {
	mut series := []DatadogSeries{}
	now := posix_timestamp(now_ms)
	for metric in items {
		if !r.match_metric_name(metric.name) {
			continue
		}
		if metric.name.starts_with('os.datetime') {
			continue
		}
		if metric.values.len == 0 {
			continue
		}
		match metric.typ {
			metric_type_counter, metric_type_gauge {
				for value in metric.values {
					series << r.datadog_series(r.format_metric_name(metric.name), 'gauge',
						now, value.value, r.labels_to_tags(value.labels))
				}
			}
			metric_type_histogram {
				for value in metric.values {
					tags := r.labels_to_tags(value.labels)
					if value.has_buckets {
						for le in metric_report_sorted_numeric_keys(value.buckets.keys()) {
							series << r.datadog_series(r.format_metric_name('${metric.name}.bucket_${le}'),
								'rate', now, f64(value.buckets[le]), tags)
						}
						// +Inf
						series << r.datadog_series(r.format_metric_name('${metric.name}.bucket_inf'),
							'rate', now, f64(value.count), tags)
					}
					if value.has_quantiles {
						for key in metric_report_sorted_numeric_keys(value.quantiles.keys()) {
							series << r.datadog_series(r.format_metric_name('${metric.name}.q${key}'),
								'rate', now, value.quantiles[key], tags)
						}
						// Add other calculated values.
						series << r.datadog_series(r.format_metric_name('${metric.name}.sum'),
							'rate', now, value.sum, tags)
						series << r.datadog_series(r.format_metric_name('${metric.name}.count'),
							'rate', now, f64(value.count), tags)
						series << r.datadog_series(r.format_metric_name('${metric.name}.min'),
							'rate', now, value.min, tags)
						series << r.datadog_series(r.format_metric_name('${metric.name}.mean'),
							'rate', now, value.mean, tags)
						series << r.datadog_series(r.format_metric_name('${metric.name}.variance'),
							'rate', now, value.variance, tags)
						series << r.datadog_series(r.format_metric_name('${metric.name}.stddev'),
							'rate', now, value.std_dev, tags)
						series << r.datadog_series(r.format_metric_name('${metric.name}.max'),
							'rate', now, value.max, tags)
					}
				}
			}
			else {}
		}
	}
	return series
}

// generate_series — серии на текущий момент (JS: generateDatadogSeries).
pub fn (r &DatadogReporter) generate_series(items []MetricReportItem) []DatadogSeries {
	return r.generate_series_at(items, time.now().unix_milli())
}

// payload_json — тело запроса (JS: `JSON.stringify({ series })`).
pub fn (r &DatadogReporter) payload_json(series []DatadogSeries) string {
	mut parts := []string{}
	for s in series {
		parts << s.to_json()
	}
	return '{"series":[' + parts.join(',') + ']}'
}

// flush — собрать и «отправить» серии (JS: flush()).
//
// TODO(port): fetch POST с заголовком `Content-Type: application/json`.
// Возвращает тело запроса или `none`, если серий нет.
pub fn (mut r DatadogReporter) flush(items []MetricReportItem) ?string {
	series := r.generate_series(items)
	if series.len == 0 {
		return none
	}
	body := r.payload_json(series)
	r.uploads << body
	r.last_url = r.api_url()
	r.logs << 'Metrics are uploaded to DataDog. Status: dry-run'
	if r.opts.verbose {
		println(body)
	}
	return body
}

// drain_logs — забрать накопленные служебные сообщения.
pub fn (mut r DatadogReporter) drain_logs() []string {
	logs := r.logs.clone()
	r.logs.clear()
	return logs
}

// drain_errors — забрать накопленные ошибки.
pub fn (mut r DatadogReporter) drain_errors() []string {
	errors := r.errors.clone()
	r.errors.clear()
	return errors
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &DatadogReporterOptions) str() string {
	return 'DatadogReporterOptions'
}
