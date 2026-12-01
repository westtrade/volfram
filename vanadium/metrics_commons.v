module vanadium

// Порт `src/metrics/commons.js` из MoleculerJS v0.15.2.
//
// `registerCommonMetrics()` регистрирует «стандартные» метрики процесса, ОС и
// Moleculer, `updateCommonMetrics()` наполняет их значениями. В JS оба метода
// живут на `MetricRegistry` и обращаются к `this.register(...)` / `this.set(...)`;
// в V реестр ещё не портирован, поэтому функции принимают `MetricRegistryAPI` —
// минимальный интерфейс-шов (см. `// TODO(port)` ниже).
//
// Что перенесено 1:1: имена метрик, типы, `labelNames`, `unit` и описания
// (все они — часть контракта Moleculer, их читают экспортёры метрик), а также
// порядок регистрации из оригинала.
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * вместо `process.memoryUsage()`/`v8.getHeapStatistics()` — `/proc`:
//     RSS берётся из `/proc/self/statm`, аптайм процесса — из `/proc/self/stat`
//     и `/proc/uptime`, память ОС — из `/proc/meminfo`, load average — из
//     `/proc/loadavg`, CPU — из `/proc/stat` и `/proc/cpuinfo`. Метрики V8-кучи
//     (`process.memory.heap.*`, кроме RSS) и `process.internal.active.handles`
//     не имеют аналога в V и не заполняются (остаются зарегистрированными);
//   * `os.networkInterfaces()` в V/vlib отсутствует — `os.network.*` тоже
//     регистрируются, но не заполняются;
//   * `process.versions.node` заполняется хешем коммита компилятора V
//     (`@VHASH`): версии рантайма в compile-time константах V нет;
//   * `os.type()/release()/arch()/platform()` заменены на `os.uname()` и
//     `os.user_os()` — значения отличаются написанием (`x86_64` вместо `x64`);
//   * CPU-времена в `/proc/stat` измеряются в тиках (обычно 10 мс), а Node
//     отдаёт миллисекунды — тики умножаются на `metric_proc_stat_tick_ms`;
//   * `os.cpu.info.speed` остаётся в МГц: Node тоже отдаёт МГц, хотя unit
//     метрики в оригинале — `GHz` (это расхождение сохранено как есть);
//   * `updateCommonMetrics()` в JS асинхронный (Promise, CPU-замер идёт после
//     `end()`), здесь — синхронный `!`-метод; `this.timer()`/`logger.debug`
//     не перенесены (логгера в пакете ещё нет);
//   * `timestamp` в `set(...)` — `0`, то есть «сейчас» (как `undefined` в JS,
//     см. `metric_timestamp_or_now` в `metrics_types_base.v`).

import os
import time

// MetricHandle — метрика, которую вернул `register_*`; commons нужен только
// `set_any` (в JS — `register(...).set(value, labels)`).
//
// Контракт: handle должен разделять состояние с объектом, который реестр
// сохранил у себя (в V — указатель), иначе значения, записанные через handle,
// не попадут в реестр.
pub interface MetricHandle {
mut:
	set_any(value Dyn, labels map[string]Dyn, timestamp i64)
}

// MetricRegistryAPI — контракт реестра метрик, нужный `commons.js`.
//
// TODO(port): `MetricRegistry` (`src/metrics/registry.js`) ещё не портирован.
// Когда появится, он реализует этот интерфейс: `register_*` создают метрику
// соответствующего типа и возвращают handle, `set` пишет значение по имени.
// В JS `register({type, ...})` один, здесь методы разделены по типам, чтобы
// не разбирать строковый `typ` на каждом вызове.
pub interface MetricRegistryAPI {
mut:
	register_counter(opts MetricBaseOptions) !MetricHandle
	register_gauge(opts MetricBaseOptions) !MetricHandle
	register_histogram(opts MetricBaseOptions) !MetricHandle
	register_info(opts MetricBaseOptions) !MetricHandle
	set(name string, value Dyn, labels map[string]Dyn, timestamp i64) !
}

// metric_proc_stat_tick_ms — длительность одного тика `/proc/stat` в мс.
// Linux считает времена CPU в USER_HZ (обычно 100 Гц → 10 мс); Node отдаёт
// уже миллисекунды, поэтому тики умножаются на эту константу.
pub const metric_proc_stat_tick_ms = 10.0

// metric_default_cpu_sample_time — пауза между снимками CPU при замере
// загрузки (в JS `sampleTime` по умолчанию 100 мс, см. `get_cpu_usage`).
pub const metric_default_cpu_sample_time = 100 * time.millisecond

// MetricMemoryInfo — память ОС из `/proc/meminfo`, байты.
pub struct MetricMemoryInfo {
pub mut:
	total     i64
	free      i64
	available i64
}

// MetricProcessMemory — память процесса из `/proc/self/statm`, байты.
pub struct MetricProcessMemory {
pub mut:
	virtual_size i64
	rss          i64
}

// MetricCpuInfo — одно ядро из `/proc/cpuinfo`.
pub struct MetricCpuInfo {
pub mut:
	model     string
	speed_mhz f64
}

// ---- регистрация стандартных метрик ----

// metric_opts_gauge — опции gauge-метрики
// (JS: `this.register({ name, type: TYPE_GAUGE, unit, description })`).
fn metric_opts_gauge(name string, description string, unit string) MetricBaseOptions {
	return MetricBaseOptions{
		typ:         metric_type_gauge
		name:        name
		description: description
		unit:        unit
	}
}

// metric_opts_gauge_labels — gauge-метрика с метками.
fn metric_opts_gauge_labels(name string, description string, unit string, label_names []string) MetricBaseOptions {
	mut opts := metric_opts_gauge(name, description, unit)
	opts.label_names = label_names
	return opts
}

// metric_opts_info — опции info-метрики.
fn metric_opts_info(name string, description string) MetricBaseOptions {
	return MetricBaseOptions{
		typ:         metric_type_info
		name:        name
		description: description
	}
}

// metric_opts_info_labels — info-метрика с метками.
fn metric_opts_info_labels(name string, description string, label_names []string) MetricBaseOptions {
	mut opts := metric_opts_info(name, description)
	opts.label_names = label_names
	return opts
}

// register_common_metrics — зарегистрировать стандартные метрики
// (JS: registerCommonMetrics).
pub fn register_common_metrics(mut registry MetricRegistryAPI) ! {
	// --- PROCESS METRICS ---

	mut item := registry.register_info(metric_opts_info_labels(process_arguments, 'Process arguments',
		['index']))!
	// В JS `process.argv` начинается с пути к node; в V `os.args[0]` — путь к
	// исполняемому файлу, дальше аргументы. Индексы совпадают по смыслу.
	for index, arg in os.args {
		item.set_any(Dyn(arg), map[string]Dyn{'index': Dyn(index)}, 0)
	}

	item = registry.register_info(metric_opts_info(process_pid, 'Process PID'))!
	item.set_any(Dyn(os.getpid()), map[string]Dyn{}, 0)

	item = registry.register_info(metric_opts_info(process_ppid, 'Process parent PID'))!
	item.set_any(Dyn(os.getppid()), map[string]Dyn{}, 0)

	registry.register_gauge(metric_opts_gauge(process_memory_heap_size_total, 'Process heap size',
		unit_byte))!
	registry.register_gauge(metric_opts_gauge(process_memory_heap_size_used, 'Process used heap size',
		unit_byte))!
	registry.register_gauge(metric_opts_gauge(process_memory_rss, 'Process RSS size', unit_byte))!
	registry.register_gauge(metric_opts_gauge(process_memory_external, 'Process external memory size',
		unit_byte))!

	registry.register_gauge(metric_opts_gauge_labels(process_memory_heap_space_size_total,
		'Process total heap space size', unit_byte, ['space']))!
	registry.register_gauge(metric_opts_gauge_labels(process_memory_heap_space_size_used,
		'Process used heap space size', unit_byte, ['space']))!
	registry.register_gauge(metric_opts_gauge_labels(process_memory_heap_space_size_available,
		'Process available heap space size', unit_byte, ['space']))!
	registry.register_gauge(metric_opts_gauge_labels(process_memory_heap_space_size_physical,
		'Process physical heap space size', unit_byte, ['space']))!

	registry.register_gauge(metric_opts_gauge(process_memory_heap_stat_heap_size_total,
		'Process heap stat size', unit_byte))!
	registry.register_gauge(metric_opts_gauge(process_memory_heap_stat_executable_size_total,
		'Process heap stat executable size', unit_byte))!
	registry.register_gauge(metric_opts_gauge(process_memory_heap_stat_physical_size_total,
		'Process heap stat physical size', unit_byte))!
	registry.register_gauge(metric_opts_gauge(process_memory_heap_stat_available_size_total,
		'Process heap stat available size', unit_byte))!
	registry.register_gauge(metric_opts_gauge(process_memory_heap_stat_used_heap_size,
		'Process heap stat used size', unit_byte))!
	registry.register_gauge(metric_opts_gauge(process_memory_heap_stat_heap_size_limit,
		'Process heap stat size limit', unit_byte))!
	registry.register_gauge(metric_opts_gauge(process_memory_heap_stat_mallocated_memory,
		'Process heap stat mallocated size', unit_byte))!
	registry.register_gauge(metric_opts_gauge(process_memory_heap_stat_peak_mallocated_memory,
		'Peak of process heap stat mallocated size', unit_byte))!
	registry.register_gauge(metric_opts_gauge(process_memory_heap_stat_zap_garbage,
		'Process heap stat zap garbage', ''))!

	registry.register_gauge(metric_opts_gauge(process_uptime, 'Process uptime', unit_seconds))!
	registry.register_gauge(metric_opts_gauge(process_internal_active_handles,
		'Number of active process handlers', unit_handle))!

	item = registry.register_info(metric_opts_info(process_versions_node, 'Node version'))!
	// TODO(port): версия рантайма в V в compile-time недоступна — пишем хеш
	// коммита компилятора (`@VHASH`), чтобы метрика не была пустой.
	item.set_any(Dyn(@VHASH), map[string]Dyn{}, 0)

	// --- OS METRICS ---

	registry.register_gauge(metric_opts_gauge(os_memory_free, 'OS free memory size', unit_byte))!
	registry.register_gauge(metric_opts_gauge(os_memory_used, 'OS used memory size', unit_byte))!
	registry.register_gauge(metric_opts_gauge(os_memory_total, 'OS total memory size', unit_byte))!
	registry.register_gauge(metric_opts_gauge(os_uptime, 'OS uptime', unit_seconds))!

	uname := os.uname()
	mut info := registry.register_info(metric_opts_info(os_type, 'OS type'))!
	info.set_any(Dyn(uname.sysname), map[string]Dyn{}, 0)

	info = registry.register_info(metric_opts_info(os_release, 'OS release'))!
	info.set_any(Dyn(uname.release), map[string]Dyn{}, 0)

	info = registry.register_info(metric_opts_info(os_hostname, 'Hostname'))!
	info.set_any(Dyn(os.hostname() or { '' }), map[string]Dyn{}, 0)

	info = registry.register_info(metric_opts_info(os_arch, 'OS architecture'))!
	info.set_any(Dyn(uname.machine), map[string]Dyn{}, 0)

	info = registry.register_info(metric_opts_info(os_platform, 'OS platform'))!
	info.set_any(Dyn(os.user_os()), map[string]Dyn{}, 0)

	// JS: getUserInfo() в safe-mode — при ошибке пустой объект. В V uid/gid
	// доступны всегда, username/home_dir могут отсутствовать.
	user_info := common_user_info()
	info = registry.register_info(metric_opts_info(os_user_uid, 'UID'))!
	info.set_any(user_info['uid'] or { Dyn(0) }, map[string]Dyn{}, 0)

	info = registry.register_info(metric_opts_info(os_user_gid, 'GID'))!
	info.set_any(user_info['gid'] or { Dyn(0) }, map[string]Dyn{}, 0)

	info = registry.register_info(metric_opts_info(os_user_username, 'Username'))!
	info.set_any(user_info['username'] or { Dyn('') }, map[string]Dyn{}, 0)

	info = registry.register_info(metric_opts_info(os_user_homedir, "User's home directory"))!
	info.set_any(user_info['homedir'] or { Dyn('') }, map[string]Dyn{}, 0)

	registry.register_info(metric_opts_info_labels(os_network_address, 'Network address', [
		'interface',
		'family',
	]))!
	registry.register_info(metric_opts_info_labels(os_network_mac, 'MAC address', [
		'interface',
		'family',
	]))!

	registry.register_gauge(metric_opts_gauge(os_datetime_unix, 'Current datetime in Unix format',
		''))!
	registry.register_info(metric_opts_info(os_datetime_iso, 'Current datetime in ISO string'))!
	registry.register_info(metric_opts_info(os_datetime_utc, 'Current UTC datetime'))!
	registry.register_gauge(metric_opts_gauge(os_datetime_tz_offset, 'Timezone offset', ''))!

	registry.register_gauge(metric_opts_gauge(os_cpu_load_1, 'CPU load1', ''))!
	registry.register_gauge(metric_opts_gauge(os_cpu_load_5, 'CPU load5', ''))!
	registry.register_gauge(metric_opts_gauge(os_cpu_load_15, 'CPU load15', ''))!
	registry.register_gauge(metric_opts_gauge(os_cpu_utilization, 'CPU utilization', ''))!

	registry.register_gauge(metric_opts_gauge(os_cpu_user, 'CPU user time', ''))!
	registry.register_gauge(metric_opts_gauge(os_cpu_system, 'CPU system time', ''))!

	registry.register_gauge(metric_opts_gauge(os_cpu_total, 'Number of CPUs', unit_cpu))!
	registry.register_info(metric_opts_info_labels(os_cpu_info_model, 'CPU model', ['index']))!
	registry.register_gauge(metric_opts_gauge_labels(os_cpu_info_speed, 'CPU speed', unit_ghz, [
		'index',
	]))!
	registry.register_gauge(metric_opts_gauge_labels(os_cpu_info_times_user, 'CPU user time', '',
		['index']))!
	registry.register_gauge(metric_opts_gauge_labels(os_cpu_info_times_sys, 'CPU system time', '',
		['index']))!
}

// common_user_info — данные пользователя (JS: getUserInfo() в safe-mode).
// Отсутствующие поля не попадают в карту — вызывающий берёт значение по
// умолчанию (`''`/`0`).
fn common_user_info() map[string]Dyn {
	mut out := map[string]Dyn{}
	out['uid'] = Dyn(os.getuid())
	out['gid'] = Dyn(os.getgid())
	if name := os.loginname() {
		out['username'] = Dyn(name)
	}
	home := os.home_dir()
	if home != '' {
		out['homedir'] = Dyn(home)
	}
	return out
}

// ---- обновление значений ----

// update_common_metrics — обновить стандартные метрики
// (JS: updateCommonMetrics() с паузой замера CPU по умолчанию).
pub fn update_common_metrics(mut registry MetricRegistryAPI) ! {
	return update_common_metrics_with(mut registry, metric_default_cpu_sample_time)
}

// update_common_metrics_with — то же с явной паузой замера CPU
// (в JS `cpuUsage(sampleTime)`).
pub fn update_common_metrics_with(mut registry MetricRegistryAPI, cpu_sample_time time.Duration) ! {
	// --- PROCESS METRICS ---

	// JS: process.memoryUsage().rss.
	if proc_mem := read_process_memory() {
		registry.set(process_memory_rss, Dyn(proc_mem.rss), map[string]Dyn{}, 0)!
	}
	// TODO(port): process.memoryUsage().heapTotal/heapUsed/external, V8 heap
	// space/heap statistics (process.memory.heap.*) — в V нет API кучи/GC,
	// метрики остаются незаполненными.
	// TODO(port): process.getActiveResourcesInfo().length — аналога нет,
	// process.internal.active.handles остаётся незаполненной.

	if proc_uptime := read_process_uptime() {
		registry.set(process_uptime, Dyn(proc_uptime), map[string]Dyn{}, 0)!
	}

	// --- OS METRICS ---

	if mem := read_meminfo() {
		// JS: used = os.totalmem() - os.freemem().
		registry.set(os_memory_free, Dyn(mem.free), map[string]Dyn{}, 0)!
		registry.set(os_memory_used, Dyn(mem.total - mem.free), map[string]Dyn{}, 0)!
		registry.set(os_memory_total, Dyn(mem.total), map[string]Dyn{}, 0)!
	}

	if os_uptime_value := read_proc_uptime() {
		registry.set(os_uptime, Dyn(os_uptime_value), map[string]Dyn{}, 0)!
	}

	uname := os.uname()
	registry.set(os_type, Dyn(uname.sysname), map[string]Dyn{}, 0)!
	registry.set(os_release, Dyn(uname.release), map[string]Dyn{}, 0)!
	registry.set(os_hostname, Dyn(os.hostname() or { '' }), map[string]Dyn{}, 0)!
	registry.set(os_arch, Dyn(uname.machine), map[string]Dyn{}, 0)!
	registry.set(os_platform, Dyn(os.user_os()), map[string]Dyn{}, 0)!

	// --- NETWORK INTERFACES ---
	// TODO(port): os.networkInterfaces() в V/vlib отсутствует. В JS здесь
	// перебирались интерфейсы (не внутренние, иначе внутренние) и писались
	// os.network.address / os.network.mac с метками { interface, family }.

	// --- DATETIME ---

	now := time.now()
	registry.set(os_datetime_unix, Dyn(now.unix_milli()), map[string]Dyn{}, 0)!
	registry.set(os_datetime_iso, Dyn(metric_datetime_iso(now)), map[string]Dyn{}, 0)!
	registry.set(os_datetime_utc, Dyn(metric_datetime_utc(now)), map[string]Dyn{}, 0)!
	registry.set(os_datetime_tz_offset, Dyn(metric_tz_offset_minutes()), map[string]Dyn{}, 0)!

	// --- LOAD AVERAGE ---

	if load := read_loadavg() {
		if load.len > 0 {
			registry.set(os_cpu_load_1, Dyn(load[0]), map[string]Dyn{}, 0)!
		}
		if load.len > 1 {
			registry.set(os_cpu_load_5, Dyn(load[1]), map[string]Dyn{}, 0)!
		}
		if load.len > 2 {
			registry.set(os_cpu_load_15, Dyn(load[2]), map[string]Dyn{}, 0)!
		}
	}

	// --- CPU USAGE ---

	// В JS cpuUsage() вызывается асинхронно и ошибки глушатся.
	if usage := get_cpu_usage(cpu_sample_time) {
		registry.set(os_cpu_utilization, Dyn(usage.avg), map[string]Dyn{}, 0)!
	}

	// --- CPU TIMES ---

	if cpus := read_cpu_times() {
		registry.set(os_cpu_total, Dyn(cpus.len), map[string]Dyn{}, 0)!
		mut total_user := 0.0
		mut total_sys := 0.0
		for index, cpu in cpus {
			labels := map[string]Dyn{'index': Dyn(index)}
			user_ms := f64(cpu.user) * metric_proc_stat_tick_ms
			sys_ms := f64(cpu.sys) * metric_proc_stat_tick_ms
			registry.set(os_cpu_info_times_user, Dyn(user_ms), labels, 0)!
			registry.set(os_cpu_info_times_sys, Dyn(sys_ms), labels, 0)!
			total_user += user_ms
			total_sys += sys_ms
		}
		registry.set(os_cpu_user, Dyn(total_user), map[string]Dyn{}, 0)!
		registry.set(os_cpu_system, Dyn(total_sys), map[string]Dyn{}, 0)!
	}

	// --- CPU INFO ---

	for index, cpu in read_cpuinfo() {
		labels := map[string]Dyn{'index': Dyn(index)}
		registry.set(os_cpu_info_model, Dyn(cpu.model), labels, 0)!
		if cpu.speed_mhz > 0 {
			registry.set(os_cpu_info_speed, Dyn(cpu.speed_mhz), labels, 0)!
		}
	}
}

// ---- datetime-хелперы (JS: методы Date) ----

// metric_datetime_iso — `Date.toISOString()`: локальное время в UTC-строке
// с миллисекундами, например `2023-11-14T22:13:20.000Z`.
pub fn metric_datetime_iso(t time.Time) string {
	utc := t.local_to_utc()
	mut ms := t.unix_milli() % 1000
	if ms < 0 {
		ms += 1000
	}
	return '${utc.year:04d}-${utc.month:02d}-${utc.day:02d}T${utc.hour:02d}:${utc.minute:02d}:${utc.second:02d}.${ms:03d}Z'
}

// metric_datetime_utc — `Date.toUTCString()`, например
// `Tue, 14 Nov 2023 22:13:20 GMT`.
pub fn metric_datetime_utc(t time.Time) string {
	return t.local_to_utc().http_header_string()
}

// metric_tz_offset_minutes — `Date.getTimezoneOffset()`: смещение локальной
// зоны относительно UTC в минутах со знаком «наоборот» (UTC+3 → -180).
pub fn metric_tz_offset_minutes() int {
	// `time.offset()` — секунды к востоку от UTC.
	return -time.offset() / 60
}

// ---- /proc-парсеры (чистые функции — удобно тестировать на фикстурах) ----

// parse_meminfo — разобрать `/proc/meminfo` (значения в kB → байты).
// Если `MemAvailable` нет (старые ядра), берётся `MemFree`.
pub fn parse_meminfo(content string) MetricMemoryInfo {
	mut info := MetricMemoryInfo{}
	for line in content.split_into_lines() {
		parts := line.split(':')
		if parts.len < 2 {
			continue
		}
		key := parts[0].trim_space()
		value := parts[1].trim_space().fields()
		if value.len == 0 {
			continue
		}
		bytes := value[0].i64() * 1024
		match key {
			'MemTotal' { info.total = bytes }
			'MemFree' { info.free = bytes }
			'MemAvailable' { info.available = bytes }
			else {}
		}
	}
	if info.available == 0 {
		info.available = info.free
	}
	return info
}

// read_meminfo — прочитать `/proc/meminfo`.
pub fn read_meminfo() !MetricMemoryInfo {
	if !os.exists('/proc/meminfo') {
		return IError(moleculer_error('memory info is not available: /proc/meminfo not found',
			500, 'MEMINFO_UNAVAILABLE', map[string]Dyn{}))
	}
	content := os.read_file('/proc/meminfo')!
	return parse_meminfo(content)
}

// parse_process_statm — разобрать `/proc/self/statm` (страницы → байты).
// Поля: size resident shared text lib data dt.
pub fn parse_process_statm(content string, page_size int) MetricProcessMemory {
	fields := content.trim_space().fields()
	mut out := MetricProcessMemory{}
	if fields.len >= 2 {
		out.virtual_size = fields[0].i64() * i64(page_size)
		out.rss = fields[1].i64() * i64(page_size)
	}
	return out
}

// read_process_memory — память процесса из `/proc/self/statm`.
pub fn read_process_memory() !MetricProcessMemory {
	content := os.read_file('/proc/self/statm')!
	return parse_process_statm(content, os.page_size())
}

// parse_loadavg — первые три числа из `/proc/loadavg`.
pub fn parse_loadavg(content string) []f64 {
	fields := content.fields()
	mut out := []f64{cap: 3}
	for i in 0 .. 3 {
		if i < fields.len {
			out << fields[i].f64()
		}
	}
	return out
}

// read_loadavg — load average из `/proc/loadavg`.
pub fn read_loadavg() ![]f64 {
	if !os.exists('/proc/loadavg') {
		return IError(moleculer_error('load average is not available: /proc/loadavg not found',
			500, 'LOADAVG_UNAVAILABLE', map[string]Dyn{}))
	}
	content := os.read_file('/proc/loadavg')!
	return parse_loadavg(content)
}

// parse_cpuinfo — разобрать `/proc/cpuinfo` (блок на ядро).
pub fn parse_cpuinfo(content string) []MetricCpuInfo {
	mut out := []MetricCpuInfo{}
	mut cur := MetricCpuInfo{}
	mut has := false
	for line in content.split_into_lines() {
		if line.trim_space() == '' {
			if has {
				out << cur
				cur = MetricCpuInfo{}
				has = false
			}
			continue
		}
		parts := line.split(':')
		if parts.len < 2 {
			continue
		}
		key := parts[0].trim_space()
		value := parts[1].trim_space()
		match key {
			'model name' {
				cur.model = value
				has = true
			}
			'model' {
				cur.model = value
				has = true
			}
			'cpu MHz' {
				cur.speed_mhz = value.f64()
				has = true
			}
			else {}
		}
	}
	if has {
		out << cur
	}
	return out
}

// read_cpuinfo — описание ядер из `/proc/cpuinfo`; пусто, если файла нет.
pub fn read_cpuinfo() []MetricCpuInfo {
	if !os.exists('/proc/cpuinfo') {
		return []MetricCpuInfo{}
	}
	content := os.read_file('/proc/cpuinfo') or { return []MetricCpuInfo{} }
	return parse_cpuinfo(content)
}

// read_proc_uptime — аптайм системы в секундах из `/proc/uptime`.
pub fn read_proc_uptime() !f64 {
	content := os.read_file('/proc/uptime')!
	fields := content.fields()
	if fields.len == 0 {
		return 0.0
	}
	return fields[0].f64()
}

// read_process_uptime — аптайм процесса в секундах: `uptime - starttime`.
// `starttime` (поле 22) в `/proc/self/stat` — тики после старта системы,
// поле comm (2) может содержать пробелы и скобки, поэтому разбор идёт от
// последней закрывающей скобки.
pub fn read_process_uptime() !f64 {
	uptime := read_proc_uptime()!
	stat := os.read_file('/proc/self/stat')!
	close_pos := stat.last_index(')') or { return uptime }
	fields := stat[close_pos + 1..].trim_space().fields()
	// state (3) ... starttime (22) → fields[19].
	if fields.len < 20 {
		return uptime
	}
	start_seconds := fields[19].f64() * metric_proc_stat_tick_ms / 1000.0
	result := uptime - start_seconds
	return if result < 0.0 { 0.0 } else { result }
}
