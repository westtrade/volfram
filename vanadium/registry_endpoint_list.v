module vanadium

// Порт `src/registry/endpoint-list.js` из MoleculerJS v0.15.2.
//
// EndpointList — список эндпоинтов одного действия/события (в JS — один класс
// на оба случая, параметризованный фабрикой `EndPointFactory`). Список умеет
// добавлять/удалять эндпоинты, держать их локальное подмножество, считать
// доступные и выбирать следующий по стратегии балансировки.
//
// Отличия от оригинала, неизбежные в V:
//   * Вместо фабрики `EndPointFactory` — enum `EndpointListKind`. Наследования в
//     V нет: `&ActionEndpoint` нельзя привести к `&Endpoint`, поэтому список
//     хранит базовые `Endpoint`, а схему действия/события и сервис — в
//     параллельных срезах `schemas`/`services` (в JS это поля
//     `ep.action`/`ep.event` и `ep.service` наследников). Доступ к ним —
//     `service_of(ep)` и `data_of(ep)`. Сами `ActionEndpoint`/`EventEndpoint`
//     создаёт `Registry`; списку они не нужны — `kind` задаёт вид схемы и имя.
//   * `registry.opts.preferLocal` недоступен (`Registry` не портирован), поэтому
//     предпочтение локального узла — поле `prefer_local` (по умолчанию `false`).
//   * `StrategyFactory` → enum `EndpointStrategy` + общий `select_endpoint()` из
//     `registry_endpoint.v`; счётчик round-robin хранится в поле `rr_index`
//     списка и сбрасывается при любом изменении набора эндпоинтов.
//   * `select(list, ctx)` в JS бросает `MoleculerServerError('INVALID_ENDPOINT')`;
//     здесь метод возвращает `!&Endpoint` с той же ошибкой. `next()`/`next_local()`
//     объявлены как `?&Endpoint` (стиль пакета) и в недостижимом на практике
//     случае ошибки стратегии дают `none`.
//   * `next`/`nextLocal`/`count`/`getEndpointByNodeID`/`hasNodeID` переименованы
//     в `next`/`next_local`/`count`/`get_endpoint_by_node_id`/`has_node_id`.
//   * `destroy()` эндпоинта вызывается при удалении, как в JS.
//   * Добавлены хелперы порта: `get_endpoints()` (копия среза), `has(ep)`,
//     `endpoint_name(ep)` — в JS имя эндпоинта действия собирает наследник
//     (`"${nodeID}:${action.name}"`), здесь его можно получить у списка.

// EndpointListKind — вид схемы, которую хранит список (в JS это `EndPointFactory`):
// `action` — схема действия и имя `"${nodeID}:${name}"`, `event` — схема события.
pub enum EndpointListKind {
	action
	event
}

// EndpointList — список эндпоинтов одного действия/события.
pub struct EndpointList {
pub mut:
	registry  Dyn // TODO(port): &Registry
	broker    Dyn // TODO(port): &ServiceBroker
	name      string
	group     string
	// internal — служебный список (имя начинается с '$'): выбирается только локальный.
	internal  bool
	kind      EndpointListKind
	strategy  EndpointStrategy
	// strategy_opts — опции стратегии (в JS `strategyOptions`).
	strategy_opts map[string]Dyn
	// prefer_local — аналог `registry.opts.preferLocal`.
	prefer_local    bool
	endpoints       []&Endpoint
	local_endpoints []&Endpoint
	// services[i] — сервис эндпоинта endpoints[i] (в JS `ep.service`).
	services []&ServiceItem
	// schemas[i] — схема действия/события endpoints[i] (в JS `ep.action`/`ep.event`).
	schemas []map[string]Dyn
	// rr_index — счётчик round-robin; сбрасывается при изменении набора.
	rr_index int
}

// new_endpoint_list — конструктор
// `new EndpointList(registry, broker, name, group, EndPointFactory, StrategyFactory, strategyOptions)`.
// `strategy_opts` — необязательный последний аргумент (в JS `strategyOptions`).
pub fn new_endpoint_list(registry Dyn, broker Dyn, name string, group string, kind EndpointListKind, strategy EndpointStrategy, strategy_opts ?map[string]Dyn) &EndpointList {
	mut opts := map[string]Dyn{}
	if o := strategy_opts {
		opts = o.clone()
	}
	return &EndpointList{
		registry:        registry
		broker:          broker
		name:            name
		group:           group
		internal:        name.starts_with('$')
		kind:            kind
		strategy:        strategy
		strategy_opts:   opts
		endpoints:       []&Endpoint{}
		local_endpoints: []&Endpoint{}
		services:        []&ServiceItem{}
		schemas:         []map[string]Dyn{}
	}
}

// add — добавить эндпоинт узла/сервиса. Если эндпоинт этого узла для этого
// сервиса уже есть, обновляется его схема и возвращается существующий
// (JS `add(node, service, data)`).
pub fn (mut l EndpointList) add(node &Node, service &ServiceItem, data map[string]Dyn) &Endpoint {
	idx := l.index_of(node.id, service.name)
	if idx >= 0 {
		l.services[idx] = service
		l.schemas[idx] = data.clone()
		return l.endpoints[idx]
	}

	ep := new_endpoint(l.registry, l.broker, node)
	l.endpoints << ep
	l.services << service
	l.schemas << data.clone()
	// Набор изменился — round-robin начинается заново (в JS счётчик живёт в
	// объекте стратегии и не сбрасывается; см. шапку файла).
	l.rr_index = 0
	l.set_local_endpoints()
	return ep
}

// get_first — первый эндпоинт списка (JS `getFirst()`).
pub fn (l &EndpointList) get_first() ?&Endpoint {
	if l.endpoints.len > 0 {
		return l.endpoints[0]
	}
	return none
}

// select — выбрать эндпоинт стратегией. В отличие от `next`, не фильтрует по
// доступности: фильтрацию делает вызывающий (как и в JS).
// Ошибка `INVALID_ENDPOINT` соответствует исключению из JS.
pub fn (mut l EndpointList) select(list []&Endpoint, ctx Dyn) !&Endpoint {
	picked, next_counter := select_endpoint(list, l.strategy, l.rr_index) or {
		return IError(moleculer_server_error('Strategy returned an invalid endpoint.', 500,
			'INVALID_ENDPOINT', {
			'strategy': Dyn(strategy_name(l.strategy))
		}))
	}
	l.rr_index = next_counter
	return picked
}

// next — следующий эндпоинт для вызова действия/события (JS `next(ctx)`).
// `none`, если эндпоинтов нет или все недоступны.
pub fn (mut l EndpointList) next(ctx Dyn) ?&Endpoint {
	// Список пуст.
	if l.endpoints.len == 0 {
		return none
	}

	// Служебный сервис — всегда локальный узел.
	if l.internal && l.has_local() {
		return l.next_local(ctx)
	}

	// Единственный эндпоинт — выбирать нечего.
	if l.endpoints.len == 1 {
		item := l.endpoints[0]
		if item != unsafe { nil } && item.is_available() {
			return item
		}
		return none
	}

	// Предпочитаем локальный узел, если он доступен.
	if l.prefer_local && l.has_local() {
		if ep := l.next_local(ctx) {
			if ep.is_available() {
				return ep
			}
		}
	}

	mut available := []&Endpoint{cap: l.endpoints.len}
	for ep in l.endpoints {
		if ep != unsafe { nil } && ep.is_available() {
			available << ep
		}
	}
	if available.len == 0 {
		return none
	}

	return l.select(available, ctx) or { return none }
}

// next_local — следующий локальный эндпоинт (JS `nextLocal(ctx)`).
pub fn (mut l EndpointList) next_local(ctx Dyn) ?&Endpoint {
	if l.local_endpoints.len == 0 {
		return none
	}

	if l.local_endpoints.len == 1 {
		item := l.local_endpoints[0]
		if item != unsafe { nil } && item.is_available() {
			return item
		}
		return none
	}

	mut available := []&Endpoint{cap: l.local_endpoints.len}
	for ep in l.local_endpoints {
		if ep != unsafe { nil } && ep.is_available() {
			available << ep
		}
	}
	if available.len == 0 {
		return none
	}

	return l.select(available, ctx) or { return none }
}

// has_available — есть ли хотя бы один доступный эндпоинт (JS `hasAvailable()`).
pub fn (l &EndpointList) has_available() bool {
	for ep in l.endpoints {
		if ep != unsafe { nil } && ep.is_available() {
			return true
		}
	}
	return false
}

// has_local — есть ли локальные эндпоинты (JS `hasLocal()`).
pub fn (l &EndpointList) has_local() bool {
	return l.local_endpoints.len > 0
}

// set_local_endpoints — пересобрать локальное подмножество (JS `setLocalEndpoints()`).
pub fn (mut l EndpointList) set_local_endpoints() {
	mut locals := []&Endpoint{cap: l.endpoints.len}
	for ep in l.endpoints {
		if ep != unsafe { nil } && ep.local {
			locals << ep
		}
	}
	l.local_endpoints = locals
}

// count — количество эндпоинтов (JS `count()`).
pub fn (l &EndpointList) count() int {
	return l.endpoints.len
}

// get_endpoint_by_node_id — доступный эндпоинт указанного узла (JS
// `getEndpointByNodeID`). Недоступный узел даёт `none`, как `null` в JS.
pub fn (l &EndpointList) get_endpoint_by_node_id(node_id string) ?&Endpoint {
	for ep in l.endpoints {
		if ep != unsafe { nil } && ep.id == node_id {
			if ep.is_available() {
				return ep
			}
			return none
		}
	}
	return none
}

// has_node_id — есть ли в списке эндпоинт узла (JS `hasNodeID`), без учёта доступности.
pub fn (l &EndpointList) has_node_id(node_id string) bool {
	for ep in l.endpoints {
		if ep != unsafe { nil } && ep.id == node_id {
			return true
		}
	}
	return false
}

// remove_by_service — удалить все эндпоинты сервиса (JS `removeByService`).
// Сравнение по идентичности объекта, как `ep.service == service` в JS.
pub fn (mut l EndpointList) remove_by_service(service &ServiceItem) {
	mut kept_eps := []&Endpoint{cap: l.endpoints.len}
	mut kept_services := []&ServiceItem{cap: l.services.len}
	mut kept_schemas := []map[string]Dyn{cap: l.schemas.len}
	mut removed := false

	for i in 0 .. l.endpoints.len {
		// Сравнение идентичности: `&ServiceItem == &ServiceItem` в V делает
		// глубокое сравнение структур, поэтому сравниваем адреса.
		if l.services[i] != unsafe { nil } && voidptr(l.services[i]) == voidptr(service) {
			removed = true
			l.endpoints[i].destroy()
			continue
		}
		kept_eps << l.endpoints[i]
		kept_services << l.services[i]
		kept_schemas << l.schemas[i]
	}

	l.endpoints = kept_eps
	l.services = kept_services
	l.schemas = kept_schemas
	if removed {
		l.rr_index = 0
	}
	l.set_local_endpoints()
}

// remove_by_node_id — удалить все эндпоинты узла (JS `removeByNodeID`).
pub fn (mut l EndpointList) remove_by_node_id(node_id string) {
	mut kept_eps := []&Endpoint{cap: l.endpoints.len}
	mut kept_services := []&ServiceItem{cap: l.services.len}
	mut kept_schemas := []map[string]Dyn{cap: l.schemas.len}
	mut removed := false

	for i in 0 .. l.endpoints.len {
		if l.endpoints[i] != unsafe { nil } && l.endpoints[i].id == node_id {
			removed = true
			l.endpoints[i].destroy()
			continue
		}
		kept_eps << l.endpoints[i]
		kept_services << l.services[i]
		kept_schemas << l.schemas[i]
	}

	l.endpoints = kept_eps
	l.services = kept_services
	l.schemas = kept_schemas
	if removed {
		l.rr_index = 0
	}
	l.set_local_endpoints()
}

// ---- хелперы порта (в JS их нет или они живут в наследниках) ----

// get_endpoints — копия среза эндпоинтов (безопасно отдавать наружу).
pub fn (l &EndpointList) get_endpoints() []&Endpoint {
	return l.endpoints.clone()
}

// has — есть ли конкретный эндпоинт в списке.
pub fn (l &EndpointList) has(ep &Endpoint) bool {
	return l.index_of_ep(ep) >= 0
}

// service_of — сервис эндпоинта (в JS `ep.service`).
pub fn (l &EndpointList) service_of(ep &Endpoint) &ServiceItem {
	idx := l.index_of_ep(ep)
	if idx < 0 {
		return unsafe { nil }
	}
	return l.services[idx]
}

// data_of — схема действия/события эндпоинта (в JS `ep.action`/`ep.event`).
pub fn (l &EndpointList) data_of(ep &Endpoint) map[string]Dyn {
	idx := l.index_of_ep(ep)
	if idx < 0 {
		return map[string]Dyn{}
	}
	return l.schemas[idx]
}

// endpoint_name — имя эндпоинта действия (`"${nodeID}:${name}"`), как его
// собирает ActionEndpoint. Для списков событий JS имени не задаёт — возвращается
// `nodeID`.
pub fn (l &EndpointList) endpoint_name(ep &Endpoint) string {
	if ep == unsafe { nil } {
		return ''
	}
	if l.kind == .action {
		return '${ep.id}:${l.name}'
	}
	return ep.id
}

// ---- внутренние помощники ----

// index_of — индекс эндпоинта узла/сервиса; -1, если нет.
fn (l &EndpointList) index_of(node_id string, service_name string) int {
	for i in 0 .. l.endpoints.len {
		ep := l.endpoints[i]
		if ep == unsafe { nil } {
			continue
		}
		// JS сравнивает `ep.node == node` (идентичность), здесь — id узла:
		// после переподключения узел может быть новым объектом с тем же id.
		if ep.id == node_id && l.services[i] != unsafe { nil } && l.services[i].name == service_name {
			return i
		}
	}
	return -1
}

// index_of_ep — индекс конкретного эндпоинта; -1, если нет.
fn (l &EndpointList) index_of_ep(ep &Endpoint) int {
	for i in 0 .. l.endpoints.len {
		// Идентичность, а не глубокое сравнение: `&Endpoint == &Endpoint`
		// сравнивало бы поля (включая `Dyn`-карты).
		if voidptr(l.endpoints[i]) == voidptr(ep) {
			return i
		}
	}
	return -1
}

// strategy_name — имя стратегии для поля `data.strategy` ошибки INVALID_ENDPOINT.
// В JS там `typeof this.strategy` (всегда "object"), здесь — осмысленное имя.
fn strategy_name(s EndpointStrategy) string {
	return match s {
		.first { 'first' }
		.random { 'random' }
		.round_robin { 'round-robin' }
	}
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &EndpointList) str() string {
	return 'EndpointList'
}
