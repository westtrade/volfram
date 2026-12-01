module vanadium

// Порт `src/middlewares/fallback.js` (98 строк).
//
// JS-фабрика возвращает middleware `{ name: "Fallback", localAction,
// remoteAction }`. При ошибке вызова:
//   1. если в опциях вызова задан `fallbackResponse` — логируется
//      предупреждение, инкрементируется `moleculer.request.fallback.total`
//      (метка `action`), ставится `ctx.fallbackResult = true` и возвращается
//      ответ fallback (функция `(ctx, err)` или значение);
//   2. иначе, если у действия есть `fallback` и сервис, fallback берётся из
//      `action.fallback` (строка — имя метода сервиса, иначе — функция);
//      не-функция → `MoleculerError` с текстом "The 'fallback' of '<name>'
//      action is not a Function or valid method name: <fallback>"; иначе —
//      предупреждение, метрика с метками `service`/`action`, флаг
//      `ctx.fallbackResult`, вызов `fallback.call(svc, ctx, err)`;
//   3. иначе ошибка возвращается как есть.
//
// В V нет функций в `Dyn`, поэтому:
//   * fallback-функция представляется структурой `FallbackResponse`
//     (`handler` + `value`), которую можно положить в `Dyn`;
//   * `ctx.options.fallbackResponse` — `ctx.options.fallback_res` (поле
//     `CallingOptions`); принимается и «голое» значение (строка/число/карта),
//     как JS-значение без функции;
//   * строка `action.fallback` разрешается хуком `resolver` (в JS —
//     `svc[action.fallback]`): реестр сервисов в V ещё не портирован;
//   * `ctx.fallbackResult = true` — отметка `ctx.locals['fallbackResult']`
//     (в `Context` нет отдельного поля, см. ОТЛИЧИЯ);
//   * лог/метрики — опциональные хуки.
//
// ОТЛИЧИЯ от JS:
//   * `ctx.fallbackResult` хранится в `ctx.locals['fallbackResult']`;
//   * `svc.logger.warn` заменён хуком `logger` middleware (у сервиса в V ещё
//     нет логгера);
//   * `broker.metrics.register` из `created()` не вызывается (нет реестра
//     метрик): описание отдаёт `fallback_metric_registration()`;
//   * `fallback`-массив: в reference массив не поддерживается (JS проверяет
//     `isFunction` и бросает MoleculerError). Здесь массив трактуется как
//     список кандидатов — берётся первый разрешимый (расширение порта,
//     покрывает требование «строка/функция/массив»);
//   * закомментированный в JS хук `call(next)` (строки 87–96) не портирован:
//     он завязан на `broker.call` с `fallbackResponse` в опциях.
//
// TODO(port): реестр сервисов для разрешения строкового `action.fallback`
// (`resolver` заполнит брокер); `action.visibility`/`svc.logger`;
// регистрация метрики в реестре.

// FallbackHandler — fallback-функция (JS: `fallback(ctx, err)` или
// `ctx.options.fallbackResponse(ctx, err)`).
pub type FallbackHandler = fn (ctx &Context, err IError) !AnyValue

// FallbackLogHook — логгер middleware (JS: `logger.warn(message, meta)`).
pub type FallbackLogHook = fn (message string, meta map[string]Dyn)

// FallbackMetricsHook — инкремент счётчика (JS: `broker.metrics.increment`).
pub type FallbackMetricsHook = fn (name string, labels map[string]Dyn, value f64)

// FallbackMethodResolver — разрешение строкового `action.fallback` в функцию
// (JS: `svc[action.fallback]`).
pub type FallbackMethodResolver = fn (service Dyn, method_name string) ?FallbackHandler

// FallbackResponse — ответ fallback: функция-обработчик и/или готовое
// значение. В JS это `fallbackResponse` в опциях вызова (функция или
// значение); в V функции нельзя хранить в `Dyn`, поэтому используется эта
// структура.
pub struct FallbackResponse {
pub mut:
	handler   ?FallbackHandler
	value     Dyn
	has_value bool
}

// fallback_response — ответ-fallback с готовым значением.
pub fn fallback_response(value Dyn) FallbackResponse {
	return FallbackResponse{
		value:     value
		has_value: true
	}
}

// fallback_response_fn — ответ-fallback с функцией.
pub fn fallback_response_fn(handler FallbackHandler) FallbackResponse {
	return FallbackResponse{
		handler: handler
	}
}

// FallbackMiddleware — состояние middleware `Fallback`.
@[heap]
pub struct FallbackMiddleware {
pub mut:
	name     string = 'Fallback'
	logger   ?FallbackLogHook
	metrics  ?FallbackMetricsHook
	resolver ?FallbackMethodResolver
mut:
	registered bool
	fallbacks  int
}

// FallbackMiddlewareOptions — опции middleware.
pub struct FallbackMiddlewareOptions {
pub mut:
	logger   ?FallbackLogHook
	metrics  ?FallbackMetricsHook
	resolver ?FallbackMethodResolver
}

// new_fallback_middleware — состояние middleware с опциями.
pub fn new_fallback_middleware(opts FallbackMiddlewareOptions) &FallbackMiddleware {
	return &FallbackMiddleware{
		logger:   opts.logger
		metrics:  opts.metrics
		resolver: opts.resolver
	}
}

// fallback_metric_registration — описание метрики из `created()`.
pub fn fallback_metric_registration() MetricBaseOptions {
	mut labels := []string{}
	labels << 'service'
	labels << 'action'
	return MetricBaseOptions{
		typ:         'counter'
		name:        moleculer_request_fallback_total
		description: 'Number of fallbacked requests'
		label_names: labels
	}
}

// registration — была ли метрика зарегистрирована (`created()`).
pub fn (m &FallbackMiddleware) registration() bool {
	return m.registered
}

// fallback_count — сколько раз сработал fallback (для тестов/диагностики).
pub fn (m &FallbackMiddleware) fallback_count() int {
	return m.fallbacks
}

// fallback_truthy — JS-истинность значения (`if (ctx.options.fallbackResponse)`).
fn fallback_truthy(raw Dyn) bool {
	if raw is string {
		return raw != ''
	}
	if raw is int {
		return raw != 0
	}
	if raw is i64 {
		return raw != 0
	}
	if raw is f64 {
		return raw != 0.0
	}
	if raw is bool {
		return raw
	}
	if raw is map[string]Dyn {
		return raw.len > 0
	}
	if raw is []Dyn {
		return raw.len > 0
	}
	return false
}

// fallback_response_from — `ctx.options.fallbackResponse` как
// `FallbackResponse`; none, если ответа нет (JS-«falsy» значения считаются
// отсутствующими).
fn fallback_response_from(ctx &Context) ?FallbackResponse {
	raw := ctx.options.fallback_res
	if raw is FallbackResponse {
		if raw.has_value {
			return raw
		}
		if _ := raw.handler {
			return raw
		}
		return none
	}
	if fallback_truthy(raw) {
		return FallbackResponse{
			value:     raw
			has_value: true
		}
	}
	return none
}

// fallback_mark_result — JS: `ctx.fallbackResult = true`.
fn fallback_mark_result(ctx &Context) {
	unsafe {
		ctx.locals['fallbackResult'] = Dyn(true)
	}
}

// fallback_result — был ли результат получен через fallback (JS:
// `ctx.fallbackResult`).
pub fn fallback_result(ctx &Context) bool {
	if raw := ctx.locals['fallbackResult'] {
		return as_bool(raw)
	}
	return false
}

// fallback_action_service — `action.service` из описания действия. Читаем
// карту напрямую: `action_service()` из context.v — заглушка волны 1 (пока
// реестр не портирован, она возвращает none).
fn fallback_action_service(action Dyn) ?Dyn {
	if is_map(action) {
		if raw := as_map(action)['service'] {
			return raw
		}
	}
	return none
}

// fallback_action_raw — `action.fallback` из описания действия.
fn fallback_action_raw(action Dyn) ?Dyn {
	if is_map(action) {
		if raw := as_map(action)['fallback'] {
			return raw
		}
	}
	return none
}

// fallback_describe — строковое представление `action.fallback` для текста
// ошибки (JS: `${action.fallback}`).
fn fallback_describe(raw Dyn) string {
	if raw is string {
		return raw
	}
	if raw is []Dyn {
		mut parts := []string{}
		for item in raw {
			parts << fallback_describe(item)
		}
		return parts.join(', ')
	}
	if raw is FallbackResponse {
		return '[function]'
	}
	return '${raw}'
}

// fallback_resolve_one — разрешить один кандидат в функцию.
fn fallback_resolve_one(m &FallbackMiddleware, service Dyn, raw Dyn) ?FallbackHandler {
	if raw is string {
		if resolver := m.resolver {
			return resolver(service, raw)
		}
		return none
	}
	if raw is FallbackResponse {
		if handler := raw.handler {
			return handler
		}
		return none
	}
	return none
}

// fallback_resolve — разрешить `action.fallback` (строка/функция/массив).
fn fallback_resolve(m &FallbackMiddleware, service Dyn, raw Dyn) ?FallbackHandler {
	if raw is []Dyn {
		for item in raw {
			if handler := fallback_resolve_one(m, service, item) {
				return handler
			}
		}
		return none
	}
	return fallback_resolve_one(m, service, raw)
}

// fallback_report — предупреждение и метрика fallback.
fn fallback_report(m &FallbackMiddleware, ctx &Context, action_name string, service string, err IError) {
	if logger := m.logger {
		mut meta := map[string]Dyn{}
		meta['requestID'] = Dyn(ctx.request_id)
		meta['err'] = Dyn(fallback_error_message(err))
		logger("The '${action_name}' request is failed. Return fallback response.", meta)
	}
	if metrics := m.metrics {
		mut labels := map[string]Dyn{}
		labels['service'] = Dyn(service)
		labels['action'] = Dyn(action_name)
		metrics(moleculer_request_fallback_total, labels, 1.0)
	}
	unsafe {
		m.fallbacks++
	}
}

// fallback_error_message — текст ошибки (JS: `err.message`).
fn fallback_error_message(err IError) string {
	if err is MoleculerError {
		return err.message
	}
	return '${err}'
}

// handle_context_fallback — JS: `handleContextFallback(ctx, err)`.
fn handle_context_fallback(m &FallbackMiddleware, ctx &Context, action_name string, err IError, fr FallbackResponse) !AnyValue {
	fallback_report(m, ctx, action_name, '', err)
	fallback_mark_result(ctx)
	if handler := fr.handler {
		return handler(ctx, err)
	}
	return any_value(fr.value)
}

// fallback_call — вызов разрешённого fallback-обработчика.
fn fallback_call(m &FallbackMiddleware, handler FallbackHandler, ctx &Context, action_name string, service string, err IError) !AnyValue {
	fallback_report(m, ctx, action_name, service, err)
	fallback_mark_result(ctx)
	return handler(ctx, err)
}

// fallback_invalid_error — `MoleculerError` из JS для не-функции.
fn fallback_invalid_error(action_name string, raw Dyn) IError {
	return IError(moleculer_error("The 'fallback' of '${action_name}' action is not a Function or valid method name: ${fallback_describe(raw)}",
		500, '', map[string]Dyn{}))
}

// fallback_local_action — хук `localAction` (JS: `wrapFallbackMiddleware`).
pub fn fallback_local_action(m &FallbackMiddleware, next ActionHandler, action Dyn) ActionHandler {
	return fn [m, next, action] (ctx &Context) !AnyValue {
		return fallback_call_handler(m, next, action, ctx)
	}
}

// fallback_call_handler — тело обёртки.
fn fallback_call_handler(m &FallbackMiddleware, handler ActionHandler, action Dyn, ctx &Context) !AnyValue {
	res := handler(ctx) or {
		caught := err
		action_name := action_str(action, 'name')

		// 1. fallbackResponse из опций вызова.
		if fr := fallback_response_from(ctx) {
			return handle_context_fallback(m, ctx, action_name, caught, fr)
		}

		// 2. fallback из описания действия (только локально, как в JS).
		raw := fallback_action_raw(action) or { return caught }
		service := fallback_action_service(action) or { return caught }
		handler_fn := fallback_resolve(m, service, raw) or {
			return fallback_invalid_error(action_name, raw)
		}
		service_name := action_service_name(action)
		return fallback_call(m, handler_fn, ctx, action_name, service_name, caught)
	}
	return res
}

// fallback_remote_action — хук `remoteAction`; в JS это та же обёртка.
pub fn fallback_remote_action(m &FallbackMiddleware, next ActionHandler, action Dyn) ActionHandler {
	return fallback_local_action(m, next, action)
}

// fallback_mark_registered — `created()` в JS регистрирует метрику; реестра в
// V нет, поэтому хук только помечает регистрацию.
fn fallback_mark_registered(state &FallbackMiddleware) {
	unsafe {
		state.registered = true
	}
}

// fallback_middleware_with_options — фабрика middleware с опциями
// (JS: `FallbackMiddleware(broker)`).
pub fn fallback_middleware_with_options(opts FallbackMiddlewareOptions) Middleware {
	state := new_fallback_middleware(opts)
	return fallback_middleware_from(state)
}

// fallback_middleware_from — middleware поверх готового состояния.
pub fn fallback_middleware_from(state &FallbackMiddleware) Middleware {
	return Middleware{
		name:          'Fallback'
		local_action:  fn [state] (handler ActionHandler, action Dyn) ActionHandler {
			return fallback_local_action(state, handler, action)
		}
		remote_action: fn [state] (handler ActionHandler, action Dyn) ActionHandler {
			return fallback_local_action(state, handler, action)
		}
		created:       fn [state] (arg Dyn) ! {
			fallback_mark_registered(state)
		}
	}
}

// fallback_middleware — фабрика по умолчанию.
pub fn fallback_middleware() Middleware {
	return fallback_middleware_with_options(FallbackMiddlewareOptions{})
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &FallbackResponse) str() string {
	return 'FallbackResponse'
}
