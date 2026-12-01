module vanadium

// Порт `src/metrics/reporters/prometheus.js` из MoleculerJS.
//
// Репортёр формирует текстовый ответ в формате Prometheus
// (`text/plain; version=0.0.4`) по пути `path` и раздаёт его по HTTP.
//
// Отличия от JS:
// - HTTP-сервера нет: `http.createServer/listen` из Node в V-стандарте
//   отсутствует. Вместо этого `handle_request` — чистая функция, которая по
//   URL и заголовку `Accept-Encoding` возвращает `PrometheusHttpResponse`
//   (статус, заголовки, тело). TODO(port): поднять `http.Server` и отдавать
//   `handle_request` из обработчика;
// - gzip-сжатие не реализовано (нет `zlib`): заголовок `Content-Encoding`
//   не выставляется, ответ всегда отдаётся как есть. TODO(port);
// - `stop()` не закрывает сервер (его нет), только сбрасывает флаг;
// - `registry.store` заменён срезом `[]MetricReportItem`;
// - `defaultLabels` в JS — функция от реестра (`registry.broker.namespace`,
//   `registry.broker.nodeID`); брокер ещё не портирован, поэтому здесь это
//   статическая карта `default_labels` (по умолчанию пустая). TODO(port):
//   подставлять namespace/nodeID из брокера;
// - `if (item.rate)` (truthy) заменено на `has_rate && rate != 0`: в JS
//   нулевая ставка тоже не попадает в ответ;
// - порядок меток фиксируется сортировкой (в JS — порядок вставки).

// PrometheusHttpResponse — ответ обработчика (JS: res.writeHead + res.end).
pub struct PrometheusHttpResponse {
pub mut:
	status  int
	headers map[string]string
	body    string
}

// PrometheusReporterOptions — опции репортёра (JS: PrometheusReporterOptions).
pub struct PrometheusReporterOptions {
	MetricReporterOpts
pub mut:
	// host — адрес прослушивания; пусто → '0.0.0.0' при port != 0
	// (JS: `host: null`).
	host string
	// port — порт; 0 — автовыбор (host при этом игнорируется)
	// (JS: `port: 3030`).
	port int = 3030
	// path — путь метрик (JS: `path: '/metrics'`).
	path string = '/metrics'
	// default_labels — метки, добавляемые к каждой метрике
	// (JS: `defaultLabels: registry => ({namespace, nodeID})`).
	default_labels map[string]Dyn
	// verbose — печатать служебные сообщения в stdout.
	verbose bool
}

// PrometheusReporter — Prometheus-репортёр (JS: class PrometheusReporter).
pub struct PrometheusReporter {
	MetricBaseReporter
pub mut:
	opts PrometheusReporterOptions
	// logs — буфер info/error-сообщений.
	logs []string
	// errors — буфер ошибок.
	errors []string
	// started — был ли `init()`.
	started bool
}

// new_prometheus_reporter — конструктор (JS: `new PrometheusReporter(opts)`).
//
// Логика `host`/`port` повторяет JS: без host и с ненулевым портом слушаем
// '0.0.0.0'; при `port == 0` host не используется (автовыбор порта).
pub fn new_prometheus_reporter(opts ?PrometheusReporterOptions) PrometheusReporter {
	mut o := opts or { PrometheusReporterOptions{} }
	if o.host == '' && o.port != 0 {
		o.host = '0.0.0.0'
	}
	if o.port == 0 {
		o.host = ''
	}
	return PrometheusReporter{
		MetricBaseReporter: new_metric_base_reporter(o.MetricReporterOpts)
		opts:               o
		logs:               []string{}
		errors:             []string{}
	}
}

// init — инициализация (JS: init(registry): http.createServer + listen).
pub fn (mut r PrometheusReporter) init(registry Dyn) {
	r.MetricBaseReporter.init(registry)
	// TODO(port): http.createServer + server.listen(port, host) + обработчик.
	addr := if r.opts.port == 0 { '0.0.0.0:0' } else { '${r.opts.host}:${r.opts.port}' }
	r.logs << 'Prometheus metric reporter listening on http://${addr}${r.opts.path} address.'
	r.started = true
}

// stop — остановить репортёр (JS: server.close()).
pub fn (mut r PrometheusReporter) stop() {
	// TODO(port): закрыть http-сервер.
	r.started = false
	r.MetricBaseReporter.stop()
}

// escape_label_value — экранирование значения метки (JS: escapeLabelValue).
pub fn (r &PrometheusReporter) escape_label_value(value Dyn) string {
	if value is string {
		return value.replace('\\', '\\\\').replace('"', '\\"')
	}
	return metric_report_label_value(value)
}

// label_value — значение метки с приоритетом extra > item > default
// (JS: Object.assign({}, defaultLabels, itemLabels, extraLabels)).
fn (r &PrometheusReporter) label_value(key string, item_labels map[string]Dyn, extra_labels map[string]Dyn) Dyn {
	if key in extra_labels {
		return extra_labels[key]
	}
	if key in item_labels {
		return item_labels[key]
	}
	return r.opts.default_labels[key]
}

// labels_to_str — метки в `{k="v",...}` (JS: labelsToStr).
//
// Порядок как в JS `Object.assign({}, defaultLabels, itemLabels, extraLabels)`:
// сначала ключи defaultLabels, затем новые ключи меток значения, затем
// дополнительные метки.
pub fn (r &PrometheusReporter) labels_to_str(item_labels map[string]Dyn, extra_labels map[string]Dyn) string {
	if r.opts.default_labels.len == 0 && item_labels.len == 0 && extra_labels.len == 0 {
		return ''
	}
	mut parts := []string{}
	for key in metric_report_sorted_keys(r.opts.default_labels) {
		parts << '${r.format_label_name(key)}="${r.escape_label_value(r.label_value(key, item_labels, extra_labels))}"'
	}
	for key in metric_report_sorted_keys(item_labels) {
		if key in r.opts.default_labels {
			continue
		}
		parts << '${r.format_label_name(key)}="${r.escape_label_value(r.label_value(key, item_labels, extra_labels))}"'
	}
	for key in metric_report_sorted_keys(extra_labels) {
		if key in r.opts.default_labels || key in item_labels {
			continue
		}
		parts << '${r.format_label_name(key)}="${r.escape_label_value(extra_labels[key])}"'
	}
	return '{' + parts.join(',') + '}'
}

// prometheus_value — значение в тексте ответа (JS: `val()` → 'NaN' для null).
fn prometheus_value(value f64, has_value bool) string {
	return if has_value { metric_number_str(value) } else { 'NaN' }
}

// prometheus_metric_name — имя метрики для Prometheus (JS: replace(/[.-]/g,'_')).
fn prometheus_metric_name(name string) string {
	return name.replace('.', '_').replace('-', '_')
}

// generate_response — тело ответа Prometheus (JS: generatePrometheusResponse).
//
// Метрики `os.datetime*` пропускаются (слишком много меток), как в JS.
pub fn (r &PrometheusReporter) generate_response(items []MetricReportItem) string {
	mut content := []string{}
	for metric in items {
		if !r.match_metric_name(metric.name) {
			continue
		}
		// Skip datetime metrics (register too much labels).
		if metric.name.starts_with('os.datetime') {
			continue
		}
		metric_name := prometheus_metric_name(r.format_metric_name(metric.name))
		metric_desc := if metric.description != '' {
			metric.description
		} else if metric.unit != '' {
			'${metric.name} (${metric.unit})'
		} else {
			metric.name
		}
		if metric.values.len == 0 {
			continue
		}
		match metric.typ {
			metric_type_counter, metric_type_gauge {
				content << '# HELP ${metric_name} ${metric_desc}'
				content << '# TYPE ${metric_name} ${metric.typ}'
				for value in metric.values {
					label_str := r.labels_to_str(value.labels, map[string]Dyn{})
					content << '${metric_name}${label_str} ${prometheus_value(value.value, value.has_value)}'
					if value.has_rate && value.rate != 0 {
						content << '${metric_name}_rate${label_str} ${prometheus_value(value.rate, true)}'
					}
				}
				content << ''
			}
			metric_type_info {
				content << '# HELP ${metric_name} ${metric_desc}'
				content << '# TYPE ${metric_name} gauge'
				for value in metric.values {
					mut extra := map[string]Dyn{}
					if value.has_raw {
						extra['value'] = value.raw
					}
					label_str := r.labels_to_str(value.labels, extra)
					content << '${metric_name}${label_str} 1'
				}
				content << ''
			}
			metric_type_histogram {
				content << '# HELP ${metric_name} ${metric_desc}'
				content << '# TYPE ${metric_name} ${metric.typ}'
				for value in metric.values {
					if value.has_buckets {
						for le in metric_report_sorted_numeric_keys(value.buckets.keys()) {
							mut extra := map[string]Dyn{}
							extra['le'] = Dyn(le)
							label_str := r.labels_to_str(value.labels, extra)
							content << '${metric_name}_bucket${label_str} ${prometheus_value(f64(value.buckets[le]), true)}'
						}
						// +Inf
						mut extra := map[string]Dyn{}
						extra['le'] = Dyn('+Inf')
						label_str := r.labels_to_str(value.labels, extra)
						content << '${metric_name}_bucket${label_str} ${prometheus_value(f64(value.count), true)}'
					}
					if value.has_quantiles {
						for key in metric_report_sorted_numeric_keys(value.quantiles.keys()) {
							mut extra := map[string]Dyn{}
							extra['quantile'] = Dyn(key)
							label_str := r.labels_to_str(value.labels, extra)
							content << '${metric_name}${label_str} ${prometheus_value(value.quantiles[key], true)}'
						}
						// Add other calculated values.
						label_str := r.labels_to_str(value.labels, map[string]Dyn{})
						content << '${metric_name}_sum${label_str} ${prometheus_value(value.sum, true)}'
						content << '${metric_name}_count${label_str} ${prometheus_value(f64(value.count), true)}'
						content << '${metric_name}_min${label_str} ${prometheus_value(value.min, value.has_min)}'
						content << '${metric_name}_mean${label_str} ${prometheus_value(value.mean, value.has_mean)}'
						content << '${metric_name}_variance${label_str} ${prometheus_value(value.variance, value.has_variance)}'
						content << '${metric_name}_stddev${label_str} ${prometheus_value(value.std_dev, value.has_std_dev)}'
						content << '${metric_name}_max${label_str} ${prometheus_value(value.max, value.has_max)}'
					}
					if value.has_rate && value.rate != 0 {
						label_str := r.labels_to_str(value.labels, map[string]Dyn{})
						content << '${metric_name}_rate${label_str} ${prometheus_value(value.rate, true)}'
					}
				}
				content << ''
			}
			else {}
		}
	}
	return content.join('\n')
}

// handle_request — обработка HTTP-запроса (JS: handler(req, res)).
//
// `url` сравнивается с `opts.path`; при совпадении отдаётся тело метрик с
// `Content-Type: text/plain; version=0.0.4; charset=utf-8`, иначе 404.
// gzip не поддерживается (нет zlib) — см. TODO(port).
pub fn (r &PrometheusReporter) handle_request(items []MetricReportItem, url string, accept_encoding string) PrometheusHttpResponse {
	if url != r.opts.path {
		return PrometheusHttpResponse{
			status:  404
			headers: map[string]string{}
			body:    ''
		}
	}
	mut headers := map[string]string{}
	headers['Content-Type'] = 'text/plain; version=0.0.4; charset=utf-8'
	if accept_encoding.contains('gzip') {
		// TODO(port): сжатие zlib.gzip и Content-Encoding: gzip.
	}
	return PrometheusHttpResponse{
		status:  200
		headers: headers
		body:    r.generate_response(items)
	}
}

// drain_logs — забрать накопленные служебные сообщения.
pub fn (mut r PrometheusReporter) drain_logs() []string {
	logs := r.logs.clone()
	r.logs.clear()
	return logs
}

// drain_errors — забрать накопленные ошибки.
pub fn (mut r PrometheusReporter) drain_errors() []string {
	errors := r.errors.clone()
	r.errors.clear()
	return errors
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &PrometheusReporterOptions) str() string {
	return 'PrometheusReporterOptions'
}
