module vanadium

// Порт `src/middlewares/bulkhead.js` (304 строки).
//
// JS-фабрика возвращает middleware `{ name: "Bulkhead", created, localAction,
// localEvent }`. Для каждого действия/события с `bulkhead.enabled === true`
// создаётся замыкание с семафором `currentInFlight` и очередью `queue`:
//   * пока `currentInFlight < concurrency` — вызов идёт сразу в `handler`;
//   * иначе контекст кладётся в очередь (если `maxQueueSize === 0` — очередь
//     безгранична; иначе при заполненной очереди отклоняется `QueueIsFullError`);
//   * после завершения вызова (`then`/`catch`) из очереди запускается следующий
//     элемент, его `resolve`/`reject` отдаёт результат ожидающему вызову.
// Метрики (когда включены) — `moleculer.request.bulkhead.inflight` /
// `moleculer.request.bulkhead.queue.size` и `moleculer.event.bulkhead.*` с
// метками `action`/`service` (для событий — `event`/`service`).
//
// В V нет `setTimeout`/`Promise`, поэтому:
//   * состояние семафора и очереди — в `@[heap]`-структуре
//     `BulkheadActionState`, обёртка действия — её method value `handle`;
//   * вызов, попавший в очередь, сразу получает `BulkheadTicket` (id), а
//     результат кладётся в `results` и забирается `take_result(id)` — это
//     замена ожиданию Promise;
//   * очередь разбирается синхронно после каждого завершения вызова
//     (`process_queue`), а `check_queues(now)` снимает истёкшие по
//     `maxQueueTime` элементы; «тика» таймера нет — `now` передаёт вызывающий
//     (как `poll(now)` в debounce/throttle), часы — подменяемое поле `clock`;
//   * в JS состояние живёт в замыкании вокруг обёрнутого `handler`, поэтому
//     у действия всегда ОДНА очередь. В V состояния лежат в
//     `BulkheadRegistry` по имени действия: так их видно снаружи и можно
//     удалить (`remove_action`/`remove_all`), не дожидаясь GC замыкания.
//
// Отличия от JS:
//   * `maxQueueTime` и `BulkheadRegistry`/`processQueue`/`checkQueues`/
//     `removeAction`/`removeAll` в `bulkhead.js` ОТСУТСТВУЮТ (их нет и в
//     остальных middlewares MoleculerJS) — это дополнительные требования
//     задачи; реализованы как расширение: `maxQueueTime <= 0` — очередь не
//     истекает, истёкший элемент отклоняется `request_timeout_error`;
//   * `created()`-хуки метрик заменены полем `metrics` (`BulkheadMetricsFn`),
//     которое выставляет интеграция с метриками; имена метрик — из
//     `metrics_constants.v`;
//   * `QueueIsFullError` — `queue_is_full_error(data)` (429, `QUEUE_FULL`);
//   * отклонение по `maxQueueTime` — `request_timeout_error(data)` (504,
//     `REQUEST_TIMEOUT`), как у `maxQueueTime` в других реализациях семафора.
//
// TODO(port): когда появится `ServiceBroker` с метриками и таймерами,
// подписать `created()` на `registry.metrics` и вызывать `check_queues(now)` из
// тикера брокера; сейчас `now` передаётся вызывающим (тесты/транспорт).

import time

// BulkheadMetricsFn — приёмник значений метрик (gauge): имя, значение, метки.
pub type BulkheadMetricsFn = fn (name string, value int, labels map[string]Dyn)

// BulkheadOptions — опции семафора (JS: `this.options.bulkhead`,
// переопределяются `action.bulkhead`).
pub struct BulkheadOptions {
pub mut:
	enabled        bool
	concurrency    int = 3 // максимум одновременных вызовов
	max_queue_size int     // 0 — очередь безгранична
	max_queue_time i64     // мс; 0 — элементы очереди не истекают
}

// BulkheadTicket — то, что получает вызов, попавший в очередь: по `id`
// результат забирается через `BulkheadActionState.take_result`.
pub struct BulkheadTicket {
pub mut:
	id        int
	action    string
	queued_at i64
}

// BulkheadResult — результат отложенного вызова (замена resolve/reject).
pub struct BulkheadResult {
pub mut:
	value  AnyValue
	failed bool
	err    MoleculerError
}

// BulkheadQueueItem — один ожидающий вызов (JS: `{ resolve, reject, ctx }`).
pub struct BulkheadQueueItem {
pub mut:
	id        int
	ctx       &Context = unsafe { nil }
	queued_at i64
	action    string
	node_id   string
}

// BulkheadActionState — состояние семафора для ОДНОГО действия или события.
// JS держит `currentInFlight`/`queue` в замыкании вокруг `handler`.
@[heap]
pub struct BulkheadActionState {
pub mut:
	key          string // ключ в реестре (имя действия/события)
	action_name  string
	service_name string
	kind         string = 'action' // 'action' | 'event'
	opts         BulkheadOptions
	next         ?ActionHandler
	clock        ?MwClock
	metrics      ?BulkheadMetricsFn
	// счётчики (для наблюдения; в JS их нет)
	total         int
	completed     int
	failed        int
	rejected      int
	timed_out     int
	enqueued      int
	in_flight     int
	max_in_flight int
	queue         []BulkheadQueueItem
	results       map[int]BulkheadResult
mut:
	next_ticket int
}

// new_bulkhead_state — состояние семафора с системными часами.
pub fn new_bulkhead_state(key string, action_name string, service_name string, kind string, opts BulkheadOptions) &BulkheadActionState {
	return &BulkheadActionState{
		key:          key
		action_name:  action_name
		service_name: service_name
		kind:         kind
		opts:         opts
		queue:        []BulkheadQueueItem{}
		results:      map[int]BulkheadResult{}
	}
}

// new_bulkhead_state_with_clock — то же, но с подменяемыми часами.
// Часы передаются в конструктор: присваивание `?fn`-поля отдельным
// оператором в V 0.5.2 даёт битый C (см. debounce).
pub fn new_bulkhead_state_with_clock(key string, action_name string, service_name string, kind string, opts BulkheadOptions, clock MwClock) &BulkheadActionState {
	return &BulkheadActionState{
		key:          key
		action_name:  action_name
		service_name: service_name
		kind:         kind
		opts:         opts
		clock:        clock
		queue:        []BulkheadQueueItem{}
		results:      map[int]BulkheadResult{}
	}
}

// set_next — задать оборачиваемый обработчик (JS: замыкание вокруг `handler`).
pub fn (s &BulkheadActionState) set_next(next ActionHandler) {
	unsafe {
		s.next = next
	}
}

// set_metrics — задать приёмник метрик (JS: `broker.isMetricsEnabled()`).
pub fn (s &BulkheadActionState) set_metrics(metrics BulkheadMetricsFn) {
	unsafe {
		s.metrics = metrics
	}
}

// set_clock — задать часы (JS: `Date.now()`).
pub fn (s &BulkheadActionState) set_clock(clock MwClock) {
	unsafe {
		s.clock = clock
	}
}

// now_ms — текущее время в мс; подменяемые часы, иначе системные.
pub fn (s &BulkheadActionState) now_ms() i64 {
	if c := s.clock {
		return c()
	}
	return time.now().unix_milli()
}

// handle — обёрнутый обработчик действия/события (JS: возвращаемая функция).
pub fn (s &BulkheadActionState) handle(ctx &Context) !AnyValue {
	return bulkhead_handle(s, ctx)!
}

// process_queue — запустить из очереди столько вызовов, сколько позволяет
// семафор. Возвращает число запущенных.
pub fn (s &BulkheadActionState) process_queue(now i64) int {
	return bulkhead_process_queue(s, now)
}

// check_queues — снять из очереди элементы, ожидавшие дольше `maxQueueTime`,
// и отклонить их `request_timeout_error`. Возвращает число снятых.
pub fn (s &BulkheadActionState) check_queues(now i64) int {
	return bulkhead_check_queues(s, now)
}

// take_result — забрать (и удалить) результат отложенного вызова.
pub fn (s &BulkheadActionState) take_result(id int) ?BulkheadResult {
	if id in s.results {
		res := s.results[id]
		unsafe {
			s.results.delete(id)
		}
		return res
	}
	return none
}

// has_result — есть ли готовый результат для вызова `id`.
pub fn (s &BulkheadActionState) has_result(id int) bool {
	return id in s.results
}

// queue_len — длина очереди.
pub fn (s &BulkheadActionState) queue_len() int {
	return s.queue.len
}

// is_full — заполнена ли ограниченная очередь (`maxQueueSize > 0`).
pub fn (s &BulkheadActionState) is_full() bool {
	if s.opts.max_queue_size <= 0 {
		return false
	}
	return s.queue.len >= s.opts.max_queue_size
}

// reset_counters — обнулить счётчики (в JS их нет; удобно в тестах).
pub fn (s &BulkheadActionState) reset_counters() {
	unsafe {
		s.total = 0
		s.completed = 0
		s.failed = 0
		s.rejected = 0
		s.timed_out = 0
		s.enqueued = 0
		s.max_in_flight = 0
	}
}

// ── Основная логика (свободные функции: мутируют состояние через unsafe) ────

// bulkhead_handle — порт тела обёрнутого обработчика из bulkhead.js.
fn bulkhead_handle(s &BulkheadActionState, ctx &Context) !AnyValue {
	now := s.now_ms()
	if s.in_flight < s.opts.concurrency {
		return bulkhead_run_now(s, ctx)!
	}
	// Семафор занят: очередь.
	if s.opts.max_queue_size > 0 && s.queue.len >= s.opts.max_queue_size {
		unsafe {
			s.rejected++
		}
		return IError(bulkhead_queue_full_error(s, ctx))
	}
	id := bulkhead_enqueue(s, ctx, now)
	bulkhead_emit_gauges(s)
	return any_value(Dyn(BulkheadTicket{
		id:        id
		action:    bulkhead_ctx_target_name(s, ctx)
		queued_at: now
	}))
}

// bulkhead_run_now — вызов без очереди (семафор свободен).
fn bulkhead_run_now(s &BulkheadActionState, ctx &Context) !AnyValue {
	unsafe {
		s.in_flight++
		s.total++
		if s.in_flight > s.max_in_flight {
			s.max_in_flight = s.in_flight
		}
	}
	bulkhead_emit_gauges(s)
	if r := bulkhead_call_next(s, ctx) {
		unsafe {
			s.in_flight--
			s.completed++
		}
		bulkhead_emit_gauges(s)
		// JS: `callNext()` после завершения — запускаем ожидающих.
		bulkhead_process_queue(s, s.now_ms())
		return r
	} else {
		unsafe {
			s.in_flight--
			s.failed++
		}
		bulkhead_emit_gauges(s)
		bulkhead_process_queue(s, s.now_ms())
		return err
	}
}

// bulkhead_process_queue — порт `callNext()`: пока есть свободные слоты,
// запускает элементы очереди, результат складывает в `results`.
fn bulkhead_process_queue(s &BulkheadActionState, now i64) int {
	bulkhead_check_queues(s, now)
	mut started := 0
	for s.queue.len > 0 && s.in_flight < s.opts.concurrency {
		item := s.queue[0]
		unsafe {
			s.queue.delete(0)
			s.in_flight++
			s.total++
			if s.in_flight > s.max_in_flight {
				s.max_in_flight = s.in_flight
			}
		}
		bulkhead_emit_gauges(s)
		if r := bulkhead_call_next(s, item.ctx) {
			unsafe {
				s.in_flight--
				s.completed++
			}
			bulkhead_store_result(s, item.id, BulkheadResult{
				value: r
			})
		} else {
			unsafe {
				s.in_flight--
				s.failed++
			}
			bulkhead_store_result(s, item.id, BulkheadResult{
				failed: true
				err:    bulkhead_as_error(err)
			})
		}
		bulkhead_emit_gauges(s)
		started++
	}
	return started
}

// bulkhead_check_queues — снимает истёкшие по `maxQueueTime` элементы.
fn bulkhead_check_queues(s &BulkheadActionState, now i64) int {
	if s.opts.max_queue_time <= 0 {
		return 0
	}
	mut expired := 0
	mut i := s.queue.len - 1
	for i >= 0 {
		item := s.queue[i]
		if now - item.queued_at > s.opts.max_queue_time {
			unsafe {
				s.queue.delete(i)
				s.timed_out++
			}
			bulkhead_store_result(s, item.id, BulkheadResult{
				failed: true
				err:    bulkhead_timeout_error(s, item.action, item.node_id)
			})
			expired++
		}
		i--
	}
	return expired
}

// bulkhead_call_next — вызвать обёрнутый обработчик; без него (в тестах) —
// успех с `Dyn(0)`.
fn bulkhead_call_next(s &BulkheadActionState, ctx &Context) !AnyValue {
	if next := s.next {
		return next(ctx)
	}
	return any_value(Dyn(0))
}

fn bulkhead_enqueue(s &BulkheadActionState, ctx &Context, now i64) int {
	mut id := 0
	unsafe {
		s.next_ticket++
		id = s.next_ticket
		s.queue << BulkheadQueueItem{
			id:        id
			ctx:       ctx
			queued_at: now
			action:    bulkhead_ctx_target_name(s, ctx)
			node_id:   ctx.node_id
		}
		s.enqueued++
	}
	return id
}

fn bulkhead_store_result(s &BulkheadActionState, id int, res BulkheadResult) {
	unsafe {
		s.results[id] = res
	}
}

// bulkhead_emit_gauges — порт `setGauge`-вызовов из bulkhead.js.
fn bulkhead_emit_gauges(s &BulkheadActionState) {
	m := s.metrics or { return }
	mut labels := map[string]Dyn{}
	if s.kind == 'event' {
		labels['event'] = Dyn(s.action_name)
		labels['service'] = Dyn(s.service_name)
		m(moleculer_event_bulkhead_inflight, s.in_flight, labels)
		m(moleculer_event_bulkhead_queue_size, s.queue.len, labels)
	} else {
		labels['action'] = Dyn(s.action_name)
		labels['service'] = Dyn(s.service_name)
		m(moleculer_request_bulkhead_inflight, s.in_flight, labels)
		m(moleculer_request_bulkhead_queue_size, s.queue.len, labels)
	}
}

// bulkhead_as_error — привести `IError` к `MoleculerError` для `results`.
fn bulkhead_as_error(err IError) MoleculerError {
	if err is MoleculerError {
		return err
	}
	return moleculer_error(err.msg(), err.code(), 'BULKHEAD', map[string]Dyn{})
}

// bulkhead_queue_full_error — порт `new QueueIsFullError({...})`.
fn bulkhead_queue_full_error(s &BulkheadActionState, ctx &Context) MoleculerError {
	mut data := map[string]Dyn{}
	if s.kind == 'event' {
		data['event'] = Dyn(bulkhead_ctx_event_name(ctx))
		data['service'] = Dyn(s.service_name)
	} else {
		data['action'] = Dyn(bulkhead_ctx_action_name(ctx))
	}
	data['nodeID'] = Dyn(ctx.node_id)
	return queue_is_full_error(data)
}

// bulkhead_timeout_error — отказ ожидавшему в очереди дольше `maxQueueTime`.
fn bulkhead_timeout_error(s &BulkheadActionState, action string, node_id string) MoleculerError {
	mut data := map[string]Dyn{}
	if s.kind == 'event' {
		data['event'] = Dyn(s.action_name)
		data['service'] = Dyn(s.service_name)
	} else {
		data['action'] = Dyn(action)
	}
	data['nodeID'] = Dyn(node_id)
	return request_timeout_error(data)
}

// ── Извлечение имён из `Dyn`-описаний действия/события ─────────────────────

// bulkhead_ctx_target_name — имя действия/события из контекста (для ticket).
fn bulkhead_ctx_target_name(s &BulkheadActionState, ctx &Context) string {
	if s.kind == 'event' {
		return bulkhead_ctx_event_name(ctx)
	}
	return bulkhead_ctx_action_name(ctx)
}

// bulkhead_ctx_action_name — имя действия из `ctx.action`.
fn bulkhead_ctx_action_name(ctx &Context) string {
	if a := ctx.action {
		if a is string {
			return a
		}
		m := as_map(a)
		if n := m['name'] {
			return as_string(n)
		}
	}
	return ''
}

// bulkhead_ctx_event_name — имя события из контекста.
fn bulkhead_ctx_event_name(ctx &Context) string {
	if ctx.event_name != '' {
		return ctx.event_name
	}
	if e := ctx.event {
		if e is string {
			return e
		}
		m := as_map(e)
		if n := m['name'] {
			return as_string(n)
		}
	}
	return ''
}

// bulkhead_target_name — имя действия/события из `Dyn`-описания при обёртке.
pub fn bulkhead_target_name(target Dyn) string {
	if target is string {
		return target
	}
	m := as_map(target)
	if n := m['name'] {
		return as_string(n)
	}
	return ''
}

// bulkhead_target_service_name — `service.fullName` из описания действия.
pub fn bulkhead_target_service_name(target Dyn) string {
	m := as_map(target)
	if svc := m['service'] {
		if svc is string {
			return svc
		}
		sm := as_map(svc)
		if n := sm['full_name'] {
			name := as_string(n)
			if name != '' {
				return name
			}
		}
		if n := sm['fullName'] {
			name := as_string(n)
			if name != '' {
				return name
			}
		}
		if n := sm['name'] {
			return as_string(n)
		}
	}
	if n := m['service_name'] {
		return as_string(n)
	}
	return ''
}

// ── Опции ──────────────────────────────────────────────────────────────────

// bulkhead_options_from_dyn — прочитать опции из `Dyn`-карты (JS-имена
// `maxQueueSize`/`maxQueueTime` и snake_case поддерживаются).
pub fn bulkhead_options_from_dyn(raw Dyn, base BulkheadOptions) BulkheadOptions {
	mut o := base
	m := as_map(raw)
	if m.len == 0 {
		return o
	}
	if 'enabled' in m {
		o.enabled = as_bool(m['enabled'])
	}
	if 'concurrency' in m {
		o.concurrency = as_int(m['concurrency'])
	}
	if 'maxQueueSize' in m {
		o.max_queue_size = as_int(m['maxQueueSize'])
	} else if 'max_queue_size' in m {
		o.max_queue_size = as_int(m['max_queue_size'])
	}
	if 'maxQueueTime' in m {
		o.max_queue_time = i64(as_int(m['maxQueueTime']))
	} else if 'max_queue_time' in m {
		o.max_queue_time = i64(as_int(m['max_queue_time']))
	}
	if o.concurrency < 1 {
		o.concurrency = 1
	}
	if o.max_queue_size < 0 {
		o.max_queue_size = 0
	}
	if o.max_queue_time < 0 {
		o.max_queue_time = 0
	}
	return o
}

// bulkhead_merge_options — порт
// `Object.assign({}, this.options.bulkhead || {}, action.bulkhead || {})`.
pub fn bulkhead_merge_options(base BulkheadOptions, target Dyn) BulkheadOptions {
	m := as_map(target)
	if m.len == 0 {
		return base
	}
	if b := m['bulkhead'] {
		// `as_map` внутри вернёт пустую карту, если это не карта, — тогда
		// остаются опции middleware.
		return bulkhead_options_from_dyn(b, base)
	}
	has_direct_keys := 'enabled' in m || 'concurrency' in m || 'maxQueueSize' in m || 'maxQueueTime' in m || 'max_queue_size' in m || 'max_queue_time' in m
	if has_direct_keys {
		return bulkhead_options_from_dyn(target, base)
	}
	return base
}

// ── Реестр состояний ───────────────────────────────────────────────────────

// BulkheadRegistry — состояния семафоров по имени действия/события.
// В JS их не видно (замыкания); здесь — явный реестр, чтобы middleware можно
// было останавливать и чистить.
@[heap]
pub struct BulkheadRegistry {
pub mut:
	states  map[string]&BulkheadActionState
	clock   ?MwClock
	metrics ?BulkheadMetricsFn
}

// new_bulkhead_registry — пустой реестр с системными часами.
pub fn new_bulkhead_registry() &BulkheadRegistry {
	return &BulkheadRegistry{
		states: map[string]&BulkheadActionState{}
	}
}

// new_bulkhead_registry_with_clock — реестр с подменяемыми часами.
pub fn new_bulkhead_registry_with_clock(clock MwClock) &BulkheadRegistry {
	return &BulkheadRegistry{
		states: map[string]&BulkheadActionState{}
		clock:  clock
	}
}

// set_metrics — приёмник метрик для всех состояний реестра.
pub fn (r &BulkheadRegistry) set_metrics(metrics BulkheadMetricsFn) {
	unsafe {
		r.metrics = metrics
	}
	for _, s in r.states {
		s.set_metrics(metrics)
	}
}

// get_or_create — состояние по ключу; создаётся с опциями первого обёртывания
// (в JS замыкание тоже создаётся один раз на действие).
pub fn (r &BulkheadRegistry) get_or_create(key string, action_name string, service_name string, kind string, opts BulkheadOptions) &BulkheadActionState {
	if s := r.states[key] {
		return s
	}
	s := &BulkheadActionState{
		key:          key
		action_name:  action_name
		service_name: service_name
		kind:         kind
		opts:         opts
		clock:        r.clock
		metrics:      r.metrics
		queue:        []BulkheadQueueItem{}
		results:      map[int]BulkheadResult{}
	}
	unsafe {
		r.states[key] = s
	}
	return s
}

// state — состояние по ключу.
pub fn (r &BulkheadRegistry) state(key string) ?&BulkheadActionState {
	if s := r.states[key] {
		return s
	}
	return none
}

// keys — ключи реестра.
pub fn (r &BulkheadRegistry) keys() []string {
	mut out := []string{}
	for k, _ in r.states {
		out << k
	}
	return out
}

// count — число состояний.
pub fn (r &BulkheadRegistry) count() int {
	return r.states.len
}

// process_queue — разобрать очереди всех состояний.
pub fn (r &BulkheadRegistry) process_queue(now i64) int {
	mut n := 0
	for _, s in r.states {
		n += s.process_queue(now)
	}
	return n
}

// check_queues — снять истёкшие элементы во всех состояниях.
pub fn (r &BulkheadRegistry) check_queues(now i64) int {
	mut n := 0
	for _, s in r.states {
		n += s.check_queues(now)
	}
	return n
}

// remove_action — удалить состояние действия/события (порт `removeAction`).
pub fn (r &BulkheadRegistry) remove_action(key string) bool {
	if key in r.states {
		unsafe {
			r.states.delete(key)
		}
		return true
	}
	return false
}

// remove_all — очистить реестр; возвращает число удалённых состояний.
pub fn (r &BulkheadRegistry) remove_all() int {
	n := r.states.len
	unsafe {
		r.states.clear()
	}
	return n
}

// ── Middleware ─────────────────────────────────────────────────────────────

// BulkheadMiddleware — middleware `Bulkhead`.
pub struct BulkheadMiddleware {
pub mut:
	opts     BulkheadOptions
	registry &BulkheadRegistry = unsafe { nil }
}

// new_bulkhead_middleware — middleware с собственным реестром.
pub fn new_bulkhead_middleware(opts BulkheadOptions) &BulkheadMiddleware {
	return &BulkheadMiddleware{
		opts:     opts
		registry: new_bulkhead_registry()
	}
}

// new_bulkhead_middleware_with_registry — middleware с общим реестром.
pub fn new_bulkhead_middleware_with_registry(reg &BulkheadRegistry, opts BulkheadOptions) &BulkheadMiddleware {
	return &BulkheadMiddleware{
		opts:     opts
		registry: reg
	}
}

// registry_ref — реестр состояний middleware.
pub fn (m &BulkheadMiddleware) registry_ref() &BulkheadRegistry {
	return m.registry
}

// wrap_action — порт `wrapActionBulkheadMiddleware`.
pub fn (m &BulkheadMiddleware) wrap_action(handler ActionHandler, action Dyn) ActionHandler {
	return bulkhead_wrap(m, handler, action, 'action')
}

// wrap_event — порт `wrapEventBulkheadMiddleware`.
pub fn (m &BulkheadMiddleware) wrap_event(handler ActionHandler, event Dyn) EventHandler {
	return bulkhead_wrap(m, handler, event, 'event')
}

// middleware — описание для `Middleware`.
pub fn (m &BulkheadMiddleware) middleware() Middleware {
	return Middleware{
		name:         'Bulkhead'
		local_action: fn [m] (handler ActionHandler, action Dyn) ActionHandler {
			return m.wrap_action(handler, action)
		}
		remote_action: fn [m] (handler ActionHandler, action Dyn) ActionHandler {
			return m.wrap_action(handler, action)
		}
		local_event: fn [m] (handler ActionHandler, event Dyn) EventHandler {
			return m.wrap_event(handler, event)
		}
	}
}

// bulkhead_middleware — middleware `Bulkhead` с опциями по умолчанию
// (disabled, как в MoleculerJS).
pub fn bulkhead_middleware() Middleware {
	return new_bulkhead_middleware(BulkheadOptions{}).middleware()
}

// bulkhead_middleware_with_options — middleware с заданными опциями.
pub fn bulkhead_middleware_with_options(opts BulkheadOptions) Middleware {
	return new_bulkhead_middleware(opts).middleware()
}

// bulkhead_middleware_with_registry — middleware с общим реестром.
pub fn bulkhead_middleware_with_registry(reg &BulkheadRegistry, opts BulkheadOptions) Middleware {
	return new_bulkhead_middleware_with_registry(reg, opts).middleware()
}

// bulkhead_wrap — общая часть wrap_action/wrap_event.
fn bulkhead_wrap(m &BulkheadMiddleware, handler ActionHandler, target Dyn, kind string) ActionHandler {
	opts := bulkhead_merge_options(m.opts, target)
	if !opts.enabled {
		return handler
	}
	name := bulkhead_target_name(target)
	mut key := name
	if key == '' {
		key = 'anonymous'
	}
	service := bulkhead_target_service_name(target)
	st := m.registry.get_or_create(key, name, service, kind, opts)
	st.set_next(handler)
	return st.handle
}
