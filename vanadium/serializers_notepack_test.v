module vanadium

// Тесты порта `src/serializers/notepack.js` (vanadium/serializers_notepack.v).

fn test_notepack_serializer_roundtrip() {
	s := new_notepack_serializer()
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
	// MessagePack-карта: первый байт — fixmap
	assert buf[0] & 0xf0 == 0x80

	back := s.deserialize(buf, 'REQ') or {
		assert false, 'deserialize failed: ${err}'
		return
	}
	assert as_string(back['ver']) == '5'
	assert as_string(back['sender']) == 'node-1'
	assert as_int(as_map(back['data'])['n']) == 42
	assert as_bool(as_map(back['data'])['ok'])
}

fn test_notepack_serializer_keeps_numbers_and_nulls() {
	s := new_notepack_serializer()
	mut arr := []Dyn{}
	arr << Dyn(1)
	arr << null_value()
	arr << Dyn(-7)
	mut m := map[string]Dyn{}
	m['list'] = Dyn(arr)
	m['f'] = Dyn(1.5)

	buf := s.serialize(m, 'EVENT')!
	back := s.deserialize(buf, 'EVENT')!
	items := as_array(back['list'])
	assert items.len == 3
	assert as_int(items[0]) == 1
	assert items[1] is NullValue
	assert as_int(items[2]) == -7
	assert as_f64(back['f']) == 1.5
}

fn test_notepack_serializer_rejects_garbage() {
	s := new_notepack_serializer()
	s.deserialize([u8(0xc1)], 'REQ') or {
		assert true
		return
	}
	assert false, 'ожидалась ошибка на неизвестном коде 0xc1'

}

fn test_notepack_serializer_rejects_non_object() {
	s := new_notepack_serializer()
	s.deserialize([u8(0x93), 0x01, 0x02, 0x03], 'REQ') or {
		assert true
		return
	}
	assert false, 'ожидалась ошибка: массив вместо объекта'

}
