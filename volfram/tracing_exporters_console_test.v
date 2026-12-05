// Тесты для volfram/tracing_exporters_console.v
// Порт references/moleculer/src/tracing/exporters/console.js
module volfram

struct ConsoleFakeTracer {}

fn (t ConsoleFakeTracer) broker_ref() Dyn {
	return null_value()
}

fn (t ConsoleFakeTracer) logger_ref() Dyn {
	return null_value()
}

fn (t ConsoleFakeTracer) error_fields() []string {
	return ['name', 'message', 'stack']
}

fn new_console_test_exporter(opts ?map[string]Dyn) ConsoleTraceExporter {
	mut e := new_console_trace_exporter(opts)
	e.init(ConsoleFakeTracer{})
	return e
}

fn make_console_span(name string, parent_id string, trace_id string, start i64, finish i64) Span {
	mut s := new_span(name, SpanOptions{
		id:        'id-${name}'
		parent_id: parent_id
		trace_id:  trace_id
	})
	s.start(start)
	if finish > 0 {
		s.finish(finish)
	}
	return s
}

// case: unit/tracing/exporters/console.spec.js#01-should-create-with-default-options
fn test_console_default_options() {
	e := new_console_trace_exporter(none)
	assert e.colors
	assert e.width() == trace_console_default_width
	assert e.gauge_width() == trace_console_default_gauge_width
	assert e.output.len == 0
	assert e.spans.len == 0
}

// case: unit/tracing/exporters/console.spec.js#02-should-create-with-custom-options
fn test_console_custom_options() {
	e := new_console_trace_exporter({
		'colors':     Dyn(false)
		'width':      Dyn(80)
		'gaugeWidth': Dyn(20)
	})
	assert !e.colors
	assert e.width() == 80
	assert e.gauge_width() == 20
}

fn test_console_span_lifecycle_prints_trace() {
	mut e := new_console_test_exporter(none)
	root := make_console_span('root-action', '', '', 1000, 1100)
	e.span_started(&root)or{panic(err)}
	assert e.spans.len == 1
	e.span_finished(&root)or{panic(err)}
	assert e.spans.len == 0
	out := e.output.join('\n')
	assert out.contains('ID: ')
	assert out.contains('Depth: ')
	assert out.contains('Total: ')
	assert out.contains('root-action')
	assert out.contains('┌')
	assert out.contains('└')
}

fn test_console_nested_spans_tree() {
	mut e := new_console_test_exporter({
		'colors': Dyn(false)
	})
	root := make_console_span('root', '', 'trace-1', 1000, 1200)
	child := make_console_span('child', 'id-root', 'trace-1', 1010, 1050)
	grand := make_console_span('grand', 'id-child', 'trace-1', 1020, 1030)
	e.span_started(&root)or{panic(err)}
	e.span_started(&child)or{panic(err)}
	e.span_started(&grand)or{panic(err)}
	assert (e.spans['id-root'] or { TraceSpanItem{} }).children.len == 1
	assert (e.spans['id-child'] or { TraceSpanItem{} }).children.len == 1
	// завершение дочерних не печатает трейс
	e.span_finished(&grand)or{panic(err)}
	assert e.output.len == 0
	e.span_finished(&child)or{panic(err)}
	assert e.output.len == 0
	e.span_finished(&root)or{panic(err)}
	assert e.spans.len == 0
	out := e.output.join('\n')
	assert out.contains('root')
	assert out.contains('child')
	assert out.contains('grand')
	assert out.contains('Total: ')
	assert out.contains('Depth: ')
	assert out.contains('├─') || out.contains('└─')
	// в дереве три спана
	assert e.output.len > 3
}

fn test_console_aligned_texts_and_gauge() {
	mut e := new_console_trace_exporter({
		'colors':     Dyn(false)
		'gaugeWidth': Dyn(10)
	})
	assert e.get_aligned_texts('abc', 5) == 'abc  '
	assert e.get_aligned_texts('abcdefgh', 5) == 'ab...'
	assert e.get_aligned_texts('abc', 2) == '..'
	g := e.draw_gauge(0.0, 100.0)
	assert g == '[■■■■■■■■■■]'
	g2 := e.draw_gauge(0.0, 50.0)
	assert g2 == '[■■■■■.....]'
}

fn test_console_error_span_has_cross() {
	mut e := new_console_test_exporter({
		'colors': Dyn(false)
	})
	root := make_console_span('failing', '', '', 1000, 1010)
	mut s := root
	s.set_error('boom')
	e.span_started(&s)or{panic(err)}
	e.span_finished(&s)or{panic(err)}
	out := e.output.join('\n')
	assert out.contains('failing ×')
}

fn test_console_remove_span_with_children() {
	mut e := new_console_test_exporter(none)
	root := make_console_span('root', '', '', 1000, 1200)
	child := make_console_span('child', 'id-root', '', 1010, 1100)
	e.span_started(&root)or{panic(err)}
	e.span_started(&child)or{panic(err)}
	assert e.spans.len == 2
	e.remove_span_with_children('id-root')
	assert e.spans.len == 0
	// повторное удаление — no-op
	e.remove_span_with_children('id-root')
	assert e.spans.len == 0
}

fn test_console_stop_clears_spans() {
	mut e := new_console_test_exporter(none)
	root := make_console_span('root', '', '', 1000, 1100)
	e.span_started(&root)or{panic(err)}
	assert e.spans.len == 1
	e.stop()or{panic(err)}
	assert e.spans.len == 0
}

fn test_console_colors_and_captions() {
	mut e := new_console_test_exporter(none)
	mut s := make_console_span('cached', '', '', 1000, 1010)
	s.set_tag('fromCache', Dyn(true))
	assert e.get_caption(&s) == 'cached *'
	assert e.get_color(&s) == trace_console_yellow
	mut s2 := make_console_span('remote', '', '', 1000, 1010)
	s2.set_tag('remoteCall', Dyn(true))
	assert e.get_caption(&s2) == 'remote »'
	assert e.get_color(&s2) == trace_console_cyan
	mut active := make_console_span('active', '', '', 1000, 0)
	assert e.get_color(&active) == trace_console_grey
}
