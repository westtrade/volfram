module vanadium

// Порт `src/metrics/constants.js` из MoleculerJS.
//
// Значения констант сверены побайтно с оригиналом, имена переведены в snake_case.
// Для `TYPE_*` добавлен префикс `metric_`, чтобы имена не конфликтовали с
// общеупотребительными (`counter`, `info`). Группы и порядок — как в JS-файле.
//
// Дополнительно (сверх оригинала) объявлены `MetricType`, `metric_type_str()`,
// `metric_type_names` и `metric_histogram_types`: в JS роль перечисления играют
// строковые константы, а в V enum удобнее для `match` и проверок.

// MetricType — тип метрики.
pub enum MetricType {
	counter
	gauge
	histogram
	info
}

// metric_type_str — строковое имя типа в терминах Moleculer ('counter', 'gauge', ...).
pub fn metric_type_str(t MetricType) string {
	return t.str()
}

// metric_type_from_str — разбор строкового имени типа; неизвестное имя → none.
// Аналог `getByName()` из `src/metrics/types/index.js` (без учёта регистра).
pub fn metric_type_from_str(name string) ?MetricType {
	match name.to_lower() {
		'counter' { return .counter }
		'gauge' { return .gauge }
		'histogram' { return .histogram }
		'info' { return .info }
		else { return none }
	}
}

// metric_type_names — все допустимые имена типов в порядке JS-файла.
pub const metric_type_names = ['counter', 'gauge', 'histogram', 'info']

// metric_histogram_types — имена типов, которые считаются гистограммами.
// В JS-версии 0.15.2 отдельного списка нет; константа добавлена для реестра
// (`types/index.js`), чтобы отличать гистограммы от counter/gauge/info.
pub const metric_histogram_types = ['histogram']

pub const (
	// --- METRIC TYPES ---
	metric_type_counter = 'counter'
	metric_type_gauge = 'gauge'
	metric_type_histogram = 'histogram'
	metric_type_info = 'info'

	// --- PROCESS METRICS ---
	process_arguments = 'process.arguments'
	process_pid = 'process.pid'
	process_ppid = 'process.ppid'
	process_memory_heap_size_total = 'process.memory.heap.size.total'
	process_memory_heap_size_used = 'process.memory.heap.size.used'
	process_memory_rss = 'process.memory.rss'
	process_memory_external = 'process.memory.external'
	process_memory_heap_space_size_total = 'process.memory.heap.space.size.total'
	process_memory_heap_space_size_used = 'process.memory.heap.space.size.used'
	process_memory_heap_space_size_available = 'process.memory.heap.space.size.available'
	process_memory_heap_space_size_physical = 'process.memory.heap.space.size.physical'
	process_memory_heap_stat_heap_size_total = 'process.memory.heap.stat.heap.size.total'
	process_memory_heap_stat_executable_size_total = 'process.memory.heap.stat.executable.size.total'
	process_memory_heap_stat_physical_size_total = 'process.memory.heap.stat.physical.size.total'
	process_memory_heap_stat_available_size_total = 'process.memory.heap.stat.available.size.total'
	process_memory_heap_stat_used_heap_size = 'process.memory.heap.stat.used.heap.size'
	process_memory_heap_stat_heap_size_limit = 'process.memory.heap.stat.heap.size.limit'
	process_memory_heap_stat_mallocated_memory = 'process.memory.heap.stat.mallocated.memory'
	process_memory_heap_stat_peak_mallocated_memory = 'process.memory.heap.stat.peak.mallocated.memory'
	process_memory_heap_stat_zap_garbage = 'process.memory.heap.stat.zap.garbage'
	process_uptime = 'process.uptime'
	process_internal_active_handles = 'process.internal.active.handles'
	process_versions_node = 'process.versions.node'

	// --- OS METRICS ---
	os_memory_free = 'os.memory.free'
	os_memory_used = 'os.memory.used'
	os_memory_total = 'os.memory.total'
	os_uptime = 'os.uptime'
	os_type = 'os.type'
	os_release = 'os.release'
	os_hostname = 'os.hostname'
	os_arch = 'os.arch'
	os_platform = 'os.platform'
	os_user_uid = 'os.user.uid'
	os_user_gid = 'os.user.gid'
	os_user_username = 'os.user.username'
	os_user_homedir = 'os.user.homedir'
	os_datetime_unix = 'os.datetime.unix'
	os_datetime_iso = 'os.datetime.iso'
	os_datetime_utc = 'os.datetime.utc'
	os_datetime_tz_offset = 'os.datetime.tz.offset'
	os_network_address = 'os.network.address'
	os_network_mac = 'os.network.mac'
	os_cpu_load_1 = 'os.cpu.load.1'
	os_cpu_load_5 = 'os.cpu.load.5'
	os_cpu_load_15 = 'os.cpu.load.15'
	os_cpu_utilization = 'os.cpu.utilization'
	os_cpu_user = 'os.cpu.user'
	os_cpu_system = 'os.cpu.system'
	os_cpu_total = 'os.cpu.total'
	os_cpu_info_model = 'os.cpu.info.model'
	os_cpu_info_speed = 'os.cpu.info.speed'
	os_cpu_info_times_user = 'os.cpu.info.times.user'
	os_cpu_info_times_sys = 'os.cpu.info.times.sys'

	// --- MOLECULER NODE METRICS ---
	moleculer_node_type = 'moleculer.node.type'
	moleculer_node_versions_moleculer = 'moleculer.node.versions.moleculer'
	moleculer_node_versions_lang = 'moleculer.node.versions.lang'
	moleculer_node_versions_protocol = 'moleculer.node.versions.protocol'

	// --- MOLECULER BROKER METRICS ---
	moleculer_broker_namespace = 'moleculer.broker.namespace'
	moleculer_broker_started = 'moleculer.broker.started'
	moleculer_broker_local_services_total = 'moleculer.broker.local.services.total'
	moleculer_broker_middlewares_total = 'moleculer.broker.middlewares.total'

	// --- MOLECULER REGISTRY METRICS ---
	moleculer_registry_nodes_total = 'moleculer.registry.nodes.total'
	moleculer_registry_nodes_online_total = 'moleculer.registry.nodes.online.total'
	moleculer_registry_services_total = 'moleculer.registry.services.total'
	moleculer_registry_service_endpoints_total = 'moleculer.registry.service.endpoints.total'
	moleculer_registry_actions_total = 'moleculer.registry.actions.total'
	moleculer_registry_action_endpoints_total = 'moleculer.registry.action.endpoints.total'
	moleculer_registry_events_total = 'moleculer.registry.events.total'
	moleculer_registry_event_endpoints_total = 'moleculer.registry.event.endpoints.total'

	// --- MOLECULER REQUEST METRICS ---
	moleculer_request_total = 'moleculer.request.total'
	moleculer_request_active = 'moleculer.request.active'
	moleculer_request_error_total = 'moleculer.request.error.total'
	moleculer_request_time = 'moleculer.request.time'
	moleculer_request_levels = 'moleculer.request.levels'

	// --- MOLECULER EVENTS METRICS ---
	moleculer_event_emit_total = 'moleculer.event.emit.total'
	moleculer_event_broadcast_total = 'moleculer.event.broadcast.total'
	moleculer_event_broadcastlocal_total = 'moleculer.event.broadcast-local.total'
	moleculer_event_received_total = 'moleculer.event.received.total'
	moleculer_event_received_active = 'moleculer.event.received.active'
	moleculer_event_received_error_total = 'moleculer.event.received.error.total'
	moleculer_event_received_time = 'moleculer.event.received.time'

	// --- MOLECULER TRANSIT METRICS ---
	moleculer_transit_publish_total = 'moleculer.transit.publish.total'
	moleculer_transit_receive_total = 'moleculer.transit.receive.total'
	moleculer_transit_requests_active = 'moleculer.transit.requests.active'
	moleculer_transit_streams_send_active = 'moleculer.transit.streams.send.active'
	moleculer_transit_ready = 'moleculer.transit.ready'
	moleculer_transit_connected = 'moleculer.transit.connected'
	moleculer_transit_pong_time = 'moleculer.transit.pong.time'
	moleculer_transit_pong_systime_diff = 'moleculer.transit.pong.systime-diff'
	moleculer_transit_orphan_response_total = 'moleculer.transit.orphan.response.total'

	// --- MOLECULER TRANSPORTER METRICS ---
	moleculer_transporter_packets_sent_total = 'moleculer.transporter.packets.sent.total'
	moleculer_transporter_packets_sent_bytes = 'moleculer.transporter.packets.sent.bytes'
	moleculer_transporter_packets_received_total = 'moleculer.transporter.packets.received.total'
	moleculer_transporter_packets_received_bytes = 'moleculer.transporter.packets.received.bytes'

	// --- MOLECULER CIRCUIT BREAKER METRICS ---
	moleculer_circuit_breaker_opened_active = 'moleculer.circuit-breaker.opened.active'
	moleculer_circuit_breaker_opened_total = 'moleculer.circuit-breaker.opened.total'
	moleculer_circuit_breaker_half_opened_active = 'moleculer.circuit-breaker.half-opened.active'

	// --- MOLECULER REQUEST METRICS ---
	moleculer_request_fallback_total = 'moleculer.request.fallback.total'
	moleculer_request_bulkhead_inflight = 'moleculer.request.bulkhead.inflight'
	moleculer_request_bulkhead_queue_size = 'moleculer.request.bulkhead.queue.size'

	// --- MOLECULER EVENTS METRICS ---
	moleculer_event_bulkhead_inflight = 'moleculer.event.bulkhead.inflight'
	moleculer_event_bulkhead_queue_size = 'moleculer.event.bulkhead.queue.size'

	// --- MOLECULER REQUEST METRICS ---
	moleculer_request_retry_attempts_total = 'moleculer.request.retry.attempts.total'
	moleculer_request_timeout_total = 'moleculer.request.timeout.total'

	// --- MOLECULER CACHER METRICS ---
	moleculer_cacher_get_total = 'moleculer.cacher.get.total'
	moleculer_cacher_get_time = 'moleculer.cacher.get.time'
	moleculer_cacher_found_total = 'moleculer.cacher.found.total'
	moleculer_cacher_set_total = 'moleculer.cacher.set.total'
	moleculer_cacher_set_time = 'moleculer.cacher.set.time'
	moleculer_cacher_del_total = 'moleculer.cacher.del.total'
	moleculer_cacher_del_time = 'moleculer.cacher.del.time'
	moleculer_cacher_clean_total = 'moleculer.cacher.clean.total'
	moleculer_cacher_clean_time = 'moleculer.cacher.clean.time'
	moleculer_cacher_expired_total = 'moleculer.cacher.expired.total'

	// --- MOLECULER DISCOVERER METRICS ---
	moleculer_discoverer_redis_collect_total = 'moleculer.discoverer.redis.collect.total'
	moleculer_discoverer_redis_collect_time = 'moleculer.discoverer.redis.collect.time'
	moleculer_discoverer_etcd_collect_total = 'moleculer.discoverer.etcd.collect.total'
	moleculer_discoverer_etcd_collect_time = 'moleculer.discoverer.etcd.collect.time'

	// --- COMMON UNITS ---
	unit_bit = 'bit'
	unit_byte = 'byte'
	unit_kilobytes = 'kilobyte'
	unit_megabyte = 'megabyte'
	unit_gigabyte = 'gigabyte'
	unit_terrabyte = 'terrabyte'
	unit_petabyte = 'petabyte'
	unit_exobyte = 'exabyte'
	unit_nanoseconds = 'nanosecond'
	unit_microseconds = 'microsecond'
	unit_milliseconds = 'millisecond'
	unit_seconds = 'second'
	unit_minute = 'minute'
	unit_hour = 'hour'
	unit_day = 'day'
	unit_week = 'week'
	unit_month = 'month'
	unit_year = 'year'
	unit_handle = 'handle'
	unit_cpu = 'cpu'
	unit_ghz = 'GHz'
	unit_request = 'request'
	unit_connection = 'connection'
	unit_packet = 'packet'
	unit_message = 'message'
	unit_stream = 'stream'
	unit_event = 'event'
)
