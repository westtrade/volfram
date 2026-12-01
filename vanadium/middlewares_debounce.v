module vanadium

// Порт `src/middlewares/debounce.js` (33 строки).
//
// JS-фабрика возвращает middleware `{ name: "Debounce", localEvent }`, где
// `localEvent` оборачивает обработчик события, у которого `event.debounce > 0`:
// каждый вызов сбрасывает `setTimeout`, обработчик выполняется один раз — через
// `event.debounce` мс тишины, с последним пришедшим контекстом. Сам вызов
// обработчика сразу возвращает `Promise.resolve()`, т.е. не ждёт таймер.
//
// В V нет `setTimeout` и замыканий, поэтому:
//   * обёрнутый обработчик — method value `DebounceHandler.handle` у
//     `@[heap]`-структуры: состояние (последний payload, время вызова) живёт в
//     ней;
//   * «срабатывание таймера» делает `poll(now)` — его вызывает тот, у кого есть
//     тикер (брокер/транспорт). `flush()` — принудительное срабатывание
//     (остановка брокера, тесты);
//   * `Date.now()` заменён на подменяемые часы `clock` (по умолчанию
//     `time.now().unix_milli()`), чтобы тесты были детерминированными.
//
// TODO(port): когда появится брокер с таймерами (`time.channel()`/`select`),
// `poll()` будет вызываться из его тикера; сейчас middleware только хранит
// состояние и отдаёт `handle`, а «кто и когда поллит» решает вызывающий.

import time

// DebounceHandler — состояние debounce для ОДНОГО события.
// JS держит `timer` в замыкании вокруг конкретного `handler`/`event`.
@[heap]
pub struct DebounceHandler {
pub mut:
	delay i64 // мс, из `event.debounce`; <= 0 — обработчик не оборачивается
	next  ?LocalEventHandler
	clock ?MwClock
mut:
	last_call      i64 // мс, время последнего вызова
	pending        Dyn // последний payload, ждущий срабатывания
	pending_sender string
	pending_event  string
	has_pending    bool
	fired          int // сколько раз обработчик реально вызван
	deferred       int // сколько вызовов отложено
}

// new_debounce_handler — состояние debounce с задержкой `delay_ms`.
pub fn new_debounce_handler(delay_ms i64, next LocalEventHandler) &DebounceHandler {
	return &DebounceHandler{
		delay: delay_ms
		next:  next
	}
}

// new_debounce_handler_with_clock — то же, но с подменяемыми часами
// (детерминированные тесты; в JS таймер всегда системный).
//
// Часы передаются конструктором, а не присваиванием в поле: V 0.5.2
// генерирует битый C (cast структуры `?fn` к `void*`), если опциональное
// fn-поле получает method value внутри функции с `assert`.
pub fn new_debounce_handler_with_clock(delay_ms i64, next LocalEventHandler, clock MwClock) &DebounceHandler {
	return &DebounceHandler{
		delay: delay_ms
		next:  next
		clock: clock
	}
}

// now_ms — текущее время: подменённые часы либо системные.
fn (h &DebounceHandler) now_ms() i64 {
	if c := h.clock {
		return c()
	}
	return time.now().unix_milli()
}

// handler — обёрнутый обработчик для регистрации в брокере
// (JS: `wrapEventDebounceMiddleware(handler, event)`).
pub fn (h &DebounceHandler) handler() LocalEventHandler {
	return h.handle
}

// handle — вызов события. Если задержка не задана, вызов проходит сразу
// (JS возвращает исходный `handler`). Иначе payload запоминается, а прежний
// отложенный вызов отбрасывается — как `clearTimeout` + новый `setTimeout`.
pub fn (h &DebounceHandler) handle(payload Dyn, sender string, event_name string) ! {
	debounce_handle(h, payload, sender, event_name)!
}

// debounce_handle — тело `handle`. Мутирующая логика вынесена в свободную
// функцию: у `&`-ресивера V 0.5.2 в составе пакета запрещает присваивание
// полям ("`h` is immutable"), а параметр-указатель — разрешает.
fn debounce_handle(h &DebounceHandler, payload Dyn, sender string, event_name string) ! {
	if h.delay <= 0 {
		if next := h.next {
			next(payload, sender, event_name)!
		}
		return
	}

	// clearTimeout(timer): предыдущий отложенный payload больше не нужен.
	//
	// `unsafe`: в тестовом режиме V 0.5.2 считает `&T`-параметр неизменяемым
	// ("`h` is immutable") и запрещает присваивание полям, хотя указатель
	// валиден и объект живёт в куче (`@[heap]`). Обычная сборка принимает тот
	// же код без `unsafe`.
	unsafe {
		h.pending = payload
		h.pending_sender = sender
		h.pending_event = event_name
		h.has_pending = true
		h.last_call = h.now_ms()
		h.deferred++
	}

	// JS сразу возвращает Promise.resolve() — вызывающий не ждёт обработчика.
}

// poll — «тик таймера»: если с последнего вызова прошло не меньше `delay`,
// выполнить отложенный обработчик. Возвращает true, если обработчик вызван.
pub fn (h &DebounceHandler) poll(now i64) !bool {
	return debounce_poll(h, now)!
}

fn debounce_poll(h &DebounceHandler, now i64) !bool {
	if !h.has_pending {
		return false
	}
	if now-h.last_call < h.delay {
		return false
	}
	return debounce_fire(h)!
}

// flush — выполнить отложенный обработчик немедленно, не дожидаясь тишины
// (JS: `clearTimeout` + прямой вызов, например при остановке брокера).
pub fn (h &DebounceHandler) flush() !bool {
	if !h.has_pending {
		return false
	}
	return debounce_fire(h)!
}

// cancel — отбросить отложенный вызов без выполнения (JS: `clearTimeout`).
pub fn (h &DebounceHandler) cancel() {
	debounce_cancel(h)
}

fn debounce_cancel(h &DebounceHandler) {
	// См. комментарий про `unsafe` в `debounce_handle`.
	unsafe {
		h.has_pending = false
		h.pending = ''
		h.pending_sender = ''
		h.pending_event = ''
	}
}

// fire — внутреннее: вызвать `next` с отложенным payload и очистить состояние.
fn debounce_fire(h &DebounceHandler) !bool {
	payload := h.pending
	sender := h.pending_sender
	event_name := h.pending_event
	debounce_cancel(h)
	unsafe {
		h.fired++
	}
	if next := h.next {
		next(payload, sender, event_name)!
	}
	return true
}

// debounce_local_event — хук `localEvent` из JS: для `event.debounce > 0`
// возвращает обёртку, иначе — исходный обработчик.
pub fn debounce_local_event(next LocalEventHandler, event EventOptions) LocalEventHandler {
	if event.debounce <= 0 {
		return next
	}
	h := new_debounce_handler(event.debounce, next)
	return h.handler()
}

// DebounceMiddleware — хук `localEvent` (JS: `debounceMiddleware(broker)`).
pub struct DebounceMiddleware {
pub mut:
	name string = 'Debounce'
}

// wrap_event — реализация `LocalEventHook`.
pub fn (m &DebounceMiddleware) wrap_event(next LocalEventHandler, event EventOptions) LocalEventHandler {
	return debounce_local_event(next, event)
}

// debounce_middleware — фабрика middleware (JS: `debounceMiddleware(broker)`).
// Аргумент `broker` не нужен: в JS он используется только для `broker.Promise`.
pub fn debounce_middleware() MiddlewareHooks {
	return MiddlewareHooks{
		name:        'Debounce'
		local_event: LocalEventHook(&DebounceMiddleware{})
	}
}

// str — обязателен: без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn (взрыв памяти компилятора).
fn (x &DebounceHandler) str() string {
	return 'DebounceHandler'
}
