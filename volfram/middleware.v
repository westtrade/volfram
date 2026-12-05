module volfram

// Порт `src/middleware.js` (344 строки) из MoleculerJS v0.15.2.
//
// В JS `MiddlewareHandler` — объект с динамическим набором хуков: middleware
// это обычный объект, у которого перечислены функции по именам
// (`localAction`, `started`, …), а `add()` раскладывает их в
// `registeredHooks[method]`. Порядок применения — порядок регистрации;
// `wrapHandler` сворачивает цепочку (`reduce`), т.е. последний
// зарегистрированный middleware оказывается внешним.
//
// В V набор хуков фиксирован структурой `Middleware` (см.
// `volfram/middleware_types.v`), поэтому здесь воспроизведена та же схема
// через карту `registered: map[string][]Middleware` — имя хука → middleware,
// которые этот хук задают. Это позволяет `wrap_handler('local_action', …)`
// и `call_handlers('started', …)` работать по имени, как в оригинале.
//
// Отличия от JS:
//   * `add(mw)`: строка (`"Timeout"`) разрешается через `middlewares_index.v`
//     (`resolve_builtin`), функция-фабрика `(broker) => middleware` — через
//     `MiddlewareFactory`; неверный тип даёт `BrokerOptionsError`, как в JS.
//   * `middlewareInterceptors` — карта `hook → MiddlewareInterceptor`
//     (`fn (mw Middleware, hook string) Middleware`); в JS перехватчик
//     получает и возвращает одну функцию хука.
//   * `callHandlers` возвращает `!`-результат вместо `Promise`: хуки
//     жизненного цикла вызываются последовательно, первая ошибка прерывает
//     цепочку (в JS `reduce` по промисам ведёт себя так же).
//   * `callSyncHandlers` в V возвращает `[]Dyn` только для хуков,
//     объявленных как `SyncHook` (см. `Middleware.sync_hooks`); для
//     остальных — пустой список. В JS это `list.map(fn => fn.apply(...))`.
//   * `wrapMethod` работает с `MethodHandler = fn (args []Dyn) !Dyn`:
//     в V у методов брокера разные сигнатуры, поэтому единый шов — срез
//     аргументов (в JS `handler.bind(bindTo)` + `arguments`).
//   * `count()` — число middleware, как в JS.

// MethodHandler — универсальный обработчик метода брокера (`call`, `emit`, …).
pub type MethodHandler = fn (args []Dyn) !Dyn

// MethodWrapper — обёртка метода: получает следующий обработчик.
pub type MethodWrapper = fn (next MethodHandler) MethodHandler

// MiddlewareInterceptor — перехватчик хука: получает middleware и имя хука,
// возвращает подменённый middleware (в JS — подменённую функцию хука).
pub type MiddlewareInterceptor = fn (mw Middleware, hook string) Middleware

// MiddlewareFactory — функция-фабрика middleware (JS `(broker) => middleware`).
pub type MiddlewareFactory = fn (broker BrokerAPI) Middleware

// middleware_hook_names — имена всех хуков, которые задаёт middleware.
//
// Порядок фиксирован и совпадает с порядком полей `Middleware`, чтобы
// регистрация была детерминированной.
pub fn middleware_hook_names(mw &Middleware) []string {
	mut names := []string{}
	if mw.local_action != unsafe { nil } {
		names << 'local_action'
	}
	if mw.remote_action != unsafe { nil } {
		names << 'remote_action'
	}
	if mw.local_event != unsafe { nil } {
		names << 'local_event'
	}
	if mw.remote_event != unsafe { nil } {
		names << 'remote_event'
	}
	if mw.created != unsafe { nil } {
		names << 'created'
	}
	if mw.starting != unsafe { nil } {
		names << 'starting'
	}
	if mw.started != unsafe { nil } {
		names << 'started'
	}
	if mw.stopping != unsafe { nil } {
		names << 'stopping'
	}
	if mw.stopped != unsafe { nil } {
		names << 'stopped'
	}
	if mw.service_created != unsafe { nil } {
		names << 'service_created'
	}
	if mw.service_starting != unsafe { nil } {
		names << 'service_starting'
	}
	if mw.service_started != unsafe { nil } {
		names << 'service_started'
	}
	if mw.service_stopped != unsafe { nil } {
		names << 'service_stopped'
	}
	if mw.service_destroyed != unsafe { nil } {
		names << 'service_destroyed'
	}
	if mw.create_service != unsafe { nil } {
		names << 'create_service'
	}
	if mw.destroy_service != unsafe { nil } {
		names << 'destroy_service'
	}
	if mw.hot_reload != unsafe { nil } {
		names << 'hot_reload'
	}
	if mw.node_connected != unsafe { nil } {
		names << 'node_connected'
	}
	if mw.node_disconnected != unsafe { nil } {
		names << 'node_disconnected'
	}
	if mw.transporter_send != unsafe { nil } {
		names << 'transporter_send'
	}
	if mw.transporter_receive != unsafe { nil } {
		names << 'transporter_receive'
	}
	if mw.transit_send != unsafe { nil } {
		names << 'transit_send'
	}
	if mw.transit_receive != unsafe { nil } {
		names << 'transit_receive'
	}
	return names
}

// MiddlewareHandler — реестр middleware и применитель хуков
// (порт класса `MiddlewareHandler`).
@[heap]
pub struct MiddlewareHandler {
pub mut:
	// list — middleware в порядке регистрации.
	list MiddlewareList
	// registered — имя хука → middleware, задающие этот хук.
	registered map[string][]Middleware
	// interceptors — перехватчики хуков по имени.
	interceptors map[string]MiddlewareInterceptor
	// registry — реестр встроенных middleware (JS модульный `Middlewares`).
	registry &MiddlewareRegistry = unsafe { nil }
}

// new_middleware_handler — пустой реестр.
pub fn new_middleware_handler() &MiddlewareHandler {
	return &MiddlewareHandler{
		registered:   map[string][]Middleware{}
		interceptors: map[string]MiddlewareInterceptor{}
		registry:     new_middleware_registry()
	}
}

// set_interceptor — установить перехватчик для хука (JS `middlewareInterceptors`).
pub fn (mut m MiddlewareHandler) set_interceptor(hook string, interceptor MiddlewareInterceptor) {
	m.interceptors[hook] = interceptor
}

// add — зарегистрировать middleware.
//
// В JS аргументом может быть строка (имя встроенного middleware), функция
// `(broker) => middleware` или объект. В V это три отдельные функции:
// `add`, `add_factory`, `add_named`. Здесь `add` принимает готовый
// `Middleware`; `!` нужен из-за проверки «нет ни одного хука» — она не
// ошибка, поэтому функция возвращает результат только для интерфейса с JS.
pub fn (mut m MiddlewareHandler) add(mw Middleware) {
	m.register_middleware(mw)
}

// add_factory — регистрация через фабрику (JS `isFunction(mw)`).
pub fn (mut m MiddlewareHandler) add_factory(factory MiddlewareFactory, broker BrokerAPI) {
	m.register_middleware(factory(broker))
}

// add_named — регистрация встроенного middleware по имени
// (JS `_.get(Middlewares, mw)`).
pub fn (mut m MiddlewareHandler) add_named(name string) ! {
	factory := resolve_builtin_in(m.registry, name) or {
		return IError(broker_options_error("Invalid built-in middleware type '${name}'.",
			map[string]Dyn{
			'type': Dyn(name)
		}))
	}
	m.register_middleware(factory(none_broker_api()))
}

// add_dyn — регистрация из `Dyn`-значения конфигурации брокера: строка —
// имя, иначе ошибка (в JS допустим ещё объект; объект в V выражается
// заранее собранным `Middleware`, поэтому `add`).
pub fn (mut m MiddlewareHandler) add_dyn(value Dyn) ! {
	if is_string(value) {
		m.add_named(as_string(value))!
		return
	}
	if value is Middleware {
		m.add(value)
		return
	}
	return IError(broker_options_error("Invalid middleware type '${type_name_of(value)}'. Accept only Object or Function.",
		map[string]Dyn{
		'type':  Dyn(type_name_of(value))
		'value': value
	}))
}

// register_middleware — разложить хуки по `registered` и добавить в `list`.
fn (mut m MiddlewareHandler) register_middleware(mw Middleware) {
	mut names := middleware_hook_names(mw)
	// обёртки методов брокера (`call`, `emit`, …) регистрируются под своими именами
	for method, _ in mw.methods {
		names << method
	}
	for hook in names {
		mut handle := mw
		if interceptor := m.interceptors[hook] {
			handle = interceptor(mw, hook)
		}
		if m.registered[hook].len == 0 {
			m.registered[hook] = []Middleware{}
		}
		m.registered[hook] << handle
	}
	m.list.add(mw)
}

// hooks — middleware, задающие хук (в порядке регистрации).
pub fn (m &MiddlewareHandler) hooks(hook string) []Middleware {
	return m.registered[hook] or { []Middleware{} }
}

// has_hook — зарегистрирован ли хук хотя бы одним middleware.
pub fn (m &MiddlewareHandler) has_hook(hook string) bool {
	return (m.registered[hook] or { []Middleware{} }).len > 0
}

// count — количество зарегистрированных middleware (JS `count()`).
pub fn (m &MiddlewareHandler) count() int {
	return m.list.items.len
}

// hook_count — сколько middleware задают конкретный хук.
pub fn (m &MiddlewareHandler) hook_count(hook string) int {
	return (m.registered[hook] or { []Middleware{} }).len
}

// wrap_handler — обернуть обработчик действия всеми middleware,
// зарегистрировавшими `method` (`local_action` / `remote_action`).
//
// Свёртка в порядке регистрации: последний зарегистрированный становится
// внешним, как `reduce` в JS.
pub fn (m &MiddlewareHandler) wrap_handler(method string, handler ActionHandler, def Dyn) ActionHandler {
	mut cur := handler
	for mw in m.hooks(method) {
		cur = match method {
			'local_action' { mw.wrap_local_action(cur, def) }
			'remote_action' { mw.wrap_remote_action(cur, def) }
			else { cur }
		}
	}
	return cur
}

// wrap_event_handler — то же для событий (`local_event` / `remote_event`).
pub fn (m &MiddlewareHandler) wrap_event_handler(method string, handler EventHandler, def Dyn) EventHandler {
	mut cur := handler
	for mw in m.hooks(method) {
		cur = match method {
			'local_event' { mw.wrap_local_event(cur, def) }
			'remote_event' { mw.wrap_remote_event(cur, def) }
			else { cur }
		}
	}
	return cur
}

// call_handlers — вызвать хук жизненного цикла у всех middleware.
// `reverse = true` — в обратном порядке (JS `opts.reverse`).
pub fn (m &MiddlewareHandler) call_handlers(hook string, arg Dyn, reverse bool) ! {
	mut list := m.hooks(hook)
	if reverse {
		list = list.reverse()
	}
	for mw in list {
		call_middleware_hook(mw, hook, arg)!
	}
}

// call_service_handlers — вызвать хуки сервиса (`serviceCreated`, …).
pub fn (m &MiddlewareHandler) call_service_handlers(hook string, service Dyn, reverse bool) ! {
	mut list := m.hooks(hook)
	if reverse {
		list = list.reverse()
	}
	for mw in list {
		call_middleware_hook(mw, hook, service)!
	}
}

// call_middleware_hook — вызвать конкретный хук у одного middleware.
fn call_middleware_hook(mw Middleware, hook string, arg Dyn) ! {
	f := match hook {
		'created' { mw.created }
		'starting' { mw.starting }
		'started' { mw.started }
		'stopping' { mw.stopping }
		'stopped' { mw.stopped }
		'service_created' { mw.service_created }
		'service_starting' { mw.service_starting }
		'service_started' { mw.service_started }
		'service_stopped' { mw.service_stopped }
		'service_destroyed' { mw.service_destroyed }
		'create_service' { mw.create_service }
		'destroy_service' { mw.destroy_service }
		'hot_reload' { mw.hot_reload }
		'node_connected' { mw.node_connected }
		'node_disconnected' { mw.node_disconnected }
		'transporter_send' { mw.transporter_send }
		'transporter_receive' { mw.transporter_receive }
		'transit_send' { mw.transit_send }
		'transit_receive' { mw.transit_receive }
		else { LifecycleHook(unsafe { nil }) }
	}
	if f != unsafe { nil } {
		f(arg)!
	}
}

// wrap_method — обернуть метод брокера (`call`, `emit`, …).
// `reverse` — применять в обратном порядке регистрации (JS `opts.reverse`).
pub fn (m &MiddlewareHandler) wrap_method(method string, handler MethodHandler, reverse bool) MethodHandler {
	mut list := m.hooks(method)
	if reverse {
		list = list.reverse()
	}
	mut cur := handler
	for mw in list {
		w, ok := mw.method_wrapper(method)
		if ok {
			cur = w(cur)
		}
	}
	return cur
}

// method_wrapper — обёртка метода из middleware по имени хука.
//
// В JS это поле `mw[method]`. Возврат парой, а не `?MethodWrapper`:
// в V 0.5.2 опциональный возврат значения функционального типа из карты
// всегда даёт `none` (проверено: `fn f(m &M, k string) ?MW { if w := m.methods[k] {
// return w } }` → `none` даже при наличии ключа). Пара `(w, ok)` работает.
pub fn (mw &Middleware) method_wrapper(method string) (MethodWrapper, bool) {
	if w := mw.methods[method] {
		return w, true
	}
	return MethodWrapper(unsafe { nil }), false
}

// apply_to — применить все хуки middleware к обработчику действия
// (удобная обёртка над `wrap_handler` для `local`-вызовов).
pub fn (m &MiddlewareHandler) apply_to(handler ActionHandler, action Dyn) ActionHandler {
	return m.wrap_handler('local_action', handler, action)
}

// type_name_of — имя типа значения для сообщений об ошибке (JS `typeof`).
fn type_name_of(v Dyn) string {
	if is_map(v) {
		return 'object'
	}
	if is_array(v) {
		return 'array'
	}
	if is_string(v) {
		return 'string'
	}
	return typeof(v).name
}

// none_broker_api — заглушка брокера для `add_named`: встроенные фабрики,
// которым нужен брокер, получают его позже через `add_factory`. В JS
// `Middlewares[name]` тоже вызывается с реальным брокером; здесь
// `add_named` подходит только для фабрик, не требующих брокера, а
// остальные регистрируются через `add_factory`.
fn none_broker_api() BrokerAPI {
	return NullBroker{}
}

// NullBroker — брокер-заглушка (`none` в JS).
pub struct NullBroker {}

pub fn (b NullBroker) node_id_str() string {
	return ''
}

pub fn (b NullBroker) generate_uid() string {
	return ''
}

pub fn (b NullBroker) max_call_level() int {
	return 0
}

pub fn (b NullBroker) call_action(action string, params Dyn, opts CallingOptions) !AnyValue {
	return IError(broker_disconnected_error())
}

pub fn (b NullBroker) mcall_actions(defs []CallDefinition, opts CallingOptions) ![]AnyValue {
	return IError(broker_disconnected_error())
}

pub fn (b NullBroker) emit_event(event string, data Dyn, opts EmitOptions) !AnyValue {
	return IError(broker_disconnected_error())
}

pub fn (b NullBroker) broadcast_event(event string, data Dyn, opts EmitOptions) !AnyValue {
	return IError(broker_disconnected_error())
}
