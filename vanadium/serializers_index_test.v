module vanadium

// Тесты порта `src/serializers/index.js` (vanadium/serializers_index.v):
// список имён, resolve по строке/объекту/экземпляру, ошибка неизвестного
// имени, передача опций в конструкторы.

fn test_serializer_names_sorted_and_complete() {
	names := serializer_names()
	assert names.len == 6
	assert names[0] == 'Base'
	assert names[1] == 'CBOR'
	assert names[2] == 'JSON'
	assert names[3] == 'JSONExt'
	assert names[4] == 'MsgPack'
	assert names[5] == 'Notepack'
	// Порядок по возрастанию — как требует детерминированный вывод.
	mut prev := ''
	for n in names {
		assert n > prev
		prev = n
	}
}

fn test_resolve_serializer_by_name() {
	// Имена сравниваются без учёта регистра (порт getByName).
	r1 := resolve_serializer(Dyn('json')) or {
		assert false, 'JSON: ${err.msg()}'
		return
	}
	assert r1.value is JSONSerializer

	r2 := resolve_serializer(Dyn('MsgPack')) or {
		assert false, 'MsgPack: ${err.msg()}'
		return
	}
	assert r2.value is MsgPackSerializer

	r3 := resolve_serializer(Dyn('CBOR')) or { assert false; return }
	assert r3.value is CborSerializer

	r4 := resolve_serializer(Dyn('notepack')) or { assert false; return }
	assert r4.value is NotepackSerializer

	r5 := resolve_serializer(Dyn('jsonext')) or { assert false; return }
	assert r5.value is JSONExtSerializer

	r6 := resolve_serializer(Dyn('base')) or { assert false; return }
	assert r6.value is Serializer
}

fn test_resolve_serializer_unknown_name_errors() {
	resolve_serializer(Dyn('protobuf')) or {
		assert err.msg() == "Invalid serializer type 'protobuf'."
		assert err.code() == 500
		return
	}
	assert false, 'ожидалась ошибка INVALID_SERIALIZER'
}

fn test_resolve_serializer_defaults_to_json() {
	// `return new Serializers.JSON()` в конце resolve.
	r := resolve_serializer(Dyn(42)) or { assert false; return }
	assert r.value is JSONSerializer

	// Объект без type — `opt.type || "JSON"`.
	empty := map[string]Dyn{}
	r2 := resolve_serializer(Dyn(empty)) or { assert false; return }
	assert r2.value is JSONSerializer
}

fn test_resolve_serializer_object_with_options() {
	mut cfg := map[string]Dyn{}
	cfg['type'] = Dyn('json')
	mut opts := map[string]Dyn{}
	opts['foo'] = Dyn('bar')
	cfg['options'] = Dyn(opts)

	r := resolve_serializer(Dyn(cfg)) or { assert false, err.msg(); return }
	assert r.value is JSONSerializer
	s := r.value as JSONSerializer
	assert as_string(s.opts['foo'] or { Dyn('') }) == 'bar'
}

fn test_resolve_serializer_object_without_type_uses_options() {
	mut opts := map[string]Dyn{}
	opts['k'] = Dyn(1)
	mut cfg := map[string]Dyn{}
	cfg['options'] = Dyn(opts)

	r := resolve_serializer(Dyn(cfg)) or { assert false; return }
	assert r.value is JSONSerializer
	s := r.value as JSONSerializer
	assert as_int(s.opts['k'] or { Dyn(0) }) == 1
}

fn test_resolve_serializer_returns_instance_as_is() {
	mut src := new_json_serializer()
	src.Serializer.opts = map[string]Dyn{'marker': Dyn(7)}
	// Упаковка в Dyn, чтобы передать в resolve_serializer.
	wrapped := Dyn(src)
	r := resolve_serializer(wrapped) or { assert false; return }
	assert r.value is JSONSerializer
	back := r.value as JSONSerializer
	assert as_int(back.opts['marker'] or { Dyn(0) }) == 7
}

fn test_resolve_serializer_object_bad_type_errors() {
	mut cfg := map[string]Dyn{}
	cfg['type'] = Dyn(99)
	resolve_serializer(Dyn(cfg)) or {
		assert err.msg() == "Invalid serializer type '99'."
		assert err.code() == 500
		return
	}
	assert false, 'нестроковый type обязан давать ошибку'
}

fn test_json_ext_options_customs_are_kept() {
	mut opts := map[string]Dyn{}
	mut customs := []Dyn{}
	customs << Dyn(JsonExtCustom{
		prefix: '[[X]]'
	})
	opts['customs'] = Dyn(customs)

	r := new_serializer_by_name('jsonext', opts) or { assert false; return }
	assert r.value is JSONExtSerializer
	s := r.value as JSONExtSerializer
	assert s.opts.customs.len == 1
	assert s.opts.customs[0].prefix == '[[X]]'
	assert s.has_custom_types
}

fn test_cbor_options_are_applied() {
	mut opts := map[string]Dyn{}
	opts['useRecords'] = Dyn(true)
	opts['useTag259ForMaps'] = Dyn(true)

	r := new_serializer_by_name('cbor', opts) or { assert false; return }
	assert r.value is CborSerializer
	s := r.value as CborSerializer
	assert s.opts.use_records
	assert s.opts.use_tag259_for_maps
}

fn test_new_serializer_by_name_unknown_errors() {
	new_serializer_by_name('xml', none) or {
		assert err.msg() == "Invalid serializer type 'xml'."
		return
	}
	assert false, 'ожидалась ошибка для неизвестного имени'
}

fn test_is_serializer_instance() {
	assert is_serializer_instance(Dyn(new_json_serializer()))
	assert is_serializer_instance(Dyn(new_msgpack_serializer()))
	assert !is_serializer_instance(Dyn('JSON'))
	assert !is_serializer_instance(Dyn(1))
}

fn test_resolved_serializer_serializes() {
	r := resolve_serializer(Dyn('msgpack')) or { assert false; return }
	assert r.value is MsgPackSerializer
	s := r.value as MsgPackSerializer
	mut obj := map[string]Dyn{}
	obj['ver'] = Dyn('5')
	buf := s.serialize(obj, 'REQ') or { assert false, err.msg(); return }
	assert buf.len > 0
	back := s.deserialize(buf, 'REQ') or { assert false, err.msg(); return }
	assert as_string(back['ver'] or { Dyn('') }) == '5'
}
