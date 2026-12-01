// Порт references/moleculer/src/tracing/exporters/datadog-simple.js
// Отличия:
//  - нет пакета `dd-trace` и HTTP-клиента: экспортер только собирает payload
//    в формате Datadog (/v0.4/traces) и складывает его в очередь; сетевой
//    отправки нет — см. TODO(port) в `flush`;
//  - нет `setInterval`: периодический flush заменён явным вызовом `flush()`;
//  - `defaultTags`-функция не поддерживается (в V нет вызова Dyn как функции) —
//    принимается только готовая карта тегов;
//  - `span.error` в JS — Error|true, здесь — `has_error` + `error_message`.
module vanadium

import math
import os

// datadog_simple_default_agent_url — адрес агента по умолчанию.
pub const datadog_simple_default_agent_url = 'http://localhost:8126/v0.4/traces'

// DatadogSimpleTraceExporter — простой экспортер в Datadog (datadog-simple.js).
// Не требует dd-trace: преобразует спаны в JSON-структуру агента Datadog.
@[heap]
pub struct DatadogSimpleTraceExporter {
pub mut:
	BaseTraceExporter
	queue        []Span
	default_tags map[string]Dyn
	messages     []string
}

// new_datadog_simple_trace_exporter — конструктор (datadog-simple.js: constructor).
pub fn new_datadog_simple_trace_exporter(opts ?map[string]Dyn) DatadogSimpleTraceExporter {
	mut base := new_base_trace_exporter(opts)
	mut o := base.opts
	defaults_deep(mut o, map[string]Dyn{
		'agentUrl':    Dyn(os.getenv_opt('DD_AGENT_URL') or { datadog_simple_default_agent_url })
		'interval':    Dyn(5)
		'defaultTags': null_value()
	})
	base.opts = o
	return DatadogSimpleTraceExporter{
		BaseTraceExporter: base
		queue:             []Span{}
		default_tags:      map[string]Dyn{}
		messages:          []string{}
	}
}

// init — инициализация (datadog-simple.js: init).
pub fn (mut e DatadogSimpleTraceExporter) init(tracer TraceExporterTracer) {
	e.BaseTraceExporter.init(tracer)
	interval := as_int(e.BaseTraceExporter.opts['interval'] or { Dyn(5) })
	if interval > 0 {
		// TODO(port): в JS здесь setInterval(() => this.flush(), interval * 1000)
		// с timer.unref(); в порту таймеров нет — flush() вызывается вручную.
	}
	dt := e.BaseTraceExporter.opts['defaultTags'] or { null_value() }
	if dt_map := datadog_simple_dyn_map(dt) {
		if flat := e.BaseTraceExporter.flatten_tags_with(Dyn(dt_map), true, '') {
			e.default_tags = flat
		}
	}
}

// stop — очищает очередь (datadog-simple.js: stop).
pub fn (mut e DatadogSimpleTraceExporter) stop() ! {
	e.queue = []Span{}
}

// span_started — в datadog-simple.js не используется.
pub fn (mut e DatadogSimpleTraceExporter) span_started(span &Span) ! {}

// span_finished — складывает спан в очередь на отправку.
pub fn (mut e DatadogSimpleTraceExporter) span_finished(span &Span) ! {
	e.queue << *span
}

// send_span — алиас span_finished (базовый контракт экспортера).
pub fn (mut e DatadogSimpleTraceExporter) send_span(span &Span) ! {
	e.span_finished(span)!
}

// flush — формирует payload и очищает очередь (datadog-simple.js: flush).
pub fn (mut e DatadogSimpleTraceExporter) flush() []Dyn {
	if e.queue.len == 0 {
		return []Dyn{}
	}
	data := e.generate_datadog_tracing_data()
	count := e.queue.len
	e.queue = []Span{}
	// TODO(port): POST JSON на opts.agentUrl с Content-Type application/json
	// (в JS — fetch + res.text()). Сеть в порту отключена.
	e.messages << 'Tracing spans (${data.len} traces, ${count} spans) are uploaded to Datadog. Status: TODO(port) — network disabled'
	return data
}

// generate_datadog_tracing_data — группирует спаны по traceID
// (datadog-simple.js: generateDatadogTracingData).
pub fn (mut e DatadogSimpleTraceExporter) generate_datadog_tracing_data() []Dyn {
	mut traces := map[string][]Dyn{}
	mut order := []string{}
	for span in e.queue {
		if span.trace_id !in traces {
			traces[span.trace_id] = []Dyn{}
			order << span.trace_id
		}
		mut group := traces[span.trace_id] or { []Dyn{} }
		group << Dyn(e.make_dd_span(&span))
		traces[span.trace_id] = group
	}
	mut out := []Dyn{}
	for trace_id in order {
		out << Dyn(traces[trace_id] or { []Dyn{} })
	}
	return out
}

// make_dd_span — payload одного спана (datadog-simple.js: makeDDsPan).
pub fn (mut e DatadogSimpleTraceExporter) make_dd_span(span &Span) map[string]Dyn {
	mut meta := map[string]Dyn{}
	for k, v in e.default_tags {
		meta[k] = v
	}
	if flat := e.BaseTraceExporter.flatten_tags(Dyn(span.tags)) {
		for k, v in flat {
			meta[k] = v
		}
	}
	if span.has_error {
		err := datadog_simple_span_error(span)
		if err_obj := e.BaseTraceExporter.error_to_object(err) {
			for k, v in err_obj {
				meta['error.${k}'] = v
			}
		}
	}
	mut m := map[string]Dyn{}
	m['trace_id'] = datadog_simple_id_dyn(span.trace_id)
	m['span_id'] = datadog_simple_id_dyn(span.id)
	m['parent_id'] = datadog_simple_id_dyn(span.parent_id)
	m['name'] = Dyn(span.name)
	m['resource'] = datadog_simple_action_name(span)
	if span.service.full_name != '' {
		m['service'] = Dyn(span.service.full_name)
	} else {
		m['service'] = null_value()
	}
	m['type'] = Dyn('custom')
	m['start'] = Dyn(i64(math.round(f64(span.start_time) * 1000000.0)))
	m['duration'] = Dyn(i64(math.round(span.duration * 1000000.0)))
	error_value := if span.has_error { 1 } else { 0 }
	m['error'] = Dyn(error_value)
	m['meta'] = Dyn(meta)
	return m
}

// payload_json — JSON-строка payload (как её отправил бы flush в JS).
pub fn datadog_simple_payload_json(data []Dyn) string {
	return json_encode_any(Dyn(data))
}

// datadog_simple_dyn_map — Dyn → map (без smartcast в вызывающем коде).
fn datadog_simple_dyn_map(d Dyn) ?map[string]Dyn {
	if d is map[string]Dyn {
		return d
	}
	return none
}

// datadog_simple_id_dyn — id спана в виде числа либо JSON null.
fn datadog_simple_id_dyn(id string) Dyn {
	n := datadog_simple_convert_id_to_number(id) or { return null_value() }
	return Dyn(n)
}

// datadog_simple_action_name — span.tags.action.name либо null.
fn datadog_simple_action_name(span &Span) Dyn {
	if 'action' in span.tags {
		action := span.tags['action'] or { return null_value() }
		if action is map[string]Dyn {
			return action['name'] or { null_value() }
		}
	}
	return null_value()
}

// datadog_simple_span_error — span.error в виде Dyn (true либо MoleculerError).
fn datadog_simple_span_error(span &Span) Dyn {
	if !span.has_error {
		return Dyn(false)
	}
	if span.error_message != '' {
		return Dyn(moleculer_error(span.error_message, 500, 'ERROR', map[string]Dyn{}))
	}
	return Dyn(true)
}

// datadog_simple_convert_id_to_number — parseInt(str.substring(0, 8), 16)
// (datadog-simple.js: convertIDToNumber). null → none (в JSON это null).
pub fn datadog_simple_convert_id_to_number(id string) ?i64 {
	if id == '' {
		return none
	}
	hex := id.replace('-', '')
	mut value := i64(0)
	mut count := 0
	for c in hex {
		if count >= 8 {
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

// datadog_hex_digit — значение hex-цифры либо -1.
fn datadog_hex_digit(c u8) int {
	if c >= 48 && c <= 57 {
		return int(c - 48)
	}
	if c >= 97 && c <= 102 {
		return int(c - 97) + 10
	}
	if c >= 65 && c <= 70 {
		return int(c - 65) + 10
	}
	return -1
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &DatadogSimpleTraceExporter) str() string {
	return 'DatadogSimpleTraceExporter'
}
