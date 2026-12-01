// middlewares_circuit_breaker.v — порт `references/moleculer/src/middlewares/circuit-breaker.js`
// (375 строк, MoleculerJS 0.14.x).
//
// ПЕРЕНЕСЕНО: CircuitBreakerMiddleware (localAction + remoteAction), хранилище
// состояний по endpoint'ам (`store` в JS → `CircuitBreakerStore`), счётчики
// `count`/`failures` окна, порог (`threshold`/`minRequestCount`), переходы
// close → open → half_open → half_open_wait → close, событие
// `$circuit-breaker.opened|half-opened|closed` и три метрики
// (`opened.active`, `opened.total`, `half-opened.active`), сброс окна
// (`resetStore`) и «anti-stick» таймер half-open.
//
// ОТЛИЧИЯ от JS:
//  * Нет `setTimeout`/`setInterval`. Таймеры заменены полями времени
//    (`opened_at`, `half_open_at`, `last_reset`) и ленивым разрешением
//    переходов в `store.poll(now)`. `store.poll` надо вызывать из своего
//    цикла событий; тесты двигают подменяемые часы.
//  * Нет `broker`: логгер, метрики и broadcast вынесены в опциональные
//    колбэки (`set_logger`/`set_metrics`/`set_events`).
//  * Нет endpoint'ов реестра. Ключ состояния — `ctx.endpoint` (строка-имя
//    либо map с `name`), иначе имя действия, иначе `anonymous`. Если
//    endpoint — map, его поле `state` синхронизируется как в JS
//    (`item.ep.state = false/true`), чтобы вызывающая сторона могла
//    пропускать «выключенные» endpoint'ы.
//  * `failureOnTimeout`/`failureOnReject` — опции из Moleculer 0.13,
//    в современном JS их заменил `check`. Оставлены по требованию задачи и
//    участвуют в предикате по умолчанию (см. `circuit_breaker_should_count`).
//  * `reject_when_open` — расширение: JS не отклоняет запрос, а выключает
//    endpoint; здесь по умолчанию поведение JS (запрос проходит), а с
//    `reject_when_open: true` открытый предохранитель отвечает
//    `RequestRejectedError` с `type = "CIRCUIT_OPEN"` (503).
//  * Добавлены счётчики `total_requests`/`total_failures`/`successes`
//    (требование задачи; в JS есть только `count`/`failures` окна).
//
// TODO(port): нет — поведение перенесено полностью; интеграция с брокером
// (подписка на `$circuit-breaker.*`, регистрация метрик) выполняется слоем
// выше через колбэки.
module vanadium

import time

// ── типы колбэков ──────────────────────────────────────────────────────────

// CircuitBreakerCheckFn — пользовательский предикат «считать ли ошибку сбоем»
// (в JS `opts.check`).
pub type CircuitBreakerCheckFn = fn (err IError) bool

// CircuitBreakerMetricsFn — приёмник метрик. Для gauge (`opened_active`,
// `half_opened_active`) приходит абсолютное значение, для счётчика
// (`opened_total`) — `1`, т.е. инкремент (как `broker.metrics.increment` в JS).
pub type CircuitBreakerMetricsFn = fn (name string, value int, labels map[string]Dyn)

// CircuitBreakerEventFn — приёмник broadcast-событий брокера.
pub type CircuitBreakerEventFn = fn (event_name string, data map[string]Dyn)

// ── опции ──────────────────────────────────────────────────────────────────

// CircuitBreakerOptions — опции middleware (JS `broker.options.circuitBreaker`
// + `action.circuitBreaker`).
pub struct CircuitBreakerOptions {
pub mut:
	enabled            bool
	threshold          f64 = 0.5
	window_time        i64 = 60000 // мс; в JS `windowTime` в СЕКУНДАХ (60)
	min_request_count  int = 20
	half_open_time     i64 = 10000 // мс; в JS `halfOpenTime` в мс
	failure_on_timeout bool = true
	failure_on_reject  bool = true
	// check — свой предикат; если задан, флаги выше игнорируются (как в JS).
	check ?CircuitBreakerCheckFn
	// reject_when_open — расширение: отклонять вызов при открытом предохранителе.
	reject_when_open bool
}

fn cb_as_float(v Dyn) f64 {
	if v is f64 {
		return v
	}
	if v is int {
		return f64(v)
	}
	if v is i64 {
		return f64(v)
	}
	return f64(as_int(v))
}

// circuit_breaker_options_from_dyn — читает опции из Dyn (snake_case и
// camelCase, как в JSON-схемах Moleculer).
pub fn circuit_breaker_options_from_dyn(raw Dyn, base CircuitBreakerOptions) CircuitBreakerOptions {
	mut o := base
	m := as_map(raw)
	if m.len == 0 {
		return o
	}
	if 'enabled' in m {
		o.enabled = as_bool(m['enabled'])
	}
	if 'threshold' in m {
		o.threshold = cb_as_float(m['threshold'])
	}
	if 'windowTime' in m {
		o.window_time = i64(as_int(m['windowTime'])) * 1000
	} else if 'window_time' in m {
		o.window_time = i64(as_int(m['window_time']))
	}
	if 'minRequestCount' in m {
		o.min_request_count = as_int(m['minRequestCount'])
	} else if 'min_request_count' in m {
		o.min_request_count = as_int(m['min_request_count'])
	}
	if 'halfOpenTime' in m {
		o.half_open_time = i64(as_int(m['halfOpenTime']))
	} else if 'half_open_time' in m {
		o.half_open_time = i64(as_int(m['half_open_time']))
	}
	if 'failureOnTimeout' in m {
		o.failure_on_timeout = as_bool(m['failureOnTimeout'])
	} else if 'failure_on_timeout' in m {
		o.failure_on_timeout = as_bool(m['failure_on_timeout'])
	}
	if 'failureOnReject' in m {
		o.failure_on_reject = as_bool(m['failureOnReject'])
	} else if 'failure_on_reject' in m {
		o.failure_on_reject = as_bool(m['failure_on_reject'])
	}
	if 'rejectWhenOpen' in m {
		o.reject_when_open = as_bool(m['rejectWhenOpen'])
	} else if 'reject_when_open' in m {
		o.reject_when_open = as_bool(m['reject_when_open'])
	}
	if o.min_request_count < 1 {
		o.min_request_count = 1
	}
	if o.threshold < 0.0 {
		o.threshold = 0.0
	}
	if o.threshold > 1.0 {
		o.threshold = 1.0
	}
	if o.window_time < 0 {
		o.window_time = 0
	}
	if o.half_open_time < 0 {
		o.half_open_time = 0
	}
	return o
}

// circuit_breaker_merge_options — `Object.assign({}, brokerOpts, actionOpts)`:
// опции действия перекрывают опции middleware.
pub fn circuit_breaker_merge_options(base CircuitBreakerOptions, target Dyn) CircuitBreakerOptions {
	m := as_map(target)
	if m.len == 0 {
		return base
	}
	if b := m['circuitBreaker'] {
		return circuit_breaker_options_from_dyn(b, base)
	}
	has_direct := 'enabled' in m || 'threshold' in m || 'windowTime' in m || 'minRequestCount' in m
		|| 'halfOpenTime' in m || 'failureOnTimeout' in m || 'failureOnReject' in m
		|| 'window_time' in m || 'min_request_count' in m || 'half_open_time' in m
	if has_direct {
		return circuit_breaker_options_from_dyn(target, base)
	}
	return base
}

// ── ошибки ─────────────────────────────────────────────────────────────────

// circuit_breaker_open_error — отказ при открытом предохранителе:
// `RequestRejectedError` (503) с `type = "CIRCUIT_OPEN"`.
pub fn circuit_breaker_open_error(service string, action string, node_id string) MoleculerError {
	mut data := map[string]Dyn{}
	data['service'] = Dyn(service)
	data['action'] = Dyn(action)
	data['nodeID'] = Dyn(node_id)
	mut err := request_rejected_error(data)
	err.typ = 'CIRCUIT_OPEN'
	err.message = "Circuit breaker is open. Request '${action}' action on '${node_id}' node is rejected."
	return err
}

// ── состояние одного endpoint'а ────────────────────────────────────────────

// CircuitBreakerItem — состояние предохранителя (JS `item` из `store`).
@[heap]
pub struct CircuitBreakerItem {
pub mut:
	key         string
	action_name string
	service_name string
	node_id     string
	opts        CircuitBreakerOptions
	// endpoint — Dyn endpoint'а из контекста (для синхронизации `state`).
	endpoint      Dyn = Dyn('')
	state         CircuitState = .close
	endpoint_state bool = true
	// окно (сбрасывается `reset_window`)
	count     int
	failures  int
	successes int
	// накопительные счётчики (расширение)
	total_requests int
	total_failures int
	// таймеры вместо setTimeout
	opened_at    i64
	half_open_at i64
	timer_set    bool
	clock        ?MwClock
}

pub fn (i &CircuitBreakerItem) now_ms() i64 {
	if c := i.clock {
		return c()
	}
	return time.now().unix_milli()
}

// rate — доля сбоев в окне (JS `failures / count`).
pub fn (i &CircuitBreakerItem) rate() f64 {
	if i.count == 0 {
		return 0.0
	}
	return f64(i.failures) / f64(i.count)
}

pub fn (i &CircuitBreakerItem) is_open() bool {
	return i.state == .open
}

pub fn (i &CircuitBreakerItem) is_half_open() bool {
	return i.state == .half_open
}

pub fn (i &CircuitBreakerItem) state_name() string {
	return match i.state {
		.close { 'close' }
		.half_open { 'half_open' }
		.half_open_wait { 'half_open_wait' }
		.open { 'open' }
	}
}

// trip — открыть предохранитель (JS `trip`).
pub fn (i &CircuitBreakerItem) trip(store &CircuitBreakerStore) {
	circuit_breaker_trip(store, i)
}

// half_open — перевести в half-open (JS `halfOpen`).
pub fn (i &CircuitBreakerItem) half_open(store &CircuitBreakerStore) {
	circuit_breaker_half_open(store, i)
}

// half_open_wait — первый вызов после half-open (JS `halfOpenWait`).
pub fn (i &CircuitBreakerItem) half_open_wait(store &CircuitBreakerStore) {
	circuit_breaker_half_open_wait(store, i)
}

// circuit_close — закрыть предохранитель (JS `circuitClose`).
pub fn (i &CircuitBreakerItem) circuit_close(store &CircuitBreakerStore) {
	circuit_breaker_close(store, i)
}

// failure — учесть сбой (JS `failure`).
pub fn (i &CircuitBreakerItem) failure(store &CircuitBreakerStore, err IError) {
	circuit_breaker_failure(store, i, err)
}

// success — учесть успех (JS `success`).
pub fn (i &CircuitBreakerItem) success(store &CircuitBreakerStore) {
	circuit_breaker_success(store, i)
}

// check_threshold — проверить порог (JS `checkThreshold`).
pub fn (i &CircuitBreakerItem) check_threshold(store &CircuitBreakerStore) {
	circuit_breaker_check_threshold(store, i)
}

// ── переходы состояния ─────────────────────────────────────────────────────

fn cb_log(store &CircuitBreakerStore, level string, message string) {
	if l := store.logger {
		l(level, message)
	}
}

fn cb_metric(store &CircuitBreakerStore, name string, value int, item &CircuitBreakerItem) {
	if m := store.metrics {
		mut labels := map[string]Dyn{}
		labels['affectedNodeID'] = Dyn(item.node_id)
		labels['service'] = Dyn(item.service_name)
		labels['action'] = Dyn(item.action_name)
		m(name, value, labels)
	}
}

fn cb_broadcast(store &CircuitBreakerStore, event_name string, item &CircuitBreakerItem, extra map[string]Dyn) {
	if ev := store.events {
		mut data := map[string]Dyn{}
		data['nodeID'] = Dyn(item.node_id)
		data['service'] = Dyn(item.service_name)
		data['action'] = Dyn(item.action_name)
		for k, v in extra {
			data[k] = v
		}
		ev(event_name, data)
	}
}

// cb_sync_endpoint_state — JS `item.ep.state = <bool>`: если endpoint пришёл
// картой, обновляем её поле `state` (карты в V — ссылочный тип).
fn cb_sync_endpoint_state(item &CircuitBreakerItem) {
	ep := item.endpoint
	if ep is string {
		return
	}
	mut m := unsafe { as_map(ep) }
	if m.len == 0 {
		return
	}
	m['state'] = Dyn(item.endpoint_state)
}

// circuit_breaker_trip — открыть предохранитель.
pub fn circuit_breaker_trip(store &CircuitBreakerStore, item &CircuitBreakerItem) {
	if item.state == .open {
		return
	}
	now := item.now_ms()
	unsafe {
		item.state = .open
		item.endpoint_state = false
		item.opened_at = now
		item.half_open_at = now + item.opts.half_open_time
		item.timer_set = true
	}
	cb_sync_endpoint_state(item)
	cb_log(store, 'debug', "Circuit breaker has been opened on '${item.key}' endpoint.")
	mut extra := map[string]Dyn{}
	extra['failures'] = Dyn(item.failures)
	extra['count'] = Dyn(item.count)
	extra['rate'] = Dyn(item.rate())
	cb_broadcast(store, '$circuit-breaker.opened', item, extra)
	cb_metric(store, moleculer_circuit_breaker_opened_active, 1, item)
	cb_metric(store, moleculer_circuit_breaker_opened_total, 1, item)
}

// circuit_breaker_half_open — перевести в half-open.
pub fn circuit_breaker_half_open(store &CircuitBreakerStore, item &CircuitBreakerItem) {
	unsafe {
		item.state = .half_open
		item.endpoint_state = true
		item.timer_set = false
	}
	cb_sync_endpoint_state(item)
	cb_log(store, 'debug', "Circuit breaker has been half-opened on '${item.key}' endpoint.")
	cb_broadcast(store, '$circuit-breaker.half-opened', item, map[string]Dyn{})
	cb_metric(store, moleculer_circuit_breaker_opened_active, 0, item)
	cb_metric(store, moleculer_circuit_breaker_half_opened_active, 1, item)
}

// circuit_breaker_half_open_wait — первый запрос после half-open; следующий
// переход в half-open произойдёт через `half_open_time` (anti-stick).
pub fn circuit_breaker_half_open_wait(store &CircuitBreakerStore, item &CircuitBreakerItem) {
	now := item.now_ms()
	unsafe {
		item.state = .half_open_wait
		item.endpoint_state = false
		item.half_open_at = now + item.opts.half_open_time
		item.timer_set = true
	}
	cb_sync_endpoint_state(item)
}

// circuit_breaker_close — закрыть предохранитель и обнулить окно.
pub fn circuit_breaker_close(store &CircuitBreakerStore, item &CircuitBreakerItem) {
	unsafe {
		item.state = .close
		item.endpoint_state = true
		item.failures = 0
		item.count = 0
		item.successes = 0
		item.timer_set = false
	}
	cb_sync_endpoint_state(item)
	cb_log(store, 'debug', "Circuit breaker has been closed on '${item.key}' endpoint.")
	cb_broadcast(store, '$circuit-breaker.closed', item, map[string]Dyn{})
	cb_metric(store, moleculer_circuit_breaker_opened_active, 0, item)
	cb_metric(store, moleculer_circuit_breaker_half_opened_active, 0, item)
}

// circuit_breaker_failure — учесть сбой в окне и проверить порог.
pub fn circuit_breaker_failure(store &CircuitBreakerStore, item &CircuitBreakerItem, err IError) {
	unsafe {
		item.count++
		item.failures++
		item.total_failures++
	}
	cb_log(store, 'debug', "Circuit breaker failure on '${item.key}' endpoint: ${err.msg()}")
	circuit_breaker_check_threshold(store, item)
}

// circuit_breaker_success — учесть успех; из half_open_wait закрывает
// предохранитель, иначе просто проверяет порог (как в JS).
pub fn circuit_breaker_success(store &CircuitBreakerStore, item &CircuitBreakerItem) {
	unsafe {
		item.count++
		item.successes++
	}
	if item.state == .half_open_wait {
		circuit_breaker_close(store, item)
	} else {
		circuit_breaker_check_threshold(store, item)
	}
}

// circuit_breaker_check_threshold — `count >= minRequestCount && rate >= threshold`.
pub fn circuit_breaker_check_threshold(store &CircuitBreakerStore, item &CircuitBreakerItem) {
	if item.count >= item.opts.min_request_count {
		if item.rate() >= item.opts.threshold {
			circuit_breaker_trip(store, item)
		}
	}
}

// ── хранилище состояний ────────────────────────────────────────────────────

// CircuitBreakerStore — аналог `const store = new Map()` из JS плюс таймер окна.
@[heap]
pub struct CircuitBreakerStore {
pub mut:
	items   map[string]&CircuitBreakerItem
	clock   ?MwClock
	metrics ?CircuitBreakerMetricsFn
	events  ?CircuitBreakerEventFn
	logger  ?MwLogger
	// window_time — период сброса окна в мс.
	window_time i64 = 60000
	last_reset  i64
}

// new_circuit_breaker_store — хранилище с системными часами.
pub fn new_circuit_breaker_store() &CircuitBreakerStore {
	mut s := &CircuitBreakerStore{
		items: map[string]&CircuitBreakerItem{}
	}
	s.last_reset = s.now_ms()
	return s
}

// new_circuit_breaker_store_with_clock — хранилище с подменяемыми часами.
pub fn new_circuit_breaker_store_with_clock(clock MwClock) &CircuitBreakerStore {
	mut s := &CircuitBreakerStore{
		items: map[string]&CircuitBreakerItem{}
		clock: clock
	}
	s.last_reset = clock()
	return s
}

pub fn (s &CircuitBreakerStore) set_clock(clock MwClock) {
	unsafe {
		s.clock = clock
	}
	for _, item in s.items {
		unsafe {
			item.clock = clock
		}
	}
}

pub fn (s &CircuitBreakerStore) set_metrics(metrics CircuitBreakerMetricsFn) {
	unsafe {
		s.metrics = metrics
	}
}

pub fn (s &CircuitBreakerStore) set_events(events CircuitBreakerEventFn) {
	unsafe {
		s.events = events
	}
}

pub fn (s &CircuitBreakerStore) set_window_time(ms i64) {
	unsafe {
		s.window_time = ms
	}
}

pub fn (s &CircuitBreakerStore) set_logger(logger MwLogger) {
	unsafe {
		s.logger = logger
	}
}

pub fn (s &CircuitBreakerStore) now_ms() i64 {
	if c := s.clock {
		return c()
	}
	return time.now().unix_milli()
}

// get_or_create — JS `getEpState`: вернуть состояние endpoint'а, создав его.
pub fn (s &CircuitBreakerStore) get_or_create(key string, action_name string, service_name string, node_id string, opts CircuitBreakerOptions) &CircuitBreakerItem {
	if it := s.items[key] {
		return it
	}
	item := &CircuitBreakerItem{
		key:          key
		action_name:  action_name
		service_name: service_name
		node_id:      node_id
		opts:         opts
		endpoint:     Dyn('')
		clock:        s.clock
	}
	unsafe {
		s.items[key] = item
	}
	return item
}

// item — состояние по ключу, если есть.
pub fn (s &CircuitBreakerStore) item(key string) ?&CircuitBreakerItem {
	if it := s.items[key] {
		return it
	}
	return none
}

pub fn (s &CircuitBreakerStore) count() int {
	return s.items.len
}

pub fn (s &CircuitBreakerStore) keys() []string {
	mut out := []string{}
	for k, _ in s.items {
		out << k
	}
	return out
}

pub fn (s &CircuitBreakerStore) remove(key string) bool {
	if key in s.items {
		unsafe {
			s.items.delete(key)
		}
		return true
	}
	return false
}

pub fn (s &CircuitBreakerStore) clear() int {
	n := s.items.len
	unsafe {
		s.items = map[string]&CircuitBreakerItem{}
	}
	return n
}

// reset_window — JS `resetStore`: неиспользованные состояния удаляются,
// использованные обнуляют окно.
pub fn (s &CircuitBreakerStore) reset_window(now i64) int {
	mut drop := []string{}
	for key, item in s.items {
		if item.count == 0 {
			drop << key
		} else {
			unsafe {
				item.count = 0
				item.failures = 0
				item.successes = 0
			}
		}
	}
	for key in drop {
		unsafe {
			s.items.delete(key)
		}
	}
	unsafe {
		s.last_reset = now
	}
	cb_log(s, 'debug', 'Reset circuit-breaker endpoint states...')
	return drop.len
}

// reset_store — сброс окна по текущим часам (JS `resetStore`).
pub fn (s &CircuitBreakerStore) reset_store() int {
	return s.reset_window(s.now_ms())
}

// poll — замена `setInterval(resetStore, windowTime)` и `setTimeout(halfOpen,
// halfOpenTime)`: сбрасывает окно по расписанию и разрешает отложенные
// переходы. Возвращает число выполненных переходов/сбросов.
pub fn (s &CircuitBreakerStore) poll(now i64) int {
	mut done := 0
	if s.window_time > 0 {
		if now - s.last_reset >= s.window_time {
			s.reset_window(now)
			done++
		}
	}
	keys := s.keys()
	for key in keys {
		if it := s.items[key] {
			if it.timer_set && (it.state == .open || it.state == .half_open_wait) && now >= it.half_open_at {
				circuit_breaker_half_open(s, it)
				done++
			}
		}
	}
	return done
}

// stop — JS `stopped()`: очистить хранилище (таймеров в V нет).
pub fn (s &CircuitBreakerStore) stop() {
	s.clear()
}

// ── предикат ошибки ────────────────────────────────────────────────────────

fn cb_error_type(err IError) string {
	if err is MoleculerError {
		return err.typ
	}
	return ''
}

// circuit_breaker_should_count — предикат «ошибка считается сбоем».
// Приоритет: пользовательский `check`; иначе таймаут/отказ учитываются по
// флагам `failure_on_timeout`/`failure_on_reject`; остальное — по коду >= 500.
pub fn circuit_breaker_should_count(opts CircuitBreakerOptions, err IError) bool {
	if check := opts.check {
		return check(err)
	}
	typ := cb_error_type(err)
	if typ == 'REQUEST_TIMEOUT' {
		return opts.failure_on_timeout
	}
	if typ == 'REQUEST_REJECTED' {
		return opts.failure_on_reject
	}
	return err.code() >= 500
}

// circuit_breaker_is_local_error — JS `!err.nodeID || err.nodeID == ctx.nodeID`:
// чужие ошибки (с другого узла) счётчик не портят.
fn circuit_breaker_is_local_error(err IError, ctx_node_id string) bool {
	if err is MoleculerError {
		if err.node_id == '' {
			return true
		}
		return err.node_id == ctx_node_id
	}
	return true
}

// ── обёртка действия ───────────────────────────────────────────────────────

fn cb_target_name(action Dyn) string {
	if action is string {
		return action
	}
	m := as_map(action)
	if v := m['name'] {
		return as_string(v)
	}
	return ''
}

fn cb_target_service_name(action Dyn) string {
	m := as_map(action)
	if v := m['service'] {
		if v is string {
			return v
		}
		svc := as_map(v)
		if n := svc['fullName'] {
			return as_string(n)
		}
		if n := svc['name'] {
			return as_string(n)
		}
	}
	if v := m['serviceName'] {
		return as_string(v)
	}
	return ''
}

fn cb_ctx_endpoint_dyn(ctx &Context) Dyn {
	if ctx == unsafe { nil } {
		return Dyn('')
	}
	ep := ctx.endpoint or { return Dyn('') }
	return ep
}

fn cb_ctx_endpoint_name(ctx &Context) string {
	ep := cb_ctx_endpoint_dyn(ctx)
	if ep is string {
		return ep
	}
	m := as_map(ep)
	if v := m['name'] {
		return as_string(v)
	}
	return ''
}

fn cb_ctx_endpoint_id(ctx &Context) string {
	ep := cb_ctx_endpoint_dyn(ctx)
	if ep is string {
		return ''
	}
	m := as_map(ep)
	if v := m['id'] {
		return as_string(v)
	}
	return ''
}

fn cb_ctx_node_id(ctx &Context) string {
	if ctx == unsafe { nil } {
		return ''
	}
	return ctx.node_id
}

// circuit_breaker_ctx_target_name — ключ состояния для контекста.
pub fn circuit_breaker_ctx_target_name(ctx &Context) string {
	if ctx == unsafe { nil } {
		return ''
	}
	ep := cb_ctx_endpoint_name(ctx)
	if ep != '' {
		return ep
	}
	action := ctx.action or { return '' }
	return cb_target_name(action)
}

// circuit_breaker_wrap — JS `wrapCBMiddleware`.
pub fn circuit_breaker_wrap(m &CircuitBreakerMiddleware, handler ActionHandler, action Dyn) ActionHandler {
	opts := circuit_breaker_merge_options(m.opts, action)
	if !opts.enabled {
		return handler
	}
	return fn [m, handler, action] (ctx &Context) !AnyValue {
		cur := circuit_breaker_merge_options(m.opts, action)
		store := m.store
		name := cb_target_name(action)
		service := cb_target_service_name(action)
		ep_name := cb_ctx_endpoint_name(ctx)
		mut key := 'anonymous'
		if ep_name != '' {
			key = ep_name
		} else if name != '' {
			key = name
		}
		mut node_id := cb_ctx_endpoint_id(ctx)
		if node_id == '' {
			node_id = cb_ctx_node_id(ctx)
		}
		item := store.get_or_create(key, name, service, node_id, cur)
		unsafe {
			item.endpoint = cb_ctx_endpoint_dyn(ctx)
			item.total_requests++
		}
		if item.state == .open && cur.reject_when_open {
			return IError(circuit_breaker_open_error(service, name, node_id))
		}
		// JS: первый вызов в half-open переводит в half-open-wait.
		if item.state == .half_open {
			item.half_open_wait(store)
		}
		if res := handler(ctx) {
			item.success(store)
			return res
		} else {
			if circuit_breaker_should_count(cur, err) {
				if circuit_breaker_is_local_error(err, cb_ctx_node_id(ctx)) {
					item.failure(store, err)
				}
			}
			return err
		}
	}
}

// ── middleware ─────────────────────────────────────────────────────────────

// CircuitBreakerMiddleware — JS `CircuitBreakerMiddleware`.
pub struct CircuitBreakerMiddleware {
pub mut:
	opts  CircuitBreakerOptions
	store &CircuitBreakerStore = unsafe { nil }
}

pub fn new_circuit_breaker_middleware(opts CircuitBreakerOptions) &CircuitBreakerMiddleware {
	return new_circuit_breaker_middleware_with_store(new_circuit_breaker_store(), opts)
}

pub fn new_circuit_breaker_middleware_with_store(store &CircuitBreakerStore, opts CircuitBreakerOptions) &CircuitBreakerMiddleware {
	mut m := &CircuitBreakerMiddleware{
		opts:  opts
		store: store
	}
	if opts.window_time > 0 {
		unsafe {
			m.store.window_time = opts.window_time
		}
	}
	return m
}

pub fn (m &CircuitBreakerMiddleware) store_ref() &CircuitBreakerStore {
	return m.store
}

// wrap_action — JS `localAction`.
pub fn (m &CircuitBreakerMiddleware) wrap_action(handler ActionHandler, action Dyn) ActionHandler {
	return circuit_breaker_wrap(m, handler, action)
}

// wrap_remote_action — JS `remoteAction`.
pub fn (m &CircuitBreakerMiddleware) wrap_remote_action(handler ActionHandler, action Dyn) ActionHandler {
	return circuit_breaker_wrap(m, handler, action)
}

// stopped — JS `stopped()`.
pub fn (m &CircuitBreakerMiddleware) stopped() {
	m.store.stop()
}

pub fn (m &CircuitBreakerMiddleware) middleware() Middleware {
	return Middleware{
		name:         'CircuitBreaker'
		local_action: fn [m] (handler ActionHandler, action Dyn) ActionHandler {
			return m.wrap_action(handler, action)
		}
		remote_action: fn [m] (handler ActionHandler, action Dyn) ActionHandler {
			return m.wrap_remote_action(handler, action)
		}
	}
}

pub fn circuit_breaker_middleware() Middleware {
	return new_circuit_breaker_middleware(CircuitBreakerOptions{}).middleware()
}

pub fn circuit_breaker_middleware_with_options(opts CircuitBreakerOptions) Middleware {
	return new_circuit_breaker_middleware(opts).middleware()
}

pub fn circuit_breaker_middleware_with_store(store &CircuitBreakerStore, opts CircuitBreakerOptions) Middleware {
	return new_circuit_breaker_middleware_with_store(store, opts).middleware()
}

// str — обязателен: без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn (взрыв памяти компилятора).
fn (x &CircuitBreakerItem) str() string {
	return 'CircuitBreakerItem'
}
