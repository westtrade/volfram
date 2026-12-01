module vanadium

import math

// Тесты `vanadium/metrics_rates.v` (порт src/metrics/rates.js).

fn test_metric_rates_initial_state() {
	r := new_metric_rates('moleculer.request.total', map[string]Dyn{'action': Dyn('find')}, 1.0, none)
	assert r.metric_name == 'moleculer.request.total'
	assert r.rate == 0.0
	assert r.value == 0.0
	assert !r.has_value
	assert r.min == 1.0
	assert r.last_value == 0.0
	assert r.labels['action'] or { Dyn('') } == Dyn('find')
}

fn test_metric_rates_one_minute_rate_and_smoothing() {
	mut r := new_metric_rates('m', map[string]Dyn{}, 1.0, none)
	t0 := r.last_tick_time

	// 10 событий за 1 секунду => oneMinRate = 600, rate = 0 + 600*0.5 = 300
	r.update(10.0)
	r.tick_at(t0 + 1000)
	assert r.rate == 300.0

	// ещё 10 за следующую секунду => oneMinRate = 600, rate = 300 + 300*0.5 = 450
	r.update(20.0)
	r.tick_at(t0 + 2000)
	assert r.rate == 450.0

	// без изменений => oneMinRate = 0, rate = 450 * 0.5 = 225
	r.tick_at(t0 + 3000)
	assert r.rate == 225.0
}

fn test_metric_rates_snapshot() {
	mut r := new_metric_rates('m', map[string]Dyn{'node': Dyn('n1')}, 5.0, none)
	t0 := r.last_tick_time
	r.update(7.0)
	r.tick_at(t0 + 5000)

	s := r.snapshot()
	assert s.value == 7.0
	assert s.min == 5.0
	assert s.has_value
	assert s.rate == r.rate
	// oneMinRate = 7/5*60 = 84; сглаживание фиксированное: rate = 84*0.5 = 42
	assert s.rate == 42.0
}

fn test_metric_rates_get_alpha() {
	assert math.abs(get_alpha(1.0) - (1.0 - math.exp(-5.0 / 60.0))) < 1e-12
	assert math.abs(get_alpha(5.0) - (1.0 - math.exp(-5.0 / 60.0 / 5.0))) < 1e-12
	assert math.abs(get_alpha(60.0) - (1.0 - math.exp(-5.0 / 3600.0))) < 1e-12
}

fn test_metric_rates_rounding_to_zero() {
	mut r := new_metric_rates('m', map[string]Dyn{}, 1.0, none)
	t0 := r.last_tick_time
	// Очень маленькая скорость (< 0.05) округляется до нуля.
	r.update(0.000001)
	r.tick_at(t0 + 60000)
	assert r.rate == 0.0
}

fn test_metric_rates_reset() {
	mut r := new_metric_rates('m', map[string]Dyn{}, 1.0, none)
	t0 := r.last_tick_time
	r.update(42.0)
	r.tick_at(t0 + 1000)
	assert r.rate > 0.0

	r.reset()
	assert r.rate == 0.0
	assert r.value == 0.0
	assert !r.has_value
	assert r.last_value == 0.0
}

fn test_metric_rates_notify_on_change() {
	ch := chan f64{cap: 10}
	mut r := new_metric_rates('m', map[string]Dyn{}, 1.0, MetricRateNotifyFn(fn [ch] (value f64, labels map[string]Dyn, timestamp i64) {
		ch <- value
	}))
	t0 := r.last_tick_time
	r.update(10.0)
	r.tick_at(t0 + 1000)

	// JS передаёт в changed() значение метрики (item.value), а не rate.
	got := <-ch
	assert got == 10.0
}

fn test_metric_rates_no_notify_when_unchanged() {
	ch := chan f64{cap: 10}
	mut r := new_metric_rates('m', map[string]Dyn{}, 1.0, MetricRateNotifyFn(fn [ch] (value f64, labels map[string]Dyn, timestamp i64) {
		ch <- value
	}))
	t0 := r.last_tick_time
	// Нет изменений и rate уже 0 => |0-0| <= 0.01 => уведомления нет.
	r.tick_at(t0 + 1000)
	select {
		_ := <-ch {
			assert false, 'notify не должен вызываться без изменения rate'
		}
		else {}
	}
}
