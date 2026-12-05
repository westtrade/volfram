module volfram

// Порт `src/serializers/msgpack.js` из MoleculerJS.
//
// В оригинале используется npm-пакет `msgpack5`. В V внешних зависимостей нет,
// поэтому здесь компактный собственный кодек MessagePack для тех типов, которые
// реально ходят по протоколу Moleculer: nil, bool, целые (все размеры),
// float64, строки UTF-8, бинарные `[]u8`, массивы `[]Dyn` и карты
// `map[string]Dyn`.
//
// Отличия от оригинала:
//   * `Buffer` → `[]u8` (кодируется как bin8/16/32);
//   * `undefined` в V нет: отсутствие ключа — отсутствие пары в карте;
//   * `null` — маркер `NullValue` (кодируется как MessagePack `nil`);
//   * float кодируется как float64 (msgpack5 по умолчанию тоже);
//   * из ext-типов поддержан только timestamp (-1): так и msgpack5, и
//     notepack.io кодируют `Date`. Остальные ext-типы при разборе дают
//     ошибку `INVALID_PACKET_DATA`.
//
// TODO(port): msgpack5 поддерживает пользовательские ext-типы и потоковый
// парсер; для протокола Moleculer они не используются.
//
// ВАЖНО (V 0.5.2): кодировщик намеренно написан как рекурсивная ЧИСТАЯ
// функция, возвращающая байты. Рекурсивная функция с `mut`-параметром
// структуры и параметром-интерфейсом генерирует битый C
// (`request for member … in something not a structure or union`) и падает в
// тестовом режиме — см. `docs/porting-guide.md` §9.

import time

// mp_uint_be — big-endian представление беззнакового числа длиной n байт.
fn mp_uint_be(value u64, n int) []u8 {
	mut out := []u8{cap: n}
	for i := n - 1; i >= 0; i-- {
		out << u8(value >> (u64(i) * 8))
	}
	return out
}

// mp_head — заголовок массива/карты/строки.
//
// `fix_max` — верхняя граница «короткой» формы, ВКЛЮЧИТЕЛЬНО: у fixstr это 31
// (0xa0..0xbf), у fixarray/fixmap — 15 (0x90..0x9f, 0x80..0x8f). Раньше здесь
// стояло общее `n < 16`, и строка длиной 16..31 уезжала в str8 (`0xd9`), хотя
// msgpack5 и notepack пишут fixstr; байты на проводе расходились.
fn mp_head(fix_base u8, size_marker u8, size_bytes int, fix_max int, n int) []u8 {
	if fix_base != 0 && n <= fix_max {
		return [fix_base | u8(n)]
	}
	if size_bytes == 1 && n < 256 {
		mut out := []u8{cap: 2}
		out << size_marker
		out << u8(n)
		return out
	}
	if size_bytes == 2 && n < 65536 {
		mut out := []u8{cap: 3}
		out << size_marker
		out << mp_uint_be(u64(n), 2)
		return out
	}
	mut out := []u8{cap: 5}
	out << size_marker
	out << mp_uint_be(u64(n), 4)
	return out
}

fn mp_str(s string) []u8 {
	n := s.len
	mut out := mp_head(0xa0, 0xd9, 1, 31, n)
	if n >= 256 {
		out = []u8{}
		out << 0xda
		out << mp_uint_be(u64(n), 2)
	}
	if n >= 65536 {
		out = []u8{}
		out << 0xdb
		out << mp_uint_be(u64(n), 4)
	}
	out << s.bytes()
	return out
}

fn mp_bin(data []u8) []u8 {
	n := data.len
	mut out := []u8{}
	if n < 256 {
		out << 0xc4
		out << u8(n)
	} else if n < 65536 {
		out << 0xc5
		out << mp_uint_be(u64(n), 2)
	} else {
		out << 0xc6
		out << mp_uint_be(u64(n), 4)
	}
	out << data
	return out
}

fn mp_int(v i64) []u8 {
	if v >= 0 {
		if v < 128 {
			return [u8(v)]
		}
		if v < 256 {
			return [u8(0xcc), u8(v)]
		}
		if v < 65536 {
			mut out := []u8{}
			out << 0xcd
			out << mp_uint_be(u64(v), 2)
			return out
		}
		if v < 4294967296 {
			mut out := []u8{}
			out << 0xce
			out << mp_uint_be(u64(v), 4)
			return out
		}
		mut out := []u8{}
		out << 0xcf
		out << mp_uint_be(u64(v), 8)
		return out
	}
	if v >= -32 {
		return [u8(v)]
	}
	if v >= -128 {
		return [u8(0xd0), u8(v)]
	}
	if v >= -32768 {
		mut out := []u8{}
		out << 0xd1
		out << mp_uint_be(u64(v), 2)
		return out
	}
	if v >= -2147483648 {
		mut out := []u8{}
		out << 0xd2
		out << mp_uint_be(u64(v), 4)
		return out
	}
	mut out := []u8{}
	out << 0xd3
	out << mp_uint_be(u64(v), 8)
	return out
}

fn mp_f64(v f64) []u8 {
	mut out := []u8{}
	out << 0xcb
	out << mp_uint_be(bit_cast_u64(v), 8)
	return out
}

// mp_timestamp — `Date` как MessagePack timestamp (ext-тип -1).
//
// Канонический вариант: 32 бита для целых секунд до 2^32-1, 64 бита для
// наносекунд и неотрицательных секунд до 2^34-1, иначе 96 бит со знаковыми
// секундами. Без этого V-узел не смог бы обменяться `Date` с JS-узлом.
fn mp_timestamp(t time.Time) []u8 {
	nsec := t.nanosecond
	sec := t.unix
	if nsec == 0 && sec >= 0 && sec <= 0xffffffff {
		mut out := []u8{cap: 6}
		out << 0xd6 // fixext4
		out << 0xff // тип -1: timestamp
		out << mp_uint_be(u64(sec), 4)
		return out
	}
	if sec >= 0 && sec < 0x400000000 {
		mut out := []u8{cap: 10}
		out << 0xd7 // fixext8
		out << 0xff
		out << mp_uint_be((u64(nsec) << 34) | u64(sec), 8)
		return out
	}
	mut out := []u8{cap: 15}
	out << 0xc7 // ext8
	out << 12
	out << 0xff
	out << mp_uint_be(u64(nsec), 4)
	out << mp_uint_be(u64(sec), 8)
	return out
}

// mp_read_timestamp — ext-тип -1 → `time.Time`.
fn mp_read_timestamp(data []u8) !time.Time {
	if data.len == 4 {
		sec := u64(data[0]) << 24 | u64(data[1]) << 16 | u64(data[2]) << 8 | u64(data[3])
		return time.unix_nanosecond(i64(sec), 0)
	}
	if data.len == 8 {
		mut value := u64(0)
		for b in data {
			value = (value << 8) | u64(b)
		}
		nsec := int(value >> 34)
		if nsec >= 1_000_000_000 {
			return IError(moleculer_error('Invalid MessagePack timestamp nanoseconds: ${nsec}',
				500, 'INVALID_PACKET_DATA', map[string]Dyn{}))
		}
		sec := i64(value & 0x3ffffffff)
		return time.unix_nanosecond(sec, nsec)
	}
	if data.len == 12 {
		nsec := u32(data[0]) << 24 | u32(data[1]) << 16 | u32(data[2]) << 8 | u32(data[3])
		if nsec >= 1_000_000_000 {
			return IError(moleculer_error('Invalid MessagePack timestamp nanoseconds: ${nsec}',
				500, 'INVALID_PACKET_DATA', map[string]Dyn{}))
		}
		mut value := u64(0)
		for b in data[4..] {
			value = (value << 8) | u64(b)
		}
		return time.unix_nanosecond(i64(value), int(nsec))
	}
	return IError(moleculer_error('Unsupported MessagePack timestamp length: ${data.len}',
		500, 'INVALID_PACKET_DATA', map[string]Dyn{}))
}

// msgpack_encode_value — рекурсивное кодирование значения.
fn msgpack_encode_value(v Dyn) []u8 {
	if v is NullValue {
		return [u8(0xc0)]
	}
	if v is bool {
		if v {
			return [u8(0xc3)]
		}
		return [u8(0xc2)]
	}
	if v is int {
		return mp_int(i64(v))
	}
	if v is i64 {
		return mp_int(v)
	}
	if v is f64 {
		return mp_f64(v)
	}
	if v is string {
		return mp_str(v)
	}
	if v is []u8 {
		return mp_bin(v)
	}
	if v is []Dyn {
		return mp_array(v)
	}
	if v is map[string]Dyn {
		return mp_map(v)
	}
	if v is time.Time {
		return mp_timestamp(v)
	}
	// Неизвестный тип кодируется как nil: кодировщик не падает, а данные
	// не теряют остальные поля (в JS msgpack5 бросил бы исключение).
	return [u8(0xc0)]
}

// bit_cast_u64 — побитовое представление f64 (для кодирования float64).
fn bit_cast_u64(v f64) u64 {
	i := unsafe { *(&i64(&v)) }
	return u64(i)
}

fn bit_cast_f64(v u64) f64 {
	i := i64(v)
	return unsafe { *(&f64(&i)) }
}

fn f32_to_f64(bits u32) f64 {
	f := unsafe { *(&f32(&bits)) }
	return f64(f)
}

// MsgPackReader — разборщик MessagePack.
struct MsgPackReader {
mut:
	s []u8
	i int
}

fn (mut r MsgPackReader) need(n int) ! {
	if n < 0 || n > r.s.len - r.i {
		return IError(moleculer_error('Unexpected end of MessagePack data', 500,
			'INVALID_PACKET_DATA', map[string]Dyn{}))
	}
}

fn (r &MsgPackReader) checked_len(n u64) !int {
	if n > u64(max_int) || n > u64(r.s.len - r.i) {
		return IError(moleculer_error('Invalid MessagePack length: ${n}', 500,
			'INVALID_PACKET_DATA', map[string]Dyn{}))
	}
	return int(n)
}

fn (mut r MsgPackReader) read_byte() !u8 {
	r.need(1)!
	b := r.s[r.i]
	r.i++
	return b
}

fn (mut r MsgPackReader) take(n int) ![]u8 {
	r.need(n)!
	out := r.s[r.i..r.i + n].clone()
	r.i += n
	return out
}

fn (mut r MsgPackReader) read_u16be() !u16 {
	b := r.take(2)!
	return (u16(b[0]) << 8) | u16(b[1])
}

fn (mut r MsgPackReader) read_u32be() !u32 {
	b := r.take(4)!
	return (u32(b[0]) << 24) | (u32(b[1]) << 16) | (u32(b[2]) << 8) | u32(b[3])
}

fn (mut r MsgPackReader) read_u64be() !u64 {
	b := r.take(8)!
	return (u64(b[0]) << 56) | (u64(b[1]) << 48) | (u64(b[2]) << 40) | (u64(b[3]) << 32) |
		(u64(b[4]) << 24) | (u64(b[5]) << 16) | (u64(b[6]) << 8) | u64(b[7])
}

fn (mut r MsgPackReader) read_array(n int, depth int) !Dyn {
	r.need(n)!
	mut arr := []Dyn{cap: n}
	for _ in 0 .. n {
		arr << r.read_value(depth + 1)!
	}
	return Dyn(arr)
}

fn (mut r MsgPackReader) read_map(n int, depth int) !Dyn {
	r.need(n)!
	r.need(n)!
	mut m := map[string]Dyn{}
	for _ in 0 .. n {
		key := r.read_value(depth + 1)!
		if key !is string {
			return IError(moleculer_error('MessagePack map key must be a string', 500,
				'INVALID_PACKET_DATA', map[string]Dyn{}))
		}
		m[key as string] = r.read_value(depth + 1)!
	}
	return Dyn(m)
}

fn (mut r MsgPackReader) read_value(depth int) !Dyn {
	if depth > 128 {
		return IError(moleculer_error('MessagePack nesting is too deep', 500,
			'INVALID_PACKET_DATA', map[string]Dyn{}))
	}
	code := r.read_byte()!
	// positive fixint
	if code <= 0x7f {
		return Dyn(int(code))
	}
	// negative fixint
	if code >= 0xe0 {
		return Dyn(int(i8(code)))
	}
	// fixmap
	if code >= 0x80 && code <= 0x8f {
		return r.read_map(int(code & 0x0f), depth)!
	}
	// fixarray
	if code >= 0x90 && code <= 0x9f {
		return r.read_array(int(code & 0x0f), depth)!
	}
	// fixstr
	if code >= 0xa0 && code <= 0xbf {
		data := r.take(int(code & 0x1f))!
		return Dyn(data.bytestr())
	}
	if code == 0xc0 {
		return null_value()
	}
	if code == 0xc2 {
		return Dyn(false)
	}
	if code == 0xc3 {
		return Dyn(true)
	}
	if code == 0xc4 {
		n := r.checked_len(u64(r.read_byte()!))!
		return Dyn(r.take(n)!)
	}
	if code == 0xc5 {
		n := r.checked_len(u64(r.read_u16be()!))!
		return Dyn(r.take(n)!)
	}
	if code == 0xc6 {
		n := r.checked_len(u64(r.read_u32be()!))!
		return Dyn(r.take(n)!)
	}
	if code == 0xca {
		bits := r.read_u32be()!
		return Dyn(f32_to_f64(bits))
	}
	if code == 0xcb {
		bits := r.read_u64be()!
		return Dyn(bit_cast_f64(bits))
	}
	if code == 0xcc {
		return Dyn(int(r.read_byte()!))
	}
	if code == 0xcd {
		return Dyn(int(r.read_u16be()!))
	}
	if code == 0xce {
		return Dyn(i64(r.read_u32be()!))
	}
	if code == 0xcf {
		v := r.read_u64be()!
		if v <= u64(9223372036854775807) {
			return Dyn(i64(v))
		}
		return Dyn(f64(v))
	}
	if code == 0xd0 {
		return Dyn(int(i8(r.read_byte()!)))
	}
	if code == 0xd1 {
		return Dyn(int(i16(r.read_u16be()!)))
	}
	if code == 0xd2 {
		return Dyn(i64(i32(r.read_u32be()!)))
	}
	if code == 0xd3 {
		return Dyn(i64(r.read_u64be()!))
	}
	if code == 0xd9 {
		n := r.checked_len(u64(r.read_byte()!))!
		return Dyn(r.take(n)!.bytestr())
	}
	if code == 0xda {
		n := r.checked_len(u64(r.read_u16be()!))!
		return Dyn(r.take(n)!.bytestr())
	}
	if code == 0xdb {
		n := r.checked_len(u64(r.read_u32be()!))!
		return Dyn(r.take(n)!.bytestr())
	}
	if code == 0xdc {
		n := r.checked_len(u64(r.read_u16be()!))!
		return r.read_array(n, depth)!
	}
	if code == 0xdd {
		n := r.checked_len(u64(r.read_u32be()!))!
		return r.read_array(n, depth)!
	}
	if code == 0xde {
		n := r.checked_len(u64(r.read_u16be()!))!
		return r.read_map(n, depth)!
	}
	if code == 0xdf {
		n := r.checked_len(u64(r.read_u32be()!))!
		return r.read_map(n, depth)!
	}
	// ext-типы: fixext1/2/4/8/16 и ext8/16/32. Из них нужен только timestamp.
	if code == 0xd6 || code == 0xd7 || code == 0xd8 {
		size := if code == 0xd6 {
			4
		} else if code == 0xd7 {
			8
		} else {
			16
		}
		typ := i8(r.read_byte()!)
		data := r.take(size)!
		if typ == -1 {
			return Dyn(mp_read_timestamp(data)!)
		}
		return IError(moleculer_error('Unsupported MessagePack ext type: ${typ}', 500,
			'INVALID_PACKET_DATA', map[string]Dyn{}))
	}
	if code == 0xc7 || code == 0xc8 || code == 0xc9 {
		len64 := if code == 0xc7 {
			u64(r.read_byte()!)
		} else if code == 0xc8 {
			u64(r.read_u16be()!)
		} else {
			u64(r.read_u32be()!)
		}
		n := r.checked_len(len64)!
		typ := i8(r.read_byte()!)
		data := r.take(n)!
		if typ == -1 {
			return Dyn(mp_read_timestamp(data)!)
		}
		return IError(moleculer_error('Unsupported MessagePack ext type: ${typ}', 500,
			'INVALID_PACKET_DATA', map[string]Dyn{}))
	}
	return IError(moleculer_error('Unsupported MessagePack code: 0x${code.hex()}', 500,
		'INVALID_PACKET_DATA', map[string]Dyn{}))
}

// mp_array — кодирование массива (вынесено из msgpack_encode_value, чтобы
// рекурсивный smartcast `[]Dyn`/`map[string]Dyn` в одной функции не валил
// компилятор V 0.5.2).
fn mp_array(arr []Dyn) []u8 {
	n := arr.len
	mut out := mp_head(0x90, 0xdc, 2, 15, n)
	if n >= 65536 {
		out = []u8{}
		out << 0xdd
		out << mp_uint_be(u64(n), 4)
	}
	for item in arr {
		out << msgpack_encode_value(item)
	}
	return out
}

// mp_map — кодирование карты.
fn mp_map(m map[string]Dyn) []u8 {
	n := m.len
	mut out := mp_head(0x80, 0xde, 2, 15, n)
	if n >= 65536 {
		out = []u8{}
		out << 0xdf
		out << mp_uint_be(u64(n), 4)
	}
	mut keys := m.keys()
	keys.sort()
	for key in keys {
		out << mp_str(key)
		out << msgpack_encode_value(m[key] or { null_value() })
	}
	return out
}

// msgpack_encode — `Dyn` → байты MessagePack.
pub fn msgpack_encode(v Dyn) ![]u8 {
	return msgpack_encode_value(v)
}

// msgpack_decode — байты MessagePack → `Dyn`.
pub fn msgpack_decode(data []u8) !Dyn {
	mut r := MsgPackReader{
		s: data
	}
	value := r.read_value(0)!
	if r.i != data.len {
		return IError(moleculer_error('Trailing bytes after MessagePack value', 500,
			'INVALID_PACKET_DATA', map[string]Dyn{}))
	}
	return value
}

// MsgPackSerializer — сериализатор MessagePack.
pub struct MsgPackSerializer {
	Serializer
}

// new_msgpack_serializer — конструктор `new MsgPackSerializer()`.
pub fn new_msgpack_serializer() MsgPackSerializer {
	return MsgPackSerializer{
		Serializer: new_serializer(none)
	}
}

// serialize — объект → MessagePack-байты.
pub fn (s &MsgPackSerializer) serialize(obj map[string]Dyn, typ string) ![]u8 {
	_ = typ
	return msgpack_encode(Dyn(obj))
}

// deserialize — MessagePack-байты → объект.
pub fn (s &MsgPackSerializer) deserialize(buf []u8, typ string) !map[string]Dyn {
	_ = typ
	value := msgpack_decode(buf)!
	if value is map[string]Dyn {
		return value
	}
	return IError(moleculer_error('Invalid MessagePack: object expected', 500,
		'INVALID_PACKET_DATA', map[string]Dyn{}))
}
