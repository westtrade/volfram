module volfram

// Порт `src/registry/discoverers/redis.js` (478 строк) из MoleculerJS v0.15.2.
//
// RedisDiscoverer — обнаружение узлов через Redis: heartbeat-ключи с TTL,
// INFO-ключи, полное (`MGET`) и ленивое (только имена ключей) сканирование,
// удаление пропавших узлов и таймер обновления INFO-ключа.
//
// Отличия от оригинала, неизбежные в V:
//   * пакета `ioredis` нет — обмен идёт через контракт
//     `RedisDiscovererClient` (`get`, `setex`, `del`, `expire`, `keys`, `mget`,
//     `quit`). `scanStream` заменён на `keys(pattern)` (в реальном клиенте —
//     `SCAN MATCH`); `mgetBuffer` — на `mget` с пустым буфером для промаха;
//   * `Broker`/`Registry`/`Transit` не портированы: нужные данные приходят из
//     `DiscovererHost` (nodeID, namespace, instanceID, метрики, логгер,
//     `getLocalNodeInfo`, `transit.connected`, `makeBalancedSubscriptions`);
//     `registry.nodes.list(...)` — через хук `hooks.nodes` базы;
//   * `setInterval(recreateInfoUpdateTimer)` заменён на `poll(now_ms)`/`tick()`:
//     момент следующего `EXPIRE INFO_KEY` хранится в `next_info_update_ms`;
//   * события клиента (`connect`/`reconnecting`/`error`) вызываются явно:
//     `on_connect()`, `on_reconnecting()`, `on_error(msg)`;
//   * `broadcastLocal("$discoverer.error", ...)` заменён массивом `events`;
//   * логгер заменён буферами `warnings` (поле базы), `debugs`, `infos`,
//     `errors`; записи дублируются в `DiscovererLogger`, если он задан;
//   * `Serializer.resolve(opts.serializer)` не используется: по умолчанию
//     `DefaultPortSerializer` (JSON), иное — через `serializer`; остальные
//     сериализаторы Moleculer — TODO(port);
//   * `randomInt(fullCheck - 1)` (lodash) → `rand.intn(full_check - 1)`;
//   * `instanceID.substring(0, 8)` режет байты UTF-8, а не UTF-16 code units.
//
// TODO(port): реальный клиент ioredis (кластер, monitor, reconnect-события),
// `Serializer.resolve` для CBOR/MsgPack/Notepack/JSON-Ext, `Registry`/
// `ServiceBroker`/`Transit` вместо `DiscovererHost` и хуков.

import rand
import time

// DiscovererLogger — минимальный логгер обнаружителя (JS `broker.getLogger`).
pub interface DiscovererLogger {
	debug(msg string)
	info(msg string)
	warn(msg string)
	error(msg string)
}

// DiscovererMetrics — минимальный реестр метрик обнаружителя.
pub interface DiscovererMetrics {
	register(name string, metric_type string, opts map[string]Dyn)
	increment(name string)
	observe(name string, value f64)
}

// DiscovererHost — то, что обнаружителю нужно от брокера (JS `broker`).
pub struct DiscovererHost {
pub mut:
	node_id          string
	namespace        string
	instance_id      string
	protocol_version int = 5
	disable_balancer bool
	metrics          ?DiscovererMetrics
	logger           ?DiscovererLogger
	// get_local_node_info — аналог `broker.getLocalNodeInfo()`.
	get_local_node_info ?fn () map[string]Dyn
	// transit_connected — аналог `broker.transit.connected`.
	transit_connected ?fn () bool
	// make_balanced_subscriptions — аналог `transit.tx.makeBalancedSubscriptions()`.
	make_balanced_subscriptions ?fn () !
}

// DiscovererErrorEvent — событие `$discoverer.error` (JS `broadcastLocal`).
pub struct DiscovererErrorEvent {
pub mut:
	typ     string
	module  string = 'discoverer'
	message string
}

// discoverer_metric_counter_opts — опции counter-метрики обнаружителя.
fn discoverer_metric_counter_opts(description string) map[string]Dyn {
	return {
		'rate':        Dyn(true)
		'description': Dyn(description)
	}
}

// discoverer_metric_histogram_opts — опции histogram-метрики обнаружителя.
fn discoverer_metric_histogram_opts(description string) map[string]Dyn {
	return {
		'quantiles':   Dyn(true)
		'unit':        Dyn(unit_milliseconds)
		'description': Dyn(description)
	}
}

// RedisDiscovererClient — контракт клиента Redis для обнаружителя.
//
// `setex` — `SET key value EX seconds`; `keys` — результат `SCAN MATCH`;
// `mget` возвращает пустой `[]u8` для отсутствующего ключа (в JS — `null`).
pub interface RedisDiscovererClient {
	get(key string) ![]u8
	setex(key string, seconds i64, value []u8) !
	del(keys []string) !int
	expire(key string, seconds i64) !bool
	keys(pattern string) ![]string
	mget(keys []string) ![][]u8
	quit() !
}

// RedisDiscovererOpts — опции redis-обнаружителя (JS `opts`).
pub struct RedisDiscovererOpts {
pub mut:
	// discoverer — общие опции (heartbeatInterval и т.д.).
	discoverer DiscovererOpts
	// serializer — имя сериализатора (в порту поддержан только JSON).
	serializer string = 'JSON'
	// full_check — каждые N сканирований читать значения (JS `fullCheck`).
	full_check int = 10
	// scan_length — размер батча SCAN (JS `scanLength`).
	scan_length int = 100
	// monitor — включить monitor-режим клиента (JS `monitor`).
	monitor bool
	// redis — адрес сервера (JS `opts.redis`), его получает клиент:
	// `new Redis(this.opts.redis)` (`references/moleculer/src/registry/discoverers/redis.js:118`).
	redis string
}

// RedisDiscoverer — redis-обнаружитель (JS `class RedisDiscoverer extends BaseDiscoverer`).
@[heap]
pub struct RedisDiscoverer {
pub mut:
	DiscovererBase
	redis_opts RedisDiscovererOpts
	host       DiscovererHost
	// client — внедрённый клиент Redis.
	client ?RedisDiscovererClient
	// serializer — сериализатор пакетов.
	serializer PortSerializer
	// prefix — `MOL[-namespace]-DSCVR`.
	prefix string
	// beat_key — `<prefix>-BEAT:<nodeID>|<instanceHash>`.
	beat_key string
	// info_key — `<prefix>-INFO:<nodeID>`.
	info_key string
	// instance_hash — первые 8 символов instanceID.
	instance_hash string
	// idx — счётчик сканирований для `fullCheck`.
	idx int
	// last_info_seq / last_beat_seq — последние отправленные seq.
	last_info_seq int
	last_beat_seq int
	// reconnecting — клиент переподключается (JS `this.reconnecting`).
	reconnecting bool
	// connected — состояние соединения.
	connected bool
	// next_info_update_ms — момент следующего `EXPIRE INFO_KEY` (замена таймера).
	next_info_update_ms i64
	// debugs/infos/errors — буферы лога (`warnings` — поле базы).
	debugs []string
	infos  []string
	errors []string
	// events — события `$discoverer.error`.
	events []DiscovererErrorEvent
}

// redis_discoverer_opts_from_map — `opts` конфига → `RedisDiscovererOpts`.
//
// В JS опции уходят в конструктор как есть (`_.defaultsDeep(this.opts, {...})`,
// `references/moleculer/src/registry/discoverers/redis.js:48-70`), в V структура
// типизирована, поэтому читаются известные ключи.
pub fn redis_discoverer_opts_from_map(m map[string]Dyn) RedisDiscovererOpts {
	mut o := RedisDiscovererOpts{}
	o.discoverer = discoverer_opts_from_map(m)
	o.serializer = as_string(m['serializer'] or { Dyn('JSON') })
	o.full_check = as_int(m['fullCheck'] or { Dyn(10) })
	o.scan_length = as_int(m['scanLength'] or { Dyn(100) })
	o.monitor = as_bool(m['monitor'] or { Dyn(false) })
	o.redis = as_string(m['redis'] or { Dyn('') })
	return o
}

// new_redis_discoverer — `new RedisDiscoverer(opts)`.
pub fn new_redis_discoverer(opts RedisDiscovererOpts) &RedisDiscoverer {
	// `_.defaultsDeep` сохраняет явный 0: fullCheck: 0 отключает полный обход.
	full_check := opts.full_check
	start_idx := if full_check > 1 { rand.intn(full_check - 1) or { 0 } } else { 0 }
	mut d := &RedisDiscoverer{
		DiscovererBase: new_discoverer_base(opts.discoverer)
		redis_opts:     RedisDiscovererOpts{
			discoverer:  opts.discoverer
			serializer:  if opts.serializer == '' { 'JSON' } else { opts.serializer }
			full_check:  full_check
			scan_length: opts.scan_length
			monitor:     opts.monitor
			redis:       opts.redis
		}
		serializer:    default_port_serializer()
		idx:           start_idx
		debugs:        []string{}
		infos:         []string{}
		errors:        []string{}
		events:        []DiscovererErrorEvent{}
	}
	// В JS `heartbeatReceived` вызывает переопределённый `discoverNode` через
	// динамическую диспетчеризацию; в V встроенные методы зовут свою
	// реализацию, поэтому проставляем хуки базового типа.
	d.hooks.send_heartbeat = fn [d] (node &Node) ! {
		mut me := d
		me.send_heartbeat()!
	}
	d.hooks.discover_node = fn [d] (node_id string) ! {
		mut me := d
		me.discover_node(node_id)!
	}
	d.hooks.discover_all_nodes = fn [d] () ! {
		mut me := d
		me.discover_all_nodes()!
	}
	d.hooks.send_local_node_info = fn [d] (node_id string) ! {
		mut me := d
		me.send_local_node_info(node_id)!
	}
	return d
}

// init — `init(registry)`: ключи, сериализатор, предупреждение, метрики.
pub fn (mut d RedisDiscoverer) init(registry Dyn) {
	d.DiscovererBase.init(registry)
	if d.client == none {
		d.log_error("The 'ioredis' package is missing. Please install it with 'npm install ioredis --save' command.")
		return
	}
	d.log_warn('Redis Discoverer is an EXPERIMENTAL module. Do NOT use it in production!')

	if d.host.node_id == '' && d.local_node != unsafe { nil } {
		d.host.node_id = d.local_node.id
	}
	d.instance_hash = discoverer_instance_hash(d.host.instance_id)
	d.prefix = 'MOL' + if d.host.namespace != '' { '-' + d.host.namespace } else { '' } + '-DSCVR'
	d.beat_key = '${d.prefix}-BEAT:${d.host.node_id}|${d.instance_hash}'
	d.info_key = '${d.prefix}-INFO:${d.host.node_id}'

	d.register_moleculer_metrics()

	d.connected = true
	d.log_info('Redis Discoverer client connected.')
	if d.redis_opts.monitor {
		d.log_debug('Redis Discoverer entering monitoring mode...')
	}
	d.log_debug('Redis Discoverer created. Prefix: ${d.prefix}')
}

// on_connect — событие `connect` клиента (JS `client.on("connect")`).
pub fn (mut d RedisDiscoverer) on_connect() {
	d.connected = true
	d.log_info('Redis Discoverer client connected.')
	if d.reconnecting {
		d.reconnecting = false
		d.send_local_node_info('') or {}
	}
}

// on_reconnecting — событие `reconnecting` клиента.
pub fn (mut d RedisDiscoverer) on_reconnecting() {
	d.connected = false
	d.log_warn('Redis Discoverer client reconnecting...')
	d.reconnecting = true
	d.last_info_seq = 0
	d.last_beat_seq = 0
}

// on_error — событие `error` клиента.
pub fn (mut d RedisDiscoverer) on_error(message string) {
	d.log_error(message)
	d.events << DiscovererErrorEvent{
		typ:     client_error
		message: message
	}
}

// stop — `stop()`: остановить таймеры и закрыть клиент.
pub fn (mut d RedisDiscoverer) stop() ! {
	d.next_info_update_ms = 0
	d.DiscovererBase.stop()
	if mut cl := d.client {
		cl.quit()!
	}
}

// register_moleculer_metrics — метрики Redis-обнаружителя.
pub fn (mut d RedisDiscoverer) register_moleculer_metrics() {
	if m := d.host.metrics {
		m.register(moleculer_discoverer_redis_collect_total, 'counter',
			discoverer_metric_counter_opts('Number of Service Registry fetching from Redis'))
		m.register(moleculer_discoverer_redis_collect_time, 'histogram',
			discoverer_metric_histogram_opts('Time of Service Registry fetching from Redis'))
	}
}

// recreate_info_update_timer — замена `setTimeout(20 мин)`.
pub fn (mut d RedisDiscoverer) recreate_info_update_timer() {
	d.next_info_update_ms = time.now().unix_milli() + 20 * 60 * 1000
}

// poll — замена таймера обновления INFO-ключа.
pub fn (mut d RedisDiscoverer) poll(now_ms i64) {
	if d.next_info_update_ms <= 0 || now_ms < d.next_info_update_ms {
		return
	}
	d.next_info_update_ms = 0
	if mut cl := d.client {
		cl.expire(d.info_key, 60 * 60) or { d.log_error(err.msg()) }
	}
	d.recreate_info_update_timer()
}

// tick — `poll` по текущим часам.
pub fn (mut d RedisDiscoverer) tick() {
	d.poll(time.now().unix_milli())
}

// beat — обёртка над `DiscovererBase.beat` (обновляет CPU и шлёт heartbeat).
pub fn (mut d RedisDiscoverer) beat() ! {
	d.DiscovererBase.beat()!
}

// send_heartbeat — `sendHeartbeat()`: записать beat-ключ и собрать узлы.
//
// Ошибки, как и в JS, логируются и превращаются в событие `failedKeyScan`.
pub fn (mut d RedisDiscoverer) send_heartbeat() ! {
	start := time.ticks()
	d.send_heartbeat_inner() or {
		d.log_error('Error occurred while scanning Redis keys. ${err.msg()}')
		d.emit_error(failed_key_scan, err.msg())
	}
	d.metric_observe(moleculer_discoverer_redis_collect_time, f64(time.ticks() - start) / 1e6)
	d.metric_inc(moleculer_discoverer_redis_collect_total)
}

// send_heartbeat_inner — тело `sendHeartbeat()` без обработки ошибок.
fn (mut d RedisDiscoverer) send_heartbeat_inner() ! {
	if d.local_node == unsafe { nil } {
		return
	}
	mut cl := d.client or { return }
	seq := d.local_node.seq
	data := map[string]Dyn{
		'sender':     Dyn(d.host.node_id)
		'ver':        Dyn(d.host.protocol_version)
		'cpu':        Dyn(d.local_node.cpu)
		'seq':        Dyn(seq)
		'instanceID': Dyn(d.host.instance_id)
	}
	key := '${d.beat_key}|${seq}'
	if seq != d.last_beat_seq {
		cl.del(['${d.beat_key}|${d.last_beat_seq}']) or {}
	}
	payload := d.serializer.serialize(Dyn(data), packet_type_heartbeat)!
	timeout := if d.DiscovererBase.opts.heartbeat_timeout > 0 {
		i64(d.DiscovererBase.opts.heartbeat_timeout)
	} else {
		i64(600)
	}
	cl.setex(key, timeout, payload)!
	d.last_beat_seq = seq
	d.collect_online_nodes()!
}

// collect_online_nodes — `collectOnlineNodes()`: прочитать beat-ключи.
pub fn (mut d RedisDiscoverer) collect_online_nodes() ! {
	mut prev_nodes := d.previous_node_ids()
	mut scanned_keys := []string{}
	if mut cl := d.client {
		scanned_keys = cl.keys('${d.prefix}-BEAT:*')!
	}
	if scanned_keys.len == 0 {
		return
	}

	mut packets := []map[string]Dyn{}
	d.idx += 1
	full_check := d.redis_opts.full_check > 0 && d.idx % d.redis_opts.full_check == 0
	if full_check {
		d.idx = 0
		mut raw_values := [][]u8{}
		if mut cl := d.client {
			raw_values = cl.mget(scanned_keys)!
		}
		for i, key in scanned_keys {
			if i >= raw_values.len {
				break
			}
			info := d.parse_packet(raw_values[i], packet_type_info) or {
				d.log_warn('Unable to parse HEARTBEAT packet. ${err.msg()}')
				continue
			}
			packet := d.heartbeat_packet_from_key(key) or {
				d.log_warn('Unable to parse HEARTBEAT packet. Invalid key: ${key}')
				continue
			}
			mut merged := map[string]Dyn{}
			for k, v in packet {
				merged[k] = v
			}
			for k, v in info {
				merged[k] = v
			}
			packets << merged
		}
	} else {
		for key in scanned_keys {
			packet := d.heartbeat_packet_from_key(key) or {
				d.log_warn('Unable to parse HEARTBEAT packet. Invalid key: ${key}')
				continue
			}
			packets << packet
		}
	}

	for packet in packets {
		sender := as_string(packet['sender'] or { Dyn('') })
		if sender == '' || sender == d.host.node_id {
			continue
		}
		prev_nodes = remove_from_array(prev_nodes, sender)
		d.heartbeat_received(sender, packet)!
	}

	for node_id in prev_nodes {
		d.log_info("The node '${node_id}' is not available. Removing from registry...")
		d.remote_node_disconnected(node_id, true)!
	}
}

// heartbeat_packet_from_key — разобрать `<prefix>-BEAT:<sender>|<instanceID>|<seq>`.
fn (d &RedisDiscoverer) heartbeat_packet_from_key(key string) ?map[string]Dyn {
	marker := '${d.prefix}-BEAT:'
	if !key.starts_with(marker) {
		return none
	}
	parts := key[marker.len..].split('|')
	if parts.len < 3 {
		return none
	}
	return map[string]Dyn{
		'sender':     Dyn(parts[0])
		'instanceID': Dyn(parts[1])
		'seq':        Dyn(parts[2].int())
	}
}

// parse_packet — распаковать пакет и убедиться, что это объект.
fn (mut d RedisDiscoverer) parse_packet(raw []u8, typ string) !map[string]Dyn {
	if raw.len == 0 {
		return IError(moleculer_error('Empty packet', 500, 'INVALID_PACKET_DATA', map[string]Dyn{}))
	}
	value := d.serializer.deserialize(raw, typ)!
	if value is map[string]Dyn {
		return value
	}
	return IError(moleculer_error('Invalid packet: object expected', 500, 'INVALID_PACKET_DATA',
		map[string]Dyn{}))
}

// discover_node — `discoverNode(nodeID)`: прочитать INFO-ключ.
pub fn (mut d RedisDiscoverer) discover_node(node_id string) ! {
	mut cl := d.client or { return }
	data := cl.get('${d.prefix}-INFO:${node_id}')!
	if data.len == 0 {
		d.log_warn("No INFO for '${node_id}' node in registry.")
		return
	}
	info := d.parse_packet(data, packet_type_info) or {
		d.log_warn('Unable to parse INFO packet. ${err.msg()}')
		return
	}
	d.process_remote_node_info(node_id, info)!
}

// discover_all_nodes — `discoverAllNodes()` → `collectOnlineNodes()`.
pub fn (mut d RedisDiscoverer) discover_all_nodes() ! {
	d.collect_online_nodes()!
}

// send_local_node_info — `sendLocalNodeInfo(nodeID)`.
pub fn (mut d RedisDiscoverer) send_local_node_info(node_id string) ! {
	d.send_local_node_info_inner(node_id) or {
		d.log_error('Unable to send INFO to Redis server. ${err.msg()}')
		d.emit_error(failed_send_info, err.msg())
	}
}

// send_local_node_info_inner — тело `sendLocalNodeInfo`.
fn (mut d RedisDiscoverer) send_local_node_info_inner(node_id string) ! {
	if d.local_node == unsafe { nil } {
		return
	}
	mut info := map[string]Dyn{}
	if f := d.host.get_local_node_info {
		info = f()
	}
	mut payload := map[string]Dyn{
		'ver':    Dyn(d.host.protocol_version)
		'sender': Dyn(node_id)
	}
	for k, v in info {
		payload[k] = v
	}
	if node_id == '' && d.host.disable_balancer {
		if f := d.host.make_balanced_subscriptions {
			f()!
		}
	}
	if mut cl := d.client {
		body := d.serializer.serialize(Dyn(payload), packet_type_info)!
		cl.setex(d.info_key, 30 * 60, body)!
	}
	d.last_info_seq = d.local_node.seq
	d.recreate_info_update_timer()
	if node_id == '' {
		d.beat()!
	}
}

// local_node_disconnected — `localNodeDisconnected()`.
pub fn (mut d RedisDiscoverer) local_node_disconnected() ! {
	d.DiscovererBase.local_node_disconnected()!
	d.log_debug('Remove local node from registry...')
	if mut cl := d.client {
		cl.del([d.info_key])!
	}
	d.scan_clean(d.beat_key + '*')!
}

// scan_clean — `scanClean(match)`: удалить все ключи по шаблону.
pub fn (mut d RedisDiscoverer) scan_clean(pattern string) ! {
	mut cl := d.client or { return }
	keys := cl.keys(pattern) or {
		d.log_error("Error occured while deleting Redis keys '${pattern}'. ${err.msg()}")
		return err
	}
	if keys.len == 0 {
		return
	}
	cl.del(keys) or {
		d.log_error("Error occured while deleting Redis keys '${pattern}'. ${err.msg()}")
		return err
	}
}

// heartbeat_received — обёртка над базой (для единообразного API).
pub fn (mut d RedisDiscoverer) heartbeat_received(node_id string, payload map[string]Dyn) ! {
	d.DiscovererBase.heartbeat_received(node_id, payload)!
}

// check_remote_nodes — обёртка над базой.
pub fn (mut d RedisDiscoverer) check_remote_nodes() {
	d.DiscovererBase.check_remote_nodes()
}

// check_offline_nodes — обёртка над базой.
pub fn (mut d RedisDiscoverer) check_offline_nodes() {
	d.DiscovererBase.check_offline_nodes()
}

// on — подписка на локальное событие (обёртка над базой).
pub fn (mut d RedisDiscoverer) on(event string, handler DiscovererHandler) {
	d.DiscovererBase.on(event, handler)
}

// emit — испустить локальное событие (обёртка над базой).
pub fn (mut d RedisDiscoverer) emit(event string) {
	d.DiscovererBase.emit(event)
}

// ---- помощники ----

// previous_node_ids — `registry.nodes.list({onlyAvailable:true})` без себя.
fn (d &RedisDiscoverer) previous_node_ids() []string {
	mut out := []string{}
	if f := d.hooks.nodes {
		for node in f() {
			if node.available && node.id != d.host.node_id {
				out << node.id
			}
		}
	}
	return out
}

// discoverer_instance_hash — `instanceID.substring(0, 8)`.
fn discoverer_instance_hash(instance_id string) string {
	if instance_id.len > 8 {
		return instance_id[..8]
	}
	return instance_id
}

// emit_error — `broadcastLocal("$discoverer.error", ...)`.
fn (mut d RedisDiscoverer) emit_error(typ string, message string) {
	d.events << DiscovererErrorEvent{
		typ:     typ
		message: message
	}
}

fn (mut d RedisDiscoverer) metric_inc(name string) {
	if m := d.host.metrics {
		m.increment(name)
	}
}

fn (mut d RedisDiscoverer) metric_observe(name string, value f64) {
	if m := d.host.metrics {
		m.observe(name, value)
	}
}

fn (mut d RedisDiscoverer) log_debug(msg string) {
	d.debugs << msg
	if l := d.host.logger {
		l.debug(msg)
	}
}

fn (mut d RedisDiscoverer) log_info(msg string) {
	d.infos << msg
	if l := d.host.logger {
		l.info(msg)
	}
}

fn (mut d RedisDiscoverer) log_warn(msg string) {
	d.warnings << msg
	if l := d.host.logger {
		l.warn(msg)
	}
}

fn (mut d RedisDiscoverer) log_error(msg string) {
	d.errors << msg
	if l := d.host.logger {
		l.error(msg)
	}
}
