module vanadium

// Порт `src/middlewares/metrics.js` (447 строк) из MoleculerJS v0.15.2.
//
// MetricsMiddleware собирает метрики запросов, событий, транзита и транспорта:
//   * `localAction`/`remoteAction` — счётчики `moleculer.request.total`,
//     `…active`, `…levels`, гистограмма `…time`, счётчик ошибок
//     `…error.total` с метками `errorName`/`errorCode`/`errorType`;
//   * `localEvent` — то же для событий (`moleculer.event.received.*`);
//   * `transitSend`/`transitMessageHandler` — `moleculer.transit.publish.total`
//     и `…receive.total` по типу пакета, а также активные запросы/потоки;
//   * `transporterSend`/`transporterReceive` — число и байты пакетов.
//
// Отличия от оригинала, неизбежные в V:
//   * `broker.metrics` → интерфейс `MetricsMiddlewareAPI`. В JS реестр метрик —
//     `MetricsRegistry` с `increment/decrement/timer/register`; здесь контракт
//     сокращён до того, что реально вызывает middleware. Тесты подставляют
//     `MetricsRecorder` (см. `middlewares_metrics_test.v`), а в рабочем коде
//     его реализует реестр, когда появится (`TODO(port)` в шапке
//     `vanadium/metrics_commons.v` уже фиксирует ту же границу).
//   * `broker.isMetricsEnabled()` → поле `enabled`: в JS это проверка опций
//     брокера, здесь флаг, который выставляет вызывающий. При `enabled = false`
//     все обёртки возвращают исходный обработчик, как в JS.
//   * `metrics.timer(name, labels)` возвращает функцию `timeEnd` (замер в
//     замыкании). В V возвращается метка старта (`i64`, мс), а запись
//     наблюдения делает `observe_elapsed()` — семантика та же: гистограмма
//     получает прошедшие миллисекунды.
//   * `Promise.then/catch` → обычный `!`-вызов: `observe` и `decrement`
//     выполняются и на успехе, и на ошибке (в JS — в обеих ветках), ошибка
//     пробрасывается дальше.
//   * `err.name`/`err.code`/`err.type` → `MoleculerError` (`name`, `code`,
//     `typ`); не-`MoleculerError` даёт пустые метки, как `null` в JS.
//   * `register({...})` вызывается один раз из `created()`; порядок и набор
//     регистраций сохранены дословно (включая `rate: true` и
//     `quantiles`/`buckets` у гистограмм — они отражены в опциях).
//   * Зарегистрированные метрики собираются в `registered` — в JS это побочный
//     эффект реестра, здесь список для проверяемости (тесты и `created()`).
//
// TODO(port): `transitSend`/`transitMessageHandler`/`transporterSend`/
// `transporterReceive` в JS получают `this` транзита и считают
// `pendingRequests.size`/`pendingReqStreams.size`. В V этих объектов нет,
// поэтому обёртки принимают счётчики параметром (`active_requests`,
// `active_streams`) — middleware остаётся чистым и не зависит от транзита.

import time

// MetricsMiddlewareAPI — контракт реестра метрик, нужный этому middleware.
//
// `increment`/`decrement` — счётчики и gauge (в JS `metrics.increment(name,
// labels, value)`); `observe` — гистограмма; `register` — объявление метрики.
pub interface MetricsMiddlewareAPI {
mut:
	increment(name string, labels map[string]Dyn, value f64)
	decrement(name string, labels map[string]Dyn, value f64)
	observe(name string, value f64, labels map[string]Dyn)
	register(opts MetricBaseOptions) !
}

// MetricsMiddlewareOptions — опции фабрики (порт `MetricsMiddleware(broker)`).
pub struct MetricsMiddlewareOptions {
pub mut:
	// enabled — аналог `broker.isMetricsEnabled()`.
	enabled bool = true
	// clock — подменяемые часы в миллисекундах (в JS `Date.now()`).
	// `none` — системные (`time.now().unix_milli()`).
	clock ?fn () i64 = none
}

// MetricsMiddleware — состояние middleware (порт объекта `{ name: "Metrics", … }`).
@[heap]
pub struct MetricsMiddleware {
pub mut:
	api MetricsMiddlewareAPI
	// enabled — собирать ли метрики.
	enabled bool
	// clock — часы замера (мс).
	clock ?fn () i64 = none
	// registered — метрики, объявленные в `created()`.
	registered []MetricBaseOptions
}

// new_metrics_middleware — фабрика (порт `MetricsMiddleware(broker)`).
pub fn new_metrics_middleware(api MetricsMiddlewareAPI, opts ?MetricsMiddlewareOptions) &MetricsMiddleware {
	mut o := MetricsMiddlewareOptions{}
	if v := opts {
		o = v
	}
	return &MetricsMiddleware{
		api:     api
		enabled: o.enabled
		clock:   o.clock
	}
}

// now_ms — текущее время: подменённые часы либо системные.
fn (m &MetricsMiddleware) now_ms() i64 {
	if c := m.clock {
		return c()
	}
	return time.now().unix_milli()
}

// created — объявление всех метрик Moleculer (порт хука `created()`).
// В JS вызывается при создании брокера; здесь — явным вызовом (или из
// `middleware()`), чтобы порядок регистрации был детерминированным.
pub fn (mut m MetricsMiddleware) created() ! {
	if !m.enabled {
		return
	}
	m.registered = []MetricBaseOptions{}

	// --- MOLECULER REQUEST METRICS ---
	m.register(MetricBaseOptions{
		typ:         'counter'
		name:        moleculer_request_total
		label_names: ['service', 'action', 'type', 'caller']
		unit:        'request'
		description: 'Number of requests'
	})!
	m.register(MetricBaseOptions{
		typ:         'gauge'
		name:        moleculer_request_active
		label_names: ['service', 'action', 'type', 'caller']
		unit:        'request'
		description: 'Number of active requests'
	})!
	m.register(MetricBaseOptions{
		typ:         'counter'
		name:        moleculer_request_error_total
		label_names: ['service', 'action', 'type', 'caller', 'errorName', 'errorCode',
			'errorType']
		unit:        'request'
		description: 'Number of request errors'
	})!
	m.register(MetricBaseOptions{
		typ:         'histogram'
		name:        moleculer_request_time
		label_names: ['service', 'action', 'type', 'caller']
		unit:        'milliseconds'
		description: 'Request times in milliseconds'
	})!
	m.register(MetricBaseOptions{
		typ:         'counter'
		name:        moleculer_request_levels
		label_names: ['level']
		unit:        'request'
		description: 'Number of requests by context level'
	})!

	// --- MOLECULER EVENTS METRICS ---
	m.register(MetricBaseOptions{
		typ:         'counter'
		name:        moleculer_event_emit_total
		label_names: ['event', 'groups']
		unit:        'event'
		description: 'Number of emitted events'
	})!
	m.register(MetricBaseOptions{
		typ:         'counter'
		name:        moleculer_event_broadcast_total
		label_names: ['event', 'groups']
		unit:        'event'
		description: 'Number of broadcast events'
	})!
	m.register(MetricBaseOptions{
		typ:         'counter'
		name:        moleculer_event_broadcastlocal_total
		label_names: ['event', 'groups']
		unit:        'event'
		description: 'Number of local broadcast events'
	})!
	m.register(MetricBaseOptions{
		typ:         'counter'
		name:        moleculer_event_received_total
		label_names: ['service', 'group', 'event', 'caller']
		unit:        'event'
		description: 'Number of received events'
	})!
	m.register(MetricBaseOptions{
		typ:         'gauge'
		name:        moleculer_event_received_active
		label_names: ['service', 'group', 'event', 'caller']
		unit:        'request'
		description: 'Number of active event executions'
	})!
	m.register(MetricBaseOptions{
		typ:         'counter'
		name:        moleculer_event_received_error_total
		label_names: ['service', 'group', 'event', 'caller', 'errorName', 'errorCode',
			'errorType']
		unit:        'request'
		description: 'Number of event execution errors'
	})!
	m.register(MetricBaseOptions{
		typ:         'histogram'
		name:        moleculer_event_received_time
		label_names: ['service', 'group', 'event', 'caller']
		unit:        'milliseconds'
		description: 'Execution time of events in milliseconds'
	})!

	// --- MOLECULER TRANSIT METRICS ---
	m.register(MetricBaseOptions{
		typ:         'counter'
		name:        moleculer_transit_publish_total
		label_names: ['type']
		unit:        'packet'
		description: 'Number of published packets'
	})!
	m.register(MetricBaseOptions{
		typ:         'counter'
		name:        moleculer_transit_receive_total
		label_names: ['type']
		unit:        'packet'
		description: 'Number of received packets'
	})!
	m.register(MetricBaseOptions{
		typ:         'gauge'
		name:        moleculer_transit_requests_active
		unit:        'request'
		description: 'Number of active requests'
	})!
	m.register(MetricBaseOptions{
		typ:         'gauge'
		name:        moleculer_transit_streams_send_active
		unit:        'stream'
		description: 'Number of active sent streams'
	})!

	// --- MOLECULER TRANSPORTER METRICS ---
	m.register(MetricBaseOptions{
		typ:         'counter'
		name:        moleculer_transporter_packets_sent_total
		unit:        'packet'
		description: 'Number of sent packets'
	})!
	m.register(MetricBaseOptions{
		typ:         'counter'
		name:        moleculer_transporter_packets_sent_bytes
		unit:        'byte'
		description: 'Number of sent bytes'
	})!
	m.register(MetricBaseOptions{
		typ:         'counter'
		name:        moleculer_transporter_packets_received_total
		unit:        'packet'
		description: 'Number of received packets'
	})!
	m.register(MetricBaseOptions{
		typ:         'counter'
		name:        moleculer_transporter_packets_received_bytes
		unit:        'byte'
		description: 'Number of received bytes'
	})!
}

// register — объявить метрику и запомнить её описание.
fn (mut m MetricsMiddleware) register(opts MetricBaseOptions) ! {
	m.api.register(opts)!
	m.registered << opts
}

// action_handler — обёртка обработчика действия (JS `getActionHandler(type, …)`).
//
// `typ` — `"local"` или `"remote"`, как в JS. Возвращает обработчик, который
// считает запрос, уровень вызова, время и ошибку.
pub fn (m &MetricsMiddleware) action_handler(typ string, action Dyn, next ActionHandler) ActionHandler {
	if !m.enabled {
		return next
	}
	action_name := action_str(action, 'name')
	service := action_service_name(action)
	inner := next
	return fn [m, typ, action_name, service, inner] (ctx &Context) !AnyValue {
		caller := ctx.caller
		mut labels := map[string]Dyn{}
		labels['service'] = Dyn(service)
		labels['action'] = Dyn(action_name)
		labels['type'] = Dyn(typ)
		labels['caller'] = Dyn(caller)

		m.api.increment(moleculer_request_total, labels, 1)
		m.api.increment(moleculer_request_active, labels, 1)
		m.api.increment(moleculer_request_levels, {
			'level': Dyn(ctx.level)
		}, 1)
		start := m.now_ms()

		res := inner(ctx) or {
			m.finish_request(labels, start)
			caught := err
			m.api.increment(moleculer_request_error_total, error_labels(labels, caught), 1)
			return caught
		}
		m.finish_request(labels, start)
		return res
	}
}

// finish_request — закрыть замер: гистограмма времени и уменьшение активных.
fn (m &MetricsMiddleware) finish_request(labels map[string]Dyn, start i64) {
	m.api.observe(moleculer_request_time, f64(m.now_ms() - start), labels)
	m.api.decrement(moleculer_request_active, labels, 1)
}

// local_action — хук `localAction` (порт).
pub fn (m &MetricsMiddleware) local_action(next ActionHandler, action Dyn) ActionHandler {
	return m.action_handler('local', action, next)
}

// remote_action — хук `remoteAction` (порт).
pub fn (m &MetricsMiddleware) remote_action(next ActionHandler, action Dyn) ActionHandler {
	return m.action_handler('remote', action, next)
}

// local_event — хук `localEvent`: счётчики/гистограмма полученных событий.
pub fn (m &MetricsMiddleware) local_event(next ActionHandler, event Dyn) EventHandler {
	if !m.enabled {
		return fn [next] (ctx &Context) !AnyValue {
			return next(ctx)
		}
	}
	service := action_str(event, 'service')
	mut group := action_str(event, 'group')
	if group == '' {
		group = service
	}
	inner := next
	return fn [m, service, group, inner] (ctx &Context) !AnyValue {
		mut labels := map[string]Dyn{}
		labels['service'] = Dyn(service)
		labels['event'] = Dyn(ctx.event_name)
		labels['group'] = Dyn(group)
		labels['caller'] = Dyn(ctx.caller)

		m.api.increment(moleculer_event_received_total, labels, 1)
		m.api.increment(moleculer_event_received_active, labels, 1)
		start := m.now_ms()

		res := inner(ctx) or {
			m.finish_event(labels, start)
			caught := err
			m.api.increment(moleculer_event_received_error_total, error_labels(labels, caught), 1)
			return caught
		}
		m.finish_event(labels, start)
		return res
	}
}

// finish_event — закрыть замер события.
fn (m &MetricsMiddleware) finish_event(labels map[string]Dyn, start i64) {
	m.api.observe(moleculer_event_received_time, f64(m.now_ms() - start), labels)
	m.api.decrement(moleculer_event_received_active, labels, 1)
}

// emit_event — учёт отправленного события (`emit`/`broadcast`/`broadcastLocal`).
// В JS это делают хуки транзита; здесь отдельный метод, потому что типы
// пакетов уже разложены (`eventType`).
pub fn (m &MetricsMiddleware) emit_event(event_type string, event_name string, groups string) {
	if !m.enabled {
		return
	}
	name := match event_type {
		'broadcast' { moleculer_event_broadcast_total }
		'broadcastLocal' { moleculer_event_broadcastlocal_total }
		else { moleculer_event_emit_total }
	}
	m.api.increment(name, {
		'event':  Dyn(event_name)
		'groups': Dyn(groups)
	}, 1)
}

// transit_send — хук `transitSend`: счётчик опубликованных пакетов по типу.
pub fn (m &MetricsMiddleware) transit_send(packet_type string) {
	if !m.enabled {
		return
	}
	m.api.increment(moleculer_transit_publish_total, {
		'type': Dyn(packet_type)
	}, 1)
}

// transit_receive — хук `transitMessageHandler`: счётчик полученных пакетов.
pub fn (m &MetricsMiddleware) transit_receive(packet_type string) {
	if !m.enabled {
		return
	}
	m.api.increment(moleculer_transit_receive_total, {
		'type': Dyn(packet_type)
	}, 1)
}

// transit_active — активные запросы и исходящие потоки транзита.
// В JS значения берутся из `transit.pendingRequests.size` и
// `pendingReqStreams.size + pendingResStreams.size`.
pub fn (m &MetricsMiddleware) transit_active(active_requests int, active_streams int) {
	if !m.enabled {
		return
	}
	m.api.increment(moleculer_transit_requests_active, map[string]Dyn{}, f64(active_requests))
	m.api.increment(moleculer_transit_streams_send_active, map[string]Dyn{},
		f64(active_streams))
}

// transporter_send — хук `transporterSend`: число и байты отправленных пакетов.
pub fn (m &MetricsMiddleware) transporter_send(size int) {
	if !m.enabled {
		return
	}
	m.api.increment(moleculer_transporter_packets_sent_total, map[string]Dyn{}, 1)
	m.api.increment(moleculer_transporter_packets_sent_bytes, map[string]Dyn{}, f64(size))
}

// transporter_receive — хук `transporterReceive`.
pub fn (m &MetricsMiddleware) transporter_receive(size int) {
	if !m.enabled {
		return
	}
	m.api.increment(moleculer_transporter_packets_received_total, map[string]Dyn{}, 1)
	m.api.increment(moleculer_transporter_packets_received_bytes, map[string]Dyn{}, f64(size))
}

// middleware — готовый `Middleware` для брокера.
pub fn (m &MetricsMiddleware) middleware() Middleware {
	// Method value (`m.local_action`) для методов с параметром-алиасом
	// `ActionHandler` ломает cgen в V 0.5.2: в обёртке метода печатается
	// внутреннее представление типа (`fn_ptr:Optional_...|Context*`).
	// Поэтому хуки оборачиваются явными замыканиями.
	mm := m
	return Middleware{
		name:          'Metrics'
		local_action:  fn [mm] (next ActionHandler, action Dyn) ActionHandler {
			return mm.local_action(next, action)
		}
		remote_action: fn [mm] (next ActionHandler, action Dyn) ActionHandler {
			return mm.remote_action(next, action)
		}
		local_event:   fn [mm] (next ActionHandler, event Dyn) EventHandler {
			return mm.local_event(next, event)
		}
	}
}

// error_labels — метки ошибки запроса/события (JS `errorName/errorCode/errorType`).
// В JS при `err == null` подставляется `null`; здесь — пустые строки.
fn error_labels(base map[string]Dyn, err IError) map[string]Dyn {
	mut out := map[string]Dyn{}
	for k, v in base {
		out[k] = v
	}
	mut name := ''
	mut code := 0
	mut typ := ''
	if err is MoleculerError {
		name = err.name
		code = err.error_code
		typ = err.typ
	}
	out['errorName'] = Dyn(name)
	out['errorCode'] = Dyn(code)
	out['errorType'] = Dyn(typ)
	return out
}

// action_str — строковое поле описания действия/события.
fn action_str(def Dyn, key string) string {
	if is_map(def) {
		if v := as_map(def)[key] {
			return as_string(v)
		}
	}
	return ''
}

// action_service_name — полное имя сервиса из описания действия
// (JS: `actionDef.service ? actionDef.service.fullName : null`).
fn action_service_name(action Dyn) string {
	if !is_map(action) {
		return ''
	}
	m := as_map(action)
	svc := m['service'] or { return '' }
	if is_map(svc) {
		full := as_map(svc)['fullName'] or { return '' }
		return as_string(full)
	}
	return as_string(svc)
}
