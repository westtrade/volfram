// Порт references/moleculer/src/tracing/exporters/datadog.js
// Отличия:
//  - нет пакета `dd-trace` (и его SpanContext/DatadogID/scope): вместо создания
//    dd-спанов экспортер собирает JSON-payload формата Datadog v0.4 в очередь
//    `queue`; сетевая отправка (её делает dd-trace) отсутствует — TODO(port);
//  - `activatePromise`/async_hooks/scope не переносились: в V нет
//    async_hooks и промисов, а без dd-trace активировать нечего;
//  - monkey-patch `tracer.getCurrentTraceID`/`getActiveSpanID` не переносился
//    (нет ddScope, подменять нечего);
//  - `defaultTags`-функция не поддерживается — только карта тегов;
//  - логи спанов кладутся в payload-поле `logs` (в dd-trace их обрабатывает
//    сам `ddSpan.log`).
module vanadium

import math
import os

// datadog_default_agent_url — адрес агента по умолчанию.
pub const datadog_default_agent_url = 'http://localhost:8126'

// DatadogTraceExporter — экспортер в Datadog (datadog.js).
@[heap]
pub struct DatadogTraceExporter {
pub mut:
	BaseTraceExporter
	started      map[string]bool
	queue        []Dyn
	default_tags map[string]Dyn
	messages     []string
	available    bool
}

// new_datadog_trace_exporter — конструктор (datadog.js: constructor).
pub fn new_datadog_trace_exporter(opts ?map[string]Dyn) DatadogTraceExporter {
	mut base := new_base_trace_exporter(opts)
	mut o := base.opts
	env := os.getenv_opt('DD_ENVIRONMENT') or { '' }
	defaults_deep(mut o, map[string]Dyn{
		'agentUrl':         Dyn(os.getenv_opt('DD_AGENT_URL') or { datadog_default_agent_url })
		'env':              if env != '' { Dyn(env) } else { null_value() }
		'samplingPriority': Dyn('AUTO_KEEP')
		'defaultTags':      null_value()
		'tracerOptions':    null_value()
	})
	base.opts = o
	return DatadogTraceExporter{
		BaseTraceExporter: base
		started:           map[string]bool{}
		queue:             []Dyn{}
		default_tags:      map[string]Dyn{}
		messages:          []string{}
		available:         false
	}
}

// init — инициализация (datadog.js: init).
pub fn (mut e DatadogTraceExporter) init(tracer TraceExporterTracer) {
	e.BaseTraceExporter.init(tracer)
	// TODO(port): в JS здесь require("dd-trace") и при отсутствии пакета —
	// broker.fatal("The 'dd-trace' package is missing! Please install it with
	// 'npm install dd-trace --save' command!"). В порту внешних пакетов нет,
	// поэтому экспортер работает в offline-режиме: собирает payload в очередь.
	e.available = false
	e.messages << "TODO(port): The 'dd-trace' package is missing! Please install it with 'npm install dd-trace --save' command! Offline payload mode is used."
	dt := e.BaseTraceExporter.opts['defaultTags'] or { null_value() }
	if dt_map := datadog_dyn_map(dt) {
		if flat := e.BaseTraceExporter.flatten_tags_with(Dyn(dt_map), true, '') {
			e.default_tags = flat
		}
	}
}

// stop — очищает состояние (datadog.js: stop).
pub fn (mut e DatadogTraceExporter) stop() ! {
	e.started = map[string]bool{}
	e.queue = []Dyn{}
}

// span_started — запоминает активный спан (datadog.js: spanStarted).
pub fn (mut e DatadogTraceExporter) span_started(span &Span) ! {
	e.started[span.id] = true
}

// span_finished — собирает payload завершённого спана (datadog.js: spanFinished).
pub fn (mut e DatadogTraceExporter) span_finished(span &Span) ! {
	if span.id !in e.started {
		return
	}
	e.started.delete(span.id)
	e.queue << Dyn(e.make_payload(span))
}

// send_span — алиас span_finished.
pub fn (mut e DatadogTraceExporter) send_span(span &Span) ! {
	e.span_finished(span)!
}

// flush — отдаёт накопленные payload'ы и очищает очередь.
// TODO(port): в JS отправкой занимается dd-trace (HTTP на opts.agentUrl).
pub fn (mut e DatadogTraceExporter) flush() []Dyn {
	if e.queue.len == 0 {
		return []Dyn{}
	}
	data := e.queue.clone()
	e.queue = []Dyn{}
	e.messages << 'Tracing spans (${data.len} spans) are uploaded to Datadog. Status: TODO(port) — network disabled'
	return data
}

// make_payload — JSON-payload одного спана в формате Datadog v0.4.
pub fn (mut e DatadogTraceExporter) make_payload(span &Span) map[string]Dyn {
	service_name := span.service.full_name
	// defaultsDeep({}, span.tags, {span:{kind,type}, type, resource, sampling.priority}, defaultTags)
	mut tags := map[string]Dyn{}
	for k, v in span.tags {
		tags[k] = v
	}
	mut dflt := map[string]Dyn{}
	dflt['span'] = Dyn(map[string]Dyn{
		'kind': Dyn('server')
		'type': Dyn(span.typ)
	})
	dflt['type'] = Dyn(span.typ)
	if action := datadog_trace_action_name(span) {
		dflt['resource'] = Dyn(action)
	}
	dflt['sampling.priority'] = e.BaseTraceExporter.opts['samplingPriority'] or { Dyn('AUTO_KEEP') }
	defaults_deep(mut tags, dflt)
	if e.default_tags.len > 0 {
		defaults_deep(mut tags, e.default_tags)
	}
	flat := e.BaseTraceExporter.flatten_tags(Dyn(tags)) or { map[string]Dyn{} }
	mut meta := map[string]Dyn{}
	for k, v in flat {
		meta[k] = v
	}
	if 'env' in e.BaseTraceExporter.opts {
		env := e.BaseTraceExporter.opts['env'] or { null_value() }
		if !is_null(env) {
			meta['env'] = env
		}
	}
	if service_name != '' {
		meta['service.name'] = Dyn(service_name)
	}
	if span.has_error {
		err := datadog_trace_span_error(span)
		if err_obj := e.BaseTraceExporter.error_to_object(err) {
			for k, v in err_obj {
				meta['error.${k}'] = v
			}
		}
	}
	typ := as_string(meta['type'] or { Dyn('custom') })
	resource := meta['resource'] or { null_value() }
	service := if service_name != '' { Dyn(service_name) } else { null_value() }
	meta.delete('type')
	meta.delete('resource')
	meta.delete('service.name')
	error_value := if span.has_error { 1 } else { 0 }
	mut m := map[string]Dyn{}
	m['trace_id'] = datadog_trace_id_dyn(span.trace_id, 16)
	m['span_id'] = datadog_trace_id_dyn(span.id, 16)
	m['parent_id'] = datadog_trace_id_dyn(span.parent_id, 16)
	m['name'] = Dyn(span.name)
	m['resource'] = resource
	m['service'] = service
	m['type'] = Dyn(typ)
	m['start'] = Dyn(i64(math.round(f64(span.start_time) * 1000000.0)))
	m['duration'] = Dyn(i64(math.round(span.duration * 1000000.0)))
	m['error'] = Dyn(error_value)
	m['meta'] = Dyn(meta)
	if span.logs.len > 0 {
		mut logs := []Dyn{}
		for l in span.logs {
			logs << Dyn(map[string]Dyn{
				'event':   Dyn(l.name)
				'payload': Dyn(l.fields)
				'time':    Dyn(l.time)
			})
		}
		m['logs'] = Dyn(logs)
	}
	return m
}

// payload_json — JSON-строка payload'а (как её отправил бы dd-trace).
pub fn datadog_trace_payload_json(data []Dyn) string {
	return json_encode_any(Dyn(data))
}

// add_tags — рекурсивное добавление тегов (datadog.js: addTags).
pub fn (mut e DatadogTraceExporter) add_tags(mut target map[string]Dyn, key string, value Dyn, prefix string) {
	name := if prefix != '' { '${prefix}.${key}' } else { key }
	if value is map[string]Dyn {
		for k, v in value {
			e.add_tags(mut target, k, v, name)
		}
		return
	}
	if value is []Dyn {
		for i, v in value {
			e.add_tags(mut target, '${i}', v, name)
		}
		return
	}
	target[name] = value
}

// datadog_trace_id_dyn — id в виде числа (hex, не более max_digits цифр) либо null.
fn datadog_trace_id_dyn(id string, max_digits int) Dyn {
	n := datadog_trace_convert_id(id, max_digits) or { return null_value() }
	return Dyn(n)
}

// datadog_trace_convert_id — hex-строка → число (datadog.js: convertID).
pub fn datadog_trace_convert_id(id string, max_digits int) ?i64 {
	if id == '' {
		return none
	}
	hex := id.replace('-', '')
	mut value := i64(0)
	mut count := 0
	for c in hex {
		if count >= max_digits {
			break
		}
		d := datadog_hex_digit(c)
		if d < 0 {
			return none
		}
		value = value * 16 + i64(d)
		count++
	}
	if count == 0 {
		return none
	}
	return value
}

// datadog_trace_action_name — span.tags.action.name, если задан.
fn datadog_trace_action_name(span &Span) ?string {
	if 'action' in span.tags {
		action := span.tags['action'] or { return none }
		if action is map[string]Dyn {
			name := action['name'] or { return none }
			if name is string {
				return name
			}
		}
	}
	return none
}

// datadog_trace_span_error — span.error в виде Dyn (true либо MoleculerError).
fn datadog_trace_span_error(span &Span) Dyn {
	if !span.has_error {
		return Dyn(false)
	}
	if span.error_message != '' {
		return Dyn(moleculer_error(span.error_message, 500, 'ERROR', map[string]Dyn{}))
	}
	return Dyn(true)
}

// datadog_dyn_map — Dyn → map (без smartcast в вызывающем коде).
fn datadog_dyn_map(d Dyn) ?map[string]Dyn {
	if d is map[string]Dyn {
		return d
	}
	return none
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &DatadogTraceExporter) str() string {
	return 'DatadogTraceExporter'
}
