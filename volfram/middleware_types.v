module volfram

// Контракт middleware — порт `references/moleculer/src/middleware.js`.
//
// В JS middleware — это объект с функциями по именам хуков (`localAction`, `started`, …).
// В V нет динамического набора методов, поэтому набор хуков фиксирован структурой
// `Middleware`; незаданный хук равен `unsafe { nil }` и проверяется так:
//
// ```v
// if mw.local_action != unsafe { nil } {
//     handler = mw.local_action(handler, action)
// }
// ```
//
// Функции-обёртки вызываются как `fn (handler, def) handler` — как в оригинале.

// ActionHandler — обработчик действия/события (порт `ctx => Promise<any>`).
pub type ActionHandler = fn (ctx &Context) !AnyValue

// ActionWrapper — обёртка обработчика действия: получает обработчик и описание действия.
pub type ActionWrapper = fn (handler ActionHandler, action Dyn) ActionHandler

// EventWrapper — обёртка обработчика события.
pub type EventWrapper = fn (handler ActionHandler, event Dyn) EventHandler

// EventHandler — обработчик события.
pub type EventHandler = fn (ctx &Context) !AnyValue

// LifecycleHook — хук жизненного цикла без возврата значения.
pub type LifecycleHook = fn (arg Dyn) !

// ServiceHook — хук, получающий описание сервиса.
pub type ServiceHook = fn (service Dyn) !

// Middleware — один middleware-модуль.
//
// Имя `name` совпадает с `name` в JS-объекте middleware (`"Cacher"`, `"Timeout"`, …).
// Порядок применения хуков задаётся порядком регистрации, как в оригинале.
pub struct Middleware {
pub mut:
	name string
	// Обёртки обработчиков.
	local_action  ActionWrapper
	remote_action ActionWrapper
	local_event   EventWrapper
	remote_event  EventWrapper
	// Жизненный цикл брокера.
	created  LifecycleHook
	starting LifecycleHook
	started  LifecycleHook
	stopping LifecycleHook
	stopped  LifecycleHook
	// Жизненный цикл сервисов.
	service_created   ServiceHook
	service_starting  ServiceHook
	service_started   ServiceHook
	service_stopped   ServiceHook
	service_destroyed ServiceHook
	create_service    ServiceHook
	destroy_service   ServiceHook
	hot_reload        ServiceHook
	// Узлы.
	node_connected    LifecycleHook
	node_disconnected LifecycleHook
	// Транспорт.
	transporter_send    LifecycleHook
	transporter_receive LifecycleHook
	transit_send        LifecycleHook
	transit_receive     LifecycleHook
	// methods — обёртки методов брокера по имени (`call`, `mcall`, `emit`, …).
	// В JS это поля объекта middleware с теми же именами; здесь — явная карта,
	// потому что набор методов брокера не фиксирован структурой.
	methods map[string]MethodWrapper
}

// has_hooks — есть ли у middleware хотя бы один заданный хук.
pub fn (mw &Middleware) has_hooks() bool {
	return mw.local_action != unsafe { nil } || mw.remote_action != unsafe { nil }
		|| mw.local_event != unsafe { nil } || mw.remote_event != unsafe { nil }
		|| mw.created != unsafe { nil } || mw.starting != unsafe { nil }
		|| mw.started != unsafe { nil } || mw.stopping != unsafe { nil }
		|| mw.stopped != unsafe { nil } || mw.service_created != unsafe { nil }
		|| mw.service_starting != unsafe { nil } || mw.service_started != unsafe { nil }
		|| mw.service_stopped != unsafe { nil } || mw.service_destroyed != unsafe { nil }
		|| mw.create_service != unsafe { nil } || mw.destroy_service != unsafe { nil }
		|| mw.hot_reload != unsafe { nil } || mw.node_connected != unsafe { nil }
		|| mw.node_disconnected != unsafe { nil } || mw.transporter_send != unsafe { nil }
		|| mw.transporter_receive != unsafe { nil } || mw.transit_send != unsafe { nil }
		|| mw.transit_receive != unsafe { nil }
}

// wrap_local_action — применяет `localAction`-обёртку, если она задана.
pub fn (mw &Middleware) wrap_local_action(handler ActionHandler, action Dyn) ActionHandler {
	if mw.local_action == unsafe { nil } {
		return handler
	}
	return mw.local_action(handler, action)
}

// wrap_remote_action — применяет `remoteAction`-обёртку, если она задана.
pub fn (mw &Middleware) wrap_remote_action(handler ActionHandler, action Dyn) ActionHandler {
	if mw.remote_action == unsafe { nil } {
		return handler
	}
	return mw.remote_action(handler, action)
}

// wrap_local_event — применяет `localEvent`-обёртку, если она задана.
pub fn (mw &Middleware) wrap_local_event(handler EventHandler, event Dyn) EventHandler {
	if mw.local_event == unsafe { nil } {
		return handler
	}
	return mw.local_event(handler, event)
}

// wrap_remote_event — применяет `remoteEvent`-обёртку, если она задана.
pub fn (mw &Middleware) wrap_remote_event(handler EventHandler, event Dyn) EventHandler {
	if mw.remote_event == unsafe { nil } {
		return handler
	}
	return mw.remote_event(handler, event)
}

// MiddlewareList — набор middleware в порядке регистрации.
pub struct MiddlewareList {
pub mut:
	items []Middleware
}

// add — добавляет middleware (аналог `MiddlewareHandler.add`).
pub fn (mut list MiddlewareList) add(mw Middleware) {
	list.items << mw
}

// wrap_handler — последовательно оборачивает обработчик действия всеми middleware
// (`remote == false` — локальный вызов, `remote == true` — удалённый).
pub fn (list &MiddlewareList) wrap_handler(handler ActionHandler, action Dyn, remote bool) ActionHandler {
	mut cur := handler
	for mw in list.items {
		cur = if remote { mw.wrap_remote_action(cur, action) } else { mw.wrap_local_action(cur, action) }
	}
	return cur
}

// wrap_event_handler — то же для событий.
pub fn (list &MiddlewareList) wrap_event_handler(handler EventHandler, event Dyn, remote bool) EventHandler {
	mut cur := handler
	for mw in list.items {
		cur = if remote { mw.wrap_remote_event(cur, event) } else { mw.wrap_local_event(cur, event) }
	}
	return cur
}

// call_lifecycle — вызывает хук жизненного цикла у всех middleware по порядку.
pub fn (list &MiddlewareList) call_lifecycle(hook string, arg Dyn) ! {
	for mw in list.items {
		f := match hook {
			'created' { mw.created }
			'started' { mw.started }
			'stopped' { mw.stopped }
			'node_connected' { mw.node_connected }
			'node_disconnected' { mw.node_disconnected }
			'transporter_send' { mw.transporter_send }
			'transporter_receive' { mw.transporter_receive }
			'transit_send' { mw.transit_send }
			'transit_receive' { mw.transit_receive }
			else { LifecycleHook(unsafe { nil }) }
		}
		if f != unsafe { nil } {
			f(arg) or { return err }
		}
	}
}

// call_service_hook — вызывает хук жизненного цикла сервиса у всех middleware.
pub fn (list &MiddlewareList) call_service_hook(hook string, service Dyn) ! {
	for mw in list.items {
		f := match hook {
			'service_created' { mw.service_created }
			'service_starting' { mw.service_starting }
			'service_started' { mw.service_started }
			'service_stopped' { mw.service_stopped }
			'service_destroyed' { mw.service_destroyed }
			'create_service' { mw.create_service }
			'destroy_service' { mw.destroy_service }
			'hot_reload' { mw.hot_reload }
			else { ServiceHook(unsafe { nil }) }
		}
		if f != unsafe { nil } {
			f(service) or { return err }
		}
	}
}
