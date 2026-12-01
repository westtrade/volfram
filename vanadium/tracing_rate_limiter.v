module vanadium

// Порт `src/tracing/rate-limiter.js` (56 строк).
//
// Оригинал — token bucket из jaeger-client-node: на каждом `check()` копилка
// `balance` пополняется пропорционально времени, прошедшему с прошлого вызова
// (`elapsed * tracesPerSecond`), но не выше `maxBalance`. Если накопленного
// хватает на `cost` — списываем и пропускаем трейс, иначе — нет.
//
// Отличия от JS:
//   - `opts.tracesPerSecond` → `RateLimiterOptions.traces_per_second`;
//   - `Date.now()` → `time.now().unix_milli()`; для тестов время можно
//     подменить через поле `clock` (в JS для этого приходится мокать Date);
//   - у `check` в JS аргумент по умолчанию (`cost = 1`), в V аргументов по
//     умолчанию нет → `allow()` — это `check(1)` из оригинала;
//   - `inc()` и `reset()` — расширение порта (взяты из jaeger-реализации):
//     `inc()` вынесен из `check()`, чтобы копилку можно было пополнять отдельно.

import time

// RateLimiterClock — источник «текущего времени» в миллисекундах.
// По умолчанию `time.now().unix_milli()`; в тестах подменяется вручную.
pub type RateLimiterClock = fn () i64

// RateLimiterOptions — опции лимитера (JS: `RateLimiterOptions`).
pub struct RateLimiterOptions {
pub mut:
	traces_per_second f64 = 1.0
}

// RateLimiter — token bucket для сэмплирования трейсов.
pub struct RateLimiter {
pub mut:
	opts        RateLimiterOptions
	last_time   i64 // мс, момент последнего пополнения (JS: lastTime)
	balance     f64 // текущий запас токенов
	max_balance f64 // потолок запаса (JS: maxBalance)
	// clock — необязательная подмена часов (расширение порта, нужно тестам).
	clock ?RateLimiterClock
}

// new_rate_limiter — конструктор. Аналог `new RateLimiter(opts)`.
// `maxBalance` в оригинале: `tracesPerSecond < 1 ? 1 : tracesPerSecond`.
pub fn new_rate_limiter(opts RateLimiterOptions) RateLimiter {
	tps := opts.traces_per_second
	return RateLimiter{
		opts:        opts
		last_time:   time.now().unix_milli()
		balance:     0.0
		max_balance: if tps < 1.0 { 1.0 } else { tps }
	}
}

// default_rate_limiter — `new RateLimiter()` с опциями по умолчанию (1 трейс/с).
pub fn default_rate_limiter() RateLimiter {
	return new_rate_limiter(RateLimiterOptions{})
}

// now_ms — текущее время: подменённые часы либо системные.
fn (r &RateLimiter) now_ms() i64 {
	if c := r.clock {
		return c()
	}
	return time.now().unix_milli()
}

// inc — пополнить копилку по прошедшему времени и вернуть новый баланс.
// Расширение порта: в JS этот код живёт внутри `check`.
pub fn (mut r RateLimiter) inc() f64 {
	now := r.now_ms()
	elapsed_time := f64(now-r.last_time) / 1000.0
	r.last_time = now

	r.balance += elapsed_time * r.opts.traces_per_second
	if r.balance > r.max_balance {
		r.balance = r.max_balance
	}
	return r.balance
}

// check — списать `cost` токенов, если их хватает.
// JS: `check(cost = 1)`, поэтому `allow()` ниже — это вызов по умолчанию.
pub fn (mut r RateLimiter) check(cost f64) bool {
	r.inc()

	if r.balance >= cost {
		r.balance -= cost
		return true
	}

	return false
}

// allow — `check()` с cost = 1 (аргумент по умолчанию из JS).
pub fn (mut r RateLimiter) allow() bool {
	return r.check(1.0)
}

// reset — обнулить копилку и запомнить текущий момент (расширение порта).
pub fn (mut r RateLimiter) reset() {
	r.balance = 0.0
	r.last_time = r.now_ms()
}

// str — человекочитаемое состояние (для логов и тестов).
pub fn (r &RateLimiter) str() string {
	return 'RateLimiter<tps=${r.opts.traces_per_second}, balance=${r.balance}, max=${r.max_balance}>'
}
