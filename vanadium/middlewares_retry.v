module vanadium

// Порт `src/middlewares/retry.js` (101 строка).
//
// JS-фабрика возвращает middleware `{ name: "Retry", localAction,
// remoteAction }`. Если `retryPolicy.enabled` (опции брокера, поверх них —
// `action.retryPolicy`), вызов оборачивается: при ошибке, которую пропускает
// `opts.check(err)` (по умолчанию `err.retryable`), инкрементируется метрика
// `moleculer.request.retry.attempts.total` и, пока `_retryAttempts <
// retries`, вызов повторяется через
// `min(delay * factor^(attempt-1), maxDelay)` мс. Повтор идёт с копией
// контекста (`ctx.copy()`), в которую переносится счётчик попыток; для
// `visibility: "private"` в JS вызывается действие сервиса напрямую, иначе —
// `broker.call`. Удалённые вызовы не повторяются на исполнителе: если
// `ctx.nodeID != broker.nodeID && ctx.endpoint.local`, ошибка возвращается
// как есть (повтор делает вызывающий узел, т.к. хук `remoteAction` обёрнут
// тем же middleware).
//
// В V нет `Promise`/`setTimeout`, поэтому:
//   * повтор — рекурсивный вызов `retry_run` (эквивалент цепочки
//     `Promise.delay().then(() => broker.call(...))`);
//   * «ожидание» — хук `sleeper` (по умолчанию `time.sleep`, в тестах —
//     записывающий); JS ждёт настоящим таймером;
//   * `broker.call`/прямой вызов действия заменены хуком `call_hook`: брокер в
//     V ещё не портирован. Если хук не задан, повторяется обёрнутый
//     `handler` с копией контекста (это ближайший синхронный эквивалент;
//     отличие — не перезапускается вся цепочка middleware, см. ОТЛИЧИЯ);
//   * лог/метрики — опциональные хуки `logger`/`metrics`.
//
// ОТЛИЧИЯ от JS:
//   * `this.options.retryPolicy` (в JS фактически опции брокера) — поле
//     `policy`, по умолчанию `retry_default_policy()`;
//   * `ctx._retryAttempts` — `ctx.options.retry_count` (поле `CallingOptions`);
//   * трассировка (`ctx.span.setError/addTags/finishSpan`) не портирована —
//     трейсинг в V ещё не готов (см. TODO(port));
//   * `broker.metrics.register` из `created()` не вызывается (нет реестра
//     метрик): описание отдаёт `retry_metric_registration()`, `created()`
//     только помечает регистрацию;
//   * `check` из `action.retryPolicy` не поддерживается (в Dyn нельзя хранить
//     функцию) — используется `policy.check` middleware.
//
// РАСШИРЕНИЯ ПОРТА (в reference `retry.js` их нет — см. заголовок отчёта):
//   * `RetryPolicyKind` + `retry_policy_delay()`: `fixed`, `linear`,
//     `exponential` (и `open` = без задержки). В этой версии MoleculerJS
//     политик нет: задержка всегда `delay * factor^(attempt-1)`, что
//     соответствует `.exponential`;
//   * `retry_attempts_from_error()`/`retry_delay_from_error()` — читают
//     `retryAttempts`/`retries`/`retryDelay` из `err.data` (в reference таких
//     функций нет).
//
// TODO(port): `broker.call` и прямой вызов private-действия (хук `call_hook`
// заполнит брокер); `broker.Promise.delay` (сейчас `sleeper`);
// `ctx.finishSpan`/`span.addTags`; регистрация метрики в реестре.

import math
import time

// RetryCheckHook — `opts.check(err)`: повторять ли вызов.
pub type RetryCheckHook = fn (err IError) bool

// RetryLogHook — логгер middleware (JS: `broker.logger.warn(message, meta)`).
pub type RetryLogHook = fn (message string, meta map[string]Dyn)

// RetryMetricsHook — инкремент счётчика (JS: `broker.metrics.increment`).
pub type RetryMetricsHook = fn (name string, labels map[string]Dyn, value f64)

// RetrySleeper — ожидание перед повтором (JS: `broker.Promise.delay(ms)`).
pub type RetrySleeper = fn (delay_ms i64)

// RetryCallHook — повторный вызов действия (JS: `broker.call` или прямой
// вызов private-действия). Если не задан, повторяется обёрнутый обработчик.
pub type RetryCallHook = fn (action_name string, params Dyn, ctx &Context) !AnyValue

// RetryPolicyKind — вид политики задержки (расширение порта; в reference
// задержка всегда экспоненциальная).
pub enum RetryPolicyKind {
	open // без задержки
	fixed // delay
	linear // delay * attempt
	exponential // delay * factor^(attempt-1)
}

// RetryPolicy — `retryPolicy` брокера/действия (JS: service-broker.js:72).
pub struct RetryPolicy {
pub mut:
	enabled   bool
	retries   int = 5
	delay     i64 = 100
	max_delay i64 = 1000
	factor    f64 = 2.0
	check     ?RetryCheckHook
}

// retry_default_policy — значения `retryPolicy` из `service-broker.js`
// (`enabled: false, retries: 5, delay: 100, maxDelay: 1000, factor: 2`).
pub fn retry_default_policy() RetryPolicy {
	return RetryPolicy{
		enabled:   false
		retries:   5
		delay:     100
		max_delay: 1000
		factor:    2.0
	}
}

// retry_default_check — `check: err => err && !!err.retryable`.
pub fn retry_default_check(err IError) bool {
	if err is MoleculerError {
		return err.retryable
	}
	return false
}

// retry_policy_kind — разбор имени политики; неизвестное имя — exponential
// (поведение reference).
pub fn retry_policy_kind(name string) RetryPolicyKind {
	match name.to_lower() {
		'open' { return .open }
		'fixed' { return .fixed }
		'linear' { return .linear }
		'exponential' { return .exponential }
		else { return .exponential }
	}
}

// retry_policy_delay — задержка перед попыткой `attempt` (нумерация с 1).
pub fn retry_policy_delay(kind RetryPolicyKind, base i64, factor f64, max_delay i64, attempt int) i64 {
	attempt_n := if attempt < 1 { 1 } else { attempt }
	mut delay := base
	match kind {
		.open {
			delay = 0
		}
		.fixed {
			delay = base
		}
		.linear {
			delay = base * i64(attempt_n)
		}
		.exponential {
			delay = i64(f64(base) * math.pow(factor, f64(attempt_n - 1)))
		}
	}
	if max_delay > 0 && delay > max_delay {
		return max_delay
	}
	return delay
}

// retry_attempts_from_error — число попыток из ошибки (`err.data.retryAttempts`,
// `err.data.retries`). Расширение порта: в reference такой функции нет.
pub fn retry_attempts_from_error(err IError) int {
	if err is MoleculerError {
		for key in ['retryAttempts', 'retry_attempts', 'retries'] {
			if raw := err.data[key] {
				n := as_int(raw)
				if n > 0 {
					return n
				}
			}
		}
	}
	return 0
}

// retry_delay_from_error — задержка из ошибки (`err.data.retryDelay`) либо
// расчёт по числу попыток. Расширение порта: в reference такой функции нет.
pub fn retry_delay_from_error(err IError, policy RetryPolicy) i64 {
	if err is MoleculerError {
		for key in ['retryDelay', 'retry_delay'] {
			if raw := err.data[key] {
				d := i64(as_int(raw))
				if d > 0 {
					if policy.max_delay > 0 && d > policy.max_delay {
						return policy.max_delay
					}
					return d
				}
			}
		}
	}
	attempts := retry_attempts_from_error(err)
	if attempts <= 0 {
		return policy.delay
	}
	return retry_policy_delay(.exponential, policy.delay, policy.factor, policy.max_delay, attempts)
}

// retry_endpoint_local — `ctx.endpoint.local`; пока реестр не портирован,
// endpoint — Dyn-карта.
fn retry_endpoint_local(ep ?Dyn) bool {
	e := ep or { return true }
	if is_map(e) {
		if raw := as_map(e)['local'] {
			return as_bool(raw)
		}
	}
	return false
}

// retry_action_policy — `Object.assign({}, brokerPolicy, action.retryPolicy)`.
pub fn retry_action_policy(action Dyn, base RetryPolicy) RetryPolicy {
	mut policy := base
	if !is_map(action) {
		return policy
	}
	m := as_map(action)
	raw_policy := m['retryPolicy'] or { m['retry_policy'] or { return policy } }
	if !is_map(raw_policy) {
		return policy
	}
	p := as_map(raw_policy)
	if raw := p['enabled'] {
		policy.enabled = as_bool(raw)
	}
	if raw := p['retries'] {
		policy.retries = as_int(raw)
	}
	if raw := p['delay'] {
		policy.delay = i64(as_int(raw))
	}
	if raw := p['maxDelay'] {
		policy.max_delay = i64(as_int(raw))
	} else if raw := p['max_delay'] {
		policy.max_delay = i64(as_int(raw))
	}
	if raw := p['factor'] {
		policy.factor = as_f64(raw)
	}
	return policy
}

// RetryMiddleware — состояние middleware `Retry`.
@[heap]
pub struct RetryMiddleware {
pub mut:
	name           string = 'Retry'
	policy         RetryPolicy
	broker_node_id string // JS: broker.nodeID
	logger         ?RetryLogHook
	metrics        ?RetryMetricsHook
	sleeper        ?RetrySleeper
	call_hook      ?RetryCallHook
mut:
	registered    bool
	retried_total int
}

// RetryMiddlewareOptions — опции middleware (в JS берутся у брокера).
pub struct RetryMiddlewareOptions {
pub mut:
	policy         RetryPolicy
	broker_node_id string
	logger         ?RetryLogHook
	metrics        ?RetryMetricsHook
	sleeper        ?RetrySleeper
	call_hook      ?RetryCallHook
}

// new_retry_middleware — состояние middleware с опциями.
pub fn new_retry_middleware(opts RetryMiddlewareOptions) &RetryMiddleware {
	return &RetryMiddleware{
		policy:         opts.policy
		broker_node_id: opts.broker_node_id
		logger:         opts.logger
		metrics:        opts.metrics
		sleeper:        opts.sleeper
		call_hook:      opts.call_hook
	}
}

// retry_sleep_system — ожидание системным таймером (JS:
// `broker.Promise.delay(ms)`).
pub fn retry_sleep_system(delay_ms i64) {
	if delay_ms > 0 {
		time.sleep(delay_ms * time.millisecond)
	}
}

// retry_metric_registration — описание метрики из `created()`.
pub fn retry_metric_registration() MetricBaseOptions {
	mut labels := []string{}
	labels << 'service'
	labels << 'action'
	return MetricBaseOptions{
		typ:         'counter'
		name:        moleculer_request_retry_attempts_total
		description: 'Number of retries'
		label_names: labels
	}
}

// registration — была ли метрика зарегистрирована (`created()`).
pub fn (m &RetryMiddleware) registration() bool {
	return m.registered
}

// retried — сколько повторов сделано (для тестов/диагностики).
pub fn (m &RetryMiddleware) retried() int {
	return m.retried_total
}

// retry_attempts — `typeof ctx.options.retries === "number" ? ... : opts.retries`.
fn retry_attempts(ctx &Context, policy RetryPolicy) int {
	if retries := ctx.options.retries {
		return retries
	}
	return policy.retries
}

// retry_skip_remote — JS: `ctx.nodeID != broker.nodeID && ctx.endpoint.local`.
fn retry_skip_remote(m &RetryMiddleware, ctx &Context) bool {
	if m.broker_node_id == '' || ctx.node_id == m.broker_node_id {
		return false
	}
	return retry_endpoint_local(ctx.endpoint)
}

// retry_should_retry — `opts.check(err)`, по умолчанию `err.retryable`.
fn retry_should_retry(policy RetryPolicy, err IError) bool {
	if check := policy.check {
		return check(err)
	}
	return retry_default_check(err)
}

// retry_report_attempt — метрика и счётчик попыток (JS:
// `metrics.increment(...)` до проверки лимита).
fn retry_report_attempt(m &RetryMiddleware, action Dyn, ctx &Context) {
	_ = ctx
	unsafe {
		m.retried_total++
	}
	if metrics := m.metrics {
		mut labels := map[string]Dyn{}
		labels['service'] = Dyn(action_service_name(action))
		labels['action'] = Dyn(action_str(action, 'name'))
		metrics(moleculer_request_retry_attempts_total, labels, 1.0)
	}
}

// retry_report_log — предупреждение о повторе.
fn retry_report_log(m &RetryMiddleware, action Dyn, ctx &Context, attempt int, delay i64) {
	if logger := m.logger {
		mut meta := map[string]Dyn{}
		meta['requestID'] = Dyn(ctx.request_id)
		meta['attempts'] = Dyn(attempt)
		logger("Retry to call '${action_str(action, 'name')}' action after ${delay} ms...", meta)
	}
}

// retry_wait — ожидание перед повтором.
fn retry_wait(m &RetryMiddleware, delay i64) {
	if sleeper := m.sleeper {
		sleeper(delay)
		return
	}
	retry_sleep_system(delay)
}

// retry_invoke — один вызов: через `call_hook` (брокер/private-действие) или
// напрямую обёрнутый обработчик.
fn retry_invoke(m &RetryMiddleware, handler ActionHandler, action Dyn, ctx &Context) !AnyValue {
	if hook := m.call_hook {
		return hook(action_str(action, 'name'), ctx.params, ctx)
	}
	return handler(ctx)
}

// retry_local_action — хук `localAction` (JS: `wrapRetryMiddleware`).
pub fn retry_local_action(m &RetryMiddleware, next ActionHandler, action Dyn) ActionHandler {
	policy := retry_action_policy(action, m.policy)
	if !policy.enabled {
		return next
	}
	return fn [m, next, action, policy] (ctx &Context) !AnyValue {
		attempt := ctx.options.retry_count
		return retry_run_with_policy(m, policy, next, action, ctx, attempt)!
	}
}

// retry_run_with_policy — `retry_run` с политикой, слитой с `action.retryPolicy`.
fn retry_run_with_policy(m &RetryMiddleware, policy RetryPolicy, handler ActionHandler, action Dyn, ctx &Context, attempt int) !AnyValue {
	res := retry_invoke(m, handler, action, ctx) or {
		caught := err
		if retry_skip_remote(m, ctx) {
			return caught
		}
		if !retry_should_retry(policy, caught) {
			return caught
		}
		retry_report_attempt(m, action, ctx)
		attempts := retry_attempts(ctx, policy)
		if attempt >= attempts {
			return caught
		}
		next_attempt := attempt + 1
		delay := retry_policy_delay(.exponential, policy.delay, policy.factor, policy.max_delay, next_attempt)
		retry_report_log(m, action, ctx, next_attempt, delay)
		retry_wait(m, delay)
		mut new_ctx := ctx.copy(none)
		unsafe {
			new_ctx.options.retry_count = next_attempt
		}
		return retry_run_with_policy(m, policy, handler, action, &new_ctx, next_attempt)
	}
	return res
}

// retry_remote_action — хук `remoteAction`; в JS это тот же
// `wrapRetryMiddleware`.
pub fn retry_remote_action(m &RetryMiddleware, next ActionHandler, action Dyn) ActionHandler {
	return retry_local_action(m, next, action)
}

// retry_mark_registered — `created()` в JS регистрирует метрику; реестра в V
// нет, поэтому хук только помечает регистрацию.
fn retry_mark_registered(state &RetryMiddleware) {
	unsafe {
		state.registered = true
	}
}

// retry_middleware_with_options — фабрика middleware с опциями
// (JS: `RetryMiddleware(broker)`).
pub fn retry_middleware_with_options(opts RetryMiddlewareOptions) Middleware {
	state := new_retry_middleware(opts)
	return retry_middleware_from(state)
}

// retry_middleware_from — middleware поверх готового состояния.
pub fn retry_middleware_from(state &RetryMiddleware) Middleware {
	return Middleware{
		name:          'Retry'
		local_action:  fn [state] (handler ActionHandler, action Dyn) ActionHandler {
			return retry_local_action(state, handler, action)
		}
		remote_action: fn [state] (handler ActionHandler, action Dyn) ActionHandler {
			return retry_local_action(state, handler, action)
		}
		created:       fn [state] (arg Dyn) ! {
			retry_mark_registered(state)
		}
	}
}

// retry_middleware — фабрика по умолчанию: `enabled: false`, поэтому вызовы
// не оборачиваются (как в MoleculerJS без настройки `retryPolicy`).
pub fn retry_middleware() Middleware {
	return retry_middleware_with_options(RetryMiddlewareOptions{
		policy: retry_default_policy()
	})
}
