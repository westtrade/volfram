module vanadium

// Поведенческие тесты для DiscovererBase (порт `src/registry/discoverers/base.js`).

fn discoverer_opts() DiscovererOpts {
	return DiscovererOpts{
		heartbeat_interval:  5
		heartbeat_timeout:   10
		clean_offline_nodes_timeout: 600
	}
}

// DiscoveryRecorder — общий приёмник для хуков.
// Захватывать `mut`-скаляры в замыкание нельзя (V копирует их по значению),
// поэтому хуки пишут в поля структуры через указатель.
struct DiscoveryRecorder {
mut:
	discovered   []string
	disconnected []string
	removed      []string
	hits         int
	sent         int
	payload      map[string]Dyn
}

fn test_opts_defaults_fill_clean_timeout() {
	opts := new_discoverer_opts(DiscovererOpts{})
	// В JS умолчание `cleanOfflineNodesTimeout` — 10 минут (600 с).
	assert opts.clean_offline_nodes_timeout == 600
	assert !opts.disable_heartbeat_checks
	assert !opts.disable_offline_node_removing

	explicit := new_discoverer_opts(DiscovererOpts{
		clean_offline_nodes_timeout: 30
	})
	assert explicit.clean_offline_nodes_timeout == 30
}

fn test_new_discoverer_has_empty_state() {
	d := new_discoverer_base(discoverer_opts())
	assert d.opts.heartbeat_interval == 5
	assert d.subscribers.len == 0
	assert d.warnings.len == 0
	assert d.local_node == unsafe { nil }
	assert !d.heartbeat_running
}

fn test_init_stores_registry_and_finds_local_node() {
	mut local := new_node('local-node')
	local.local = true
	mut remote := new_node('remote-node')

	mut d := new_discoverer_base(discoverer_opts())
	d.hooks.nodes = fn [local, remote] () []&Node {
		return [local, remote]
	}
	d.init(Dyn(42))

	// `init` запоминает реестр и находит локальный узел.
	registry := d.registry
	assert registry is int
	assert registry as int == 42
	assert d.local_node != unsafe { nil }
	assert d.local_node.id == 'local-node'
}

fn test_heartbeat_received_unknown_node_triggers_discover() {
	mut rec := &DiscoveryRecorder{}
	mut d := new_discoverer_base(discoverer_opts())
	d.hooks.nodes = fn () []&Node {
		return []&Node{}
	}
	d.hooks.discover_node = fn [mut rec] (node_id string) ! {
		rec.discovered << node_id
	}

	d.heartbeat_received('unknown', map[string]Dyn{})!

	assert rec.discovered == ['unknown']
}

fn test_heartbeat_received_updates_known_node() {
	mut n := new_node('remote-1')
	n.available = true
	mut d := new_discoverer_base(discoverer_opts())
	d.hooks.nodes = fn [n] () []&Node {
		return [n]
	}

	// Тот же seq и тот же instanceID — просто обновляем heartbeat-время.
	d.heartbeat_received('remote-1', {
		'seq':        Dyn(0)
		'instanceID': Dyn('')
		'cpu':        Dyn(7)
		'cpuSeq':     Dyn(2)
	})!

	assert n.cpu == 7
	assert n.cpu_seq == 2
	assert n.last_heartbeat_time > 0
}

fn test_heartbeat_received_rediscovers_on_seq_change() {
	mut n := new_node('remote-1')
	n.seq = 5
	n.available = true
	mut rec := &DiscoveryRecorder{}
	mut d := new_discoverer_base(discoverer_opts())
	d.hooks.nodes = fn [n] () []&Node {
		return [n]
	}
	d.hooks.discover_node = fn [mut rec] (node_id string) ! {
		rec.discovered << node_id
	}

	// seq в HEARTBEAT не совпал с локальным — нужен свежий INFO.
	d.heartbeat_received('remote-1', {
		'seq': Dyn(9)
	})!

	assert rec.discovered == ['remote-1']
	assert n.seq == 5 // сам узел не обновлялся, ждём INFO
}

fn test_heartbeat_received_rediscovers_offline_node() {
	mut n := new_node('remote-1')
	n.disconnected()
	mut rec := &DiscoveryRecorder{}
	mut d := new_discoverer_base(discoverer_opts())
	d.hooks.nodes = fn [n] () []&Node {
		return [n]
	}
	d.hooks.discover_node = fn [mut rec] (node_id string) ! {
		rec.discovered << node_id
	}

	// Узел был offline — он переподключился, запрашиваем INFO.
	d.heartbeat_received('remote-1', map[string]Dyn{})!
	assert rec.discovered == ['remote-1']
}

fn test_check_remote_nodes_disconnects_timed_out_node() {
	mut n := new_node('remote-1')
	n.available = true
	n.last_heartbeat_time = node_uptime() - 100 // давно не было heartbeat

	mut rec := &DiscoveryRecorder{}
	mut d := new_discoverer_base(discoverer_opts()) // heartbeat_timeout = 10 c
	d.hooks.nodes = fn [n] () []&Node {
		return [n]
	}
	d.hooks.disconnect_node = fn [mut rec] (node_id string, is_unexpected bool) bool {
		if is_unexpected {
			rec.disconnected << node_id
		}
		return true
	}

	d.check_remote_nodes()

	assert rec.disconnected == ['remote-1']
	assert d.warnings.len == 1
	assert d.warnings[0].contains("Heartbeat is not received from 'remote-1' node.")
}

fn test_check_remote_nodes_skips_local_and_fresh_nodes() {
	mut local := new_node('local')
	local.local = true
	local.last_heartbeat_time = node_uptime() - 100
	mut fresh := new_node('fresh')
	fresh.available = true

	mut d := new_discoverer_base(discoverer_opts())
	d.hooks.nodes = fn [local, fresh] () []&Node {
		return [local, fresh]
	}

	d.check_remote_nodes()

	// Ни локальный, ни свежий узел не считаются просроченными.
	assert d.warnings.len == 0
	assert fresh.available
}

fn test_check_remote_nodes_honours_disable_flag() {
	mut n := new_node('remote-1')
	n.last_heartbeat_time = node_uptime() - 100

	mut opts := discoverer_opts()
	opts.disable_heartbeat_checks = true
	mut d := new_discoverer_base(opts)
	d.hooks.nodes = fn [n] () []&Node {
		return [n]
	}

	d.check_remote_nodes()
	assert d.warnings.len == 0
}

fn test_check_remote_nodes_skips_without_timeout() {
	mut n := new_node('remote-1')
	n.last_heartbeat_time = node_uptime() - 100

	// heartbeatTimeout не задан — проверки не выполняются (в JS таймер не создаётся).
	mut d := new_discoverer_base(DiscovererOpts{
		heartbeat_interval: 5
	})
	d.hooks.nodes = fn [n] () []&Node {
		return [n]
	}

	d.check_remote_nodes()
	assert d.warnings.len == 0
	assert n.available
}

fn test_check_offline_nodes_removes_long_offline_node() {
	mut n := new_node('remote-1')
	n.available = false
	n.last_heartbeat_time = node_uptime() - 1000 // offline дольше 600 c

	mut rec := &DiscoveryRecorder{}
	mut d := new_discoverer_base(discoverer_opts())
	d.hooks.nodes = fn [n] () []&Node {
		return [n]
	}
	d.hooks.delete_node = fn [mut rec] (node_id string) bool {
		rec.removed << node_id
		return true
	}

	d.check_offline_nodes()

	assert rec.removed == ['remote-1']
	assert d.warnings.len == 1
	assert d.warnings[0].contains("Removing offline 'remote-1' node")
}

fn test_check_offline_nodes_keeps_recent_offline_node() {
	mut n := new_node('remote-1')
	n.available = false
	// Узел только что стал offline — удалять рано.
	n.last_heartbeat_time = node_uptime()

	mut rec := &DiscoveryRecorder{}
	mut d := new_discoverer_base(discoverer_opts())
	d.hooks.nodes = fn [n] () []&Node {
		return [n]
	}
	d.hooks.delete_node = fn [mut rec] (node_id string) bool {
		rec.removed << node_id
		return true
	}

	d.check_offline_nodes()
	assert rec.removed.len == 0
}

fn test_check_offline_nodes_honours_disable_flag() {
	mut n := new_node('remote-1')
	n.available = false
	n.last_heartbeat_time = node_uptime() - 1000

	mut opts := discoverer_opts()
	opts.disable_offline_node_removing = true
	mut d := new_discoverer_base(opts)
	d.hooks.nodes = fn [n] () []&Node {
		return [n]
	}

	d.check_offline_nodes()
	assert d.warnings.len == 0
}

fn test_event_subscribers_are_called() {
	mut rec := &DiscoveryRecorder{}
	mut d := new_discoverer_base(discoverer_opts())

	d.on('custom.event', fn [mut rec] () {
		rec.hits++
	})
	d.emit('custom.event')
	d.emit('custom.event')
	d.emit('other.event')

	assert rec.hits == 2
	assert d.subscribers['custom.event'].len == 1
}

fn test_transporter_events_toggle_heartbeat_timers() {
	mut d := new_discoverer_base(discoverer_opts())

	// Подключение транспорта запускает фоновый поток таймеров.
	d.emit('$transporter.connected')
	assert d.heartbeat_running

	// Отключение — останавливает его.
	d.emit('$transporter.disconnected')
	assert !d.heartbeat_running
}

fn test_disable_heartbeat_stops_timers() {
	mut d := new_discoverer_base(discoverer_opts())
	d.emit('$transporter.connected')
	assert d.heartbeat_running

	d.disable_heartbeat()
	assert d.opts.heartbeat_interval == 0
	assert !d.heartbeat_running
}

fn test_beat_updates_local_cpu_and_sends_heartbeat() {
	mut local := new_node('local')
	local.local = true
	mut rec := &DiscoveryRecorder{}
	mut d := new_discoverer_base(discoverer_opts())
	d.local_node = local
	d.hooks.get_cpu_usage = fn () f64 {
		return 55.7
	}
	d.hooks.send_heartbeat = fn [mut rec] (node &Node) ! {
		rec.sent++
	}

	d.beat()!

	assert local.cpu == 56
	assert local.cpu_seq == 1
	assert rec.sent == 1
}

fn test_send_heartbeat_without_local_node_is_noop() {
	mut rec := &DiscoveryRecorder{}
	mut d := new_discoverer_base(discoverer_opts())
	d.hooks.send_heartbeat = fn [mut rec] (node &Node) ! {
		rec.sent++
	}

	d.send_heartbeat()!
	// Локального узла ещё нет — отправлять нечего (в JS: `if (!this.transit) return`).
	assert rec.sent == 0
}

fn test_abstract_methods_return_not_implemented() {
	mut d := new_discoverer_base(discoverer_opts())

	// В JS абстрактные методы бросают `Error("Not implemented")`.
	d.discover_node('x') or {
		assert err.msg() == 'Not implemented'
		assert err.code() == 500
		return
	}
	assert false
}

fn test_process_remote_node_info_delegates_to_hook() {
	mut rec := &DiscoveryRecorder{}
	mut d := new_discoverer_base(discoverer_opts())
	d.hooks.process_node_info = fn [mut rec] (payload map[string]Dyn) ! {
		rec.payload = payload.clone()
	}

	d.process_remote_node_info('remote-1', {
		'id': Dyn('remote-1')
	})!

	assert rec.payload.len == 1
	id := rec.payload['id'] or { Dyn('') }
	assert id is string
	assert id as string == 'remote-1'
}

fn test_remote_node_disconnected_marks_node() {
	mut n := new_node('remote-1')
	n.available = true
	mut d := new_discoverer_base(discoverer_opts())
	d.hooks.nodes = fn [n] () []&Node {
		return [n]
	}

	d.remote_node_disconnected('remote-1', false)!
	assert !n.available
	assert n.offline_since > 0
}

// str — обязателен: без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn (взрыв памяти компилятора).
fn (x &DiscoveryRecorder) str() string {
	return 'DiscoveryRecorder'
}
