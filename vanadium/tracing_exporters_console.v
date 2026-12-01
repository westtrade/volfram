// Порт references/moleculer/src/tracing/exporters/console.js
// Отличия:
//  - нет пакета kleur: цвета — обычные ANSI-escape-коды, включаются опцией `colors`;
//  - вывод идёт не в console.log, а в буфер `output` (и, опционально, в `log_sink`);
//  - ширина строки считается в рунах (Unicode-символах), а не в UTF-16 code units;
//  - вместо `span.duration == null` используется `span.finish_time == 0`.
module vanadium

import math

// Значения по умолчанию для опций ConsoleTraceExporter (console.js: constructor defaults).
pub const trace_console_default_width = 100
pub const trace_console_default_gauge_width = 40

// ANSI-коды, которыми kleur красил вывод консольного экспортера.
const trace_console_reset = '\x1b[0m'
const trace_console_bold = '\x1b[1m'
const trace_console_red = '\x1b[31m'
const trace_console_grey = '\x1b[90m'
const trace_console_yellow = '\x1b[33m'
const trace_console_cyan = '\x1b[36m'

// TraceLogSink — минимальный интерфейс логгера, нужный экспортеру.
pub interface TraceLogSink {
	info(msg string)
}

// TraceSpanItem — элемент дерева спанов, который рисует консольный экспортер.
pub struct TraceSpanItem {
pub mut:
	span     Span
	children []string
	level    int
	parents  []string
	first    bool
	last     bool
}

// ConsoleTraceExporter — печатает дерево трейса в текстовом виде (console.js).
@[heap]
pub struct ConsoleTraceExporter {
pub mut:
	BaseTraceExporter
	spans   map[string]TraceSpanItem
	output  []string
	colors  bool
	log_sink ?TraceLogSink
}

// new_console_trace_exporter — конструктор (console.js: constructor).
pub fn new_console_trace_exporter(opts ?map[string]Dyn) ConsoleTraceExporter {
	mut base := new_base_trace_exporter(opts)
	mut base_opts := base.opts
	defaults_deep(mut base_opts, map[string]Dyn{
		'logger':     null_value()
		'colors':     Dyn(true)
		'width':      Dyn(trace_console_default_width)
		'gaugeWidth': Dyn(trace_console_default_gauge_width)
	})
	base.opts = base_opts
	mut e := ConsoleTraceExporter{
		BaseTraceExporter: base
		spans:             map[string]TraceSpanItem{}
		output:            []string{}
		colors:            as_bool(base_opts['colors'] or { Dyn(true) })
	}
	if 'log_sink' in base_opts {
		e.log_sink = base_opts['log_sink'] or { null_value() } as TraceLogSink
	}
	return e
}

// init — инициализация базового экспортера (console.js: init).
pub fn (mut e ConsoleTraceExporter) init(tracer TraceExporterTracer) {
	e.BaseTraceExporter.init(tracer)
}

// stop — очищает накопленные спаны (console.js: stop).
pub fn (mut e ConsoleTraceExporter) stop() ! {
	e.spans = map[string]TraceSpanItem{}
}

// span_started — регистрирует спан и добавляет его в children родителя.
pub fn (mut e ConsoleTraceExporter) span_started(span &Span) ! {
	item := TraceSpanItem{
		span:     *span
		children: []string{}
	}
	if span.parent_id != '' && span.parent_id in e.spans {
		mut parent := e.spans[span.parent_id] or { TraceSpanItem{} }
		parent.children << span.id
		e.spans[span.parent_id] = parent
	}
	e.spans[span.id] = item
}

// span_finished — обновляет спан и, если он корневой, печатает трейс.
pub fn (mut e ConsoleTraceExporter) span_finished(span &Span) ! {
	if span.id in e.spans {
		mut item := e.spans[span.id] or { TraceSpanItem{} }
		item.span = *span
		e.spans[span.id] = item
	}
	if span.parent_id == '' || span.parent_id !in e.spans {
		e.print_request(span.id)
		e.remove_span_with_children(span.id)
	}
}

// send_span — в console.js не переопределён, но вызывается базой.
pub fn (mut e ConsoleTraceExporter) send_span(span &Span) ! {
	e.span_finished(span)!
}

// remove_span_with_children — рекурсивно удаляет спан и всех потомков.
pub fn (mut e ConsoleTraceExporter) remove_span_with_children(span_id string) {
	if span_id !in e.spans {
		return
	}
	item := e.spans[span_id] or { return }
	for child in item.children {
		e.remove_span_with_children(child)
	}
	e.spans.delete(span_id)
}

// log — пишет строку в буфер вывода (и в логгер, если он задан).
pub fn (mut e ConsoleTraceExporter) log(line string) {
	e.output << line
	if sink := e.log_sink {
		sink.info(line)
	}
}

// paint — красит текст ANSI-кодом, если цвета включены.
fn (e &ConsoleTraceExporter) paint(code string, text string) string {
	if !e.colors || code == '' {
		return text
	}
	return '${code}${text}${trace_console_reset}'
}

// draw_table_top — верхняя рамка таблицы.
fn (e &ConsoleTraceExporter) draw_table_top() {
	e.draw_line('┌${repeat('─', e.width() - 2)}┐')
}

// draw_table_bottom — нижняя рамка таблицы.
fn (e &ConsoleTraceExporter) draw_table_bottom() {
	e.draw_line('└${repeat('─', e.width() - 2)}┘')
}

// draw_horizonal_line — горизонтальный разделитель.
fn (e &ConsoleTraceExporter) draw_horizonal_line() {
	e.draw_line('├${repeat('─', e.width() - 2)}┤')
}

// draw_line — строка таблицы (обрамление серым, как kleur.grey).
fn (e &ConsoleTraceExporter) draw_line(text string) {
	e.log(e.paint(trace_console_grey, '│ ') + text + e.paint(trace_console_grey, ' │'))
}

// width — ширина таблицы из опций.
fn (e &ConsoleTraceExporter) width() int {
	return as_int(e.BaseTraceExporter.opts['width'] or { Dyn(trace_console_default_width) })
}

// gauge_width — ширина gauge-полосы из опций.
fn (e &ConsoleTraceExporter) gauge_width() int {
	return as_int(e.BaseTraceExporter.opts['gaugeWidth'] or { Dyn(trace_console_default_gauge_width) })
}

// get_aligned_texts — выравнивает/обрезает строку по ширине (console.js: getAlignedTexts).
pub fn (mut e ConsoleTraceExporter) get_aligned_texts(text string, space int) string {
	length := trace_console_rune_len(text)
	if length <= space {
		return text + repeat(' ', space - length)
	}
	max_space := if space - 3 > 0 { space - 3 } else { 0 }
	return trace_console_truncate(text, max_space) + repeat('.', if 3 < space { 3 } else { space })
}

// draw_gauge — полоса прогресса (console.js: drawGauge).
pub fn (mut e ConsoleTraceExporter) draw_gauge(gstart f64, gstop f64) string {
	gw := e.gauge_width()
	p1 := int(math.floor(f64(gw) * gstart / 100.0))
	mut p2 := int(math.floor(f64(gw) * gstop / 100.0)) - p1
	if p2 < 1 {
		p2 = 1
	}
	p3 := gw - (p1 + p2)
	if p3 > 0 {
		return e.paint(trace_console_grey, '[') + repeat('.', p1) + repeat('■', p2) + repeat('.', p3) +
			e.paint(trace_console_grey, ']')
	}
	return e.paint(trace_console_grey, '[') + repeat('.', p1) + repeat('■', p2) + e.paint(trace_console_grey,
		']')
}

// get_caption — подпись спана (console.js: getCaption).
pub fn (mut e ConsoleTraceExporter) get_caption(span &Span) string {
	mut s := span.name
	if 'fromCache' in span.tags && is_truthy(span.tags['fromCache'] or { Dyn(false) }) {
		s += ' *'
	}
	if 'remoteCall' in span.tags && is_truthy(span.tags['remoteCall'] or { Dyn(false) }) {
		s += ' »'
	}
	if span.has_error {
		s += ' ×'
	}
	return s
}

// get_color — ANSI-код для спана (console.js: getColor).
fn (e &ConsoleTraceExporter) get_color(span &Span) string {
	mut code := trace_console_bold
	if 'fromCache' in span.tags && is_truthy(span.tags['fromCache'] or { Dyn(false) }) {
		code = trace_console_yellow
	}
	if 'remoteCall' in span.tags && is_truthy(span.tags['remoteCall'] or { Dyn(false) }) {
		code = trace_console_cyan
	}
	if span.finish_time == 0 {
		code = trace_console_grey
	}
	if span.has_error {
		code = trace_console_red
	}
	return code
}

// get_span_indent — префикс-дерево для спана (console.js: getSpanIndent).
pub fn (mut e ConsoleTraceExporter) get_span_indent(item TraceSpanItem) string {
	if item.level <= 1 {
		return ''
	}
	mut s := ''
	for idx, pid in item.parents {
		if idx > 0 {
			mut parent_last := false
			if pid in e.spans {
				parent := e.spans[pid] or { TraceSpanItem{} }
				parent_last = parent.last
			}
			s += if parent_last { '  ' } else { '│ ' }
		}
	}
	s += if item.last { '└─' } else { '├─' }
	s += if item.children.len > 0 { '┬─' } else { '──' }
	return s + ' '
}

// check_trace_item — рекурсивно считает глубину/количество (console.js: getTraceInfo.check).
fn (mut e ConsoleTraceExporter) check_trace_item(id string, level int, parents []string) (int, int) {
	if id !in e.spans {
		return level - 1, 0
	}
	mut item := e.spans[id] or { return level - 1, 0 }
	item.level = level
	item.parents = parents
	child_ids := item.children.clone()
	e.spans[id] = item
	mut depth := level
	mut total := 1
	for idx, child_id in child_ids {
		if child_id !in e.spans {
			continue
		}
		mut child := e.spans[child_id] or { continue }
		child.first = idx == 0
		child.last = idx == child_ids.len - 1
		e.spans[child_id] = child
		mut next_parents := parents.clone()
		next_parents << id
		cd, ct := e.check_trace_item(child_id, level + 1, next_parents)
		total += ct
		if cd > depth {
			depth = cd
		}
	}
	return depth, total
}

// get_trace_info — возвращает (depth, total) для трейса (console.js: getTraceInfo).
pub fn (mut e ConsoleTraceExporter) get_trace_info(id string) (int, int) {
	if id !in e.spans {
		return 0, 0
	}
	return e.check_trace_item(id, 1, []string{})
}

// print_span_time — печатает строку спана с gauge (console.js: printSpanTime).
pub fn (mut e ConsoleTraceExporter) print_span_time(item TraceSpanItem, main_item TraceSpanItem, level int) {
	span := item.span
	main_span := main_item.span
	margin := 4
	w := e.width() - margin
	gw := e.gauge_width()
	time_str := if span.finish_time == 0 { '?' } else { humanize(span.duration) }
	indent := e.get_span_indent(item)
	caption := e.get_caption(span)
	space := w - gw - 3 - trace_console_rune_len(time_str) - 1 - trace_console_rune_len(indent)
	info := e.paint(trace_console_grey, indent) + e.get_aligned_texts(caption, space) + ' ' + time_str
	start_time := if span.start_time != 0 { span.start_time } else { main_span.start_time }
	finish_time := if span.finish_time != 0 { span.finish_time } else { main_span.finish_time }
	total := main_span.finish_time - main_span.start_time
	mut gstart := 0.0
	mut gstop := 0.0
	if total != 0 {
		gstart = f64(start_time - main_span.start_time) / f64(total) * 100.0
		gstop = f64(finish_time - main_span.start_time) / f64(total) * 100.0
	}
	if math.is_nan(gstart) && math.is_nan(gstop) {
		gstart = 0.0
		gstop = 100.0
	}
	if gstop > 100.0 {
		gstop = 100.0
	}
	code := e.get_color(span)
	e.draw_line(e.paint(code, info + ' ' + e.draw_gauge(gstart, gstop)))
	for child_id in item.children {
		if child_id !in e.spans {
			continue
		}
		child := e.spans[child_id] or { continue }
		e.print_span_time(child, main_item, level + 1)
	}
}

// print_request — печатает всё дерево трейса (console.js: printRequest).
pub fn (mut e ConsoleTraceExporter) print_request(id string) {
	if id !in e.spans {
		return
	}
	main_item := e.spans[id] or { return }
	w := e.width() - 4
	e.draw_table_top()
	depth, total := e.get_trace_info(id)
	main_updated := e.spans[id] or { return }
	space := w - 4 - 7 - '${depth}'.len - 7 - '${total}'.len - 2
	truncated_id := e.get_aligned_texts(id, space)
	line := e.paint(trace_console_grey, 'ID: ') + e.paint(trace_console_bold, truncated_id) + ' ' +
		e.paint(trace_console_grey, 'Depth: ') + e.paint(trace_console_bold, '${depth}') + ' ' +
		e.paint(trace_console_grey, 'Total: ') + e.paint(trace_console_bold, '${total}')
	e.draw_line(line)
	e.draw_horizonal_line()
	e.print_span_time(main_updated, main_item, 1)
	e.draw_table_bottom()
}

// trace_console_rune_len — длина строки в рунах.
fn trace_console_rune_len(s string) int {
	return s.runes().len
}

// trace_console_truncate — обрезает строку до max_chars рун.
fn trace_console_truncate(s string, max_chars int) string {
	if max_chars <= 0 {
		return ''
	}
	mut count := 0
	mut end := s.len
	for i, _ in s {
		if count == max_chars {
			end = i
			break
		}
		count++
	}
	return s[..end]
}
