module vanadium

// Порт `src/transporters/tcp/constants.js` из MoleculerJS.
//
// Байтовые константы TCP-транспортёра: числовые ID пакетов (первый байт
// кадра) и список сетевых ошибок, которые транспортёр считает « ignorable »
// (обрыв соединения — не повод падать, только переподключиться).
//
// Соответствие ID ↔ тип пакета задаётся `resolve_packet_id`/`resolve_packet_type`.
// В JS это `switch` с `throw` на неизвестное значение; в V — `!int`/`!string`
// с `IError(moleculer_error(...))` и теми же сообщениями.

// Numeric IDs пакетов TCP-протокола (первый байт кадра).
pub const packet_event_id = 1
pub const packet_request_id = 2
pub const packet_response_id = 3
pub const packet_ping_id = 4
pub const packet_pong_id = 5
pub const packet_gossip_req_id = 6
pub const packet_gossip_res_id = 7
pub const packet_gossip_hello_id = 8

// ignorable_errors — сетевые ошибки, при которых TCP-транспортёр не падает,
// а переподключается (порт `IGNORABLE_ERRORS`).
pub const ignorable_errors = [
	'ECONNREFUSED',
	'ECONNRESET',
	'ETIMEDOUT',
	'EHOSTUNREACH',
	'ENETUNREACH',
	'ENETDOWN',
	'EPIPE',
	'ENOENT',
]

// packet_id — числовой ID пакета по его строковому типу.
//
// В V нет `enum` с явными значениями и строковыми именами одновременно,
// поэтому пара «ID → тип» остаётся обычными константами: `enum` тут только
// помешал бы (значения обязаны быть в диапазоне `packet_type_*`, а
// `resolve_packet_type` должен возвращать строку протокола).
pub fn resolve_packet_id(typ string) !int {
	match typ {
		packet_type_event {
			return packet_event_id
		}
		packet_type_request {
			return packet_request_id
		}
		packet_type_response {
			return packet_response_id
		}
		packet_type_ping {
			return packet_ping_id
		}
		packet_type_pong {
			return packet_pong_id
		}
		packet_gossip_req {
			return packet_gossip_req_id
		}
		packet_gossip_res {
			return packet_gossip_res_id
		}
		packet_gossip_hello {
			return packet_gossip_hello_id
		}
		else {
			return IError(moleculer_error('Unsupported packet type (${typ})!', 500,
				'NOT_IMPLEMENTED', map[string]Dyn{}))
		}
	}
}

// resolve_packet_type — строковый тип пакета по числовому ID.
pub fn resolve_packet_type(id int) !string {
	match id {
		packet_event_id {
			return packet_type_event
		}
		packet_request_id {
			return packet_type_request
		}
		packet_response_id {
			return packet_type_response
		}
		packet_ping_id {
			return packet_type_ping
		}
		packet_pong_id {
			return packet_type_pong
		}
		packet_gossip_req_id {
			return packet_gossip_req
		}
		packet_gossip_res_id {
			return packet_gossip_res
		}
		packet_gossip_hello_id {
			return packet_gossip_hello
		}
		else {
			return IError(moleculer_error('Unsupported packet ID (${id})!', 500,
				'NOT_IMPLEMENTED', map[string]Dyn{}))
		}
	}
}

// is_ignorable_error — ошибка входит в `ignorable_errors` (порт
// `IGNORABLE_ERRORS.includes(err.code)`).
pub fn is_ignorable_error(code string) bool {
	return code in ignorable_errors
}
