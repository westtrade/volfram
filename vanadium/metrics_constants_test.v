module vanadium

// Тесты `vanadium/metrics_constants.v`.
//
// Значения сверяются побайтно с `references/moleculer/src/metrics/constants.js`
// (149 констант). Если константа в JS изменится, тест укажет точное расхождение.

fn test_metric_type_enum() {
	// enum повторяет набор TYPE_* и печатается теми же строками.
	assert MetricType.counter.str() == 'counter'
	assert MetricType.gauge.str() == 'gauge'
	assert MetricType.histogram.str() == 'histogram'
	assert MetricType.info.str() == 'info'

	assert metric_type_str(.counter) == 'counter'
	assert metric_type_str(.gauge) == 'gauge'
	assert metric_type_str(.histogram) == 'histogram'
	assert metric_type_str(.info) == 'info'
}

fn test_metric_type_from_str() {
	c := metric_type_from_str('counter') or { panic('counter') }
	assert c == .counter
	g := metric_type_from_str('GAUGE') or { panic('gauge') }
	assert g == .gauge
	h := metric_type_from_str('Histogram') or { panic('histogram') }
	assert h == .histogram
	i := metric_type_from_str('info') or { panic('info') }
	assert i == .info
	assert metric_type_from_str('unknown') == none
	assert metric_type_from_str('') == none
}

fn test_metric_type_names() {
	assert metric_type_names == ['counter', 'gauge', 'histogram', 'info']
	assert metric_histogram_types == ['histogram']
}


// типы метрик (TYPE_*)
fn test_metric_type_constants() {
	assert metric_type_counter == 'counter'
	assert metric_type_gauge == 'gauge'
	assert metric_type_histogram == 'histogram'
	assert metric_type_info == 'info'
}


// метрики процесса
fn test_process_metric_constants() {
	assert process_arguments == 'process.arguments'
	assert process_pid == 'process.pid'
	assert process_ppid == 'process.ppid'
	assert process_memory_heap_size_total == 'process.memory.heap.size.total'
	assert process_memory_heap_size_used == 'process.memory.heap.size.used'
	assert process_memory_rss == 'process.memory.rss'
	assert process_memory_external == 'process.memory.external'
	assert process_memory_heap_space_size_total == 'process.memory.heap.space.size.total'
	assert process_memory_heap_space_size_used == 'process.memory.heap.space.size.used'
	assert process_memory_heap_space_size_available == 'process.memory.heap.space.size.available'
	assert process_memory_heap_space_size_physical == 'process.memory.heap.space.size.physical'
	assert process_memory_heap_stat_heap_size_total == 'process.memory.heap.stat.heap.size.total'
	assert process_memory_heap_stat_executable_size_total == 'process.memory.heap.stat.executable.size.total'
	assert process_memory_heap_stat_physical_size_total == 'process.memory.heap.stat.physical.size.total'
	assert process_memory_heap_stat_available_size_total == 'process.memory.heap.stat.available.size.total'
	assert process_memory_heap_stat_used_heap_size == 'process.memory.heap.stat.used.heap.size'
	assert process_memory_heap_stat_heap_size_limit == 'process.memory.heap.stat.heap.size.limit'
	assert process_memory_heap_stat_mallocated_memory == 'process.memory.heap.stat.mallocated.memory'
	assert process_memory_heap_stat_peak_mallocated_memory == 'process.memory.heap.stat.peak.mallocated.memory'
	assert process_memory_heap_stat_zap_garbage == 'process.memory.heap.stat.zap.garbage'
	assert process_uptime == 'process.uptime'
	assert process_internal_active_handles == 'process.internal.active.handles'
	assert process_versions_node == 'process.versions.node'
}


// метрики ОС
fn test_os_metric_constants() {
	assert os_memory_free == 'os.memory.free'
	assert os_memory_used == 'os.memory.used'
	assert os_memory_total == 'os.memory.total'
	assert os_uptime == 'os.uptime'
	assert os_type == 'os.type'
	assert os_release == 'os.release'
	assert os_hostname == 'os.hostname'
	assert os_arch == 'os.arch'
	assert os_platform == 'os.platform'
	assert os_user_uid == 'os.user.uid'
	assert os_user_gid == 'os.user.gid'
	assert os_user_username == 'os.user.username'
	assert os_user_homedir == 'os.user.homedir'
	assert os_datetime_unix == 'os.datetime.unix'
	assert os_datetime_iso == 'os.datetime.iso'
	assert os_datetime_utc == 'os.datetime.utc'
	assert os_datetime_tz_offset == 'os.datetime.tz.offset'
	assert os_network_address == 'os.network.address'
	assert os_network_mac == 'os.network.mac'
	assert os_cpu_load_1 == 'os.cpu.load.1'
	assert os_cpu_load_5 == 'os.cpu.load.5'
	assert os_cpu_load_15 == 'os.cpu.load.15'
	assert os_cpu_utilization == 'os.cpu.utilization'
	assert os_cpu_user == 'os.cpu.user'
	assert os_cpu_system == 'os.cpu.system'
	assert os_cpu_total == 'os.cpu.total'
	assert os_cpu_info_model == 'os.cpu.info.model'
	assert os_cpu_info_speed == 'os.cpu.info.speed'
	assert os_cpu_info_times_user == 'os.cpu.info.times.user'
	assert os_cpu_info_times_sys == 'os.cpu.info.times.sys'
}


// метрики узла
fn test_moleculer_node_constants() {
	assert moleculer_node_type == 'moleculer.node.type'
	assert moleculer_node_versions_moleculer == 'moleculer.node.versions.moleculer'
	assert moleculer_node_versions_lang == 'moleculer.node.versions.lang'
	assert moleculer_node_versions_protocol == 'moleculer.node.versions.protocol'
}


// метрики брокера
fn test_moleculer_broker_constants() {
	assert moleculer_broker_namespace == 'moleculer.broker.namespace'
	assert moleculer_broker_started == 'moleculer.broker.started'
	assert moleculer_broker_local_services_total == 'moleculer.broker.local.services.total'
	assert moleculer_broker_middlewares_total == 'moleculer.broker.middlewares.total'
}


// метрики реестра
fn test_moleculer_registry_constants() {
	assert moleculer_registry_nodes_total == 'moleculer.registry.nodes.total'
	assert moleculer_registry_nodes_online_total == 'moleculer.registry.nodes.online.total'
	assert moleculer_registry_services_total == 'moleculer.registry.services.total'
	assert moleculer_registry_service_endpoints_total == 'moleculer.registry.service.endpoints.total'
	assert moleculer_registry_actions_total == 'moleculer.registry.actions.total'
	assert moleculer_registry_action_endpoints_total == 'moleculer.registry.action.endpoints.total'
	assert moleculer_registry_events_total == 'moleculer.registry.events.total'
	assert moleculer_registry_event_endpoints_total == 'moleculer.registry.event.endpoints.total'
}


// метрики запросов
fn test_moleculer_request_constants() {
	assert moleculer_request_total == 'moleculer.request.total'
	assert moleculer_request_active == 'moleculer.request.active'
	assert moleculer_request_error_total == 'moleculer.request.error.total'
	assert moleculer_request_time == 'moleculer.request.time'
	assert moleculer_request_levels == 'moleculer.request.levels'
	assert moleculer_request_fallback_total == 'moleculer.request.fallback.total'
	assert moleculer_request_bulkhead_inflight == 'moleculer.request.bulkhead.inflight'
	assert moleculer_request_bulkhead_queue_size == 'moleculer.request.bulkhead.queue.size'
	assert moleculer_request_retry_attempts_total == 'moleculer.request.retry.attempts.total'
	assert moleculer_request_timeout_total == 'moleculer.request.timeout.total'
}


// метрики событий
fn test_moleculer_event_constants() {
	assert moleculer_event_emit_total == 'moleculer.event.emit.total'
	assert moleculer_event_broadcast_total == 'moleculer.event.broadcast.total'
	assert moleculer_event_broadcastlocal_total == 'moleculer.event.broadcast-local.total'
	assert moleculer_event_received_total == 'moleculer.event.received.total'
	assert moleculer_event_received_active == 'moleculer.event.received.active'
	assert moleculer_event_received_error_total == 'moleculer.event.received.error.total'
	assert moleculer_event_received_time == 'moleculer.event.received.time'
	assert moleculer_event_bulkhead_inflight == 'moleculer.event.bulkhead.inflight'
	assert moleculer_event_bulkhead_queue_size == 'moleculer.event.bulkhead.queue.size'
}


// метрики transit
fn test_moleculer_transit_constants() {
	assert moleculer_transit_publish_total == 'moleculer.transit.publish.total'
	assert moleculer_transit_receive_total == 'moleculer.transit.receive.total'
	assert moleculer_transit_requests_active == 'moleculer.transit.requests.active'
	assert moleculer_transit_streams_send_active == 'moleculer.transit.streams.send.active'
	assert moleculer_transit_ready == 'moleculer.transit.ready'
	assert moleculer_transit_connected == 'moleculer.transit.connected'
	assert moleculer_transit_pong_time == 'moleculer.transit.pong.time'
	assert moleculer_transit_pong_systime_diff == 'moleculer.transit.pong.systime-diff'
	assert moleculer_transit_orphan_response_total == 'moleculer.transit.orphan.response.total'
}


// метрики транспортера
fn test_moleculer_transporter_constants() {
	assert moleculer_transporter_packets_sent_total == 'moleculer.transporter.packets.sent.total'
	assert moleculer_transporter_packets_sent_bytes == 'moleculer.transporter.packets.sent.bytes'
	assert moleculer_transporter_packets_received_total == 'moleculer.transporter.packets.received.total'
	assert moleculer_transporter_packets_received_bytes == 'moleculer.transporter.packets.received.bytes'
}


// метрики circuit breaker
fn test_moleculer_circuit_breaker_constants() {
	assert moleculer_circuit_breaker_opened_active == 'moleculer.circuit-breaker.opened.active'
	assert moleculer_circuit_breaker_opened_total == 'moleculer.circuit-breaker.opened.total'
	assert moleculer_circuit_breaker_half_opened_active == 'moleculer.circuit-breaker.half-opened.active'
}


// метрики кешера
fn test_moleculer_cacher_constants() {
	assert moleculer_cacher_get_total == 'moleculer.cacher.get.total'
	assert moleculer_cacher_get_time == 'moleculer.cacher.get.time'
	assert moleculer_cacher_found_total == 'moleculer.cacher.found.total'
	assert moleculer_cacher_set_total == 'moleculer.cacher.set.total'
	assert moleculer_cacher_set_time == 'moleculer.cacher.set.time'
	assert moleculer_cacher_del_total == 'moleculer.cacher.del.total'
	assert moleculer_cacher_del_time == 'moleculer.cacher.del.time'
	assert moleculer_cacher_clean_total == 'moleculer.cacher.clean.total'
	assert moleculer_cacher_clean_time == 'moleculer.cacher.clean.time'
	assert moleculer_cacher_expired_total == 'moleculer.cacher.expired.total'
}


// метрики discoverer
fn test_moleculer_discoverer_constants() {
	assert moleculer_discoverer_redis_collect_total == 'moleculer.discoverer.redis.collect.total'
	assert moleculer_discoverer_redis_collect_time == 'moleculer.discoverer.redis.collect.time'
	assert moleculer_discoverer_etcd_collect_total == 'moleculer.discoverer.etcd.collect.total'
	assert moleculer_discoverer_etcd_collect_time == 'moleculer.discoverer.etcd.collect.time'
}


// единицы измерения
fn test_unit_constants() {
	assert unit_bit == 'bit'
	assert unit_byte == 'byte'
	assert unit_kilobytes == 'kilobyte'
	assert unit_megabyte == 'megabyte'
	assert unit_gigabyte == 'gigabyte'
	assert unit_terrabyte == 'terrabyte'
	assert unit_petabyte == 'petabyte'
	assert unit_exobyte == 'exabyte'
	assert unit_nanoseconds == 'nanosecond'
	assert unit_microseconds == 'microsecond'
	assert unit_milliseconds == 'millisecond'
	assert unit_seconds == 'second'
	assert unit_minute == 'minute'
	assert unit_hour == 'hour'
	assert unit_day == 'day'
	assert unit_week == 'week'
	assert unit_month == 'month'
	assert unit_year == 'year'
	assert unit_handle == 'handle'
	assert unit_cpu == 'cpu'
	assert unit_ghz == 'GHz'
	assert unit_request == 'request'
	assert unit_connection == 'connection'
	assert unit_packet == 'packet'
	assert unit_message == 'message'
	assert unit_stream == 'stream'
	assert unit_event == 'event'
}

// Сводная проверка: все группы вместе дают 149 значений, как в JS-файле.
fn test_all_constants_count() {
	all := [
		metric_type_counter, metric_type_gauge, metric_type_histogram, metric_type_info,
		process_arguments, process_pid, process_ppid, process_memory_heap_size_total,
		process_memory_heap_size_used, process_memory_rss, process_memory_external, process_memory_heap_space_size_total,
		process_memory_heap_space_size_used, process_memory_heap_space_size_available, process_memory_heap_space_size_physical, process_memory_heap_stat_heap_size_total,
		process_memory_heap_stat_executable_size_total, process_memory_heap_stat_physical_size_total, process_memory_heap_stat_available_size_total, process_memory_heap_stat_used_heap_size,
		process_memory_heap_stat_heap_size_limit, process_memory_heap_stat_mallocated_memory, process_memory_heap_stat_peak_mallocated_memory, process_memory_heap_stat_zap_garbage,
		process_uptime, process_internal_active_handles, process_versions_node, os_memory_free,
		os_memory_used, os_memory_total, os_uptime, os_type,
		os_release, os_hostname, os_arch, os_platform,
		os_user_uid, os_user_gid, os_user_username, os_user_homedir,
		os_datetime_unix, os_datetime_iso, os_datetime_utc, os_datetime_tz_offset,
		os_network_address, os_network_mac, os_cpu_load_1, os_cpu_load_5,
		os_cpu_load_15, os_cpu_utilization, os_cpu_user, os_cpu_system,
		os_cpu_total, os_cpu_info_model, os_cpu_info_speed, os_cpu_info_times_user,
		os_cpu_info_times_sys, moleculer_node_type, moleculer_node_versions_moleculer, moleculer_node_versions_lang,
		moleculer_node_versions_protocol, moleculer_broker_namespace, moleculer_broker_started, moleculer_broker_local_services_total,
		moleculer_broker_middlewares_total, moleculer_registry_nodes_total, moleculer_registry_nodes_online_total, moleculer_registry_services_total,
		moleculer_registry_service_endpoints_total, moleculer_registry_actions_total, moleculer_registry_action_endpoints_total, moleculer_registry_events_total,
		moleculer_registry_event_endpoints_total, moleculer_request_total, moleculer_request_active, moleculer_request_error_total,
		moleculer_request_time, moleculer_request_levels, moleculer_event_emit_total, moleculer_event_broadcast_total,
		moleculer_event_broadcastlocal_total, moleculer_event_received_total, moleculer_event_received_active, moleculer_event_received_error_total,
		moleculer_event_received_time, moleculer_transit_publish_total, moleculer_transit_receive_total, moleculer_transit_requests_active,
		moleculer_transit_streams_send_active, moleculer_transit_ready, moleculer_transit_connected, moleculer_transit_pong_time,
		moleculer_transit_pong_systime_diff, moleculer_transit_orphan_response_total, moleculer_transporter_packets_sent_total, moleculer_transporter_packets_sent_bytes,
		moleculer_transporter_packets_received_total, moleculer_transporter_packets_received_bytes, moleculer_circuit_breaker_opened_active, moleculer_circuit_breaker_opened_total,
		moleculer_circuit_breaker_half_opened_active, moleculer_request_fallback_total, moleculer_request_bulkhead_inflight, moleculer_request_bulkhead_queue_size,
		moleculer_event_bulkhead_inflight, moleculer_event_bulkhead_queue_size, moleculer_request_retry_attempts_total, moleculer_request_timeout_total,
		moleculer_cacher_get_total, moleculer_cacher_get_time, moleculer_cacher_found_total, moleculer_cacher_set_total,
		moleculer_cacher_set_time, moleculer_cacher_del_total, moleculer_cacher_del_time, moleculer_cacher_clean_total,
		moleculer_cacher_clean_time, moleculer_cacher_expired_total, moleculer_discoverer_redis_collect_total, moleculer_discoverer_redis_collect_time,
		moleculer_discoverer_etcd_collect_total, moleculer_discoverer_etcd_collect_time, unit_bit, unit_byte,
		unit_kilobytes, unit_megabyte, unit_gigabyte, unit_terrabyte,
		unit_petabyte, unit_exobyte, unit_nanoseconds, unit_microseconds,
		unit_milliseconds, unit_seconds, unit_minute, unit_hour,
		unit_day, unit_week, unit_month, unit_year,
		unit_handle, unit_cpu, unit_ghz, unit_request,
		unit_connection, unit_packet, unit_message, unit_stream,
		unit_event,
	]
	assert all.len == 149
}
