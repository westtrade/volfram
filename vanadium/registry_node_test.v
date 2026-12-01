module vanadium

// Поведенческие тесты для Node (порт `src/registry/node.js`).

fn test_new_node_defaults() {
	n := new_node('node-1')

	assert n.id == 'node-1'
	assert n.available
	assert !n.local
	assert n.seq == 0
	assert n.cpu == 0
	assert n.cpu_seq == 0
	assert n.instance_id == ''
	assert n.offline_since == 0
	assert n.last_heartbeat_time > 0
	assert n.services.len == 0
	assert n.ip_list.len == 0
	assert n.config.len == 0
	assert n.client.len == 0
}

fn node_info_payload(seq int, instance string) map[string]Dyn {
	return {
		'instanceID': Dyn(instance)
		'seq':        Dyn(seq)
		'hostname':   Dyn('host-1')
		'port':       Dyn(1883)
		'ipList':     Dyn(['10.0.0.1', '10.0.0.2'])
		'metadata':   Dyn(map[string]Dyn{'region': Dyn('eu')})
		'client':     Dyn(map[string]Dyn{'type': Dyn('nodejs')})
		'config':     Dyn(map[string]Dyn{'heartbeatInterval': Dyn(10)})
		'services':   Dyn([map[string]Dyn{'name': Dyn('users')}])
	}
}

fn test_update_applies_info_fields() {
	mut n := new_node('node-1')

	changed := n.update(node_info_payload(2, 'instance-1'), false)
	assert changed
	assert n.seq == 2
	assert n.instance_id == 'instance-1'
	assert n.hostname == 'host-1'
	assert n.port == 1883
	assert n.ip_list == ['10.0.0.1', '10.0.0.2']
	assert n.services.len == 1
	service_name := n.services[0]['name'] or { Dyn(0) }
	assert service_name is string
	assert service_name as string == 'users'
	assert n.raw_info.len > 0

	region := n.metadata['region'] or { Dyn(0) }
	assert region is string
	assert region as string == 'eu'
}

fn test_update_returns_false_without_changes() {
	mut n := new_node('node-1')
	assert n.update(node_info_payload(2, 'instance-1'), false)
	// Тот же seq и тот же instanceID — реестру перестраивать нечего.
	assert !n.update(node_info_payload(2, 'instance-1'), false)
}

fn test_update_reconnected_and_new_instance_force_true() {
	mut n := new_node('node-1')
	assert n.update(node_info_payload(2, 'instance-1'), false)

	// Переподключение узла — всегда изменение, даже при том же seq.
	assert n.update(node_info_payload(2, 'instance-1'), true)

	// Смена instanceID при том же seq — тоже изменение.
	assert n.update(node_info_payload(2, 'instance-2'), false)
	assert n.instance_id == 'instance-2'

	// Отсутствие instanceID в пакете в JS трактуется как смена (undefined !== null).
	assert n.update({'seq': Dyn(2)}, false)
	assert n.instance_id == ''
}

fn test_update_local_info_rounds_and_counts_changes() {
	mut n := new_node('node-1')

	n.update_local_info(fn () f64 {
		return 42.6
	})
	assert n.cpu == 43
	assert n.cpu_seq == 1

	// То же значение (после округления) — счётчик не растёт.
	n.update_local_info(fn () f64 {
		return 42.6
	})
	assert n.cpu == 43
	assert n.cpu_seq == 1

	n.update_local_info(fn () f64 {
		return 10.2
	})
	assert n.cpu == 10
	assert n.cpu_seq == 2
}

fn test_heartbeat_restores_available_node() {
	mut n := new_node('node-1')
	n.disconnected()
	assert !n.available
	assert n.offline_since > 0

	n.heartbeat({
		'cpu':    Dyn(12)
		'cpuSeq': Dyn(3)
	})
	assert n.available
	assert n.offline_since == 0
	assert n.cpu == 12
	assert n.cpu_seq == 3
	assert n.last_heartbeat_time > 0
}

fn test_heartbeat_without_cpu_keeps_cpu() {
	mut n := new_node('node-1')
	n.heartbeat({
		'cpu':    Dyn(30)
		'cpuSeq': Dyn(2)
	})
	// HEARTBEAT без поля cpu не должен обнулять измеренное значение.
	n.heartbeat(map[string]Dyn{})
	assert n.cpu == 30
	assert n.cpu_seq == 2
}

fn test_disconnected_bumps_seq_once() {
	mut n := new_node('node-1')
	seq_before := n.seq

	n.disconnected()
	assert !n.available
	assert n.offline_since > 0
	assert n.seq == seq_before + 1

	// Повторное отключение уже offline-узла seq не меняет.
	seq_offline := n.seq
	n.disconnected()
	assert n.seq == seq_offline
}

fn test_connect_marks_available() {
	mut n := new_node('node-1')
	n.disconnected()
	n.connect()
	assert n.available
	assert n.offline_since == 0
}

fn test_update_accepts_i64_and_f64_numbers() {
	// Пакеты приходят из JSON: числа могут быть i64/f64, не только int.
	mut n := new_node('node-1')
	n.update({
		'port': Dyn(i64(8123))
		'seq':  Dyn(i64(7))
		'cpu':  Dyn(12.7)
	}, false)

	assert n.port == 8123
	assert n.seq == 7

	n.heartbeat({
		'cpu': Dyn(12.7)
	})
	assert n.cpu == 12
}

fn test_update_keeps_raw_info_copy() {
	mut n := new_node('node-1')
	mut payload := map[string]Dyn{}
	payload['seq'] = Dyn(1)
	payload['hostname'] = Dyn('host-1')
	n.update(payload, false)

	// `rawInfo` хранит копию: последующие изменения пакета на нём не сказываются.
	payload['hostname'] = Dyn('host-2')
	assert str_field(n.raw_info, 'hostname') == 'host-1'
	assert n.hostname == 'host-1'
}
