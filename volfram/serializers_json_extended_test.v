module volfram

// Тесты порта `src/serializers/json-extended.js`
// (volfram/serializers_json_extended.v).

import time

fn test_json_ext_plain_json_roundtrip() {
	s := new_json_ext_serializer(none)
	mut m := map[string]Dyn{}
	m['a'] = Dyn('x')
	m['b'] = Dyn(2)
	buf := s.serialize(m, 'REQ')!
	assert buf.bytestr() == '{"a":"x","b":2}'
	back := s.deserialize(buf, 'REQ')!
	assert as_string(back['a']) == 'x'
	assert as_int(back['b']) == 2
}

fn test_json_ext_date_roundtrip() {
	s := new_json_ext_serializer(none)
	ts := time.unix_milli(1700000000123)
	mut m := map[string]Dyn{}
	m['at'] = Dyn(ts)
	buf := s.serialize(m, 'REQ')!
	assert buf.bytestr() == '{"at":"[[DT]]1700000000123"}'
	back := s.deserialize(buf, 'REQ')!
	assert back['at'] is time.Time
	got := back['at'] as time.Time
	assert got.unix_milli() == 1700000000123
}

fn test_json_ext_buffer_roundtrip() {
	s := new_json_ext_serializer(none)
	data := [u8(1), u8(2), u8(3)]
	mut m := map[string]Dyn{}
	m['bin'] = Dyn(data)
	buf := s.serialize(m, 'REQ')!
	assert buf.bytestr() == '{"bin":"[[BF]]AQID"}'
	back := s.deserialize(buf, 'REQ')!
	assert back['bin'] is []u8
	// `as []u8` внутри *_test.v этого модуля даёт битый C-каст в V 0.5.2
	// (`cannot cast interface value to []u8`), поэтому содержимое сверяем через
	// повторную сериализацию.
	back_buf := s.serialize(back, 'REQ')!
	assert back_buf.bytestr() == '{"bin":"[[BF]]AQID"}'
}

fn test_json_ext_map_and_set_markers() {
	s := new_json_ext_serializer(none)
	mut entries := map[string]Dyn{}
	entries['k'] = Dyn('v')
	mut items := []Dyn{}
	items << Dyn(1)
	items << Dyn(2)
	mut m := map[string]Dyn{}
	m['mp'] = Dyn(JsonExtMap{
		entries: entries
	})
	m['st'] = Dyn(JsonExtSet{
		items: items
	})
	buf := s.serialize(m, 'REQ')!
	back := s.deserialize(buf, 'REQ')!
	assert back['mp'] is JsonExtMap
	assert as_string((back['mp'] as JsonExtMap).entries['k']) == 'v'
	assert back['st'] is JsonExtSet
	assert (back['st'] as JsonExtSet).items.len == 2
}

fn test_json_ext_escapes_double_bracket_strings() {
	s := new_json_ext_serializer(none)
	mut m := map[string]Dyn{}
	m['s'] = Dyn('[[DT]]not-a-date')
	buf := s.serialize(m, 'REQ')!
	assert buf.bytestr() == '{"s":"[[ES]][[DT]]not-a-date"}'
	back := s.deserialize(buf, 'REQ')!
	assert as_string(back['s']) == '[[DT]]not-a-date'
}

fn test_json_ext_nested_arrays_are_converted() {
	s := new_json_ext_serializer(none)
	mut inner := []Dyn{}
	inner << Dyn(time.unix_milli(1000))
	mut m := map[string]Dyn{}
	m['list'] = Dyn(inner)
	buf := s.serialize(m, 'REQ')!
	assert buf.bytestr() == '{"list":["[[DT]]1000"]}'
	back := s.deserialize(buf, 'REQ')!
	list := as_array(back['list'])
	assert list.len == 1
	assert list[0] is time.Time
}

fn test_json_ext_null_is_plain_null() {
	s := new_json_ext_serializer(none)
	mut m := map[string]Dyn{}
	m['n'] = null_value()
	buf := s.serialize(m, 'REQ')!
	assert buf.bytestr() == '{"n":null}'
	back := s.deserialize(buf, 'REQ')!
	assert is_null(back['n'])
}

fn test_json_ext_custom_type_roundtrip() {
	s := new_json_ext_serializer(JSONExtSerializerOptions{
		customs: [
			JsonExtCustom{
				prefix:      'MY'
				check:       fn (v Dyn, key string, parent Dyn) bool {
					_ = key
					_ = parent
					return v is BigNumber
				}
				serialize:   fn (v Dyn, key string, parent Dyn) string {
					_ = key
					_ = parent
					return (v as BigNumber).value
				}
				deserialize: fn (value string, key string) Dyn {
					_ = key
					return Dyn(BigNumber{
						value: value
					})
				}
			},
		]
	})
	mut m := map[string]Dyn{}
	m['big'] = Dyn(BigNumber{
		value: '12345678901234567890'
	})
	buf := s.serialize(m, 'REQ')!
	assert buf.bytestr() == '{"big":"[[MY]]12345678901234567890"}'
	back := s.deserialize(buf, 'REQ')!
	assert back['big'] is BigNumber
	assert (back['big'] as BigNumber).value == '12345678901234567890'
}

struct BigNumber {
	value string
}

fn test_json_ext_bigint_roundtrip() {
	// В JS `BigInt` — отдельный тип: `JSON.stringify` на нём падает, а
	// `json-extended` помечает его `[[BI]]`. Разобранное значение обязано
	// уехать обратно с тем же префиксом, иначе JS-узел получит `Number`.
	s := new_json_ext_serializer(none)
	mut m := map[string]Dyn{}
	m['big'] = Dyn(JsonExtBigInt{
		s: '98765432123456789'
	})
	buf := s.serialize(m, 'REQ')!
	assert buf.bytestr() == '{"big":"[[BI]]98765432123456789"}'
	back := s.deserialize(buf, 'REQ')!
	assert back['big'] is JsonExtBigInt
	assert (back['big'] as JsonExtBigInt).s == '98765432123456789'
	// повторная сериализация не должна превращать BigInt в число
	again := s.serialize(back, 'REQ')!
	assert again.bytestr() == '{"big":"[[BI]]98765432123456789"}'
}
