module vanadium

// Порт `src/cpu-usage.js` из MoleculerJS.
//
// Оригинал трижды снимает `os.cpus().map(cpu => cpu.times)` с паузами
// `sampleTime`, затем считает загрузку каждого ядра как среднее двух
// последовательных измерений:
//
//   usage = 1 - (idle2 - idle1) / (total2 - total1)
//   total = idle + user + nice + sys + irq
//
// В V нет `os.cpus()`, поэтому времена читаются из `/proc/stat` (Linux).
// Взяты ровно те же поля, что у Node.js: user, nice, system, idle, irq;
// iowait/softirq/steal игнорируются — иначе числа не совпали бы с оригиналом.
//
// TODO(port): на не-Linux системах `/proc/stat` отсутствует — `read_cpu_times`
// возвращает ошибку. Аналог os.cpus() для macOS/Windows не перенесён.

import os
import time

// CpuTimes — времена одного ядра (аналог `cpu.times` из Node.js).
pub struct CpuTimes {
pub mut:
	user int
	nice int
	sys  int
	idle int
	irq  int
}

// CpuUsage — результат измерения: средняя загрузка и загрузка по ядрам, %.
pub struct CpuUsage {
pub mut:
	avg    f64
	usages []f64
}

// total — суммарное время ядра ровно по тем полям, что складывает Node.js.
fn (t CpuTimes) total() int {
	return t.idle + t.user + t.nice + t.sys + t.irq
}

// parse_proc_stat — разбирает содержимое `/proc/stat` в времена по ядрам.
// Строка `cpu` (агрегат) пропускается: в `os.cpus()` её нет.
pub fn parse_proc_stat(content string) []CpuTimes {
	mut out := []CpuTimes{}
	for line in content.split_into_lines() {
		if !line.starts_with('cpu') {
			continue
		}
		parts := line.fields()
		// cpuN user nice system idle iowait irq ...
		if parts.len < 7 || parts[0] == 'cpu' {
			continue
		}
		out << CpuTimes{
			user: parts[1].int()
			nice: parts[2].int()
			sys:  parts[3].int()
			idle: parts[4].int()
			irq:  parts[6].int()
		}
	}
	return out
}

// read_cpu_times — снимок времён всех ядер (аналог `os.cpus().map(c => c.times)`).
pub fn read_cpu_times() ![]CpuTimes {
	if !os.exists('/proc/stat') {
		return IError(moleculer_error('CPU usage is not available: /proc/stat not found', 500,
			'CPU_USAGE_UNAVAILABLE', map[string]Dyn{}))
	}
	content := os.read_file('/proc/stat')!
	return parse_proc_stat(content)
}

// cpu_usage_from_samples — чистая часть оригинала: загрузка по трём снимкам.
// Возвращает проценты по каждому ядру.
pub fn cpu_usage_from_samples(first []CpuTimes, second []CpuTimes, third []CpuTimes) []f64 {
	// В JS цикл идёт по first.length и падает, если длины разошлись; здесь
	// берём минимум — устойчивее и не меняет результат при равных длинах.
	n := if first.len < second.len {
		if first.len < third.len { first.len } else { third.len }
	} else if second.len < third.len {
		second.len
	} else {
		third.len
	}

	mut usages := []f64{cap: n}
	for i in 0 .. n {
		first_idle := first[i].idle
		first_total := first[i].total()
		second_idle := second[i].idle
		second_total := second[i].total()
		third_idle := third[i].idle
		third_total := third[i].total()

		first_usage := usage_between(first_idle, first_total, second_idle, second_total)
		second_usage := usage_between(second_idle, second_total, third_idle, third_total)
		per_usage := ((first_usage + second_usage) / 2) * 100
		usages << per_usage
	}
	return usages
}

// usage_between — 1 - Δidle/Δtotal. В JS при нулевой дельте получился бы NaN;
// здесь возвращается 0, чтобы метрика оставалась числом.
fn usage_between(idle1 int, total1 int, idle2 int, total2 int) f64 {
	dtotal := total2 - total1
	if dtotal <= 0 {
		return 0
	}
	return 1.0 - f64(idle2 - idle1) / f64(dtotal)
}

// get_cpu_usage — измерить загрузку CPU: два интервала по `sample_time`.
// В JS `sampleTime` по умолчанию 100 мс — см. `get_cpu_usage_default`.
pub fn get_cpu_usage(sample_time time.Duration) !CpuUsage {
	first := read_cpu_times()!
	time.sleep(sample_time)
	second := read_cpu_times()!
	time.sleep(sample_time)
	third := read_cpu_times()!

	usages := cpu_usage_from_samples(first, second, third)
	if usages.len == 0 {
		return IError(moleculer_error('CPU usage cannot be measured: no CPU found', 500,
			'CPU_USAGE_UNAVAILABLE', map[string]Dyn{}))
	}

	mut sum := 0.0
	for u in usages {
		sum += u
	}
	return CpuUsage{
		avg:    sum / usages.len
		usages: usages
	}
}

// get_cpu_usage_default — оригинальный вызов по умолчанию: sampleTime = 100 мс.
// (В V 0.5.2 нет значений параметров по умолчанию.)
pub fn get_cpu_usage_default() !CpuUsage {
	return get_cpu_usage(100 * time.millisecond)
}
