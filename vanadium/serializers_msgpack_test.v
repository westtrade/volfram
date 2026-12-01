module vanadium

// Тесты порта `src/serializers/msgpack.js` (vanadium/serializers_msgpack.v).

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
