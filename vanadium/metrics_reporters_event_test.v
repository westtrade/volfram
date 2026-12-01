module vanadium

// Тесты для vanadium/metrics_reporters_event.v (порт src/metrics/reporters/event.js).

// EventTestEmitter — подмена брокера: запоминает вызовы emit/broadcast.
struct EventTestEmitter {
mut:
	emitted    []string
	broadcasted []string
	groups     []string
	payload    []string
}

fn (mut e EventTestEmitter) emit(event_name string, payload []MetricReportItem, groups []string) ! {
	e.emitted << event_name
	e.groups = groups
	for item in payload {
		e.payload << item.name
	}
}

fn (mut e EventTestEmitter) broadcast(event_name string, payload []MetricReportItem, groups []string) ! {
	e.broadcasted << event_name
	e.groups = groups
	for item in payload {
		e.payload << item.name
	}
}

fn event_item(name string) MetricReportItem {
	return MetricReportItem{
		name: name
		typ:  metric_type_counter
	}
}

fn test_event_defaults() {
	r := new_event_reporter(none)
	assert r.opts.event_name == '$metrics.snapshot'
	assert !r.opts.broadcast
	assert !r.opts.only_changes
	assert r.opts.interval == 5
	assert r.opts.groups.len == 0
	assert !r.started
	assert !r.has_changes()
	assert r.sent_events.len == 0
}

fn test_event_metric_changed() {
	mut r := new_event_reporter(none)
	mut c := new_metric_counter(MetricBaseOptions{
		name: 'req.total'
		typ:  metric_type_counter
	})
	mut c2 := new_metric_counter(MetricBaseOptions{
		name: 'other.metric'
		typ:  metric_type_counter
	})
	r.metric_changed(&c.MetricBase, Dyn(i64(1)), map[string]Dyn{}, 0)
	r.metric_changed(&c2.MetricBase, Dyn(i64(1)), map[string]Dyn{}, 0)
	assert r.has_changes()
	// Ключ — только имя метрики, без меток.
	assert r.changed_names() == ['other.metric', 'req.total']

	// includes/excludes учитываются в metricChanged.
	mut r2 := new_event_reporter(EventReporterOptions{
		MetricReporterOpts: MetricReporterOpts{
			includes: ['req.*']
		}
	})
	r2.metric_changed(&c.MetricBase, Dyn(i64(1)), map[string]Dyn{}, 0)
	r2.metric_changed(&c2.MetricBase, Dyn(i64(1)), map[string]Dyn{}, 0)
	assert r2.changed_names() == ['req.total']
}

fn test_event_send_emit() {
	mut r := new_event_reporter(none)
	mut items := []MetricReportItem{}
	items << event_item('req.total')
	items << event_item('req.error')
	// Только изменения выключены по умолчанию: уходит всё.
	assert r.send_event(items)
	assert r.sent_events.len == 1
	snap := r.last_snapshot() or { panic('no snapshot') }
	assert snap.event_name == '$metrics.snapshot'
	assert !snap.broadcast
	assert snap.payload.len == 2
	assert r.drain_logs() == ['Send metrics.snapshot (2 metrics) events.']
	// Пустой список ничего не шлёт.
	assert !r.send_event([]MetricReportItem{})
	assert r.sent_events.len == 1
}

fn test_event_send_only_changes() {
	mut r := new_event_reporter(EventReporterOptions{
		only_changes: true
	})
	mut c := new_metric_counter(MetricBaseOptions{
		name: 'req.total'
		typ:  metric_type_counter
	})
	mut items := []MetricReportItem{}
	items << event_item('req.total')
	items << event_item('req.error')
	// Ничего не менялось — снимок пуст.
	assert !r.send_event(items)
	assert r.sent_events.len == 0

	r.metric_changed(&c.MetricBase, Dyn(i64(1)), map[string]Dyn{}, 0)
	assert r.send_event(items)
	snap := r.last_snapshot() or { panic('no snapshot') }
	assert snap.payload.len == 1
	assert snap.payload[0].name == 'req.total'
	// После отправки набор изменений очищен.
	assert !r.has_changes()
}

fn test_event_broadcast_and_groups() {
	mut sink := EventTestEmitter{}
	mut r := new_event_reporter(EventReporterOptions{
		broadcast:  true
		groups:     ['node-1', 'node-2']
		event_name: '$custom.snapshot'
		emitter:    MetricEventEmitter(&sink)
	})
	mut items := []MetricReportItem{}
	items << event_item('req.total')
	assert r.send_event(items)
	assert sink.broadcasted == ['$custom.snapshot']
	assert sink.emitted.len == 0
	assert sink.groups == ['node-1', 'node-2']
	assert sink.payload == ['req.total']
	assert r.drain_logs() == ['Send metrics.snapshot (1 metrics) broadcast events.']
	snap := r.last_snapshot() or { panic('no snapshot') }
	assert snap.event_name == '$custom.snapshot'
	assert snap.broadcast
	assert snap.groups == ['node-1', 'node-2']
}

fn test_event_emit_via_emitter() {
	mut sink := EventTestEmitter{}
	mut r := new_event_reporter(EventReporterOptions{
		emitter: MetricEventEmitter(&sink)
	})
	mut items := []MetricReportItem{}
	items << event_item('a')
	items << event_item('b')
	assert r.send_event(items)
	assert sink.emitted == ['$metrics.snapshot']
	assert sink.payload == ['a', 'b']
	assert r.drain_errors().len == 0
}

fn test_event_includes_filter() {
	mut r := new_event_reporter(EventReporterOptions{
		MetricReporterOpts: MetricReporterOpts{
			includes: ['req.*']
			excludes: ['req.secret']
		}
	})
	mut items := []MetricReportItem{}
	items << event_item('req.total')
	items << event_item('req.secret')
	items << event_item('db.query')
	assert r.send_event(items)
	snap := r.last_snapshot() or { panic('no snapshot') }
	assert snap.payload.len == 1
	assert snap.payload[0].name == 'req.total'
}
