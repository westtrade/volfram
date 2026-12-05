module volfram

// Порт `src/registry/node.js` из MoleculerJS v0.15.2.
//
// Node — запись об узле (peer) в реестре: идентификатор, доступность, сведения
// из INFO-пакета, счётчик изменений (`seq`) и время последнего heartbeat.
//
// Отличия от оригинала, неизбежные в V:
//   * `null` из JS представлен нулевым значением V (`''`, `0`, пустая карта/массив):
//     `instanceID`, `metadata`, `ipList`, `port`, `hostname`, `udpAddress`, `rawInfo`,
//     `cpu`, `cpuSeq`, `offlineSince`. Где важно отличить «поля нет» от «поле пустое»
//     (сравнение `instanceID` в `update`), используется `?T`-хелпер `node_optional_*`.
//   * `process.uptime()` заменён на `node_uptime()` — монотонные секунды
//     (`time.sys_mono_now()`). Абсолютное значение не важно, важна разница.
//   * `updateLocalInfo(cpuUsage)` принимает `fn () f64` вместо Promise; в JS ошибки
//     сэмплера глушились через `.catch`, здесь их обрабатывает вызывающий код.
//   * `services` — `[]map[string]Dyn`: в JS это массив «сырых» схем сервисов из
//     INFO-пакета, в V он же представлен картами.
//   * Добавлен `connect()` — обратная операция к `disconnected()` (расширение порта;
//     в JS её роль играет `heartbeat`).

import math
import time

// node_uptime — секунды монотонного времени; аналог `Math.round(process.uptime())`.
// Значения `last_heartbeat_time`/`offline_since` сравниваются только между собой,
// поэтому точка отсчёта не важна.
fn node_uptime() int {
	return int(time.sys_mono_now() / 1_000_000_000)
}

// Node — узел кластера.
// `@[heap]`: узлы живут в реестре и на них ссылаются Endpoint/ServiceItem,
// поэтому V должен размещать их только в куче.
@[heap]
pub struct Node {
pub mut:
	id                  string
	instance_id         string // JS `instanceID` (null → '')
	available           bool
	local               bool
	last_heartbeat_time int // секунды монотонного времени, 0 — heartbeat ещё не было
	config              map[string]Dyn
	client              map[string]Dyn
	metadata            map[string]Dyn
	ip_list             []string
	port                int // 0 — не задан
	hostname            string
	udp_address         string
	raw_info            map[string]Dyn // последний INFO-пакет целиком
	services            []map[string]Dyn
	cpu                 int // последнее значение CPU (%), 0 — неизвестно
	cpu_seq             int
	seq                 int
	offline_since       int // 0 — узел не был offline
	// Порт в JS у узла из конструктора — `null`, а у узла, добавленного
	// плоским объектом без поля (`registry.nodes.add({ id: "node-2" })`), —
	// `undefined` (`references/moleculer/src/registry/node.js:44`). `int` не
	// умеет ни того, ни другого, поэтому «не задано» — это 0 плюс этот флаг:
	// он решает, что уйдёт на провод — `null` или отсутствие ключа.
	port_undefined      bool
}

// new_node — конструктор Node(id). В JS конструктор сразу выставляет
// `available = true`, `lastHeartbeatTime = uptime()` и пустые `config`/`client`.
pub fn new_node(id string) &Node {
	return &Node{
		id:                  id
		available:           true
		last_heartbeat_time: node_uptime()
		config:              map[string]Dyn{}
		client:              map[string]Dyn{}
		metadata:            map[string]Dyn{}
		ip_list:             []string{}
		services:            []map[string]Dyn{}
		raw_info:            map[string]Dyn{}
	}
}

// update — обновляет свойства из INFO-пакета и возвращает `true`, если `seq`
// вырос, узел переподключился или сменился `instanceID` (тогда реестр должен
// перестроить эндпоинты). В JS при отсутствии изменений возвращается `undefined`,
// что в V соответствует `false`.
pub fn (mut n Node) update(payload map[string]Dyn, is_reconnected bool) bool {
	// Update properties
	n.metadata = map_field(payload, 'metadata')
	n.ip_list = node_str_list(node_field(payload, 'ipList'))
	n.hostname = str_field(payload, 'hostname')
	n.port = node_int(payload, 'port')
	n.client = map_field(payload, 'client')
	if n.client.len == 0 {
		n.client = map[string]Dyn{}
	}
	n.config = map_field(payload, 'config')
	if n.config.len == 0 {
		n.config = map[string]Dyn{}
	}

	n.services = node_service_list(node_field(payload, 'services'))
	// Копия: карты в V — ссылки, а `rawInfo` должен пережить изменения payload.
	n.raw_info = payload.clone()

	new_seq := if node_int(payload, 'seq') == 0 { 1 } else { node_int(payload, 'seq') }
	// В JS `payload.instanceID !== this.instanceID`. Пустое значение узла — это
	// `undefined`/`null`, поэтому отсутствие ключа в пакете смена ТОЛЬКО если у
	// узла instanceID уже был: `undefined !== "x"` — смена, `undefined !==
	// undefined` — нет (иначе пакет без instanceID всегда считался бы сменой).
	payload_instance := node_optional_str(payload, 'instanceID')
	instance_changed := (payload_instance or { '' }) != n.instance_id
	if new_seq > n.seq || is_reconnected || instance_changed {
		n.instance_id = payload_instance or { '' }
		n.seq = new_seq
		return true
	}
	return false
}

// update_local_info — обновляет локальный CPU (аналог `updateLocalInfo(cpuUsage)`).
// `cpu_usage` возвращает среднюю загрузку в процентах (в JS — `res.avg`).
// Значение округляется как `Math.round`; при изменении увеличивается `cpuSeq`.
pub fn (mut n Node) update_local_info(cpu_usage fn () f64) {
	new_val := int(math.round(cpu_usage()))
	if n.cpu != new_val {
		n.cpu = new_val
		n.cpu_seq++
	}
}

// heartbeat — обработка HEARTBEAT-пакета: узел снова доступен, обновляются CPU
// и время последнего heartbeat.
pub fn (mut n Node) heartbeat(payload map[string]Dyn) {
	if !n.available {
		n.available = true
		n.offline_since = 0
	}

	if 'cpu' in payload {
		n.cpu = node_int(payload, 'cpu')
		n.cpu_seq = if node_int(payload, 'cpuSeq') == 0 { 1 } else { node_int(payload, 'cpuSeq') }
	}

	n.last_heartbeat_time = node_uptime()
}

// disconnected — узел отключился: фиксируется время offline и увеличивается `seq`
// (если узел был доступен). В JS `seq++` нужен, чтобы удалённые узлы заметили
// изменение состава сервисов.
pub fn (mut n Node) disconnected() {
	if n.available {
		n.offline_since = node_uptime()
		n.seq++
	}

	n.available = false
}

// connect — пометить узел доступным (расширение порта; в JS это делает `heartbeat`).
pub fn (mut n Node) connect() {
	n.available = true
	n.offline_since = 0
}

// ---- разбор значений INFO-пакета ----

// node_int — целочисленное поле пакета (int/i64/f64 → int); иначе 0.
// Своя версия вместо `int_field` из errors.v: пакеты приходят из JSON, где числа
// разбираются в i64/f64, а `int_field` понимает только `int`.
fn node_int(payload map[string]Dyn, key string) int {
	v := payload[key] or { return 0 }
	if v is int {
		return v
	}
	if v is i64 {
		return int(v)
	}
	if v is f64 {
		return int(v)
	}
	return 0
}

// node_field — значение поля пакета; отсутствующий ключ даёт пустой Dyn.
fn node_field(payload map[string]Dyn, key string) Dyn {
	return payload[key] or { Dyn(0) }
}

// node_str_list — `[]string` из значения Dyn (принимает `[]string` и `[]Dyn`).
fn node_str_list(v Dyn) []string {
	if v is []string {
		return v
	}
	mut out := []string{}
	if v is []Dyn {
		for item in v {
			if item is string {
				out << item
			}
		}
	}
	return out
}

// node_service_list — `[]map[string]Dyn` из значения Dyn (массив «сырых» схем).
fn node_service_list(v Dyn) []map[string]Dyn {
	if v is []map[string]Dyn {
		return v
	}
	mut out := []map[string]Dyn{}
	if v is []Dyn {
		for item in v {
			if item is map[string]Dyn {
				out << item
			}
		}
	}
	return out
}

// node_optional_str — строковое поле пакета; `none`, если ключа нет.
fn node_optional_str(payload map[string]Dyn, key string) ?string {
	if key !in payload {
		return none
	}
	v := payload[key]
	if v is string {
		return v
	}
	return none
}

// node_optional_int — целочисленное поле пакета; `none`, если ключа нет.
// Принимает int и i64 (после разбора JSON число может прийти как i64).
fn node_optional_int(payload map[string]Dyn, key string) ?int {
	if key !in payload {
		return none
	}
	v := payload[key]
	if v is int {
		return v
	}
	if v is i64 {
		return int(v)
	}
	return none
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &Node) str() string {
	return 'Node'
}
