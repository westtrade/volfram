module vanadium

// Тесты поведения `middlewares_throttle.v` (порт `src/middlewares/throttle.js`).
//
// JS-логика: при `event.throttle > 0` вызов выполняется, только если с
// прошлого ВЫПОЛНЕННОГО вызова прошло не меньше `event.throttle` мс; иначе
// обработчик не вызывается, а обёртка сразу возвращает `Promise.resolve()`.
// Время подаётся подменяемыми часами, поэтому проверки детерминированы.

// ---- запись вызовов обработчика ----

@[heap]
struct ThrRecorder {
mut:
	calls []string
}

fn (mut r ThrRecorder) on_event(payload Dyn, sender string, event_name string) ! {
	r.calls << '${payload as string}|${sender}|${event_name}'
}

fn (mut r ThrRecorder) last() string {
	if r.calls.len == 0 {
		return ''
	}
	return r.calls[r.calls.len - 1]
}

// ---- подменяемые часы ----

@[heap]
struct ThrClock {
mut:
	now i64
}

fn (c &ThrClock) millis() i64 {
	return c.now
}

fn (mut c ThrClock) advance(ms i64) {
	c.now += ms
}

fn test_throttle_zero_interval_calls_immediately() {
	mut rec := &ThrRecorder{}
	h := new_throttle_handler(0, rec.on_event)
	h.handle('a', 'sender', 'ev') or { panic(err) }
	h.handle('b', 'sender', 'ev') or { panic(err) }

	// interval <= 0 — обёртки нет, как `return handler` в JS.
	assert rec.calls.len == 2
	assert rec.last() == 'b|sender|ev'
	assert h.invoked == 0
	assert h.skipped == 0
}

fn test_throttle_first_call_passes() {
	mut clock := &ThrClock{
		now: 1000
	}
	mut rec := &ThrRecorder{}
	h := new_throttle_handler_with_clock(100, rec.on_event, MwClock(clock.millis))

	h.handle('a', 's', 'ev') or { panic(err) }

	assert rec.calls.len == 1
	assert rec.last() == 'a|s|ev'
	assert h.invoked == 1
	assert h.skipped == 0
	assert h.last_invoke == 1000
}

fn test_throttle_within_interval_is_skipped() {
	mut clock := &ThrClock{
		now: 1000
	}
	mut rec := &ThrRecorder{}
	h := new_throttle_handler_with_clock(100, rec.on_event, MwClock(clock.millis))

	h.handle('a', 's', 'ev') or { panic(err) }
	clock.advance(50)
	h.handle('b', 's', 'ev') or { panic(err) }

	// 50 < 100 — вызов отброшен, payload 'b' не доставлен.
	assert rec.calls.len == 1
	assert rec.last() == 'a|s|ev'
	assert h.invoked == 1
	assert h.skipped == 1
	assert h.last_invoke == 1000
}

fn test_throttle_exactly_at_interval_passes() {
	mut clock := &ThrClock{
		now: 1000
	}
	mut rec := &ThrRecorder{}
	h := new_throttle_handler_with_clock(100, rec.on_event, MwClock(clock.millis))

	h.handle('a', 's', 'ev') or { panic(err) }
	clock.advance(100)
	h.handle('b', 's', 'ev') or { panic(err) }

	// JS: `now - lastInvoke < throttle` → 100 < 100 ложно, значит вызов проходит.
	assert rec.calls.len == 2
	assert rec.last() == 'b|s|ev'
	assert h.invoked == 2
	assert h.skipped == 0
	assert h.last_invoke == 1100
}

fn test_throttle_skipped_call_does_not_move_window() {
	mut clock := &ThrClock{
		now: 1000
	}
	mut rec := &ThrRecorder{}
	h := new_throttle_handler_with_clock(100, rec.on_event, MwClock(clock.millis))

	h.handle('a', 's', 'ev') or { panic(err) }
	clock.advance(90)
	h.handle('skip', 's', 'ev') or { panic(err) } // отброшен
	clock.advance(20) // 1110, от 'a' прошло 110
	h.handle('c', 's', 'ev') or { panic(err) }

	assert rec.calls.len == 2
	assert rec.last() == 'c|s|ev'
	assert h.invoked == 2
	assert h.skipped == 1
}

fn test_throttle_hook_zero_interval_passes_through() {
	mut rec := &ThrRecorder{}
	wrapped := throttle_local_event(rec.on_event, EventOptions{
		throttle: 0
	})
	wrapped('x', 's', 'ev') or { panic(err) }
	wrapped('y', 's', 'ev') or { panic(err) }
	assert rec.calls.len == 2
}

fn test_throttle_hook_wraps_when_interval_positive() {
	mut rec := &ThrRecorder{}
	wrapped := throttle_local_event(rec.on_event, EventOptions{
		throttle: 10_000
	})
	wrapped('x', 's', 'ev') or { panic(err) }
	wrapped('y', 's', 'ev') or { panic(err) }

	// Первый вызов проходит, второй — нет: интервал 10 с.
	assert rec.calls.len == 1
	assert rec.last() == 'x|s|ev'
}

fn test_throttle_middleware_hooks() {
	mw := throttle_middleware()
	assert mw.name == 'Throttle'
	assert mw.is_empty() == false
	assert mw.local_event != none
	assert mw.hook_names() == ['local_event']
	assert mw.local_action == none
}

fn test_throttle_middleware_wrap_event() {
	mw := throttle_middleware()
	hook := mw.local_event or { panic('no local_event hook') }
	mut rec := &ThrRecorder{}

	// throttle = 0 → исходный обработчик без обёртки.
	plain := hook.wrap_event(rec.on_event, EventOptions{
		throttle: 0
	})
	plain('p', 's', 'ev') or { panic(err) }
	assert rec.calls.len == 1

	// throttle > 0 → обёртка: второй вызов подряд отбрасывается.
	throttled := hook.wrap_event(rec.on_event, EventOptions{
		throttle: 10_000
	})
	throttled('q', 's', 'ev') or { panic(err) }
	throttled('r', 's', 'ev') or { panic(err) }
	assert rec.calls.len == 2
	assert rec.last() == 'q|s|ev'
}
