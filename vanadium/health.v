module vanadium

import os
import time

// Порт `src/health.js` из MoleculerJS — сбор информации о здоровье узла
// (используется служебным действием `$node.health` и пакетами DISCOVER).
//
// Отличия от оригинала (JS/Node → V/Linux):
//   * `os.cpus()` → чтение `/proc/cpuinfo` (`read_cpuinfo`);
//   * `os.loadavg()` → `/proc/loadavg` (`read_loadavg`);
//   * `os.freemem()/totalmem()` → `/proc/meminfo` (`read_meminfo`);
//   * `process.memoryUsage()` → `/proc/self/statm` (`read_process_memory`);
//   * `process.pid` → `os.getpid()`;
//   * `process.argv` → `os.args`;
//   * `os.uptime()` → `/proc/uptime`, `process.uptime()` → время жизни процесса;
//   * `os.userInfo()` → `$USER`/`$HOME`/`$SHELL` (если переменных нет — пустая карта);
//   * `new Date().toISOString()` → `metric_datetime_iso`.
//
// В JS значения-«null» — это `null`; здесь `has_*`-флаги и пустые срезы.
// Карта результата — `map[string]Dyn` с camelCase-ключами (формат пакета
// INFO/health сохраняется как в MoleculerJS).

// vanadium_version — версия пакета (аналог `MOLECULER_VERSION`).
pub const vanadium_version = "0.1.0"

// HealthCpuInfo — блок `cpu` статуса здоровья.
pub struct HealthCpuInfo {
pub mut:
	load1       f64
	load5       f64
	load15      f64
	cores       int
	has_cores   bool
	utilization f64
	has_util    bool
}

// HealthMemInfo — блок `mem`.
pub struct HealthMemInfo {
pub mut:
	free    i64
	total   i64
	percent f64
}

// HealthOsInfo — блок `os`.
pub struct HealthOsInfo {
pub mut:
	uptime   f64
	typ      string
	release  string
	hostname string
	arch     string
	platform string
	user     map[string]Dyn
}

// HealthProcessInfo — блок `process`.
pub struct HealthProcessInfo {
pub mut:
	pid    int
	rss    i64
	heap   i64
	uptime f64
	argv   []string
}

// HealthClientInfo — блок `client`.
pub struct HealthClientInfo {
pub mut:
	typ         string
	version     string
	lang_version string
}

// HealthNetInfo — блок `net`.
pub struct HealthNetInfo {
pub mut:
	ip []string
}

// HealthTimeInfo — блок `time`.
pub struct HealthTimeInfo {
pub mut:
	now i64
	iso string
	utc string
}

// NodeHealthStatus — полный статус здоровья узла.
pub struct NodeHealthStatus {
pub mut:
	cpu     HealthCpuInfo
	mem     HealthMemInfo
	os      HealthOsInfo
	process HealthProcessInfo
	client  HealthClientInfo
	net     HealthNetInfo
	time    HealthTimeInfo
}

// get_client_info — `getClientInfo()`: сведения о рантайме.
// В V роль `nodejs`-версии играет версия компилятора V.
pub fn get_client_info() HealthClientInfo {
	return HealthClientInfo{
		typ:          'v'
		version:      vanadium_version
		lang_version: v_version()
	}
}

// v_version — версия компилятора V (аналог `process.version`).
pub fn v_version() string {
	return 'V ${@VHASH}'
}

// get_cpu_info — `getCpuInfo()`: load average, число ядер, загрузка в процентах.
pub fn get_cpu_info() HealthCpuInfo {
	mut info := HealthCpuInfo{}
	if loads := read_loadavg() {
		if loads.len >= 3 {
			info.load1 = loads[0]
			info.load5 = loads[1]
			info.load15 = loads[2]
		}
	}
	cores := read_cpuinfo().len
	if cores > 0 {
		info.cores = cores
		info.has_cores = true
		mut util := int((info.load1 * 100) / f64(cores))
		if util > 100 {
			util = 100
		}
		info.utilization = f64(util)
		info.has_util = true
	}
	return info
}

// get_memory_info — `getMemoryInfo()`: свободная/общая память и процент.
pub fn get_memory_info() HealthMemInfo {
	mut info := HealthMemInfo{}
	if mem := read_meminfo() {
		info.free = mem.free
		info.total = mem.total
		if mem.total > 0 {
			info.percent = (f64(mem.free) * 100.0) / f64(mem.total)
		}
	}
	return info
}

// get_user_info — `getUserInfo()`: сведения о пользователе или пустая карта.
pub fn get_user_info() map[string]Dyn {
	mut user := map[string]Dyn{}
	if name := os.getenv_opt('USER') {
		user['username'] = Dyn(name)
	}
	if home := os.getenv_opt('HOME') {
		user['homedir'] = Dyn(home)
	}
	if shell := os.getenv_opt('SHELL') {
		user['shell'] = Dyn(shell)
	}
	return user
}

// get_os_info — `getOsInfo()`.
pub fn get_os_info() HealthOsInfo {
	mut info := HealthOsInfo{
		typ:      os.user_os()
		platform: os.user_os()
	}
	if up := read_proc_uptime() {
		info.uptime = up
	}
	release := os.read_file('/proc/sys/kernel/osrelease') or { '' }
	info.release = release.trim_space()
	info.hostname = os.hostname() or { '' }
	info.arch = os.uname().machine
	info.user = get_user_info()
	return info
}

// get_process_info — `getProcessInfo()`.
pub fn get_process_info() HealthProcessInfo {
	mut info := HealthProcessInfo{
		pid:  os.getpid()
		argv: os.args
	}
	if mem := read_process_memory() {
		info.rss = mem.rss
		info.heap = mem.virtual_size
	}
	if up := read_process_uptime() {
		info.uptime = up
	}
	return info
}

// get_network_interfaces_info — `getNetworkInterfacesInfo()`.
pub fn get_network_interfaces_info() HealthNetInfo {
	return HealthNetInfo{
		ip: get_ip_list()
	}
}

// get_date_time_info — `getDateTimeInfo()`.
pub fn get_date_time_info() HealthTimeInfo {
	now := time.now()
	return HealthTimeInfo{
		now: now.unix_milli()
		iso: metric_datetime_iso(now)
		utc: metric_datetime_utc(now)
	}
}

// get_health_status — `getHealthStatus()`: полный снимок.
pub fn get_health_status() NodeHealthStatus {
	return NodeHealthStatus{
		cpu:     get_cpu_info()
		mem:     get_memory_info()
		os:      get_os_info()
		process: get_process_info()
		client:  get_client_info()
		net:     get_network_interfaces_info()
		time:    get_date_time_info()
	}
}

// health_to_map — статус здоровья в виде `map[string]Dyn` (формат пакета).
pub fn health_to_map(h NodeHealthStatus) map[string]Dyn {
	mut cpu := map[string]Dyn{}
	cpu['load1'] = Dyn(h.cpu.load1)
	cpu['load5'] = Dyn(h.cpu.load5)
	cpu['load15'] = Dyn(h.cpu.load15)
	if h.cpu.has_cores {
		cpu['cores'] = Dyn(h.cpu.cores)
	} else {
		cpu['cores'] = null_value()
	}
	if h.cpu.has_util {
		cpu['utilization'] = Dyn(h.cpu.utilization)
	} else {
		cpu['utilization'] = null_value()
	}

	mut mem := map[string]Dyn{}
	mem['free'] = Dyn(h.mem.free)
	mem['total'] = Dyn(h.mem.total)
	mem['percent'] = Dyn(h.mem.percent)

	mut osinfo := map[string]Dyn{}
	osinfo['uptime'] = Dyn(h.os.uptime)
	osinfo['type'] = Dyn(h.os.typ)
	osinfo['release'] = Dyn(h.os.release)
	osinfo['hostname'] = Dyn(h.os.hostname)
	osinfo['arch'] = Dyn(h.os.arch)
	osinfo['platform'] = Dyn(h.os.platform)
	osinfo['user'] = Dyn(h.os.user)

	mut proc := map[string]Dyn{}
	proc['pid'] = Dyn(h.process.pid)
	mut memory := map[string]Dyn{}
	memory['rss'] = Dyn(h.process.rss)
	memory['heapTotal'] = Dyn(h.process.heap)
	memory['heapUsed'] = Dyn(h.process.heap)
	proc['memory'] = Dyn(memory)
	proc['uptime'] = Dyn(h.process.uptime)
	mut argv := []Dyn{cap: h.process.argv.len}
	for a in h.process.argv {
		argv << Dyn(a)
	}
	proc['argv'] = Dyn(argv)

	mut client := map[string]Dyn{}
	client['type'] = Dyn(h.client.typ)
	client['version'] = Dyn(h.client.version)
	client['langVersion'] = Dyn(h.client.lang_version)

	mut net := map[string]Dyn{}
	mut ips := []Dyn{cap: h.net.ip.len}
	for ip in h.net.ip {
		ips << Dyn(ip)
	}
	net['ip'] = Dyn(ips)

	mut tm := map[string]Dyn{}
	tm['now'] = Dyn(h.time.now)
	tm['iso'] = Dyn(h.time.iso)
	tm['utc'] = Dyn(h.time.utc)

	mut out := map[string]Dyn{}
	out['cpu'] = Dyn(cpu)
	out['mem'] = Dyn(mem)
	out['os'] = Dyn(osinfo)
	out['process'] = Dyn(proc)
	out['client'] = Dyn(client)
	out['net'] = Dyn(net)
	out['time'] = Dyn(tm)
	return out
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &HealthOsInfo) str() string {
	return 'HealthOsInfo'
}
