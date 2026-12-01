module vanadium

// Порт `references/moleculer/src/middlewares/context-tracker.js` из MoleculerJS.
//
// Middleware складывает контекст в async-storage на время выполнения обработчика
// и снимает его после — и при успехе, и при ошибке. Это позволяет коду внутри
// обработчика (и вложенным вызовам) увидеть текущий контекст без явной передачи.
//
// Отличия от JS:
//   * в JS контексты складываются в массивы `service._trackedContexts` /
//     `broker._trackedContexts`, чтобы при остановке сервиса/брокера дождаться
//     активных запросов. В V таких полей нет (Service/Broker ещё не портированы),
//     а глобальное состояние запрещено, поэтому активные контексты живут в
//     `AsyncStorage` — по записи на текущий async-id; списки заменены
//     `active_contexts()` / `is_context_tracked()` / `wait_for_active_contexts()`;
//   * в Node.js текущий контекст неявный (его даёт `async_hooks`). В V
//     `AsyncStorage.current_id` переключается вручную (`set_async_id`), поэтому
//     неявный контекст работает только в пределах одного потока, где middleware
//     сам выставил id; между горутинами контекст нужно передавать явно;
//   * в JS контекст — объект и в списке лежит ссылка. В V в сессию кладётся
//     снимок контекста (`data['ctx']` — карта) и `data['ctx_id']` (строка):
//     `Dyn`, хранящий `&Context`, в V 0.5.2 нельзя проверить через `is`;
//   * `ctx.options.tracking` (отключение трекинга для отдельного вызова) не
//     перенесён: в `CallingOptions` (`vanadium/context.v`) нет поля `tracking`,
//     а контракт `middleware_types.v` править нельзя;
//   * `waitingForActiveContexts` была асинхронной (промис + таймер). Здесь это
//     синхронная `wait_for_active_contexts(storage, timeout_ms)`, которая
//     возвращает `false`, если за отведённое время контексты не завершились
//     (в JS по таймауту логировалась `GracefulStopTimeoutError` и список
//     очищался).
//
// TODO(port): хуки `stopping`/`service_stopping` в `Middleware` отсутствуют
// (есть только `stopped`/`service_stopped`), поэтому graceful-stop сам не
// подключается — брокер должен вызвать `wait_for_active_contexts(...)` перед
// остановкой, когда появятся эти хуки.

import time

// ContextTrackerOptions — настройки трекера (аналог `broker.options.tracking`).
pub struct ContextTrackerOptions {
pub mut:
	// enabled — включать ли трекинг (в JS `broker.options.tracking.enabled`).
	enabled bool = true
	// shutdown_timeout_ms — сколько ждать активные контексты при остановке
	// (в JS `broker.options.tracking.shutdownTimeout`, по умолчанию 5000 мс).
	shutdown_timeout_ms int = 5000
}

// context_tracker_middleware — трекер с настройками по умолчанию
// (порт `module.exports = function ContextTrackerMiddleware(broker) { ... }`).
pub fn context_tracker_middleware(storage &AsyncStorage) Middleware {
	return context_tracker_middleware_with_options(storage, ContextTrackerOptions{})
}

// context_tracker_middleware_with_options — трекер с явными настройками.
//
// При `enabled == false` возвращается пустой middleware: в JS в этом случае
// `wrapTrackerMiddleware` возвращал исходный обработчик, то есть обёртки не
// создавались вовсе.
pub fn context_tracker_middleware_with_options(storage &AsyncStorage, opts ContextTrackerOptions) Middleware {
	if !opts.enabled {
		return Middleware{
			name: 'ContextTracker'
		}
	}
	return Middleware{
		name: 'ContextTracker'
		local_action: fn [storage] (handler ActionHandler, action Dyn) ActionHandler {
			return fn [storage, handler] (ctx &Context) !AnyValue {
				return run_tracked(storage, ctx, handler)
			}
		}
		remote_action: fn [storage] (handler ActionHandler, action Dyn) ActionHandler {
			return fn [storage, handler] (ctx &Context) !AnyValue {
				return run_tracked(storage, ctx, handler)
			}
		}
		local_event: fn [storage] (handler ActionHandler, event Dyn) EventHandler {
			return fn [storage, handler] (ctx &Context) !AnyValue {
				return run_tracked(storage, ctx, handler)
			}
		}
	}
}

// run_tracked — выполняет обработчик с контекстом в сессии async-storage.
//
// Предыдущее содержимое сессии сохраняется и восстанавливается через `defer`,
// поэтому вложенные контексты и чужие ключи сессии не теряются, а трекинг
// снимается и при ошибке.
fn run_tracked(storage &AsyncStorage, ctx &Context, handler ActionHandler) !AnyValue {
	previous := storage.get_session_data() or { map[string]Dyn{} }
	mut session := map[string]Dyn{}
	for k, v in previous {
		session[k] = v
	}
	session['ctx'] = Dyn(tracker_context_snapshot(ctx))
	session['ctx_id'] = Dyn(ctx.id)
	storage.set_session_data(session)
	defer {
		storage.set_session_data(previous)
	}
	return handler(ctx)
}

// tracker_context_snapshot — снимок контекста для сессии.
fn tracker_context_snapshot(ctx &Context) map[string]Dyn {
	mut info := map[string]Dyn{
		'id':         Dyn(ctx.id)
		'request_id': Dyn(ctx.request_id)
		'node_id':    Dyn(ctx.node_id)
		'level':      Dyn(ctx.level)
		'caller':     Dyn(ctx.caller)
	}
	if a := ctx.action {
		if name := action_name(a) {
			info['action'] = Dyn(name)
		}
	}
	if e := ctx.event {
		if name := event_name_of(e) {
			info['event'] = Dyn(name)
		}
	}
	return info
}

// current_context — снимок текущего контекста из async-storage; none, если
// middleware сейчас не выполняется (в JS `AsyncStorage.getSessionData().ctx`).
pub fn current_context(storage &AsyncStorage) ?map[string]Dyn {
	data := storage.get_session_data() or { return none }
	raw := data['ctx'] or { return none }
	if raw is map[string]Dyn {
		return raw
	}
	return none
}

// tracked_context_id — id текущего отслеживаемого контекста; none, если его нет.
pub fn tracked_context_id(storage &AsyncStorage) ?string {
	data := storage.get_session_data() or { return none }
	raw := data['ctx_id'] or { return none }
	if raw is string {
		return raw
	}
	return none
}

// active_contexts — сколько контекстов сейчас выполняется во всех сессиях
// (замена длине `broker._trackedContexts`).
pub fn active_contexts(storage &AsyncStorage) int {
	mut count := 0
	for _, item in storage.store {
		if 'ctx' in item.data {
			count++
		}
	}
	return count
}

// is_context_tracked — отслеживается ли контекст с данным id.
pub fn is_context_tracked(storage &AsyncStorage, ctx_id string) bool {
	for _, item in storage.store {
		if raw := item.data['ctx_id'] {
			if raw is string {
				if raw == ctx_id {
					return true
				}
			}
		}
	}
	return false
}

// wait_for_active_contexts — ждёт завершения активных контекстов не дольше
// `timeout_ms`. Возвращает `true`, если все завершились, и `false` по таймауту
// (в JS по таймауту логировалась `GracefulStopTimeoutError`).
pub fn wait_for_active_contexts(storage &AsyncStorage, timeout_ms int) bool {
	if active_contexts(storage) == 0 {
		return true
	}
	if timeout_ms <= 0 {
		return false
	}
	deadline := time.now().unix_milli() + timeout_ms
	for {
		if active_contexts(storage) == 0 {
			return true
		}
		if time.now().unix_milli() >= deadline {
			return false
		}
		time.sleep(2 * time.millisecond)
	}
}
