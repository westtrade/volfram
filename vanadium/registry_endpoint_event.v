module vanadium

// Порт `src/registry/endpoint-event.js` из MoleculerJS v0.15.2.
//
// EventEndpoint — эндпоинт события на узле: базовый `Endpoint` плюс сервис и
// схема события. В JS это наследник `Endpoint`, добавляющий `service` и `event`.
// В отличие от ActionEndpoint, JS не переопределяет `name` — имя эндпоинта
// события остаётся пустым (его задаёт EndpointList).
//
// Отличия от оригинала, неизбежные в V:
//   * Наследования нет — `Endpoint` встроен (embedding); методы базового типа
//     продублированы обёртками (`is_available`, `available`, `unavailable`,
//     `destroy`), потому что V не пробрасывает методы встроенной структуры.
//   * `registry`/`broker` — `Dyn` (Registry и ServiceBroker ещё не портированы).
//   * `service` — `&ServiceItem`; присваивание в литерале структуры требует
//     `unsafe { … }`, так как `ServiceItem` не помечен `@[heap]`.
//   * `update(event)` копирует схему (`.clone()`), чтобы эндпоинт не зависел от
//     последующих изменений карты у вызывающего кода.

// EventEndpoint — эндпоинт события.
pub struct EventEndpoint {
	Endpoint
pub mut:
	service &ServiceItem = unsafe { nil }
	event   map[string]Dyn
}

// new_event_endpoint — конструктор `new EventEndpoint(registry, broker, node, service, event)`.
pub fn new_event_endpoint(registry Dyn, broker Dyn, node &Node, service &ServiceItem, event map[string]Dyn) &EventEndpoint {
	return &EventEndpoint{
		Endpoint: new_endpoint(registry, broker, node)
		service:  unsafe { service }
		event:    event.clone()
	}
}

// update — обновление схемы события (JS `update(event)`).
pub fn (mut e EventEndpoint) update(event map[string]Dyn) {
	e.event = event.clone()
}

// ---- обёртки над методами встроенного Endpoint ----

// is_available — JS-геттер `isAvailable` базового Endpoint.
pub fn (e &EventEndpoint) is_available() bool {
	return e.Endpoint.is_available()
}

// available — пометить эндпоинт доступным.
pub fn (mut e EventEndpoint) available() {
	e.Endpoint.available()
}

// unavailable — пометить эндпоинт недоступным.
pub fn (mut e EventEndpoint) unavailable() {
	e.Endpoint.unavailable()
}

// destroy — освобождение ресурсов (в JS пустой метод базового класса).
pub fn (mut e EventEndpoint) destroy() {
	e.Endpoint.destroy()
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &EventEndpoint) str() string {
	return 'EventEndpoint'
}
