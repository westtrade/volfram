// Тесты порта `src/transporters/tcp.js` из MoleculerJS v0.15.2.
//
// Все сетевые тесты идут на реальном loopback-сокете: транспорты слушают
// `127.0.0.1:0` (случайный порт), второй участник подключается через
// `net.dial_tcp`. UDP-обнаружение в тестах выключено (`udpDiscovery: false`),
// чтобы не зависеть от окружения; gossip проверяется на уровне протокола.
module volfram

import net
import os
import time

// TcpTestMessageHandler — приёмник входящих пакетов для проверки доставки.
@[heap]
struct TcpTestMessageHandler {
mut:
	cmds    []string
	targets []string
}

fn (mut h TcpTestMessageHandler) handle(cmd string, packet Packet) ! {
	h.cmds << cmd
	h.targets << packet.target
}

// tcp_test_hooks — сериализация через готовый JSON-сериализатор.
fn tcp_test_hooks() TransporterHooks {
	ser := new_json_serializer()
	return TransporterHooks{
		serialize:   fn [ser] (payload map[string]Dyn, typ string) ![]u8 {
			return ser.serialize(payload, typ)
		}
		deserialize: fn [ser] (buf []u8, typ string) !map[string]Dyn {
			return ser.deserialize(buf, typ)
		}
	}
}

// tcp_test_encode — JSON-байты payload без добавления `ver`/`sender`.
fn tcp_test_encode(payload map[string]Dyn) []u8 {
	return json_encode_any(Dyn(payload)).bytes()
}

// tcp_test_new — транспорт с локальным хостом и выключенным UDP-обнаружением.
fn tcp_test_new(node_id string, extra map[string]Dyn) &TcpTransporter {
	mut o := map[string]Dyn{}
	o['host'] = Dyn('127.0.0.1')
	o['udpDiscovery'] = Dyn(false)
	o['readTimeout'] = Dyn(5)
	o['gossipPeriod'] = Dyn(1)
	for k, v in extra {
		o[k] = v
	}
	mut t := new_tcp_transporter(Dyn(o))
	t.TransporterBase.hooks = tcp_test_hooks()
	t.node_id = node_id
	return t
}

// tcp_test_free_port — свободный TCP-порт на loopback.
fn tcp_test_free_port() int {
	mut l := net.listen_tcp(.ip, '127.0.0.1:0') or { return 0 }
	addr := l.addr() or { return 0 }
	port := int(addr.port() or { 0 })
	l.close() or {}
	return port
}

// tcp_test_node — узел по id; паника, если его нет.
fn tcp_test_node(t &TcpTransporter, id string) &Node {
	return t.nodes.get(id) or { panic('node ${id} not found') }
}

// tcp_test_wait_frame — прокрутить poll, пока читатель не примет соединение.
//
// Приём соединений в порте происходит внутри `poll()` (в JS — событие
// 'connection'), поэтому ждать нужно именно шагами poll.
fn tcp_test_wait_frame(mut t TcpTransporter, attempts int) bool {
	for _ in 0 .. attempts {
		t.poll(0)
		if t.reader.socket_count() > 0 {
			return true
		}
		time.sleep(2 * time.millisecond)
	}
	return false
}

// ---------------------------------------------------------------------------
// Опции
// ---------------------------------------------------------------------------

fn test_tcp_transporter_default_options() ! {
	o := new_tcp_transporter_options()
	assert o.port == 0
	assert o.host == '0.0.0.0'
	assert o.udp_discovery == true
	assert o.udp_port == udp_default_port
	assert o.udp_period == udp_default_period
	assert o.udp_multicast == udp_default_multicast
	assert o.udp_multicast_ttl == udp_default_multicast_ttl
	assert o.udp_reuse_addr == true
	assert o.udp_max_discovery == 0
	assert as_bool(o.udp_broadcast) == false
	assert o.gossip_period == tcp_default_gossip_period
	assert o.max_connections == tcp_default_max_connections
	assert o.max_packet_size == tcp_default_max_packet_size
	assert o.use_hostname == true
	assert as_string(o.urls) == ''
	assert o.read_timeout_ms == tcp_default_read_timeout_ms
}

fn test_tcp_transporter_options_from_dyn() ! {
	o := tcp_transporter_options(Dyn(map[string]Dyn{
		'port':           Dyn(1234)
		'udpDiscovery':   Dyn(false)
		'udpPort':        Dyn(5555)
		'udpPeriod':      Dyn(9)
		'gossipPeriod':   Dyn(7)
		'maxConnections': Dyn(64)
		'maxPacketSize':  Dyn(2048)
		'useHostname':    Dyn(false)
		'udpMulticast':   Dyn('239.1.1.1')
		'urls':           Dyn('tcp://127.0.0.1:1111/n1')
	}))
	assert o.port == 1234
	assert o.udp_discovery == false
	assert o.udp_port == 5555
	assert o.udp_period == 9
	assert o.gossip_period == 7
	assert o.max_connections == 64
	assert o.max_packet_size == 2048
	assert o.use_hostname == false
	assert o.udp_multicast == '239.1.1.1'
	assert as_string(o.urls) == 'tcp://127.0.0.1:1111/n1'
}

fn test_tcp_transporter_options_string_is_urls() ! {
	// JS: `if (isString(opts)) opts = { urls: opts }`.
	o := tcp_transporter_options(Dyn('tcp://127.0.0.1:1111/n1'))
	assert as_string(o.urls) == 'tcp://127.0.0.1:1111/n1'
	assert o.port == 0
	assert o.udp_discovery == true
}

// ---------------------------------------------------------------------------
// Жизненный цикл
// ---------------------------------------------------------------------------

fn test_tcp_transporter_connect_starts_server() ! {
	mut t := tcp_test_new('node-a', map[string]Dyn{})
	t.connect(none)!
	assert t.connected
	assert t.options.port > 0
	assert t.reader != unsafe { nil }
	assert t.writer != unsafe { nil }
	assert t.udp_server != unsafe { nil }
	assert t.gossip_timer
	assert 'TCP Transporter started.' in t.infos
	assert t.local_node().port == t.options.port
	assert t.nodes.is_local_node('node-a')
	t.disconnect()!
	assert !t.connected
	assert !t.gossip_timer
	assert !t.reader.listening
	assert t.writer.sockets.len == 0
}

fn test_tcp_transporter_connect_fixed_port() ! {
	port := tcp_test_free_port()
	assert port > 0
	mut t := tcp_test_new('node-a', map[string]Dyn{'port': Dyn(port)})
	t.connect(none)!
	assert t.options.port == port
	assert t.local_node().port == port
	t.disconnect()!
}

fn test_tcp_transporter_subscribe_is_noop() ! {
	mut t := tcp_test_new('node-a', map[string]Dyn{})
	t.subscribe(packet_type_event, 'node-b')!
	t.subscribe_balanced_request('math.add')!
	t.subscribe_balanced_event('user.created', 'grp')!
	assert t.nodes.count() == 0
}

fn test_tcp_transporter_poll_accepts_and_ticks_gossip() ! {
	mut t := tcp_test_new('node-a', map[string]Dyn{})
	t.connect(none)!
	defer {
		t.disconnect() or {}
	}
	mut conn := net.dial_tcp('127.0.0.1:${t.options.port}')!
	defer {
		conn.close() or {}
	}
	// Соединение уже в backlog слушателя.
	time.sleep(5 * time.millisecond)
	handled := t.poll(1000)
	assert handled >= 1
	assert t.reader.socket_count() == 1
	// gossipPeriod = 1 с → шаг таймера выполняется на now_ms = 1000.
	assert t.last_gossip_ms == 1000
}

// ---------------------------------------------------------------------------
// Разбор urls / endpoints
// ---------------------------------------------------------------------------

fn test_tcp_transporter_load_urls_string() ! {
	mut t := tcp_test_new('node-1', map[string]Dyn{
		'urls': Dyn('tcp://127.0.0.1:1111/node-2, tcp://10.0.0.5:2222/node-3')
	})
	t.load_urls()!
	assert t.endpoints.len == 2
	assert t.nodes.has('node-2')
	assert t.nodes.has('node-3')
	n2 := tcp_test_node(t, 'node-2')
	assert n2.port == 1111
	assert n2.hostname == '127.0.0.1'
	assert !n2.available
	assert n2.local == false
	n3 := tcp_test_node(t, 'node-3')
	assert n3.port == 2222
	assert n3.hostname == '10.0.0.5'
}

fn test_tcp_transporter_load_urls_object() ! {
	mut t := tcp_test_new('node-1', map[string]Dyn{
		'urls': Dyn(map[string]Dyn{
			'node-2': Dyn('tcp://127.0.0.1:3333')
		})
	})
	t.load_urls()!
	assert t.endpoints.len == 1
	assert t.endpoints[0].node_id == 'node-2'
	n2 := tcp_test_node(t, 'node-2')
	assert n2.port == 3333
}

fn test_tcp_transporter_load_urls_array() ! {
	mut list := []Dyn{}
	list << Dyn('tcp://127.0.0.1:4444/node-2')
	mut t := tcp_test_new('node-1', map[string]Dyn{'urls': Dyn(list)})
	t.load_urls()!
	assert t.endpoints.len == 1
	assert tcp_test_node(t, 'node-2').port == 4444
}

fn test_tcp_transporter_load_urls_from_file() ! {
	fname := os.join_path(os.temp_dir(), 'volfram_tcp_urls_${os.getpid()}.json')
	os.write_file(fname, '{"node-2": "tcp://127.0.0.1:2222"}')!
	defer {
		os.rm(fname) or {}
	}
	mut t := tcp_test_new('node-1', map[string]Dyn{'urls': Dyn('file://' + fname)})
	t.load_urls()!
	assert t.nodes.has('node-2')
	assert tcp_test_node(t, 'node-2').port == 2222
	assert t.debugs.len > 0
}

fn test_tcp_transporter_load_urls_own_node_port() ! {
	// JS: `if (nodeID === this.nodeID) { if (!opts.port) opts.port = ep.port }`.
	mut t := tcp_test_new('node-1', map[string]Dyn{
		'urls': Dyn('tcp://127.0.0.1:4567/node-1')
	})
	t.load_urls()!
	assert t.options.port == 4567
	assert !t.nodes.has('node-1')
}

fn test_tcp_transporter_add_endpoint_invalid() ! {
	mut t := tcp_test_new('node-1', map[string]Dyn{})
	t.add_endpoint('127.0.0.1:1234')
	assert t.warnings.len == 1
	assert t.warnings[0].contains('Missing nodeID')
	t.add_endpoint('tcp://127.0.0.1/node-2')
	assert t.warnings.len == 2
	assert t.warnings[1].contains('Missing port')
	assert t.endpoints.len == 0
}

fn test_tcp_transporter_add_endpoint_ipv6() ! {
	mut t := tcp_test_new('node-1', map[string]Dyn{})
	t.add_endpoint('tcp://::1:1234/node-2')
	n2 := tcp_test_node(t, 'node-2')
	assert n2.hostname == '::1'
	assert n2.port == 1234
}

// ---------------------------------------------------------------------------
// Адреса узлов и обнаружение
// ---------------------------------------------------------------------------

fn test_tcp_transporter_node_address_priority() ! {
	mut t := tcp_test_new('node-1', map[string]Dyn{})
	mut n := t.add_offline_node('node-2', 'host-a', 100)
	n.ip_list = ['1.1.1.1', '2.2.2.2']
	assert t.node_address(n) == 'host-a'
	n.udp_address = '3.3.3.3'
	assert t.node_address(n) == '3.3.3.3'
	n.udp_address = ''
	n.hostname = ''
	assert t.node_address(n) == '1.1.1.1'
	n.ip_list = []
	assert t.node_address(n) == ''
}

fn test_tcp_transporter_process_discovered_node() ! {
	mut t := tcp_test_new('node-1', map[string]Dyn{})
	// Свой узел игнорируется (JS: `nodeID != this.nodeID`).
	t.process_discovered_node('node-1', '1.1.1.1', 1)
	assert !t.nodes.has('node-1')
	assert t.nodes.count() == 0

	t.process_discovered_node('node-2', '2.2.2.2', 4445)
	n := tcp_test_node(t, 'node-2')
	assert n.udp_address == '2.2.2.2'
	assert n.hostname == '2.2.2.2'
	assert !n.available
	assert n.port == 4445

	// Офлайн-узел обновляет порт/адрес при повторном обнаружении.
	t.process_discovered_node('node-2', '3.3.3.3', 5555)
	n2 := tcp_test_node(t, 'node-2')
	assert n2.port == 5555
	assert n2.hostname == '3.3.3.3'
	assert n2.ip_list[0] == '3.3.3.3'
	assert n2.udp_address == '3.3.3.3'
}

// ---------------------------------------------------------------------------
// Публикация
// ---------------------------------------------------------------------------

fn test_tcp_transporter_publish_filters() ! {
	mut t := tcp_test_new('node-1', map[string]Dyn{})
	t.connect(none)!
	defer {
		t.disconnect() or {}
	}
	// Нет target → ничего не отправляем.
	t.publish(new_packet(packet_type_event, '', Dyn(map[string]Dyn{})))!
	// Неизвестный тип → тоже.
	t.publish(new_packet('UNKNOWN', 'node-2', Dyn(map[string]Dyn{})))!
	assert t.writer.sockets.len == 0
	assert tcp_publishable_type(packet_type_event)
	assert tcp_publishable_type(packet_type_ping)
	assert tcp_publishable_type(packet_type_pong)
	assert tcp_publishable_type(packet_type_request)
	assert tcp_publishable_type(packet_type_response)
	assert tcp_publishable_type(packet_gossip_req)
	assert tcp_publishable_type(packet_gossip_res)
	assert tcp_publishable_type(packet_gossip_hello)
	assert !tcp_publishable_type(packet_type_info)
}

fn test_tcp_transporter_send_hello_missing_node() ! {
	mut t := tcp_test_new('node-1', map[string]Dyn{})
	t.connect(none)!
	defer {
		t.disconnect() or {}
	}
	mut caught := ''
	t.send_hello('ghost') or { caught = err.msg() }
	assert caught.contains('Missing node info')
	assert caught.contains('ghost')
}

fn test_tcp_transporter_send_packet_requires_writer() ! {
	mut t := tcp_test_new('node-1', map[string]Dyn{})
	// Без connect writer = nil → ошибка «не реализовано».
	mut caught := ''
	t.send_packet(packet_type_event, []u8{}, Dyn(map[string]Dyn{})) or {
		caught = err.msg()
	}
	assert caught != ''
}

// ---------------------------------------------------------------------------
// Реальный loopback: HELLO + EVENT
// ---------------------------------------------------------------------------

fn test_tcp_transporter_hello_and_event_over_loopback() ! {
	mut a := tcp_test_new('node-a', map[string]Dyn{})
	mut h := &TcpTestMessageHandler{}
	a.set_message_handler(TransporterMessageHandler(h))
	a.connect(none)!
	defer {
		a.disconnect() or {}
	}

	mut b := tcp_test_new('node-b', map[string]Dyn{})
	b.connect(none)!
	defer {
		b.disconnect() or {}
	}
	mut local_b := b.local_node()
	local_b.hostname = '127.0.0.1'
	b.add_offline_node('node-a', '127.0.0.1', a.options.port)

	mut payload := map[string]Dyn{}
	payload['event'] = Dyn('user.created')
	payload['data'] = Dyn(map[string]Dyn{'id': Dyn(7)})
	b.publish(new_packet(packet_type_event, 'node-a', Dyn(payload)))!

	assert tcp_test_wait_frame(mut a, 50)
	a.poll(2000)

	// A узнал про B из GOSSIP_HELLO и запомнил адрес сокета.
	assert a.nodes.has('node-b')
	nb := tcp_test_node(a, 'node-b')
	assert nb.udp_address == '127.0.0.1'
	assert nb.port == b.options.port
	assert !nb.available

	// EVENT доставлен обработчику.
	assert h.cmds.len >= 1
	assert h.cmds[0] == packet_type_event
}

// ---------------------------------------------------------------------------
// Gossip: HELLO / REQ / RES
// ---------------------------------------------------------------------------

fn test_tcp_transporter_process_gossip_hello() ! {
	mut t := tcp_test_new('node-a', map[string]Dyn{})
	t.connect(none)!
	defer {
		t.disconnect() or {}
	}
	mut conn := net.dial_tcp('127.0.0.1:${t.options.port}')!
	defer {
		conn.close() or {}
	}

	mut payload := map[string]Dyn{}
	payload['sender'] = Dyn('node-x')
	payload['host'] = Dyn('10.1.2.3')
	payload['port'] = Dyn(1234)
	t.process_gossip_hello(tcp_test_encode(payload), conn)

	assert t.nodes.has('node-x')
	nx := tcp_test_node(t, 'node-x')
	assert nx.port == 1234
	assert nx.hostname == '10.1.2.3'
	assert !nx.available
	assert nx.udp_address == '127.0.0.1'
}

fn test_tcp_transporter_process_gossip_hello_invalid() ! {
	mut t := tcp_test_new('node-a', map[string]Dyn{})
	t.connect(none)!
	defer {
		t.disconnect() or {}
	}
	mut conn := net.dial_tcp('127.0.0.1:${t.options.port}')!
	defer {
		conn.close() or {}
	}
	// Не JSON → предупреждение, узел не создаётся.
	t.process_gossip_hello('not-json'.bytes(), conn)
	assert t.warnings.len == 1
	assert t.warnings[0] == 'Invalid incoming GOSSIP_HELLO packet.'
	assert t.nodes.count() == 1 // только локальный
}

fn test_tcp_transporter_gossip_request_local_node_offline() ! {
	mut t := tcp_test_new('node-1', map[string]Dyn{})
	t.connect(none)!
	defer {
		t.disconnect() or {}
	}
	t.add_offline_node('node-2', '127.0.0.1', 1)

	// Запрашивающий считает НАС offline с seq = 5 → отвечаем online, seq + 1.
	mut offline := map[string]Dyn{}
	offline['node-1'] = Dyn(5)
	mut payload := map[string]Dyn{}
	payload['sender'] = Dyn('node-2')
	payload['offline'] = Dyn(offline)
	t.process_gossip_request(tcp_test_encode(payload))

	assert t.local_node().seq == 6
}

fn test_tcp_transporter_gossip_request_cpu_update() ! {
	mut t := tcp_test_new('node-1', map[string]Dyn{})
	t.connect(none)!
	defer {
		t.disconnect() or {}
	}
	mut n2 := t.add_offline_node('node-2', '127.0.0.1', 1)
	n2.available = true
	n2.seq = 3
	n2.cpu_seq = 1
	n2.cpu = 1

	mut row := []Dyn{}
	row << Dyn(3)
	row << Dyn(5)
	row << Dyn(42)
	mut online := map[string]Dyn{}
	online['node-2'] = Dyn(row)
	mut payload := map[string]Dyn{}
	payload['sender'] = Dyn('node-2')
	payload['online'] = Dyn(online)
	t.process_gossip_request(tcp_test_encode(payload))

	assert n2.cpu_seq == 5
	assert n2.cpu == 42
}

fn test_tcp_transporter_gossip_request_marks_peer_offline() ! {
	mut t := tcp_test_new('node-1', map[string]Dyn{})
	t.connect(none)!
	defer {
		t.disconnect() or {}
	}
	mut n3 := t.add_offline_node('node-3', '127.0.0.1', 1)
	n3.available = true
	n3.seq = 2

	mut offline := map[string]Dyn{}
	offline['node-3'] = Dyn(7)
	mut payload := map[string]Dyn{}
	payload['sender'] = Dyn('node-3')
	payload['offline'] = Dyn(offline)
	t.process_gossip_request(tcp_test_encode(payload))

	assert !n3.available
	assert n3.seq == 7
}

fn test_tcp_transporter_gossip_response_creates_node() ! {
	mut t := tcp_test_new('node-1', map[string]Dyn{})
	t.connect(none)!
	defer {
		t.disconnect() or {}
	}
	mut info := map[string]Dyn{}
	info['id'] = Dyn('node-9')
	info['seq'] = Dyn(5)
	info['hostname'] = Dyn('10.0.0.9')
	info['port'] = Dyn(4321)
	info['available'] = Dyn(true)

	mut row := []Dyn{}
	row << Dyn(info)
	row << Dyn(0)
	row << Dyn(0)
	mut online := map[string]Dyn{}
	online['node-9'] = Dyn(row)
	mut payload := map[string]Dyn{}
	payload['sender'] = Dyn('node-2')
	payload['online'] = Dyn(online)
	t.process_gossip_response(tcp_test_encode(payload))

	assert t.nodes.has('node-9')
	n9 := tcp_test_node(t, 'node-9')
	assert n9.seq == 5
	assert n9.port == 4321
	assert n9.available
}

fn test_tcp_transporter_gossip_response_offline_marks_node() ! {
	mut t := tcp_test_new('node-1', map[string]Dyn{})
	t.connect(none)!
	defer {
		t.disconnect() or {}
	}
	mut n5 := t.add_offline_node('node-5', '127.0.0.1', 1)
	n5.available = true
	n5.seq = 1

	mut offline := map[string]Dyn{}
	offline['node-5'] = Dyn(9)
	mut payload := map[string]Dyn{}
	payload['sender'] = Dyn('node-2')
	payload['offline'] = Dyn(offline)
	t.process_gossip_response(tcp_test_encode(payload))

	assert !n5.available
	assert n5.seq == 9
}

fn test_tcp_transporter_send_gossip_request_single_node() ! {
	mut t := tcp_test_new('node-1', map[string]Dyn{})
	t.connect(none)!
	defer {
		t.disconnect() or {}
	}
	// Один локальный узел → рассылать некому, ничего не отправляется.
	t.send_gossip_request()
	assert t.writer.sockets.len == 0
	assert t.nodes.count() == 1
}

// ---------------------------------------------------------------------------
// Реестр узлов
// ---------------------------------------------------------------------------

fn test_tcp_transporter_process_node_info() ! {
	mut t := tcp_test_new('node-1', map[string]Dyn{})
	mut info := map[string]Dyn{}
	info['id'] = Dyn('node-7')
	info['seq'] = Dyn(3)
	info['port'] = Dyn(777)
	info['hostname'] = Dyn('7.7.7.7')
	node := t.process_node_info(info) or {
		assert false, 'process_node_info must create a node'
		return
	}
	assert node.id == 'node-7'
	assert node.port == 777
	assert node.hostname == '7.7.7.7'
	assert node.available
	assert t.nodes.has('node-7')

	// Неизвестный id → none.
	assert t.process_node_info(map[string]Dyn{}) == none
}

fn test_tcp_transporter_nodes_disconnected() ! {
	mut t := tcp_test_new('node-1', map[string]Dyn{})
	mut n := t.add_offline_node('node-2', '127.0.0.1', 1)
	n.available = true
	t.nodes_disconnected('node-2', false)
	assert !n.available
	// Отличие от JS: isReconnect не возвращает узел в online (в JS это лишь
	// флаг события `$node.disconnected`).
	t.nodes_disconnected('node-2', true)
	assert !n.available
	// Неизвестный узел не ломает обработку.
	t.nodes_disconnected('ghost', false)
	assert !t.nodes.has('ghost')
}

fn test_tcp_transporter_gossip_period_ms() ! {
	mut t := tcp_test_new('node-1', map[string]Dyn{'gossipPeriod': Dyn(5)})
	assert t.gossip_period_ms() == 5000
	mut t0 := tcp_test_new('node-2', map[string]Dyn{'gossipPeriod': Dyn(0)})
	assert t0.gossip_period_ms() == 1000
}

// case: unit/transporters/tcp.spec.js#07-should-return-nodes-localnode
fn test_tcp_transporter_local_node_is_stable() {
	mut t := tcp_test_new('node-local', map[string]Dyn{})
	n := t.ensure_local_node()
	assert n.id == 'node-local'
	assert n.local
	assert n != unsafe { nil }
	assert n.port == t.options.port
	// JS: `getLocalNodeInfo()` возвращает тот же объект.
	assert voidptr(t.local_node()) == voidptr(n)
}
