// Порт references/moleculer/src/tracing/exporters/event.js
// Отличия:
//  - нет broker'а: вместо `broker.emit/broadcast` экспортер складывает готовые
//    батчи в `sent` (и пишет debug-сообщение в `messages`); отправка события —
//    TODO(port);
//  - нет `setInterval`: таймер имитируется флагом `has_timer`, flush() зовётся
//    вручную;
//  - `spanConverter`-функция не вызывается (нельзя вызвать Dyn как функцию) —
//    используется стандартное преобразование спана, о чём пишется сообщение;
//  - очередь хранит id спанов, а сами спаны — в `spans`, чтобы payload видел
//    актуальное состояние спана на момент flush (в JS очередь держит ссылки).
module volfram

// EventTraceBatch — один отправленный батч (порт аргументов broker.emit).
pub struct EventTraceBatch {
pub mut:
	event_name string
	data       []Dyn
	groups     Dyn
	broadcast  bool
}

// EventTraceExporter — экспортер трейсов через события брокера (event.js).
@[heap]
pub struct EventTraceExporter {
pub mut:
	BaseTraceExporter
	queue        []string
	spans        map[string]Span
	sent         []EventTraceBatch
	messages     []string
	has_timer    bool
	default_tags Dyn
}

// new_event_trace_exporter — конструктор (event.js: constructor).
pub fn new_event_trace_exporter(opts ?map[string]Dyn) EventTraceExporter {
	mut base := new_base_trace_exporter(opts)
	mut o := base.opts
	defaults_deep(mut o, map[string]Dyn{
		'eventName':      Dyn('$tracing.spans')
		'sendStartSpan':  Dyn(false)
		'sendFinishSpan': Dyn(true)
		'broadcast':      Dyn(false)
		'groups':         null_value()
		'interval':       Dyn(5)
		'spanConverter':  null_value()
		'defaultTags':    null_value()
	})
	base.opts = o
	return EventTraceExporter{
		BaseTraceExporter: base
		queue:             []string{}
		spans:             map[string]Span{}
		sent:              []EventTraceBatch{}
		messages:          []string{}
		has_timer:         false
		default_tags:      null_value()
	}
}

// init — инициализация (event.js: init).
pub fn (mut e EventTraceExporter) init(tracer TraceExporterTracer) {
	e.BaseTraceExporter.init(tracer)
	interval := as_int(e.BaseTraceExporter.opts['interval'] or { Dyn(5) })
	// TODO(port): в JS здесь setInterval(() => this.flush(), interval * 1000)
	// с timer.unref(). В порту таймеров нет: has_timer влияет только на то,
	// будет ли flush() вызван сразу после добавления спана.
	e.has_timer = interval > 0
	e.default_tags = e.BaseTraceExporter.opts['defaultTags'] or { null_value() }
}

// stop — останавливает «таймер» (event.js: stop).
pub fn (mut e EventTraceExporter) stop() ! {
	e.has_timer = false
}

// span_started — при sendStartSpan кладёт спан в очередь (event.js: spanStarted).
pub fn (mut e EventTraceExporter) span_started(span &Span) ! {
	if !as_bool(e.BaseTraceExporter.opts['sendStartSpan'] or { Dyn(false) }) {
		return
	}
	if e.is_own_event(span) {
		return
	}
	e.enqueue(span)
}

// span_finished — при sendFinishSpan кладёт спан в очередь (event.js: spanFinished).
pub fn (mut e EventTraceExporter) span_finished(span &Span) ! {
	if !as_bool(e.BaseTraceExporter.opts['sendFinishSpan'] or { Dyn(true) }) {
		return
	}
	if e.is_own_event(span) {
		return
	}
	e.enqueue(span)
}

// send_span — алиас span_finished.
pub fn (mut e EventTraceExporter) send_span(span &Span) ! {
	e.span_finished(span)!
}

// enqueue — добавление спана в очередь (с немедленным flush без таймера).
fn (mut e EventTraceExporter) enqueue(span &Span) {
	e.queue << span.id
	e.spans[span.id] = *span
	if !e.has_timer {
		e.flush()
	}
}

// is_own_event — защита от рекурсии: спан собственного события экспортера.
fn (e &EventTraceExporter) is_own_event(span &Span) bool {
	event_name := as_string(e.BaseTraceExporter.opts['eventName'] or { Dyn('') })
	if 'eventName' !in span.tags {
		return false
	}
	return as_string(span.tags['eventName'] or { Dyn('') }) == event_name
}

// flush — формирует батч и «отправляет» его (event.js: flush).
pub fn (mut e EventTraceExporter) flush() []Dyn {
	if e.queue.len == 0 {
		return []Dyn{}
	}
	data := e.generate_tracing_data()
	e.queue = []string{}
	e.spans = map[string]Span{}
	event_name := as_string(e.BaseTraceExporter.opts['eventName'] or { Dyn('$tracing.spans') })
	groups := e.BaseTraceExporter.opts['groups'] or { null_value() }
	broadcast := as_bool(e.BaseTraceExporter.opts['broadcast'] or { Dyn(false) })
	if broadcast {
		e.messages << 'Send tracing spans (${data.len} spans) broadcast events.'
	} else {
		e.messages << 'Send tracing spans (${data.len} spans) events.'
	}
	// TODO(port): в JS здесь broker.broadcast(eventName, data, {groups}) либо
	// broker.emit(eventName, data, {groups}). Брокера в порту нет — батч
	// сохраняется в `sent` для проверки/переиспользования.
	e.sent << EventTraceBatch{
		event_name: event_name
		data:       data
		groups:     groups
		broadcast:  broadcast
	}
	return data
}

// generate_tracing_data — payload батча (event.js: generateTracingData).
pub fn (mut e EventTraceExporter) generate_tracing_data() []Dyn {
	converter := e.BaseTraceExporter.opts['spanConverter'] or { null_value() }
	if !is_null(converter) {
		// TODO(port): в JS вызывается spanConverter.call(this, span).
		e.messages << 'TODO(port): spanConverter is not callable in V, default span conversion is used.'
	}
	mut out := []Dyn{}
	for id in e.queue {
		if id !in e.spans {
			continue
		}
		span := e.spans[id] or { continue }
		out << Dyn(e.span_to_event_map(&span))
	}
	return out
}

// generate_tracing_data_from_queue — payload батча, когда очередь пришла
// готовыми объектами (в порте `queue` хранит id спанов, поэтому для вызовов
// по снимку данные берутся из него самого).
//
// В эталоне элемент очереди — любой объект: `spanToEvent` делает
// `span = Object.assign({}, span)` и, если у копии есть `error`, заменяет его
// на `errorToObject(error)` (`references/moleculer/src/tracing/exporters/event.js:166-180`).
pub fn (e &EventTraceExporter) generate_tracing_data_from_queue(queue []Dyn) []Dyn {
	mut out := []Dyn{}
	for item in queue {
		if item is map[string]Dyn {
			mut cp := map[string]Dyn{}
			for k, v in item {
				cp[k] = v
			}
			if er := cp['error'] {
				if !trace_is_falsy(er) {
					if eo := e.error_to_object(er) {
						cp['error'] = Dyn(eo)
					}
				}
			}
			out << Dyn(cp)
		} else {
			out << item
		}
	}
	return out
}

// span_to_event_map — Object.assign({}, span) + errorToObject(error).
pub fn (mut e EventTraceExporter) span_to_event_map(span &Span) map[string]Dyn {
	mut m := map[string]Dyn{}
	m['name'] = Dyn(span.name)
	m['type'] = Dyn(span.typ)
	m['id'] = Dyn(span.id)
	m['traceID'] = Dyn(span.trace_id)
	if span.parent_id != '' {
		m['parentID'] = Dyn(span.parent_id)
	} else {
		m['parentID'] = null_value()
	}
	if span.service.full_name != '' {
		m['service'] = Dyn(map[string]Dyn{
			'name':     Dyn(span.service.name)
			'version':  Dyn(span.service.version)
			'fullName': Dyn(span.service.full_name)
		})
	}
	m['priority'] = Dyn(span.priority)
	m['sampled'] = Dyn(span.sampled)
	m['startTime'] = if span.start_time != 0 { Dyn(span.start_time) } else { null_value() }
	m['startTicks'] = if span.start_ticks != 0 { Dyn(span.start_ticks) } else { null_value() }
	m['finishTime'] = if span.finish_time != 0 { Dyn(span.finish_time) } else { null_value() }
	m['duration'] = if span.finish_time != 0 { Dyn(span.duration) } else { null_value() }
	m['error'] = e.event_error_value(span)
	mut logs := []Dyn{}
	for l in span.logs {
		logs << Dyn(l.to_json())
	}
	m['logs'] = Dyn(logs)
	m['tags'] = Dyn(span.tags)
	return m
}

// event_error_value — error в payload: null | true | объект ошибки.
fn (e &EventTraceExporter) event_error_value(span &Span) Dyn {
	if !span.has_error {
		return null_value()
	}
	if span.error_is_flag {
		return Dyn(true)
	}
	err := moleculer_error(span.error_message, 500, 'ERROR', map[string]Dyn{})
	if err_obj := e.BaseTraceExporter.error_to_object(Dyn(err)) {
		return Dyn(err_obj)
	}
	return Dyn(true)
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &EventTraceBatch) str() string {
	return 'EventTraceBatch'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &EventTraceExporter) str() string {
	return 'EventTraceExporter'
}
