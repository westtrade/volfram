module vanadium

// Порт `src/packets.js` из MoleculerJS.
//
// Базовые типы пакетов (`PACKET_EVENT` … `PACKET_PONG`) уже объявлены в
// `constants.v` как `packet_type_*` — здесь они не дублируются, чтобы у
// константы был один источник истины:
//
//   PACKET_EVENT      → packet_type_event
//   PACKET_REQUEST    → packet_type_request
//   PACKET_RESPONSE   → packet_type_response
//   PACKET_DISCOVER   → packet_type_discover
//   PACKET_INFO       → packet_type_info
//   PACKET_DISCONNECT → packet_type_disconnect
//   PACKET_HEARTBEAT  → packet_type_heartbeat
//   PACKET_PING       → packet_type_ping
//   PACKET_PONG       → packet_type_pong
//
// Здесь объявлены остальные экспорты оригинального модуля: PACKET_UNKNOWN,
// gossip-типы и DATATYPE_*.

// Типы пакетов, которых нет в constants.v.
pub const (
	packet_unknown      = '???'
	packet_gossip_req   = 'GOSSIP_REQ'
	packet_gossip_res   = 'GOSSIP_RES'
	packet_gossip_hello = 'GOSSIP_HELLO'
)

// Типы полезной нагрузки пакета. В JS это числа, которые уходят по проводу,
// поэтому здесь тоже int, а не enum.
pub const (
	datatype_undefined = 0
	datatype_null      = 1
	datatype_json      = 2
	datatype_buffer    = 3
)

// Packet — пакет для транспортов.
//
// Отличия от оригинала: поле `type` переименовано в `typ` (`type` — ключевое
// слово V), `payload` хранится как `Dyn`, потому что в JS это generic T
// (объект, строка или Buffer).
pub struct Packet {
pub mut:
	typ     string
	target  string
	payload Dyn
}

// new_packet — конструктор `new Packet(type, target, payload)`.
// В JS `type || PACKET_UNKNOWN` и `payload || {}`: пустой тип заменяется на
// '???', а отсутствующий payload — на пустую карту (V-параметр `payload`
// необязателен, поэтому `new_packet('REQ', 'node-1')` даёт payload = {}).
pub fn new_packet(typ string, target string, payload ?Dyn) Packet {
	mut p := Packet{
		typ:     if typ == '' { packet_unknown } else { typ }
		target:  target
		payload: Dyn(map[string]Dyn{})
	}
	if v := payload {
		p.payload = v
	}
	return p
}

// payload_map — payload как карта; для не-карты возвращается пустая карта
// (V-хелпер для сериализаторов и транспортов).
pub fn (p &Packet) payload_map() map[string]Dyn {
	payload := p.payload
	if payload is map[string]Dyn {
		return payload
	}
	return map[string]Dyn{}
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &Packet) str() string {
	return 'Packet'
}
