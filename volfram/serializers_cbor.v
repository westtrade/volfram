module volfram

// Порт `src/serializers/cbor.js` из MoleculerJS.
//
// В оригинале используется npm-пакет `cbor-x` с опциями
// `{ useRecords: false, useTag259ForMaps: false }`. В V внешних зависимостей
// нет, поэтому здесь компактный собственный кодек CBOR (RFC 8949) для
// базовых типов: целые, отрицательные, байтовые строки, текст, массивы, карты,
// `false`/`true`/`null`, float64.
//
// Отличия от оригинала:
//   * `useRecords`/`useTag259ForMaps` не реализуются — сразу канонический
//     (не-record) режим, как задано опциями по умолчанию в JS;
//   * теги CBOR при разборе пропускаются (значение тега читается как обычное),
//     кроме тега 1 — это `Date`;
//   * `Date` кодируется тегом 1 (целые секунды эпохи, а с миллисекундами —
//     float64), как это делает `cbor-x`;
//   * `BigInt`, `RegExp`, `Map`, `Set` и half-float не поддержаны — для
//     протокола Moleculer они не используются (см. TODO(port)).
//
// TODO(port): поддержать `Map` (тег 259), если понадобится совместимость с
// `cbor-x` в `useTag259ForMaps: true`.

import math
import time

const cbor_max_depth = 128

// CborWriter — накопитель байтов кодека.
struct CborWriter {
mut:
	buf []u8
}

fn (mut w CborWriter) put_byte(b u8) {
	w.buf << b
}

fn (mut w CborWriter) put_bytes(data []u8) {
	w.buf << data
}

fn (mut w CborWriter) put_u16be(v u16) {
	w.put_byte(u8(v >> 8))
	w.put_byte(u8(v))
}

fn (mut w CborWriter) put_u32be(v u32) {
	w.put_byte(u8(v >> 24))
	w.put_byte(u8(v >> 16))
	w.put_byte(u8(v >> 8))
	w.put_byte(u8(v))
}

fn (mut w CborWriter) put_u64be(v u64) {
	w.put_byte(u8(v >> 56))
	w.put_byte(u8(v >> 48))
	w.put_byte(u8(v >> 40))
	w.put_byte(u8(v >> 32))
	w.put_byte(u8(v >> 24))
	w.put_byte(u8(v >> 16))
	w.put_byte(u8(v >> 8))
	w.put_byte(u8(v))
}

// put_head — заголовок major type + длина (дополнительное значение).
fn (mut w CborWriter) put_head(major u8, n u64) {
	base := major << 5
	if n < 24 {
		w.put_byte(base | u8(n))
	} else if n < 256 {
		w.put_byte(base | 24)
		w.put_byte(u8(n))
	} else if n < 65536 {
		w.put_byte(base | 25)
		w.put_u16be(u16(n))
	} else if n < 4294967296 {
		w.put_byte(base | 26)
		w.put_u32be(u32(n))
	} else {
		w.put_byte(base | 27)
		w.put_u64be(n)
	}
}

fn (mut w CborWriter) put_int(v i64) {
	if v >= 0 {
		w.put_head(0, u64(v))
	} else {
		w.put_head(1, u64(-v - 1))
	}
}

fn (mut w CborWriter) put_value(v Dyn) {
	if v is NullValue {
		w.put_byte(0xf6)
		return
	}
	if v is bool {
		if v {
			w.put_byte(0xf5)
		} else {
			w.put_byte(0xf4)
		}
		return
	}
	if v is int {
		w.put_int(i64(v))
		return
	}
	if v is i64 {
		w.put_int(v)
		return
	}
	if v is f64 {
		w.put_byte(0xfb)
		w.put_u64be(cbor_bits_of_f64(v))
		return
	}
	if v is string {
		w.put_head(3, u64(v.len))
		w.put_bytes(v.bytes())
		return
	}
	if v is []u8 {
		w.put_head(2, u64(v.len))
		w.put_bytes(v)
		return
	}
	if v is time.Time {
		// cbor-x: `Date` → тег 1 (секунды от эпохи Unix). Целые секунды
		// кодируются целым, миллисекунды — float64, ровно как в оригинале.
		w.put_byte(0xc1)
		if v.nanosecond == 0 {
			w.put_int(v.unix)
		} else {
			// `date.getTime() / 1000` в оригинале: делим ЦЕЛЫЕ миллисекунды,
			// а не складываем секунды с дробью — иначе младшие биты double
			// расходятся с JS (0.001 непредставимо, а при сложении с 1.6e9
			// точность теряется) и байты тега не совпадают.
			seconds := f64(v.unix_milli()) / 1000.0
			w.put_byte(0xfb)
			w.put_u64be(cbor_bits_of_f64(seconds))
		}
		return
	}
	if v is []Dyn {
		w.put_head(4, u64(v.len))
		for item in v {
			w.put_value(item)
		}
		return
	}
	if v is map[string]Dyn {
		mut keys := v.keys()
		keys.sort()
		w.put_head(5, u64(keys.len))
		for key in keys {
			w.put_head(3, u64(key.len))
			w.put_bytes(key.bytes())
			w.put_value(v[key] or { null_value() })
		}
		return
	}
	// Неизвестный тип кодируется как null (кодировщик не падает).
	w.put_byte(0xf6)
}

fn cbor_bits_of_f64(v f64) u64 {
	i := unsafe { *(&i64(&v)) }
	return u64(i)
}

fn cbor_f64_of_bits(bits u64) f64 {
	i := i64(bits)
	return unsafe { *(&f64(&i)) }
}

// CborReader — разборщик CBOR.
struct CborReader {
mut:
	s []u8
	i int
}

fn (mut r CborReader) need(n int) ! {
	if n < 0 || n > r.s.len - r.i {
		return IError(moleculer_error('Unexpected end of CBOR data', 500,
			'INVALID_PACKET_DATA', map[string]Dyn{}))
	}
}

fn (mut r CborReader) read_byte() !u8 {
	r.need(1)!
	b := r.s[r.i]
	r.i++
	return b
}

fn (mut r CborReader) take(n int) ![]u8 {
	r.need(n)!
	out := r.s[r.i..r.i + n].clone()
	r.i += n
	return out
}

fn (mut r CborReader) read_u16be() !u16 {
	b := r.take(2)!
	return (u16(b[0]) << 8) | u16(b[1])
}

fn (mut r CborReader) read_u32be() !u32 {
	b := r.take(4)!
	return (u32(b[0]) << 24) | (u32(b[1]) << 16) | (u32(b[2]) << 8) | u32(b[3])
}

fn (mut r CborReader) read_u64be() !u64 {
	b := r.take(8)!
	return (u64(b[0]) << 56) | (u64(b[1]) << 48) | (u64(b[2]) << 40) | (u64(b[3]) << 32) |
		(u64(b[4]) << 24) | (u64(b[5]) << 16) | (u64(b[6]) << 8) | u64(b[7])
}

// read_length — читает дополнительное значение после стартового байта.
fn (mut r CborReader) read_length(additional u8) !u64 {
	if additional < 24 {
		return u64(additional)
	}
	if additional == 24 {
		return u64(r.read_byte()!)
	}
	if additional == 25 {
		return u64(r.read_u16be()!)
	}
	if additional == 26 {
		return u64(r.read_u32be()!)
	}
	if additional == 27 {
		return r.read_u64be()!
	}
	return IError(moleculer_error('Invalid CBOR length marker: ${additional}', 500,
		'INVALID_PACKET_DATA', map[string]Dyn{}))
}

fn (mut r CborReader) read_length_int(additional u8) !int {
	n := r.read_length(additional)!
	if n > u64(max_int) || n > u64(r.s.len - r.i) {
		return IError(moleculer_error('Invalid CBOR length: ${n}', 500, 'INVALID_PACKET_DATA',
			map[string]Dyn{}))
	}
	return int(n)
}

fn (mut r CborReader) read_value(depth int) !Dyn {
	if depth > cbor_max_depth {
		return IError(moleculer_error('CBOR nesting is too deep', 500, 'INVALID_PACKET_DATA',
			map[string]Dyn{}))
	}
	initial := r.read_byte()!
	major := initial >> 5
	additional := initial & 0x1f
	if major == 0 {
		n := r.read_length(additional)!
		return Dyn(i64(n))
	}
	if major == 1 {
		n := r.read_length(additional)!
		return Dyn(-1 - i64(n))
	}
	if major == 2 {
		n := r.read_length_int(additional)!
		return Dyn(r.take(n)!)
	}
	if major == 3 {
		n := r.read_length_int(additional)!
		return Dyn(r.take(n)!.bytestr())
	}
	if major == 4 {
		n := r.read_length_int(additional)!
		mut arr := []Dyn{cap: n}
		for _ in 0 .. n {
			arr << r.read_value(depth + 1)!
		}
		return Dyn(arr)
	}
	if major == 5 {
		n := r.read_length_int(additional)!
		mut m := map[string]Dyn{}
		for _ in 0 .. n {
			key := r.read_value(depth + 1)!
			if key !is string {
				return IError(moleculer_error('CBOR map key must be a string', 500,
					'INVALID_PACKET_DATA', map[string]Dyn{}))
			}
			m[key as string] = r.read_value(depth + 1)!
		}
		return Dyn(m)
	}
	if major == 6 {
		tag := r.read_length(additional)!
		inner := r.read_value(depth + 1)!
		if tag == 1 {
			// Тег 1 — `Date`: секунды от эпохи Unix (целые или с дробью).
			if inner is i64 {
				return Dyn(time.unix_nano(inner * 1_000_000_000))
			}
			if inner is f64 {
				// В double младшие разряды уже потеряны, поэтому миллисекунды
				// восстанавливаем умножением на 1000 (так же считает JS), а не
				// вычитанием дробной части — иначе набегает ошибка в наносекундах
				// (для 1667775587.001 получалось 999928 нс вместо 1000000).
				return Dyn(time.unix_milli(i64(math.round(inner * 1000.0))))
			}
			return IError(moleculer_error('CBOR date tag must wrap a number', 500,
				'INVALID_PACKET_DATA', map[string]Dyn{}))
		}
		// прочие теги: значение тега читается как обычное
		return inner
	}
	// major == 7: простые значения и float
	if additional == 20 {
		return Dyn(false)
	}
	if additional == 21 {
		return Dyn(true)
	}
	if additional == 22 {
		return null_value()
	}
	if additional == 26 {
		bits := r.read_u32be()!
		return Dyn(cbor_f32_of_bits(bits))
	}
	if additional == 27 {
		bits := r.read_u64be()!
		return Dyn(cbor_f64_of_bits(bits))
	}
	return IError(moleculer_error('Unsupported CBOR simple value: ${additional}', 500,
		'INVALID_PACKET_DATA', map[string]Dyn{}))
}

fn cbor_f32_of_bits(bits u32) f64 {
	f := unsafe { *(&f32(&bits)) }
	return f64(f)
}

// cbor_encode — `Dyn` → байты CBOR.
pub fn cbor_encode(v Dyn) ![]u8 {
	mut w := CborWriter{}
	w.put_value(v)
	return w.buf
}

// cbor_decode — байты CBOR → `Dyn`.
pub fn cbor_decode(data []u8) !Dyn {
	mut r := CborReader{
		s: data
	}
	value := r.read_value(0)!
	if r.i != data.len {
		return IError(moleculer_error('Trailing bytes after CBOR value', 500,
			'INVALID_PACKET_DATA', map[string]Dyn{}))
	}
	return value
}

// CborSerializerOptions — опции сериализатора (совместимость с `cbor-x`).
pub struct CborSerializerOptions {
pub mut:
	use_records         bool
	use_tag259_for_maps bool
}

// CborSerializer — сериализатор CBOR.
pub struct CborSerializer {
	Serializer
pub mut:
	opts CborSerializerOptions
}

// new_cbor_serializer — конструктор `new CborSerializer(opts)`.
pub fn new_cbor_serializer(opts ?CborSerializerOptions) CborSerializer {
	return CborSerializer{
		Serializer: new_serializer(none)
		opts:       opts or {
			CborSerializerOptions{
				use_records:         false
				use_tag259_for_maps: false
			}
		}
	}
}

// serialize — объект → байты CBOR.
pub fn (s &CborSerializer) serialize(obj map[string]Dyn, typ string) ![]u8 {
	_ = typ
	return cbor_encode(Dyn(obj))
}

// deserialize — байты CBOR → объект.
pub fn (s &CborSerializer) deserialize(buf []u8, typ string) !map[string]Dyn {
	_ = typ
	value := cbor_decode(buf)!
	if value is map[string]Dyn {
		return value
	}
	return IError(moleculer_error('Invalid CBOR: object expected', 500,
		'INVALID_PACKET_DATA', map[string]Dyn{}))
}
