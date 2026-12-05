module volfram

import net

// Тесты порта `references/moleculer/src/transporters/tcp/udp-broadcaster.js`
// (volfram/transporters_tcp_udp_broadcaster.v).
//
// Запуск (v test сломан):
//   mkdir -p .tmp/build &&
//   v -o .tmp/build/transporters_tcp_udp_broadcaster_test volfram/transporters_tcp_udp_broadcaster_test.v &&
//   ./.tmp/build/transporters_tcp_udp_broadcaster_test

// UdpTestListener — слушатель события 'message'.
struct UdpTestListener {
mut:
	nodes []UdpDiscoveredNode
}

fn (mut l UdpTestListener) on_message(node_id string, address string, port int) {
	l.nodes << UdpDiscoveredNode{
		node_id: node_id
		address: address
		port:    port
	}
}

// udp_test_free_port — свободный UDP-порт на 127.0.0.1.
fn udp_test_free_port() !int {
	mut conn := net.listen_udp('127.0.0.1:0')!
	// `sock.l` хранит адрес из аргумента (порт 0), реальный порт — в getsockname.
	addr := net.addr_from_socket_handle(conn.sock.handle)
	port := int(addr.port()!)
	conn.close()!
	return port
}

// udp_test_broadcaster — вещатель в broadcast-режиме на своём порту.
fn udp_test_broadcaster(udp_port int, tcp_port int, node_id string) &UdpBroadcaster {
	mut opts := new_udp_broadcaster_opts()
	opts.udp_multicast = '' // broadcast, а не multicast
	opts.udp_broadcast = Dyn('127.0.0.1')
	opts.udp_port = udp_port
	opts.port = tcp_port
	opts.namespace = 'MOL'
	opts.node_id = node_id
	return new_udp_broadcaster(opts)
}

// case: unit/transporters/tcp/udp-broadcaster.spec.js#01-check-constructor
fn test_udp_defaults() {
	opts := new_udp_broadcaster_opts()
	assert opts.udp_discovery
	assert opts.udp_port == 4445
	assert opts.udp_port == udp_default_port
	assert opts.udp_period == 30
	assert opts.udp_period == udp_default_period
	assert opts.udp_multicast == '239.0.0.0'
	assert opts.udp_multicast == udp_default_multicast
	assert opts.udp_multicast_ttl == 1
	assert opts.udp_multicast_ttl == udp_default_multicast_ttl
	assert opts.udp_reuse_addr
	assert opts.udp_max_discovery == 0
	assert !as_bool(opts.udp_broadcast)
	assert opts.udp_bind_address == ''
}

fn test_udp_discovery_disabled() {
	mut opts := new_udp_broadcaster_opts()
	opts.udp_discovery = false
	mut b := new_udp_broadcaster(opts)
	b.bind()!
	assert b.servers.len == 0
	assert !b.discover_timer
	assert b.infos == ['UDP Discovery is disabled.']
}

fn test_udp_discovery_message() {
	mut opts := new_udp_broadcaster_opts()
	opts.namespace = 'MOL'
	opts.node_id = 'node-1'
	opts.port = 7000
	b := new_udp_broadcaster(opts)
	assert b.discovery_message() == 'MOL|node-1|7000'
}

fn test_udp_on_message_ok() {
	mut b := new_udp_broadcaster(new_udp_broadcaster_opts())
	mut l := &UdpTestListener{}
	b.add_listener(l)
	b.opts.namespace = 'MOL'

	b.on_message('MOL|node-x|1234'.bytes(), '10.0.0.1')
	assert b.discovered.len == 0
	assert l.nodes.len == 1
	assert l.nodes[0].node_id == 'node-x'
	assert l.nodes[0].address == '10.0.0.1'
	assert l.nodes[0].port == 1234

	// Обработанная находка удалена, но повторное объявление снова доставляется.
	b.on_message('MOL|node-x|1234'.bytes(), '10.0.0.1')
	assert b.discovered.len == 0
	assert l.nodes.len == 2
}

fn test_udp_on_message_foreign_namespace_ignored() {
	mut b := new_udp_broadcaster(new_udp_broadcaster_opts())
	b.opts.namespace = 'MOL'
	b.on_message('OTHER|node-x|1234'.bytes(), '10.0.0.1')
	assert b.discovered.len == 0
}

fn test_udp_on_message_malformed() {
	mut b := new_udp_broadcaster(new_udp_broadcaster_opts())
	b.opts.namespace = 'MOL'
	b.on_message('MOL|node-x'.bytes(), '10.0.0.1')
	assert b.discovered.len == 0
	assert b.debugs.filter(it.contains('Malformed UDP packet received')).len == 1
}

fn test_udp_on_message_nan_port() {
	// JS: parseInt('abc') → NaN, узел всё равно эмитится. В V `.int()` даёт 0.
	mut b := new_udp_broadcaster(new_udp_broadcaster_opts())
	b.opts.namespace = 'MOL'
	b.on_message('MOL|node-x|abc'.bytes(), '10.0.0.1')
	assert b.discovered.len == 1
	assert b.discovered[0].port == 0
}

fn test_udp_initial_discover_delay() {
	b := new_udp_broadcaster(new_udp_broadcaster_opts())
	delay := b.initial_discover_delay_ms()
	assert delay >= 500
	assert delay < 1000
}

fn test_udp_discovery_period_ms() {
	mut opts := new_udp_broadcaster_opts()
	b := new_udp_broadcaster(opts)
	assert b.discovery_period_ms() == 30_000

	opts.udp_period = 5
	b2 := new_udp_broadcaster(opts)
	assert b2.discovery_period_ms() == 5_000

	// JS: `opts.udpPeriod || 30` — 0 даёт 30 секунд.
	opts.udp_period = 0
	b3 := new_udp_broadcaster(opts)
	assert b3.discovery_period_ms() == 30_000
}

fn test_udp_start_stop_discovering() {
	mut b := new_udp_broadcaster(new_udp_broadcaster_opts())
	b.start_discovering()
	assert b.discover_timer
	assert b.infos == ['UDP discovery started.']
	// Повторный запуск не дублирует журнал.
	b.start_discovering()
	assert b.infos.len == 1
	b.stop_discovering()
	assert !b.discover_timer
	assert b.infos == ['UDP discovery started.', 'UDP discovery stopped.']
	b.stop_discovering()
	assert b.infos.len == 2
}

fn test_udp_discovery_tick_max_discovery() {
	mut srv := udp_test_broadcaster(udp_test_free_port()!, 7100, 'node-t')
	srv.opts.udp_max_discovery = 2
	srv.bind()!
	assert srv.servers.len == 1
	assert srv.discover_timer

	// Первый шаг: рассылка, лимит ещё не достигнут.
	assert srv.discovery_tick()
	assert srv.counter == 1
	assert srv.discover_timer
	// Второй шаг: counter == 2 → обнаружение остановлено.
	assert !srv.discovery_tick()
	assert srv.counter == 2
	assert !srv.discover_timer
	assert srv.infos.filter(it.contains('UDP discovery stopped.')).len == 1

	srv.close()
}

fn test_udp_discovery_tick_no_max() {
	mut srv := udp_test_broadcaster(udp_test_free_port()!, 7101, 'node-t2')
	srv.bind()!
	for _ in 0 .. 3 {
		assert srv.discovery_tick()
	}
	assert srv.counter == 3
	assert srv.discover_timer
	srv.close()
}

fn test_udp_broadcast_address_from_cidr() {
	assert broadcast_address_from_cidr('192.168.1.10/24') or { '' } == '192.168.1.255'
	assert broadcast_address_from_cidr('10.0.0.5/8') or { '' } == '10.255.255.255'
	assert broadcast_address_from_cidr('172.16.5.5/16') or { '' } == '172.16.255.255'
	assert broadcast_address_from_cidr('192.168.1.10/32') or { '' } == '192.168.1.10'
	assert broadcast_address_from_cidr('0.0.0.0/0') or { '' } == '255.255.255.255'

	if _ := broadcast_address_from_cidr('192.168.1.10') {
		assert false
	}
	if _ := broadcast_address_from_cidr('192.168.1.300/24') {
		assert false
	}
	if _ := broadcast_address_from_cidr('192.168.1.10/33') {
		assert false
	}
}

fn test_udp_address_lists_do_not_panic() {
	b := new_udp_broadcaster(new_udp_broadcaster_opts())
	_ = b.get_broadcast_addresses()
	_ = b.get_interface_addresses()
}

// case: unit/transporters/tcp/udp-broadcaster.spec.js#04-should-not-reject-bind-when-server-throws-error
fn test_udp_bind_error_is_logged() {
	mut opts := new_udp_broadcaster_opts()
	opts.udp_multicast = ''
	opts.udp_broadcast = Dyn('127.0.0.1')
	opts.udp_bind_address = '999.999.999.999'
	opts.udp_port = udp_test_free_port()!
	mut b := new_udp_broadcaster(opts)
	// Ошибка привязки не пробрасывается — как в JS.
	b.bind()!
	assert b.servers.len == 0
	assert b.warnings.filter(it.contains('UDP server binding error!')).len == 1
}

fn test_udp_close() {
	mut b := udp_test_broadcaster(udp_test_free_port()!, 7102, 'node-c')
	b.bind()!
	assert b.servers.len == 1
	assert b.discover_timer
	b.close()
	assert b.servers.len == 0
	assert !b.discover_timer
}

fn test_udp_discover_roundtrip_between_two_nodes() {
	p1 := udp_test_free_port()!
	p2 := udp_test_free_port()!
	mut a := udp_test_broadcaster(p1, 7001, 'node-a')
	mut b := udp_test_broadcaster(p2, 7002, 'node-b')
	mut listener := &UdpTestListener{}
	b.add_listener(listener)

	a.bind()!
	b.bind()!
	assert a.servers.len == 1
	assert b.servers.len == 1

	// a шлёт на порт b: направление задаётся udp_port и destinations.
	a.opts.udp_port = p2
	a.servers[0].destinations = ['127.0.0.1']
	a.discover()
	assert a.counter == 1

	received := b.poll(500)
	assert received >= 1
	assert listener.nodes.len == 1
	assert listener.nodes[0].node_id == 'node-a'
	assert listener.nodes[0].address == '127.0.0.1'
	assert listener.nodes[0].port == 7001
	assert b.discovered.len == 0

	// Обратное направление: b → a.
	b.opts.udp_port = p1
	b.servers[0].destinations = ['127.0.0.1']
	b.discover()
	assert a.poll(500) >= 1
	assert a.discovered.len == 1
	assert a.discovered[0].node_id == 'node-b'
	assert a.discovered[0].port == 7002

	a.close()
	b.close()
}

fn test_udp_foreign_namespace_over_network_ignored() {
	p1 := udp_test_free_port()!
	p2 := udp_test_free_port()!
	mut a := udp_test_broadcaster(p1, 7003, 'node-a')
	a.opts.namespace = 'OTHER'
	mut b := udp_test_broadcaster(p2, 7004, 'node-b')
	a.bind()!
	b.bind()!
	a.opts.udp_port = p2
	a.servers[0].destinations = ['127.0.0.1']
	a.discover()
	_ = b.poll(300)
	// Чужой namespace: пакет разобран, но узел не эмитится.
	assert b.discovered.len == 0
	assert b.debugs.filter(it.contains('UDP message received from')).len == 1
	a.close()
	b.close()
}

// case: unit/transporters/tcp/udp-broadcaster.spec.js#02-should-bind-udp-with-broadcast
fn test_udp_bind_creates_broadcast_server() {
	mut opts := new_udp_broadcaster_opts()
	opts.udp_multicast = '' // JS: udpMulticast: null — режим broadcast
	opts.udp_broadcast = Dyn('127.0.0.1')
	opts.udp_bind_address = '127.0.0.1'
	opts.udp_port = udp_test_free_port()!
	mut b := new_udp_broadcaster(opts)
	b.bind()!
	// JS: один сокет, `setBroadcast(true)`, destinations из udpBroadcast.
	assert b.servers.len == 1
	assert b.servers[0].destinations == ['127.0.0.1']
	assert b.discover_timer
	assert b.infos.filter(it.contains('UDP Broadcast Server is listening on')).len == 1
	b.close()
}

// case: unit/transporters/tcp/udp-broadcaster.spec.js#03-should-bind-udp-with-multicast
fn test_udp_bind_creates_multicast_server() {
	mut opts := new_udp_broadcaster_opts()
	opts.udp_multicast = '239.0.0.1'
	opts.udp_multicast_ttl = 2
	opts.udp_broadcast = Dyn(false)
	opts.udp_bind_address = '127.0.0.1'
	opts.udp_port = udp_test_free_port()!
	mut b := new_udp_broadcaster(opts)
	b.bind()!
	// JS: `addMembership(multicast, host)`, `setMulticastTTL(2)`,
	// destinations = [multicast].
	assert b.servers.len == 1
	assert b.servers[0].destinations == ['239.0.0.1']
	assert b.infos.filter(it.contains('UDP Multicast Server is listening on')).len == 1
	b.close()
}

// case: unit/transporters/tcp/udp-broadcaster.spec.js#10-should-not-discovering
fn test_udp_bind_without_multicast_and_broadcast_starts_only_timer() {
	mut opts := new_udp_broadcaster_opts()
	opts.udp_multicast = ''
	opts.udp_broadcast = Dyn(false)
	opts.udp_bind_address = '192.168.0.100'
	opts.udp_port = udp_test_free_port()!
	mut b := new_udp_broadcaster(opts)
	b.bind()!
	// JS: `startServer` не вызывается, `startDiscovering` — вызывается.
	assert b.servers.len == 0
	assert b.discover_timer
	b.close()
}
