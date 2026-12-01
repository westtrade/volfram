module vanadium

// Порт `references/moleculer/src/middlewares/error-handler.js` из MoleculerJS.
//
// Middleware ловит ошибку обработчика действия/события и:
//   1. превращает «не-Error» в `MoleculerError` с кодом 500 (в V любая ошибка —
//      `IError`, поэтому правило звучит так: всё, что не `MoleculerError`,
//      нормализуется в `MoleculerError(500)`);
//   2. прикрепляет контекст к ошибке (`data['ctx']` — снимок контекста,
//      `data['ctx_id']` — его id);
//   3. логирует отказ;
//   4. передаёт ошибку глобальному `errorHandler` брокера.
//
// Отличия от JS:
//   * в JS ошибка — объект, и контекст вешается на него через
//     `Object.defineProperty(err, 'ctx', ...)`. В V `MoleculerError` — структура,
//     поэтому контекст кладётся в `data['ctx']` (карта-снимок) и `data['ctx_id']`;
//   * `ctx.broker.errorHandler` пока нет: `BrokerAPI` (`vanadium/context.v`)
//     такого метода не объявляет, а `ServiceBroker` ещё не портирован. Поэтому
//     глобальный обработчик передаётся хуком `ErrorHandlerHook`; по умолчанию
//     используется `default_error_handler_hook`, который пробрасывает ошибку
//     дальше — ровно как `broker.errorHandler = err => Promise.reject(err)`
//     в Moleculer по умолчанию;
//   * `this.logger.debug(...)` заменён хуком `ErrorLogHook`; по умолчанию
//     `default_error_log` ничего не делает (в оригинале это debug-уровень,
//     который при обычных настройках не печатается). `error_log_stderr` —
//     готовая реализация для отладки;
//   * удаление pending-запроса через `this.transit.removePendingRequest(ctx.id)`
//     не перенесено: `Transit` не портирован, а `ctx.nodeID !== this.nodeID`
//     сравнить не с чем — у контекста есть только собственный `node_id`.
//
// TODO(port): когда у брокера появится `error_handler` и `transit`, заменить
// `default_error_handler_hook` на вызов `broker.error_handler(...)` и
// восстановить удаление pending-запроса для удалённых вызовов.

// ErrorHandlerHook — глобальный обработчик ошибок (аналог `broker.errorHandler`).
// `target` — описание действия для action-обёрток и события для event-обёрток
// (в JS это `{ ctx, service, action }` / `{ ctx, service, event }`).
pub type ErrorHandlerHook = fn (err MoleculerError, ctx &Context, service ?Dyn, target ?Dyn) !AnyValue

// ErrorLogHook — логирование отказа (аналог `this.logger.debug(message, meta, err)`).
pub type ErrorLogHook = fn (message string, err &MoleculerError)

// default_error_handler_hook — поведение Moleculer по умолчанию: вернуть ошибку
// вызывающему (в JS `errorHandler = err => Promise.reject(err)`).
pub fn default_error_handler_hook(err MoleculerError, ctx &Context, service ?Dyn, target ?Dyn) !AnyValue {
	return IError(err)
}

// default_error_log — заглушка логгера: в JS это `logger.debug`, который при
// уровне `info` и выше не печатается. Хук нужен, чтобы вызывающий мог
// подключить свой логгер, не меняя middleware.
pub fn default_error_log(message string, err &MoleculerError) {
	// TODO(port): писать в `broker.logger.debug`, когда появится LoggerBase.
}

// error_log_stderr — простая реализация `ErrorLogHook` для отладки и тестов.
pub fn error_log_stderr(message string, err &MoleculerError) {
	eprintln('[vanadium] ${message} ${err.str()}')
}

// error_handler_middleware — middleware с обработчиком и логгером по умолчанию
// (порт `module.exports = function () { return { name: "ErrorHandler", ... } }`).
pub fn error_handler_middleware() Middleware {
	return build_error_handler_middleware(default_error_handler_hook, default_error_log)
}

// error_handler_middleware_with_hook — middleware с собственным глобальным
// обработчиком ошибок (аналог подмены `broker.errorHandler`).
pub fn error_handler_middleware_with_hook(hook ErrorHandlerHook) Middleware {
	return build_error_handler_middleware(hook, default_error_log)
}

// error_handler_middleware_with_hooks — middleware с собственными обработчиком
// и логгером.
pub fn error_handler_middleware_with_hooks(hook ErrorHandlerHook, log ErrorLogHook) Middleware {
	return build_error_handler_middleware(hook, log)
}

// build_error_handler_middleware — собирает `Middleware` с тремя обёртками,
// как в JS (`localAction`, `remoteAction`, `localEvent`; `remoteEvent` не задан).
fn build_error_handler_middleware(hook ErrorHandlerHook, log ErrorLogHook) Middleware {
	return Middleware{
		name: 'ErrorHandler'
		local_action: fn [hook, log] (handler ActionHandler, action Dyn) ActionHandler {
			return fn [handler, hook, log, action] (ctx &Context) !AnyValue {
				if res := handler(ctx) {
					return res
				} else {
					return handle_action_error(err, ctx, action, hook, log)
				}
			}
		}
		remote_action: fn [hook, log] (handler ActionHandler, action Dyn) ActionHandler {
			return fn [handler, hook, log, action] (ctx &Context) !AnyValue {
				if res := handler(ctx) {
					return res
				} else {
					return handle_action_error(err, ctx, action, hook, log)
				}
			}
		}
		local_event: fn [hook, log] (handler ActionHandler, event Dyn) EventHandler {
			return fn [handler, hook, log, event] (ctx &Context) !AnyValue {
				if res := handler(ctx) {
					return res
				} else {
					return handle_event_error(err, ctx, event, hook, log)
				}
			}
		}
	}
}

// handle_action_error — обработка ошибки действия: нормализация, лог, вызов
// глобального обработчика.
fn handle_action_error(err IError, ctx &Context, action Dyn, hook ErrorHandlerHook, log ErrorLogHook) !AnyValue {
	merr := normalize_error(err, ctx)
	name := action_display_name(ctx, action)
	log_error(log, "The '${name}' request is rejected.", merr)
	mut target := action
	if a := ctx.action {
		target = a
	}
	return hook(merr, ctx, ctx.service, target)
}

// handle_event_error — обработка ошибки события.
fn handle_event_error(err IError, ctx &Context, event Dyn, hook ErrorHandlerHook, log ErrorLogHook) !AnyValue {
	merr := normalize_error(err, ctx)
	ename := event_display_name(ctx, event)
	sname := service_display_name(ctx)
	log_error(log, "Error occured in the '${ename}' event handler in the '${sname}' service.", merr)
	mut target := event
	if e := ctx.event {
		target = e
	}
	return hook(merr, ctx, ctx.service, target)
}

// normalize_error — приводит любую ошибку к `MoleculerError` и прикрепляет
// контекст. Код исходной `MoleculerError` сохраняется; всё остальное получает
// код 500, как `new MoleculerError(err, 500)` в оригинале.
fn normalize_error(err IError, ctx &Context) MoleculerError {
	mut merr := if err is MoleculerError {
		err
	} else {
		moleculer_error(err.msg(), 500, 'ERR_HANDLER', map[string]Dyn{})
	}
	return attach_context(mut merr, ctx)
}

// attach_context — прикрепляет снимок контекста к ошибке.
//
// В JS это неразрывная ссылка `err.ctx`; в V — карта `data['ctx']` плюс
// `data['ctx_id']` для быстрой проверки без разбора карты.
fn attach_context(mut err MoleculerError, ctx &Context) MoleculerError {
	mut data := map[string]Dyn{}
	for k, v in err.data {
		data[k] = v
	}
	data['ctx'] = Dyn(context_snapshot(ctx))
	data['ctx_id'] = Dyn(ctx.id)
	err.data = data
	return err
}

// context_snapshot — JSON-безопасный снимок контекста для `data['ctx']`.
fn context_snapshot(ctx &Context) map[string]Dyn {
	mut info := map[string]Dyn{
		'id':         Dyn(ctx.id)
		'request_id': Dyn(ctx.request_id)
		'node_id':    Dyn(ctx.node_id)
		'level':      Dyn(ctx.level)
		'caller':     Dyn(ctx.caller)
	}
	if a := ctx.action {
		name := any_display_name(a)
		if name != '' {
			info['action'] = Dyn(name)
		}
	}
	if e := ctx.event {
		name := any_display_name(e)
		if name != '' {
			info['event'] = Dyn(name)
		}
	}
	return info
}

// log_error — вызов логгера, если он задан.
fn log_error(log ErrorLogHook, message string, err MoleculerError) {
	if log != unsafe { nil } {
		log(message, &err)
	}
}

// action_display_name — имя действия: сначала из переданного описания, затем
// из контекста.
fn action_display_name(ctx &Context, action Dyn) string {
	name := any_display_name(action)
	if name != '' {
		return name
	}
	if a := ctx.action {
		return any_display_name(a)
	}
	return ''
}

// event_display_name — имя события: из описания, из контекста, затем из
// строкового поля `event_name`.
fn event_display_name(ctx &Context, event Dyn) string {
	name := any_display_name(event)
	if name != '' {
		return name
	}
	if e := ctx.event {
		name2 := any_display_name(e)
		if name2 != '' {
			return name2
		}
	}
	return ctx.event_name
}

// service_display_name — имя сервиса для сообщения об ошибке события.
fn service_display_name(ctx &Context) string {
	if sv := ctx.service {
		name := any_display_name(sv)
		if name != '' {
			return name
		}
	}
	return ctx.caller
}

// any_display_name — достаёт имя из `Dyn`: строка как есть, карта — по ключам
// `name`/`full_name`/`fullName`.
fn any_display_name(v Dyn) string {
	if v is string {
		return v
	}
	if v is map[string]Dyn {
		for key in ['name', 'full_name', 'fullName'] {
			if key in v {
				raw := v[key] or { Dyn('') }
				name := as_string(raw)
				if name != '' {
					return name
				}
			}
		}
	}
	return ''
}
