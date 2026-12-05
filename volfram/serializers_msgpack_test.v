module volfram

// Тесты порта `src/serializers/msgpack.js` (volfram/serializers_msgpack.v).

import time

fn test_msgpack_serializer_roundtrip() {
	s := new_msgpack_serializer()
	mut m := map[string]Dyn{}
	m['ver'] = Dyn('5')
	m['sender'] = Dyn('node-1')
	mut data := map[string]Dyn{}
	data['n'] = Dyn(42)
	data['ok'] = Dyn(true)
	m['data'] = Dyn(data)

	buf := s.serialize(m, 'REQ') or {
		assert false, 'serialize failed: ${err}'
		return
	}
	assert buf.len > 0

	back := s.deserialize(buf, 'REQ') or {
		assert false, 'deserialize failed: ${err}'
		return
	}
	assert as_string(back['ver']) == '5'
	assert as_string(back['sender']) == 'node-1'
	assert as_int(as_map(back['data'])['n']) == 42
	assert as_bool(as_map(back['data'])['ok'])
}

fn test_msgpack_serializer_encodes_all_int_sizes() {
	s := new_msgpack_serializer()
	mut m := map[string]Dyn{}
	m['small'] = Dyn(5)
	m['u8'] = Dyn(200)
	m['u16'] = Dyn(40000)
	m['neg'] = Dyn(-7)
	m['neg16'] = Dyn(-400)

	buf := s.serialize(m, 'REQ')!
	back := s.deserialize(buf, 'REQ')!
	assert as_int(back['small']) == 5
	assert as_int(back['u8']) == 200
	assert as_int(back['u16']) == 40000
	assert as_int(back['neg']) == -7
	assert as_int(back['neg16']) == -400
}

fn test_msgpack_serializer_keeps_float_and_binary() {
	s := new_msgpack_serializer()
	mut m := map[string]Dyn{}
	m['f'] = Dyn(1.5)
	m['bin'] = Dyn([u8(1), u8(2), u8(3)])

	buf := s.serialize(m, 'REQ')!
	back := s.deserialize(buf, 'REQ')!
	assert as_f64(back['f']) == 1.5
	bin := back['bin']
	assert bin is []u8
	if bin is []u8 {
		assert bin.len == 3
		assert bin[0] == 1
	}
}

fn test_msgpack_serializer_nested_array_and_null() {
	s := new_msgpack_serializer()
	mut arr := []Dyn{}
	arr << Dyn('a')
	arr << null_value()
	mut inner := map[string]Dyn{}
	inner['x'] = Dyn(7)
	arr << Dyn(inner)
	mut m := map[string]Dyn{}
	m['list'] = Dyn(arr)

	buf := s.serialize(m, 'EVENT')!
	back := s.deserialize(buf, 'EVENT')!
	items := as_array(back['list'])
	assert items.len == 3
	assert as_string(items[0]) == 'a'
	assert items[1] is NullValue
	assert as_int(as_map(items[2])['x']) == 7
}

fn test_msgpack_serializer_rejects_garbage() {
	s := new_msgpack_serializer()
	s.deserialize([u8(0xc1)], 'REQ') or {
		assert true
		return
	}
	assert false, 'ожидалась ошибка на неизвестном коде 0xc1'
}

fn test_msgpack_serializer_rejects_trailing_bytes() {
	s := new_msgpack_serializer()
	// карта из одного ключа + лишний байт
	s.deserialize([u8(0x81), 0x61, 0x61, 0x01, 0x00], 'REQ') or {
		assert true
		return
	}
	assert false, 'ожидалась ошибка на хвостовых байтах'
}

fn test_msgpack_serializer_rejects_non_object() {
	s := new_msgpack_serializer()
	s.deserialize([u8(0x93), 0x01, 0x02, 0x03], 'REQ') or {
		assert true
		return
	}
	assert false, 'ожидалась ошибка: массив вместо объекта'
}

fn test_msgpack_date_is_timestamp_ext() {
	// msgpack5 и notepack.io кодируют `Date` как ext-тип -1 (timestamp):
	// 32-битный вариант для целых секунд и 64-битный, если есть миллисекунды.
	s := new_msgpack_serializer()
	mut whole := map[string]Dyn{}
	whole['at'] = Dyn(time.unix(1667775587))
	buf := s.serialize(whole, 'REQ')!
	// 0x81 0xa2 'at' 0xd6 0xff <4 байта секунд>
	assert buf.hex() == '81a26174d6ff63683c63'
	back := s.deserialize(buf, 'REQ')!
	assert back['at'] is time.Time
	assert (back['at'] as time.Time).unix_milli() == 1667775587000

	mut with_ms := map[string]Dyn{}
	with_ms['at'] = Dyn(time.unix_milli(1667775587001))
	buf2 := s.serialize(with_ms, 'REQ')!
	// 0x81 0xa2 'at' 0xd7 0xff <8 байт: 30 бит нс + 34 бита секунд>
	assert buf2.hex() == '81a26174d7ff003d090063683c63'
	back2 := s.deserialize(buf2, 'REQ')!
	assert (back2['at'] as time.Time).unix_milli() == 1667775587001
}

// Строка длиной 16..31 должна кодироваться fixstr (0xa0|n), а не str8 (0xd9):
// msgpack5 и notepack пишут fixstr до 31 байта включительно, и на проводе
// байты обязаны совпадать с эталоном.
fn test_msgpack_fixstr_boundary() {
	s := new_msgpack_serializer()
	for n in [15, 16, 29, 31, 32] {
		mut m := map[string]Dyn{}
		m['s'] = Dyn('x'.repeat(n))
		buf := s.serialize(m, '') or {
			assert false, 'serialize failed: ${err}'
			return
		}
		// 0x81 — fixmap с одной парой, 0xa1 + 's' — fixstr ключа, дальше значение.
		assert buf[0] == 0x81
		assert buf[1] == 0xa1
		assert buf[2] == `s`
		if n <= 31 {
			assert buf[3] == u8(0xa0 | n), 'n=${n}: ${buf[3]:02x}'
		} else {
			assert buf[3] == 0xd9, 'n=${n}: ${buf[3]:02x}'
		}
	}
}

fn assert_msgpack_invalid_packet(data []u8) {
	msgpack_decode(data) or {
		assert err is MoleculerError
		assert (err as MoleculerError).typ == 'INVALID_PACKET_DATA'
		return
	}
	assert false, 'ожидалась ошибка INVALID_PACKET_DATA: ${data.hex()}'
}

fn test_msgpack_rejects_overflowing_lengths() {
	// bin32/str32/array32/map32 с u32::MAX не должны доходить до int или cap.
	for code in [u8(0xc6), 0xdb, 0xdd, 0xdf] {
		assert_msgpack_invalid_packet([code, 0xff, 0xff, 0xff, 0xff])
	}
}

fn test_msgpack_rejects_truncated_array() {
	assert_msgpack_invalid_packet([u8(0x92), 0x01])
}

fn test_msgpack_timestamp96_roundtrip() {
	// Отрицательные секунды и секунды >= 2^34 не помещаются в timestamp64.
	for t in [time.unix_nanosecond(-1, 123456789), time.unix_nanosecond(i64(1) << 34,
		999999999)] {
		buf := msgpack_encode(Dyn(t))!
		assert buf.len == 15
		assert buf[0] == 0xc7
		assert buf[1] == 12
		assert buf[2] == 0xff
		back := msgpack_decode(buf)!
		assert back is time.Time
		got := back as time.Time
		assert got.unix == t.unix
		assert got.nanosecond == t.nanosecond
	}
}

fn test_msgpack_timestamp96_input_and_validation() {
	// ext8/12/-1: nsec=1, signed i64 seconds=-2.
	back := msgpack_decode([u8(0xc7), 0x0c, 0xff, 0x00, 0x00, 0x00, 0x01, 0xff, 0xff,
		0xff, 0xff, 0xff, 0xff, 0xff, 0xfe])!
	assert back is time.Time
	assert (back as time.Time).unix == -2
	assert (back as time.Time).nanosecond == 1

	// timestamp64 и timestamp96 ограничивают nsec диапазоном 0..999999999.
	assert_msgpack_invalid_packet([u8(0xd7), 0xff, 0xee, 0x6b, 0x28, 0x00, 0x00, 0x00,
		0x00, 0x00])
	assert_msgpack_invalid_packet([u8(0xc7), 0x0c, 0xff, 0x3b, 0x9a, 0xca, 0x00, 0x00,
		0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
	assert_msgpack_invalid_packet([u8(0xc7), 0x03, 0xff, 0x00, 0x00, 0x00])
}
