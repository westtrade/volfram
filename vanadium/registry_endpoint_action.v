module vanadium

// Порт `src/registry/endpoint-action.js` из MoleculerJS v0.15.2.
//
// ActionEndpoint — эндпоинт конкретного действия на узле: базовый `Endpoint`
// плюс сервис и схема действия. В JS это наследник `Endpoint`, который
// добавляет поля `service`, `action` и имя `"${nodeID}:${action.name}"`.
//
// Отличия от оригинала, неизбежные в V:
//   * Наследования нет — `Endpoint` встроен (embedding). V пробрасывает только
//     поля, но НЕ методы встроенной структуры, поэтому методы базового типа
//     продублированы обёртками: `is_available`, `available`, `unavailable`,
//     `destroy`. Без них `ep.unavailable()` на `ActionEndpoint` не собирается.
//   * `registry`/`broker` — `Dyn`: типы `Registry`/`ServiceBroker` ещё не
//     портированы (так же, как в `registry_endpoint.v`).
//   * `service` — `&ServiceItem` (в JS — объект Service из реестра). В литерале
//     структуры присваивание идёт через `unsafe { … }`: `ServiceItem` не помечен
//     `@[heap]`, и V иначе считает ссылку потенциально стековой.
//   * `update(action)` копирует схему (`.clone()`): карты в V — ссылки, а
//     эндпоинт не должен меняться вслед за правками схемы у вызывающего кода.
//   * `name` вычисляется один раз в конструкторе, как в JS. Если в схеме нет
//     поля `name`, остаётся `"${nodeID}:"` (в JS было бы `undefined`).

// ActionEndpoint — эндпоинт действия.
pub struct ActionEndpoint {
	Endpoint
pub mut:
	service &ServiceItem      = unsafe { nil }
	action  map[string]Dyn
	name    string
}

// new_action_endpoint — конструктор `new ActionEndpoint(registry, broker, node, service, action)`.
pub fn new_action_endpoint(registry Dyn, broker Dyn, node &Node, service &ServiceItem, action map[string]Dyn) &ActionEndpoint {
	act_name := str_field(action, 'name')
	return &ActionEndpoint{
		Endpoint: new_endpoint(registry, broker, node)
		service:  unsafe { service }
		action:   action.clone()
		name:     '${node.id}:${act_name}'
	}
}

// update — обновление схемы действия (JS `update(action)`).
pub fn (mut e ActionEndpoint) update(action map[string]Dyn) {
	e.action = action.clone()
}

// ---- обёртки над методами встроенного Endpoint ----

// is_available — JS-геттер `isAvailable` базового Endpoint.
pub fn (e &ActionEndpoint) is_available() bool {
	return e.Endpoint.is_available()
}

// available — пометить эндпоинт доступным.
pub fn (mut e ActionEndpoint) available() {
	e.Endpoint.available()
}

// unavailable — пометить эндпоинт недоступным.
pub fn (mut e ActionEndpoint) unavailable() {
	e.Endpoint.unavailable()
}

// destroy — освобождение ресурсов (в JS пустой метод базового класса).
pub fn (mut e ActionEndpoint) destroy() {
	e.Endpoint.destroy()
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &ActionEndpoint) str() string {
	return 'ActionEndpoint'
}
