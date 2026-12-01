module vanadium

// Тесты поведения `RateLimiter` (порт `src/tracing/rate-limiter.js`).
// Время подменяется через `FakeClock`, поэтому тесты детерминированы и не спят.

@[heap]
struct FakeClock {
mut:
	now i64
}

fn (mut c FakeClock) advance(ms i64) {
	c.now += ms
}

fn (c &FakeClock) millis() i64 {
	return c.now
}

fn test_rate_limiter_defaults() {
	rl := default_rate_limiter()
	assert rl.opts.traces_per_second == 1.0
	assert rl.balance == 0.0
	// JS: maxBalance = tracesPerSecond < 1 ? 1 : tracesPerSecond
	assert rl.max_balance == 1.0
}

fn test_rate_limiter_max_balance_below_one() {
	rl := new_rate_limiter(RateLimiterOptions{ traces_per_second: 0.5 })
	assert rl.max_balance == 1.0
}

fn test_rate_limiter_max_balance_above_one() {
	rl := new_rate_limiter(RateLimiterOptions{ traces_per_second: 10.0 })
	assert rl.max_balance == 10.0
}

fn test_rate_limiter_first_check_without_elapsed_time_is_denied() {
	mut clock := &FakeClock{ now: 1_000 }
	mut rl := new_rate_limiter(RateLimiterOptions{ traces_per_second: 2.0 })
	rl.last_time = clock.now
	rl.clock = RateLimiterClock(clock.millis)

	// Прошло 0 мс → баланс 0 → токенов нет.
	assert rl.allow() == false
	assert rl.balance == 0.0
}

fn test_rate_limiter_accumulates_and_spends() {
	mut clock := &FakeClock{ now: 1_000 }
	mut rl := new_rate_limiter(RateLimiterOptions{ traces_per_second: 2.0 })
	rl.last_time = clock.now
	rl.clock = RateLimiterClock(clock.millis)

	// 500 мс при 2 трейсах/с → ровно 1 токен.
	clock.advance(500)
	assert rl.allow() == true
	assert rl.balance == 0.0

	// Сразу второй вызов — токенов нет.
	assert rl.allow() == false
}

fn test_rate_limiter_balance_is_capped() {
	mut clock := &FakeClock{ now: 0 }
	mut rl := new_rate_limiter(RateLimiterOptions{ traces_per_second: 2.0 })
	rl.last_time = 0
	rl.clock = RateLimiterClock(clock.millis)

	// 10 секунд простоя: без потолка было бы 20 токенов, потолок — 2.
	clock.advance(10_000)
	assert rl.inc() == 2.0
	assert rl.allow() == true
	assert rl.allow() == true
	assert rl.allow() == false
}

fn test_rate_limiter_cost_greater_than_balance() {
	mut clock := &FakeClock{ now: 0 }
	mut rl := new_rate_limiter(RateLimiterOptions{ traces_per_second: 2.0 })
	rl.last_time = 0
	rl.clock = RateLimiterClock(clock.millis)

	clock.advance(10_000) // потолок 2 токена
	// cost = 3 больше потолка → не проходит никогда, баланс не списывается.
	assert rl.check(3.0) == false
	assert rl.balance == 2.0
}

fn test_rate_limiter_zero_rate_never_allows() {
	mut clock := &FakeClock{ now: 0 }
	mut rl := new_rate_limiter(RateLimiterOptions{ traces_per_second: 0.0 })
	rl.last_time = 0
	rl.clock = RateLimiterClock(clock.millis)

	clock.advance(60_000)
	assert rl.allow() == false
	assert rl.balance == 0.0
}

fn test_rate_limiter_reset() {
	mut clock := &FakeClock{ now: 0 }
	mut rl := new_rate_limiter(RateLimiterOptions{ traces_per_second: 2.0 })
	rl.last_time = 0
	rl.clock = RateLimiterClock(clock.millis)

	clock.advance(10_000)
	assert rl.inc() == 2.0
	rl.reset()
	assert rl.balance == 0.0
	assert rl.last_time == 10_000
	// После reset баланс снова копится с момента сброса.
	clock.advance(500)
	assert rl.allow() == true
}
