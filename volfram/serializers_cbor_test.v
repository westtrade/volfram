module volfram

import time

// Тесты порта `src/serializers/cbor.js` (volfram/serializers_cbor.v).

fn test_cbor_serializer_roundtrip() {
	s := new_cbor_serializer(none)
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
	// CBOR major type 5 (map)
	assert buf[0] >> 5 == 5

	back := s.deserialize(buf, 'REQ') or {
		assert false, 'deserialize failed: ${err}'
		return
	}
	assert as_string(back['ver']) == '5'
	assert as_string(back['sender']) == 'node-1'
	assert as_int(as_map(back['data'])['n']) == 42
	assert as_bool(as_map(back['data'])['ok'])
}

fn test_cbor_serializer_negative_and_float() {
	s := new_cbor_serializer(none)
	mut m := map[string]Dyn{}
	m['neg'] = Dyn(-1)
	m['big'] = Dyn(-1000)
	m['f'] = Dyn(2.25)

	buf := s.serialize(m, 'EVENT')!
	back := s.deserialize(buf, 'EVENT')!
	assert as_int(back['neg']) == -1
	assert as_int(back['big']) == -1000
	assert as_f64(back['f']) == 2.25
}

fn test_cbor_serializer_nested_arrays_and_null() {
	s := new_cbor_serializer(none)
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

fn test_cbor_serializer_rejects_garbage() {
	s := new_cbor_serializer(none)
	s.deserialize([u8(0x1c)], 'REQ') or {
		assert true
		return
	}
	assert false, 'ожидалась ошибка на недопустимом маркере длины'

}

fn test_cbor_serializer_rejects_non_object() {
	s := new_cbor_serializer(none)
	// CBOR массив из двух чисел
	s.deserialize([u8(0x82), 0x01, 0x02], 'REQ') or {
		assert true
		return
	}
	assert false, 'ожидалась ошибка: массив вместо объекта'

}

fn test_cbor_date_is_tag_1() {
	// cbor-x кодирует `Date` тегом 1: целые секунды — целым, миллисекунды —
	// float64. Это единственный способ обменяться датой с JS-узлом.
	s := new_cbor_serializer(none)
	mut whole := map[string]Dyn{}
	whole['at'] = Dyn(time.unix(1667775587))
	buf := s.serialize(whole, 'REQ')!
	// 0xa1 0x62 'at' 0xc1 0x1a <4 байта секунд>
	assert buf.hex() == 'a1626174c11a63683c63'
	back := s.deserialize(buf, 'REQ')!
	assert back['at'] is time.Time
	assert (back['at'] as time.Time).unix_milli() == 1667775587000

	mut with_ms := map[string]Dyn{}
	with_ms['at'] = Dyn(time.unix_milli(1667775587001))
	buf2 := s.serialize(with_ms, 'REQ')!
	assert buf2.hex() == 'a1626174c1fb41d8da0f18c01062'
	back2 := s.deserialize(buf2, 'REQ')!
	assert (back2['at'] as time.Time).unix_milli() == 1667775587001
}

fn assert_cbor_invalid_packet(data []u8) {
	cbor_decode(data) or {
		assert err is MoleculerError
		assert (err as MoleculerError).typ == 'INVALID_PACKET_DATA'
		return
	}
	assert false, 'ожидалась ошибка INVALID_PACKET_DATA: ${data.hex()}'
}

fn test_cbor_rejects_overflowing_lengths() {
	// Девять байтов: маркер длины u64 и u64::MAX. До проверки нельзя
	// преобразовывать длину в int, выделять память или резать срез.
	for initial in [u8(0x5b), 0x7b, 0x9b, 0xbb] {
		mut data := [initial]
		data << []u8{len: 8, init: 0xff}
		assert data.len == 9
		assert_cbor_invalid_packet(data)
	}
}
