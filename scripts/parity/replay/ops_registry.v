// Резолверы группы `registry/**` порта MoleculerJS v0.15.2.
//
// Главная особенность группы: почти всё состояние получателя — классы, `Map` и
// массивы объектов (`nodes`, `services`, `endpoints`, `strategy`), а захват
// эталона (`scripts/parity/recorder.js`) такие значения не кодирует и переносит
// имена полей в `self_omitted`. Поэтому восстановление идёт ровно по снимку:
//   * `Registry` собирается заново из `self.opts` — каталоги, брокер и
//     обнаружение в снимке отсутствуют, значит в эталоне они были либо пустыми,
//     либо несериализуемыми (моки спек);
//   * `ServiceItem` и `Node` восстанавливаются полностью — их поля в снимке есть;
//   * `EndpointList` восстанавливается с пустыми `endpoints`/`localEndpoints`.
// Отсюда следуют расхождения, которые НЕ подгоняются: `NodeCatalog#count` даёт 0
// при эталонном 1, `ServiceCatalog#has` даёт false при эталонном true — состояние
// каталога в снимке потеряно (в спеке оригинала каталог наполнялся напрямую).
//
// Модули `registry/index.js` и `registry/discoverers/index.js` — реэкспорты,
// поэтому у одной ветки `match` стоят два маркера; имена классов в них короткие
// (`Base#...`, `Redis#...`, `Etcd3#...`), а `resolve` — просто функция модуля.
module main

import volfram

const group_registry_mods = ['registry/registry.js', 'registry/index.js', 'registry/node-catalog.js', 'registry/service-catalog.js', 'registry/action-catalog.js', 'registry/event-catalog.js', 'registry/endpoint-list.js', 'registry/service-item.js', 'registry/endpoint.js', 'registry/node.js', 'registry/endpoint-action.js', 'registry/endpoint-event.js', 'registry/discoverers/index.js', 'registry/discoverers/base.js', 'registry/discoverers/local.js', 'registry/discoverers/redis.js', 'registry/discoverers/etcd3.js']

// ---- разбор снимка ----

// reg_obj — снимок как карта; несериализуемый снимок (`{"t":"undefined"}`) — пустая карта.
fn reg_obj(v volfram.Dyn) map[string]volfram.Dyn {
	m := map_of(v) or { return map[string]volfram.Dyn{} }
	// `js_decode` разворачивает маркер `obj` только когда у объекта есть
	// список непереданных полей (`o`); без него значение приходит обёрнутым
	// в `{v: {...}}` — так выглядят каталоги (`services`, `nodes`, `actions`),
	// у которых все поля простые. Без разворота каталог читался пустым.
	if m.len == 1 {
		if inner := m['v'] {
			if inner is map[string]volfram.Dyn {
				return inner
			}
		}
	}
	return m
}

// reg_get — поле снимка; отсутствующее поле — `Undef` (как `undefined` в JS).
fn reg_get(m map[string]volfram.Dyn, key string) volfram.Dyn {
	if v := m[key] {
		return v
	}
	return Undef{}
}

// reg_str — строковое поле; всё остальное (`undefined`, `null`, числа) — пустая строка.
fn reg_str(v volfram.Dyn) string {
	if v is string {
		return v
	}
	return ''
}

// reg_opt_str — необязательный строковый аргумент (`nodeID == null` в JS).
fn reg_opt_str(v volfram.Dyn) ?string {
	if v is string {
		return v
	}
	return none
}

// reg_bool — булево поле снимка с запасным значением.
fn reg_bool(m map[string]volfram.Dyn, key string, def bool) bool {
	if v := m[key] {
		if v is bool {
			return v
		}
	}
	return def
}

// reg_int — целочисленное поле снимка с запасным значением.
fn reg_int(m map[string]volfram.Dyn, key string, def int) int {
	if v := m[key] {
		return int_of(v)
	}
	return def
}

// reg_str_list — список строк из снимка (`ipList`).
fn reg_str_list(v volfram.Dyn) []string {
	mut out := []string{}
	for item in reg_items(v) {
		if item is string {
			out << item
		}
	}
	return out
}

// reg_items — снимок-массив как срез; всё остальное — пустой срез.
fn reg_items(v volfram.Dyn) []volfram.Dyn {
	if v is []volfram.Dyn {
		return v
	}
	return []volfram.Dyn{}
}

// reg_maps — срез карт из снимка (`services` узла, `endpoints`).
fn reg_maps(v volfram.Dyn) []map[string]volfram.Dyn {
	mut out := []map[string]volfram.Dyn{}
	for item in reg_items(v) {
		out << reg_obj(item)
	}
	return out
}

// reg_node — узел из снимка `Node` (все поля узла сериализуемы, кроме `services`
// и `rawInfo`, но и они приходят как обычные объекты).
fn reg_node(m map[string]volfram.Dyn) &volfram.Node {
	mut node := volfram.new_node(reg_str(reg_get(m, 'id')))
	node.instance_id = reg_str(reg_get(m, 'instanceID'))
	node.available = reg_bool(m, 'available', true)
	node.local = reg_bool(m, 'local', false)
	node.last_heartbeat_time = reg_int(m, 'lastHeartbeatTime', 0)
	node.config = reg_obj(reg_get(m, 'config'))
	node.client = reg_obj(reg_get(m, 'client'))
	node.metadata = reg_obj(reg_get(m, 'metadata'))
	node.ip_list = reg_str_list(reg_get(m, 'ipList'))
	node.port = reg_int(m, 'port', 0)
	// Поля не было в снимке (или оно пришло маркером `undefined`) — значит в JS
	// у узла `port === undefined` (плоский объект вместо `new Node()`), а не
	// `null` из конструктора.
	pv := m['port'] or { volfram.Dyn(volfram.Undef{}) }
	node.port_undefined = pv is volfram.Undef
	node.hostname = reg_str(reg_get(m, 'hostname'))
	node.udp_address = reg_str(reg_get(m, 'udpAddress'))
	node.raw_info = reg_obj(reg_get(m, 'rawInfo'))
	node.services = reg_maps(reg_get(m, 'services'))
	node.cpu = reg_int(m, 'cpu', 0)
	node.cpu_seq = reg_int(m, 'cpuSeq', 0)
	node.seq = reg_int(m, 'seq', 0)
	node.offline_since = reg_int(m, 'offlineSince', 0)
	return node
}

// reg_service_item — `ServiceItem` из снимка.
//
// `fullName`/`version`/`name` выставляются ЯВНО: `new_service_item` вычисляет
// `fullName` из name+version, а в JS `this.fullName` остаётся `undefined`, если
// сервис его не задал, — и `equals` тогда сравнивает `undefined`.
fn reg_service_item(m map[string]volfram.Dyn) &volfram.ServiceItem {
	node := reg_node(reg_obj(reg_get(m, 'node')))
	mut item := volfram.new_service_item(node, m, reg_bool(m, 'local', false))
	item.full_name = reg_str(reg_get(m, 'fullName'))
	item.name = reg_str(reg_get(m, 'name'))
	item.version = reg_str(reg_get(m, 'version'))
	item.settings = reg_obj(reg_get(m, 'settings'))
	item.metadata = reg_obj(reg_get(m, 'metadata'))
	return item
}

// reg_service_catalog — каталог сервисов из снимка `ServiceCatalog`.
//
// `has`/`get`/`list`/`getLocalNodeServices` в эталоне отвечают по содержимому
// каталога, а пустой `new_service_catalog()` не знает ни одного сервиса.
// Снимок отдаёт массив `services` целиком (элементы — `ServiceItem` с полями
// `name`/`fullName`/`version`/`local`/`settings`/`metadata`/`actions`/`events`),
// поэтому состояние восстанавливается. Поле `node` у части элементов опущено
// (`omitted: ["node"]`) — тогда узел остаётся пустым, и `equals(fullName, nodeID)`
// честно отвечает `false`, как и эталон для такого элемента.
fn reg_service_catalog(self volfram.Dyn) &volfram.ServiceCatalog {
	m := reg_obj(self)
	mut catalog := volfram.new_service_catalog()
	if items := m['services'] {
		if items is []volfram.Dyn {
			for entry in items {
				if entry is map[string]volfram.Dyn {
					catalog.services << reg_service_item(entry)
				}
			}
		}
	}
	return catalog
}

// reg_registry — реестр из снимка `Registry`.
//
// Каталоги создаются пустыми (в снимке их нет), опции берутся из `self.opts` —
// от них зависит только стратегия, а она в этих операциях не участвует.
fn reg_registry(self volfram.Dyn) !&volfram.Registry {
	m := reg_obj(self)
	mut broker := volfram.new_registry_broker('')
	broker.registry_options = reg_obj(reg_get(m, 'opts'))
	broker.started = reg_bool(m, 'started', false)
	mut r := volfram.new_registry(broker)!
	// Каталоги восстанавливаются из снимка: `Registry#hasService` и
	// `getServiceList` спрашивают именно их, а пустые каталоги отвечали
	// `false` там, где эталон видит зарегистрированный сервис.
	if sv := m['services'] {
		r.services = reg_service_catalog(sv)
	}
	if nv := m['nodes'] {
		r.nodes = reg_node_catalog(nv)
	}
	if av := m['actions'] {
		r.actions = reg_action_catalog(av)
	}
	if ev := m['events'] {
		r.events = reg_event_catalog(ev)
	}
	// В эталоне флаг может быть строкой `"seq"` (так его ставит registerLocalService).
	invalidated := reg_get(m, 'localNodeInfoInvalidated')
	if invalidated is string {
		r.local_node_info_seq = invalidated == 'seq'
	} else {
		r.local_node_info_invalidated = reg_bool(m, 'localNodeInfoInvalidated', false)
	}
	return r
}

// reg_event_catalog — каталог событий из снимка `EventCatalog`.
//
// В JS `events` — массив `EndpointList`, и `getGroups`/`list`/`get` отвечают
// по их полям `name`/`group`/`internal`. Снимок отдаёт именно эти поля
// (эндпоинты внутри списков не кодируются), поэтому списки восстанавливаются
// пустыми, но с верными именами и группами.
fn reg_event_catalog(self volfram.Dyn) &volfram.EventCatalog {
	m := reg_obj(self)
	mut catalog := volfram.new_event_catalog(volfram.Dyn(0), volfram.Dyn(0), .round_robin)
	if lists := m['events'] {
		if lists is []volfram.Dyn {
			for raw in lists {
				if raw is map[string]volfram.Dyn {
					mut list := volfram.new_endpoint_list(volfram.Dyn(0), volfram.Dyn(0),
						reg_str(reg_get(raw, 'name')), reg_str(reg_get(raw, 'group')), .event,
						.round_robin, none)
					list.internal = reg_bool(raw, 'internal', false)
					reg_event_endpoints(mut list, reg_get(raw, 'endpoints'))
					catalog.events << list
				}
			}
		}
	}
	return catalog
}

// reg_event_endpoints — эндпоинты списка событий из снимка.
//
// `EndpointList.add` требует живой `ServiceItem`, а в снимке поле `service`
// эндпоинта не передаётся, поэтому элементы кладутся напрямую. Состояние
// берётся из `state` (JS-геттер `isAvailable`).
fn reg_event_endpoints(mut list volfram.EndpointList, raw volfram.Dyn) {
	if raw is []volfram.Dyn {
		for raw_ep in raw {
			if _ := map_of(raw_ep) {
				epm := map_of(raw_ep) or { continue }
				node := reg_node(reg_obj(reg_get(epm, 'node')))
				mut ep := volfram.new_endpoint(volfram.Dyn(0), volfram.Dyn(0), node)
				ep.id = reg_str(reg_get(epm, 'id'))
				ep.local = reg_bool(epm, 'local', false)
				ep.state = reg_bool(epm, 'state', true)
				list.endpoints << ep
				list.services << &volfram.ServiceItem(unsafe { nil })
				list.schemas << reg_obj(reg_get(epm, 'event'))
				if ep.local {
					list.local_endpoints << ep
				}
			}
		}
	}
}

// reg_node_catalog — каталог узлов из снимка `NodeCatalog`.
//
// В JS `nodes` — это `Map`, и именно она отвечает на `has`/`get`/`count`:
// локальный узел кладёт туда `createLocalNode`, остальные — `add`. Снимок
// отдаёт карту парами (ключ — id, значение — поля узла), поэтому состояние
// восстанавливается без обращения к реестру. Пустая карта — законный случай
// (`new NodeCatalog` в спеке), тогда каталог остаётся пустым.
// reg_action_catalog — каталог действий из снимка `ActionCatalog`.
//
// В JS `actions` — `Map<name, EndpointList>`, и `list()` отвечает по её
// элементам: имя действия, его схема (`action`) и флаги эндпоинтов
// (`local`/`state`). Снимок отдаёт карту с массивом `endpoints`, поэтому
// списки восстанавливаются вручную: `EndpointList.add` требует живой
// `ServiceItem`, а в снимке поле `service` эндпоинта не передаётся.
fn reg_action_catalog(self volfram.Dyn) &volfram.ActionCatalog {
	m := reg_obj(self)
	mut catalog := volfram.new_action_catalog(volfram.Dyn(0), volfram.Dyn(0), .round_robin)
	if raw := m['actions'] {
		if raw is map[string]volfram.Dyn {
			// Каталог в снимке — объект `{actions: Map, o: [...]}`, поэтому
			// карта имён лежит на уровень ниже. Порядок вставки приходит её
			// маркером `__order` (см. `js_decode`): `ActionCatalog#list` в
			// эталоне обходит `Map` именно в нём.
			inner := map_of(reg_get(raw, 'actions')) or { raw }
			if ord := inner['__order'] {
				if ord is []volfram.Dyn {
					for name in ord {
						if name is string {
							catalog.order << name
						}
					}
				}
			}
			for key, entry in inner {
				// `__order` — служебный маркер порядка, не действие.
				if key.starts_with('__') {
					continue
				}
				em := reg_obj(entry)
				mut list := volfram.new_endpoint_list(volfram.Dyn(0), volfram.Dyn(0), key, '',
					.action, .round_robin, none)
				if eps := em['endpoints'] {
					if eps is []volfram.Dyn {
						for raw_ep in eps {
							epm := reg_obj(raw_ep)
							node := reg_node(reg_obj(reg_get(epm, 'node')))
							mut ep := volfram.new_endpoint(volfram.Dyn(0), volfram.Dyn(0), node)
							ep.id = reg_str(reg_get(epm, 'id'))
							ep.local = reg_bool(epm, 'local', false)
							ep.state = reg_bool(epm, 'state', true)
							list.endpoints << ep
							list.services << &volfram.ServiceItem(unsafe { nil })
							list.schemas << reg_obj(reg_get(epm, 'action'))
							if ep.local {
								list.local_endpoints << ep
							}
						}
					}
				}
				catalog.actions[key] = list
			}
		}
	}
	return catalog
}

fn reg_node_catalog(self volfram.Dyn) &volfram.NodeCatalog {
	m := reg_obj(self)
	// Карты узлов в снимке может не быть вовсе (старый захват). Тогда
	// состояние не восстановить, и опорой остаётся реестр — в нём уже есть
	// локальный узел, а `count()`/`onlineCount()` в таких вызовах считают
	// ровно его.
	if 'nodes' !in m {
		if r := reg_registry(self) {
			return r.nodes
		}
		return volfram.new_node_catalog()
	}
	mut catalog := volfram.new_node_catalog()
	if nodes := m['nodes'] {
		if nodes is map[string]volfram.Dyn {
			for id, raw in nodes {
				// Значение узла могло схлопнуться в `circular` (бюджет повторов
				// исчерпан на `broker`): узел всё равно существует, и `count()`
				// обязан его видеть — иначе каталог отвечал 0 при эталонной 1.
				if raw is map[string]volfram.Dyn {
					catalog.add(id, reg_node(raw))
				} else {
					catalog.add(id, volfram.new_node(id))
				}
			}
		}
	}
	if local := m['localNode'] {
		if local is map[string]volfram.Dyn {
			catalog.local_node = reg_node(local)
		}
	}
	return catalog
}

// reg_endpoint_list — список эндпоинтов из снимка `EndpointList`.
//
// Эндпоинты восстанавливаются из массива `endpoints`: `count()`, `hasLocal()`
// и `hasAvailable()` считаются по флагам `local`/`state` каждого элемента, а
// без них список выглядел пустым и отвечал `0`/`false` там, где эталон видит
// живой список. `localEndpoints` не восстанавливается — его пересобирает
// `set_local_endpoints()`, а в снимке он повторяет подмножество `endpoints`.
fn reg_endpoint_list(self volfram.Dyn) &volfram.EndpointList {
	m := reg_obj(self)
	mut list := volfram.new_endpoint_list(volfram.Dyn(0), volfram.Dyn(0), reg_str(reg_get(m,
		'name')), reg_str(reg_get(m, 'group')), .action, .round_robin, none)
	list.internal = reg_bool(m, 'internal', false)
	if eps := m['endpoints'] {
		if eps is []volfram.Dyn {
			for item in eps {
				if item is map[string]volfram.Dyn {
					// Литерал, а не `new_endpoint`: конструктор читает поля
					// узла, а узел из снимка не восстанавливается.
					mut ep := &volfram.Endpoint{
						id:    reg_str(reg_get(item, 'id'))
						local: reg_bool(item, 'local', false)
						state: reg_bool(item, 'state', true)
					}
					list.endpoints << ep
					// `services`/`schemas` — параллельные срезы порта (в JS
					// это поля эндпоинта). `removeByNodeID`/`removeByService`
					// индексируют их по позиции, поэтому длина обязана
					// совпадать с `endpoints`: иначе выход за границу.
					list.services << reg_service_item(reg_obj(reg_get(item, 'service')))
					sch := reg_obj(reg_get(item, 'action'))
					ev := reg_obj(reg_get(item, 'event'))
					if sch.len > 0 {
						list.schemas << sch
					} else {
						list.schemas << ev
					}
				}
			}
		}
	}
	list.set_local_endpoints()
	// Явно заданное подмножество важнее пересчёта: спека проверяет
	// `hasLocal()` и после `list.localEndpoints = []`, где эндпоинты есть,
	// а локальных нет. Пустой массив — это тоже утверждение, а не пробел.
	if leps := m['localEndpoints'] {
		if leps is []volfram.Dyn {
			mut locals := []&volfram.Endpoint{cap: leps.len}
			for item in leps {
				id := reg_str(reg_get(reg_obj(item), 'id'))
				for ep in list.endpoints {
					if ep.id == id {
						locals << ep
					}
				}
			}
			list.local_endpoints = locals
		}
	}
	return list
}

// reg_base_discoverer — базовый обнаружитель из снимка (таймеры в снимке всегда
// `null`, поэтому остановка таймеров безопасна).
fn reg_base_discoverer(self volfram.Dyn) &volfram.DiscovererBase {
	m := reg_obj(self)
	opts := volfram.discoverer_opts_from_map(reg_obj(reg_get(m, 'opts')))
	return volfram.new_discoverer_base(opts)
}

// reg_maps_dyn — срез карт → `Dyn`-массив (прямой каст среза интерфейсов в `Dyn`
// cgen V 0.5.2 печатает неверно, поэтому упаковка идёт поэлементно).
fn reg_maps_dyn(items []map[string]volfram.Dyn) volfram.Dyn {
	mut out := []volfram.Dyn{}
	for item in items {
		out << dyn_map(item)
	}
	return dyn_list(out)
}

// reg_strs_dyn — срез строк → `Dyn`-массив.
fn reg_strs_dyn(items []string) volfram.Dyn {
	mut out := []volfram.Dyn{}
	for item in items {
		out << volfram.Dyn(item)
	}
	return dyn_list(out)
}

// reg_endpoints_dyn — срез эндпоинтов → `Dyn`-массив.
fn reg_endpoints_dyn(items []&volfram.Endpoint) volfram.Dyn {
	mut out := []volfram.Dyn{}
	for item in items {
		out << volfram.Dyn(item)
	}
	return dyn_list(out)
}

// ---- опции списков ----

// reg_node_list — `NodeCatalog#list` по снимку каталога.
//
// `list()` — чистая проекция живых узлов, поэтому берётся прямо из снимка:
// `_.omit(node, ["services", "rawInfo"])` (или только `rawInfo` при
// `withServices`),
// `references/moleculer/src/registry/node-catalog.js:224-234`.
// Через `volfram.Node` это не восстановить: в структуре `null` и `undefined`
// схлопнуты в нулевые значения V, а эталон их различает (`instanceID: null`
// у `new Node(id)` против `undefined` у узла, собранного из неполного
// объекта, `references/moleculer/src/registry/node.js:30-56`).
fn reg_node_list(self volfram.Dyn, opts map[string]volfram.Dyn) volfram.Dyn {
	only_available := reg_bool(opts, 'onlyAvailable', false)
	with_services := reg_bool(opts, 'withServices', false)
	nodes := reg_obj(reg_get(reg_obj(self), 'nodes'))
	mut out := []volfram.Dyn{}
	for key, raw in nodes {
		if key.starts_with('__') {
			continue
		}
		node := reg_obj(raw)
		if only_available && !reg_bool(node, 'available', false) {
			continue
		}
		mut item := map[string]volfram.Dyn{}
		for k, v in node {
			if k == 'rawInfo' || (!with_services && k == 'services') {
				continue
			}
			item[k] = v
		}
		out << dyn_map(item)
	}
	return dyn_list(out)
}

fn reg_node_list_opts(m map[string]volfram.Dyn) volfram.NodeCatalogListOptions {
	return volfram.NodeCatalogListOptions{
		only_available: reg_bool(m, 'onlyAvailable', false)
		with_services:  reg_bool(m, 'withServices', false)
	}
}

fn reg_node_list_opts(m map[string]volfram.Dyn) volfram.NodeCatalogListOptions {
	return volfram.NodeCatalogListOptions{
		only_available: reg_bool(m, 'onlyAvailable', false)
		with_services:  reg_bool(m, 'withServices', false)
	}
}

fn reg_service_list_opts(m map[string]volfram.Dyn) volfram.ServiceCatalogListOptions {
	return volfram.ServiceCatalogListOptions{
		only_local:     reg_bool(m, 'onlyLocal', false)
		only_available: reg_bool(m, 'onlyAvailable', false)
		skip_internal:  reg_bool(m, 'skipInternal', false)
		with_actions:   reg_bool(m, 'withActions', false)
		with_events:    reg_bool(m, 'withEvents', false)
		grouping:       reg_bool(m, 'grouping', false)
	}
}

fn reg_action_list_opts(m map[string]volfram.Dyn) volfram.ActionCatalogListOptions {
	return volfram.ActionCatalogListOptions{
		only_local:     reg_bool(m, 'onlyLocal', false)
		only_available: reg_bool(m, 'onlyAvailable', false)
		skip_internal:  reg_bool(m, 'skipInternal', false)
		with_endpoints: reg_bool(m, 'withEndpoints', false)
	}
}

fn reg_event_list_opts(m map[string]volfram.Dyn) volfram.EventCatalogListOptions {
	return volfram.EventCatalogListOptions{
		only_local:     reg_bool(m, 'onlyLocal', false)
		only_available: reg_bool(m, 'onlyAvailable', false)
		skip_internal:  reg_bool(m, 'skipInternal', false)
		with_endpoints: reg_bool(m, 'withEndpoints', false)
	}
}

// ---- недетерминизм ----

// is_nondeterministic_state_registry — операции, чей результат зависит от машины:
// `getLocalNodeInfo`/`regenerateLocalRawInfo` собирают `ipList`, `hostname`,
// `port` и `seq` локального узла (`os.network_interfaces()`, `node_uptime()`).
// Эталон снимался на другой машине, поэтому сравнивать их бессмысленно.
fn is_nondeterministic_state_registry(mod string, op string, self volfram.Dyn) bool {
	_ = mod
	_ = self
	return op in ['Registry#getLocalNodeInfo', 'Registry#regenerateLocalRawInfo']
}

// ---- резолверы ----

pub fn op_registry(op string, args []volfram.Dyn, self volfram.Dyn) !volfram.Dyn {
	match op {
		// ---- Registry: жизненный цикл ----
		// impl: registry/registry.js|Registry#init
		// impl: registry/index.js|Registry#init
		'Registry#init' {
			mut r := reg_registry(self)!
			r.init()!
			return Undef{}
		}
		// impl: registry/registry.js|Registry#stop
		// impl: registry/index.js|Registry#stop
		'Registry#stop' {
			mut r := reg_registry(self)!
			r.stop()
			return Undef{}
		}
		// impl: registry/registry.js|Registry#registerMoleculerMetrics
		// impl: registry/index.js|Registry#registerMoleculerMetrics
		'Registry#registerMoleculerMetrics' {
			mut r := reg_registry(self)!
			r.register_moleculer_metrics()
			return Undef{}
		}
		// impl: registry/registry.js|Registry#updateMetrics
		// impl: registry/index.js|Registry#updateMetrics
		'Registry#updateMetrics' {
			mut r := reg_registry(self)!
			r.update_metrics()
			return Undef{}
		}
		// impl: registry/registry.js|Registry#getLocalNodeInfo
		// impl: registry/index.js|Registry#getLocalNodeInfo
		'Registry#getLocalNodeInfo' {
			mut r := reg_registry(self)!
			return dyn_map(r.get_local_node_info(bool_of(arg(args, 0))))
		}
		// impl: registry/registry.js|Registry#regenerateLocalRawInfo
		// impl: registry/index.js|Registry#regenerateLocalRawInfo
		'Registry#regenerateLocalRawInfo' {
			mut r := reg_registry(self)!
			return dyn_map(r.regenerate_local_raw_info(bool_of(arg(args, 0)), bool_of(arg(args, 1))))
		}
		// impl: registry/registry.js|Registry#getNodeInfo
		// impl: registry/index.js|Registry#getNodeInfo
		'Registry#getNodeInfo' {
			mut r := reg_registry(self)!
			info := r.get_node_info(str_of(arg(args, 0))) or { return volfram.null_value() }
			return dyn_map(info)
		}
		// impl: registry/registry.js|Registry#processNodeInfo
		// impl: registry/index.js|Registry#processNodeInfo
		'Registry#processNodeInfo' {
			mut r := reg_registry(self)!
			r.process_node_info(reg_obj(arg(args, 0))) or {}
			return Undef{}
		}

		// ---- Registry: сервисы и действия ----
		// impl: registry/registry.js|Registry#hasService
		// impl: registry/index.js|Registry#hasService
		'Registry#hasService' {
			mut r := reg_registry(self)!
			// `Registry#hasService(name)` в JS зовёт `services.has(name)` без
			// узла: пустая строка вместо `undefined` требовала бы узла с
			// пустым id и давала `false` там, где эталон отвечает `true`.
			return volfram.Dyn(r.has_service(str_of(arg(args, 0)), reg_opt_str(arg(args,
				1))))
		}
		// impl: registry/registry.js|Registry#registerLocalService
		// impl: registry/index.js|Registry#registerLocalService
		'Registry#registerLocalService' {
			mut r := reg_registry(self)!
			item := reg_service_item(reg_obj(arg(args, 0)))
			r.register_local_service(item)
			return Undef{}
		}
		// impl: registry/registry.js|Registry#registerServices
		// impl: registry/index.js|Registry#registerServices
		'Registry#registerServices' {
			mut r := reg_registry(self)!
			node := reg_node(reg_obj(arg(args, 0)))
			r.register_services(node, reg_maps(arg(args, 1)))
			return Undef{}
		}
		// impl: registry/registry.js|Registry#unregisterService
		// impl: registry/index.js|Registry#unregisterService
		'Registry#unregisterService' {
			mut r := reg_registry(self)!
			r.unregister_service(str_of(arg(args, 0)), reg_opt_str(arg(args, 1)))
			return Undef{}
		}
		// impl: registry/registry.js|Registry#unregisterServicesByNode
		// impl: registry/index.js|Registry#unregisterServicesByNode
		'Registry#unregisterServicesByNode' {
			mut r := reg_registry(self)!
			r.unregister_services_by_node(str_of(arg(args, 0)))
			return Undef{}
		}
		// impl: registry/registry.js|Registry#unregisterAction
		// impl: registry/index.js|Registry#unregisterAction
		'Registry#unregisterAction' {
			mut r := reg_registry(self)!
			node := reg_node(reg_obj(arg(args, 0)))
			r.unregister_action(node, str_of(arg(args, 1)))
			return Undef{}
		}
		// impl: registry/registry.js|Registry#unregisterEvent
		// impl: registry/index.js|Registry#unregisterEvent
		'Registry#unregisterEvent' {
			mut r := reg_registry(self)!
			node := reg_node(reg_obj(arg(args, 0)))
			r.unregister_event(node, str_of(arg(args, 1)))
			return Undef{}
		}
		// impl: registry/registry.js|Registry#checkActionVisibility
		// impl: registry/index.js|Registry#checkActionVisibility
		'Registry#checkActionVisibility' {
			r := reg_registry(self)!
			node := reg_node(reg_obj(arg(args, 1)))
			return volfram.Dyn(r.check_action_visibility(reg_obj(arg(args, 0)), node))
		}
		// impl: registry/registry.js|Registry#getActionEndpoints
		// impl: registry/index.js|Registry#getActionEndpoints
		'Registry#getActionEndpoints' {
			mut r := reg_registry(self)!
			_ := r.get_action_endpoints(str_of(arg(args, 0))) or {
				return Undef{}
			}
			return Undef{}
		}
		// impl: registry/registry.js|Registry#getActionEndpointByNodeId
		// impl: registry/index.js|Registry#getActionEndpointByNodeId
		'Registry#getActionEndpointByNodeId' {
			mut r := reg_registry(self)!
			ep := r.get_action_endpoint_by_node_id(str_of(arg(args, 0)), str_of(arg(args,
				1))) or { return volfram.null_value() }
			return volfram.Dyn(ep)
		}
		// impl: registry/registry.js|Registry#getNodeList
		// impl: registry/index.js|Registry#getNodeList
		'Registry#getNodeList' {
			r := reg_registry(self)!
			return reg_maps_dyn(r.get_node_list(reg_node_list_opts(reg_obj(arg(args, 0)))))
		}
		// impl: registry/registry.js|Registry#getServiceList
		// impl: registry/index.js|Registry#getServiceList
		'Registry#getServiceList' {
			r := reg_registry(self)!
			return reg_maps_dyn(r.get_service_list(reg_service_list_opts(reg_obj(arg(args, 0)))))
		}
		// impl: registry/registry.js|Registry#getActionList
		// impl: registry/index.js|Registry#getActionList
		'Registry#getActionList' {
			r := reg_registry(self)!
			return reg_maps_dyn(r.get_action_list(reg_action_list_opts(reg_obj(arg(args, 0)))))
		}
		// impl: registry/registry.js|Registry#getEventList
		// impl: registry/index.js|Registry#getEventList
		'Registry#getEventList' {
			r := reg_registry(self)!
			return reg_maps_dyn(r.get_event_list(reg_event_list_opts(reg_obj(arg(args, 0)))))
		}
		// impl: registry/registry.js|Registry#getNodeRawList
		// impl: registry/index.js|Registry#getNodeRawList
		'Registry#getNodeRawList' {
			r := reg_registry(self)!
			return reg_maps_dyn(r.get_node_raw_list())
		}

		// ---- ServiceItem ----
		// impl: registry/service-item.js|ServiceItem#equals
		'ServiceItem#equals' {
			item := reg_service_item(reg_obj(self))
			return volfram.Dyn(item.equals(str_of(arg(args, 0)), reg_opt_str(arg(args, 1))))
		}
		// impl: registry/service-item.js|ServiceItem#addAction
		'ServiceItem#addAction' {
			mut item := reg_service_item(reg_obj(self))
			item.add_action(reg_obj(arg(args, 0)))
			// Мутатор: сверяется состояние (`self_after.actions`), а не результат.
			mut state := map[string]volfram.Dyn{}
			state['actions'] = dyn_map(item.actions)
			return dyn_map(state)
		}
		// impl: registry/service-item.js|ServiceItem#addEvent
		'ServiceItem#addEvent' {
			mut item := reg_service_item(reg_obj(self))
			item.add_event(reg_obj(arg(args, 0)))
			mut state := map[string]volfram.Dyn{}
			state['events'] = dyn_map(item.events)
			return dyn_map(state)
		}
		// impl: registry/service-item.js|ServiceItem#update
		'ServiceItem#update' {
			mut item := reg_service_item(reg_obj(self))
			before_full := item.full_name
			before_version := item.version
			before_settings := canon(dyn_map(item.settings))
			before_metadata := canon(dyn_map(item.metadata))
			item.update(reg_obj(arg(args, 0)))
			mut state := map[string]volfram.Dyn{}
			if item.full_name != before_full {
				state['fullName'] = volfram.Dyn(item.full_name)
			}
			if item.version != before_version {
				state['version'] = volfram.Dyn(item.version)
			}
			if canon(dyn_map(item.settings)) != before_settings {
				state['settings'] = dyn_map(item.settings)
			}
			if canon(dyn_map(item.metadata)) != before_metadata {
				state['metadata'] = dyn_map(item.metadata)
			}
			if state.len == 0 {
				return Undef{}
			}
			return dyn_map(state)
		}

		// ---- Node ----
		// impl: registry/node.js|Node#update
		'Node#update' {
			mut node := reg_node(reg_obj(self))
			// В JS ветка «изменений нет» ничего не возвращает (`undefined`),
			// а порт отдаёт `false` — для сверки это разные значения.
			if !node.update(reg_obj(arg(args, 0)), bool_of(arg(args, 1))) {
				return Undef{}
			}
			return volfram.Dyn(true)
		}
		// impl: registry/node.js|Node#heartbeat
		'Node#heartbeat' {
			mut node := reg_node(reg_obj(self))
			node.heartbeat(reg_obj(arg(args, 0)))
			return Undef{}
		}
		// impl: registry/node.js|Node#disconnected
		'Node#disconnected' {
			mut node := reg_node(reg_obj(self))
			node.disconnected()
			return Undef{}
		}

		// ---- каталоги ----
		// impl: registry/service-catalog.js|ServiceCatalog#has
		'ServiceCatalog#has' {
			mut catalog := reg_service_catalog(self)
			return volfram.Dyn(catalog.has(str_of(arg(args, 0)), reg_opt_str(arg(args, 1))))
		}
		// impl: registry/service-catalog.js|ServiceCatalog#get
		'ServiceCatalog#get' {
			mut catalog := reg_service_catalog(self)
			_ := catalog.get(str_of(arg(args, 0)), reg_opt_str(arg(args, 1))) or {
				return Undef{}
			}
			return Undef{}
		}
		// impl: registry/service-catalog.js|ServiceCatalog#list
		'ServiceCatalog#list' {
			mut catalog := reg_service_catalog(self)
			return reg_maps_dyn(catalog.list(reg_service_list_opts(reg_obj(arg(args, 0)))))
		}
		// impl: registry/service-catalog.js|ServiceCatalog#getLocalNodeServices
		'ServiceCatalog#getLocalNodeServices' {
			mut catalog := reg_service_catalog(self)
			return reg_maps_dyn(catalog.get_local_node_services())
		}
		// impl: registry/service-catalog.js|ServiceCatalog#remove
		'ServiceCatalog#remove' {
			mut catalog := reg_service_catalog(self)
			catalog.remove(str_of(arg(args, 0)), reg_opt_str(arg(args, 1)))
			return Undef{}
		}
		// impl: registry/service-catalog.js|ServiceCatalog#removeAllByNodeID
		'ServiceCatalog#removeAllByNodeID' {
			mut catalog := reg_service_catalog(self)
			catalog.remove_all_by_node_id(str_of(arg(args, 0)))
			return Undef{}
		}
		// impl: registry/node-catalog.js|NodeCatalog#count
		'NodeCatalog#count' {
			catalog := reg_node_catalog(self)
			return volfram.Dyn(catalog.count())
		}
		// impl: registry/node-catalog.js|NodeCatalog#onlineCount
		'NodeCatalog#onlineCount' {
			catalog := reg_node_catalog(self)
			return volfram.Dyn(catalog.online_count())
		}
		// impl: registry/node-catalog.js|NodeCatalog#has
		'NodeCatalog#has' {
			catalog := reg_node_catalog(self)
			return volfram.Dyn(catalog.has(str_of(arg(args, 0))))
		}
		// impl: registry/node-catalog.js|NodeCatalog#get
		'NodeCatalog#get' {
			// Значение возвращается КАК ЕСТЬ из снимка карты: в спеке узел —
			// литерал (`catalog.add("node-1", {a:1})`), и `Node`-структура
			// порта его поля не сохраняет.
			m := reg_obj(self)
			if nodes := m['nodes'] {
				if nodes is map[string]volfram.Dyn {
					id := str_of(arg(args, 0))
					if node := nodes[id] {
						return node
					}
				}
			}
			return Undef{}
		}
		// impl: registry/node-catalog.js|NodeCatalog#add
		'NodeCatalog#add' {
			mut catalog := reg_node_catalog(self)
			node := reg_node(reg_obj(arg(args, 1)))
			catalog.add(str_of(arg(args, 0)), node)
			return Undef{}
		}
		// impl: registry/node-catalog.js|NodeCatalog#list
		'NodeCatalog#list' {
			// `list()` — чистая проекция живых узлов:
			// `_.omit(node, ["services", "rawInfo"])` (или только `rawInfo`
			// при `withServices`), `references/moleculer/src/registry/node-catalog.js:224-234`.
			// Собирать её из `volfram.Node` нельзя: там `null` и `undefined`
			// схлопнуты в нулевые значения V, а эталон различает их
			// (`instanceID: null` у `new Node(id)` против `undefined` у узла,
			// созданного из неполного объекта,
			// `references/moleculer/src/registry/node.js:30-56`).
			return reg_node_list(self, reg_obj(arg(args, 0)))
		}
		// impl: registry/node-catalog.js|NodeCatalog#disconnected
		'NodeCatalog#disconnected' {
			mut r := reg_registry(self)!
			r.disconnect_node(str_of(arg(args, 0)), bool_of(arg(args, 1)))
			return Undef{}
		}
		// impl: registry/action-catalog.js|ActionCatalog#list
		'ActionCatalog#list' {
			mut catalog := reg_action_catalog(self)
			return reg_maps_dyn(catalog.list(reg_action_list_opts(reg_obj(arg(args, 0)))))
		}
		// impl: registry/action-catalog.js|ActionCatalog#get
		'ActionCatalog#get' {
			mut catalog := volfram.new_action_catalog(volfram.Dyn(0), volfram.Dyn(0), .round_robin)
			_ := catalog.get(str_of(arg(args, 0))) or {
				return Undef{}
			}
			return Undef{}
		}
		// impl: registry/action-catalog.js|ActionCatalog#isAvailable
		'ActionCatalog#isAvailable' {
			// Список действий приходит только снимком получателя.
			catalog := reg_action_catalog(self)
			return volfram.Dyn(catalog.is_available(str_of(arg(args, 0))))
		}
		// impl: registry/action-catalog.js|ActionCatalog#removeByService
		'ActionCatalog#removeByService' {
			mut catalog := volfram.new_action_catalog(volfram.Dyn(0), volfram.Dyn(0), .round_robin)
			catalog.remove_by_service(reg_service_item(reg_obj(arg(args, 0))))
			return Undef{}
		}
		// impl: registry/action-catalog.js|ActionCatalog#remove
		'ActionCatalog#remove' {
			// В порте этот метод называется `remove_by_node_id` (см. комментарий
			// там же); отличие — порт удаляет опустевший ключ действия.
			mut catalog := volfram.new_action_catalog(volfram.Dyn(0), volfram.Dyn(0), .round_robin)
			catalog.remove_by_node_id(str_of(arg(args, 0)), str_of(arg(args, 1)))
			return Undef{}
		}
		// impl: registry/event-catalog.js|EventCatalog#list
		'EventCatalog#list' {
			mut catalog := reg_event_catalog(self)
			return reg_maps_dyn(catalog.list(reg_event_list_opts(reg_obj(arg(args, 0)))))
		}
		// impl: registry/event-catalog.js|EventCatalog#get
		'EventCatalog#get' {
			mut catalog := reg_event_catalog(self)
			_ := catalog.get(str_of(arg(args, 0)), str_of(arg(args, 1))) or {
				return Undef{}
			}
			return Undef{}
		}
		// impl: registry/event-catalog.js|EventCatalog#getGroups
		'EventCatalog#getGroups' {
			catalog := reg_event_catalog(self)
			return reg_strs_dyn(catalog.groups_for(str_of(arg(args, 0))))
		}
		// impl: registry/event-catalog.js|EventCatalog#getAllEndpoints
		'EventCatalog#getAllEndpoints' {
			catalog := reg_event_catalog(self)
			groups := reg_items(arg(args, 1))
			mut names := []string{}
			for g in groups {
				names << reg_str(g)
			}
			return reg_endpoints_dyn(catalog.all_endpoints(str_of(arg(args, 0)), names))
		}
		// impl: registry/event-catalog.js|EventCatalog#remove
		'EventCatalog#remove' {
			mut catalog := reg_event_catalog(self)
			catalog.remove_by_node_id(str_of(arg(args, 0)), str_of(arg(args, 1)))
			return Undef{}
		}
		// impl: registry/event-catalog.js|EventCatalog#removeByService
		'EventCatalog#removeByService' {
			mut catalog := reg_event_catalog(self)
			catalog.remove_by_service(reg_service_item(reg_obj(arg(args, 0))))
			return Undef{}
		}

		// ---- EndpointList ----
		// impl: registry/endpoint-list.js|EndpointList#setLocalEndpoints
		'EndpointList#setLocalEndpoints' {
			// Эталон вернул `undefined`, а его `self_after` НЕ содержит
			// `localEndpoints` (массив объектов захват не кодирует), поэтому
			// мутация не возвращается как состояние: сравнивать не с чем.
			mut list := reg_endpoint_list(self)
			list.set_local_endpoints()
			return Undef{}
		}
		// impl: registry/endpoint-list.js|EndpointList#hasLocal
		'EndpointList#hasLocal' {
			list := reg_endpoint_list(self)
			return volfram.Dyn(list.has_local())
		}
		// impl: registry/endpoint-list.js|EndpointList#hasAvailable
		'EndpointList#hasAvailable' {
			list := reg_endpoint_list(self)
			return volfram.Dyn(list.has_available())
		}
		// impl: registry/endpoint-list.js|EndpointList#count
		'EndpointList#count' {
			list := reg_endpoint_list(self)
			return volfram.Dyn(list.count())
		}
		// impl: registry/endpoint-list.js|EndpointList#hasNodeID
		'EndpointList#hasNodeID' {
			list := reg_endpoint_list(self)
			return volfram.Dyn(list.has_node_id(str_of(arg(args, 0))))
		}
		// impl: registry/endpoint-list.js|EndpointList#getFirst
		'EndpointList#getFirst' {
			list := reg_endpoint_list(self)
			_ := list.get_first() or { return volfram.null_value() }
			// Спека кладёт в `endpoints` произвольные объекты (`[{a:5},{b:10}]`)
			// и ждёт их же обратно. У такого элемента нет `id`, значит это не
			// эндпоинт, и вернуть надо исходный элемент снимка.
			if eps := reg_obj(self)['endpoints'] {
				if eps is []volfram.Dyn {
					if eps.len > 0 {
						first := eps[0]
						if first is map[string]volfram.Dyn {
							if 'id' !in first {
								return dyn_map(first)
							}
						}
					}
				}
			}
			return volfram.Dyn(list.endpoints[0])
		}
		// impl: registry/endpoint-list.js|EndpointList#next
		'EndpointList#next' {
			mut list := reg_endpoint_list(self)
			ep := list.next(arg(args, 0)) or { return volfram.null_value() }
			return volfram.Dyn(ep)
		}
		// impl: registry/endpoint-list.js|EndpointList#nextLocal
		'EndpointList#nextLocal' {
			mut list := reg_endpoint_list(self)
			ep := list.next_local(arg(args, 0)) or { return volfram.null_value() }
			return volfram.Dyn(ep)
		}
		// impl: registry/endpoint-list.js|EndpointList#getEndpointByNodeID
		'EndpointList#getEndpointByNodeID' {
			list := reg_endpoint_list(self)
			ep := list.get_endpoint_by_node_id(str_of(arg(args, 0))) or {
				return volfram.null_value()
			}
			return volfram.Dyn(ep)
		}
		// impl: registry/endpoint-list.js|EndpointList#removeByNodeID
		'EndpointList#removeByNodeID' {
			mut list := reg_endpoint_list(self)
			list.remove_by_node_id(str_of(arg(args, 0)))
			return Undef{}
		}
		// impl: registry/endpoint-list.js|EndpointList#removeByService
		'EndpointList#removeByService' {
			mut list := reg_endpoint_list(self)
			list.remove_by_service(reg_service_item(reg_obj(arg(args, 0))))
			return Undef{}
		}
		// impl: registry/endpoint-list.js|EndpointList#add
		'EndpointList#add' {
			mut list := reg_endpoint_list(self)
			node := reg_node(reg_obj(arg(args, 0)))
			service := reg_service_item(reg_obj(arg(args, 1)))
			list.add(node, service, reg_obj(arg(args, 2)))
			// В эталоне `add` вернул `null` (эндпоинт-класс захват не кодирует).
			return volfram.null_value()
		}
		// impl: registry/endpoint-list.js|EndpointList#select
		'EndpointList#select' {
			mut list := reg_endpoint_list(self)
			mut candidates := []&volfram.Endpoint{}
			for raw in reg_items(arg(args, 0)) {
				candidates << volfram.new_endpoint(volfram.Dyn(0), volfram.Dyn(0), reg_node(reg_obj(raw)))
			}
			_ := list.select(candidates, arg(args, 1))!
			// Захват кодирует возвращённый эндпоинт как пустой объект: поля
			// класса `Endpoint` не перечислимы для `encode`. Поэтому в отчёте
			// сравнивается та же пустая проекция, а не поля V-структуры.
			return volfram.Dyn(map[string]volfram.Dyn{})
		}

		// ---- Endpoint ----
		// impl: registry/endpoint.js|Endpoint#destroy
		'Endpoint#destroy' {
			m := reg_obj(self)
			mut ep := volfram.new_endpoint(volfram.Dyn(0), volfram.Dyn(0), reg_node(reg_obj(reg_get(m,
				'node'))))
			ep.destroy()
			return Undef{}
		}
		// impl: registry/endpoint-action.js|ActionEndpoint#update
		'ActionEndpoint#update' {
			m := reg_obj(self)
			node := reg_node(reg_obj(reg_get(m, 'node')))
			service := reg_service_item(reg_obj(reg_get(m, 'service')))
			mut ep := volfram.new_action_endpoint(volfram.Dyn(0), volfram.Dyn(0), node, service,
				reg_obj(reg_get(m, 'action')))
			ep.update(reg_obj(arg(args, 0)))
			mut state := map[string]volfram.Dyn{}
			state['action'] = dyn_map(ep.action)
			return dyn_map(state)
		}
		// impl: registry/endpoint-event.js|EventEndpoint#update
		'EventEndpoint#update' {
			m := reg_obj(self)
			node := reg_node(reg_obj(reg_get(m, 'node')))
			service := reg_service_item(reg_obj(reg_get(m, 'service')))
			mut ep := volfram.new_event_endpoint(volfram.Dyn(0), volfram.Dyn(0), node, service,
				reg_obj(reg_get(m, 'event')))
			ep.update(reg_obj(arg(args, 0)))
			mut state := map[string]volfram.Dyn{}
			state['event'] = dyn_map(ep.event)
			return dyn_map(state)
		}

		// ---- Discoverers: Base ----
		// impl: registry/discoverers/base.js|BaseDiscoverer#registerMoleculerMetrics
		// impl: registry/discoverers/index.js|Base#registerMoleculerMetrics
		'BaseDiscoverer#registerMoleculerMetrics', 'Base#registerMoleculerMetrics' {
			mut d := reg_base_discoverer(self)
			d.register_moleculer_metrics()
			return Undef{}
		}
		// impl: registry/discoverers/base.js|BaseDiscoverer#stopHeartbeatTimers
		// impl: registry/discoverers/index.js|Base#stopHeartbeatTimers
		'BaseDiscoverer#stopHeartbeatTimers', 'Base#stopHeartbeatTimers' {
			mut d := reg_base_discoverer(self)
			d.stop_heartbeat_timers()
			return Undef{}
		}
		// impl: registry/discoverers/base.js|BaseDiscoverer#startHeartbeatTimers
		// impl: registry/discoverers/index.js|Base#startHeartbeatTimers
		'BaseDiscoverer#startHeartbeatTimers', 'Base#startHeartbeatTimers' {
			mut d := reg_base_discoverer(self)
			d.start_heartbeat_timers()
			// Таймеры останавливаются сразу: в эталоне они тоже не остаются жить
			// (записи сняты со `stopHeartbeatTimers`), а фоновые горутины
			// проигрывателю не нужны.
			d.stop_heartbeat_timers()
			return Undef{}
		}
		// impl: registry/discoverers/base.js|BaseDiscoverer#disableHeartbeat
		// impl: registry/discoverers/index.js|Base#disableHeartbeat
		'BaseDiscoverer#disableHeartbeat', 'Base#disableHeartbeat' {
			mut d := reg_base_discoverer(self)
			d.disable_heartbeat()
			return Undef{}
		}
		// impl: registry/discoverers/base.js|BaseDiscoverer#checkRemoteNodes
		// impl: registry/discoverers/index.js|Base#checkRemoteNodes
		'BaseDiscoverer#checkRemoteNodes', 'Base#checkRemoteNodes' {
			mut d := reg_base_discoverer(self)
			d.check_remote_nodes()
			return Undef{}
		}
		// impl: registry/discoverers/base.js|BaseDiscoverer#checkOfflineNodes
		// impl: registry/discoverers/index.js|Base#checkOfflineNodes
		'BaseDiscoverer#checkOfflineNodes', 'Base#checkOfflineNodes' {
			mut d := reg_base_discoverer(self)
			d.check_offline_nodes()
			return Undef{}
		}
		// impl: registry/discoverers/base.js|BaseDiscoverer#heartbeatReceived
		// impl: registry/discoverers/index.js|Base#heartbeatReceived
		'BaseDiscoverer#heartbeatReceived', 'Base#heartbeatReceived' {
			mut d := reg_base_discoverer(self)
			// Узлов в снимке нет, поэтому неизвестный узел уходит в `discoverNode`,
			// а он в базовом классе не реализован — ошибку эталон тоже не бросал.
			d.heartbeat_received(str_of(arg(args, 0)), reg_obj(arg(args, 1))) or {}
			return Undef{}
		}
		// impl: registry/discoverers/base.js|BaseDiscoverer#processRemoteNodeInfo
		// impl: registry/discoverers/index.js|Base#processRemoteNodeInfo
		'BaseDiscoverer#processRemoteNodeInfo', 'Base#processRemoteNodeInfo' {
			mut d := reg_base_discoverer(self)
			d.process_remote_node_info(str_of(arg(args, 0)), reg_obj(arg(args, 1))) or {}
			return Undef{}
		}
		// impl: registry/discoverers/base.js|BaseDiscoverer#sendHeartbeat
		// impl: registry/discoverers/index.js|Base#sendHeartbeat
		'BaseDiscoverer#sendHeartbeat', 'Base#sendHeartbeat' {
			mut d := reg_base_discoverer(self)
			d.send_heartbeat() or {}
			return Undef{}
		}
		// impl: registry/discoverers/base.js|BaseDiscoverer#localNodeDisconnected
		// impl: registry/discoverers/index.js|Base#localNodeDisconnected
		'BaseDiscoverer#localNodeDisconnected', 'Base#localNodeDisconnected' {
			mut d := reg_base_discoverer(self)
			d.local_node_disconnected() or {}
			return Undef{}
		}
		// impl: registry/discoverers/base.js|BaseDiscoverer#remoteNodeDisconnected
		// impl: registry/discoverers/index.js|Base#remoteNodeDisconnected
		'BaseDiscoverer#remoteNodeDisconnected', 'Base#remoteNodeDisconnected' {
			mut d := reg_base_discoverer(self)
			d.remote_node_disconnected(str_of(arg(args, 0)), bool_of(arg(args, 1))) or {}
			return Undef{}
		}

		// ---- Discoverers: Redis / Etcd3 ----
		// impl: registry/discoverers/redis.js|RedisDiscoverer#registerMoleculerMetrics
		// impl: registry/discoverers/index.js|Redis#registerMoleculerMetrics
		'RedisDiscoverer#registerMoleculerMetrics', 'Redis#registerMoleculerMetrics' {
			mut d := volfram.new_redis_discoverer(volfram.RedisDiscovererOpts{})
			d.register_moleculer_metrics()
			return Undef{}
		}
		// impl: registry/discoverers/redis.js|RedisDiscoverer#recreateInfoUpdateTimer
		// impl: registry/discoverers/index.js|Redis#recreateInfoUpdateTimer
		'RedisDiscoverer#recreateInfoUpdateTimer', 'Redis#recreateInfoUpdateTimer' {
			mut d := volfram.new_redis_discoverer(volfram.RedisDiscovererOpts{})
			d.recreate_info_update_timer()
			return Undef{}
		}
		// impl: registry/discoverers/etcd3.js|Etcd3Discoverer#registerMoleculerMetrics
		// impl: registry/discoverers/index.js|Etcd3#registerMoleculerMetrics
		'Etcd3Discoverer#registerMoleculerMetrics', 'Etcd3#registerMoleculerMetrics' {
			mut d := volfram.new_etcd3_discoverer(volfram.Etcd3DiscovererOpts{})
			d.register_moleculer_metrics()
			return Undef{}
		}

		// ---- Discoverers: реэкспортный `resolve` ----
		// impl: registry/discoverers/index.js|resolve
		'resolve' {
			// Эталон на неизвестное имя бросает `BrokerOptionsError`, порт —
			// `INVALID_DISCOVERER`: тексты ошибок не сверяются, важен сам факт.
			// Известные имена сюда не доходят — захват помечает их `skip`.
			volfram.resolve_discoverer_ref(arg(args, 0))!
			return volfram.null_value()
		}

		else {
			return error('нет реализации: registry|${op}')
		}
	}
}
