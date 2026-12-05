module volfram

// Порт `src/registry/node-catalog.js` из MoleculerJS v0.15.2.
//
// NodeCatalog — реестр узлов кластера: какие узлы живы, кто из них локальный,
// какой у узла адрес и какие сервисы он объявил.
//
// Отличия от оригинала, неизбежные в V:
//   * В JS класс держит `registry`, `broker` и `logger` и сам рассылает
//     `$node.connected` / `$node.updated` / `$node.disconnected` через
//     `broker.broadcastLocal`, а также дёргает `registry.registerServices`.
//     Здесь этих объектов нет (порт registry/broker ещё не готов), поэтому
//     каталог только хранит данные и зовёт колбэки-поля
//     `on_add` / `on_update` / `on_remove`; их выставляет registry.
//     `processNodeInfo` и `disconnected` живут в registry.v (см. TODO(port)).
//   * В JS `delete(id)`; `delete` — ключевое слово V, поэтому `remove(id)`.
//   * Порядок ключей `Map` в JS — вставки, у `map[string]` в V он не определён,
//     поэтому `ids()`, `to_array()` и `list()` сортируют узлы по `id`.
//   * `list()` в JS собирается через `_.omit(node, ['rawInfo'])`, т.е. отдаёт
//     все поля узла, кроме `rawInfo` (и кроме `services`, если флаг не задан).
//     Здесь тот же набор полей выписан явно — добавление поля в `Node` требует
//     правки `node_catalog_snapshot`.
//   * `createLocalNode` в JS создаёт узел со сведениями о процессе (ipList,
//     hostname, client={type:'nodejs',...}); здесь готовый узел передаётся
//     снаружи (`add_local_node`), потому что эти сведения собирает runtime.

// NodeCatalogCallback — колбэк на добавление/обновление узла.
pub type NodeCatalogCallback = fn (n &Node)

// NodeCatalogRemoveCallback — колбэк на удаление узла (аргумент — id).
pub type NodeCatalogRemoveCallback = fn (id string)

// NodeCatalogListOptions — флаги `list()` из JS: `onlyAvailable`, `withServices`.
pub struct NodeCatalogListOptions {
pub mut:
	only_available bool
	with_services  bool
}

// NodeCatalog — каталог узлов. В JS: `nodes: new Map()` + `localNode`.
pub struct NodeCatalog {
pub mut:
	nodes      map[string]&Node
	local_node &Node = unsafe { nil }
	// Колбэки вместо `broker.broadcastLocal` / `registry.registerServices`.
	on_add    ?NodeCatalogCallback
	on_update ?NodeCatalogCallback
	on_remove ?NodeCatalogRemoveCallback
}

// new_node_catalog — конструктор (в JS `new NodeCatalog(registry)`).
pub fn new_node_catalog() &NodeCatalog {
	return &NodeCatalog{
		nodes: map[string]&Node{}
	}
}

// add — добавляет узел; повторная запись того же id считается обновлением.
// В JS `add` лишь кладёт в `Map`; события шлёт `processNodeInfo`, поэтому
// разделение add/update здесь сделано по факту существования id.
pub fn (mut c NodeCatalog) add(id string, node &Node) {
	exists := id in c.nodes
	c.nodes[id] = node
	if exists {
		if f := c.on_update {
			f(node)
		}
	} else {
		if f := c.on_add {
			f(node)
		}
	}
}

// add_node — то же, что `add`, но id берётся из самого узла.
pub fn (mut c NodeCatalog) add_node(node &Node) {
	c.add(node.id, node)
}

// has — есть ли узел с таким id (`nodes.has(id)`).
pub fn (c &NodeCatalog) has(id string) bool {
	return id in c.nodes
}

// get — узел по id (`nodes.get(id)`).
pub fn (c &NodeCatalog) get(id string) ?&Node {
	if node := c.nodes[id] {
		return node
	}
	return none
}

// remove — удаляет узел (`nodes.delete(id)`), возвращает true, если он был.
pub fn (mut c NodeCatalog) remove(id string) bool {
	if id !in c.nodes {
		return false
	}
	c.nodes.delete(id)
	if c.local_node != unsafe { nil } && c.local_node.id == id {
		c.local_node = unsafe { nil }
	}
	if f := c.on_remove {
		f(id)
	}
	return true
}

// count — число узлов (`nodes.size`).
pub fn (c &NodeCatalog) count() int {
	return c.nodes.len
}

// online_count — число доступных узлов (`onlineCount`).
pub fn (c &NodeCatalog) online_count() int {
	mut total := 0
	for _, node in c.nodes {
		if node.available {
			total++
		}
	}
	return total
}

// ids — id узлов в детерминированном (отсортированном) порядке.
pub fn (c &NodeCatalog) ids() []string {
	mut ids := []string{}
	for id, _ in c.nodes {
		ids << id
	}
	ids.sort()
	return ids
}

// to_array — все узлы, отсортированные по id.
pub fn (c &NodeCatalog) to_array() []&Node {
	mut nodes := []&Node{}
	for id in c.ids() {
		if node := c.nodes[id] {
			nodes << node
		}
	}
	return nodes
}

// add_local_node — регистрирует локальный узел и помечает его `local`.
// В JS это делает `createLocalNode()`; здесь узел приходит снаружи.
pub fn (mut c NodeCatalog) add_local_node(node &Node) {
	mut n := node
	n.local = true
	c.local_node = n
	c.add(n.id, n)
}

// remove_local_node — удаляет локальный узел (`delete(this.localNode.id)`).
pub fn (mut c NodeCatalog) remove_local_node() bool {
	if c.local_node == unsafe { nil } {
		return false
	}
	id := c.local_node.id
	return c.remove(id)
}

// is_local_node — совпадает ли id с локальным узлом.
pub fn (c &NodeCatalog) is_local_node(id string) bool {
	if c.local_node == unsafe { nil } {
		return false
	}
	return c.local_node.id == id
}

// list — снимок узлов для INFO-пакета (`list({ onlyAvailable, withServices })`).
pub fn (c &NodeCatalog) list(opts NodeCatalogListOptions) []map[string]Dyn {
	mut result := []map[string]Dyn{}
	for node in c.to_array() {
		if opts.only_available && !node.available {
			continue
		}
		result << node_catalog_snapshot(node, opts.with_services)
	}
	return result
}

// to_json — JSON-снимок всех узлов (в JS каталог сериализуется целиком).
pub fn (c &NodeCatalog) to_json() string {
	mut items := []Dyn{}
	for node in c.to_array() {
		items << Dyn(node_catalog_snapshot(node, true))
	}
	return json_encode_any(Dyn(items))
}

// node_catalog_snapshot — `_.omit(node, ['rawInfo'])` / `['services','rawInfo']`.
fn node_catalog_snapshot(node &Node, with_services bool) map[string]Dyn {
	mut item := map[string]Dyn{}
	item['id'] = Dyn(node.id)
	item['instanceID'] = Dyn(node.instance_id)
	item['available'] = Dyn(node.available)
	item['local'] = Dyn(node.local)
	item['lastHeartbeatTime'] = Dyn(node.last_heartbeat_time)
	item['config'] = Dyn(node.config)
	item['client'] = Dyn(node.client)
	item['metadata'] = Dyn(node.metadata)
	item['ipList'] = Dyn(node_catalog_strings(node.ip_list))
	// Поля-«пустышки» в эталоне начинаются с `null` и остаются им до первого
	// обновления (`references/moleculer/src/registry/node.js:48-49`:
	// `cpu = null`, `cpuSeq = null`; `port`/`udpAddress`/`offlineSince` тоже
	// `null` до подключения). В V нет `null` для int/string, поэтому
	// «не задано» — это 0/'' и на провод оно уходит как `null`.
	item['port'] = if node.port == 0 {
		if node.port_undefined { Dyn(Undef{}) } else { Dyn(null_value()) }
	} else {
		Dyn(node.port)
	}
	item['hostname'] = Dyn(node.hostname)
	item['udpAddress'] = if node.udp_address == '' {
		Dyn(null_value())
	} else {
		Dyn(node.udp_address)
	}
	item['cpu'] = if node.cpu_seq == 0 { Dyn(null_value()) } else { Dyn(node.cpu) }
	item['cpuSeq'] = if node.cpu_seq == 0 { Dyn(null_value()) } else { Dyn(node.cpu_seq) }
	item['seq'] = Dyn(node.seq)
	item['offlineSince'] = if node.offline_since == 0 {
		Dyn(null_value())
	} else {
		Dyn(node.offline_since)
	}
	if with_services {
		mut services := []Dyn{}
		for svc in node.services {
			services << Dyn(svc)
		}
		item['services'] = Dyn(services)
	}
	return item
}

// node_catalog_strings — []string → []Dyn для JSON/снимка.
fn node_catalog_strings(values []string) []Dyn {
	mut out := []Dyn{}
	for v in values {
		out << Dyn(v)
	}
	return out
}
