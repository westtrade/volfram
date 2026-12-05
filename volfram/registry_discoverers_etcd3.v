module volfram

// Порт `src/registry/discoverers/etcd3.js` (415 строк) из MoleculerJS v0.15.2.
//
// Etcd3Discoverer — обнаружение узлов через etcd3: heartbeat-ключи на lease,
// INFO-ключи на отдельном lease, полное (`getAll().buffers()`) и ленивое
// (`getAll().keys()`) сканирование, удаление пропавших узлов.
//
// Отличия от оригинала, неизбежные в V:
//   * пакета `etcd3` нет — обмен идёт через контракт `EtcdClient`
//     (`get`, `set`, `del`, `del_prefix`, `keys`, `get_prefix`, `lease`,
//     `close`) и `EtcdLease` (`grant`, `put`, `revoke`, `release`); в тестах их
//     реализует `MemoryEtcdClient`;
//   * события lease `lost` заменены явным `handle_lease_lost(kind, message)`:
//     таймеров/эмиттеров в порту нет;
//   * `Broker`/`Registry`/`Transit` не портированы: нужные данные приходят из
//     `DiscovererHost` (см. `registry_discoverers_redis.v`), `registry.nodes` —
//     через хук `hooks.nodes` базы;
//   * `broadcastLocal("$discoverer.error", ...)` заменён массивом `events`;
//   * логгер заменён буферами `warnings` (поле базы), `debugs`, `infos`,
//     `errors`; записи дублируются в `DiscovererLogger`, если он задан;
//   * `Serializer.resolve(opts.serializer)` не используется: по умолчанию
//     `DefaultPortSerializer` (JSON), иное — через `serializer`; остальные
//     сериализаторы Moleculer — TODO(port);
//   * `randomInt(fullCheck - 1)` (lodash) → `rand.intn(full_check - 1)`;
//   * `instanceID.substring(0, 8)` режет байты UTF-8, а не UTF-16 code units;
//   * `lease(60)` в оригинале — 60 секунд; TTL heartbeat-lease —
//     `heartbeatTimeout` (по умолчанию 600 с).
//
// TODO(port): реальный клиент etcd3 (watch, reconnect, lease keep-alive),
// `Serializer.resolve` для CBOR/MsgPack/Notepack/JSON-Ext, `Registry`/
// `ServiceBroker`/`Transit` вместо `DiscovererHost` и хуков.

import rand
import time

// EtcdLease — аренда etcd (JS `client.lease(ttl)`).
pub interface EtcdLease {
	id() i64
	grant() !i64
	put(key string, value []u8) !
	revoke() !
	release() !
}

// EtcdClient — контракт клиента etcd3, который использует обнаружитель.
//
// `get_prefix` — `getAll().prefix(...).buffers()` (ключ → значение);
// `keys` — `getAll().prefix(...).keys()`.
pub interface EtcdClient {
	get(key string) ![]u8
	set(key string, value []u8, lease_id ?i64) !
	del(key string) !int
	del_prefix(prefix string) !int
	keys(prefix string) ![]string
	get_prefix(prefix string) !map[string][]u8
	lease(ttl_seconds i64) !EtcdLease
	close() !
}

// Etcd3DiscovererOpts — опции etcd3-обнаружителя (JS `opts`).
pub struct Etcd3DiscovererOpts {
pub mut:
	// discoverer — общие опции (heartbeatInterval и т.д.).
	discoverer DiscovererOpts
	// serializer — имя сериализатора (в порту поддержан только JSON).
	serializer string = 'JSON'
	// full_check — каждые N сканирований читать значения (JS `fullCheck`).
	full_check int = 10
	// hosts — адреса etcd (JS `opts.etcd.hosts`).
	hosts []string
}

// Etcd3Discoverer — etcd3-обнаружитель (JS `class Etcd3Discoverer extends BaseDiscoverer`).
@[heap]
pub struct Etcd3Discoverer {
pub mut:
	DiscovererBase
	etcd_opts Etcd3DiscovererOpts
	host      DiscovererHost
	// client — внедрённый клиент etcd3.
	client ?EtcdClient
	// serializer — сериализатор пакетов.
	serializer PortSerializer
	// prefix — `moleculer[-namespace]/discovery`.
	prefix string
	// beat_key — `<prefix>/beats/<nodeID>/<instanceHash>`.
	beat_key string
	// info_key — `<prefix>/info/<nodeID>`.
	info_key string
	// instance_hash — первые 8 символов instanceID.
	instance_hash string
	// idx — счётчик сканирований для `fullCheck`.
	idx int
	// last_info_seq / last_beat_seq — последние отправленные seq.
	last_info_seq int
	last_beat_seq int
	// lease_beat / lease_info — аренды heartbeat и INFO.
	lease_beat ?EtcdLease
	lease_info ?EtcdLease
	// connected — состояние соединения (в оригинале событий нет, но нужно
	// для `handle_lease_lost`).
	connected bool
	// debugs/infos/errors — буферы лога (`warnings` — поле базы).
	debugs []string
	infos  []string
	errors []string
	// events — события `$discoverer.error`.
	events []DiscovererErrorEvent
}

// new_etcd3_discoverer — `new Etcd3Discoverer(opts)`.
pub fn new_etcd3_discoverer(opts Etcd3DiscovererOpts) &Etcd3Discoverer {
	// `_.defaultsDeep` сохраняет явный 0: fullCheck: 0 отключает полный обход.
	full_check := opts.full_check
	start_idx := if full_check > 1 { rand.intn(full_check - 1) or { 0 } } else { 0 }
	mut d := &Etcd3Discoverer{
		DiscovererBase: new_discoverer_base(opts.discoverer)
		etcd_opts:      Etcd3DiscovererOpts{
			discoverer: opts.discoverer
			serializer: if opts.serializer == '' { 'JSON' } else { opts.serializer }
			full_check: full_check
			hosts:      opts.hosts.clone()
		}
		serializer: default_port_serializer()
		idx:        start_idx
		connected:  true
		debugs:     []string{}
		infos:      []string{}
		errors:     []string{}
		events:     []DiscovererErrorEvent{}
	}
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
pub fn (mut d Etcd3Discoverer) init(registry Dyn) {
	d.DiscovererBase.init(registry)
	if d.client == none {
		d.log_error("The 'etcd3' package is missing. Please install it with 'npm install etcd3 --save' command.")
		return
	}
	d.log_warn('Etcd3 Discoverer is an EXPERIMENTAL module. Do NOT use it in production!')

	if d.host.node_id == '' && d.local_node != unsafe { nil } {
		d.host.node_id = d.local_node.id
	}
	d.instance_hash = discoverer_instance_hash(d.host.instance_id)
	d.prefix = 'moleculer' + if d.host.namespace != '' { '-' + d.host.namespace } else { '' } + '/discovery'
	d.beat_key = '${d.prefix}/beats/${d.host.node_id}/${d.instance_hash}'
	d.info_key = '${d.prefix}/info/${d.host.node_id}'

	d.register_moleculer_metrics()
	d.log_debug('Etcd3 Discoverer created. Prefix: ${d.prefix}')
}

// stop — `stop()`: остановить таймеры и закрыть клиент.
pub fn (mut d Etcd3Discoverer) stop() ! {
	d.DiscovererBase.stop()
	if mut cl := d.client {
		cl.close()!
	}
}

// register_moleculer_metrics — метрики etcd3-обнаружителя.
pub fn (mut d Etcd3Discoverer) register_moleculer_metrics() {
	if m := d.host.metrics {
		m.register(moleculer_discoverer_etcd_collect_total, 'counter',
			discoverer_metric_counter_opts('Number of Service Registry fetching from etcd'))
		m.register(moleculer_discoverer_etcd_collect_time, 'histogram',
			discoverer_metric_histogram_opts('Time of Service Registry fetching from etcd'))
	}
}

// beat — обёртка над `DiscovererBase.beat` (обновляет CPU и шлёт heartbeat).
pub fn (mut d Etcd3Discoverer) beat() ! {
	d.DiscovererBase.beat()!
}

// send_heartbeat — `sendHeartbeat()`: записать beat-ключ на lease и собрать узлы.
pub fn (mut d Etcd3Discoverer) send_heartbeat() ! {
	start := time.ticks()
	d.send_heartbeat_inner() or {
		d.log_error('Error occurred while collect etcd keys. ${err.msg()}')
		d.emit_error(failed_collect_keys, err.msg())
	}
	d.metric_observe(moleculer_discoverer_etcd_collect_time, f64(time.ticks() - start) / 1e6)
	d.metric_inc(moleculer_discoverer_etcd_collect_total)
}

// send_heartbeat_inner — тело `sendHeartbeat()` без обработки ошибок.
fn (mut d Etcd3Discoverer) send_heartbeat_inner() ! {
	if d.local_node == unsafe { nil } {
		return
	}
	mut cl := d.client or { return }
	seq := d.local_node.seq
	key := '${d.beat_key}/${seq}'

	if d.lease_beat != none && seq != d.last_beat_seq {
		// Удаляем предыдущий heartbeat-ключ до перевыпуска lease; иначе
		// старый seq остаётся в каталоге и узел выглядит одновременно в двух
		// поколениях (то же правило использует Redis-обнаружитель).
		cl.del('${d.beat_key}/${d.last_beat_seq}')!
		etcd_revoke_lease(d.lease_beat)
		// Не присваиваем optional-interface `none` между revoke и созданием:
		// V 0.5.2 может сгенерировать interface с нулевым type index.
		timeout := if d.DiscovererBase.opts.heartbeat_timeout > 0 {
			i64(d.DiscovererBase.opts.heartbeat_timeout)
		} else {
			i64(600)
		}
		mut lease := cl.lease(timeout)!
		lease.grant()!
		d.lease_beat = EtcdLease(lease)
	} else if d.lease_beat == none {
		timeout := if d.DiscovererBase.opts.heartbeat_timeout > 0 {
			i64(d.DiscovererBase.opts.heartbeat_timeout)
		} else {
			i64(600)
		}
		mut lease := cl.lease(timeout)!
		lease.grant()!
		d.lease_beat = EtcdLease(lease)
	}

	data := map[string]Dyn{
		'sender':     Dyn(d.host.node_id)
		'ver':        Dyn(d.host.protocol_version)
		'cpu':        Dyn(d.local_node.cpu)
		'seq':        Dyn(seq)
		'instanceID': Dyn(d.host.instance_id)
	}
	body := d.serializer.serialize(Dyn(data), packet_type_heartbeat)!
	if mut lease := d.lease_beat {
		lease.put(key, body)!
	}
	d.last_beat_seq = seq
	d.collect_online_nodes()!
}

// handle_lease_lost — замена события `lost` у lease.
//
// `kind` — `"beat"` или `"info"`; после потери heartbeat-lease, если транспорт
// подключён, heartbeat отправляется заново (как в JS).
pub fn (mut d Etcd3Discoverer) handle_lease_lost(kind string, message string) {
	if kind == 'beat' {
		d.log_warn('Lost heartbeat lease. Dropping lease and retrying heartbeat. Error: ' + message)
		d.lease_beat = none
		if d.transit_connected() {
			d.send_heartbeat() or {}
		}
	} else {
		d.log_warn('Lost info lease. Dropping lease and retrying info-send. Error: ' + message)
		d.lease_info = none
	}
}

// collect_online_nodes — `collectOnlineNodes()`: прочитать beat-ключи.
pub fn (mut d Etcd3Discoverer) collect_online_nodes() ! {
	mut prev_nodes := d.previous_node_ids()
	mut cl := d.client or { return }

	d.idx += 1
	full_check := d.etcd_opts.full_check > 0 && d.idx % d.etcd_opts.full_check == 0
	mut packets := []map[string]Dyn{}
	if full_check {
		d.idx = 0
		values := cl.get_prefix('${d.prefix}/beats/')!
		for _, raw in values {
			info := d.parse_packet(raw, packet_type_info) or {
				d.log_warn('Unable to parse HEARTBEAT packet. ${err.msg()}')
				continue
			}
			packets << info
		}
	} else {
		keys := cl.keys('${d.prefix}/beats/')!
		marker := '${d.prefix}/beats/'
		for key in keys {
			if !key.starts_with(marker) {
				d.log_warn('Unable to parse HEARTBEAT packet. Invalid key: ${key}')
				continue
			}
			parts := key[marker.len..].split('/')
			if parts.len < 3 {
				d.log_warn('Unable to parse HEARTBEAT packet. Invalid key: ${key}')
				continue
			}
			packets << map[string]Dyn{
				'key':        Dyn(key)
				'sender':     Dyn(parts[0])
				'instanceID': Dyn(parts[1])
				'seq':        Dyn(parts[2].int())
			}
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

// parse_packet — распаковать пакет и убедиться, что это объект.
fn (mut d Etcd3Discoverer) parse_packet(raw []u8, typ string) !map[string]Dyn {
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
pub fn (mut d Etcd3Discoverer) discover_node(node_id string) ! {
	mut cl := d.client or { return }
	data := cl.get('${d.prefix}/info/${node_id}')!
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
pub fn (mut d Etcd3Discoverer) discover_all_nodes() ! {
	d.collect_online_nodes()!
}

// send_local_node_info — `sendLocalNodeInfo(nodeID)`.
pub fn (mut d Etcd3Discoverer) send_local_node_info(node_id string) ! {
	d.send_local_node_info_inner(node_id) or {
		d.log_error('Unable to send INFO to etcd server. ${err.msg()}')
		d.emit_error(failed_send_info, err.msg())
	}
}

// send_local_node_info_inner — тело `sendLocalNodeInfo`.
fn (mut d Etcd3Discoverer) send_local_node_info_inner(node_id string) ! {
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

	mut cl := d.client or { return }
	seq := d.local_node.seq
	if d.lease_info != none && seq != d.last_info_seq {
		etcd_revoke_lease(d.lease_info)
		// Сразу заменяем старую аренду: промежуточный `none` у optional
		// interface в V 0.5.2 теряет type index при следующем обращении.
		mut lease := cl.lease(60)!
		lease.grant()!
		d.lease_info = EtcdLease(lease)
	} else if d.lease_info == none {
		mut lease := cl.lease(60)!
		lease.grant()!
		d.lease_info = EtcdLease(lease)
	}
	body := d.serializer.serialize(Dyn(payload), packet_type_info)!
	if mut lease := d.lease_info {
		lease.put(d.info_key, body)!
	}
	d.last_info_seq = seq
	if node_id == '' {
		d.beat()!
	}
}

// local_node_disconnected — `localNodeDisconnected()`.
pub fn (mut d Etcd3Discoverer) local_node_disconnected() ! {
	d.DiscovererBase.local_node_disconnected()!
	d.log_debug('Remove local node from registry...')
	if mut cl := d.client {
		cl.del(d.info_key)!
		cl.del(d.beat_key)!
	}
	etcd_revoke_lease(d.lease_beat)
	d.lease_beat = none
	etcd_revoke_lease(d.lease_info)
	d.lease_info = none
}

// heartbeat_received — обёртка над базой (для единообразного API).
pub fn (mut d Etcd3Discoverer) heartbeat_received(node_id string, payload map[string]Dyn) ! {
	d.DiscovererBase.heartbeat_received(node_id, payload)!
}

// check_remote_nodes — обёртка над базой.
pub fn (mut d Etcd3Discoverer) check_remote_nodes() {
	d.DiscovererBase.check_remote_nodes()
}

// check_offline_nodes — обёртка над базой.
pub fn (mut d Etcd3Discoverer) check_offline_nodes() {
	d.DiscovererBase.check_offline_nodes()
}

// on — подписка на локальное событие (обёртка над базой).
pub fn (mut d Etcd3Discoverer) on(event string, handler DiscovererHandler) {
	d.DiscovererBase.on(event, handler)
}

// emit — испустить локальное событие (обёртка над базой).
pub fn (mut d Etcd3Discoverer) emit(event string) {
	d.DiscovererBase.emit(event)
}

// ---- помощники ----

// previous_node_ids — `registry.nodes.list({onlyAvailable:true})` без себя.
fn (d &Etcd3Discoverer) previous_node_ids() []string {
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

// etcd_revoke_lease — отозвать аренду, если она есть (JS `lease.revoke()`).
fn etcd_revoke_lease(l ?EtcdLease) {
	if mut lease := l {
		lease.revoke() or {}
	}
}

// transit_connected — `broker.transit.connected` через хост.
fn (d &Etcd3Discoverer) transit_connected() bool {
	if f := d.host.transit_connected {
		return f()
	}
	return false
}

// emit_error — `broadcastLocal("$discoverer.error", ...)`.
fn (mut d Etcd3Discoverer) emit_error(typ string, message string) {
	d.events << DiscovererErrorEvent{
		typ:     typ
		message: message
	}
}

fn (mut d Etcd3Discoverer) metric_inc(name string) {
	if m := d.host.metrics {
		m.increment(name)
	}
}

fn (mut d Etcd3Discoverer) metric_observe(name string, value f64) {
	if m := d.host.metrics {
		m.observe(name, value)
	}
}

fn (mut d Etcd3Discoverer) log_debug(msg string) {
	d.debugs << msg
	if l := d.host.logger {
		l.debug(msg)
	}
}

fn (mut d Etcd3Discoverer) log_info(msg string) {
	d.infos << msg
	if l := d.host.logger {
		l.info(msg)
	}
}

fn (mut d Etcd3Discoverer) log_warn(msg string) {
	d.warnings << msg
	if l := d.host.logger {
		l.warn(msg)
	}
}

fn (mut d Etcd3Discoverer) log_error(msg string) {
	d.errors << msg
	if l := d.host.logger {
		l.error(msg)
	}
}
