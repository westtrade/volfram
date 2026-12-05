module volfram

// Порт `src/registry/action-catalog.js` из MoleculerJS v0.15.2.
//
// ActionCatalog — каталог действий узлов кластера: для каждого имени действия
// держит `EndpointList` (список эндпоинтов, которые это действие реализуют) и
// умеет добавлять/удалять эндпоинты, проверять доступность и отдавать
// отфильтрованный список действий.
//
// Отличия от оригинала, неизбежные в V:
//   * `Map<string, EndpointList>` → `map[string]&EndpointList`; порядок обхода
//     карты неопределён, поэтому `list()` сортирует результат по имени — в JS
//     порядок вставки, в V детерминированный алфавитный;
//   * `Strategies.resolve(action.strategy)` → `catalog_resolve_strategy(Dyn)`
//     (возвращает `none`, если стратегия не распознана, — тогда берётся
//     стратегия каталога, как в JS `||`). Хелпер локальный, чтобы каталог не
//     зависел от `volfram/strategies_index.v` (он появляется отдельной волной);
//   * `registry.opts.strategyOptions` недоступен (`Registry` не портирован),
//     поэтому опции по умолчанию — поле `default_strategy_opts`;
//   * `EndpointFactory = ActionEndpoint` → `EndpointListKind.action`:
//     `EndpointList` хранит базовые `Endpoint` и схемы в параллельных срезах
//     (см. шапку `volfram/registry_endpoint_list.v`);
//   * `_.omit(ep.action, [...])` → `omit_action_fields()` — копия схемы без
//     `handler`/`remoteHandler`/`service` (эти ключи не помещаются в `Dyn` как
//     функции, поэтому их отсутствие ещё и обязательно);
//   * `list()` возвращает `[]map[string]Dyn` (в JS — массив объектов); вместо
//     `undefined`-полей ключи просто отсутствуют;
//   * `removeByService`/`removeByNodeID` переименованы в `remove_by_service`/
//     `remove_by_node_id`; добавлен `count()` (число имён действий).

// ActionCatalog — каталог действий (порт `class ActionCatalog`).
pub struct ActionCatalog {
pub mut:
	// registry — реестр; `Dyn`, пока `Registry` не портирован.
	registry Dyn
	// broker — брокер; `Dyn`, пока `ServiceBroker` не портирован.
	broker Dyn
	// strategy — стратегия балансировки по умолчанию (в JS `StrategyFactory`).
	strategy EndpointStrategy
	// default_strategy_opts — аналог `registry.opts.strategyOptions`.
	default_strategy_opts map[string]Dyn
	// actions — имя действия → список эндпоинтов.
	actions map[string]&EndpointList
	// order — порядок вставки имён. В JS `actions` — `Map`, и `list()` отдаёт
	// действия ровно в порядке вставки; `map` в V порядок не сохраняет, поэтому
	// он ведётся отдельно. Пустой список — обычная сортировка по имени.
	order []string
}

// new_action_catalog — конструктор
// `new ActionCatalog(registry, broker, StrategyFactory)`.
pub fn new_action_catalog(registry Dyn, broker Dyn, strategy EndpointStrategy) &ActionCatalog {
	return &ActionCatalog{
		registry:              registry
		broker:                broker
		strategy:              strategy
		default_strategy_opts: map[string]Dyn{}
		actions:               map[string]&EndpointList{}
	}
}

// add — добавить действие узла/сервиса. Если списка для имени ещё нет, он
// создаётся со стратегией действия (`action.strategy`) либо со стратегией
// каталога (JS `Strategies.resolve(action.strategy) || this.StrategyFactory`).
pub fn (mut c ActionCatalog) add(node &Node, service &ServiceItem, action map[string]Dyn) &EndpointList {
	name := as_string(action['name'] or { Dyn('') })
	mut list := c.actions[name] or { unsafe { nil } }
	if list == unsafe { nil } {
		mut strategy := c.strategy
		if raw := action['strategy'] {
			if resolved := catalog_resolve_strategy(raw) {
				strategy = resolved
			}
		}
		mut opts := c.default_strategy_opts.clone()
		if raw := action['strategyOptions'] {
			if is_map(raw) {
				opts = as_map(raw)
			}
		}
		list = new_endpoint_list(c.registry, c.broker, name, '', EndpointListKind.action,
			strategy, opts)
		c.actions[name] = list
		c.order << name
	}
	list.add(node, service, action)
	return list
}

// get — список эндпоинтов действия по имени (JS `get(actionName)`).
pub fn (c &ActionCatalog) get(action_name string) ?&EndpointList {
	if list := c.actions[action_name] {
		return list
	}
	return none
}

// is_available — есть ли у действия хотя бы один живой эндпоинт.
pub fn (c &ActionCatalog) is_available(action_name string) bool {
	if list := c.actions[action_name] {
		return list.has_available()
	}
	return false
}

// remove_by_service — удалить все эндпоинты сервиса из всех списков.
pub fn (mut c ActionCatalog) remove_by_service(service &ServiceItem) {
	mut names := c.actions.keys()
	names.sort()
	for name in names {
		mut list := c.actions[name] or { continue }
		list.remove_by_service(service)
	}
}

// remove_by_node_id — удалить эндпоинты узла для действия
// (JS `remove(actionName, nodeID)`).
pub fn (mut c ActionCatalog) remove_by_node_id(action_name string, node_id string) {
	mut list := c.actions[action_name] or { return }
	list.remove_by_node_id(node_id)
	// Отличие от JS: там `remove()` оставляет ключ с пустым списком, и он потом
	// всплывает в `list()` записью с `count: 0` и без `action`. Удаляем, чтобы
	// каталог не накапливал «призраков» удалённых узлов.
	if list.count() == 0 {
		c.actions.delete(action_name)
	}
}

// count — число имён действий в каталоге (в JS метода нет, семантика наша).
pub fn (c &ActionCatalog) count() int {
	return c.actions.len
}

// names — имена действий (отсортированы для детерминизма).
pub fn (c &ActionCatalog) names() []string {
	mut out := c.actions.keys()
	out.sort()
	return out
}

// ActionCatalogListOptions — опции `list()` (порт `ActionCatalogListOptions`).
pub struct ActionCatalogListOptions {
pub mut:
	only_local      bool
	only_available  bool
	skip_internal   bool
	with_endpoints  bool
}

// list — отфильтрованный список действий (порт `list({...})`).
// Сохраняет порядок первой регистрации, как JS Map; ключи, восстановленные
// из снимка без `order`, дописываются по имени для детерминированности.
pub fn (c &ActionCatalog) list(opts ActionCatalogListOptions) []map[string]Dyn {
	mut res := []map[string]Dyn{}
	names := ordered_keys(c.order, c.actions.keys())
	for key in names {
		if opts.skip_internal && key.starts_with('$') {
			continue
		}
		list := c.actions[key] or { continue }
		if opts.only_local && !list.has_local() {
			continue
		}
		if opts.only_available && !list.has_available() {
			continue
		}
		mut item := map[string]Dyn{}
		item['name'] = Dyn(key)
		item['count'] = Dyn(list.count())
		item['hasLocal'] = Dyn(list.has_local())
		item['available'] = Dyn(list.has_available())
		count := list.count()
		if count > 0 {
			endpoints := list.get_endpoints()
			if endpoints.len > 0 {
				first := endpoints[0]
				item['action'] = Dyn(omit_action_fields(list.data_of(first)))
			}
		}
		// JS: `if (item.action && item.action.protected === true) return;`
		if act := item['action'] {
			if is_map(act) {
				am := as_map(act)
				if as_bool(am['protected'] or { Dyn(false) }) {
					continue
				}
			}
		}
		if opts.with_endpoints {
			if count > 0 {
				mut eps := []Dyn{}
				for ep in list.get_endpoints() {
					mut e := map[string]Dyn{}
					e['nodeID'] = Dyn(ep.node.id)
					e['state'] = Dyn(ep.state)
					e['available'] = Dyn(ep.node.available)
					eps << Dyn(e)
				}
				item['endpoints'] = Dyn(eps)
			}
		}
		res << item
	}
	return res
}

// omit_action_fields — копия схемы действия без `handler`, `remoteHandler`,
// `service` (JS `_.omit(ep.action, ["handler","remoteHandler","service"])`).
fn omit_action_fields(action map[string]Dyn) map[string]Dyn {
	mut out := map[string]Dyn{}
	for k, v in action {
		if k == 'handler' || k == 'remoteHandler' || k == 'service' {
			continue
		}
		out[k] = v
	}
	return out
}

// catalog_resolve_strategy — разобрать стратегию действия в enum.
//
// Имена совпадают с `src/strategies/index.js` (включая camelCase-варианты,
// которые встречаются в схемах пользователей). Неизвестное имя — `none`,
// вызывающий берёт стратегию каталога (JS: `resolve(...) || factory`).
fn catalog_resolve_strategy(raw Dyn) ?EndpointStrategy {
	if raw is EndpointStrategy {
		return raw
	}
	if !(raw is string) {
		return none
	}
	text := as_string(raw)
	name := text.to_lower().replace('-', '_')
	match name {
		'random' { return EndpointStrategy.random }
		'round_robin', 'roundrobin' { return EndpointStrategy.round_robin }
		'latency' { return EndpointStrategy.first }
		'cpu_usage', 'cpuusage' { return EndpointStrategy.first }
		else { return none }
	}
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &ActionCatalog) str() string {
	return 'ActionCatalog'
}
