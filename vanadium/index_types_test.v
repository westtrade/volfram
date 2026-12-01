module vanadium

import time

// Тесты порта `types/extends.d.ts` из MoleculerJS v0.15.2.

fn test_promise_delay_sleeps() {
	start := time.now().unix_milli()
	promise_delay(20)
	elapsed := time.now().unix_milli() - start
	assert elapsed >= 15, 'promise_delay(20) проспал ${elapsed} мс'
}

fn test_promise_delay_zero_does_not_sleep() {
	start := time.now().unix_milli()
	promise_delay(0)
	promise_delay(-5)
	assert time.now().unix_milli() - start < 15
}

fn test_promise_timeout_not_expired() {
	started := time.now().unix_milli()
	ok := promise_timeout(started, 10_000, 'too slow') or {
		assert false, 'не должно истекать'
		return
	}
	assert ok
}

fn test_promise_timeout_expired() {
	started := time.now().unix_milli() - 500
	if _ := promise_timeout(started, 10, 'Request timed out') {
		assert false, 'должно вернуть ошибку'
	} else {
		caught := err
		assert caught is MoleculerError
		assert caught.msg().contains('Request timed out')
	}
}

fn test_promise_timeout_disabled() {
	started := time.now().unix_milli() - 10_000
	ok := promise_timeout(started, 0, 'x')!
	assert ok
}

fn test_map_series_order_and_values() {
	items := [Dyn(1), Dyn(2), Dyn(3)]!
	rec := &SeriesRecorder{}
	res := map_series(items, fn [rec] (item Dyn, idx int) !AnyValue {
		rec.note(idx)
		return any_value(Dyn(as_int(item) * 10))
	})!
	assert res.len == 3
	assert as_int(res[0]) == 10
	assert as_int(res[1]) == 20
	assert as_int(res[2]) == 30
	assert rec.indices == [0, 1, 2]!
}

fn test_map_series_stops_on_error() {
	items := [Dyn('a'), Dyn('bad'), Dyn('c')]!
	rec := &SeriesRecorder{}
	res := map_series(items, fn [rec] (item Dyn, idx int) !AnyValue {
		s := as_string(item)
		rec.note_text(s)
		if s == 'bad' {
			return moleculer_server_error('boom', 500, 'SERVER_ERROR', map[string]Dyn{})
		}
		return any_value(Dyn(s.to_upper()))
	}) or {
		caught := err
		assert caught.msg().contains('boom')
		// третий элемент не должен обрабатываться
		assert rec.texts == ['a', 'bad']!
		return
	}
	assert false, 'ожидалась ошибка, получено ${res.len} элементов'
}

// SeriesRecorder — запоминает порядок вызовов: замыкание не может мутировать
// захваченный срез (`[mut arr]` в V 0.5.2 мутации теряет), а heap-структура,
// захваченная по значению, — может.
struct SeriesRecorder {
mut:
	indices []int
	texts   []string
}

fn (mut r SeriesRecorder) note(idx int) {
	r.indices << idx
}

fn (mut r SeriesRecorder) note_text(s string) {
	r.texts << s
}

fn test_map_series_empty() {
	items := []Dyn{}
	res := map_series(items, fn (item Dyn, idx int) !AnyValue {
		return any_value(item)
	})!
	assert res.len == 0
}

fn test_map_series_values() {
	mut items := []string{cap: 3}
	items << 'a'
	items << 'b'
	items << 'c'
	res := map_series_values(items, fn (item string, idx int) !string {
		return '${idx}:${item}'
	})!
	assert res.len == 3
	assert res[0] == '0:a'
	assert res[1] == '1:b'
	assert res[2] == '2:c'
}

fn test_promise_method_passthrough() {
	f := promise_method(fn (args []Dyn) !Dyn {
		return Dyn(as_int(args[0]) + as_int(args[1]))
	})
	mut args := []Dyn{cap: 2}
	args << Dyn(2)
	args << Dyn(3)
	res := f(args)!
	assert as_int(res) == 5
}

fn test_promise_ctx_holds_context() {
	mut p := PromiseCtx{}
	assert as_string(p.ctx) == ''
	p.ctx = Dyn('ctx-1')
	assert as_string(p.ctx) == 'ctx-1'
}
