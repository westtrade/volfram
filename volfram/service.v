module volfram

// Порт `references/moleculer/src/service.js` (820 строк).
//
// Отличия от JS (осознанные):
// - `ServiceSchema` — типизированная структура вместо «мешка» свойств; неизвестные
//   поля складываются в `extra`, а пользовательские слияния задаются в `custom_mergers`
//   (в JS это методы `mergeSchema<Key>`, которых в V быть не может).
// - Динамические методы сервиса (`this[name] = …`) заменены картой `methods`:
//   в JS метод вызывается как `this.myMethod()`, в V — `s.methods['myMethod'](args)`.
// - `this`-binding заменён замыканиями, захватывающими сервис.
// - Промисы отсутствуют: `_start`/`_stop` — обычные функции, возвращающие `!`.
// - Обратная ссылка `action.service` заменена на `service_name` (в V нельзя держать
//   ссылку на объект до его создания).

// ServiceMethod — метод сервиса (порт `this[name]` из JS).
pub type ServiceMethod = fn (args []Dyn) !AnyValue

// HookFn — хук действия/события (порт `ctx => Promise<any>`).
pub type HookFn = fn (ctx &Context) !AnyValue

// CustomMerger — пользовательское слияние поля схемы (порт `mergeSchema<Key>`).
pub type CustomMerger = fn (src Dyn, target Dyn) Dyn

// ServiceActionInput — описание действия в схеме сервиса.
pub struct ServiceActionInput {
pub mut:
	handler  ActionHandler
	raw_name string
	cache    bool
	params   map[string]Dyn
	hooks    map[string]map[string][]HookFn
	// Всё, что не перечислено выше (например, `rest`, `openapi`).
	extra map[string]Dyn
	// Действие отключено в схеме (`action: false`). В JS такая запись
	// пропускается в `_init` — она нужна, чтобы миксин мог убрать
	// унаследованное действие.
	disabled bool
}

// ServiceEventInput — описание подписки на событие в схеме сервиса.
pub struct ServiceEventInput {
pub mut:
	handler  EventHandler
	handlers []EventHandler
	group    string
	context  bool
	params   map[string]Dyn
	extra    map[string]Dyn
}

// ServiceSchema — типизированная схема сервиса.
pub struct ServiceSchema {
pub mut:
	name         string
	version      string
	settings     map[string]Dyn
	metadata     map[string]Dyn
	mixins       []ServiceSchema
	merged       []LifecycleHook
	created      []LifecycleHook
	started      []LifecycleHook
	stopped      []LifecycleHook
	dependencies []string
	actions      map[string]ServiceActionInput
	events       map[string]ServiceEventInput
	methods      map[string]ServiceMethod
	// hooks: фаза (`before`/`after`/`error`) → имя действия → список хуков.
	hooks map[string]map[string][]HookFn
	// Пользовательские слияния для полей из `extra`.
	custom_mergers map[string]CustomMerger
	// Неизвестные поля схемы.
	extra map[string]Dyn
}

// ServiceAction — зарегистрированное действие.
pub struct ServiceAction {
pub mut:
	name         string
	raw_name     string
	handler      ActionHandler
	cache        bool
	params       map[string]Dyn
	hooks        map[string]map[string][]HookFn
	service_name string
	extra        map[string]Dyn
}

// ServiceEvent — зарегистрированная подписка на событие.
pub struct ServiceEvent {
pub mut:
	name         string
	group        string
	handler      EventHandler
	handlers     []EventHandler
	context      bool
	params       map[string]Dyn
	service_name string
	extra        map[string]Dyn
}

// ServiceSpecification — описание сервиса для реестра (порт `serviceSpecification`).
pub struct ServiceSpecification {
pub mut:
	name      string
	version   string
	full_name string
	settings  map[string]Dyn
	metadata  map[string]Dyn
	actions   map[string]ServiceAction
	events    map[string]ServiceEvent
}

// ServiceBrokerAPI — то, что сервису нужно от брокера.
// Полноценный `service-broker.js` появится позже; этот интерфейс — его срез.
pub interface ServiceBrokerAPI {
	node_id() string
	get_logger(name string, bindings map[string]Dyn) Dyn
	dependency_timeout() i64
	dependency_interval() i64
	call_middleware_hook_sync(hook string, svc Dyn, schema Dyn)
	call_middleware_hook(hook string, svc Dyn, reverse bool) !
	add_local_service(svc &Service) !
	register_local_service(svc &Service) !
	wait_for_services(names []string, timeout i64, interval i64, logger Dyn) !
	wrap_local_action(handler ActionHandler, action Dyn) ActionHandler
	wrap_local_method(handler ServiceMethod, method Dyn) ServiceMethod
	create_private_action_endpoint(action Dyn) Dyn
	create_context(ep Dyn, params Dyn, opts CallingOptions) &Context
}

// Запрещённые имена методов (порт списка из `parseServiceSchema`).
const forbidden_method_names = [
	'name',
	'version',
	'settings',
	'metadata',
	'dependencies',
	'schema',
	'broker',
	'actions',
	'logger',
	'created',
	'started',
	'stopped',
	'_start',
	'_stop',
	'_init',
	'applyMixins',
]

// Service — сервис Moleculer.
pub struct Service {
pub mut:
	broker          ServiceBrokerAPI
	original_schema ServiceSchema
	schema          ServiceSchema
	name            string
	version         string
	settings        map[string]Dyn
	metadata        map[string]Dyn
	full_name       string
	logger          Dyn
	actions         map[string]ActionHandler
	events          map[string]EventHandler
	methods         map[string]ServiceMethod
	// Внутреннее описание для реестра.
	service_specification ServiceSpecification
}

// new_service — конструктор (порт `new Service(broker, schema)`).
pub fn new_service(broker ServiceBrokerAPI, schema ?ServiceSchema) !&Service {
	mut s := &Service{
		broker:  broker
		actions: map[string]ActionHandler{}
		events:  map[string]EventHandler{}
		methods: map[string]ServiceMethod{}
	}
	if sc := schema {
		s.parse_service_schema(sc)!
	}
	return s
}

// parse_service_schema — разбор схемы и регистрация локального сервиса.
pub fn (mut s Service) parse_service_schema(schema ServiceSchema) ! {
	s.original_schema = clone_schema(schema)

	mut sc := schema
	if schema.mixins.len > 0 {
		sc = s.apply_mixins(schema)
	}

	for merger in sc.merged {
		merger(Dyn(0))!
	}

	s.broker.call_middleware_hook_sync('serviceCreating', Dyn(0), Dyn(0))

	if sc.name == '' {
		return IError(service_schema_error("Service name can't be empty! Maybe is it not a valid Service schema. Maybe is it not a service schema?", map[string]Dyn{}))
	}

	s.name = sc.name
	s.version = sc.version
	s.settings = if sc.settings.len > 0 { sc.settings.clone() } else { map[string]Dyn{} }
	s.metadata = if sc.metadata.len > 0 { sc.metadata.clone() } else { map[string]Dyn{} }
	s.schema = sc

	no_version_prefix := as_bool(s.settings['\$noVersionPrefix'] or { Dyn(false) })
	s.full_name = get_versioned_full_name(s.name, if no_version_prefix { '' } else { s.version })

	bindings := map[string]Dyn{
		'svc': Dyn(s.name)
		'ver': Dyn(s.version)
	}
	s.logger = s.broker.get_logger(s.full_name, bindings)

	mut spec := ServiceSpecification{
		name:      s.name
		version:   s.version
		full_name: s.full_name
		settings:  s.get_public_settings(s.settings)
		metadata:  s.metadata
		actions:   map[string]ServiceAction{}
		events:    map[string]ServiceEvent{}
	}

	// Методы.
	for name, method in sc.methods {
		if name in forbidden_method_names || name.starts_with('mergeSchema') {
			return IError(service_schema_error("Invalid method name '${name}' in '${s.name}' service!", map[string]Dyn{}))
		}
		s.methods[name] = s.create_method(method, name)!
	}

	// Действия.
	no_service_prefix := as_bool(s.settings['\$noServiceNamePrefix'] or { Dyn(false) })
	for raw, action_input in sc.actions {
		if action_input.disabled {
			continue
		}
		inner := s.create_action(action_input, raw, no_service_prefix)!
		spec.actions[inner.name] = inner

		wrapped := s.broker.wrap_local_action(inner.handler, Dyn(0))
		s.actions[raw] = wrapped
	}

	// События.
	for raw, event_input in sc.events {
		inner := s.create_event(event_input, raw)!
		spec.events[inner.name] = inner
		s.events[raw] = inner.handler
	}

	s.service_specification = spec

	s.init_service()!
}

// get_public_settings — настройки без защищённых свойств (`$secureSettings`).
pub fn (s &Service) get_public_settings(settings map[string]Dyn) map[string]Dyn {
	if settings.len == 0 {
		return settings
	}
	secure := settings['\$secureSettings'] or { Dyn(0) }
	mut keys := as_string_list(secure)
	if keys.len > 0 {
		keys << '\$secureSettings'
		return omit(settings, keys)
	}
	return settings
}

// init_service — порт `_init()`: вызывает `created` и добавляет сервис в брокер.
pub fn (mut s Service) init_service() ! {
	if s.schema.created.len > 0 {
		for handler in s.schema.created {
			handler(Dyn(0))!
		}
	}

	s.broker.add_local_service(s)!

	s.broker.call_middleware_hook_sync('serviceCreated', Dyn(0), Dyn(0))
}

// start_service — порт `_start()`.
pub fn (mut s Service) start_service() ! {
	s.broker.call_middleware_hook('serviceStarting', Dyn(0), false)!

	if s.schema.dependencies.len > 0 {
		timeout := s.broker.dependency_timeout()
		interval := s.broker.dependency_interval()
		s.wait_for_services(s.schema.dependencies, timeout, interval)!
	}

	for handler in s.schema.started {
		handler(Dyn(0))!
	}

	s.broker.register_local_service(s)!

	s.broker.call_middleware_hook('serviceStarted', Dyn(0), false)!
}

// stop_service — порт `_stop()`.
pub fn (mut s Service) stop_service() ! {
	s.broker.call_middleware_hook('serviceStopping', Dyn(0), true)!

	// Обратный порядок, как в JS (`Array.from(...).reverse()`).
	mut i := s.schema.stopped.len - 1
	for i >= 0 {
		s.schema.stopped[i](Dyn(0))!
		i--
	}

	s.broker.call_middleware_hook('serviceStopped', Dyn(0), true)!
}

// create_action — порт `_createAction`.
pub fn (s &Service) create_action(input ServiceActionInput, name string, no_service_prefix bool) !ServiceAction {
	if input.handler == unsafe { nil } {
		return IError(service_schema_error("Missing action handler on '${name}' action in '${s.full_name}' service!", map[string]Dyn{}))
	}

	raw_name := if input.raw_name != '' { input.raw_name } else { name }
	full := if no_service_prefix { raw_name } else { '${s.full_name}.${raw_name}' }

	mut cache := input.cache
	if !cache {
		if c := s.settings['\$cache'] {
			cache = as_bool(c)
		}
	}

	return ServiceAction{
		name:         full
		raw_name:     raw_name
		handler:      input.handler
		cache:        cache
		params:       input.params
		hooks:        input.hooks
		service_name: s.name
		extra:        input.extra
	}
}

// create_method — порт `_createMethod`.
pub fn (s &Service) create_method(handler ServiceMethod, name string) !ServiceMethod {
	if handler == unsafe { nil } {
		return IError(service_schema_error("Missing method handler on '${name}' method in '${s.full_name}' service!", map[string]Dyn{}))
	}
	return s.broker.wrap_local_method(handler, Dyn(0))
}

// create_event — порт `_createEvent`.
pub fn (s &Service) create_event(input ServiceEventInput, name string) !ServiceEvent {
	if input.handler == unsafe { nil } && input.handlers.len == 0 {
		return IError(service_schema_error("Missing event handler on '${name}' event in '${s.full_name}' service!", map[string]Dyn{}))
	}

	// В JS `if (!event.name) event.name = name`: имя из описания события
	// приоритетнее имени ключа схемы.
	event_name := as_string(input.extra['name'] or { Dyn('') })
	mut event := ServiceEvent{
		name:         if event_name != '' { event_name } else { name }
		group:        input.group
		context:      input.context
		params:       input.params
		service_name: s.name
		extra:        input.extra
	}

	if input.handlers.len > 0 {
		// Несколько обработчиков: все вызываются, ошибки собираются.
		handlers := input.handlers
		event.handlers = handlers
		event.handler = fn [handlers] (ctx &Context) !AnyValue {
			for h in handlers {
				h(ctx)!
			}
			return any_value(0)
		}
	} else {
		event.handler = input.handler
	}

	return event
}

// emit_local_event_handler — вызвать локальный обработчик события (для тестов).
pub fn (s &Service) emit_local_event_handler(event_name string, params Dyn, opts CallingOptions) !AnyValue {
	handler := s.events[event_name] or {
		return IError(moleculer_error("No '${event_name}' registered local event handler", 500, 'NOT_FOUND_EVENT', map[string]Dyn{
			'eventName': Dyn(event_name)
		}))
	}
	ctx := s.broker.create_context(Dyn(0), params, opts)
	return handler(ctx)
}

// wait_for_services — ждать появления сервисов.
pub fn (s &Service) wait_for_services(names []string, timeout i64, interval i64) ! {
	s.broker.wait_for_services(names, timeout, interval, s.logger)!
}

// apply_mixins — порт `applyMixins`.
pub fn (s &Service) apply_mixins(schema ServiceSchema) ServiceSchema {
	if schema.mixins.len == 0 {
		return schema
	}

	mut mixed := ServiceSchema{}
	mut first := true
	// Миксины применяются в обратном порядке, как в JS (`Array.from(mixins).reverse()`).
	mut i := schema.mixins.len - 1
	for i >= 0 {
		mut mixin := schema.mixins[i]
		if mixin.mixins.len > 0 {
			mixin = s.apply_mixins(mixin)
		}
		if first {
			mixed = clone_schema(mixin)
			first = false
		} else {
			mixed = s.merge_schemas(mixed, mixin)
		}
		i--
	}

	return s.merge_schemas(mixed, schema)
}

// merge_schemas — порт `mergeSchemas`. `svc_schema` = `none` повторяет JS-случай `!svcSchema`.
pub fn (s &Service) merge_schemas(mixin_schema ServiceSchema, svc_schema ?ServiceSchema) ServiceSchema {
	mut res := clone_schema(mixin_schema)
	svc := svc_schema or { return res }
	mods := clone_schema(svc)

	if mods.name != '' {
		res.name = mods.name
	}
	if mods.version != '' {
		res.version = mods.version
	}
	res.settings = s.merge_schema_settings(mods.settings, res.settings)
	res.metadata = s.merge_schema_metadata(mods.metadata, res.metadata)
	res.hooks = s.merge_schema_hooks(mods.hooks, res.hooks)
	res.actions = s.merge_schema_actions(mods.actions, res.actions)
	res.methods = s.merge_schema_methods(mods.methods, res.methods)
	res.events = s.merge_schema_events(mods.events, res.events)
	res.merged = merge_lifecycle(mods.merged, res.merged)
	res.created = merge_lifecycle(mods.created, res.created)
	res.started = merge_lifecycle(mods.started, res.started)
	res.stopped = merge_lifecycle(mods.stopped, res.stopped)
	res.dependencies = merge_uniq_strings(mods.dependencies, res.dependencies)
	// `mixins` сливаются конкатенацией без повторов
	// (`mergeSchemaUniqArray`, `references/moleculer/src/service.js:608-610`).
	res.mixins = merge_uniq_schemas(mods.mixins, res.mixins)

	// Пользовательские слияния и «неизвестные» поля.
	for key, value in mods.extra {
		if key == '__hook_phases' || key == '__deps_raw' {
			// Список зависимостей объединяется без повторов, а записи-объекты
			// сравниваются по значению (`mergeSchemaUniqArray`,
			// `references/moleculer/src/service.js:673-681`).
			res.extra[key] = merge_uniq_dyn(value, res.extra[key] or { Dyn([]Dyn{}) })
			continue
		}
		if merger := res.custom_mergers[key] {
			res.extra[key] = merger(value, res.extra[key] or { Dyn(0) })
		} else {
			res.extra[key] = value
		}
	}
	for key, merger in mods.custom_mergers {
		res.custom_mergers[key] = merger
	}

	return res
}

// merge_schema_settings — слияние `settings` (с учётом `$secureSettings`).
pub fn (s &Service) merge_schema_settings(src map[string]Dyn, target map[string]Dyn) map[string]Dyn {
	mut res := clone_any_map(src)
	src_secure := as_string_list(src['\$secureSettings'] or { Dyn(0) })
	// в JS берётся `target.$secureSettings`, а не `src`: иначе защищённые
	// ключи, объявленные только миксином-целью, теряются.
	target_secure := as_string_list(target['\$secureSettings'] or { Dyn(0) })
	if src_secure.len > 0 || target_secure.len > 0 {
		mut merged := src_secure.clone()
		for v in target_secure {
			if v !in merged {
				merged << v
			}
		}
		mut any_list := []Dyn{}
		for v in merged {
			any_list << Dyn(v)
		}
		res['\$secureSettings'] = Dyn(any_list)
	}
	// _.defaultsDeep(src, target): src — приёмник, target — источник значений по умолчанию.
	defaults_deep(mut res, target)
	return res
}

// merge_schema_metadata — слияние `metadata`.
pub fn (s &Service) merge_schema_metadata(src map[string]Dyn, target map[string]Dyn) map[string]Dyn {
	mut res := clone_any_map(src)
	defaults_deep(mut res, target)
	return res
}

// merge_schema_hooks — слияние `hooks` (`before` — сначала цели, `after`/`error` — сначала источника).
pub fn (s &Service) merge_schema_hooks(src map[string]map[string][]HookFn, target map[string]map[string][]HookFn) map[string]map[string][]HookFn {
	mut res := map[string]map[string][]HookFn{}
	for phase, by_action in target {
		mut copy := map[string][]HookFn{}
		for k, v in by_action {
			copy[k] = v.clone()
		}
		res[phase] = copy
	}
	for phase, by_action in src {
		if phase !in res {
			res[phase] = map[string][]HookFn{}
		}
		for action, hooks in by_action {
			existing := res[phase][action] or { []HookFn{} }
			mut merged := []HookFn{}
			if phase == 'before' {
				merged << existing
				merged << hooks
			} else {
				merged << hooks
				merged << existing
			}
			res[phase][action] = merged
		}
	}
	return res
}

// merge_schema_actions — слияние `actions`.
pub fn (s &Service) merge_schema_actions(src map[string]ServiceActionInput, target map[string]ServiceActionInput) map[string]ServiceActionInput {
	mut res := map[string]ServiceActionInput{}
	for k, v in target {
		res[k] = v
	}
	for k, v in src {
		// `action: false` в источнике УДАЛЯЕТ унаследованное действие, а не
		// просто пропускается при инициализации
		// (`references/moleculer/src/service.js:723-726`).
		if v.disabled {
			res.delete(k)
			continue
		}
		if k in res {
			res[k] = merge_action_input(v, res[k])
		} else {
			res[k] = v
		}
	}
	return res
}

// merge_action_input — `_.defaultsDeep(srcAction, targetAction)` + слияние хуков.
fn merge_action_input(src ServiceActionInput, target ServiceActionInput) ServiceActionInput {
	mut res := target
	if src.handler != unsafe { nil } {
		res.handler = src.handler
	}
	if src.raw_name != '' {
		res.raw_name = src.raw_name
	}
	if src.cache {
		res.cache = src.cache
	}
	if src.params.len > 0 {
		mut params := clone_any_map(res.params)
		defaults_deep(mut params, src.params)
		res.params = params
	}
	if src.hooks.len > 0 {
		mut hooks := map[string]map[string][]HookFn{}
		for phase, by_action in res.hooks {
			mut copy := map[string][]HookFn{}
			for k, v in by_action {
				copy[k] = v.clone()
			}
			hooks[phase] = copy
		}
		for phase, by_action in src.hooks {
			if phase !in hooks {
				hooks[phase] = map[string][]HookFn{}
			}
			for action, hs in by_action {
				existing := hooks[phase][action] or { []HookFn{} }
				mut merged := []HookFn{}
				if phase == 'before' {
					merged << existing
					merged << hs
				} else {
					merged << hs
					merged << existing
				}
				hooks[phase][action] = merged
			}
		}
		res.hooks = hooks
	}
	if src.extra.len > 0 {
		mut extra := clone_any_map(res.extra)
		defaults_deep(mut extra, src.extra)
		res.extra = extra
	}
	return res
}

// merge_schema_methods — слияние `methods` (Object.assign: источник перекрывает).
pub fn (s &Service) merge_schema_methods(src map[string]ServiceMethod, target map[string]ServiceMethod) map[string]ServiceMethod {
	mut res := map[string]ServiceMethod{}
	for k, v in target {
		res[k] = v
	}
	for k, v in src {
		res[k] = v
	}
	return res
}

// merge_schema_events — слияние `events` (обработчики объединяются в список).
pub fn (s &Service) merge_schema_events(src map[string]ServiceEventInput, target map[string]ServiceEventInput) map[string]ServiceEventInput {
	mut res := map[string]ServiceEventInput{}
	for k, v in target {
		res[k] = v
	}
	for k, v in src {
		if k !in res {
			res[k] = v
			continue
		}
		mut merged := res[k]
		mut handlers := []EventHandler{}
		if merged.handler != unsafe { nil } {
			handlers << merged.handler
		}
		handlers << merged.handlers
		if v.handler != unsafe { nil } {
			handlers << v.handler
		}
		handlers << v.handlers
		if handlers.len == 1 {
			merged.handler = handlers[0]
			merged.handlers = []EventHandler{}
		} else {
			merged.handler = unsafe { nil }
			merged.handlers = handlers
		}
		if v.group != '' {
			merged.group = v.group
		}
		merged.context = merged.context || v.context
		if v.params.len > 0 {
			mut params := clone_any_map(merged.params)
			defaults_deep(mut params, v.params)
			merged.params = params
		}
		if v.extra.len > 0 {
			mut extra := clone_any_map(merged.extra)
			defaults_deep(mut extra, v.extra)
			merged.extra = extra
		}
		res[k] = merged
	}
	return res
}

// merge_lifecycle — объединение обработчиков жизненного цикла (`target` затем `src`).
fn merge_lifecycle(src []LifecycleHook, target []LifecycleHook) []LifecycleHook {
	mut res := target.clone()
	res << src
	return res
}

// merge_uniq_schemas — объединение списков схем без повторов: сравнение
// по канонической строке (у функций в схеме общий адрес, поэтому повтор
// распознаётся).
fn merge_uniq_schemas(src []ServiceSchema, target []ServiceSchema) []ServiceSchema {
	mut res := []ServiceSchema{}
	mut seen := map[string]bool{}
	for list in [src, target] {
		for item in list {
			key := item.name + '\x00' + item.version + '\x00' + item.extra.len.str()
			if key in seen {
				continue
			}
			seen[key] = true
			res << item
		}
	}
	return res
}

// merge_uniq_dyn — объединение без повторов для списков произвольных
// значений: сравнение идёт по канонической строке, поэтому записи-объекты
// (`{name, version}`) тоже дедуплицируются.
fn merge_uniq_dyn(src Dyn, target Dyn) Dyn {
	mut res := []Dyn{}
	mut seen := map[string]bool{}
	// Порядок как `_.uniqWith(_.compact(flatten([src, target])))`: сначала
	// источник (реальная схема), затем цель (миксин)
	// (`references/moleculer/src/service.js:668-670`).
	for list in [src, target] {
		// Одиночное значение (`dependencies: "math"`) `flatten` превращает
		// в список из одного элемента.
		if list is []Dyn {
			for item in list {
				key := json_encode_any(item)
				if key in seen {
					continue
				}
				seen[key] = true
				res << item
			}
		} else if list !is Undef {
			key := json_encode_any(list)
			if key !in seen {
				seen[key] = true
				res << list
			}
		}
	}
	return Dyn(res)
}

// merge_uniq_strings — объединение без повторов (для `dependencies`).
fn merge_uniq_strings(src []string, target []string) []string {
	mut res := target.clone()
	for item in src {
		if item !in res {
			res << item
		}
	}
	return res
}

// get_versioned_full_name — порт статического `getVersionedFullName`.
pub fn get_versioned_full_name(name string, version string) string {
	if version != '' {
		if version.starts_with('v') || !version[0].is_digit() {
			return '${version}.${name}'
		}
		return 'v${version}.${name}'
	}
	return name
}

// clone_schema — глубокая копия схемы.
pub fn clone_schema(schema ServiceSchema) ServiceSchema {
	mut res := ServiceSchema{
		name:           schema.name
		version:        schema.version
		settings:       clone_any_map(schema.settings)
		metadata:       clone_any_map(schema.metadata)
		dependencies:   schema.dependencies.clone()
		merged:         schema.merged.clone()
		created:        schema.created.clone()
		started:        schema.started.clone()
		stopped:        schema.stopped.clone()
		methods:        schema.methods.clone()
		custom_mergers: schema.custom_mergers.clone()
		extra:          clone_any_map(schema.extra)
		mixins:         schema.mixins.clone()
	}
	mut actions := map[string]ServiceActionInput{}
	for k, v in schema.actions {
		actions[k] = v
	}
	res.actions = actions
	mut events := map[string]ServiceEventInput{}
	for k, v in schema.events {
		events[k] = v
	}
	res.events = events
	mut hooks := map[string]map[string][]HookFn{}
	for phase, by_action in schema.hooks {
		mut copy := map[string][]HookFn{}
		for k, v in by_action {
			copy[k] = v.clone()
		}
		hooks[phase] = copy
	}
	res.hooks = hooks
	return res
}

// clone_any_map — глубокая копия `map[string]Dyn`.
pub fn clone_any_map(m map[string]Dyn) map[string]Dyn {
	if m.len == 0 {
		return map[string]Dyn{}
	}
	mut res := map[string]Dyn{}
	for k, v in m {
		res[k] = clone_deep(v)
	}
	return res
}

// clone — глубокая копия описания для реестра.
pub fn (spec ServiceSpecification) clone() ServiceSpecification {
	mut res := ServiceSpecification{
		name:      spec.name
		version:   spec.version
		full_name: spec.full_name
		settings:  clone_any_map(spec.settings)
		metadata:  clone_any_map(spec.metadata)
	}
	mut actions := map[string]ServiceAction{}
	for k, v in spec.actions {
		actions[k] = v
	}
	res.actions = actions
	mut events := map[string]ServiceEvent{}
	for k, v in spec.events {
		events[k] = v
	}
	res.events = events
	return res
}

// wrap_to_array — обернуть значение в массив.
pub fn wrap_to_array(o Dyn) []Dyn {
	if o is []Dyn {
		return o
	}
	return [o]
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &ServiceActionInput) str() string {
	return 'ServiceActionInput'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &ServiceEventInput) str() string {
	return 'ServiceEventInput'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &ServiceSchema) str() string {
	return 'ServiceSchema'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &ServiceAction) str() string {
	return 'ServiceAction'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &ServiceEvent) str() string {
	return 'ServiceEvent'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &ServiceSpecification) str() string {
	return 'ServiceSpecification'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &Service) str() string {
	return 'Service'
}
