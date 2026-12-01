module vanadium

// Порт `src/registry/endpoint.js` из MoleculerJS v0.15.2.
//
// Endpoint — «точка присутствия» узла в реестре: ссылка на узел и флаг доступности.
// Наследники (EndpointAction/EndpointEvent в JS) добавляют имя действия/события.
//
// Отличия от оригинала, неизбежные в V:
//   * `registry` и `broker` хранятся как `Dyn`: типы `Registry`/`ServiceBroker`
//     ещё не портированы. TODO(port): заменить на `&Registry` и `&ServiceBroker`,
//     когда появятся registry.v и broker.v.
//   * JS-геттер `isAvailable` → метод `is_available()` (в V нет геттеров).
//   * `local` вычисляется из `node.local`: в JS это `node.id === broker.nodeID`,
//     но брокера в сигнатуре конструктора пока нет. Узел локального брокера
//     помечается `local = true` при создании, так что результат совпадает.
//   * `available()`/`unavailable()` и выбор эндпоинта (`next_action`/`next_event`)
//     в v0.15.2 живут в EndpointList/стратегиях; здесь они добавлены как
//     расширение порта, чтобы поведение эндпоинта было проверяемым без каталогов.
//     В JS `mut`-аргументов нет, поэтому состояние round-robin хранится в поле
//     `rr_index` самого эндпоинта: `next_action` вызывается на «эндпоинте-курсоре».

import rand

// Endpoint — доступность узла для вызовов/событий.
pub struct Endpoint {
pub mut:
	registry Dyn // TODO(port): &Registry
	broker   Dyn // TODO(port): &ServiceBroker
	id       string
	node     &Node = unsafe { nil }
	local    bool
	state    bool
	// rr_index — позиция round-robin между вызовами next_action/next_event.
	rr_index int
}

// new_endpoint — конструктор Endpoint(registry, broker, node).
pub fn new_endpoint(registry Dyn, broker Dyn, node &Node) &Endpoint {
	return &Endpoint{
		registry: registry
		broker:   broker
		id:       node.id
		node:     node
		local:    node.local
		state:    true
	}
}

// destroy — освобождение ресурсов эндпоинта. В JS пустой; сохранён как хук
// для наследников (EndpointList вызывает его при удалении).
pub fn (mut e Endpoint) destroy() {}

// is_available — JS-геттер `isAvailable`.
pub fn (e &Endpoint) is_available() bool {
	return e.state
}

// available — пометить эндпоинт доступным.
pub fn (mut e Endpoint) available() {
	e.state = true
}

// unavailable — пометить эндпоинт недоступным (например, узел отключился).
pub fn (mut e Endpoint) unavailable() {
	e.state = false
}

// update — обновление свойств. В JS пустой; наследники переопределяют
// (EndpointAction.update(action), EndpointEvent.update(event)).
pub fn (mut e Endpoint) update() {}

// ---- выбор эндпоинта (расширение порта) ----

// EndpointStrategy — стратегия выбора доступного эндпоинта.
// В JS это объекты StrategyBase/RandomStrategy/RoundRobinStrategy.
pub enum EndpointStrategy {
	first
	random
	round_robin
}

// next_action — следующее доступное действие из `candidates`.
// `e` — курсор: в нём же хранится позиция round-robin.
// Возвращает `none`, если доступных эндпоинтов нет.
pub fn (mut e Endpoint) next_action(candidates []&Endpoint, strategy EndpointStrategy) ?&Endpoint {
	picked, next_index := select_endpoint(candidates, strategy, e.rr_index) or { return none }
	e.rr_index = next_index
	return picked
}

// next_event — следующее доступное событие из `candidates`.
// Логика выбора та же, что у действий: в JS оба каталога используют стратегию.
pub fn (mut e Endpoint) next_event(candidates []&Endpoint, strategy EndpointStrategy) ?&Endpoint {
	picked, next_index := select_endpoint(candidates, strategy, e.rr_index) or { return none }
	e.rr_index = next_index
	return picked
}

// select_endpoint — общая реализация выбора: фильтр по доступности + стратегия.
// Возвращает выбранный эндпоинт и новое значение счётчика round-robin.
pub fn select_endpoint(candidates []&Endpoint, strategy EndpointStrategy, counter int) ?(&Endpoint, int) {
	mut available := []&Endpoint{cap: candidates.len}
	for ep in candidates {
		if ep != unsafe { nil } && ep.is_available() {
			available << ep
		}
	}
	if available.len == 0 {
		return none
	}

	match strategy {
		.first {
			return available[0], counter
		}
		.random {
			idx := rand.intn(available.len) or { 0 }
			return available[idx], counter
		}
		.round_robin {
			idx := counter % available.len
			return available[idx], counter + 1
		}
	}
}
