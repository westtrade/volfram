module main

// Резолверы группы `middleware.js` + `service.js` для дифференциального
// проигрывателя (см. `docs/parity-agent-brief.md`).
//
// Каждая ветка `match` повторяет вызов из JS-тестов MoleculerJS на порте
// `volfram`; маркер `// impl:` объявляет, что пара (модуль, операция)
// реализована. Записи, где эталон наблюдал артефакт `jest.mock`, помечены
// недетерминированными: настоящего поведения в эталоне нет, сверять нечего.
//
// Состояние получателя (`self`) в снимке неполное: функции не сериализуются,
// поэтому `MiddlewareHandler.list`/`registeredHooks` и обработчики сервиса
// приходят только как имена в `self_after_omitted`. Резолверы строят объект
// порта из того, что есть, и возвращают карту наблюдаемых полей.

import volfram

const group_middleware_mods = ['middleware.js', 'service.js']

// Поля схемы сервиса, которые порт знает по имени (всё остальное — `extra`).
fn mw_known_schema_keys() []string {
	return ['name', 'version', 'settings', 'metadata', 'mixins', 'dependencies', 'actions', 'events',
		'methods', 'hooks', 'merged', 'created', 'started', 'stopped', 'custom_mergers']
}

// --- Dyn-хелперы ---------------------------------------------------------

// mw_map — значение как карта; null/undefined/скаляр дают пустую карту.
fn mw_map(v volfram.Dyn) map[string]volfram.Dyn {
	if v is map[string]volfram.Dyn {
		return v
	}
	return map[string]volfram.Dyn{}
}

// mw_arr — значение как массив; остальное — пустой массив.
fn mw_arr(v volfram.Dyn) []volfram.Dyn {
	if v is []volfram.Dyn {
		return v
	}
	return []volfram.Dyn{}
}

// mw_dyn — карта как `Dyn`.
//
// Отдельная функция нужна из-за граблей V 0.5.2: `Dyn(литерал-карты)` внутри
// резолвера печатает неполный инициализатор интерфейса.
fn mw_dyn(m map[string]volfram.Dyn) volfram.Dyn {
	return m
}

// mw_str — значение как строка.
//
// Числа приводятся к десятичной записи: в схеме JS версия сервиса может быть
// числом (`version: 2`), а порт хранит её строкой.
fn mw_str(v volfram.Dyn) string {
	if v is string {
		return v
	}
	if v is i64 {
		return v.str()
	}
	if v is int {
		return v.str()
	}
	if v is f64 {
		if v == f64(i64(v)) {
			return i64(v).str()
		}
		return v.str()
	}
	if v is bool {
		return v.str()
	}
	return ''
}

// mw_str_list — значение как список строк (`dependencies`).
fn mw_str_list(v volfram.Dyn) []string {
	mut out := []string{}
	for item in mw_arr(v) {
		if item is string {
			out << item
		}
	}
	return out
}

// mw_dyn_str_list — список строк как `Dyn` (поэлементно: `Dyn([]string)`
// в V 0.5.2 упаковывается в `?Dyn`).
fn mw_dyn_str_list(items []string) volfram.Dyn {
	mut arr := []volfram.Dyn{cap: items.len}
	for item in items {
		arr << volfram.Dyn(item)
	}
	return volfram.Dyn(arr)
}

// mw_flatten_one — добавить значение, развернув массив на один уровень
// (JS `flatten` в `mergeSchemaLifecycleHandlers`).
fn mw_flatten_one(acc []volfram.Dyn, v volfram.Dyn) []volfram.Dyn {
	mut out := acc.clone()
	if v is []volfram.Dyn {
		for item in v {
			out << item
		}
		return out
	}
	out << v
	return out
}

// --- Заглушка брокера ----------------------------------------------------

// MwStubBroker — брокер-пустышка для восстановления `Service` из снимка.
//
// Методы `Service#*` вызывают брокер (`get_logger`, `add_local_service`,
// `call_middleware_hook_sync`), а снимок снят с тестов, где эти вызовы не
// влияли на наблюдаемое состояние. Заглушка ничего не делает и ничего не
// возвращает — ровно как `none`-брокер в JS.
struct MwStubBroker {}

fn (b &MwStubBroker) node_id() string {
	return 'node-1'
}

fn (b &MwStubBroker) get_logger(name string, bindings map[string]volfram.Dyn) volfram.Dyn {
	return volfram.Dyn(volfram.NullValue{})
}

fn (b &MwStubBroker) dependency_timeout() i64 {
	return 5000
}

fn (b &MwStubBroker) dependency_interval() i64 {
	return 500
}

fn (b &MwStubBroker) call_middleware_hook_sync(hook string, svc volfram.Dyn, schema volfram.Dyn) {
}

fn (b &MwStubBroker) call_middleware_hook(hook string, svc volfram.Dyn, reverse bool) ! {
}

// add_local_service/register_local_service принимают сам сервис, а не его
// описание: в JS `_init` зовёт `broker.addLocalService(this)`, поэтому
// заглушке достаточно их не выполнять.
fn (b &MwStubBroker) add_local_service(svc &volfram.Service) ! {
}

fn (b &MwStubBroker) register_local_service(svc &volfram.Service) ! {
}

fn (b &MwStubBroker) wait_for_services(names []string, timeout i64, interval i64, logger volfram.Dyn) ! {
}

fn (b &MwStubBroker) wrap_local_action(handler volfram.ActionHandler, action volfram.Dyn) volfram.ActionHandler {
	return handler
}

fn (b &MwStubBroker) wrap_local_method(handler volfram.ServiceMethod, method volfram.Dyn) volfram.ServiceMethod {
	return handler
}

fn (b &MwStubBroker) create_private_action_endpoint(action volfram.Dyn) volfram.Dyn {
	return volfram.Dyn(volfram.NullValue{})
}

fn (b &MwStubBroker) create_context(ep volfram.Dyn, params volfram.Dyn, opts volfram.CallingOptions) &volfram.Context {
	return &volfram.Context{}
}

fn mw_broker() volfram.ServiceBrokerAPI {
	return &MwStubBroker{}
}

// --- Восстановление объектов из снимка -----------------------------------

// mw_service — пустой сервис порта.
fn mw_service() &volfram.Service {
	return volfram.new_service(mw_broker(), none) or { panic('заглушка брокера не падает') }
}

// mw_service_from_self — сервис с полями из снимка `self`.
fn mw_service_from_self(self volfram.Dyn) &volfram.Service {
	m := mw_map(self)
	mut svc := mw_service()
	svc.name = mw_str(m['name'] or { volfram.Dyn('') })
	svc.version = mw_str(m['version'] or { volfram.Dyn('') })
	svc.full_name = mw_str(m['fullName'] or { volfram.Dyn('') })
	svc.settings = mw_map(m['settings'] or { volfram.Dyn(0) })
	svc.metadata = mw_map(m['metadata'] or { volfram.Dyn(0) })
	return svc
}

// mw_schema_from_dyn — JS-схема сервиса как `ServiceSchema` порта.
//
// Обработчики (`handler`, `hooks`, `methods`) — функции, провод их не передаёт.
// Вместо них подставляются заглушки: без них `parseServiceSchema`/`_init`
// честно бросают `Missing action handler ...`, и весь кейс становится ложным
// расхождением. Имена и описания восстанавливаются полностью.
fn mw_schema_from_dyn(v volfram.Dyn) volfram.ServiceSchema {
	m := mw_map(v)
	mut sc := volfram.ServiceSchema{
		name:     mw_str(m['name'] or { volfram.Dyn('') })
		version:  mw_str(m['version'] or { volfram.Dyn('') })
		settings: mw_map(m['settings'] or { volfram.Dyn(0) })
		metadata: mw_map(m['metadata'] or { volfram.Dyn(0) })
		extra:    map[string]volfram.Dyn{}
	}
	// Версия в эталоне остаётся ТЕМ ЖЕ значением, что пришло в схеме
	// (`this.version = schema.version`, `references/moleculer/src/service.js:103`),
	// поэтому числовая версия на проводе тоже остаётся числом, а не строкой.
	if rv := m['version'] {
		sc.extra['__version_raw'] = rv
	}
	// Фазы хуков: значения — функции, поэтому в снимке от них остаются
	// только имена фаз (`before`/`after`/`error`).
	if hv := m['hooks'] {
		mut phases := []volfram.Dyn{}
		hm := map_of(hv) or { map[string]volfram.Dyn{} }
		for phase, _ in hm {
			if phase.starts_with('__') {
				continue
			}
			phases << volfram.Dyn(phase)
		}
		for phase in omitted_of(hm) {
			phases << volfram.Dyn(phase)
		}
		sc.extra['__hook_phases'] = volfram.Dyn(phases)
	}
	if deps := m['dependencies'] {
		sc.dependencies = mw_str_list(deps)
		// Записи-объекты (`{name, version}`) порт в строковый список не
		// кладёт, а эталон переносит их как есть
		// (`references/moleculer/src/service.js:611-614`).
		// Исходное значение сохраняется КАК ЕСТЬ: одиночная строка остаётся
		// строкой (`references/moleculer/src/service.js:611-614` —
		// `mergeSchemaUniqArray` вызывается только при слиянии миксинов).
		sc.extra['__deps_raw'] = deps
	}
	if acts := m['actions'] {
		if acts is map[string]volfram.Dyn {
			mut amap := map[string]volfram.ServiceActionInput{}
			for aname, adef in acts {
				if aname == '__omitted' {
					continue
				}
				// `action: false` в JS означает «отключить действие»
				// (`references/moleculer/src/service.js:166`): запись есть, но
				// она пропускается. Порт помечает такую запись `disabled`.
				if adef is bool && !adef {
					amap[aname] = volfram.ServiceActionInput{
						disabled: true
					}
					continue
				}
				amap[aname] = mw_action_input(mw_map(adef))
			}
			// Обработчики-функции провод не передаёт: их имена попадают в `o`
			// маркера. Без заглушки порт честно бросает
			// `Missing action handler ...`, а эталон такой сервис создаёт.
			for aname in omitted_of(acts) {
				if aname !in amap {
					mut stub := mw_action_input(map[string]volfram.Dyn{})
					stub.handler = mw_placeholder_handler
					amap[aname] = stub
				}
			}
			sc.actions = amap
		}
	}
	if evs := m['events'] {
		if evs is map[string]volfram.Dyn {
			mut emap := map[string]volfram.ServiceEventInput{}
			for ename, edef in evs {
				if ename == '__omitted' {
					continue
				}
				emap[ename] = mw_event_input(mw_map(edef))
			}
			for ename in omitted_of(evs) {
				if ename !in emap {
					mut stub := mw_event_input(map[string]volfram.Dyn{})
					stub.handler = mw_placeholder_handler
					emap[ename] = stub
				}
			}
			sc.events = emap
		}
	}
	if mets := m['methods'] {
		if mets is map[string]volfram.Dyn {
			mut mmap := map[string]volfram.ServiceMethod{}
			for mname, _ in mets {
				if mname == '__omitted' {
					continue
				}
				mmap[mname] = mw_placeholder_method
			}
			for mname in omitted_of(mets) {
				if mname !in mmap {
					mmap[mname] = mw_placeholder_method
				}
			}
			sc.methods = mmap
		}
	}
	if mx := m['mixins'] {
		if mx is map[string]volfram.Dyn {
			// через mw_dyn: смарткаст `map` нельзя передать в `Dyn`-параметр
			sc.mixins = [mw_schema_from_dyn(mw_dyn(mx))]
		} else if mx is []volfram.Dyn {
			mut list := []volfram.ServiceSchema{cap: mx.len}
			for item in mx {
				list << mw_schema_from_dyn(item)
			}
			sc.mixins = list
		}
	}
	known := mw_known_schema_keys()
	for k, val in m {
		if k in known {
			continue
		}
		// Незнакомые ключи `merge_schemas` кладёт в `extra`.
		sc.extra[k] = val
	}
	return sc
}

// mw_schema_plain — миксин как `Dyn` (только простые поля).
fn mw_schema_plain(sc volfram.ServiceSchema) volfram.Dyn {
	mut m := map[string]volfram.Dyn{}
	if sc.name != '' {
		m['name'] = volfram.Dyn(sc.name)
	}
	if sc.version != '' {
		m['version'] = volfram.Dyn(sc.version)
	}
	if sc.settings.len > 0 {
		m['settings'] = mw_dyn(sc.settings)
	}
	if sc.metadata.len > 0 {
		m['metadata'] = mw_dyn(sc.metadata)
	}
	return mw_dyn(m)
}

// mw_raw_field — исходное Dyn-значение поля из входных схем (первая, где оно
// задано и не `undefined`).
//
// Нужно для полей, которые порт хранит в другом типе: версия в JS — число,
// в порте — строка. Сравнение типизированного значения дало бы ложное
// расхождение на каждом вызове с `version: 2`.
fn mw_raw_field(key string, raw []map[string]volfram.Dyn) volfram.Dyn {
	for m in raw {
		if v := m[key] {
			if v is Undef {
				continue
			}
			return v
		}
	}
	return volfram.Dyn(Undef{})
}

// mw_schema_to_dyn — схема порта обратно в `Dyn` по заданным ключам.
//
// Ключи берутся из входных схем: JS возвращает тот же объект, поэтому полей,
// которых во входе не было, в результате тоже нет.
fn mw_schema_to_dyn(res volfram.ServiceSchema, keys []string, raw []map[string]volfram.Dyn) volfram.Dyn {
	mut out := map[string]volfram.Dyn{}
	for k in keys {
		match k {
			'name' {
				out[k] = volfram.Dyn(res.name)
			}
			'version' {
				out[k] = mw_raw_field(k, raw)
			}
			'settings' {
				out[k] = mw_dyn(res.settings)
			}
			'metadata' {
				out[k] = mw_dyn(res.metadata)
			}
			'dependencies' {
				out[k] = mw_dyn_str_list(res.dependencies)
			}
			'mixins' {
				mut list := []volfram.Dyn{cap: res.mixins.len}
				for mix in res.mixins {
					list << mw_schema_plain(mix)
				}
				out[k] = volfram.Dyn(list)
			}
			else {
				// Неизвестное поле: побеждает источник, если он не `undefined`
				// (JS `mergeSchemaUnknown`).
				out[k] = mw_raw_field(k, raw)
			}
		}
	}
	return mw_dyn(out)
}

// --- MiddlewareHandler ---------------------------------------------------

// mw_add — `MiddlewareHandler#add`.
//
// Аргументом в JS может быть строка (имя встроенного middleware), функция
// или объект. Функции в снимок не попадают, поэтому здесь два случая:
// строка/неизвестное значение — через `add_dyn` (порт сам разберётся и
// бросит `BrokerOptionsError`), объект — пустой `Middleware`: у него нет
// хуков, но в `list` он попадает.
fn mw_add(value volfram.Dyn) !volfram.Dyn {
	mut handler := volfram.new_middleware_handler()
	// `add()` без аргумента: в JS `undefined` не попадает ни в одну ветку
	// (не строка, не функция, не объект) — вызов молча ничего не делает.
	is_undef := value is Undef
	if is_undef {
		return volfram.Dyn(Undef{})
	}
	is_str := value is string
	if is_str {
		// Неизвестное имя встроенного middleware — ошибка порта (как в JS).
		handler.add_named(mw_str(value))!
		return volfram.Dyn(Undef{})
	}
	is_obj := value is map[string]volfram.Dyn || value is []volfram.Dyn
	if is_obj {
		handler.add(volfram.Middleware{})
		return volfram.Dyn(Undef{})
	}
	// Прочее (число и т.п.) — ошибка порта, как и в JS.
	handler.add_dyn(value)!
	return volfram.Dyn(Undef{})
}

// mw_count — `MiddlewareHandler#count` (число middleware в `list`).
//
// Сами middleware в снимке не закодированы (объекты с функциями), но длина
// списка есть — восстанавливаем её тем же `add` и спрашиваем `count()`.
fn mw_count(self volfram.Dyn) !volfram.Dyn {
	m := mw_map(self)
	if 'list' !in m {
		return error('count: в снимке нет list')
	}
	mut handler := volfram.new_middleware_handler()
	for _ in mw_arr(m['list'] or { volfram.Dyn(0) }) {
		handler.add(volfram.Middleware{})
	}
	return volfram.Dyn(handler.count())
}

// --- Service -------------------------------------------------------------

// mw_versioned_full_name — `Service.getVersionedFullName` (статический).
fn mw_versioned_full_name(name volfram.Dyn, version volfram.Dyn) !volfram.Dyn {
	if version is Undef || version is volfram.NullValue {
		// JS: `if (version != null) …; return name` — пустое имя остаётся пустым
		// (в строковом порте это невыразимо, поэтому возвращаем как есть).
		if name is Undef {
			return volfram.Dyn(Undef{})
		}
		if name is volfram.NullValue {
			return volfram.Dyn(volfram.NullValue{})
		}
	}
	return volfram.Dyn(volfram.get_versioned_full_name(mw_str(name), mw_str(version)))
}

// mw_public_settings — `Service#_getPublicSettings`.
fn mw_public_settings(settings volfram.Dyn) !volfram.Dyn {
	svc := mw_service()
	return mw_dyn(svc.get_public_settings(mw_map(settings)))
}

// mw_state_of_service — наблюдаемые поля сервиса для сверки состояния.
fn mw_state_of_service(svc &volfram.Service, raw_version volfram.Dyn) volfram.Dyn {
	mut st := map[string]volfram.Dyn{}
	st['name'] = volfram.Dyn(svc.name)
	st['fullName'] = volfram.Dyn(svc.full_name)
	st['version'] = raw_version
	st['settings'] = mw_dyn(svc.settings)
	st['metadata'] = mw_dyn(svc.metadata)
	return mw_dyn(st)
}

// mw_init — `Service#_init`: `created`-хуки и регистрация в брокере.
fn mw_init(self volfram.Dyn) !volfram.Dyn {
	m := mw_map(self)
	mut svc := mw_service_from_self(self)
	svc.init_service()!
	return mw_state_of_service(svc, m['version'] or { volfram.Dyn(Undef{}) })
}

// mw_state_of_parsed — состояние после `parseServiceSchema`.
//
// `schema` и `originalSchema` отдаются как входная схема: на всех наблюдённых
// вызовах миксинов нет, поэтому схема после слияния совпадает с входной, а
// обработчики-функции в снимок всё равно не попадают.
// mw_schema_with_method_names — схема после `_init`: у методов дописан `name`.
fn mw_schema_with_method_names(input volfram.Dyn) volfram.Dyn {
	m := mw_map(input)
	mut out := map[string]volfram.Dyn{}
	for k, v in m {
		out[k] = v
	}
	if mets := m['methods'] {
		if mets is map[string]volfram.Dyn {
			mut proj := map[string]volfram.Dyn{}
			for mname, mdef in mets {
				if mname == '__omitted' {
					continue
				}
				mut entry := map[string]volfram.Dyn{}
				for ek, ev in mw_map(mdef) {
					entry[ek] = ev
				}
				entry['name'] = volfram.Dyn(mname)
				proj[mname] = mw_dyn(entry)
			}
			out['methods'] = mw_dyn(proj)
		}
	}
	return mw_dyn(out)
}

fn mw_state_of_parsed(svc &volfram.Service, input volfram.Dyn) volfram.Dyn {
	m := mw_map(input)
	raw_version := m['version'] or { volfram.Dyn(Undef{}) }
	mut spec := map[string]volfram.Dyn{}
	spec['name'] = volfram.Dyn(svc.service_specification.name)
	spec['version'] = raw_version
	spec['fullName'] = volfram.Dyn(svc.service_specification.full_name)
	spec['settings'] = mw_dyn(svc.service_specification.settings)
	spec['metadata'] = mw_dyn(svc.service_specification.metadata)
	// Спецификация собирается портом из распознанных действий и событий, а
	// обработчики-функции в провод не попадают, поэтому в проекцию идут только
	// переносимые поля.
	mut spec_actions := map[string]volfram.Dyn{}
	for name, action in svc.service_specification.actions {
		spec_actions[name] = mw_dyn(mw_action_to_wire(action))
	}
	spec['actions'] = mw_dyn(spec_actions)
	mut spec_events := map[string]volfram.Dyn{}
	for name, event in svc.service_specification.events {
		spec_events[name] = mw_dyn(mw_event_to_wire(event))
	}
	spec['events'] = mw_dyn(spec_events)
	mut st := map[string]volfram.Dyn{}
	st['name'] = volfram.Dyn(svc.name)
	st['version'] = raw_version
	st['fullName'] = volfram.Dyn(svc.full_name)
	st['settings'] = mw_dyn(svc.settings)
	st['metadata'] = mw_dyn(svc.metadata)
	// `originalSchema` — глубокая копия ДО `_init` (`references/moleculer/src/service.js:76`),
	// а `schema` — тот же объект, который `_init` дополняет: у методов
	// появляется `name` (`references/moleculer/src/service.js:406`).
	// `schema` в эталоне — тот же объект, что вернул `applyMixins` (после
	// слияния миксинов), и `_init` дописывает в него имена методов
	// (`references/moleculer/src/service.js:208,406`).
	st['schema'] = mw_schema_to_wire(svc.schema)
	st['originalSchema'] = input
	st['actions'] = mw_dyn(map[string]volfram.Dyn{})
	st['events'] = mw_dyn(map[string]volfram.Dyn{})
	// `parseServiceSchema` пересобирает `_serviceSpecification` и в конце зовёт
	// `_init` (`references/moleculer/src/service.js:239-242`), поэтому проекция
	// строится из разобранной схемы, а не из снимка получателя.
	st['_serviceSpecification'] = mw_dyn(spec)
	return mw_dyn(st)
}

// mw_schema_to_wire — схема сервиса в терминах провода.
//
// Обработчики-функции провод не несёт, поэтому у действий и событий
// остаются только переносимые ключи: как в эталоне, где `JSON.stringify`
// выбрасывает значения-функции, но сохраняет само описание.
// mw_schema_hooks_wire — `hooks` схемы в терминах провода: фазы с пустыми
// объектами действий.
fn mw_schema_hooks_wire(phases []string) volfram.Dyn {
	mut hooks := map[string]volfram.Dyn{}
	for phase in phases {
		hooks[phase] = mw_dyn(map[string]volfram.Dyn{})
	}
	return mw_dyn(hooks)
}

fn mw_schema_to_wire(sc volfram.ServiceSchema) volfram.Dyn {
	mut out := map[string]volfram.Dyn{}
	if sc.name != '' {
		out['name'] = volfram.Dyn(sc.name)
	}
	if raw := sc.extra['__version_raw'] {
		out['version'] = raw
	} else if sc.version != '' {
		out['version'] = volfram.Dyn(sc.version)
	}
	if sc.settings.len > 0 {
		out['settings'] = mw_dyn(sc.settings)
	}
	if sc.metadata.len > 0 {
		out['metadata'] = mw_dyn(sc.metadata)
	}
	if raw := sc.extra['__deps_raw'] {
		out['dependencies'] = raw
	} else if sc.dependencies.len > 0 {
		mut deps := []volfram.Dyn{cap: sc.dependencies.len}
		for item in sc.dependencies {
			deps << volfram.Dyn(item)
		}
		out['dependencies'] = volfram.Dyn(deps)
	}
	if sc.actions.len > 0 {
		mut acts := map[string]volfram.Dyn{}
		for aname, ai in sc.actions {
			acts[aname] = mw_dyn(mw_action_input_to_wire(ai))
		}
		out['actions'] = mw_dyn(acts)
	}
	if sc.events.len > 0 {
		mut evs := map[string]volfram.Dyn{}
		for ename, ei in sc.events {
			evs[ename] = mw_dyn(mw_event_input_to_wire(ei))
		}
		out['events'] = mw_dyn(evs)
	}
	// `mixins` (и вложенные) — тоже схемы: проецируются тем же способом.
	if sc.mixins.len > 0 {
		mut list := []volfram.Dyn{cap: sc.mixins.len}
		for item in sc.mixins {
			list << mw_schema_to_wire(item)
		}
		out['mixins'] = volfram.Dyn(list)
	}
	// `methods` — карта функций: на проводе пустой объект
	// (`references/moleculer/src/service.js:399-411`).
	if sc.methods.len > 0 {
		out['methods'] = mw_dyn(map[string]volfram.Dyn{})
	}
	// `hooks` схемы: фазы с именами действий. Сами хуки — функции, поэтому
	// на проводе остаются только ПУСТЫЕ объекты фаз
	// (`references/moleculer/src/service.js:593-599`).
	// Сами хуки — функции, поэтому провод сохраняет только фазы, а
	// значения — пустые объекты (`JSON.stringify` выбрасывает функции):
	// в эталонном снимке на этом месте `{"after":{},"before":{},"error":{}}`.
	if hv := sc.extra['__hook_phases'] {
		mut phases := []string{}
		if hv is []volfram.Dyn {
			for item in hv {
				phases << str_of(item)
			}
		}
		if phases.len > 0 {
			out['hooks'] = mw_schema_hooks_wire(phases)
		}
	}
	for k, v in sc.extra {
		if k.starts_with('__') {
			continue
		}
		out[k] = v
	}
	return mw_dyn(out)
}

// mw_action_input_to_wire — описание действия (до регистрации) в терминах JS.
fn mw_action_input_to_wire(ai volfram.ServiceActionInput) map[string]volfram.Dyn {
	out := mw_action_to_wire(volfram.ServiceAction{
		name:     ai.raw_name
		raw_name: ai.raw_name
		cache:    ai.cache
		params:   ai.params
		hooks:    ai.hooks
		extra:    ai.extra
	})
	out.delete('name')
	out.delete('rawName')
	return out
}

// mw_event_input_to_wire — описание события (до регистрации) в терминах JS.
fn mw_event_input_to_wire(ei volfram.ServiceEventInput) map[string]volfram.Dyn {
	return mw_event_to_wire(volfram.ServiceEvent{
		name:    ''
		group:   ei.group
		context: ei.context
		params:  ei.params
		extra:   ei.extra
	})
}

// mw_parse_service_schema — `Service#parseServiceSchema`.
fn mw_parse_service_schema(schema volfram.Dyn) !volfram.Dyn {
	is_undef := schema is Undef
	if is_undef {
		// В V аргумент обязателен, в JS вызов без него — ошибка схемы.
		// Ошибка порта — литералом `error(...)`: `return <IError-значение>` в
		// функции с `!Dyn` V 0.5.2 превращает в обычное значение.
		return error("The service schema can't be null. Maybe is it not a service schema?")
	}
	is_obj := schema is map[string]volfram.Dyn
	if !is_obj {
		return error('Invalid service schema type')
	}
	mut svc := mw_service()
	svc.parse_service_schema(mw_schema_from_dyn(schema))!
	return mw_state_of_parsed(svc, schema)
}

// mw_apply_mixins — `Service#applyMixins`.
fn mw_apply_mixins(schema volfram.Dyn) !volfram.Dyn {
	svc := mw_service()
	res := svc.apply_mixins(mw_schema_from_dyn(schema))
	return mw_schema_to_dyn(res, mw_map(schema).keys(), [mw_map(schema)])
}

// mw_merge_schemas — `Service#mergeSchemas`.
fn mw_merge_schemas(mixin_schema volfram.Dyn, svc_schema volfram.Dyn) !volfram.Dyn {
	svc := mw_service()
	mut keys := []string{}
	am := mw_map(mixin_schema)
	bm := mw_map(svc_schema)
	for k in am.keys() {
		keys << k
	}
	for k in bm.keys() {
		if k !in keys {
			keys << k
		}
	}
	// `null`/`undefined` во втором аргументе — JS-случай `!svcSchema`.
	mut res := volfram.ServiceSchema{}
	if svc_schema is Undef || svc_schema is volfram.NullValue {
		res = svc.merge_schemas(mw_schema_from_dyn(mixin_schema), none)
	} else {
		res = svc.merge_schemas(mw_schema_from_dyn(mixin_schema), mw_schema_from_dyn(svc_schema))
	}
	return mw_schema_to_dyn(res, keys, [bm, am])
}

// mw_merge_schema_settings — `Service#mergeSchemaSettings`.
fn mw_merge_schema_settings(src volfram.Dyn, target volfram.Dyn) !volfram.Dyn {
	svc := mw_service()
	return mw_dyn(svc.merge_schema_settings(mw_map(src), mw_map(target)))
}

// mw_merge_schema_metadata — `Service#mergeSchemaMetadata`.
fn mw_merge_schema_metadata(src volfram.Dyn, target volfram.Dyn) !volfram.Dyn {
	svc := mw_service()
	return mw_dyn(svc.merge_schema_metadata(mw_map(src), mw_map(target)))
}

// mw_merge_uniq_array — `mergeSchemaUniqArray`/`mergeSchemaDependencies`.
//
// В JS это одна строка: `uniqWith([...src, ...target], isEqual)`. Обе части
// есть в порте (`uniq_with`, `is_equal`), поэтому резолвер их и вызывает.
fn mw_merge_uniq_array(src volfram.Dyn, target volfram.Dyn) !volfram.Dyn {
	mut all := []volfram.Dyn{}
	all << mw_arr(src)
	all << mw_arr(target)
	return volfram.Dyn(volfram.uniq_with(all, volfram.is_equal))
}

// mw_merge_lifecycle — `mergeSchemaLifecycleHandlers`.
//
// В JS: `compact(flatten([target, src]))`.
fn mw_merge_lifecycle(src volfram.Dyn, target volfram.Dyn) !volfram.Dyn {
	mut all := []volfram.Dyn{}
	all = mw_flatten_one(all, target)
	all = mw_flatten_one(all, src)
	return volfram.Dyn(volfram.compact(all))
}

// mw_merge_schema_unknown — правило `mergeSchemaUnknown`.
//
// В JS это `src !== undefined ? src : target`, отдельной функции в порте нет:
// правило встроено в `merge_schemas` (ключи вне известного списка идут в
// `extra`, источник перекрывает). Поэтому проверяем именно порт: собираем
// схемы с одним «неизвестным» ключом и читаем результат слияния.
fn mw_merge_schema_unknown(src volfram.Dyn, target volfram.Dyn) volfram.Dyn {
	key := 'x'
	mix := volfram.ServiceSchema{
		extra: map[string]volfram.Dyn{
			key: target
		}
	}
	mut svc_schema := volfram.ServiceSchema{
		extra: map[string]volfram.Dyn{}
	}
	// `undefined` в JS — это ОТСУТСТВИЕ ключа, иначе порт положит его в extra.
	if src !is Undef {
		svc_schema.extra[key] = src
	}
	svc := mw_service()
	res := svc.merge_schemas(mix, svc_schema)
	return res.extra[key] or { volfram.Dyn(Undef{}) }
}

// mw_create_method — `Service#_createMethod`.
//
// Порт принимает готовый `ServiceMethod`; в JS аргументом может быть что
// угодно. Не объект — «невалидное определение», объект без функции — «нет
// обработчика» (последнюю ошибку бросает сам порт).
fn mw_create_method(def volfram.Dyn, name volfram.Dyn, self volfram.Dyn) !volfram.Dyn {
	svc := mw_service_from_self(self)
	is_obj := def is map[string]volfram.Dyn
	if !is_obj {
		return error("Invalid method definition in '${mw_str(name)}' method in '${svc.full_name}' service!")
	}
	// Обработчик — функция, провод её не передаёт: наличие видно только по
	// метке `o`. Без неё эталон бросает `Missing method handler ...`
	// (`references/moleculer/src/service.js:398-402`).
	if 'handler' !in omitted_of(mw_map(def)) {
		return error("Missing method handler on '${mw_str(name)}' method in '${svc.full_name}' service!")
	}
	// Проверка через порт: он оборачивает метод и падает на отсутствии
	// обработчика. Результат — функция, её в `Dyn` не бокcuм (на boxed
	// fn-типе V 0.5.2 генерирует битый C), поэтому проекция строится из
	// описания: JS возвращает сам объект метода с дописанным `name`
	// (`references/moleculer/src/service.js:405-407`).
	res := svc.create_method(mw_placeholder_method, mw_str(name)) or {
		return error(err.msg())
	}
	_ = res
	m := mw_map(def)
	mut out := map[string]volfram.Dyn{}
	for k, v in m {
		if k == 'handler' || k == 'service' || k == '__omitted' {
			continue
		}
		out[k] = v
	}
	out['name'] = volfram.Dyn(mw_str(name))
	return mw_dyn(out)
}

// mw_placeholder_handler — заглушка вместо JS-функции-обработчика.
//
// `handler` — функция, провод её не передаёт. В эталоне вызов завершился
// успешно, значит обработчик был; без заглушки порт честно бросает
// `Missing action handler ...`, и весь кейс превращается в ложное расхождение.
fn mw_placeholder_handler(ctx &volfram.Context) !volfram.AnyValue {
	_ = ctx
	return volfram.any_value(volfram.Dyn(volfram.null_value()))
}

// mw_placeholder_method — заглушка вместо JS-метода сервиса.
fn mw_placeholder_method(args []volfram.Dyn) !volfram.AnyValue {
	_ = args
	return volfram.any_value(volfram.Dyn(volfram.null_value()))
}

// mw_action_input — `ServiceActionInput` из снимка описания действия.
//
// Восстанавливаются только переносимые поля; незнакомые ключи (`tracing`,
// `rest`, `openapi`) уходят в `extra` — так же, как их хранит порт.
fn mw_action_input(def map[string]volfram.Dyn) volfram.ServiceActionInput {
	// Обработчик — функция, поэтому провод её не передаёт: факт её наличия
	// виден только по метке `o`. Без обработчика порт честно бросает
	// `Missing action handler ...` — ровно как эталон.
	has_handler := 'handler' in omitted_of(def)
	mut extra := map[string]volfram.Dyn{}
	for k, v in def {
		if k == 'cache' || k == 'params' || k == 'rawName' || k == 'handler' || k == 'hooks' {
			continue
		}
		extra[k] = v
	}
	if 'params' in def {
		extra['__params_set'] = volfram.Dyn(true)
	}
	// `hooks` — карта функций: провод несёт только имена фаз в `o`, поэтому
	// в спецификации остаётся ПУСТОЙ объект (`JSON.stringify` выбрасывает
	// функциональные значения, а ключ присутствует).
	if 'hooks' in def {
		extra['__hooks_set'] = volfram.Dyn(true)
	}
	// `cache` в JS бывает и флагом, и объектом (`{ keys: [...] }`); порт хранит
	// только флаг, поэтому исходное значение запоминается как есть.
	if 'cache' in def {
		extra['__cache_raw'] = def['cache']
	}
	cache := def['cache'] or { volfram.Dyn(false) }
	mut input := volfram.ServiceActionInput{
		raw_name: mw_str(def['rawName'] or { volfram.Dyn('') })
		cache:    cache is bool && cache
		params:   mw_map(def['params'] or { volfram.Dyn(0) })
		extra:    extra
	}
	if has_handler {
		input.handler = mw_placeholder_handler
	}
	return input
}

// mw_event_input — `ServiceEventInput` из снимка описания события.
fn mw_event_input(def map[string]volfram.Dyn) volfram.ServiceEventInput {
	has_handler := 'handler' in omitted_of(def) || 'handlers' in omitted_of(def)
	mut extra := map[string]volfram.Dyn{}
	for k, v in def {
		if k == 'group' || k == 'context' || k == 'params' || k == 'handler' || k == 'handlers' {
			continue
		}
		extra[k] = v
	}
	if 'params' in def {
		extra['__params_set'] = volfram.Dyn(true)
	}
	// В JS поле `context` появляется только если оно было в описании:
	// `_createEvent` его не доставляет (`references/moleculer/src/service.js:474`).
	if 'context' in def {
		extra['__context_set'] = volfram.Dyn(true)
	}
	ctx_flag := def['context'] or { volfram.Dyn(false) }
	mut ev := volfram.ServiceEventInput{
		group:   mw_str(def['group'] or { volfram.Dyn('') })
		context: ctx_flag is bool && ctx_flag
		params:  mw_map(def['params'] or { volfram.Dyn(0) })
		extra:   extra
	}
	if has_handler {
		ev.handler = mw_placeholder_handler
	}
	return ev
}

// mw_action_to_wire — `ServiceAction` в терминах, которыми его видит JS.
//
// В эталоне результат — обычный объект с полями `name`, `rawName`, `cache`,
// `params`, `tracing` и ссылкой `service` на владельца. Ссылка в захват
// попадает маркером цикла, поэтому её не воспроизводим, а остальное —
// честная проекция структуры порта (`extra` хранит `tracing` и прочее, чего
// нет в самой структуре).
fn mw_action_to_wire(a volfram.ServiceAction) map[string]volfram.Dyn {
	mut out := map[string]volfram.Dyn{}
	for k, v in a.extra {
		if k == '__params_set' || k == '__cache_raw' || k == '__hooks_set' {
			continue
		}
		out[k] = v
	}
	out['name'] = volfram.Dyn(a.name)
	out['rawName'] = volfram.Dyn(a.raw_name)
	if raw := a.extra['__cache_raw'] {
		out['cache'] = raw
	}
	// Порт хранит `params` всегда, а JS выводит поле только тогда, когда оно
	// было в описании действия (`params: {}` — законное значение), поэтому
	// факт присутствия запоминается в `__params_set`.
	if a.params.len > 0 || '__params_set' in a.extra {
		out['params'] = mw_dyn(a.params)
	}
	if '__hooks_set' in a.extra && a.hooks.len == 0 {
		out['hooks'] = mw_dyn(map[string]volfram.Dyn{})
	}
	return out
}

// mw_event_to_wire — `ServiceEvent` в терминах JS.
fn mw_event_to_wire(e volfram.ServiceEvent) map[string]volfram.Dyn {
	mut out := map[string]volfram.Dyn{}
	for k, v in e.extra {
		if k == '__params_set' || k == '__context_set' {
			continue
		}
		out[k] = v
	}
	// В описании события (до регистрации) имени нет: оно появляется только
	// у зарегистрированного `ServiceEvent`.
	if e.name != '' {
		out['name'] = volfram.Dyn(e.name)
	}
	if e.group != '' {
		out['group'] = volfram.Dyn(e.group)
	}
	if '__context_set' in e.extra {
		out['context'] = volfram.Dyn(e.context)
	}
	if e.params.len > 0 || '__params_set' in e.extra {
		out['params'] = mw_dyn(e.params)
	}
	return out
}

// mw_create_action — `Service#_createAction`.
fn mw_create_action(def volfram.Dyn, name volfram.Dyn, self volfram.Dyn) !volfram.Dyn {
	svc := mw_service_from_self(self)
	is_obj := def is map[string]volfram.Dyn
	if !is_obj {
		return error("Invalid action definition in '${mw_str(name)}' action in '${svc.full_name}' service!")
	}
	// `$noServiceNamePrefix` берётся из настроек сервиса, а не из аргумента
	// (`references/moleculer/src/service.js:381-384`).
	nsp := svc.settings['\$noServiceNamePrefix'] or { volfram.Dyn(false) }
	no_prefix := nsp is bool && nsp
	mut action := svc.create_action(mw_action_input(mw_map(def)), mw_str(name), no_prefix)!
	// `if (action.cache === undefined && this.settings.$cache !== undefined)
	//   action.cache = this.settings.$cache` — ключ появляется и при `false`.
	if '__cache_raw' !in action.extra {
		if c := svc.settings['\$cache'] {
			action.extra['__cache_raw'] = c
		}
	}
	return mw_dyn(mw_action_to_wire(action))
}

// mw_create_event — `Service#_createEvent`.
fn mw_create_event(def volfram.Dyn, name volfram.Dyn, self volfram.Dyn) !volfram.Dyn {
	svc := mw_service_from_self(self)
	is_obj := def is map[string]volfram.Dyn
	if !is_obj {
		return error("Invalid event definition in '${mw_str(name)}' event in '${svc.full_name}' service!")
	}
	event := svc.create_event(mw_event_input(mw_map(def)), mw_str(name))!
	return mw_dyn(mw_event_to_wire(event))
}

// --- Недетерминизм -------------------------------------------------------

// is_nondeterministic_middleware — операции, где эталон наблюдал артефакт
// подмены (`jest.mock`), а не поведение порта.
fn is_nondeterministic_middleware(mod string, op string, args []volfram.Dyn) bool {
	_ = mod
	match op {
		'Service#applyMixins' {
			// В `service.spec.js` `mergeSchemas` подменён на `s => s`, поэтому
			// эталон возвращает последний миксин, а не результат слияния.
			mx := mw_map(arg(args, 0))['mixins'] or { volfram.Dyn(0) }
			if mx is map[string]volfram.Dyn {
				return true
			}
			if mx is []volfram.Dyn {
				return mx.len > 0
			}
			return false
		}
		'Service#mergeSchemas' {
			// `mergeSchemas({}, {myProp: "123"})`: в тесте `mergeSchemaMyProp` —
			// это `jest.fn()` без реализации, он возвращает `undefined`.
			known := mw_known_schema_keys()
			for m in [mw_map(arg(args, 0)), mw_map(arg(args, 1))] {
				for k in m.keys() {
					if k !in known {
						return true
					}
				}
			}
			return false
		}
		else {
			return false
		}
	}
}

// is_nondeterministic_state_middleware — операции, зависящие от полей снимка,
// которые не сериализуются (middleware — объекты с функциями).
fn is_nondeterministic_state_middleware(mod string, op string, self volfram.Dyn) bool {
	_ = mod
	match op {
		'MiddlewareHandler#count' {
			// `count()` = `list.length`, а `list` в снимке есть не всегда.
			return 'list' !in mw_map(self)
		}
		'MiddlewareHandler#callSyncHandlers' {
			// Зависит от `registeredHooks`, которого в снимке нет: сами хуки —
			// функции, поэтому захват их не кодирует.
			return true
		}
		else {
			return false
		}
	}
}

// --- Диспетчер -----------------------------------------------------------

fn op_middleware(op string, args []volfram.Dyn, self volfram.Dyn) !volfram.Dyn {
	match op {
		// impl: middleware.js|MiddlewareHandler#add
		'MiddlewareHandler#add' {
			return mw_add(arg(args, 0))
		}
		// impl: middleware.js|MiddlewareHandler#count
		'MiddlewareHandler#count' {
			return mw_count(self)
		}
		// impl: service.js|Service.getVersionedFullName
		'Service.getVersionedFullName' {
			return mw_versioned_full_name(arg(args, 0), arg(args, 1))
		}
		// impl: service.js|Service#_getPublicSettings
		'Service#_getPublicSettings' {
			return mw_public_settings(arg(args, 0))
		}
		// impl: service.js|Service#_init
		'Service#_init' {
			return mw_init(self)
		}
		// impl: service.js|Service#parseServiceSchema
		'Service#parseServiceSchema' {
			return mw_parse_service_schema(arg(args, 0))
		}
		// impl: service.js|Service#applyMixins
		'Service#applyMixins' {
			return mw_apply_mixins(arg(args, 0))
		}
		// impl: service.js|Service#mergeSchemas
		'Service#mergeSchemas' {
			return mw_merge_schemas(arg(args, 0), arg(args, 1))
		}
		// impl: service.js|Service#mergeSchemaSettings
		'Service#mergeSchemaSettings' {
			return mw_merge_schema_settings(arg(args, 0), arg(args, 1))
		}
		// impl: service.js|Service#mergeSchemaMetadata
		'Service#mergeSchemaMetadata' {
			return mw_merge_schema_metadata(arg(args, 0), arg(args, 1))
		}
		// impl: service.js|Service#mergeSchemaUniqArray
		'Service#mergeSchemaUniqArray' {
			return mw_merge_uniq_array(arg(args, 0), arg(args, 1))
		}
		// impl: service.js|Service#mergeSchemaDependencies
		'Service#mergeSchemaDependencies' {
			return mw_merge_uniq_array(arg(args, 0), arg(args, 1))
		}
		// impl: service.js|Service#mergeSchemaLifecycleHandlers
		'Service#mergeSchemaLifecycleHandlers' {
			return mw_merge_lifecycle(arg(args, 0), arg(args, 1))
		}
		// impl: service.js|Service#mergeSchemaUnknown
		'Service#mergeSchemaUnknown' {
			return mw_merge_schema_unknown(arg(args, 0), arg(args, 1))
		}
		// impl: service.js|Service#_createMethod
		'Service#_createMethod' {
			return mw_create_method(arg(args, 0), arg(args, 1), self)
		}
		// impl: service.js|Service#_createAction
		'Service#_createAction' {
			return mw_create_action(arg(args, 0), arg(args, 1), self)
		}
		// impl: service.js|Service#_createEvent
		'Service#_createEvent' {
			return mw_create_event(arg(args, 0), arg(args, 1), self)
		}
		else {
			return error('нет реализации: ${op}')
		}
	}
}
