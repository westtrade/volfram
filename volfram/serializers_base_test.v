module volfram

// Тесты порта `src/serializers/base.js` (volfram/serializers_base.v).

// bytes_of — содержимое `[]u8`-значения как строка.
//
// Транспортный вид JSON-поля — байты (`Buffer.from(...)` в оригинале), а не
// строка, поэтому `as_string` тут не подходит.
fn bytes_of(v Dyn) string {
	if v is []u8 {
		return v.bytestr()
	}
	return as_string(v)
}

fn test_json_encode_any_nested() {
	mut m := map[string]Dyn{}
	m['b'] = Dyn(2)
	m['a'] = Dyn('x')
	mut arr := []Dyn{}
	arr << Dyn(true)
	arr << null_value()
	arr << Dyn(1.5)
	m['c'] = Dyn(arr)
	// Ключи сортируются — результат детерминирован.
	assert json_encode_any(Dyn(m)) == '{"a":"x","b":2,"c":[true,null,1.5]}'
}

fn test_json_encode_any_escapes_and_buffer() {
	assert json_encode_any(Dyn('a"b\\c\n\t\u0001')) == '"a\\"b\\\\c\\n\\t\\u0001"'
	assert json_encode_any(Dyn([u8(1), u8(2)])) == '{"type":"Buffer","data":[1,2]}'
	assert json_encode_any(Dyn(int(7))) == '7'
	assert json_encode_any(Dyn(i64(8))) == '8'
	assert json_encode_any(Dyn(false)) == 'false'
}

fn test_json_decode_any_roundtrip() {
	v := json_decode_any('{"a":"x","b":2,"c":[true,null,1.5],"d":{"e":"\\u00e9"}}') or {
		assert false, 'decode failed: ${err}'
		return
	}
	m := as_map(v)
	assert as_string(m['a']) == 'x'
	assert as_int(m['b']) == 2
	arr := as_array(m['c'])
	assert arr.len == 3
	assert as_bool(arr[0])
	assert is_null(arr[1])
	assert arr[2] is f64
	inner := as_map(m['d'])
	assert as_string(inner['e']) == 'é'
}

fn test_json_decode_any_invalid() {
	mut failed := false
	json_decode_any('{"a":') or { failed = true }
	assert failed, 'битый JSON должен давать ошибку'
	failed = false
	json_decode_any('{"a":1} trailing') or { failed = true }
	assert failed, 'мусор после значения должен давать ошибку'
}

fn test_serializer_abstract_methods() {
	s := new_serializer()
	mut ser_err := ''
	_ := s.serialize(map[string]Dyn{}, packet_type_request) or {
		ser_err = err.msg()
		[]u8{}
	}
	assert ser_err == 'Not implemented method!'
	mut de_err := ''
	_ := s.deserialize([u8(1)], packet_type_request) or {
		e := err as MoleculerError
		assert e.code() == 500
		assert e.typ == 'NOT_IMPLEMENTED'
		de_err = e.message
		map[string]Dyn{}
	}
	assert de_err == 'Not implemented method!'
}

fn test_convert_data_to_transport() {
	s := new_serializer()
	mut obj := map[string]Dyn{}
	// undefined
	s.convert_data_to_transport(mut obj, 'params', 'paramsType')
	assert as_int(obj['paramsType']) == datatype_undefined
	assert 'params' !in obj
	// null
	obj['params'] = null_value()
	s.convert_data_to_transport(mut obj, 'params', 'paramsType')
	assert as_int(obj['paramsType']) == datatype_null
	// buffer
	obj['params'] = Dyn([u8(1), u8(2)])
	s.convert_data_to_transport(mut obj, 'params', 'paramsType')
	assert as_int(obj['paramsType']) == datatype_buffer
	assert as_string(obj['params']) == ''
	// json
	mut inner := map[string]Dyn{}
	inner['n'] = Dyn(5)
	obj['params'] = Dyn(inner)
	s.convert_data_to_transport(mut obj, 'params', 'paramsType')
	assert as_int(obj['paramsType']) == datatype_json
	assert obj['params'] is []u8
	assert bytes_of(obj['params']) == '{"n":5}'
}

fn test_convert_data_from_transport() {
	s := new_serializer()
	mut obj := map[string]Dyn{}
	obj['params'] = Dyn('{"n":5}')
	obj['paramsType'] = Dyn(datatype_json)
	s.convert_data_from_transport(mut obj, 'params', 'paramsType') or {
		assert false, '${err}'
		return
	}
	assert 'paramsType' !in obj
	assert as_int(as_map(obj['params'])['n']) == 5

	// null
	mut o2 := map[string]Dyn{}
	o2['data'] = Dyn('null')
	o2['dataType'] = Dyn(datatype_null)
	s.convert_data_from_transport(mut o2, 'data', 'dataType')!
	assert is_null(o2['data'])

	// undefined — поле удаляется
	mut o3 := map[string]Dyn{}
	o3['data'] = Dyn('whatever')
	o3['dataType'] = Dyn(datatype_undefined)
	s.convert_data_from_transport(mut o3, 'data', 'dataType')!
	assert 'data' !in o3

	// битый JSON — ошибка
	mut o4 := map[string]Dyn{}
	o4['data'] = Dyn('{oops')
	o4['dataType'] = Dyn(datatype_json)
	mut bad := false
	s.convert_data_from_transport(mut o4, 'data', 'dataType') or { bad = true }
	assert bad, 'битый JSON должен давать ошибку'
}

fn test_serialize_custom_fields_request_and_response() {
	s := new_serializer()
	mut req := map[string]Dyn{}
	mut params := map[string]Dyn{}
	params['a'] = Dyn(1)
	req['params'] = Dyn(params)
	mut meta := map[string]Dyn{}
	meta['user'] = Dyn('bob')
	req['meta'] = Dyn(meta)
	out := s.serialize_custom_fields(packet_type_request, mut req)
	assert as_int(out['paramsType']) == datatype_json
	assert out['params'] is []u8
	assert bytes_of(out['params']) == '{"a":1}'
	assert as_string(out['meta']) == '{"user":"bob"}'

	// ERROR в ответе тоже приводится к строке
	mut res := map[string]Dyn{}
	mut e := map[string]Dyn{}
	e['message'] = Dyn('boom')
	res['error'] = Dyn(e)
	res['dataType'] = Dyn(datatype_undefined)
	out2 := s.serialize_custom_fields(packet_type_response, mut res)
	assert as_string(out2['error']) == '{"message":"boom"}'

	// INFO: services/config/metadata
	mut info := map[string]Dyn{}
	info['services'] = Dyn([]Dyn{})
	info['config'] = Dyn(map[string]Dyn{})
	out3 := s.serialize_custom_fields(packet_type_info, mut info)
	assert as_string(out3['services']) == '[]'
	assert as_string(out3['config']) == '{}'
}

fn test_deserialize_custom_fields_roundtrip() {
	s := new_serializer()
	mut req := map[string]Dyn{}
	mut params := map[string]Dyn{}
	params['a'] = Dyn(1)
	req['params'] = Dyn(params)
	req['meta'] = Dyn(map[string]Dyn{})
	mut enc := s.serialize_custom_fields(packet_type_request, mut req)
	dec := s.deserialize_custom_fields(packet_type_request, mut enc) or {
		assert false, '${err}'
		return
	}
	assert as_int(as_map(dec['params'])['a']) == 1
	assert 'paramsType' !in dec
	assert as_map(dec['meta']).len == 0
}

fn test_packet_any_roundtrip() {
	mut p := new_packet(packet_type_request, 'node-2')
	mut payload := map[string]Dyn{}
	payload['id'] = Dyn('abc')
	p.payload = Dyn(payload)
	m := to_any_packet(&p)
	assert as_string(m['type']) == packet_type_request
	assert as_string(m['target']) == 'node-2'
	back := from_any_packet(m)
	assert back.typ == packet_type_request
	assert back.target == 'node-2'
	assert as_string(back.payload_map()['id']) == 'abc'

	// пустой пакет: type по умолчанию '???', payload — пустая карта
	empty := from_any_packet(map[string]Dyn{})
	assert empty.typ == packet_unknown
	assert empty.payload_map().len == 0
}

fn test_null_marker() {
	assert is_null(null_value())
	assert !is_null(Dyn(0))
	assert !is_null(Dyn(''))
}

fn test_event_data_is_buffer_on_the_wire() {
	// В оригинале `data` после `serializeCustomFields` — `Buffer`, поэтому
	// JSON-сериализатор печатает его как `{"type":"Buffer","data":[...]}`,
	// а не как строку с JSON внутри. От этого зависит совместимость с
	// JS-узлом: там поле читается как бинарь (`DATATYPE_JSON` + Buffer).
	s := new_serializer()
	mut obj := map[string]Dyn{}
	mut data := map[string]Dyn{}
	data['id'] = Dyn(5)
	obj['data'] = Dyn(data)
	mut out := s.serialize_custom_fields(packet_type_event, mut obj)
	assert out['data'] is []u8
	assert bytes_of(out['data']) == '{"id":5}'
	js := new_json_serializer()
	buf := js.serialize(out, packet_type_event)!
	assert buf.bytestr() == '{"data":{"type":"Buffer","data":[123,34,105,100,34,58,53,125]},"dataType":2}'
	// и обратно: байты разворачиваются в объект
	back := s.deserialize_custom_fields(packet_type_event, mut out) or {
		assert false, '${err}'
		return
	}
	assert as_int(as_map(back['data'])['id']) == 5
}
