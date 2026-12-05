// Порт references/moleculer/src/tracing/exporters/zipkin.js
// Отличия:
//  - нет `fetch`: экспортер формирует HTTP-запрос (URL, заголовки, JSON-тело)
//    и складывает его в `requests`; реальная отправка — TODO(port);
//  - нет `setInterval`: таймер имитируется флагом `has_timer`, flush() зовётся
//    вручную;
//  - `defaultTags`-функция не вызывается (Dyn нельзя вызвать) — берётся значение;
//  - ID спанов — hex-строки, отсутствующий ID — null; время — микросекунды,
//    отсутствующее время — null; `kind` = SERVER (как в JS), аннотации только
//    для ошибки.
module volfram

import os

// ZipkinHttpRequest — подготовленный HTTP-запрос (вместо fetch).
pub struct ZipkinHttpRequest {
pub mut:
	url     string
	method  string
	headers map[string]string
	body    string
}

// ZipkinTraceExporter — экспортер Zipkin (zipkin.js).
@[heap]
pub struct ZipkinTraceExporter {
pub mut:
	BaseTraceExporter
	queue        []Span
	default_tags map[string]Dyn
	requests     []ZipkinHttpRequest
	messages     []string
	has_timer    bool
}

// new_zipkin_trace_exporter — конструктор (zipkin.js: constructor).
pub fn new_zipkin_trace_exporter(opts ?map[string]Dyn) ZipkinTraceExporter {
	mut base := new_base_trace_exporter(opts)
	mut o := base.opts
	defaults_deep(mut o, map[string]Dyn{
		'baseURL': Dyn(zipkin_env_or('ZIPKIN_URL', 'http://localhost:9411'))
		'interval': Dyn(5)
		'payloadOptions': Dyn(map[string]Dyn{
			'debug':  Dyn(false)
			'shared': Dyn(false)
		})
		'defaultTags': null_value()
		'headers': Dyn(map[string]Dyn{
			'Content-Type': Dyn('application/json')
		})
	})
	base.opts = o
	return ZipkinTraceExporter{
		BaseTraceExporter: base
		queue:             []Span{}
		default_tags:      map[string]Dyn{}
		requests:          []ZipkinHttpRequest{}
		messages:          []string{}
		has_timer:         false
	}
}

// zipkin_env_or — значение переменной окружения или значение по умолчанию.
fn zipkin_env_or(name string, def string) string {
	if v := os.getenv_opt(name) {
		if v != '' {
			return v
		}
	}
	return def
}

// init — инициализация (zipkin.js: init).
pub fn (mut e ZipkinTraceExporter) init(tracer TraceExporterTracer) {
	e.BaseTraceExporter.init(tracer)
	interval := as_int(e.BaseTraceExporter.opts['interval'] or { Dyn(5) })
	// TODO(port): в JS здесь setInterval(() => this.flush(), interval * 1000)
	// с timer.unref(). В порту таймеров нет.
	e.has_timer = interval > 0
	dt := e.BaseTraceExporter.opts['defaultTags'] or { null_value() }
	if !is_null(dt) {
		if flat := e.BaseTraceExporter.flatten_tags_with(dt, true, '') {
			e.default_tags = flat
		}
	}
}

// stop — останавливает «таймер» (zipkin.js: stop).
pub fn (mut e ZipkinTraceExporter) stop() ! {
	e.has_timer = false
}

// span_started — в JS Zipkin не переопределяет spanStarted (no-op).
pub fn (mut e ZipkinTraceExporter) span_started(span &Span) ! {}

// span_finished — кладёт спан в очередь (zipkin.js: spanFinished).
pub fn (mut e ZipkinTraceExporter) span_finished(span &Span) ! {
	e.queue << *span
	if !e.has_timer {
		e.flush()
	}
}

// send_span — алиас span_finished.
pub fn (mut e ZipkinTraceExporter) send_span(span &Span) ! {
	e.span_finished(span)!
}

// flush — формирует запрос и очищает очередь (zipkin.js: flush).
pub fn (mut e ZipkinTraceExporter) flush() []Dyn {
	if e.queue.len == 0 {
		return []Dyn{}
	}
	data := e.generate_tracing_data()
	e.queue = []Span{}
	base_url := as_string(e.BaseTraceExporter.opts['baseURL'] or { Dyn('http://localhost:9411') })
	mut headers := map[string]string{}
	raw_headers := as_map(e.BaseTraceExporter.opts['headers'] or { Dyn(map[string]Dyn{}) })
	for k, v in raw_headers {
		headers[k] = trace_to_string(v)
	}
	if headers.len == 0 {
		headers['Content-Type'] = 'application/json'
	}
	req := ZipkinHttpRequest{
		url:     '${base_url}/api/v2/spans'
		method:  'post'
		headers: headers
		body:    zipkin_payload_json(data)
	}
	// TODO(port): в JS здесь fetch(req).then(res => ...).catch(err => ...).
	e.requests << req
	e.messages << 'TODO(port): fetch is not implemented. Tracing spans (${data.len} spans) prepared for Zipkin.'
	return data
}

// generate_tracing_data — payload для Zipkin (zipkin.js: generateTracingData).
pub fn (mut e ZipkinTraceExporter) generate_tracing_data() []Dyn {
	mut out := []Dyn{}
	for span in e.queue {
		out << Dyn(e.make_payload(&span))
	}
	return out
}

// make_payload — Zipkin v2 payload (zipkin.js: makePayload).
pub fn (e &ZipkinTraceExporter) make_payload(span &Span) map[string]Dyn {
	service_name := if span.service.full_name != '' { span.service.full_name } else { '' }
	mut m := map[string]Dyn{}
	m['name'] = Dyn(span.name)
	m['kind'] = Dyn('SERVER')
	m['traceId'] = zipkin_id_value(e.convert_id(span.trace_id))
	m['id'] = zipkin_id_value(e.convert_id(span.id))
	m['parentId'] = zipkin_id_value(e.convert_id(span.parent_id))
	m['localEndpoint'] = Dyn(map[string]Dyn{
		'serviceName': if service_name != '' { Dyn(service_name) } else { null_value() }
	})
	m['remoteEndpoint'] = Dyn(map[string]Dyn{
		'serviceName': if service_name != '' { Dyn(service_name) } else { null_value() }
	})
	mut annotations := []Dyn{}
	mut tags := map[string]Dyn{}
	tags['service'] = if service_name != '' { Dyn(service_name) } else { null_value() }
	tags['span.type'] = Dyn(span.typ)
	if span.has_error {
		tags['error'] = Dyn(if span.error_message != '' { span.error_message } else { 'Unknown error' })
		annotations << Dyn(map[string]Dyn{
			'value': Dyn('error')
			'endpoint': Dyn(map[string]Dyn{
				'serviceName': if service_name != '' { Dyn(service_name) } else { null_value() }
				'ipv4':        Dyn('')
				'port':        Dyn(0)
			})
			'timestamp': zipkin_time(span.finish_time)
		})
	}
	m['annotations'] = Dyn(annotations)
	m['timestamp'] = zipkin_time(span.start_time)
	m['duration'] = if span.finish_time != 0 { Dyn(i64(span.duration * 1000.0 + 0.5)) } else { null_value() }
	payload_opts := as_map(e.BaseTraceExporter.opts['payloadOptions'] or { Dyn(map[string]Dyn{}) })
	m['debug'] = Dyn(as_bool(payload_opts['debug'] or { Dyn(false) }))
	m['shared'] = Dyn(as_bool(payload_opts['shared'] or { Dyn(false) }))

	for k, v in e.default_tags {
		tags[k] = v
	}
	if flat := e.BaseTraceExporter.flatten_tags_with(Dyn(span.tags), true, '') {
		for k, v in flat {
			tags[k] = v
		}
	}
	if span.has_error {
		// Ошибка переносится целиком, если она пришла объектом; иначе
		// собирается запасная (`if (isObject(span.error)) ...`,
		// `references/moleculer/src/tracing/exporters/zipkin.js:185-203`).
		err := span.error_obj or { moleculer_error(span.error_message, 500, 'ERROR', map[string]Dyn{}) }
		if err_obj := e.BaseTraceExporter.error_to_object(Dyn(err)) {
			if flat := e.BaseTraceExporter.flatten_tags_with(Dyn(err_obj), true, 'error') {
				for k, v in flat {
					tags[k] = v
				}
			}
		}
	}
	m['tags'] = Dyn(tags)
	return m
}

// convert_id — Zipkin-идентификатор (zipkin.js: convertID).
pub fn (e &ZipkinTraceExporter) convert_id(id string) string {
	if id == '' {
		return ''
	}
	clean := id.replace('-', '')
	return if clean.len > 16 { clean[..16] } else { clean }
}

// convert_time — JS timestamp → микросекунды (zipkin.js: convertTime).
pub fn (e &ZipkinTraceExporter) convert_time(ts i64) i64 {
	return ts * 1000
}

// zipkin_payload_json — JSON тела запроса.
fn zipkin_payload_json(data []Dyn) string {
	return json_encode_any(Dyn(data))
}

// zipkin_id_value — null для пустого ID.
fn zipkin_id_value(id string) Dyn {
	if id == '' {
		return null_value()
	}
	return Dyn(id)
}

// zipkin_time — null для отсутствующего времени (0 в V).
fn zipkin_time(ts i64) Dyn {
	if ts == 0 {
		return null_value()
	}
	return Dyn(ts * 1000)
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &ZipkinTraceExporter) str() string {
	return 'ZipkinTraceExporter'
}
