module vanadium

// Порт `src/metrics/reporters/event.js` из MoleculerJS.
//
// Репортёр отправляет снимок метрик событием брокера:
// `broker.emit(eventName, list, { groups })` либо `broker.broadcast(...)`.
//
// Отличия от JS:
// - `broker` ещё не портирован (vanadium/broker.v — заглушка), поэтому отправка
//   идёт через `interface MetricEventEmitter` (emit/broadcast с одним методом):
//   fn-поля в структурах V 0.5.2 дают битый C. TODO(port): подключить
//   `ServiceBroker.emit/broadcast`, когда он появится;
// - `registry.list({includes, excludes})` заменён входным срезом
//   `[]MetricReportItem`; фильтры `includes`/`excludes` применяются в
//   `send_event`;
// - `{ groups: this.opts.groups }` разворачивается в параметр `groups []string`;
// - каждый отправленный снимок дополнительно складывается в `sent_events`
//   (журнал для тестов и логов), `this.logger.debug` → `logs`;
// - `setInterval` не заводится (TODO(port)), `send_event` вызывается вручную;
// - `this.opts.onlyChanges` по умолчанию `false` (как в JS), т.е. снимок
//   содержит все метрики, а не только изменившиеся.

// MetricEventEmitter — контракт брокера, нужный репортёру.
//
// JS: `this.broker.emit(eventName, payload, opts)` /
// `this.broker.broadcast(eventName, payload, opts)`.
pub interface MetricEventEmitter {
mut:
	emit(event_name string, payload []MetricReportItem, groups []string) !
	broadcast(event_name string, payload []MetricReportItem, groups []string) !
}

// NoopMetricEventEmitter — заглушка по умолчанию: событие только журналируется.
pub struct NoopMetricEventEmitter {}

fn (mut e NoopMetricEventEmitter) emit(event_name string, payload []MetricReportItem, groups []string) ! {}

fn (mut e NoopMetricEventEmitter) broadcast(event_name string, payload []MetricReportItem, groups []string) ! {}

// EventSnapshot — отправленный снимок метрик (для журнала/тестов).
pub struct EventSnapshot {
pub mut:
	event_name string
	broadcast  bool
	groups     []string
	payload    []MetricReportItem
}

// EventReporterOptions — опции репортёра (JS: EventReporterOptions).
pub struct EventReporterOptions {
	MetricReporterOpts
pub mut:
	// event_name — имя события (JS: `eventName: '$metrics.snapshot'`).
	event_name string = '$metrics.snapshot'
	// broadcast — слать broadcast вместо emit (JS: `broadcast: false`).
	broadcast bool
	// groups — группы для события (JS: `groups: null`).
	groups []string
	// only_changes — слать только изменившиеся метрики (JS: `onlyChanges: false`).
	only_changes bool
	// interval — период отправки в секундах (JS: `interval: 5`).
	interval int = 5
	// emitter — брокер (TODO(port): брать из registry, как `this.broker` в JS).
	emitter MetricEventEmitter = NoopMetricEventEmitter{}
	// verbose — печатать служебные сообщения в stdout.
	verbose bool
}

// EventReporter — репортёр событий (JS: class EventReporter).
pub struct EventReporter {
	MetricBaseReporter
pub mut:
	opts EventReporterOptions
	// last_changes — имена изменившихся метрик (JS: `new Set()`).
	last_changes map[string]bool
	// emitter — брокер; по умолчанию Noop (честная деградация).
	emitter MetricEventEmitter = NoopMetricEventEmitter{}
	// sent_events — журнал отправленных снимков.
	sent_events []EventSnapshot
	// logs — буфер debug-сообщений (замена `this.logger.debug`).
	logs []string
	// errors — буфер ошибок отправки.
	errors []string
	// started — был ли `init()` с включённым интервалом.
	started bool
}

// new_event_reporter — конструктор (JS: `new EventReporter(opts)`).
pub fn new_event_reporter(opts ?EventReporterOptions) EventReporter {
	o := opts or { EventReporterOptions{} }
	return EventReporter{
		MetricBaseReporter: new_metric_base_reporter(o.MetricReporterOpts)
		opts:               o
		emitter:            o.emitter
		last_changes:       map[string]bool{}
		sent_events:        []EventSnapshot{}
		logs:               []string{}
		errors:             []string{}
	}
}

// init — инициализация (JS: init(registry)): только флаг таймера.
pub fn (mut r EventReporter) init(registry Dyn) {
	r.MetricBaseReporter.init(registry)
	if r.opts.interval > 0 {
		// TODO(port): setInterval(() => this.sendEvent(), interval * 1000).unref().
		r.started = true
	}
}

// stop — остановить репортёр.
pub fn (mut r EventReporter) stop() {
	r.started = false
	r.MetricBaseReporter.stop()
}

// metric_changed — метрика изменилась (JS: metricChanged(metric)).
//
// В отличие от console/csv, здесь ключ — только имя метрики, без меток.
pub fn (mut r EventReporter) metric_changed(metric &MetricBase, value Dyn, labels map[string]Dyn, timestamp i64) {
	if !r.match_metric_name(metric.name) {
		return
	}
	r.last_changes[metric.name] = true
}

// has_changes — есть ли изменившиеся метрики с прошлой отправки.
pub fn (r &EventReporter) has_changes() bool {
	return r.last_changes.len > 0
}

// changed_names — отсортированные имена изменившихся метрик.
pub fn (r &EventReporter) changed_names() []string {
	return metric_report_sorted_keys(r.last_changes)
}

// event_opts_groups — копия групп (JS: `{ groups: this.opts.groups }`).
fn (r &EventReporter) event_opts_groups() []string {
	return r.opts.groups.clone()
}

// send_event — отправить снимок метрик (JS: sendEvent()).
//
// Возвращает `true`, если событие ушло; пустой список ничего не шлёт и не
// очищает `last_changes` (как в JS).
pub fn (mut r EventReporter) send_event(items []MetricReportItem) bool {
	mut list := []MetricReportItem{}
	for item in items {
		if !r.match_metric_name(item.name) {
			continue
		}
		if r.opts.only_changes && !(item.name in r.last_changes) {
			continue
		}
		list << item
	}
	if list.len == 0 {
		return false
	}

	groups := r.event_opts_groups()
	snapshot := EventSnapshot{
		event_name: r.opts.event_name
		broadcast:  r.opts.broadcast
		groups:     groups
		payload:    list
	}
	if r.opts.broadcast {
		r.logs << 'Send metrics.snapshot (${list.len} metrics) broadcast events.'
	} else {
		r.logs << 'Send metrics.snapshot (${list.len} metrics) events.'
	}
	if r.opts.broadcast {
		r.emitter.broadcast(r.opts.event_name, list, groups) or { r.errors << err.msg() }
	} else {
		r.emitter.emit(r.opts.event_name, list, groups) or { r.errors << err.msg() }
	}
	r.sent_events << snapshot
	r.last_changes.clear()
	return true
}

// last_snapshot — последний отправленный снимок.
pub fn (r &EventReporter) last_snapshot() ?EventSnapshot {
	if r.sent_events.len == 0 {
		return none
	}
	return r.sent_events[r.sent_events.len - 1]
}

// drain_logs — забрать накопленные служебные сообщения.
pub fn (mut r EventReporter) drain_logs() []string {
	logs := r.logs.clone()
	r.logs.clear()
	return logs
}

// drain_errors — забрать накопленные ошибки отправки.
pub fn (mut r EventReporter) drain_errors() []string {
	errors := r.errors.clone()
	r.errors.clear()
	return errors
}
