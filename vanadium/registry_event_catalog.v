module vanadium

// Порт `src/registry/event-catalog.js` из MoleculerJS v0.15.2.
//
// EventCatalog — каталог событий: для каждой пары (имя события, группа) держит
// `EndpointList` эндпоинтов, умеет выбирать сбалансированные эндпоинты по маске
// имени, собирать список групп и вызывать локальные обработчики события.
//
// Отличия от оригинала, неизбежные в V:
//   * В JS `this.events` — массив `EndpointList`, и поиск идёт `Array.find`;
//     здесь это тоже массив (`[]&EndpointList`) — важен порядок вставки для
//     `next()`/`next_local()` и стабильности `get_balanced_endpoints`;
//   * `_.uniqBy(res, "id")` → `event_uniq_endpoints()` (сравнение по `ep.id`);
//   * `utils.uniq(...)` → `uniq()` из `vanadium/utils.v`;
//   * `emitLocalServices(ctx)` в JS возвращает `Promise.allSettled(...).then(...)`
//     с отказом при первой ошибке. В V промисов нет: метод собирает
//     `[]EventCall{ctx, endpoint, group}` и вызывает обработчики по порядку,
//     возвращая первую ошибку (`!bool`) — то же семантическое поведение
//     «упал хоть один — упало всё», но синхронно;
//   * `ctx.copy(ep)` → `Context.copy(?Dyn)` из `vanadium/context.v`;
//   * `ep.event.handler` живёт в параллельном срезе `EndpointList.schemas`
//     (см. `vanadium/registry_endpoint_list.v`), поэтому обработчик берётся
//     через `list.data_of(ep)` и ключ `handler` (fn-значение в `Dyn` не
//     помещается, поэтому передаётся `EventHandler`-поле `EventEndpoint`);
//   * `removeByService`/`remove`/`getGroups`/`getAllEndpoints` переименованы в
//     `remove_by_service`/`remove_by_node_id`/`groups_for`/`all_endpoints`;
//   * `list()` возвращает `[]map[string]Dyn` и сортирует результат по
//     `"имя|группа"` — карта в V неупорядочена.

// EventCatalog — каталог событий (порт `class EventCatalog`).
pub struct EventCatalog {
pub mut:
	// registry — реестр; `Dyn`, пока `Registry` не портирован.
	registry Dyn
	// broker — брокер; `Dyn`, пока `ServiceBroker` не портирован.
	broker Dyn
	// strategy — стратегия балансировки по умолчанию (в JS `StrategyFactory`).
	strategy EndpointStrategy
	// default_strategy_opts — аналог `registry.opts.strategyOptions`.
	default_strategy_opts map[string]Dyn
	// events — списки эндпоинтов (порядок вставки сохраняется).
	events []&EndpointList
	// handlers — обработчики событий по ключу `"<listIndex>:<endpointID>"`.
	// В JS это `ep.event.handler`; в V fn-значения не кладутся в `Dyn`, поэтому
	// они хранятся рядом, а не внутри схемы.
	handlers map[string]EventHandler
}

// new_event_catalog — конструктор
// `new EventCatalog(registry, broker, StrategyFactory)`.
pub fn new_event_catalog(registry Dyn, broker Dyn, strategy EndpointStrategy) &EventCatalog {
	return &EventCatalog{
		registry:              registry
		broker:                broker
		strategy:              strategy
		default_strategy_opts: map[string]Dyn{}
		events:                []&EndpointList{}
		handlers:              map[string]EventHandler{}
	}
}

// add — добавить событие узла/сервиса (JS `add(node, service, event)`).
// Группа — `event.group`, иначе имя сервиса.
pub fn (mut c EventCatalog) add(node &Node, service &ServiceItem, event map[string]Dyn) &EndpointList {
	event_name := as_string(event['name'] or { Dyn('') })
	mut group_name := as_string(event['group'] or { Dyn('') })
	if group_name == '' {
		group_name = service.name
	}
	mut list := c.get(event_name, group_name) or { unsafe { nil } }
	if list == unsafe { nil } {
		mut strategy := c.strategy
		if raw := event['strategy'] {
			if resolved := catalog_resolve_strategy(raw) {
				strategy = resolved
			}
		}
		mut opts := c.default_strategy_opts.clone()
		if raw := event['strategyOptions'] {
			if is_map(raw) {
				opts = as_map(raw)
			}
		}
		list = new_endpoint_list(c.registry, c.broker, event_name, group_name,
			EndpointListKind.event, strategy, opts)
		c.events << list
	}
	list.add(node, service, event)
	return list
}

// set_handler — зарегистрировать обработчик события для эндпоинта списка.
// Соответствует `ep.event.handler = fn` в JS.
pub fn (mut c EventCatalog) set_handler(list &EndpointList, ep &Endpoint, handler EventHandler) {
	c.handlers['${list.name}|${list.group}|${ep.id}'] = handler
}

// handler_for — обработчик события для эндпоинта списка.
//
// Возвращает пару, а не `?EventHandler`: в V 0.5.2 опциональный результат
// чтения fn-значения из `map[string]EventHandler` ВСЕГДА `none`, даже когда
// ключ есть (проверено на минимальной пробе). Пара `(EventHandler, bool)` и
// массив работают корректно.
pub fn (c &EventCatalog) handler_for(list &EndpointList, ep &Endpoint) (EventHandler, bool) {
	key := '${list.name}|${list.group}|${ep.id}'
	if key !in c.handlers {
		return unsafe { nil }, false
	}
	return c.handlers[key], true
}

// get — список по имени события и группе (JS `get(eventName, groupName)`).
pub fn (c &EventCatalog) get(event_name string, group_name string) ?&EndpointList {
	for list in c.events {
		if list.name == event_name && list.group == group_name {
			return list
		}
	}
	return none
}

// get_balanced_endpoints — сбалансированные эндпоинты события по маске имени
// (JS `getBalancedEndpoints(eventName, groups, ctx)`).
// Возвращает пары «эндпоинт + группа»; `groups` пустой — все группы.
pub fn (mut c EventCatalog) get_balanced_endpoints(event_name string, groups []string, ctx Dyn) []EventBalancedEndpoint {
	mut res := []EventBalancedEndpoint{}
	for list in c.events {
		ok := match(event_name, list.name)
		if !ok {
			continue
		}
		if groups.len == 0 || list.group in groups {
			if ep := list.next(ctx) {
				if ep.is_available() {
					res << EventBalancedEndpoint{
						endpoint: ep
						group:    list.group
					}
				}
			}
		}
	}
	return res
}

// EventBalancedEndpoint — пара «эндпоинт + группа» из `get_balanced_endpoints`.
pub struct EventBalancedEndpoint {
pub mut:
	endpoint &Endpoint = unsafe { nil }
	group    string
}

// groups_for — все группы, у которых есть событие с таким именем (по маске),
// в порядке первого появления (JS `getGroups` → `uniq`).
pub fn (c &EventCatalog) groups_for(event_name string) []string {
	mut out := []string{}
	for list in c.events {
		ok := match(event_name, list.name)
		if ok {
			out << list.group
		}
	}
	return uniq(out)
}

// all_endpoints — все доступные эндпоинты события по маске и группам
// (JS `getAllEndpoints(eventName, groupNames)`, дедупликация по `ep.id`).
pub fn (c &EventCatalog) all_endpoints(event_name string, group_names []string) []&Endpoint {
	mut res := []&Endpoint{}
	for list in c.events {
		ok := match(event_name, list.name)
		if !ok {
			continue
		}
		if group_names.len == 0 || list.group in group_names {
			for ep in list.get_endpoints() {
				if ep.is_available() {
					res << ep
				}
			}
		}
	}
	return event_uniq_endpoints(res)
}

// event_uniq_endpoints — дедупликация эндпоинтов по `id` (JS `_.uniqBy(res, "id")`).
fn event_uniq_endpoints(arr []&Endpoint) []&Endpoint {
	mut seen := map[string]bool{}
	mut out := []&Endpoint{}
	for ep in arr {
		if seen[ep.id] {
			continue
		}
		seen[ep.id] = true
		out << ep
	}
	return out
}

// emit_local_services — вызвать локальные обработчики события
// (порт `emitLocalServices(ctx)`).
//
// JS: для `broadcast`/`broadcastLocal` вызываются ВСЕ локальные обработчики,
// иначе — по одному на список (балансировщик `nextLocal`). Промисы заменены
// последовательным вызовом; первая ошибка прерывает и возвращается наружу —
// эквивалент `Promise.allSettled(...).then(reject на первом rejected)`.
pub fn (mut c EventCatalog) emit_local_services(ctx &Context) !bool {
	is_broadcast := ctx.event_type == 'broadcast' || ctx.event_type == 'broadcastLocal'
	sender := ctx.node_id

	for list in c.events {
		ok := match(ctx.event_name, list.name)
		if !ok {
			continue
		}
		if ctx.event_groups.len > 0 && !(list.group in ctx.event_groups) {
			continue
		}
		if is_broadcast {
			for ep in list.get_endpoints() {
				if !ep.local {
					continue
				}
				handler, has_handler := c.handler_for(list, ep)
				if !has_handler {
					continue
				}
				mut new_ctx := ctx.copy(Dyn(ep))
				new_ctx.node_id = sender
				handler(&new_ctx)!
			}
		} else {
			if ep := list.next_local(Dyn(0)) {
				handler, has_handler := c.handler_for(list, ep)
				if !has_handler {
					continue
				}
				mut new_ctx := ctx.copy(Dyn(ep))
				new_ctx.node_id = sender
				handler(&new_ctx)!
			}
		}
	}
	return true
}

// remove_by_service — удалить эндпоинты сервиса из всех списков.
pub fn (mut c EventCatalog) remove_by_service(service &ServiceItem) {
	for list in c.events {
		mut l := list
		l.remove_by_service(service)
	}
}

// remove_by_node_id — удалить эндпоинты узла у события с таким именем
// (JS `remove(eventName, nodeID)`).
pub fn (mut c EventCatalog) remove_by_node_id(event_name string, node_id string) {
	for list in c.events {
		if list.name == event_name {
			mut l := list
			l.remove_by_node_id(node_id)
		}
	}
}

// count — число списков (пар «имя + группа»).
pub fn (c &EventCatalog) count() int {
	return c.events.len
}

// EventCatalogListOptions — опции `list()` (порт `EventCatalogListOptions`).
pub struct EventCatalogListOptions {
pub mut:
	only_local     bool
	only_available bool
	skip_internal  bool
	with_endpoints bool
}

// list — отфильтрованный список событий (порт `list({...})`).
// Результат отсортирован по `"имя|группа"` — карта в V неупорядочена.
pub fn (c &EventCatalog) list(opts EventCatalogListOptions) []map[string]Dyn {
	mut res := []map[string]Dyn{}
	mut sort_keys := []string{}
	mut by_key := map[string]map[string]Dyn{}
	for list in c.events {
		if opts.skip_internal && list.name.starts_with('$') {
			continue
		}
		if opts.only_local && !list.has_local() {
			continue
		}
		if opts.only_available && !list.has_available() {
			continue
		}
		mut item := map[string]Dyn{}
		item['name'] = Dyn(list.name)
		item['group'] = Dyn(list.group)
		item['count'] = Dyn(list.count())
		item['hasLocal'] = Dyn(list.has_local())
		item['available'] = Dyn(list.has_available())
		if list.count() > 0 {
			endpoints := list.get_endpoints()
			if endpoints.len > 0 {
				item['event'] = Dyn(omit_action_fields(list.data_of(endpoints[0])))
			}
			if opts.with_endpoints {
				mut eps := []Dyn{}
				for ep in endpoints {
					mut e := map[string]Dyn{}
					e['nodeID'] = Dyn(ep.node.id)
					e['state'] = Dyn(ep.state)
					e['available'] = Dyn(ep.node.available)
					eps << Dyn(e)
				}
				item['endpoints'] = Dyn(eps)
			}
		}
		key := '${list.name}|${list.group}'
		sort_keys << key
		by_key[key] = item
	}
	sort_keys.sort()
	for key in sort_keys {
		res << by_key[key]
	}
	return res
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &EventCatalog) str() string {
	return 'EventCatalog'
}
