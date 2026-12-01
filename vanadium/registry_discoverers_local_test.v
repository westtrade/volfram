module vanadium

// Тесты порта `src/registry/discoverers/local.js`.
// Транспорт в V ещё не портирован, поэтому его роль играют хуки
// `discover_node_fn`/`discover_nodes_fn`/`send_node_info_fn` и т.д.

@[heap]
struct DiscovererCalls {
mut:
	log []string
}

fn calls_join(calls &DiscovererCalls) string {
	return calls.log.join('|')
}

fn test_init_finds_local_node() {
	mut local := new_node('node-local')
	local.local = true
	mut d := new_local_discoverer(DiscovererOpts{})
	d.hooks.nodes = fn [local] () []&Node {
		return [local]
	}

	d.init(Dyn(0))

	// JS: super.init(registry) → registry.nodes.localNode.
	assert d.local_node != unsafe { nil }
	assert d.local_node.id == 'node-local'
}

fn test_no_transit_methods_are_noop() {
	mut d := new_local_discoverer(DiscovererOpts{})

	// JS: `if (!this.transit) return Promise.resolve();`
	assert !d.has_transit()
	d.discover_node('node-1')!
	d.discover_all_nodes()!
	d.send_local_node_info('')!
	d.send_local_node_info('node-2')!
}

fn test_discover_node_uses_transit() {
	mut rec := &DiscovererCalls{}
	mut d := new_local_discoverer(DiscovererOpts{})
	d.discover_node_fn = fn [mut rec] (node_id string) ! {
		rec.log << 'discover_node:${node_id}'
	}
	assert d.has_transit()

	d.discover_node('node-1')!

	assert calls_join(rec) == 'discover_node:node-1'
}

fn test_discover_all_nodes_uses_transit() {
	mut rec := &DiscovererCalls{}
	mut d := new_local_discoverer(DiscovererOpts{})
	d.discover_nodes_fn = fn [mut rec] () ! {
		rec.log << 'discover_nodes'
	}

	d.discover_all_nodes()!

	assert calls_join(rec) == 'discover_nodes'
}

fn test_send_local_node_info_passes_info() {
	mut rec := &DiscovererCalls{}
	mut d := new_local_discoverer(DiscovererOpts{})
	d.get_local_node_info_fn = fn [mut rec] () map[string]Dyn {
		rec.log << 'get_info'
		return {
			'id': Dyn('node-1')
		}
	}
	d.send_node_info_fn = fn [mut rec] (info map[string]Dyn, node_id string) ! {
		info_id := as_string(info['id'] or { Dyn('') })
		rec.log << 'send_info:${info_id}:${node_id}'
	}

	// JS: sendLocalNodeInfo(nodeID) → broker.getLocalNodeInfo(), затем sendNodeInfo.
	d.send_local_node_info('node-3')!

	assert calls_join(rec) == 'get_info|send_info:node-1:node-3'
}

fn test_send_local_node_info_makes_balanced_subscriptions() {
	mut rec := &DiscovererCalls{}
	mut d := new_local_discoverer(DiscovererOpts{})
	d.disable_balancer = true
	d.get_local_node_info_fn = fn [mut rec] () map[string]Dyn {
		return {
			'id': Dyn('node-1')
		}
	}
	d.make_balanced_subscriptions_fn = fn [mut rec] () ! {
		rec.log << 'balanced'
	}
	d.send_node_info_fn = fn [mut rec] (info map[string]Dyn, node_id string) ! {
		rec.log << 'send_info:${node_id}'
	}

	// JS: `!nodeID && broker.options.disableBalancer` → сначала балансировка.
	d.send_local_node_info('')!

	assert calls_join(rec) == 'balanced|send_info:'
}

fn test_heartbeat_received_uses_local_discover_node() {
	mut rec := &DiscovererCalls{}
	mut d := new_local_discoverer(DiscovererOpts{})
	d.discover_node_fn = fn [mut rec] (node_id string) ! {
		rec.log << 'discover_node:${node_id}'
	}

	// Неизвестный узел: унаследованный heartbeat_received должен вызвать
	// переопределённый discover_node (в JS — динамическая диспетчеризация).
	d.heartbeat_received('remote-1', map[string]Dyn{})!

	assert calls_join(rec) == 'discover_node:remote-1'
}

fn test_send_heartbeat_and_beat_use_transit() {
	mut rec := &DiscovererCalls{}
	mut d := new_local_discoverer(DiscovererOpts{})
	mut local := new_node('node-local')
	local.local = true
	d.local_node = local
	d.hooks.get_cpu_usage = fn [mut rec] () f64 {
		rec.log << 'cpu'
		return 12.5
	}
	d.hooks.send_heartbeat = fn [mut rec] (node &Node) ! {
		rec.log << 'send_heartbeat:${node.id}'
	}

	d.send_heartbeat()!
	assert calls_join(rec) == 'send_heartbeat:node-local'

	// beat: сначала обновить CPU, потом отправить heartbeat.
	d.beat()!
	assert calls_join(rec) == 'send_heartbeat:node-local|cpu|send_heartbeat:node-local'
}

fn test_on_emit_local_events() {
	mut d := new_local_discoverer(DiscovererOpts{})
	d.on('custom.event', fn () {})
	d.on('custom.event', fn () {})

	// Обработчики хранятся в базовом типе; emit не падает и не теряет их.
	assert d.subscribers['custom.event'].len == 2
	d.emit('custom.event')
}
