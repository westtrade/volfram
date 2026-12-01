module vanadium

// Тесты поведения `middlewares_debounce.v` (порт `src/middlewares/debounce.js`).
//
// JS-логика: при `event.debounce > 0` каждый вызов сбрасывает таймер и
// запоминает payload; обработчик вызывается один раз — через `debounce` мс
// после последнего вызова. Здесь таймер заменён на явный `poll(now)`, время
// подаётся подменяемыми часами, поэтому проверки детерминированы.

// ---- запись вызовов обработчика ----

@[heap]
struct EvRecorder {
mut:
	calls []string
}

fn (mut r EvRecorder) on_event(payload Dyn, sender string, event_name string) ! {
	r.calls << '${payload as string}|${sender}|${event_name}'
}

fn (mut r EvRecorder) last() string {
	if r.calls.len == 0 {
		return ''
	}
	return r.calls[r.calls.len - 1]
}

// ---- подменяемые часы ----

@[heap]
struct FakeClock {
mut:
	now i64
}

fn (c &FakeClock) millis() i64 {
	return c.now
}

fn (mut c FakeClock) advance(ms i64) {
	c.now += ms
}

fn test_debounce_zero_delay_calls_immediately() {
	mut rec := &EvRecorder{}
	mut h := new_debounce_handler(0, rec.on_event)
	h.handle('a', 'sender', 'ev') or { panic(err) }

	// delay <= 0 — обёртки нет, как `return handler` в JS.
	assert rec.calls.len == 1
	assert rec.last() == 'a|sender|ev'
	assert h.deferred == 0
	assert h.fired == 0
	assert h.has_pending == false
}

fn test_debounce_first_call_is_deferred() {
	mut clock := &FakeClock{now: 1000}
	mut rec := &EvRecorder{}
	h := new_debounce_handler_with_clock(100, rec.on_event, MwClock(clock.millis))

	h.handle('a', 's', 'ev') or { panic(err) }

	// JS: `setTimeout(...)`, затем сразу `Promise.resolve()` — обработчик не вызван.
	assert rec.calls.len == 0
	assert h.has_pending
	assert h.deferred == 1
	assert h.last_call == 1000
}

fn test_debounce_poll_before_delay_does_nothing() {
	mut clock := &FakeClock{now: 1000}
	mut rec := &EvRecorder{}
	h := new_debounce_handler_with_clock(100, rec.on_event, MwClock(clock.millis))
	h.handle('a', 's', 'ev') or { panic(err) }

	clock.advance(99)
	fired := h.poll(clock.now) or { panic(err) }
	assert fired == false
	assert rec.calls.len == 0

	clock.advance(1)
	fired2 := h.poll(clock.now) or { panic(err) }
	assert fired2 == true
	assert rec.calls.len == 1
	assert rec.last() == 'a|s|ev'
	assert h.fired == 1
	assert h.has_pending == false
}

fn test_debounce_last_call_wins_and_restarts_timer() {
	mut clock := &FakeClock{now: 1000}
	mut rec := &EvRecorder{}
	h := new_debounce_handler_with_clock(100, rec.on_event, MwClock(clock.millis))

	h.handle('a', 's', 'ev') or { panic(err) }
	clock.advance(30)
	h.handle('b', 's', 'ev') or { panic(err) }
	// clearTimeout + новый setTimeout: таймер считается от 'b'.
	assert h.last_call == 1030
	assert h.deferred == 2

	clock.advance(70) // 1100: от 'a' прошло 100, от 'b' — 70
	fired := h.poll(clock.now) or { panic(err) }
	assert fired == false
	assert rec.calls.len == 0

	clock.advance(30) // 1130
	fired2 := h.poll(clock.now) or { panic(err) }
	assert fired2 == true
	assert rec.calls.len == 1
	assert rec.last() == 'b|s|ev'
}

fn test_debounce_poll_without_pending_is_noop() {
	mut rec := &EvRecorder{}
	mut h := new_debounce_handler(100, rec.on_event)
	fired := h.poll(1_000_000) or { panic(err) }
	assert fired == false
	assert rec.calls.len == 0
}

fn test_debounce_flush_runs_pending_immediately() {
	mut clock := &FakeClock{now: 5000}
	mut rec := &EvRecorder{}
	h := new_debounce_handler_with_clock(1000, rec.on_event, MwClock(clock.millis))
	h.handle('now', 's', 'ev') or { panic(err) }

	fired := h.flush() or { panic(err) }
	assert fired == true
	assert rec.calls.len == 1
	assert rec.last() == 'now|s|ev'
	assert h.has_pending == false

	// Повторный flush ничего не делает.
	fired2 := h.flush() or { panic(err) }
	assert fired2 == false
	assert rec.calls.len == 1
}

fn test_debounce_cancel_discards_pending() {
	mut clock := &FakeClock{now: 1000}
	mut rec := &EvRecorder{}
	h := new_debounce_handler_with_clock(10, rec.on_event, MwClock(clock.millis))
	h.handle('a', 's', 'ev') or { panic(err) }

	h.cancel()
	assert h.has_pending == false

	clock.advance(1000)
	fired := h.poll(clock.now) or { panic(err) }
	assert fired == false
	assert rec.calls.len == 0
}

fn test_debounce_hook_zero_delay_passes_handler_through() {
	mut rec := &EvRecorder{}
	wrapped := debounce_local_event(rec.on_event, EventOptions{debounce: 0})
	wrapped('x', 's', 'ev') or { panic(err) }
	assert rec.calls.len == 1
	assert rec.last() == 'x|s|ev'
}

fn test_debounce_hook_wraps_when_delay_positive() {
	mut rec := &EvRecorder{}
	// Обёртка, полученная хуком, живёт своей жизнью (как замыкание в JS);
	// проверяем сам факт оборачивания: вызов не доходит до `next` сразу.
	wrapped := debounce_local_event(rec.on_event, EventOptions{debounce: 50})
	wrapped('x', 's', 'ev') or { panic(err) }
	assert rec.calls.len == 0
}

fn test_debounce_middleware_hooks() {
	mw := debounce_middleware()
	assert mw.name == 'Debounce'
	assert mw.is_empty() == false
	assert mw.local_event != none
	assert mw.hook_names() == ['local_event']
	assert mw.local_action == none
}

fn test_debounce_middleware_wrap_event() {
	mw := debounce_middleware()
	hook := mw.local_event or { panic('no local_event hook') }
	mut rec := &EvRecorder{}

	// debounce = 0 → исходный обработчик без обёртки.
	plain := hook.wrap_event(rec.on_event, EventOptions{debounce: 0})
	plain('p', 's', 'ev') or { panic(err) }
	assert rec.calls.len == 1

	// debounce > 0 → обёртка, вызов откладывается.
	deferred := hook.wrap_event(rec.on_event, EventOptions{debounce: 5})
	deferred('q', 's', 'ev') or { panic(err) }
	assert rec.calls.len == 1
}
