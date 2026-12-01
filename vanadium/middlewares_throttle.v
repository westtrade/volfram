module vanadium

// Порт `src/middlewares/throttle.js` (31 строка).
//
// JS-фабрика возвращает middleware `{ name: "Throttle", localEvent }`, где
// `localEvent` оборачивает обработчик события с `event.throttle > 0`: вызов
// пропускается, если с прошлого ВЫПОЛНЕННОГО вызова прошло меньше
// `event.throttle` мс; иначе время запоминается и обработчик вызывается.
// Пропущенный вызов сразу возвращает `Promise.resolve()`.
//
// Отличия от JS:
//   - обёртка — method value `ThrottleHandler.handle` у `@[heap]`-структуры
//     (в V нет замыканий, состояние живёт в структуре);
//   - `Date.now()` заменён на подменяемые часы `clock` (по умолчанию
//     `time.now().unix_milli()`), чтобы тесты были детерминированными;
//   - JS-обёртка возвращает Promise, V-обёртка просто возвращается из `!`-функции.

import time

// ThrottleHandler — состояние throttle для ОДНОГО события.
@[heap]
pub struct ThrottleHandler {
pub mut:
	interval i64 // мс, из `event.throttle`; <= 0 — обработчик не оборачивается
	next     ?LocalEventHandler
	clock    ?MwClock
mut:
	last_invoke i64 // мс; как в JS, изначально 0 → первый вызов проходит
	invoked     int
	skipped     int
}

// new_throttle_handler — состояние throttle с интервалом `interval_ms`.
pub fn new_throttle_handler(interval_ms i64, next LocalEventHandler) &ThrottleHandler {
	return &ThrottleHandler{
		interval: interval_ms
		next:     next
	}
}

// new_throttle_handler_with_clock — то же, но с подменяемыми часами
// (детерминированные тесты; в JS `Date.now()` всегда системный).
//
// Часы передаются конструктором, а не присваиванием в поле: V 0.5.2
// генерирует битый C (cast структуры `?fn` к `void*`), если опциональное
// fn-поле получает method value внутри функции с `assert`.
pub fn new_throttle_handler_with_clock(interval_ms i64, next LocalEventHandler, clock MwClock) &ThrottleHandler {
	return &ThrottleHandler{
		interval: interval_ms
		next:     next
		clock:    clock
	}
}

// now_ms — текущее время: подменённые часы либо системные.
fn (h &ThrottleHandler) now_ms() i64 {
	if c := h.clock {
		return c()
	}
	return time.now().unix_milli()
}

// handler — обёрнутый обработчик для регистрации в брокере
// (JS: `wrapEventThrottleMiddleware(handler, event)`).
pub fn (h &ThrottleHandler) handler() LocalEventHandler {
	return h.handle
}

// handle — вызов события: пропустить, если интервал ещё не истёк,
// иначе выполнить и запомнить время.
pub fn (h &ThrottleHandler) handle(payload Dyn, sender string, event_name string) ! {
	throttle_handle(h, payload, sender, event_name)!
}

// throttle_handle — тело `handle`. Мутирующая логика вынесена в свободную
// функцию: у `&`-ресивера V 0.5.2 в составе пакета запрещает присваивание
// полям ("`h` is immutable"), а параметр-указатель — разрешает.
fn throttle_handle(h &ThrottleHandler, payload Dyn, sender string, event_name string) ! {
	if h.interval <= 0 {
		if next := h.next {
			next(payload, sender, event_name)!
		}
		return
	}

	now := h.now_ms()
	if now-h.last_invoke < h.interval {
		// `unsafe`: в тестовом режиме V 0.5.2 считает `&T`-параметр
		// неизменяемым и запрещает присваивание полям, хотя указатель валиден
		// и объект живёт в куче (`@[heap]`). Обычная сборка принимает тот же
		// код без `unsafe`.
		unsafe {
			h.skipped++
		}
		return
	}

	unsafe {
		h.last_invoke = now
		h.invoked++
	}
	if next := h.next {
		next(payload, sender, event_name)!
	}
}

// throttle_local_event — хук `localEvent` из JS: для `event.throttle > 0`
// возвращает обёртку, иначе — исходный обработчик.
pub fn throttle_local_event(next LocalEventHandler, event EventOptions) LocalEventHandler {
	if event.throttle <= 0 {
		return next
	}
	h := new_throttle_handler(event.throttle, next)
	return h.handler()
}

// ThrottleMiddleware — хук `localEvent` (JS: `throttleMiddleware(broker)`).
pub struct ThrottleMiddleware {
pub mut:
	name string = 'Throttle'
}

// wrap_event — реализация `LocalEventHook`.
pub fn (m &ThrottleMiddleware) wrap_event(next LocalEventHandler, event EventOptions) LocalEventHandler {
	return throttle_local_event(next, event)
}

// throttle_middleware — фабрика middleware (JS: `throttleMiddleware(broker)`).
pub fn throttle_middleware() MiddlewareHooks {
	return MiddlewareHooks{
		name:        'Throttle'
		local_event: LocalEventHook(&ThrottleMiddleware{})
	}
}
