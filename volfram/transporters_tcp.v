module volfram

// Порт `src/transporters/tcp.js` из MoleculerJS v0.15.2
//
// TCP-транспорт: поднимает TCP-сервер (приём), держит исходящие соединения
// (`TcpWriter`), необязательное UDP-обнаружение (`UdpBroadcaster`) и
// peer-to-peer gossip-протокол, который распространяет сведения об узлах
// кластера без лидера.
//
// Отличия от оригинала:
// - Нет наследования: `TcpTransporter` встраивает `TransporterBase` и
//   подставляет `driver = &TcpDriver{...}`; абстрактные `connect/disconnect/
//   subscribe/send` реализованы драйвером, как в `transporters_fake.v`.
// - Нет Promise/EventEmitter. `connect()` — синхронная цепочка `!`-вызовов,
//   вместо `setInterval` таймер gossip запускает явный `poll(now_ms i64)`.
//   В JS таймер стартовал сам после `connect()`; здесь его «крутит»
//   вызывающая сторона (брокер или тест), передавая текущее время.
// - Вместо `this.logger` — буферы `infos/warnings/debugs` базового класса.
// - `this.registry`/`this.nodes` ещё не портированы целиком, поэтому:
//   * узлы хранятся в `NodeCatalog` (`nodes`), локальный узел создаётся
//     в `init()`/`ensure_local_node()`;
//   * операции реестра, которых нет в порте (`registry.getNodeInfo`,
//     `registry.getLocalNodeInfo(true)`, `nodes.processNodeInfo`,
//     `nodes.disconnected`, `registry.regenerateLocalRawInfo`,
//     `broker.getCpuUsage`), вынесены в хуки `TcpTransporterHooks`;
//     по умолчанию работают in-memory реализации на `NodeCatalog`.
// - `new TcpReader/TcpWriter/UdpServer` заменены портами этого пакета:
//   `transporters_tcp_reader.v`, `transporters_tcp_writer.v`,
//   `transporters_tcp_udp_broadcaster.v`. Вместо `socket.pipe(parser)`
//   входящие кадры разбирает `TcpReader.poll()`, а `TcpTransporter.poll()`
//   принимает новые соединения (`accept_pending`), читает сокеты и UDP.
// - `processGossipHello` в JS падал с TypeError, если узел был неизвестен
//   (`node` оставался `undefined`, а строка ниже читала `node.udpAddress`);
//   ошибка глушилась общим `catch` и писалась как «Invalid incoming
//   GOSSIP_HELLO packet.». Здесь `udpAddress` записывается в только что
//   созданный узел — то есть баг исправлен, а не воспроизведён.
// - `socket.remoteAddress` заменён на `conn.peer_ip()`.
// - `opts.udpBindAddress: null` → `''`; `opts.urls: null` → `Dyn('')`;
//   `opts.port: null` (случайный порт) → `0`.
// - Строковые опции (`new TcpTransporter("tcp://host:port/node")`) в V
//   передаются как `Dyn(string)` — конструктор раскладывает их в `urls`,
//   как JS-конструктор.
// - `send()` в JS получает `{ packet }` из меты; здесь `send_packet` берёт
//   пакет из `meta['packet']`, потому что сигнатура `TransporterDriver.send`
//   общая для всех транспортов.
// - В `publish()` тип пакета проверяется по списку из JS; неизвестный тип
//   или пустой `target` — no-op (как `Promise.resolve()`).
// - `GOSSIP_DEBUG` включает сообщения `----- HELLO/REQUEST/RESPONSE ... -----`
//   без kleur-раскраски.
//
// TODO(port):
// - `discoverer.disableHeartbeat()` из `init()`: discoverer ещё не портирован,
//   поэтому вызов не выполняется — при подключении настоящего реестра его
//   нужно добавить в `init()`.
// - `this.Promise`/`broker.Promise`: последовательные вызовы вместо
//   Promise-цепочки; порядок шагов `connect()` сохранён.
// - `this.nodes.disableOfflineNodeRemoving = true` (TODO в самом JS) не
//   реализовано: `NodeCatalog` не удаляет узлы автоматически.
// - `udpServer` в JS всегда создаётся; здесь тоже, но при `udpDiscovery:
//   false` `bind()` только пишет «UDP Discovery is disabled.».
// - `fs.readFileSync` заменён `os.read_file`; JSON-файл со списком узлов
//   разбирается `json_decode_any` (объект `{nodeID: url}` или массив строк).
// - `Number(port)` в JS даёт NaN на мусоре; здесь `string.int()` даёт 0,
//   и такой endpoint всё равно регистрируется офлайн-узлом с портом 0.
// - `getCpuUsage` без хука не вызывается: `cpuSeq` в JS растёт только при
//   изменении CPU, поэтому «нет хука» = «CPU не обновляется».

import net
import os

// tcp_default_gossip_period — период gossip по умолчанию, секунды
// (tcp.js: `gossipPeriod: 2`).
pub const tcp_default_gossip_period = 2

// tcp_default_max_connections — лимит входящих и исходящих соединений
// (tcp.js: `maxConnections: 32`).
pub const tcp_default_max_connections = 32

// tcp_default_max_packet_size — максимальный размер пакета
// (tcp.js: `maxPacketSize: 1 * 1024 * 1024`).
pub const tcp_default_max_packet_size = 1 * 1024 * 1024

// tcp_default_use_hostname — использовать hostname узла для адреса
// (tcp.js: `useHostname: true`).
pub const tcp_default_use_hostname = true

// tcp_default_read_timeout_ms — таймаут чтения сокета в `poll()`
// (в JS его нет: сокеты работают в event loop). Небольшой, чтобы `poll()`
// не блокировал вызывающего надолго.
pub const tcp_default_read_timeout_ms = 20

// TcpTransporterOptions — опции TCP-транспорта (tcp.js `TcpTransporterOptions`).
pub struct TcpTransporterOptions {
pub mut:
	// UDP discovery
	udp_discovery     bool   // JS udpDiscovery (true)
	udp_port          int    // JS udpPort (4445)
	udp_bind_address  string // JS udpBindAddress (null)
	udp_period        int    // JS udpPeriod (30)
	udp_reuse_addr    bool   // JS udpReuseAddr (true)
	udp_max_discovery int    // JS udpMaxDiscovery (0 — без лимита)
	udp_multicast     string // JS udpMulticast ("239.0.0.0")
	udp_multicast_ttl int    // JS udpMulticastTTL (1)
	udp_broadcast     Dyn    // JS udpBroadcast (false | true | string | []string)
	// TCP
	port            int  // JS port (null → 0 → случайный)
	urls            Dyn  // JS urls (string | []string | map[nodeID]url)
	use_hostname    bool // JS useHostname (true)
	gossip_period   int  // JS gossipPeriod (2)
	max_connections int  // JS maxConnections (32)
	max_packet_size int  // JS maxPacketSize (1 MB)
	// служебные
	host            string // адрес прослушивания (в JS — все интерфейсы)
	read_timeout_ms int    // таймаут чтения сокета в `poll()`
	debug           bool   // JS opts.debug → GOSSIP_DEBUG
}

// new_tcp_transporter_options — значения по умолчанию (tcp.js конструктор).
pub fn new_tcp_transporter_options() TcpTransporterOptions {
	return TcpTransporterOptions{
		udp_discovery:     true
		udp_port:          udp_default_port
		udp_period:        udp_default_period
		udp_reuse_addr:    true
		udp_max_discovery: 0
		udp_multicast:     udp_default_multicast
		udp_multicast_ttl: udp_default_multicast_ttl
		udp_broadcast:     Dyn(false)
		port:              0
		urls:              Dyn('')
		use_hostname:      tcp_default_use_hostname
		gossip_period:     tcp_default_gossip_period
		max_connections:   tcp_default_max_connections
		max_packet_size:   tcp_default_max_packet_size
		host:              '0.0.0.0'
		read_timeout_ms:   tcp_default_read_timeout_ms
	}
}

// tcp_transporter_options — разобрать `Dyn`-опции в структуру.
//
// Строка трактуется как `urls` (JS: `if (isString(opts)) opts = { urls: opts }`).
pub fn tcp_transporter_options(opts Dyn) TcpTransporterOptions {
	mut o := new_tcp_transporter_options()
	if opts is string {
		o.urls = opts
		return o
	}
	m := as_map(opts)
	if m.len == 0 {
		return o
	}
	if 'udpDiscovery' in m {
		o.udp_discovery = as_bool(m['udpDiscovery'])
	}
	if 'udpPort' in m {
		o.udp_port = as_int(m['udpPort'])
	}
	if 'udpBindAddress' in m {
		o.udp_bind_address = as_string(m['udpBindAddress'])
	}
	if 'udpPeriod' in m {
		o.udp_period = as_int(m['udpPeriod'])
	}
	if 'udpReuseAddr' in m {
		o.udp_reuse_addr = as_bool(m['udpReuseAddr'])
	}
	if 'udpMaxDiscovery' in m {
		o.udp_max_discovery = as_int(m['udpMaxDiscovery'])
	}
	if 'udpMulticast' in m {
		o.udp_multicast = as_string(m['udpMulticast'])
	}
	if 'udpMulticastTTL' in m {
		o.udp_multicast_ttl = as_int(m['udpMulticastTTL'])
	}
	if 'udpBroadcast' in m {
		o.udp_broadcast = m['udpBroadcast']
	}
	if 'port' in m {
		o.port = as_int(m['port'])
	}
	if 'urls' in m {
		o.urls = m['urls']
	}
	if 'useHostname' in m {
		o.use_hostname = as_bool(m['useHostname'])
	}
	if 'gossipPeriod' in m {
		o.gossip_period = as_int(m['gossipPeriod'])
	}
	if 'maxConnections' in m {
		o.max_connections = as_int(m['maxConnections'])
	}
	if 'maxPacketSize' in m {
		o.max_packet_size = as_int(m['maxPacketSize'])
	}
	if 'host' in m {
		o.host = as_string(m['host'])
	}
	if 'readTimeout' in m {
		o.read_timeout_ms = as_int(m['readTimeout'])
	}
	if 'debug' in m {
		o.debug = as_bool(m['debug'])
	}
	return o
}

// TcpEndpoint — разобранный endpoint из `opts.urls`.
pub struct TcpEndpoint {
pub:
	node_id string
	host    string
	port    int
}

// TcpTransporterHooks — точки подключения к ещё не портированному реестру.
//
// В JS транспорт обращается к `broker.registry`/`broker.registry.nodes`
// напрямую. В порте реестра ещё нет, поэтому операции, которых нет в
// `NodeCatalog`, вынесены сюда; если хук не задан, используется in-memory
// реализация на `NodeCatalog`.
pub struct TcpTransporterHooks {
pub mut:
	// get_local_node_info — JS `registry.getLocalNodeInfo(true)`: INFO-объект
	// локального узла.
	get_local_node_info ?fn () map[string]Dyn
	// get_node_info — JS `registry.getNodeInfo(nodeID)`: INFO-объект узла.
	get_node_info ?fn (node_id string) ?map[string]Dyn
	// process_node_info — JS `nodes.processNodeInfo(info)`: применить INFO.
	process_node_info ?fn (info map[string]Dyn) ?&Node
	// node_disconnected — JS `nodes.disconnected(nodeID, isReconnect)`.
	node_disconnected ?fn (node_id string, is_reconnect bool)
	// regenerate_local_raw_info — JS `registry.regenerateLocalRawInfo(full)`.
	regenerate_local_raw_info ?fn (full bool)
	// cpu_usage — JS `broker.getCpuUsage()` (средняя загрузка, %).
	cpu_usage ?fn () f64
}

// TcpDriver — реализация `TransporterDriver` для TCP-транспорта.
struct TcpDriver {
mut:
	t &TcpTransporter = unsafe { nil }
}

fn (mut d TcpDriver) connect(error_handler ?TransporterErrorHandler) ! {
	d.t.connect(error_handler)!
}

fn (mut d TcpDriver) disconnect() ! {
	d.t.disconnect()!
}

fn (mut d TcpDriver) subscribe(cmd string, node_id string) ! {
	d.t.subscribe(cmd, node_id)!
}

fn (mut d TcpDriver) subscribe_balanced_request(action string) ! {
	d.t.subscribe_balanced_request(action)!
}

fn (mut d TcpDriver) subscribe_balanced_event(event string, group string) ! {
	d.t.subscribe_balanced_event(event, group)!
}

fn (mut d TcpDriver) send(topic string, data []u8, meta Dyn) ! {
	d.t.send_packet(topic, data, meta)!
}

// TcpTransportWriterListener — слушатель ошибок/закрытия `TcpWriter`.
struct TcpTransportWriterListener {
mut:
	t &TcpTransporter = unsafe { nil }
}

fn (mut l TcpTransportWriterListener) on_error(err IError, node_id string) {
	l.t.log_debug("TCP client error on '${node_id}': ${err.msg()}")
	l.t.nodes_disconnected(node_id, false)
}

fn (mut l TcpTransportWriterListener) on_end(node_id string) {
	l.t.log_debug("TCP connection ended with '${node_id}'")
	l.t.nodes_disconnected(node_id, false)
}

// TcpTransportUdpListener — слушатель UDP-обнаружения.
struct TcpTransportUdpListener {
mut:
	t &TcpTransporter = unsafe { nil }
}

fn (mut l TcpTransportUdpListener) on_message(node_id string, address string, port int) {
	l.t.process_discovered_node(node_id, address, port)
}

// TcpTransporter — TCP-транспорт (JS `class TcpTransporter extends Transporter`).
@[heap]
pub struct TcpTransporter {
	TransporterBase
pub mut:
	options    TcpTransporterOptions
	nodes      &NodeCatalog = unsafe { nil }
	reader     &TcpReader = unsafe { nil }
	writer     &TcpWriter = unsafe { nil }
	udp_server &UdpBroadcaster = unsafe { nil }
	tcp_hooks  TcpTransporterHooks
	// gossip_timer — JS `gossipTimer != null`; сам шаг делает `poll()`.
	gossip_timer bool
	gossip_debug bool
	// last_gossip_ms — время последнего gossip-шага (для `poll`).
	last_gossip_ms i64
	// endpoints — разобранные `opts.urls` (в JS — только офлайн-узлы).
	endpoints []TcpEndpoint
	// processed_discoveries — сколько записей `udp_server.discovered` уже
	// обработано (в JS событие 'message' приходит само).
	processed_discoveries int
}

// new_tcp_transporter — конструктор (JS: `new TcpTransporter(opts)`).
pub fn new_tcp_transporter(opts ?Dyn) &TcpTransporter {
	mut t := &TcpTransporter{
		TransporterBase: *new_transporter_base(none)
		nodes:           new_node_catalog()
	}
	raw := if o := opts { o } else { Dyn(map[string]Dyn{}) }
	t.options = tcp_transporter_options(raw)
	t.gossip_debug = t.options.debug
	t.TransporterBase.opts = raw
	t.TransporterBase.driver = &TcpDriver{
		t: t
	}
	return t
}

// init — инициализация транспорта (JS: `init(transit, messageHandler, afterConnect)`).
//
// В отличие от JS, обработчик и `afterConnect` ставятся отдельно
// (`set_message_handler`/`set_after_connect` базового класса).
pub fn (mut t TcpTransporter) init(transit Dyn) {
	t.TransporterBase.init(transit)
	if t.node_id != '' {
		t.ensure_local_node()
	}
}

// ensure_local_node — вернуть локальный узел, создав его при необходимости.
//
// В JS `nodes.localNode` создаёт реестр; в порте реестра нет, поэтому узел
// создаётся здесь (id — `node_id` транспорта либо `get_node_id()`).
fn (mut t TcpTransporter) ensure_local_node() &Node {
	if t.nodes.local_node != unsafe { nil } {
		return t.nodes.local_node
	}
	id := if t.node_id != '' { t.node_id } else { get_node_id() }
	mut n := new_node(id)
	n.local = true
	n.port = t.options.port
	t.nodes.add_local_node(n)
	return n
}

// local_node — локальный узел (JS: `getLocalNodeInfo()`).
pub fn (t &TcpTransporter) local_node() &Node {
	return t.nodes.local_node
}

// connect — запустить TCP/UDP-серверы и таймеры
// (JS: `connect()` — цепочка `loadUrls → startTcpServer → startUdpServer →
// startTimers → onConnected`).
pub fn (mut t TcpTransporter) connect(error_handler ?TransporterErrorHandler) ! {
	_ = error_handler
	t.load_urls()!
	t.start_tcp_server()!
	t.start_udp_server()!
	t.start_timers()

	t.log_info('TCP Transporter started.')
	t.connected = true

	// Открытый TCP-порт мог быть случайным — переносим его в локальный узел.
	mut local := t.ensure_local_node()
	local.port = t.options.port

	// Порт изменился → INFO локального узла нужно перегенерировать.
	t.regenerate_local_raw_info(true)

	t.TransporterBase.on_connected(false)!
}

// start_tcp_server — создать writer/reader и начать слушать порт
// (JS: `startTcpServer()`).
fn (mut t TcpTransporter) start_tcp_server() ! {
	t.writer = new_tcp_writer(Dyn(t), TcpWriterOpts{
		max_connections: t.options.max_connections
	})
	t.writer.hooks.get_node = fn [t] (node_id string) ?&Node {
		return t.get_node(node_id)
	}
	t.writer.hooks.get_node_address = fn [t] (node &Node) string {
		return t.node_address(node)
	}
	t.writer.hooks.send_hello = fn [mut t] (node_id string) ! {
		t.send_hello(node_id)!
	}
	t.writer.add_listener(TcpWriterListener(TcpTransportWriterListener{
		t: t
	}))

	t.reader = new_tcp_reader(Dyn(t), TcpReaderOpts{
		port:            t.options.port
		max_packet_size: t.options.max_packet_size
		max_connections: t.options.max_connections
		host:            t.options.host
	})
	t.reader.read_timeout_ms = t.options.read_timeout_ms
	t.reader.hooks.on_incoming = fn [mut t] (typ string, msg []u8, conn &net.TcpConn) {
		t.receive_from(typ, msg, conn)
	}

	port := t.reader.listen()!
	t.options.port = port
}

// start_udp_server — создать и привязать UDP-обнаружение
// (JS: `startUdpServer()`).
fn (mut t TcpTransporter) start_udp_server() ! {
	t.udp_server = new_udp_broadcaster(UdpBroadcasterOpts{
		udp_discovery:     t.options.udp_discovery
		udp_port:          t.options.udp_port
		udp_bind_address:  t.options.udp_bind_address
		udp_period:        t.options.udp_period
		udp_reuse_addr:    t.options.udp_reuse_addr
		udp_max_discovery: t.options.udp_max_discovery
		udp_multicast:     t.options.udp_multicast
		udp_multicast_ttl: t.options.udp_multicast_ttl
		udp_broadcast:     t.options.udp_broadcast
		port:              t.options.port
		namespace:         t.namespace()
		node_id:           t.node_id
	})
	t.udp_server.add_listener(UdpBroadcasterListener(TcpTransportUdpListener{
		t: t
	}))
	t.udp_server.bind()!
}

// start_timers — включить gossip (JS: `startTimers()` + `setInterval`).
//
// Сам шаг выполняет `poll(now_ms)`; здесь только сбрасывается отметка.
pub fn (mut t TcpTransporter) start_timers() {
	t.gossip_timer = true
	t.last_gossip_ms = 0
}

// stop_timers — выключить gossip (JS: `stopTimers()`).
pub fn (mut t TcpTransporter) stop_timers() {
	t.gossip_timer = false
}

// gossip_period_ms — период gossip в миллисекундах
// (JS: `Math.max(opts.gossipPeriod, 1) * 1000`).
pub fn (t &TcpTransporter) gossip_period_ms() int {
	period := if t.options.gossip_period > 0 { t.options.gossip_period } else { 1 }
	return period * 1000
}

// poll — один шаг «событийного цикла» транспорта.
//
// Заменяет сразу три вещи из JS: приём новых TCP-соединений (событие
// 'connection'), чтение сокетов (события 'data') и `setInterval` gossip.
// `now_ms` — текущее время в миллисекундах (`time.sys_mono_now()/1e6` или
// любое монотонное значение); возвращает число обработанных входящих кадров
// и UDP-сообщений.
pub fn (mut t TcpTransporter) poll(now_ms i64) int {
	mut handled := 0

	if t.reader != unsafe { nil } {
		handled += t.reader.accept_pending(1)
		handled += t.reader.poll(t.options.read_timeout_ms)
	}

	if t.udp_server != unsafe { nil } {
		handled += t.udp_server.poll(0)
		// В JS обработчик события 'message' вызывает сам UdpServer;
		// здесь обрабатываем накопленные находки явно.
		for t.processed_discoveries < t.udp_server.discovered.len {
			d := t.udp_server.discovered[t.processed_discoveries]
			t.processed_discoveries++
			t.process_discovered_node(d.node_id, d.address, d.port)
		}
		if t.processed_discoveries == t.udp_server.discovered.len {
			t.udp_server.discovered.clear()
			t.processed_discoveries = 0
		}
	}

	if t.gossip_timer && now_ms - t.last_gossip_ms >= i64(t.gossip_period_ms()) {
		t.last_gossip_ms = now_ms
		t.gossip_tick()
	}

	return handled
}

// gossip_tick — один шаг gossip-таймера (тело JS-колбэка `setInterval`):
// обновить локальный CPU и разослать GOSSIP_REQ.
pub fn (mut t TcpTransporter) gossip_tick() {
	t.update_local_cpu()
	t.send_gossip_request()
}

// update_local_cpu — JS: `getLocalNodeInfo().updateLocalInfo(broker.getCpuUsage)`.
pub fn (mut t TcpTransporter) update_local_cpu() {
	if t.nodes.local_node == unsafe { nil } {
		return
	}
	if f := t.tcp_hooks.cpu_usage {
		mut node := t.nodes.local_node
		node.update_local_info(f)
	}
}

// process_discovered_node — обработчик UDP-обнаружения
// (JS: `udpServer.on("message", ...)` в `startUdpServer`).
pub fn (mut t TcpTransporter) process_discovered_node(node_id string, address string, port int) {
	if node_id == '' || node_id == t.node_id {
		return
	}
	if t.nodes.has(node_id) {
		mut node := t.nodes.get(node_id) or { return }
		if !node.available {
			node.port = port
			node.hostname = address
			if node.ip_list.index(address) == -1 {
				mut list := []string{}
				list << address
				list << node.ip_list
				node.ip_list = list
			}
		}
		node.udp_address = address
		return
	}
	mut node := t.add_offline_node(node_id, address, port)
	node.udp_address = address
}

// add_offline_node — зарегистрировать неизвестный узел как офлайн
// (JS: `addOfflineNode(id, address, port)`).
pub fn (mut t TcpTransporter) add_offline_node(id string, address string, port int) &Node {
	mut node := new_node(id)
	node.local = false
	node.hostname = address
	node.ip_list = [address]
	node.port = port
	node.available = false
	node.seq = 0
	node.offline_since = node_uptime()
	t.nodes.add(id, node)
	return node
}

// get_node — узел по id (JS: `getNode(nodeID)`).
pub fn (t &TcpTransporter) get_node(node_id string) ?&Node {
	return t.nodes.get(node_id)
}

// node_address — адрес узла для исходящего соединения
// (JS: `getNodeAddress(node)`): udpAddress → hostname → первый IP.
pub fn (t &TcpTransporter) node_address(node &Node) string {
	if node.udp_address != '' {
		return node.udp_address
	}
	if t.options.use_hostname && node.hostname != '' {
		return node.hostname
	}
	if node.ip_list.len > 0 {
		return node.ip_list[0]
	}
	return ''
}

// send_hello — отправить GOSSIP_HELLO узлу (JS: `sendHello(nodeID)`).
pub fn (mut t TcpTransporter) send_hello(node_id string) ! {
	if !t.nodes.has(node_id) {
		return IError(moleculer_server_error("Missing node info for '${node_id}'", 500,
			'SERVER_ERROR', map[string]Dyn{}))
	}
	local := t.ensure_local_node()
	mut payload := map[string]Dyn{}
	payload['host'] = Dyn(t.node_address(local))
	payload['port'] = Dyn(local.port)
	if t.gossip_debug {
		t.log_info('----- HELLO ${t.node_id} -> ${node_id} -----')
	}
	packet := new_packet(packet_gossip_hello, node_id, Dyn(payload))
	t.publish(packet) or {
		t.log_debug('Unable to send Gossip HELLO packet to ${node_id}.')
	}
}

// receive_from — обработка входящего кадра (JS: `receive(cmd, data, socket)`).
pub fn (mut t TcpTransporter) receive_from(cmd string, data []u8, conn &net.TcpConn) {
	if cmd == packet_gossip_hello {
		t.process_gossip_hello(data, conn)
	} else if cmd == packet_gossip_req {
		t.process_gossip_request(data)
	} else if cmd == packet_gossip_res {
		t.process_gossip_response(data)
	} else {
		t.incoming_message(cmd, data) or {}
	}
}

// process_gossip_hello — входящий GOSSIP_HELLO (JS: `processGossipHello`).
pub fn (mut t TcpTransporter) process_gossip_hello(msg []u8, conn &net.TcpConn) {
	packet := t.deserialize(packet_gossip_hello, msg) or {
		t.log_warn('Invalid incoming GOSSIP_HELLO packet.')
		t.log_debug('Content: ${msg.bytestr()}')
		return
	}
	payload := as_map(packet.payload)
	node_id := as_string(payload['sender'])
	if t.gossip_debug {
		t.log_info('----- HELLO ${t.node_id} <- ${node_id} -----')
	}
	if node_id == '' {
		t.log_warn('Invalid incoming GOSSIP_HELLO packet.')
		t.log_debug('Content: ${msg.bytestr()}')
		return
	}
	// Отличие от JS: узел создаётся и сразу получает udpAddress (в JS чтение
	// `node.udpAddress` у неизвестного узла бросало TypeError).
	mut node := t.nodes.get(node_id) or {
		t.add_offline_node(node_id, as_string(payload['host']), as_int(payload['port']))
	}
	if node.udp_address == '' {
		node.udp_address = conn.peer_ip() or { '' }
	}
}

// send_gossip_request — разослать GOSSIP_REQ (JS: `sendGossipRequest`).
pub fn (mut t TcpTransporter) send_gossip_request() {
	list := t.nodes.to_array()
	if list.len <= 1 {
		return
	}

	mut online := map[string]Dyn{}
	mut offline := map[string]Dyn{}
	mut online_list := []&Node{}
	mut offline_list := []&Node{}

	for node in list {
		if !node.available {
			if node.seq > 0 {
				offline[node.id] = Dyn(node.seq)
			}
			offline_list << node
		} else {
			mut row := []Dyn{}
			row << Dyn(node.seq)
			row << Dyn(node.cpu_seq)
			row << Dyn(node.cpu)
			online[node.id] = Dyn(row)
			if !node.local {
				online_list << node
			}
		}
	}

	mut payload := map[string]Dyn{}
	if online.len > 0 {
		payload['online'] = Dyn(online)
	}
	if offline.len > 0 {
		payload['offline'] = Dyn(offline)
	}

	if online_list.len > 0 {
		t.send_gossip_to_random_endpoint(payload, online_list)
	}
	if offline_list.len > 0 {
		ratio := f64(offline_list.len) / f64(online_list.len + 1)
		if ratio >= 1.0 || random(0, 1) < ratio {
			t.send_gossip_to_random_endpoint(payload, offline_list)
		}
	}
}

// send_gossip_to_random_endpoint — GOSSIP_REQ случайному узлу из списка
// (JS: `sendGossipToRandomEndpoint(data, endpoints)`).
pub fn (mut t TcpTransporter) send_gossip_to_random_endpoint(data map[string]Dyn,
	endpoints []&Node) {
	if endpoints.len == 0 {
		return
	}
	ep := if endpoints.len == 1 {
		endpoints[0]
	} else {
		endpoints[random_int(0, endpoints.len - 1)]
	}
	packet := new_packet(packet_gossip_req, ep.id, Dyn(data))
	if t.gossip_debug {
		t.log_info('----- REQUEST ${t.node_id} -> ${ep.id} -----')
	}
	t.publish(packet) or { t.log_debug('Unable to send Gossip packet to ${ep.id}.') }
}

// process_gossip_request — входящий GOSSIP_REQ (JS: `processGossipRequest`).
pub fn (mut t TcpTransporter) process_gossip_request(msg []u8) {
	packet := t.deserialize(packet_gossip_req, msg) or {
		t.log_warn('Invalid incoming GOSSIP_REQ packet.')
		t.log_debug('Content: ${msg.bytestr()}')
		return
	}
	payload := as_map(packet.payload)
	if t.gossip_debug {
		t.log_info('----- REQUEST ${t.node_id} <- ${as_string(payload['sender'])} -----')
	}

	online_map := as_map(payload['online'])
	offline_map := as_map(payload['offline'])

	mut response_online := map[string]Dyn{}
	mut response_offline := map[string]Dyn{}

	mut list := t.nodes.to_array()
	for mut node in list {
		online_row := as_array(online_map[node.id])
		offline_val := if node.id in offline_map { as_int(offline_map[node.id]) } else { 0 }
		has_offline := offline_val != 0

		mut seq := 0
		mut cpu_seq := 0
		mut cpu := 0
		if has_offline {
			seq = offline_val
		} else if online_row.len > 0 {
			seq = as_int(online_row[0])
			if online_row.len > 1 {
				cpu_seq = as_int(online_row[1])
			}
			if online_row.len > 2 {
				cpu = as_int(online_row[2])
			}
		}

		if seq == 0 || seq < node.seq {
			// У нас более свежая информация или запрашивающий её не знает.
			if node.available {
				mut row := []Dyn{}
				row << Dyn(t.node_info_map(node.id))
				row << Dyn(node.cpu_seq)
				row << Dyn(node.cpu)
				response_online[node.id] = Dyn(row)
			} else {
				response_offline[node.id] = Dyn(node.seq)
			}
			continue
		}

		if has_offline {
			// Запрашивающий считает узел OFFLINE.
			if !node.available {
				if seq > node.seq {
					node.seq = seq
				}
				continue
			} else if !node.local {
				// Мы знаем его как online — переводим в offline.
				t.nodes_disconnected(node.id, false)
				node.seq = seq
			} else {
				// Запрашивающий считает offline НАС. Отвечаем, что мы online,
				// и увеличиваем seq, чтобы он обновил запись.
				node.seq = seq + 1
				mut row := []Dyn{}
				row << Dyn(t.local_node_info_map())
				row << Dyn(node.cpu_seq)
				row << Dyn(node.cpu)
				response_online[node.id] = Dyn(row)
			}
		} else if online_row.len > 0 {
			// Запрашивающий считает узел ONLINE.
			if node.available {
				if cpu_seq > node.cpu_seq {
					mut hb := map[string]Dyn{}
					hb['cpu'] = Dyn(cpu)
					hb['cpuSeq'] = Dyn(cpu_seq)
					node.heartbeat(hb)
				} else if cpu_seq < node.cpu_seq {
					mut row := []Dyn{}
					row << Dyn(node.cpu_seq)
					row << Dyn(node.cpu)
					response_online[node.id] = Dyn(row)
				}
			}
		}
	}

	if response_online.len == 0 && response_offline.len == 0 {
		if t.gossip_debug {
			t.log_info('----- EMPTY RESPONSE ${t.node_id} -> ${as_string(payload['sender'])} -----')
		}
		return
	}

	mut response := map[string]Dyn{}
	if response_online.len > 0 {
		response['online'] = Dyn(response_online)
	}
	if response_offline.len > 0 {
		response['offline'] = Dyn(response_offline)
	}

	sender_id := as_string(payload['sender'])
	if !t.nodes.has(sender_id) {
		return
	}
	if t.gossip_debug {
		t.log_info('----- RESPONSE ${t.node_id} -> ${sender_id} -----')
	}
	rsp := new_packet(packet_gossip_res, sender_id, Dyn(response))
	t.publish(rsp) or {}
}

// process_gossip_response — входящий GOSSIP_RES (JS: `processGossipResponse`).
pub fn (mut t TcpTransporter) process_gossip_response(msg []u8) {
	packet := t.deserialize(packet_gossip_res, msg) or {
		t.log_warn('Invalid incoming GOSSIP_RES packet.')
		t.log_debug('Content: ${msg.bytestr()}')
		return
	}
	payload := as_map(packet.payload)
	if t.gossip_debug {
		t.log_info('----- RESPONSE ${t.node_id} <- ${as_string(payload['sender'])} -----')
	}

	online_map := as_map(payload['online'])
	for node_id, row_val in online_map {
		if node_id == t.node_id {
			continue
		}
		row := as_array(row_val)
		if row.len == 0 {
			continue
		}
		mut info := map[string]Dyn{}
		mut cpu := 0
		mut cpu_seq := 0
		if row.len == 1 {
			info = as_map(row[0])
		} else if row.len == 2 {
			cpu_seq = as_int(row[0])
			cpu = as_int(row[1])
		} else if row.len == 3 {
			info = as_map(row[0])
			cpu_seq = as_int(row[1])
			cpu = as_int(row[2])
		}

		mut has_node := t.nodes.has(node_id)
		mut node := &Node(unsafe { nil })
		if has_node {
			node = t.nodes.get(node_id) or { &Node(unsafe { nil }) }
		}
		if info.len > 0 && (!has_node || node.seq < as_int(info['seq'])) {
			// Узел неизвестен или у нас меньший seq — применяем INFO.
			info['sender'] = Dyn(node_id)
			if n := t.process_node_info(info) {
				node = n
				has_node = true
			}
		}
		if has_node && cpu_seq > 0 && cpu_seq > node.cpu_seq {
			mut hb := map[string]Dyn{}
			hb['cpu'] = Dyn(cpu)
			hb['cpuSeq'] = Dyn(cpu_seq)
			node.heartbeat(hb)
		}
	}

	offline_map := as_map(payload['offline'])
	for node_id, seq_val in offline_map {
		if node_id == t.node_id {
			continue
		}
		seq := as_int(seq_val)
		if !t.nodes.has(node_id) {
			continue
		}
		mut node := t.nodes.get(node_id) or { continue }
		if node.seq < seq {
			if node.available {
				t.nodes_disconnected(node.id, false)
			}
			node.seq = seq
		}
	}
}

// nodes_disconnected — отметить узел отключённым
// (JS: `this.nodes.disconnected(nodeID, isReconnect)`).
pub fn (mut t TcpTransporter) nodes_disconnected(node_id string, is_reconnect bool) {
	if f := t.tcp_hooks.node_disconnected {
		f(node_id, is_reconnect)
		return
	}
	if !t.nodes.has(node_id) {
		return
	}
	mut node := t.nodes.get(node_id) or { return }
	// Отличие от JS: там `isReconnect` — только флаг в событии
	// `$node.disconnected`; сам узел помечается offline в обоих случаях.
	_ = is_reconnect
	node.disconnected()
}

// process_node_info — применить INFO-объект узла
// (JS: `this.nodes.processNodeInfo(info)`).
pub fn (mut t TcpTransporter) process_node_info(info map[string]Dyn) ?&Node {
	if f := t.tcp_hooks.process_node_info {
		res := f(info)
		// В JS каталог узлов транспорта — ТОТ ЖЕ объект, что у реестра
		// (`this.nodes = this.registry.nodes`), поэтому обновление реестра
		// автоматически видно gossip-таймеру. Здесь каталоги разные, и без
		// этой синхронизации узел знает соседа, но `sendGossipRequest`
		// не видит второго узла в списке и никогда не рассылает GOSSIP_REQ.
		if node := res {
			id := node.id
			if t.nodes.has(id) {
				mut n := t.nodes.get(id) or { return res }
				n.update(info, false)
				n.available = true
			} else {
				mut n := new_node(id)
				n.update(info, false)
				n.available = true
				t.nodes.add(id, n)
			}
		}
		return res
	}
	id := as_string(info['id'])
	if id == '' {
		return none
	}
	if t.nodes.has(id) {
		mut node := t.nodes.get(id) or { return none }
		node.update(info, false)
		node.available = true
		return node
	}
	mut node := new_node(id)
	node.update(info, false)
	node.available = true
	t.nodes.add(id, node)
	return node
}

// node_info_map — INFO-объект узла (JS: `registry.getNodeInfo(nodeID)`).
pub fn (t &TcpTransporter) node_info_map(node_id string) map[string]Dyn {
	if f := t.tcp_hooks.get_node_info {
		if info := f(node_id) {
			return info
		}
	}
	if !t.nodes.has(node_id) {
		return map[string]Dyn{}
	}
	node := t.nodes.get(node_id) or { return map[string]Dyn{} }
	return tcp_node_info(node)
}

// local_node_info_map — INFO-объект локального узла
// (JS: `registry.getLocalNodeInfo(true)`).
pub fn (t &TcpTransporter) local_node_info_map() map[string]Dyn {
	if f := t.tcp_hooks.get_local_node_info {
		return f()
	}
	if t.nodes.local_node == unsafe { nil } {
		return map[string]Dyn{}
	}
	return tcp_node_info(t.nodes.local_node)
}

// regenerate_local_raw_info — перегенерировать `rawInfo` локального узла
// (JS: `registry.regenerateLocalRawInfo(full)`).
pub fn (mut t TcpTransporter) regenerate_local_raw_info(full bool) {
	if f := t.tcp_hooks.regenerate_local_raw_info {
		f(full)
		return
	}
	if t.nodes.local_node == unsafe { nil } {
		return
	}
	t.nodes.local_node.raw_info = t.local_node_info_map()
}

// tcp_node_info — минимальный INFO-объект из `Node` (фолбэк без реестра).
fn tcp_node_info(node &Node) map[string]Dyn {
	mut info := node.raw_info.clone()
	info['id'] = Dyn(node.id)
	info['seq'] = Dyn(node.seq)
	info['port'] = Dyn(node.port)
	info['hostname'] = Dyn(node.hostname)
	info['available'] = Dyn(node.available)
	info['cpu'] = Dyn(node.cpu)
	info['cpuSeq'] = Dyn(node.cpu_seq)
	mut ip_list := []Dyn{}
	for ip in node.ip_list {
		ip_list << Dyn(ip)
	}
	info['ipList'] = Dyn(ip_list)
	return info
}

// load_urls — разобрать `opts.urls` и зарегистрировать офлайн-узлы
// (JS: `loadUrls()`).
pub fn (mut t TcpTransporter) load_urls() ! {
	urls := t.options.urls
	if urls is string {
		if urls == '' {
			return
		}
	}
	if urls is []Dyn {
		if urls.len == 0 {
			return
		}
	}

	mut list := []string{}
	if urls is string {
		if urls.starts_with('file://') {
			fname := urls.replace('file://', '')
			t.log_debug("Load nodes list from file '${fname}'...")
			content := os.read_file(fname)!
			text := content.trim_space()
			if text != '' {
				if text.starts_with('{') || text.starts_with('[') {
					parsed := json_decode_any(text)!
					list = tcp_urls_from_dyn(parsed)
				} else {
					for line in text.split_into_lines() {
						list << line.trim_space()
					}
				}
			}
		} else {
			for part in urls.split(',') {
				list << part.trim_space()
			}
		}
	} else {
		list = tcp_urls_from_dyn(urls)
	}

	for url in list {
		t.add_endpoint(url)
	}
}

// add_endpoint — разобрать один endpoint вида `tcp://host:port/nodeID`
// (тело `urls.map(...)` из `loadUrls`).
pub fn (mut t TcpTransporter) add_endpoint(url string) {
	mut s := url.trim_space()
	if s == '' {
		return
	}
	if s.starts_with('tcp://') {
		s = s.replace('tcp://', '')
	}
	parts := s.split('/')
	if parts.len != 2 {
		t.log_warn('Invalid endpoint URL. Missing nodeID. URL: ${s}')
		return
	}
	u := parts[0].split(':')
	if u.len < 2 {
		t.log_warn('Invalid endpoint URL. Missing port. URL: ${s}')
		return
	}
	node_id := parts[1]
	port := u[u.len - 1].int()
	mut host_parts := []string{}
	for i in 0 .. u.len - 1 {
		host_parts << u[i]
	}
	host := host_parts.join(':')

	t.endpoints << TcpEndpoint{
		node_id: node_id
		host:    host
		port:    port
	}

	if node_id == t.node_id {
		// Порт своего узла читается из urls.
		if t.options.port == 0 {
			t.options.port = port
		}
	} else {
		t.add_offline_node(node_id, host, port)
	}
}

// tcp_urls_from_dyn — привести `Dyn` со списком/объектом urls к `[]string`.
//
// JS: строка → `split(",")`, объект `{nodeID: url}` → `"${url}/${nodeID}"`,
// массив — как есть.
fn tcp_urls_from_dyn(urls Dyn) []string {
	mut list := []string{}
	if urls is []Dyn {
		for item in urls {
			list << as_string(item)
		}
		return list
	}
	if urls is string {
		for part in urls.split(',') {
			list << part.trim_space()
		}
		return list
	}
	m := as_map(urls)
	if m.len > 0 {
		mut keys := m.keys()
		keys.sort()
		for k in keys {
			list << '${as_string(m[k])}/${k}'
		}
	}
	return list
}

// disconnect — закрыть серверы и сокеты (JS: `disconnect()`).
pub fn (mut t TcpTransporter) disconnect() ! {
	t.connected = false
	t.stop_timers()
	if t.reader != unsafe { nil } {
		t.reader.close()
	}
	if t.writer != unsafe { nil } {
		t.writer.close()
	}
	if t.udp_server != unsafe { nil } {
		t.udp_server.close()
	}
}

// subscribe — подписка не нужна (JS: `subscribe()` → `Promise.resolve()`).
pub fn (mut t TcpTransporter) subscribe(cmd string, node_id string) ! {
	_ = cmd
	_ = node_id
}

// subscribe_balanced_request — не реализовано в JS (no-op).
pub fn (mut t TcpTransporter) subscribe_balanced_request(action string) ! {
	_ = action
}

// subscribe_balanced_event — не реализовано в JS (no-op).
pub fn (mut t TcpTransporter) subscribe_balanced_event(event string, group string) ! {
	_ = event
	_ = group
}

// publish — отправить пакет (JS: `publish(packet)`).
//
// Пакеты без адресата и пакеты неизвестного типа игнорируются, как в JS.
pub fn (mut t TcpTransporter) publish(packet Packet) ! {
	if packet.target == '' || !tcp_publishable_type(packet.typ) {
		return
	}
	mut p := packet
	data := t.serialize(mut p)!
	return t.send_packet(p.typ, data, Dyn(map[string]Dyn{
		'packet': Dyn(p)
	}))
}

// send_packet — записать сериализованный пакет в сокет узла
// (JS: `send(topic, data, { packet })`).
pub fn (mut t TcpTransporter) send_packet(topic string, data []u8, meta Dyn) ! {
	_ = topic
	if t.writer == unsafe { nil } {
		return IError(transporter_not_implemented('connect'))
	}
	m := as_map(meta)
	packet := as_packet(m['packet'])
	// База (`TransporterBase.prepublish` → `publish`) вызывает свой `publish`,
	// а не TCP-овский: у V нет виртуальных вызовов. Поэтому фильтр
	// непубликуемых типов из `tcp.js` повторён здесь — иначе в сокет уходили бы
	// INFO/DISCOVER/HEARTBEAT и `resolve_packet_id` падал бы с
	// `Unsupported packet type (DISCOVER)!`.
	if !tcp_publishable_type(packet.typ) {
		return
	}
	packet_id := resolve_packet_id(packet.typ)!
	t.writer.send(packet.target, packet_id, data) or {
		t.nodes_disconnected(packet.target, true)
		return err
	}
}

// as_packet — развернуть `Dyn` в `Packet` (в мете `send` лежит `Dyn(packet)`).
fn as_packet(v Dyn) Packet {
	if v is Packet {
		return v
	}
	return new_packet('', '', Dyn(map[string]Dyn{}))
}

// tcp_publishable_type — типы, которые TCP-транспорт отправляет
// (список из `publish()` в tcp.js).
fn tcp_publishable_type(typ string) bool {
	return typ == packet_type_event || typ == packet_type_ping || typ == packet_type_pong
		|| typ == packet_type_request || typ == packet_type_response
		|| typ == packet_gossip_req || typ == packet_gossip_res || typ == packet_gossip_hello
}

// wire_registry_hooks — связать транспорт с реестром брокера
// (JS: `this.registry = broker.registry; this.nodes = this.registry.nodes`
// в `TcpTransporter.init`).
//
// Зачем: в JS каталог узлов у транспорта и реестра — ОДИН объект, поэтому
// обработка GOSSIP_RES автоматически наполняет реестр сервисами соседей.
// В V каталоги разные, и без этих швов узел видит соседа по HELLO, но не
// узнаёт ни его INFO, ни его сервисов.
pub fn (mut t TcpTransporter) wire_registry_hooks(r &BrokerRegistry) {
	t.tcp_hooks = TcpTransporterHooks{
		get_local_node_info:      fn [r] () map[string]Dyn {
			mut rr := r
			return rr.get_local_node_info()
		}
		get_node_info:            fn [r] (node_id string) ?map[string]Dyn {
			mut rr := r
			return rr.get_node_info(node_id)
		}
		process_node_info:        fn [r] (info map[string]Dyn) ?&Node {
			mut rr := r
			rr.process_node_info(info) or { return none }
			sender := as_string(info['sender'] or { Dyn('') })
			return rr.get_node(sender)
		}
		node_disconnected:        fn [r] (node_id string, is_reconnect bool) {
			mut rr := r
			rr.disconnect_node(node_id, is_reconnect)
		}
		regenerate_local_raw_info: fn [r] (full bool) {
			mut rr := r
			rr.regenerate_local_raw_info(full, false)
		}
		cpu_usage:                fn [r] () f64 {
			_ = r
			// TODO(port): `broker.getCpuUsage()` в порте не реализован.
			return 0.0
		}
	}
}
