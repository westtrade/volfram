module vanadium

// Тесты порта `src/serializers/json.js` (vanadium/serializers_json.v).

fn test_json_serializer_serialize_roundtrip() {
	s := new_json_serializer()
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

fn test_json_serializer_keeps_nested_arrays_and_null() {
	s := new_json_serializer()
	mut arr := []Dyn{}
	arr << Dyn(1)
	arr << null_value()
	arr << Dyn('x')
	mut m := map[string]Dyn{}
	m['list'] = Dyn(arr)

	buf := s.serialize(m, 'EVENT')!
	text := buf.bytestr()
	assert text == '{"list":[1,null,"x"]}'

	back := s.deserialize(buf, 'EVENT')!
	list := as_array(back['list'])
	assert list.len == 3
	assert as_int(list[0]) == 1
	assert is_null(list[1])
	assert as_string(list[2]) == 'x'
}

fn test_json_serializer_errors_on_broken_json() {
	s := new_json_serializer()
	s.deserialize('{oops'.bytes(), 'REQ') or {
		assert true
		return
	}
	assert false, 'ожидалась ошибка разбора'
}

fn test_json_serializer_errors_on_non_object() {
	s := new_json_serializer()
	s.deserialize('[1,2]'.bytes(), 'REQ') or {
		assert true
		return
	}
	assert false, 'ожидалась ошибка: ожидался объект'
}

fn test_json_serializer_escapes_special_chars() {
	s := new_json_serializer()
	mut m := map[string]Dyn{}
	m['s'] = Dyn('a"b\nc')
	buf := s.serialize(m, 'REQ')!
	assert buf.bytestr() == '{"s":"a\\"b\\nc"}'
	back := s.deserialize(buf, 'REQ')!
	assert as_string(back['s']) == 'a"b\nc'
}
