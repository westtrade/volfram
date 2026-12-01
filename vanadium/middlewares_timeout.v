module vanadium

// Порт `src/middlewares/timeout.js` (80 строк).
//
// JS-фабрика возвращает middleware `{ name: "Timeout", localAction,
// remoteAction }`:
//   * если у действия задан `action.timeout` и в `ctx.options.timeout` ещё
//     ничего нет — уровень вызова получает этот таймаут (иначе остаётся
//     `broker.options.requestTimeout`, т.е. значение брокера по умолчанию);
//   * при `timeout > 0` вызов гоняется с таймером (`Promise.race`): если
//     таймер сработал раньше — `RequestTimeoutError` с данными
//     `{action, nodeID}`, метрика `moleculer.request.timeout.total` и
//     предупреждение в лог; ошибка `TimeoutError` из внутренних слоёв тоже
//     превращается в `RequestTimeoutError`;
//   * при `timeout <= 0` таймер не заводится (вызов не ограничен).
//
// В V нет `Promise.race` и `setTimeout`, поэтому:
//   * состояние вызова — `TimeoutDeadline` в `@[heap]`-структуре
//     `TimeoutMiddleware`; дедлайн считается по подменяемым часам `clock`
//     (по умолчанию системные, как в JS);
//   * «срабатывание таймера» делает `poll(now)`: он помечает просроченные
//     вызовы и возвращает их (их обрабатывает тикер брокера/транспорта);
//   * обёрнутый вызов после возврата обработчика проверяет, не был ли его
//     дедлайн помечен просроченным, и в этом случае возвращает
//     `RequestTimeoutError` — это эквивалент `Promise.race`, где таймер
//     выиграл;
//   * лог и метрики передаются хуками (`logger`, `metrics`): брокер в V ещё
//     не портирован, а `MetricsMiddlewareAPI` требует реестра. Оба хука
//     опциональны.
//
// ОТЛИЧИЯ от JS:
//   * `ctx.startHrTime` хранится как миллисекунды (`start_hr_time`), а не
//     `process.hrtime()` (наносекунды): часы `MwClock` миллисекундные;
//   * `broker.metrics.increment` заменён хуком `metrics` (вызывается только
//     при истечении);
//   * `broker.metrics.register` из `created()` не вызывается: в V нет реестра
//     метрик; описание метрики отдаёт `timeout_metric_registration()`, а
//     `created()` только помечает регистрацию (`registration()`);
//   * стримовый `ctx.params.emit("moleculer-timeout-middleware")` не портирован
//     (в V нет Node-стримов) — см. TODO(port);
//   * `broker.options.requestTimeout` передаётся в `default_timeout` (в JS —
//     `broker.options.requestTimeout`); значение по умолчанию в MoleculerJS —
//     0 (без таймаута), здесь тоже 0.
//
// TODO(port): `broker.options.requestTimeout` из `ServiceBroker` (сейчас —
// поле опций); тикер, вызывающий `poll(now)`; `ctx.params`-стримы;
// регистрация метрики в реестре (`broker.isMetricsEnabled()`).

import time

// TimeoutLogHook — логгер middleware (JS: `broker.logger.warn(message, meta)`).
pub type TimeoutLogHook = fn (message string, meta map[string]Dyn)

// TimeoutMetricsHook — инкремент счётчика (JS: `broker.metrics.increment`).
pub type TimeoutMetricsHook = fn (name string, labels map[string]Dyn, value f64)

// TimeoutDeadline — один вызов с таймаутом (JS: элемент `Promise.race`).
pub struct TimeoutDeadline {
pub mut:
	key      int // внутренний идентификатор вызова
	ctx_id   string
	action   string
	service  string
	node_id  string
	timeout  i64 // мс
	deadline i64 // мс, абсолютный момент истечения
	expired  bool // дедлайн помечен просроченным (poll/ручное истечение)
	reported bool // уже отдан в `poll`
}

// TimeoutMiddleware — состояние middleware `Timeout` (JS: замыкания
// `wrapTimeoutMiddleware` вокруг каждого вызова).
@[heap]
pub struct TimeoutMiddleware {
pub mut:
	name            string = 'Timeout'
	default_timeout i64 // JS: broker.options.requestTimeout
	clock           ?MwClock
	logger          ?TimeoutLogHook
	metrics         ?TimeoutMetricsHook
mut:
	next_key   int
	deadlines  []TimeoutDeadline
	registered bool
}

// TimeoutMiddlewareOptions — всё, что в JS берётся у брокера, плюс хуки.
pub struct TimeoutMiddlewareOptions {
pub mut:
	default_timeout i64 // JS: broker.options.requestTimeout
	clock           ?MwClock
	logger          ?TimeoutLogHook
	metrics         ?TimeoutMetricsHook
}

// new_timeout_middleware — состояние middleware с опциями.
pub fn new_timeout_middleware(opts TimeoutMiddlewareOptions) &TimeoutMiddleware {
	return &TimeoutMiddleware{
		default_timeout: opts.default_timeout
		clock:           opts.clock
		logger:          opts.logger
		metrics:         opts.metrics
	}
}

// new_timeout_middleware_with_clock — то же, но часы передаются отдельным
// аргументом (детерминированные тесты; в JS таймер всегда системный).
// Часы передаются параметром, а не присваиванием в поле: V 0.5.2 генерирует
// битый C, если опциональное fn-поле получает method value внутри функции с
// `assert` (см. `new_debounce_handler_with_clock`).
pub fn new_timeout_middleware_with_clock(opts TimeoutMiddlewareOptions, clock MwClock) &TimeoutMiddleware {
	return &TimeoutMiddleware{
		default_timeout: opts.default_timeout
		clock:           clock
		logger:          opts.logger
		metrics:         opts.metrics
	}
}

// now_ms — текущее время: подменённые часы либо системные.
fn (m &TimeoutMiddleware) now_ms() i64 {
	if c := m.clock {
		return c()
	}
	return time.now().unix_milli()
}

// begin — регистрирует вызов с таймаутом `timeout` мс, возвращает ключ.
fn (m &TimeoutMiddleware) begin(ctx &Context, action Dyn, timeout i64) int {
	now := m.now_ms()
	key := m.next_key
	service := action_service_name(action)
	// `unsafe`: в тестовом режиме V 0.5.2 считает `&T`-параметр
	// неизменяемым и запрещает присваивание полям, хотя объект живёт в куче.
	unsafe {
		m.next_key++
		m.deadlines << TimeoutDeadline{
			key:      key
			ctx_id:   ctx.id
			action:   action_str(action, 'name')
			service:  service
			node_id:  ctx.node_id
			timeout:  timeout
			deadline: now + timeout
		}
	}
	return key
}

// finish — снимает вызов с учёта; true, если его дедлайн уже истёк.
//
// Срок проверяется по часам и здесь, а не только в `poll()`: в JS побеждает
// тот, кто завершился первым в `Promise.race`, поэтому обработчик, который
// закончил работу уже после дедлайна, обязан вернуть `RequestTimeoutError`
// (тика брокера в этот момент может не быть).
pub fn (m &TimeoutMiddleware) finish(key int) bool {
	mut expired := false
	now := m.now_ms()
	mut kept := []TimeoutDeadline{}
	for i, d in m.deadlines {
		if d.key == key {
			expired = d.expired || now >= d.deadline
			continue
		}
		kept << m.deadlines[i]
	}
	unsafe {
		m.deadlines = kept
	}
	return expired
}

// poll — «тик таймера»: помечает просроченные вызовы и возвращает их.
// Повторно один и тот же вызов не отдаётся (`reported`). Тикер брокера
// должен вызвать `poll(now)` и обработать каждый элемент (например,
// завершить вызов `RequestTimeoutError`); сам middleware ошибку не бросает,
// потому что вызов уже выполняется синхронно в другом месте.
pub fn (m &TimeoutMiddleware) poll(now i64) []TimeoutDeadline {
	mut out := []TimeoutDeadline{}
	for i, d in m.deadlines {
		if !d.expired && now >= d.deadline {
			unsafe {
				m.deadlines[i].expired = true
				m.deadlines[i].reported = true
			}
			mut snap := d
			snap.expired = true
			snap.reported = true
			out << snap
		}
	}
	return out
}

// pending — число вызовов с активным таймером.
pub fn (m &TimeoutMiddleware) pending() int {
	return m.deadlines.len
}

// expired_count — число просроченных вызовов (для тестов/диагностики).
pub fn (m &TimeoutMiddleware) expired_count() int {
	mut n := 0
	for d in m.deadlines {
		if d.expired {
			n++
		}
	}
	return n
}

// registration — была ли метрика зарегистрирована (`created()`).
pub fn (m &TimeoutMiddleware) registration() bool {
	return m.registered
}

// timeout_metric_registration — описание метрики из `created()` в JS
// (`broker.metrics.register({name, type: "counter", labelNames: [...]})`).
pub fn timeout_metric_registration() MetricBaseOptions {
	mut labels := []string{}
	labels << 'service'
	labels << 'action'
	return MetricBaseOptions{
		typ:         'counter'
		name:        moleculer_request_timeout_total
		description: 'Number of timed out requests'
		label_names: labels
	}
}

// timeout_value — таймаут вызова: `action.timeout`, иначе значение брокера.
fn timeout_value(m &TimeoutMiddleware, action Dyn, ctx &Context) i64 {
	if timeout := ctx.options.timeout {
		return timeout
	}
	if is_map(action) {
		if raw := as_map(action)['timeout'] {
			return as_int(raw)
		}
	}
	return m.default_timeout
}

// timeout_local_action — хук `localAction` (JS: `wrapTimeoutMiddleware`).
pub fn timeout_local_action(m &TimeoutMiddleware, next ActionHandler, action Dyn) ActionHandler {
	return timeout_wrap(m, next, action)
}

// timeout_remote_action — хук `remoteAction`; в JS это тот же
// `wrapTimeoutMiddleware`.
pub fn timeout_remote_action(m &TimeoutMiddleware, next ActionHandler, action Dyn) ActionHandler {
	return timeout_wrap(m, next, action)
}

// timeout_wrap — обёртка вызова с таймаутом.
fn timeout_wrap(m &TimeoutMiddleware, handler ActionHandler, action Dyn) ActionHandler {
	return fn [m, handler, action] (ctx &Context) !AnyValue {
		return timeout_call(m, handler, action, ctx)!
	}
}

// timeout_call — тело обёртки. Мутации контекста (как в JS:
// `ctx.options.timeout`, `ctx.startHrTime`) выполняются в `unsafe`: в
// тестовом режиме V 0.5.2 запрещает присваивание полям `&Context`-параметра.
fn timeout_call(m &TimeoutMiddleware, handler ActionHandler, action Dyn, ctx &Context) !AnyValue {
	timeout := timeout_value(m, action, ctx)
	if ctx.options.timeout == none {
		unsafe {
			ctx.options.timeout = timeout
		}
	}
	if ctx.start_hr_time == 0 {
		unsafe {
			ctx.start_hr_time = m.now_ms()
		}
	}

	// `timed` — отдельный флаг: ключ дедлайна 0 — валидный (первый вызов).
	mut timed := false
	mut key := 0
	if timeout > 0 {
		key = m.begin(ctx, action, timeout)
		timed = true
	}

	res := handler(ctx) or {
		caught := err
		if timed && m.finish(key) {
			report_timeout(m, ctx, action, timeout)
			return timeout_call_error(ctx, action)
		}
		// JS: `if (err instanceof TimeoutError)` → RequestTimeoutError.
		if timed && caught is MoleculerError && caught.name == 'TimeoutError' {
			report_timeout(m, ctx, action, timeout)
			return timeout_call_error(ctx, action)
		}
		return caught
	}
	if timed && m.finish(key) {
		report_timeout(m, ctx, action, timeout)
		return timeout_call_error(ctx, action)
	}
	return res
}

// timeout_call_error — `RequestTimeoutError({action, nodeID})` как в JS.
fn timeout_call_error(ctx &Context, action Dyn) IError {
	mut data := map[string]Dyn{}
	data['action'] = Dyn(action_str(action, 'name'))
	data['nodeID'] = Dyn(ctx.node_id)
	return IError(request_timeout_error(data))
}

// report_timeout — предупреждение в лог и инкремент метрики (JS: logger.warn +
// metrics.increment).
fn report_timeout(m &TimeoutMiddleware, ctx &Context, action Dyn, timeout i64) {
	name := action_str(action, 'name')
	if logger := m.logger {
		mut meta := map[string]Dyn{}
		meta['requestID'] = Dyn(ctx.request_id)
		meta['nodeID'] = Dyn(ctx.node_id)
		meta['timeout'] = Dyn(timeout)
		logger("Request '${name}' is timed out.", meta)
	}
	if metrics := m.metrics {
		mut labels := map[string]Dyn{}
		labels['service'] = Dyn(action_service_name(action))
		labels['action'] = Dyn(name)
		metrics(moleculer_request_timeout_total, labels, 1.0)
	}
}

// timeout_mark_registered — `created()` в JS регистрирует метрику; в V реестра
// метрик нет, поэтому хук только помечает регистрацию.
fn timeout_mark_registered(state &TimeoutMiddleware) {
	unsafe {
		state.registered = true
	}
}

// timeout_middleware_with_options — фабрика middleware с опциями
// (JS: `timeoutMiddleware(broker)`).
pub fn timeout_middleware_with_options(opts TimeoutMiddlewareOptions) Middleware {
	state := new_timeout_middleware(opts)
	return timeout_middleware_from(state)
}

// timeout_middleware_from — middleware поверх готового состояния (нужно,
// чтобы вызывающий мог поллить `poll`).
pub fn timeout_middleware_from(state &TimeoutMiddleware) Middleware {
	return Middleware{
		name:          'Timeout'
		local_action:  fn [state] (handler ActionHandler, action Dyn) ActionHandler {
			return timeout_wrap(state, handler, action)
		}
		remote_action: fn [state] (handler ActionHandler, action Dyn) ActionHandler {
			return timeout_wrap(state, handler, action)
		}
		created:       fn [state] (arg Dyn) ! {
			timeout_mark_registered(state)
		}
	}
}

// timeout_middleware — фабрика middleware по умолчанию (JS:
// `timeoutMiddleware(broker)` с опциями брокера по умолчанию).
pub fn timeout_middleware() Middleware {
	return timeout_middleware_with_options(TimeoutMiddlewareOptions{})
}
