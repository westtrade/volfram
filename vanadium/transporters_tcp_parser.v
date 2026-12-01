module vanadium

// Порт `references/moleculer/src/transporters/tcp/parser.js` (MoleculerJS).
//
// Разбор потока TCP-транспорта: заголовок из 6 байт
// (1 — CRC, 4 — длина пакета big-endian, 1 — тип пакета), затем тело.
//
// Отличия от оригинала:
// - `Writable`-стрим заменён структурой `TcpParser` с методом `write(chunk)`,
//   который возвращает массив распакованных кадров вместо события `data`.
//   Ошибки возвращаются через `!`, а не через `callback(err)`.
// - `Buffer` заменён на `[]u8`; `readInt32BE(1)` — на явную сборку знакового
//   big-endian i32 (`read_i32_be`), чтобы не зависеть от порядка байт машины.
// - В отличие от стрима, после ошибки парсер остаётся пригодным к работе:
//   внутренний буфер очищается (в JS стрим после `cb(err)` уничтожается).
// - Порядок проверок сохранён: неполный заголовок → maxPacketSize → CRC →
//   длина → наличие полного кадра.
// - `resolvePacketType` берётся из уже портированного
//   `vanadium/transporters_tcp_constants.v`.

// tcp_header_size — размер заголовка пакета TCP-транспорта (JS `HEADER_SIZE`).
pub const tcp_header_size = 6

// TcpParsedFrame — один распакованный кадр (в JS — аргументы события 'data').
pub struct TcpParsedFrame {
pub:
	typ string
	msg []u8
}

// TcpParser — разборщик входящего потока байтов.
pub struct TcpParser {
pub mut:
	max_packet_size int
	buf             []u8
}

// new_tcp_parser — конструктор. `max_packet_size <= 0` — без ограничения,
// как `0`/`null` в JS-опции `maxPacketSize`.
pub fn new_tcp_parser(max_packet_size int) TcpParser {
	return TcpParser{
		max_packet_size: max_packet_size
		buf:             []u8{}
	}
}

// write — добавить очередной кусок потока и вернуть все полностью
// распакованные кадры. Хвост неполного кадра сохраняется внутри.
pub fn (mut p TcpParser) write(chunk []u8) ![]TcpParsedFrame {
	mut out := []TcpParsedFrame{}
	mut packet := p.buf.clone()
	packet << chunk
	for packet.len > 0 {
		if packet.len < tcp_header_size {
			p.buf = packet.clone()
			return out
		}

		if p.max_packet_size > 0 && packet.len > p.max_packet_size {
			p.buf = []u8{}
			return IError(moleculer_error("Incoming packet is larger than the 'maxPacketSize' limit (${packet.len} > ${p.max_packet_size})!",
				500, 'TRANSPORT_ERROR', map[string]Dyn{}))
		}

		mut crc := u8(0)
		for i in 1 .. tcp_header_size {
			crc ^= packet[i]
		}
		if crc != packet[0] {
			p.buf = []u8{}
			return IError(moleculer_error('Invalid packet CRC! ${crc}', 500, 'TRANSPORT_ERROR',
				map[string]Dyn{}))
		}

		length := read_i32_be(packet, 1)
		if length < tcp_header_size {
			p.buf = []u8{}
			return IError(moleculer_error('Invalid packet length! ${length}', 500,
				'TRANSPORT_ERROR', map[string]Dyn{}))
		}

		if packet.len >= length {
			msg := packet[tcp_header_size..length].clone()
			typ := resolve_packet_type(int(packet[5])) or {
				p.buf = []u8{}
				return err
			}
			out << TcpParsedFrame{
				typ: typ
				msg: msg
			}
			packet = packet[length..].clone()
		} else {
			// Кадр ещё не пришёл целиком — ждём следующий кусок.
			p.buf = packet.clone()
			return out
		}
	}
	p.buf = []u8{}
	return out
}

// reset — сбросить накопленный хвост (в JS аналога нет: стрим создаётся заново).
pub fn (mut p TcpParser) reset() {
	p.buf = []u8{}
}

// read_i32_be — знаковое 32-битное big-endian число из `buf[offset..offset+4]`.
fn read_i32_be(buf []u8, offset int) int {
	mut v := u64(0)
	for i in 0 .. 4 {
		v = (v << 8) | u64(buf[offset + i])
	}
	mut signed := i64(v)
	if v > 0x7fffffff {
		signed -= 0x100000000
	}
	return int(signed)
}
