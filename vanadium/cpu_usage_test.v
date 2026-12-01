module vanadium

// Тесты порта `src/cpu-usage.js`: разбор /proc/stat, точная арифметика
// загрузки по трём снимкам и реальное измерение.

import time
import math

const proc_stat_fixture = 'cpu  100 0 100 800 0 0 0 0 0 0
cpu0 50 0 50 400 0 0 0 0 0 0
cpu1 60 10 30 300 5 4 0 0 0 0
intr 12345
ctxt 67890
'

fn test_parse_proc_stat_skips_aggregate_line() {
	cpus := parse_proc_stat(proc_stat_fixture)
	assert cpus.len == 2
	assert cpus[0].user == 50
	assert cpus[0].nice == 0
	assert cpus[0].sys == 50
	assert cpus[0].idle == 400
	assert cpus[0].irq == 0

	// iowait (5) и softirq (0) игнорируются, как в Node.js: irq — это 6-е поле.
	assert cpus[1].user == 60
	assert cpus[1].nice == 10
	assert cpus[1].sys == 30
	assert cpus[1].idle == 300
	assert cpus[1].irq == 4
	assert cpus[1].total() == 60 + 10 + 30 + 300 + 4
}

fn test_parse_proc_stat_empty_and_garbage() {
	assert parse_proc_stat('').len == 0
	assert parse_proc_stat('intr 1\nctxt 2\n').len == 0
	// Строка cpu без полей времени отбрасывается, а не падает.
	assert parse_proc_stat('cpu\ncpu0 1 2 3\n').len == 0
}

fn test_cpu_usage_from_samples_exact() {
	// Δidle = 100, Δtotal = 200 → 50 % на каждом из двух интервалов.
	first := [CpuTimes{
		user: 100
		idle: 900
	}]
	second := [CpuTimes{
		user: 200
		idle: 1000
	}]
	third := [CpuTimes{
		user: 300
		idle: 1100
	}]

	usages := cpu_usage_from_samples(first, second, third)
	assert usages.len == 1
	assert usages[0] == 50.0
}

fn test_cpu_usage_from_samples_idle_cpu() {
	// Ядро не работало: idle растёт ровно на столько же, на сколько total.
	first := [CpuTimes{
		user: 10
		idle: 100
	}]
	second := [CpuTimes{
		user: 10
		idle: 200
	}]
	third := [CpuTimes{
		user: 10
		idle: 300
	}]
	usages := cpu_usage_from_samples(first, second, third)
	assert usages[0] == 0.0
}

fn test_cpu_usage_from_samples_full_load() {
	// idle не растёт, а total растёт → 100 %.
	first := [CpuTimes{
		user: 100
		idle: 100
	}]
	second := [CpuTimes{
		user: 200
		idle: 100
	}]
	third := [CpuTimes{
		user: 300
		idle: 100
	}]
	usages := cpu_usage_from_samples(first, second, third)
	assert usages[0] == 100.0
}

fn test_cpu_usage_from_samples_zero_delta_is_zero_not_nan() {
	sample := [CpuTimes{
		user: 1
		idle: 1
	}]
	usages := cpu_usage_from_samples(sample, sample, sample)
	assert usages.len == 1
	assert usages[0] == 0.0
	assert !math.is_nan(usages[0])
}

fn test_cpu_usage_from_samples_uses_shortest_list() {
	first := [CpuTimes{
		user: 1
		idle: 1
	}, CpuTimes{
		user: 2
		idle: 2
	}]
	second := [CpuTimes{
		user: 2
		idle: 2
	}]
	third := [CpuTimes{
		user: 3
		idle: 3
	}]
	assert cpu_usage_from_samples(first, second, third).len == 1
}

fn test_read_cpu_times_returns_cores() {
	cpus := read_cpu_times() or {
		assert false, 'read_cpu_times упал: ${err}'
		return
	}
	assert cpus.len > 0
	// /proc/stat в Linux отдаёт по строке на ядро; idle обычно уже не нулевой.
	mut has_idle := false
	for c in cpus {
		if c.idle > 0 {
			has_idle = true
		}
	}
	assert has_idle
}

fn test_get_cpu_usage_real_measurement() {
	usage := get_cpu_usage(10 * time.millisecond) or {
		assert false, 'get_cpu_usage упал: ${err}'
		return
	}
	cores := read_cpu_times() or {
		assert false, 'read_cpu_times упал: ${err}'
		return
	}
	assert usage.usages.len == cores.len
	assert usage.usages.len > 0

	mut sum := 0.0
	for u in usage.usages {
		assert !math.is_nan(u)
		// Значения — проценты; допускаем небольшой выход за [0,100]
		// из-за неатомарности чтения /proc/stat.
		assert u >= -1.0 && u <= 101.0
		sum += u
	}
	expected_avg := sum / usage.usages.len
	assert math.abs(usage.avg - expected_avg) < 1e-9
}
