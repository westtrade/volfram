module vanadium

// Тесты `vanadium/metrics_commons.v` (порт src/metrics/commons.js).
//
// Реестр метрик ещё не портирован, поэтому здесь он заменён мок-реализацией
// `MetricRegistryAPI`: она запоминает опции регистрации и последние значения,
// а handle-ы указывают на настоящие `MetricGauge`/`MetricInfo`, так что
// `set_any` пишет в ту же метрику, что лежит в реестре.
//
// Проверяется: состав и контракт стандартных метрик (имя, тип, метки, unit,
// описание), стартовые значения process.*, заполнение значений из `/proc`
// (`update_common_metrics`), формат datetime-метрик и чистые парсеры.

import os
import time

// MockMetricHandle — handle, который пишет в конкретную метрику.
struct MockMetricHandle {
mut:
	gauge    &MetricGauge = unsafe { nil }
	info     &MetricInfo  = unsafe { nil }
	is_gauge bool
	is_info  bool
}

fn (mut h MockMetricHandle) set_any(value Dyn, labels map[string]Dyn, timestamp i64) {
	if h.is_gauge {
		h.gauge.set_any(value, labels, timestamp)
	} else if h.is_info {
		h.info.set_any(value, labels, timestamp)
	}
}

// MockRegistry — минимальный `MetricRegistryAPI` для тестов commons.
struct MockRegistry {
mut:
	registered []MetricBaseOptions
	gauges     map[string]&MetricGauge
	infos      map[string]&MetricInfo
	values     map[string]Dyn
	set_count  int
}

fn new_mock_registry() MockRegistry {
	return MockRegistry{
		registered: []MetricBaseOptions{}
		gauges:     map[string]&MetricGauge{}
		infos:      map[string]&MetricInfo{}
		values:     map[string]Dyn{}
	}
}

fn (mut r MockRegistry) register_gauge(opts MetricBaseOptions) !MetricHandle {
	mut g := new_metric_gauge(MetricGaugeOptions{
		MetricBaseOptions: opts
	})
	r.gauges[opts.name] = &g
	r.registered << opts
	return MetricHandle(MockMetricHandle{
		gauge:    &g
		is_gauge: true
	})
}

fn (mut r MockRegistry) register_info(opts MetricBaseOptions) !MetricHandle {
	mut i := new_metric_info(opts)
	r.infos[opts.name] = &i
	r.registered << opts
	return MetricHandle(MockMetricHandle{
		info:    &i
		is_info: true
	})
}

fn (mut r MockRegistry) register_counter(opts MetricBaseOptions) !MetricHandle {
	return error('counter is not used by commons')
}

fn (mut r MockRegistry) register_histogram(opts MetricBaseOptions) !MetricHandle {
	return error('histogram is not used by commons')
}

fn (mut r MockRegistry) set(name string, value Dyn, labels map[string]Dyn, timestamp i64) ! {
	r.values[name] = value
	r.set_count++
	// Как настоящий реестр: значение попадает в саму метрику.
	if mut g := r.gauges[name] {
		g.set_any(value, labels, timestamp)
	} else if mut i := r.infos[name] {
		i.set_any(value, labels, timestamp)
	}
}

// mock_find — опции зарегистрированной метрики по имени.
fn mock_find(r &MockRegistry, name string) ?MetricBaseOptions {
	for opts in r.registered {
		if opts.name == name {
			return opts
		}
	}
	return none
}

// mock_count_type — сколько метрик данного типа зарегистрировано.
fn mock_count_type(r &MockRegistry, typ string) int {
	mut count := 0
	for opts in r.registered {
		if opts.typ == typ {
			count++
		}
	}
	return count
}

fn test_register_common_metrics_count_and_types() {
	mut reg := new_mock_registry()
	register_common_metrics(mut reg) or { panic(err) }

	// 35 gauge + 18 info — полный набор из commons.js.
	assert reg.registered.len == 53
	assert mock_count_type(&reg, metric_type_gauge) == 35
	assert mock_count_type(&reg, metric_type_info) == 18
	assert mock_count_type(&reg, metric_type_counter) == 0
	assert mock_count_type(&reg, metric_type_histogram) == 0
}

fn test_register_common_metrics_contract() {
	mut reg := new_mock_registry()
	register_common_metrics(mut reg) or { panic(err) }

	// process.arguments — info с меткой index.
	args := mock_find(&reg, process_arguments) or { panic('process.arguments must be registered') }
	assert args.typ == metric_type_info
	assert args.label_names == ['index']
	assert args.description == 'Process arguments'

	// process.pid/ppid — info без меток.
	pid := mock_find(&reg, process_pid) or { panic('process.pid must be registered') }
	assert pid.typ == metric_type_info
	assert pid.label_names.len == 0
	assert pid.description == 'Process PID'
	assert (mock_find(&reg, process_ppid) or { panic('ppid') }).description == 'Process parent PID'

	// process.memory.rss — gauge в байтах.
	rss := mock_find(&reg, process_memory_rss) or { panic('rss') }
	assert rss.typ == metric_type_gauge
	assert rss.unit == unit_byte
	assert rss.description == 'Process RSS size'

	// heap space — gauge с меткой space.
	space := mock_find(&reg, process_memory_heap_space_size_used) or { panic('heap space') }
	assert space.label_names == ['space']
	assert space.unit == unit_byte

	// zap garbage — без unit.
	zap := mock_find(&reg, process_memory_heap_stat_zap_garbage) or { panic('zap') }
	assert zap.unit == ''

	// os.cpu.total — gauge с unit cpu.
	cpu_total := mock_find(&reg, os_cpu_total) or { panic('cpu total') }
	assert cpu_total.typ == metric_type_gauge
	assert cpu_total.unit == unit_cpu
	assert cpu_total.description == 'Number of CPUs'

	// os.cpu.info.speed — gauge с меткой index и unit GHz.
	speed := mock_find(&reg, os_cpu_info_speed) or { panic('cpu speed') }
	assert speed.label_names == ['index']
	assert speed.unit == unit_ghz

	// os.network.address — info с двумя метками.
	net := mock_find(&reg, os_network_address) or { panic('network') }
	assert net.typ == metric_type_info
	assert net.label_names == ['interface', 'family']

	// os.datetime.iso — info, unix/tz — gauge.
	assert (mock_find(&reg, os_datetime_iso) or { panic('iso') }).typ == metric_type_info
	assert (mock_find(&reg, os_datetime_unix) or { panic('unix') }).typ == metric_type_gauge
	assert (mock_find(&reg, os_datetime_tz_offset) or { panic('tz') }).typ == metric_type_gauge

	// process.uptime — gauge в секундах, active handles — в handle.
	assert (mock_find(&reg, process_uptime) or { panic('uptime') }).unit == unit_seconds
	assert (mock_find(&reg, process_internal_active_handles) or { panic('handles') }).unit == unit_handle
}

fn test_register_common_metrics_sets_process_values() {
	mut reg := new_mock_registry()
	register_common_metrics(mut reg) or { panic(err) }

	// process.pid/ppid пишутся сразу при регистрации.
	pid_gauge := reg.infos[process_pid] or { panic('pid info') }
	pid_value := pid_gauge.get(map[string]Dyn{}) or { panic('pid value') }
	assert as_int(pid_value.value) == os.getpid()

	ppid_gauge := reg.infos[process_ppid] or { panic('ppid info') }
	ppid_value := ppid_gauge.get(map[string]Dyn{}) or { panic('ppid value') }
	assert as_int(ppid_value.value) == os.getppid()

	// process.versions.node заполнен (в V — хеш компилятора).
	ver := reg.infos[process_versions_node] or { panic('versions') }
	ver_value := ver.get(map[string]Dyn{}) or { panic('versions value') }
	assert as_string(ver_value.value).len > 0

	// process.arguments: по элементу на аргумент, метка index.
	args := reg.infos[process_arguments] or { panic('arguments') }
	mut found := 0
	for idx in 0 .. os.args.len {
		if got := args.get(map[string]Dyn{'index': Dyn(idx)}) {
			assert as_string(got.value) == os.args[idx]
			found++
		}
	}
	assert found == os.args.len
}

fn test_update_common_metrics_process_values() {
	mut reg := new_mock_registry()
	register_common_metrics(mut reg) or { panic(err) }
	update_common_metrics_with(mut reg, 0) or { panic(err) }

	// RSS процесса и аптайм процесса прочитаны из /proc.
	assert as_int(reg.values[process_memory_rss] or { Dyn(0) }) > 0
	uptime := as_int(reg.values[process_uptime] or { Dyn(-1) })
	assert uptime >= 0
}

fn test_update_common_metrics_os_values() {
	mut reg := new_mock_registry()
	register_common_metrics(mut reg) or { panic(err) }
	update_common_metrics_with(mut reg, 0) or { panic(err) }

	total := as_int(reg.values[os_memory_total] or { Dyn(0) })
	free := as_int(reg.values[os_memory_free] or { Dyn(0) })
	used := as_int(reg.values[os_memory_used] or { Dyn(0) })
	assert total > 0
	assert free > 0
	// JS: used = totalmem - freemem.
	assert used == total - free
	assert as_int(reg.values[os_uptime] or { Dyn(0) }) > 0

	// uname-поля непустые.
	assert as_string(reg.values[os_type] or { Dyn('') }).len > 0
	assert as_string(reg.values[os_release] or { Dyn('') }).len > 0
	assert as_string(reg.values[os_arch] or { Dyn('') }).len > 0
	assert as_string(reg.values[os_platform] or { Dyn('') }).len > 0

	// load average: три значения, первое заполнено.
	if load1 := reg.values[os_cpu_load_1] {
		assert as_int(load1) >= 0
	} else {
		assert false, 'os.cpu.load.1 must be set on Linux'
	}
}

fn test_update_common_metrics_datetime_values() {
	mut reg := new_mock_registry()
	register_common_metrics(mut reg) or { panic(err) }
	update_common_metrics_with(mut reg, 0) or { panic(err) }

	unix := as_int(reg.values[os_datetime_unix] or { Dyn(0) })
	// 2023-01-01 в миллисекундах — нижняя граница разумности.
	assert unix > 1672531200000

	iso := as_string(reg.values[os_datetime_iso] or { Dyn('') })
	assert iso.len == 24
	assert iso.ends_with('Z')
	assert iso[4] == `-` && iso[10] == `T`

	utc := as_string(reg.values[os_datetime_utc] or { Dyn('') })
	assert utc.ends_with('GMT')
	assert utc.contains(',')

	offset := as_int(reg.values[os_datetime_tz_offset] or { Dyn(9999) })
	// Смещение зоны в минутах: не больше ±14 часов.
	assert offset >= -840 && offset <= 840
}

fn test_update_common_metrics_cpu_values() {
	mut reg := new_mock_registry()
	register_common_metrics(mut reg) or { panic(err) }
	update_common_metrics_with(mut reg, 0) or { panic(err) }

	total := as_int(reg.values[os_cpu_total] or { Dyn(0) })
	assert total >= 1
	// Суммарные времена CPU в миллисекундах (тики × 10 мс).
	assert as_int(reg.values[os_cpu_user] or { Dyn(0) }) > 0
	assert as_int(reg.values[os_cpu_system] or { Dyn(0) }) > 0

	// По-ядерные значения приходят с меткой index.
	cpu_user := reg.gauges[os_cpu_info_times_user] or { panic('cpu times user') }
	if first := cpu_user.get(map[string]Dyn{'index': Dyn(0)}) {
		assert first.value >= 0
	} else {
		assert false, 'per-cpu user time must exist'
	}
	model := reg.infos[os_cpu_info_model] or { panic('cpu model') }
	if first_model := model.get(map[string]Dyn{'index': Dyn(0)}) {
		assert as_string(first_model.value).len > 0
	} else {
		assert false, 'cpu model must exist'
	}
}

fn test_update_common_metrics_is_repeatable() {
	mut reg := new_mock_registry()
	register_common_metrics(mut reg) or { panic(err) }
	update_common_metrics_with(mut reg, 0) or { panic(err) }
	first_count := reg.set_count
	update_common_metrics_with(mut reg, 0) or { panic(err) }
	// Второй прогон пишет столько же значений и не падает.
	assert reg.set_count == first_count * 2
	assert as_int(reg.values[os_memory_total] or { Dyn(0) }) > 0
}

fn test_parse_meminfo() {
	// Значения в kB → байты.
	info := parse_meminfo('MemTotal:       16384000 kB
MemFree:         2048000 kB
MemAvailable:    8192000 kB
Buffers:          100000 kB
')
	assert info.total == i64(16384000) * 1024
	assert info.free == i64(2048000) * 1024
	assert info.available == i64(8192000) * 1024

	// Старое ядро без MemAvailable — fallback на MemFree.
	old := parse_meminfo('MemTotal: 1000 kB
MemFree: 250 kB
')
	assert old.total == i64(1000) * 1024
	assert old.free == i64(250) * 1024
	assert old.available == old.free
}

fn test_parse_process_statm() {
	// size resident shared text lib data dt — в страницах.
	statm := parse_process_statm('1000 250 30 5 0 40 0', 4096)
	assert statm.virtual_size == i64(1000) * 4096
	assert statm.rss == i64(250) * 4096

	// Битый ввод не паникует.
	broken := parse_process_statm('', 4096)
	assert broken.rss == 0
}

fn test_parse_loadavg() {
	load := parse_loadavg('0.52 0.58 0.59 2/512 12345
')
	assert load.len == 3
	assert load[0] == 0.52
	assert load[1] == 0.58
	assert load[2] == 0.59

	// Меньше трёх чисел — сколько есть.
	short := parse_loadavg('1.5 2.5')
	assert short.len == 2
	assert short[1] == 2.5
}

fn test_parse_cpuinfo() {
	content := 'processor	: 0
model name	: Intel(R) Core(TM) i7-9750H CPU @ 2.60GHz
cpu MHz		: 2599.998

processor	: 1
model name	: Intel(R) Core(TM) i7-9750H CPU @ 2.60GHz
cpu MHz		: 2600.001
'
	cpus := parse_cpuinfo(content)
	assert cpus.len == 2
	assert cpus[0].model == 'Intel(R) Core(TM) i7-9750H CPU @ 2.60GHz'
	assert cpus[0].speed_mhz == 2599.998
	assert cpus[1].speed_mhz == 2600.001

	// Пустой ввод — пустой список.
	assert parse_cpuinfo('').len == 0
}

fn test_read_process_uptime() {
	uptime := read_process_uptime() or { panic(err) }
	// Процесс живёт меньше 10 лет, а uptime неотрицателен.
	assert uptime >= 0
	assert uptime < 315360000.0
}

fn test_metric_datetime_iso_and_utc() {
	t := time_unix_fixed()
	assert metric_datetime_iso(t) == '2023-11-14T22:13:20.000Z'
	assert metric_datetime_utc(t) == 'Tue, 14 Nov 2023 22:13:20 GMT'
}

// time_unix_fixed — 2023-11-14T22:13:20Z (UTC) для datetime-тестов.
fn time_unix_fixed() time.Time {
	return time.unix(1700000000)
}

// str — обязателен: без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn (взрыв памяти компилятора).
fn (x &MockRegistry) str() string {
	return 'MockRegistry'
}
