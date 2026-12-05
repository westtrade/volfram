module volfram

import net
import os

// Порт `references/moleculer/src/transporters/tcp/udp-broadcaster.js` (MoleculerJS).
//
// UDP-сервер обнаружения узлов TCP-транспорта: слушает multicast/broadcast
// порт, рассылает DISCOVER-сообщения `namespace|nodeID|tcpPort` и сообщает
// о найденных узлах через слушателей.
//
// Отличия от оригинала:
// - `EventEmitter` заменён списком `UdpBroadcasterListener`
//   (событие 'message' → `on_message`).
// - `dgram` заменён пакетом `net` (`net.listen_udp`, `UdpConn.write_to`,
//   `join_multicast_group`, `set_multicast_ttl`, `set_multicast_interface`).
//   `reuseAddr` в `net.listen_udp` всегда включён (совпадает с дефолтом
//   Moleculer `udpReuseAddr: true`); при `udp_reuse_addr == false` опция
//   игнорируется — TODO(port).
// - `server.on('message', ...)` заменён явным `on_message(data, addr)`:
//   в V нет цикла событий, поэтому вызывающий сам читает датаграммы
//   (`poll()` — неблокирующее чтение с таймаутом, или напрямую `on_message`).
// - `setInterval`/`setTimeout` заменены явными методами: `start_discovering()`
//   только помечает состояние и пишет лог, а шаг таймера выполняет
//   `discovery_tick()`; планирование оставлено вызывающему (без фоновых
//   потоков). `initial_discover_delay_ms()` возвращает задержку первого
//   DISCOVER (JS: `randomInt(500) + 500`).
// - `os.networkInterfaces()` + `ipaddr.broadcastAddressFromCIDR` заменены
//   разбором вывода `ip -4 -o addr show` (см. `broadcast_address_from_cidr`);
//   список адресов интерфейсов берётся из уже портированного `get_ip_list()`.
// - Логгер заменён буферами `infos/warnings/debugs` (как в
//   `volfram/transporters_base.v`).
// - `opts` типизирован как `UdpBroadcasterOpts` (в JS — произвольный объект);
//   `udpBroadcast` остаётся `Dyn` (bool | string | []Dyn), как в JS.
// - Ошибки привязки сокета не пробрасываются наружу: как и в JS, они
//   логируются, а `bind()` завершается успешно.

// udp_default_port — порт обнаружения по умолчанию (src/transporters/tcp.js:67).
pub const udp_default_port = 4445
// udp_default_period — период рассылки, секунды (src/transporters/tcp.js:69).
pub const udp_default_period = 30
// udp_default_multicast — multicast-адрес по умолчанию (src/transporters/tcp.js:74).
pub const udp_default_multicast = '239.0.0.0'
// udp_default_multicast_ttl — TTL multicast по умолчанию (src/transporters/tcp.js:75).
pub const udp_default_multicast_ttl = 1

// UdpBroadcasterOpts — опции обнаружения (подмножество опций TCP-транспорта).
pub struct UdpBroadcasterOpts {
pub mut:
	udp_discovery     bool   // JS udpDiscovery (false — обнаружение выключено)
	udp_port          int    // JS udpPort, по умолчанию 4445
	udp_bind_address  string // JS udpBindAddress ('' — все интерфейсы)
	udp_period        int    // JS udpPeriod, секунды, по умолчанию 30
	udp_reuse_addr    bool   // JS udpReuseAddr
	udp_max_discovery int    // JS udpMaxDiscovery (0 — без ограничения)
	udp_multicast     string // JS udpMulticast, по умолчанию 239.0.0.0
	udp_multicast_ttl int    // JS udpMulticastTTL, по умолчанию 1
	udp_broadcast     Dyn    // JS udpBroadcast: false | true | string | []Dyn
	port              int    // JS opts.port — TCP-порт узла (уходит в DISCOVER)
	namespace         string // JS broker.namespace
	node_id           string // JS transporter.nodeID
}

// new_udp_broadcaster_opts — опции по умолчанию.
pub fn new_udp_broadcaster_opts() UdpBroadcasterOpts {
	return UdpBroadcasterOpts{
		udp_discovery:     true
		udp_port:          udp_default_port
		udp_period:        udp_default_period
		udp_reuse_addr:    true
		udp_multicast:     udp_default_multicast
		udp_multicast_ttl: udp_default_multicast_ttl
		udp_broadcast:     Dyn(false)
	}
}

// UdpBroadcasterListener — слушатель события 'message'
// (JS: `emit('message', nodeID, address, port)`).
pub interface UdpBroadcasterListener {
	on_message(node_id string, address string, port int)
}

// NoopUdpBroadcasterListener — слушатель по умолчанию.
pub struct NoopUdpBroadcasterListener {}

pub fn (l NoopUdpBroadcasterListener) on_message(node_id string, address string, port int) {
	_ = node_id
	_ = address
	_ = port
}

// UdpDiscoveryServer — привязанный сокет и его адреса рассылки
// (JS: `server` из `dgram.createSocket` + `server.destinations`).
struct UdpDiscoveryServer {
mut:
	conn         &net.UdpConn
	destinations []string
}

// UdpBroadcaster — UDP-обнаружение узлов.
@[heap]
pub struct UdpBroadcaster {
pub mut:
	opts          UdpBroadcasterOpts
	servers       []UdpDiscoveryServer
	discover_timer bool // JS: discoverTimer != null
	counter       int
	listeners     []UdpBroadcasterListener
	infos         []string
	warnings      []string
	debugs        []string
	// discovered — история найденных узлов (в JS её хранит транспортер).
	discovered []UdpDiscoveredNode
}

// UdpDiscoveredNode — найденный узел (аргументы события 'message').
pub struct UdpDiscoveredNode {
pub:
	node_id string
	address string
	port    int
}

// new_udp_broadcaster — конструктор (JS: `new UdpServer(transporter, opts)`).
pub fn new_udp_broadcaster(opts ?UdpBroadcasterOpts) &UdpBroadcaster {
	mut b := &UdpBroadcaster{}
	b.opts = if o := opts { o } else { new_udp_broadcaster_opts() }
	return b
}

// add_listener — подписать слушатель события 'message'.
pub fn (mut b UdpBroadcaster) add_listener(listener UdpBroadcasterListener) {
	b.listeners << listener
}

// log_info / log_warn / log_debug — накопление журнала.
pub fn (mut b UdpBroadcaster) log_info(msg string) {
	b.infos << msg
}

pub fn (mut b UdpBroadcaster) log_warn(msg string) {
	b.warnings << msg
}

pub fn (mut b UdpBroadcaster) log_debug(msg string) {
	b.debugs << msg
}

fn (mut b UdpBroadcaster) emit_message(node_id string, address string, port int) {
	for listener in b.listeners {
		listener.on_message(node_id, address, port)
	}
	if b.listeners.len == 0 {
		// Нет слушателя — сохраняем находку для явного poll.
		b.discovered << UdpDiscoveredNode{
			node_id: node_id
			address: address
			port:    port
		}
	}
}

// initial_discover_delay_ms — задержка первого DISCOVER (JS: `randomInt(500)+500`).
pub fn (b &UdpBroadcaster) initial_discover_delay_ms() int {
	return random_int(0, 500) + 500
}

// bind — привязать UDP-порты (JS: `bind()`).
pub fn (mut b UdpBroadcaster) bind() ! {
	if !b.opts.udp_discovery {
		b.log_info('UDP Discovery is disabled.')
		return
	}

	// Multicast-слушатель.
	if b.opts.udp_multicast != '' {
		if b.opts.udp_bind_address != '' {
			b.start_server(b.opts.udp_bind_address, b.opts.udp_port, b.opts.udp_multicast,
				b.opts.udp_multicast_ttl)
		} else {
			// Привязка ко всем интерфейсам.
			for ip in b.get_interface_addresses() {
				b.start_server(ip, b.opts.udp_port, b.opts.udp_multicast,
					b.opts.udp_multicast_ttl)
			}
		}
	}

	// Broadcast-слушатель (JS: `if (opts.udpBroadcast)`) — включён и строкой,
	// и массивом адресов, не только `true`.
	if b.is_broadcast_enabled() {
		b.start_server(b.opts.udp_bind_address, b.opts.udp_port, '', 0)
	}

	b.start_discovering()
}

// is_broadcast_enabled — истинность `udpBroadcast`
// (JS: false | true | 'addr' | ['addr', ...]).
pub fn (b &UdpBroadcaster) is_broadcast_enabled() bool {
	v := b.opts.udp_broadcast
	if v is string {
		return v != ''
	}
	if v is []Dyn {
		return true
	}
	if v is []string {
		return v.len > 0
	}
	return as_bool(v)
}

// start_server — запустить один UDP-сокет (JS: `startServer(host, port, multicast, ttl)`).
//
// Ошибки не пробрасываются: в JS они логируются, а Promise резолвится.
pub fn (mut b UdpBroadcaster) start_server(host string, port int, multicast_address string, ttl int) {
	p := if port > 0 { port } else { udp_default_port }
	// Для multicast JS не указывает адрес привязки (все интерфейсы).
	bind_host := if multicast_address == '' && host != '' { host } else { '0.0.0.0' }
	conn := net.listen_udp('${bind_host}:${p}') or {
		b.log_warn('UDP server binding error! ${err.msg()}')
		return
	}

	mut destinations := []string{}
	if multicast_address != '' {
		b.log_info('UDP Multicast Server is listening on ${if host == '' { '0.0.0.0' } else { host }}:${p}. Membership: ${multicast_address}')
		if host != '' {
			conn.set_multicast_interface(host) or {
				b.log_debug('UDP multicast membership error. Message: ${err.msg()}')
			}
		}
		conn.join_multicast_group(multicast_address, host) or {
			// В кластере здесь может быть ошибка — как и в JS, не фатально.
			b.log_debug('UDP multicast membership error. Message: ${err.msg()}')
		}
		conn.set_multicast_ttl(if ttl > 0 { ttl } else { udp_default_multicast_ttl }) or {
			b.log_debug('UDP multicast ttl error. Message: ${err.msg()}')
		}
		destinations << multicast_address
	} else {
		b.log_info('UDP Broadcast Server is listening on ${host}:${p}')
		conn.sock.set_option_bool(.broadcast, true) or {
			b.log_debug('UDP broadcast option error. Message: ${err.msg()}')
		}
		destinations = b.broadcast_destinations()
		b.log_info('    Broadcast addresses: ${destinations.join(', ')}')
	}

	b.servers << UdpDiscoveryServer{
		conn:         conn
		destinations: destinations
	}
}

// broadcast_destinations — адреса для broadcast-сокета
// (JS: udpBroadcast — string | array | true → все broadcast-адреса).
fn (b &UdpBroadcaster) broadcast_destinations() []string {
	v := b.opts.udp_broadcast
	if v is string {
		return [v]
	}
	if v is []Dyn {
		// Поле читается заново: после `is` V сужает тип `v` до `[]Dyn`,
		// и вызов `as_string_list(Dyn)` даёт несовместимый тип в C.
		return as_string_list(b.opts.udp_broadcast)
	}
	if v is []string {
		return v
	}
	return b.get_broadcast_addresses()
}

// discovery_message — тело DISCOVER-пакета (JS: `[namespace, nodeID, port].join('|')`).
pub fn (b &UdpBroadcaster) discovery_message() string {
	return '${b.opts.namespace}|${b.opts.node_id}|${b.opts.port}'
}

// discover — разослать DISCOVER всем серверам (JS: `discover()`).
pub fn (mut b UdpBroadcaster) discover() {
	if b.servers.len == 0 {
		return
	}
	b.counter++
	msg := b.discovery_message()
	port := if b.opts.udp_port > 0 { b.opts.udp_port } else { udp_default_port }
	for mut server in b.servers {
		if server.destinations.len == 0 {
			continue
		}
		for host in server.destinations {
			addrs := net.resolve_addrs_fuzzy('${host}:${port}', .udp) or {
				b.log_warn("Discovery packet broadcast error to '${host}:${port}'. Error: ${err.msg()}")
				continue
			}
			mut sent := false
			for addr in addrs {
				if server.conn.write_to_string(addr, msg) or { -1 } >= 0 {
					sent = true
					break
				}
			}
			if sent {
				b.log_debug("Discovery packet sent to '${host}:${port}'")
			} else {
				b.log_warn("Discovery packet broadcast error to '${host}:${port}'. Error: send failed")
			}
		}
	}
}

// on_message — обработка входящей датаграммы (JS: `onMessage(data, rinfo)`).
pub fn (mut b UdpBroadcaster) on_message(data []u8, address string) {
	msg := data.bytestr()
	b.log_debug('UDP message received from ${address}. ${msg}')
	parts := msg.split('|')
	if parts.len != 3 {
		b.log_debug('Malformed UDP packet received ${msg}')
		return
	}
	if parts[0] == b.opts.namespace {
		port := parts[2].int()
		b.emit_message(parts[1], address, port)
	}
}

// poll — прочитать все доступные датаграммы (замена события 'message').
//
// `timeout_ms` задаёт максимальное ожидание одной датаграммы; возвращает
// число обработанных сообщений.
pub fn (mut b UdpBroadcaster) poll(timeout_ms int) int {
	mut handled := 0
	mut buf := []u8{len: 65536}
	for mut server in b.servers {
		server.conn.set_read_timeout(timeout_ms * 1_000_000)
		for {
			n, addr := server.conn.read(mut buf) or { break }
			if n <= 0 {
				break
			}
			b.on_message(buf[..n], addr_ip(addr))
			handled++
		}
	}
	return handled
}

// start_discovering — включить периодическую рассылку (JS: `startDiscovering()`).
//
// В отличие от JS, таймер не создаётся: шаг выполняет `discovery_tick()`,
// который вызывающая сторона запускает по `time`-модулю.
pub fn (mut b UdpBroadcaster) start_discovering() {
	if !b.discover_timer {
		b.discover_timer = true
		b.log_info('UDP discovery started.')
	}
}

// discovery_tick — один шаг таймера: рассылка + проверка лимита
// (тело JS-колбэка из `setInterval`).
//
// Возвращает `true`, если обнаружение продолжается.
pub fn (mut b UdpBroadcaster) discovery_tick() bool {
	b.discover()
	if b.opts.udp_max_discovery > 0 && b.counter >= b.opts.udp_max_discovery {
		b.stop_discovering()
		return false
	}
	return b.discover_timer
}

// discovery_period_ms — период таймера в миллисекундах
// (JS: `(opts.udpPeriod || 30) * 1000`).
pub fn (b &UdpBroadcaster) discovery_period_ms() int {
	period := if b.opts.udp_period > 0 { b.opts.udp_period } else { udp_default_period }
	return period * 1000
}

// stop_discovering — выключить периодическую рассылку (JS: `stopDiscovering()`).
pub fn (mut b UdpBroadcaster) stop_discovering() {
	if b.discover_timer {
		b.discover_timer = false
		b.log_info('UDP discovery stopped.')
	}
}

// close — закрыть все сокеты (JS: `close()`).
pub fn (mut b UdpBroadcaster) close() {
	b.stop_discovering()
	for mut server in b.servers {
		server.conn.close() or {}
	}
	b.servers = []
}

// get_broadcast_addresses — IPv4 broadcast-адреса всех интерфейсов
// (JS: `getBroadcastAddresses()`).
//
// В V 0.5.2 stdlib не перечисляет интерфейсы, поэтому используется вывод
// `ip -4 -o addr show`; при недоступности команды список пуст.
pub fn (b &UdpBroadcaster) get_broadcast_addresses() []string {
	mut list := []string{}
	res := os.execute('ip -4 -o addr show')
	if res.exit_code == 0 {
		for line in res.output.split_into_lines() {
			parts := line.split(' ').filter(it != '')
			for i, part in parts {
				if part == 'inet' && i + 1 < parts.len {
					if brd := broadcast_address_from_cidr(parts[i + 1]) {
						list << brd
					}
				}
			}
		}
	}
	return list
}

// get_interface_addresses — IPv4-адреса интерфейсов (JS: `getInterfaceAddresses()`).
pub fn (b &UdpBroadcaster) get_interface_addresses() []string {
	return get_ip_list()
}

// addr_ip — IP из `net.Addr` без порта (JS `rinfo.address`).
//
// `Addr.str()` всегда добавляет порт (`1.2.3.4:5`, `[::1]:5`), а событие
// 'message' в JS отдаёт только адрес.
fn addr_ip(addr net.Addr) string {
	s := addr.str()
	if s.starts_with('[') {
		if i := s.last_index(']') {
			return s[1..i]
		}
	}
	if i := s.last_index(':') {
		return s[..i]
	}
	return s
}

// broadcast_address_from_cidr — broadcast-адрес из "a.b.c.d/len"
// (замена `ipaddr.IPv4.broadcastAddressFromCIDR(...).toString()`).
pub fn broadcast_address_from_cidr(cidr string) ?string {
	parts := cidr.split('/')
	if parts.len != 2 {
		return none
	}
	octets := parts[0].split('.')
	if octets.len != 4 {
		return none
	}
	mut ip := u32(0)
	for octet in octets {
		v := octet.int()
		if v < 0 || v > 255 {
			return none
		}
		ip = (ip << 8) | u32(v)
	}
	prefix := parts[1].int()
	if prefix < 0 || prefix > 32 {
		return none
	}
	mask := if prefix == 0 { u32(0) } else { u32(0xffffffff) << (32 - prefix) }
	brd := ip | (u32(0xffffffff) ^ mask)
	return '${(brd >> 24) & 0xff}.${(brd >> 16) & 0xff}.${(brd >> 8) & 0xff}.${brd & 0xff}'
}
