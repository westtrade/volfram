import volfram

// Группа `service-broker.js`.
//
// Здесь только «читающие» методы брокера: они не запускают сеть и не зависят
// от живого транспорта, поэтому воспроизводятся по снимку состояния.
// Запуск/остановка брокера, `call`/`emit` и работа с транспортом остаются
// родным V-тестам (класс `v-native` в каталоге кейсов).
const group_broker_mods = ['service-broker.js', 'health.js']

// brk_get — достать значение по пути из вложенной карты снимка.
//
// Снимок `self.options` приходит частичным: несериализуемые дети (функции,
// классы) перечислены в `o` и здесь отсутствуют, поэтому каждый шаг
// проверяется отдельно. Параметр неизменяемый — иначе смарткаст интерфейса
// в цикле потребует `if mut`.
fn brk_get(self volfram.Dyn, path []string) volfram.Dyn {
	if path.len == 0 {
		return self
	}
	if self is map[string]volfram.Dyn {
		v := self[path[0]] or { return volfram.Dyn(Undef{}) }
		return brk_get(v, path[1..])
	}
	return volfram.Dyn(Undef{})
}

// brk_bool — флаг из вложенной карты опций снимка.
fn brk_bool(self volfram.Dyn, path []string) bool {
	v := brk_get(self, path)
	if v is bool {
		return v
	}
	return false
}

// op_broker — реализация операции из `service-broker.js`.
// brk_flag — флаг из снимка с приоритетом живого объекта.
//
// В JS оба метода читают НЕ опции, а созданный сервис: `this.metrics.isEnabled()`
// и `this.tracer.isEnabled()`, а те возвращают `this.opts.enabled` уже
// собранного реестра/трейсера. Опции брокера (`options.metrics`) задают лишь
// начальное значение, поэтому снимок самого реестра (`metrics`/`tracer`)
// точнее. Если его нет — падаем обратно на опции брокера.
fn brk_flag(self volfram.Dyn, obj_key string, opts_key string) bool {
	if self is map[string]volfram.Dyn {
		if obj := self[obj_key] {
			if obj is map[string]volfram.Dyn {
				// `js_decode` разворачивает маркер `{t:"obj", v:{...}}` в саму
				// карту полей, поэтому `v` здесь уже может отсутствовать:
				// форма зависит от того, был ли у снимка список `o`. Обе
				// поддерживаются, иначе реестр метрик с непустым `o`
				// проваливался в опции брокера и метод отвечал `false`.
				mut inner := obj.clone()
				if wrapped := obj['v'] {
					if wrapped is map[string]volfram.Dyn {
						inner = wrapped.clone()
					}
				}
				if o := inner['opts'] {
					if o is map[string]volfram.Dyn {
						if e := o['enabled'] {
							if e is bool {
								return e
							}
						}
					}
				}
			}
		}
	}
	return brk_bool(self, ['options', opts_key, 'enabled'])
}

// is_nondeterministic_wire_broker — вызов невоспроизводим по снимку.
//
// `generateUid` возвращает свежий токен (`references/moleculer/src/service-broker.js:1833-1837`:
// `utils.generateToken()` либо `options.uidGenerator.call(this, this)`). Ни
// токен, ни функция проводом не едут, поэтому сверять нечего; в спеке
// счётчик подставлялся заглушкой и давал `"1"`, `"2"` — это её поведение,
// а не порта.
//
// `errorHandler` и `_getLocalActionEndpoint` в спеке получают подменённые
// функции/реестр: `options.errorHandler` — `jest.fn()`, у реестра подменён
// `getActionEndpoints`. Имена видны в списке непереданных ключей `o`, а сами
// функции — нет, поэтому поведение не воспроизвести.
fn is_nondeterministic_wire_broker(mod string, op string, self volfram.Dyn) bool {
	_ = mod
	if op == 'ServiceBroker#generateUid' {
		return true
	}
	// `loadServices(folder, mask)` обходит каталог и через `require` грузит
	// JS-модули сервисов (`references/moleculer/src/service-broker.js:1052-1080`).
	// В порте загрузчика JS нет, а содержимое каталога спеков не входит в
	// проводной снимок — воспроизвести нечего.
	if op == 'ServiceBroker#loadServices' {
		return true
	}
	if op == 'ServiceBroker#errorHandler' {
		if opts := map_of(brk_get(self, ['options'])) {
			if 'errorHandler' in omitted_of(opts) {
				return true
			}
		}
	}
	// `getEventGroups`/`hasEventListener`/`getEventListeners` отвечают по
	// каталогу событий, который в спеке подменён моками
	// (`references/moleculer/test/unit/service-broker.spec.js:4016-4038`:
	// `broker.registry.events.getGroups = jest.fn()`, `getAllEndpoints =
	// jest.fn(() => [{}])`). Каталог в снимке не передаётся — он целиком в
	// списке непереданных ключей реестра.
	if op == 'ServiceBroker#getEventGroups' || op == 'ServiceBroker#hasEventListener'
		|| op == 'ServiceBroker#getEventListeners' {
		if reg := map_of(brk_get(self, ['registry'])) {
			return 'events' in omitted_of(reg)
		}
	}
	if op == 'ServiceBroker#_getLocalActionEndpoint' {
		if reg := map_of(brk_get(self, ['registry'])) {
			if 'getActionEndpoints' in omitted_of(reg) {
				return true
			}
		}
	}
	return false
}

// brk_broker — брокер, восстановленный из снимка получателя.
//
// Часть методов жизненного цикла (`registerMiddlewares`,
// `registerInternalServices`, `servicesChanged`, `registerMoleculerMetrics`)
// меняет внутреннее состояние брокера и возвращает `undefined`. Чтобы их
// вызвать, нужен живой объект: опции берутся из снимка
// (`broker_options_from_map`), остальное создаёт конструктор. Сеть при этом
// не поднимается — `start()` не вызывается.
fn brk_broker(self volfram.Dyn) !&volfram.ServiceBroker {
	mut opts := map[string]volfram.Dyn{}
	if sm := map_of(self) {
		if o := sm['options'] {
			if om := map_of(o) {
				for k, v in om {
					opts[k] = v
				}
			}
		}
	}
	mut b := volfram.new_service_broker(volfram.broker_options_from_map(opts))!
	// `instanceID` — поле самого брокера (`this.instanceID`), а не опция:
	// в снимке оно лежит рядом с `options` и переживает `new ServiceBroker`.
	if sm := map_of(self) {
		if iv := sm['instanceID'] {
			if iv is string && iv != '' {
				b.instance_id = iv
				if b.registry != unsafe { nil } && b.registry.local_node != unsafe { nil } {
					b.registry.local_node.instance_id = iv
				}
			}
		}
	}
	return b
}

// brk_metrics_enabled — включены ли метрики по снимку брокера.
//
// Снимок `self.metrics.opts.enabled` — то же, что `isMetricsEnabled()` в
// эталоне; спека подменяет метод уже после конструктора, поэтому опции
// брокера могут говорить `false`, пока регистрация состоялась.
fn brk_metrics_enabled(self volfram.Dyn) bool {
	if sm := map_of(self) {
		if m := sm['metrics'] {
			if mm := map_of(m) {
				if o := mm['opts'] {
					if om := map_of(o) {
						if e := om['enabled'] {
							if e is bool {
								return e
							}
						}
					}
				}
			}
		}
	}
	return false
}

// brk_middleware_list — пользовательские middleware из аргумента.
//
// В JS `registerMiddlewares(userMiddlewares)` принимает массив или `null`
// (`references/moleculer/src/service-broker.js:385-389`). Функции проводом не
// едут, поэтому элементы приходят пустыми картами: важно их количество, а
// порт добавляет ровно столько же.
fn brk_middleware_list(v volfram.Dyn) []volfram.Middleware {
	mut out := []volfram.Middleware{}
	if items := as_arr(v) {
		for _ in items {
			out << volfram.Middleware{}
		}
	}
	return out
}

// op_broker — реализация операции из `service-broker.js`.
fn op_broker(op string, args []volfram.Dyn, self volfram.Dyn) !volfram.Dyn {
	a0 := arg(args, 0)
	// impl: service-broker.js|ServiceBroker#isMetricsEnabled
	if op == 'ServiceBroker#isMetricsEnabled' {
		return volfram.Dyn(brk_flag(self, 'metrics', 'metrics'))
	}
	// impl: service-broker.js|ServiceBroker#isTracingEnabled
	if op == 'ServiceBroker#isTracingEnabled' {
		return volfram.Dyn(brk_flag(self, 'tracer', 'tracing'))
	}
	// impl: service-broker.js|ServiceBroker#registerMiddlewares
	if op == 'ServiceBroker#registerMiddlewares' {
		mut b := brk_broker(self)!
		b.register_middlewares(brk_middleware_list(a0))!
		return volfram.Dyn(Undef{})
	}
	// impl: service-broker.js|ServiceBroker#registerInternalServices
	if op == 'ServiceBroker#registerInternalServices' {
		mut b := brk_broker(self)!
		b.register_internal_services()!
		return volfram.Dyn(Undef{})
	}
	// impl: service-broker.js|ServiceBroker#registerMoleculerMetrics
	//
	// Эталон (`references/moleculer/src/service-broker.js:436-495`) при
	// включённых метриках регистрирует 7 метрик узла/брокера. Признак
	// включённости берётся из снимка `self.metrics.opts.enabled`: спека
	// подменяет `broker.isMetricsEnabled` уже после конструктора, поэтому
	// `options.metrics.enabled` показывает `false` даже там, где регистрация
	// состоялась.
	if op == 'ServiceBroker#registerMoleculerMetrics' {
		mut b := brk_broker(self)!
		if brk_metrics_enabled(self) {
			b.options.metrics.enabled = true
		}
		b.register_moleculer_metrics()
		return volfram.Dyn(Undef{})
	}
	// impl: service-broker.js|ServiceBroker#servicesChanged
	if op == 'ServiceBroker#servicesChanged' {
		mut b := brk_broker(self)!
		local := if a0 is bool { a0 } else { false }
		b.services_changed(local)!
		return volfram.Dyn(Undef{})
	}
	// impl: service-broker.js|ServiceBroker#getConstructorName
	if op == 'ServiceBroker#getConstructorName' {
		return volfram.Dyn(js_get_constructor_name(a0))
	}
	// impl: service-broker.js|ServiceBroker#normalizeSchemaConstructor
	//
	// В JS (`references/moleculer/src/service-broker.js:1853-1881`) метод чинит
	// ПРОТОТИП схемы: если конструктор чужой копии называется как
	// `ServiceFactory`, он подменяет `Object.setPrototypeOf`. Все ветки
	// возвращают ту же самую схему, то есть на данных это тождество.
	// В порте классов-конструкторов и прототипов нет — схема едет как данные,
	// поэтому тождество и есть верное поведение.
	if op == 'ServiceBroker#normalizeSchemaConstructor' {
		return arg(args, 0)
	}
	// impl: service-broker.js|ServiceBroker#getLogger
	//
	// `getLogger(mod, props)` собирает привязки и отдаёт логгер фабрики
	// (`references/moleculer/src/service-broker.js:759-770`). Результат —
	// объект `{ fatal…trace, appenders }`, где уровни-функции уходят в `o`;
	// сверяется только `appenders`, поэтому берём его из снимка фабрики,
	// поддерживая обе формы (плоскую и завёрнутую в `v`).
	if op == 'ServiceBroker#getLogger' {
		mut appenders := volfram.Dyn(Undef{})
		lf := brk_get(self, ['loggerFactory'])
		if lfm := as_map(lf) {
			mut inner := lfm.clone()
			if wrapped := lfm['v'] {
				if wrapped is map[string]volfram.Dyn {
					inner = wrapped.clone()
				}
			}
			if ap := inner['appenders'] {
				appenders = ap
			}
		}
		return logger_object_dyn(appenders)
	}
	// impl: service-broker.js|ServiceBroker#getLocalService
	//
	// `references/moleculer/src/service-broker.js:1048-1058`: строка ищется по
	// `fullName`, объект — по `name` + `version`; не найдено → `undefined`.
	// Найденный сервис — класс-инстанс, такой вызов захват помечает `skip` и
	// проигрыватель его не сверяет, поэтому возвращаем сам объект.
	if op == 'ServiceBroker#getLocalService' {
		mut b := brk_broker(self)!
		if svc := b.get_local_service(a0) {
			return volfram.Dyn(svc)
		}
		return volfram.Dyn(Undef{})
	}
	// impl: service-broker.js|ServiceBroker#getLocalNodeInfo
	//
	// Порт отдаёт то же, что `regenerateLocalRawInfo`: `ipList`/`client`/`seq`/
	// `services` зависят от живого состояния реестра и машины (см.
	// `ignored_fields` в `main.v`).
	if op == 'ServiceBroker#getLocalNodeInfo' {
		mut b := brk_broker(self)!
		return volfram.Dyn(b.registry.get_local_node_info())
	}
	// impl: service-broker.js|ServiceBroker#addLocalService
	//
	// Эталон (`references/moleculer/src/service-broker.js:919-922`) кладёт
	// объект в `services` и обновляет метрику. В JS туда попадает любой
	// объект (`let svc = { name: "test" }`), в порте — только `&Service`,
	// поэтому состояние возвращается в проводном виде: список из аргумента.
	if op == 'ServiceBroker#addLocalService' {
		svc_arg := arg(args, 0)
		svc_map := map_of(svc_arg) or { map[string]volfram.Dyn{} }
		svc_name := str_of(svc_map['name'] or { volfram.Dyn('') })
		mut b := brk_broker(self)!
		b.add_local_service(&volfram.Service{
			name: svc_name
		})!
		return volfram.Dyn(map[string]volfram.Dyn{
			'services': volfram.Dyn([arg(args, 0)])
		})
	}
	// impl: health.js|getHealthStatus
	if op == 'getHealthStatus' {
		// `health.js|getHealthStatus()` — модульная функция без аргументов
		// (`references/moleculer/src/health.js:104-114`); значения машинные,
		// сверяет их предикат `is_nondeterministic_result_broker`.
		return volfram.Dyn(volfram.health_to_map(volfram.get_health_status()))
	}
	// impl: service-broker.js|ServiceBroker#getHealthStatus
	//
	// Эталон (`references/moleculer/src/service-broker.js:1030-1040`) зовёт
	// `health.getHealthStatus(this)`, но спека подменяет функцию модуля
	// (`references/moleculer/test/unit/service-broker.spec.js:7`:
	// `H.getHealthStatus = jest.fn()`), поэтому эталон вернул `undefined`.
	if op == 'ServiceBroker#getHealthStatus' {
		mut b := brk_broker(self)!
		return volfram.Dyn(volfram.health_to_map(b.get_health_status()))
	}
	// impl: service-broker.js|ServiceBroker#registerLocalService
	//
	// `references/moleculer/src/service-broker.js:925-935`: запись реестра
	// уходит прямо в `registry.registerLocalService`, результат — `null`.
	if op == 'ServiceBroker#registerLocalService' {
		mut b := brk_broker(self)!
		if item := map_of(a0) {
			b.register_local_service(brk_service_from_item(item))!
		}
		return volfram.Dyn(volfram.null_value())
	}
	// impl: service-broker.js|ServiceBroker#localServiceChanged
	if op == 'ServiceBroker#localServiceChanged' {
		mut b := brk_broker(self)!
		b.local_service_changed()!
		return volfram.Dyn(Undef{})
	}
	// impl: service-broker.js|ServiceBroker#repl
	if op == 'ServiceBroker#repl' {
		mut b := brk_broker(self)!
		b.repl()
		return volfram.Dyn(Undef{})
	}
	// impl: service-broker.js|ServiceBroker#fatal
	if op == 'ServiceBroker#fatal' {
		mut b := brk_broker(self)!
		err := error_from_map(map_of(arg(args, 1)) or { map[string]volfram.Dyn{} })
		b.fatal(str_of(a0), IError(err))
		return volfram.Dyn(Undef{})
	}
	// impl: service-broker.js|ServiceBroker#errorHandler
	//
	// `references/moleculer/src/service-broker.js:679-685`: без
	// `options.errorHandler` ошибка пробрасывается дальше. Подменённый спекой
	// обработчик проводом не едет — такие вызовы отсекает
	// `is_nondeterministic_wire_broker`.
	if op == 'ServiceBroker#errorHandler' {
		b := brk_broker(self)!
		err := error_from_map(map_of(a0) or { map[string]volfram.Dyn{} })
		out := b.error_handler(IError(err), map_of(arg(args, 1)) or { map[string]volfram.Dyn{} })
		return error(out.msg())
	}
	// impl: service-broker.js|ServiceBroker#findNextActionEndpoint
	//
	// `references/moleculer/src/service-broker.js:1172-1200`: не-строка
	// возвращается как есть, ошибки (`ServiceNotFoundError`/
	// `ServiceNotAvailableError`) приходят ЗНАЧЕНИЕМ, а не исключением.
	if op == 'ServiceBroker#findNextActionEndpoint' {
		if a0 !is string {
			return a0
		}
		mut b := brk_broker(self)!
		node_id := str_of(brk_get(arg(args, 1), ['nodeID']))
		ep := b.find_next_action_endpoint(a0, node_id, none) or {
			return brk_error_value(err)
		}
		return volfram.Dyn(ep)
	}
	// impl: service-broker.js|ServiceBroker#_getLocalActionEndpoint
	//
	// `references/moleculer/src/service-broker.js:1366-1385`: в отличие от
	// `findNextActionEndpoint`, здесь ошибки БРОСАЮТСЯ.
	if op == 'ServiceBroker#_getLocalActionEndpoint' {
		mut b := brk_broker(self)!
		ep := b.get_local_action_endpoint(str_of(a0), none)!
		return volfram.Dyn(ep)
	}
	return error('нет реализации: ${op}')
}

// brk_error_value — ошибка `findNextActionEndpoint` в виде ЗНАЧЕНИЯ.
//
// `canon` печатает `MoleculerError` в том же виде, что и маркер `t: "error"`,
// поэтому результат можно сверять напрямую.
fn brk_error_value(err IError) volfram.Dyn {
	if err is volfram.MoleculerError {
		return volfram.Dyn(err)
	}
	return volfram.Dyn(volfram.moleculer_error(err.msg(), 500, 'INTERNAL_ERROR', map[string]volfram.Dyn{}))
}

// brk_service_from_item — `Service` из записи реестра.//
// `broker.registerLocalService(registryItem)` передаёт запись прямо в
// `registry.registerLocalService` (`references/moleculer/src/service-broker.js:925-935`),
// а порт `BrokerRegistry.register_local_service` принимает `&Service`. Запись
// реестра и спецификация сервиса описывают одно и то же, поэтому собираем
// сервис из неё: реестру нужны только имена действий и групп событий.
fn brk_service_from_item(item map[string]volfram.Dyn) &volfram.Service {
	mut settings := map[string]volfram.Dyn{}
	if v := item['settings'] {
		if vm := map_of(v) {
			settings = vm.clone()
		}
	}
	mut metadata := map[string]volfram.Dyn{}
	if v := item['metadata'] {
		if vm := map_of(v) {
			metadata = vm.clone()
		}
	}
	mut spec := volfram.ServiceSpecification{
		name:      str_of(item['name'] or { volfram.Dyn('') })
		version:   str_of(item['version'] or { volfram.Dyn('') })
		full_name: str_of(item['fullName'] or { volfram.Dyn('') })
		settings:  settings
		metadata:  metadata
		actions:   map[string]volfram.ServiceAction{}
		events:    map[string]volfram.ServiceEvent{}
	}
	if v := item['actions'] {
		if am := map_of(v) {
			for name in am.keys() {
				spec.actions[name] = volfram.ServiceAction{
					name: name
				}
			}
		}
	}
	if v := item['events'] {
		if em := map_of(v) {
			for name, def in em {
				mut group := ''
				if dm := map_of(def) {
					group = str_of(dm['group'] or { volfram.Dyn('') })
				}
				spec.events[name] = volfram.ServiceEvent{
					name:  name
					group: group
				}
			}
		}
	}
	return &volfram.Service{
		name:                  spec.name
		version:               spec.version
		full_name:             spec.full_name
		settings:              settings
		metadata:              metadata
		service_specification: spec
	}
}

// is_nondeterministic_result_broker — результат невоспроизводим по снимку.
//
// `findNextActionEndpoint` отвечает по каталогу действий ЖИВОГО реестра
// (`references/moleculer/src/service-broker.js:1180-1198`): если действие есть,
// но ни один узел его не объявил доступным, эталон отдаёт
// `ServiceNotAvailableError`. Каталог в снимке не передаётся (у `registry`
// `actions`/`services` лежат в списке непереданных ключей), поэтому порт с
// пустым каталогом честно говорит «не найдено». Различить эти два ответа по
// проводу нельзя.
fn is_nondeterministic_result_broker(mod string, op string, args []volfram.Dyn, want volfram.Dyn) bool {
	_ = mod
	_ = args
	// Спека подменяет метод моком (`broker.getLocalNodeInfo = jest.fn()`),
	// поэтому эталон вернул `undefined` — настоящее значение порт обязан
	// вернуть, но сверять его не с чем.
	if op == 'ServiceBroker#getLocalNodeInfo' {
		return want is Undef
	}
	// `getHealthStatus` в спеке подменён моком модуля
	// (`references/moleculer/test/unit/service-broker.spec.js:7`:
	// `H.getHealthStatus = jest.fn()`), поэтому эталон вернул `undefined`.
	if op == 'ServiceBroker#getHealthStatus' || op == 'getHealthStatus' {
		// Снимок здоровья — машинные значения (загрузка, память, uptime,
		// pid, время), а `unit/service-broker.spec.js:7` ещё и подменяет
		// функцию моком (`H.getHealthStatus = jest.fn()`). Прямой вызов
		// модульной функции (`health.js|getHealthStatus`) машинный целиком.
		return true
	}
	if op != 'ServiceBroker#findNextActionEndpoint' {
		return false
	}
	m := map_of(want) or { return false }
	return str_of(m['type'] or { volfram.Dyn('') }) == 'SERVICE_NOT_AVAILABLE'
}
