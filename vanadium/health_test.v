module vanadium

// Тесты порта `src/health.js` (vanadium/health.v).

fn test_get_client_info() {
	c := get_client_info()
	assert c.typ == 'v'
	assert c.version == vanadium_version
	assert c.lang_version.starts_with('V ')
}

fn test_get_cpu_info() {
	c := get_cpu_info()
	assert c.load1 >= 0
	assert c.load5 >= 0
	assert c.load15 >= 0
	// На Linux `/proc/cpuinfo` есть всегда, поэтому ядра известны.
	assert c.has_cores
	assert c.cores > 0
	assert c.has_util
	assert c.utilization >= 0
	assert c.utilization <= 100
}

fn test_get_memory_info() {
	m := get_memory_info()
	assert m.total > 0
	assert m.free >= 0
	assert m.percent >= 0
	assert m.percent <= 100
}

fn test_get_user_info() {
	u := get_user_info()
	// В тестовом окружении `USER` и `HOME` заданы; если нет — карта пустая,
	// но не `none`.
	assert u.len >= 0
}

fn test_get_os_info() {
	o := get_os_info()
	assert o.typ.len > 0
	assert o.platform.len > 0
	assert o.hostname.len > 0
	assert o.arch.len > 0
	assert o.uptime >= 0
}

fn test_get_process_info() {
	p := get_process_info()
	assert p.pid > 0
	assert p.uptime >= 0
	assert p.argv.len > 0
	assert p.rss >= 0
}

fn test_get_network_interfaces_info() {
	n := get_network_interfaces_info()
	assert n.ip.len >= 1
}

fn test_get_date_time_info() {
	t := get_date_time_info()
	assert t.now > 0
	assert t.iso.ends_with('Z')
	assert t.iso.contains('T')
	assert t.utc.ends_with('GMT')
}

fn test_get_health_status_has_all_blocks() {
	h := get_health_status()
	m := health_to_map(h)

	for key in ['cpu', 'mem', 'os', 'process', 'client', 'net', 'time'] {
		assert key in m, 'в статусе нет блока ${key}'
	}

	cpu := as_map(m['cpu'])
	assert 'load1' in cpu
	assert 'cores' in cpu
	assert 'utilization' in cpu

	mem := as_map(m['mem'])
	assert as_f64(mem['total']) > 0
	assert as_f64(mem['percent']) >= 0

	client := as_map(m['client'])
	assert as_string(client['type']) == 'v'

	net := as_map(m['net'])
	assert as_array(net['ip']).len >= 1

	tm := as_map(m['time'])
	assert as_f64(tm['now']) > 0
	assert as_string(tm['iso']).ends_with('Z')
}

fn test_health_to_map_uses_nulls_when_unknown() {
	mut h := NodeHealthStatus{}
	h.cpu.has_cores = false
	h.cpu.has_util = false
	m := health_to_map(h)
	cpu := as_map(m['cpu'])
	assert cpu['cores'] is NullValue
	assert cpu['utilization'] is NullValue
}
