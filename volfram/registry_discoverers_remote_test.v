module volfram

// Сценарии удалённого обнаружения без внешних Redis/etcd3: клиенты подменены
// небольшими in-memory реализациями тех же швов, что используются в JS-спеках.

struct ParityRedisDiscovererClient {
mut:
	values      map[string][]u8
	expires     map[string]i64
	deleted     [][]string
	key_calls   []string
	mget_calls  [][]string
	quit_calls  int
}

fn (mut c ParityRedisDiscovererClient) get(key string) ![]u8 {
	return c.values[key] or { []u8{} }
}

fn (mut c ParityRedisDiscovererClient) setex(key string, seconds i64, value []u8) ! {
	c.values[key] = value.clone()
	c.expires[key] = seconds
}

fn (mut c ParityRedisDiscovererClient) del(keys []string) !int {
	c.deleted << keys.clone()
	mut n := 0
	for key in keys {
		if key in c.values {
			c.values.delete(key)
			c.expires.delete(key)
			n++
		}
	}
	return n
}

fn (mut c ParityRedisDiscovererClient) expire(key string, seconds i64) !bool {
	c.expires[key] = seconds
	return key in c.values
}

fn (mut c ParityRedisDiscovererClient) keys(pattern string) ![]string {
	c.key_calls << pattern
	mut out := []string{}
	for key, _ in c.values {
		if parity_discoverer_match(key, pattern) {
			out << key
		}
	}
	return out
}

fn (mut c ParityRedisDiscovererClient) mget(keys []string) ![][]u8 {
	c.mget_calls << keys.clone()
	mut out := [][]u8{}
	for key in keys {
		out << (c.values[key] or { []u8{} })
	}
	return out
}

fn (mut c ParityRedisDiscovererClient) quit() ! {
	c.quit_calls++
}

fn parity_discoverer_match(value string, pattern string) bool {
	if pattern == '*' {
		return true
	}
	if pattern.ends_with('*') {
		return value.starts_with(pattern[..pattern.len - 1])
	}
	return value == pattern
}

struct ParityEtcdLease {
mut:
	owner    &ParityEtcdClient = unsafe { nil }
	id_value i64
	grants   int
	revokes  int
	releases int
	puts     map[string][]u8
	put_keys []string
}

fn (mut l ParityEtcdLease) id() i64 {
	return l.id_value
}

fn (mut l ParityEtcdLease) grant() !i64 {
	l.grants++
	return l.id_value
}

fn (mut l ParityEtcdLease) put(key string, value []u8) ! {
	l.puts[key] = value.clone()
	l.put_keys << key
	if l.owner != unsafe { nil } {
		l.owner.values[key] = value.clone()
	}
}

fn (mut l ParityEtcdLease) revoke() ! {
	l.revokes++
}

fn (mut l ParityEtcdLease) release() ! {
	l.releases++
}

struct ParityEtcdClient {
mut:
	values     map[string][]u8
	leases     []&ParityEtcdLease
	lease_ttls []i64
	deleted    []string
	prefixes   []string
	close_calls int
}

fn (mut c ParityEtcdClient) get(key string) ![]u8 {
	return c.values[key] or { []u8{} }
}

fn (mut c ParityEtcdClient) set(key string, value []u8, lease_id ?i64) ! {
	c.values[key] = value.clone()
}

fn (mut c ParityEtcdClient) del(key string) !int {
	c.deleted << key
	existed := key in c.values
	c.values.delete(key)
	return if existed { 1 } else { 0 }
}

fn (mut c ParityEtcdClient) del_prefix(prefix string) !int {
	c.prefixes << prefix
	mut n := 0
	for key, _ in c.values {
		if key.starts_with(prefix) {
			c.values.delete(key)
			n++
		}
	}
	return n
}

fn (mut c ParityEtcdClient) keys(prefix string) ![]string {
	c.prefixes << prefix
	mut out := []string{}
	for key, _ in c.values {
		if key.starts_with(prefix) {
			out << key
		}
	}
	return out
}

fn (mut c ParityEtcdClient) get_prefix(prefix string) !map[string][]u8 {
	c.prefixes << prefix
	mut out := map[string][]u8{}
	for key, value in c.values {
		if key.starts_with(prefix) {
			out[key] = value.clone()
		}
	}
	return out
}

fn (mut c ParityEtcdClient) lease(ttl i64) !EtcdLease {
	mut lease := &ParityEtcdLease{owner: c, id_value: i64(c.leases.len + 1)}
	c.leases << lease
	c.lease_ttls << ttl
	return EtcdLease(lease)
}

fn (mut c ParityEtcdClient) close() ! {
	c.close_calls++
}

struct ParityDiscovererRecorder {
mut:
	disconnected []string
	received     []map[string]Dyn
	balanced     int
}

fn parity_discoverer_local_node() &Node {
	mut node := new_node('node-99')
	node.local = true
	node.seq = 1
	return node
}

fn parity_discoverer_host() DiscovererHost {
	return DiscovererHost{
		node_id:          'node-99'
		instance_id:      '12345678-90'
		protocol_version: 5
		get_local_node_info: fn () map[string]Dyn {
			return {'a': Dyn(5)}
		}
	}
}

fn parity_redis_discoverer() (&RedisDiscoverer, &ParityRedisDiscovererClient) {
	mut client := &ParityRedisDiscovererClient{}
	mut d := new_redis_discoverer(RedisDiscovererOpts{
		discoverer: DiscovererOpts{heartbeat_interval: 0}
	})
	d.client = RedisDiscovererClient(client)
	d.host = parity_discoverer_host()
	d.local_node = parity_discoverer_local_node()
	d.init(Dyn(0))
	return d, client
}

fn parity_etcd_discoverer() (&Etcd3Discoverer, &ParityEtcdClient) {
	mut client := &ParityEtcdClient{}
	mut d := new_etcd3_discoverer(Etcd3DiscovererOpts{
		discoverer: DiscovererOpts{heartbeat_interval: 0}
	})
	d.client = EtcdClient(client)
	d.host = parity_discoverer_host()
	d.local_node = parity_discoverer_local_node()
	d.init(Dyn(0))
	return d, client
}

// case: unit/registry/discoverers/redis.spec.js#02-test-constructor-with-opts
fn test_parity_redis_constructor_opts() {
	d := new_redis_discoverer(RedisDiscovererOpts{full_check: 0, scan_length: 255, monitor: true, redis: 'localhost:6379'})
	assert d.redis_opts.full_check == 0
	assert d.redis_opts.scan_length == 255
	assert d.redis_opts.monitor
	assert d.redis_opts.redis == 'localhost:6379'
}

// case: unit/registry/discoverers/redis.spec.js#18-should-handle-empty-list
fn test_parity_redis_empty_list() {
	mut d, client := parity_redis_discoverer()
	d.idx = 0
	mut calls := 0
	d.hooks.nodes = fn () []&Node { return []&Node{} }
	d.collect_online_nodes() or { assert false; return }
	assert calls == 0
	assert client.mget_calls.len == 0
	assert d.idx == 0
}

// case: unit/registry/discoverers/redis.spec.js#19-should-disconnect-previous-nodes
fn test_parity_redis_disconnect_previous_nodes() {
	mut d, mut client := parity_redis_discoverer()
	mut node1 := new_node('node-1')
	mut node2 := new_node('node-2')
	mut node3 := new_node('node-3')
	mut local := new_node('node-99')
	d.hooks.nodes = fn [node1, node2, node3, local] () []&Node { return [node1, node2, node3, local] }
	mut rec := &ParityDiscovererRecorder{}
	d.hooks.disconnect_node = fn [mut rec] (id string, unexpected bool) bool {
		assert unexpected
		rec.disconnected << id
		return true
	}
	client.values['MOL-DSCVR-BEAT:node-1|a|1'] = []u8{}
	client.values['MOL-DSCVR-BEAT:node-3|a|1'] = []u8{}
	d.collect_online_nodes() or { assert false; return }
	assert rec.disconnected == ['node-2']
}

// case: unit/registry/discoverers/redis.spec.js#23-should-call-processremotenodeinfo-if-data-received
fn test_parity_redis_info_received() {
	mut d, mut client := parity_redis_discoverer()
	mut rec := &ParityDiscovererRecorder{}
	d.hooks.process_node_info = fn [mut rec] (payload map[string]Dyn) ! {
		rec.received << payload.clone()
	}
	client.values['MOL-DSCVR-INFO:node-1'] = '{"sender":"node-1","a":5}'.bytes()
	d.discover_node('node-1') or { assert false; return }
	assert rec.received.len == 1
	assert as_string(rec.received[0]['sender'] or { Dyn('') }) == 'node-1'
	assert as_int(rec.received[0]['a'] or { Dyn(0) }) == 5
}

// case: unit/registry/discoverers/redis.spec.js#24-should-handle-if-data-is-invalid
fn test_parity_redis_invalid_info() {
	mut d, mut client := parity_redis_discoverer()
	client.values['MOL-DSCVR-INFO:node-1'] = 'not-json'.bytes()
	d.discover_node('node-1') or { assert false; return }
	assert d.warnings.len > 0
	assert d.warnings[d.warnings.len - 1].contains('Unable to parse INFO packet')
}

// case: unit/registry/discoverers/redis.spec.js#27-should-send-info-call-recreateinfoupdatetimer-beat
fn test_parity_redis_send_info_and_beat() {
	mut d, mut client := parity_redis_discoverer()
	d.send_local_node_info('') or { assert false; return }
	assert d.last_info_seq == 1
	assert d.next_info_update_ms > 0
	assert 'MOL-DSCVR-INFO:node-99' in client.values
	assert client.key_calls.len > 0
}

// case: unit/registry/discoverers/redis.spec.js#28-should-send-info-call-recreateinfoupdatetimer-not-beat
fn test_parity_redis_send_targeted_info_without_beat() {
	mut d, mut client := parity_redis_discoverer()
	d.send_local_node_info('node-2') or { assert false; return }
	assert d.last_info_seq == 1
	assert d.next_info_update_ms > 0
	assert 'MOL-DSCVR-INFO:node-99' in client.values
	assert client.key_calls.len == 0
}

// case: unit/registry/discoverers/redis.spec.js#29-should-send-info-call-recreateinfoupdatetimer-beat-call-make
fn test_parity_redis_send_info_balanced_subscriptions() {
	mut d, mut client := parity_redis_discoverer()
	d.host.disable_balancer = true
	d.send_local_node_info('') or { assert false; return }
	assert client.deleted.len > 0
	assert client.deleted[0].len == 1
	assert client.deleted[0][0].starts_with('MOL-DSCVR-BEAT:node-99|12345678|0')
}

// case: unit/registry/discoverers/redis.spec.js#33-should-collect-keys-call-del-with-keys
fn test_parity_redis_scan_clean() {
	mut d, mut client := parity_redis_discoverer()
	client.values['key1'] = []u8{}
	client.values['key2'] = []u8{}
	d.scan_clean('*') or { assert false; return }
	assert client.deleted.len == 1
	assert client.deleted[0].len == 2
}

// case: unit/registry/discoverers/etcd3.spec.js#02-test-constructor-with-opts
fn test_parity_etcd_constructor_opts() {
	d := new_etcd3_discoverer(Etcd3DiscovererOpts{full_check: 0, hosts: ['localhost:2379', 'localhost:2380']})
	assert d.etcd_opts.full_check == 0
	assert d.etcd_opts.hosts == ['localhost:2379', 'localhost:2380']
}

// case: unit/registry/discoverers/etcd3.spec.js#12-should-handle-empty-list
fn test_parity_etcd_empty_list() {
	mut d, client := parity_etcd_discoverer()
	d.collect_online_nodes() or { assert false; return }
	assert client.prefixes.len > 0
	assert client.prefixes[0].contains('/beats/')
}

// case: unit/registry/discoverers/etcd3.spec.js#13-should-disconnect-previous-nodes
fn test_parity_etcd_disconnect_previous_nodes() {
	mut d, mut client := parity_etcd_discoverer()
	mut node1 := new_node('node-1')
	mut node2 := new_node('node-2')
	mut local := new_node('node-99')
	d.hooks.nodes = fn [node1, node2, local] () []&Node { return [node1, node2, local] }
	mut rec := &ParityDiscovererRecorder{}
	d.hooks.disconnect_node = fn [mut rec] (id string, unexpected bool) bool {
		assert unexpected
		rec.disconnected << id
		return true
	}
	client.values['moleculer/discovery/beats/node-1/a/1'] = []u8{}
	d.collect_online_nodes() or { assert false; return }
	assert rec.disconnected == ['node-2']
}

// case: unit/registry/discoverers/etcd3.spec.js#16-should-call-processremotenodeinfo-if-data-received
fn test_parity_etcd_info_received() {
	mut d, mut client := parity_etcd_discoverer()
	mut rec := &ParityDiscovererRecorder{}
	d.hooks.process_node_info = fn [mut rec] (payload map[string]Dyn) ! {
		rec.received << payload.clone()
	}
	client.values['moleculer/discovery/info/node-1'] = '{"sender":"node-1","a":5}'.bytes()
	d.discover_node('node-1') or { assert false; return }
	assert rec.received.len == 1
	assert as_string(rec.received[0]['sender'] or { Dyn('') }) == 'node-1'
	assert as_int(rec.received[0]['a'] or { Dyn(0) }) == 5
}

// case: unit/registry/discoverers/etcd3.spec.js#17-should-handle-if-data-is-invalid
fn test_parity_etcd_invalid_info() {
	mut d, mut client := parity_etcd_discoverer()
	client.values['moleculer/discovery/info/node-1'] = 'not-json'.bytes()
	d.discover_node('node-1') or { assert false; return }
	assert d.warnings.len > 0
	assert d.warnings[d.warnings.len - 1].contains('Unable to parse INFO packet')
}

// case: unit/registry/discoverers/etcd3.spec.js#20-should-send-info-call-recreateinfoupdatetimer-beat
fn test_parity_etcd_send_info_and_beat() {
	mut d, mut client := parity_etcd_discoverer()
	d.send_local_node_info('') or { assert false; return }
	assert d.last_info_seq == 1
	assert d.lease_info != none
	assert client.lease_ttls.len >= 1
	assert client.lease_ttls[0] == 60
	assert client.values['moleculer/discovery/info/node-99'].len > 0
}

// case: unit/registry/discoverers/etcd3.spec.js#21-should-send-info-call-recreateinfoupdatetimer-not-beat
fn test_parity_etcd_send_targeted_info_without_beat() {
	mut d, mut client := parity_etcd_discoverer()
	d.send_local_node_info('node-2') or { assert false; return }
	assert d.last_info_seq == 1
	assert client.values['moleculer/discovery/info/node-99'].len > 0
	assert client.lease_ttls == [i64(60)]
}

// case: unit/registry/discoverers/etcd3.spec.js#22-should-recreate-lease-if-seq-is-same
fn test_parity_etcd_recreate_info_lease() {
	mut d, mut client := parity_etcd_discoverer()
	d.send_local_node_info('node-2') or { assert false; return }
	old_info := d.lease_info or { assert false; return }
	d.local_node.seq = 2
	d.send_local_node_info('node-2') or { assert false; return }
	new_info := d.lease_info or { assert false; return }
	assert new_info.id() != old_info.id()
	assert client.leases[0].revokes == 1
	assert client.lease_ttls == [i64(60), i64(60)]
}

// case: unit/registry/discoverers/etcd3.spec.js#23-should-recreate-lease-if-seq-is-same-call-makebalancedsubscr
fn test_parity_etcd_recreate_lease_balanced_subscriptions() {
	mut d, mut client := parity_etcd_discoverer()
	mut rec := &ParityDiscovererRecorder{}
	d.host.disable_balancer = true
	d.host.make_balanced_subscriptions = fn [mut rec] () ! {
		rec.balanced++
	}
	d.send_local_node_info('node-2') or { assert false; return }
	// Создаём предыдущий heartbeat lease, чтобы смена seq прошла путь очистки.
	d.send_heartbeat() or { assert false; return }
	d.local_node.seq = 2
	d.send_local_node_info('') or { assert false; return }
	assert rec.balanced == 1
	assert client.leases[0].revokes == 1
	assert client.prefixes.len > 0
	assert client.deleted.len > 0
	assert client.deleted[client.deleted.len - 1] == 'moleculer/discovery/beats/node-99/12345678/1'
}
