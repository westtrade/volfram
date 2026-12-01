module vanadium

// Тесты порта `src/transporters/index.js` из MoleculerJS v0.15.2.

fn test_transporter_names_order() {
	names := transporter_names()
	assert names.len == 9
	assert names == ['Base', 'Fake', 'NATS', 'MQTT', 'Redis', 'AMQP', 'AMQP10', 'Kafka', 'TCP']!
}

fn test_transporter_canonical_name_case_insensitive() {
	assert transporter_canonical_name('nats') or { '' } == 'NATS'
	assert transporter_canonical_name('NATS') or { '' } == 'NATS'
	assert transporter_canonical_name('ReDiS') or { '' } == 'Redis'
	assert transporter_canonical_name('tcp') or { '' } == 'TCP'
	assert transporter_canonical_name('kafka') or { '' } == 'Kafka'
	assert transporter_canonical_name('amqp10') or { '' } == 'AMQP10'
}

fn test_transporter_canonical_name_unknown() {
	assert transporter_canonical_name('nats-extra') == none
	assert transporter_canonical_name('') == none
}

fn test_new_transporter_by_name_all_known() {
	for name in transporter_names() {
		res := new_transporter_by_name(name, none)!
		assert is_transporter_instance(res.value), '${name} не распознан как транспорт'
	}
}

fn test_new_transporter_by_name_unknown_is_error() {
	if _ := new_transporter_by_name('no-such', none) {
		assert false, 'должно быть ошибкой'
	} else {
		caught := err
		assert caught is MoleculerError
		assert caught.msg().contains("Invalid transporter type 'no-such'.")
		assert caught.typ == 'BROKER_OPTIONS_ERROR'
	}
}

fn test_resolve_transporter_by_plain_name() {
	res := resolve_transporter(Dyn('nats'))!
	assert transporter_type_of(res.value) == 'NATS'
}

fn test_resolve_transporter_by_url_schemes() {
	assert transporter_type_of(resolve_transporter(Dyn('nats://localhost:4222'))!.value) == 'NATS'
	assert transporter_type_of(resolve_transporter(Dyn('mqtt://localhost:1883'))!.value) == 'MQTT'
	assert transporter_type_of(resolve_transporter(Dyn('mqtts://host:8883'))!.value) == 'MQTT'
	assert transporter_type_of(resolve_transporter(Dyn('redis://localhost:6379'))!.value) == 'Redis'
	assert transporter_type_of(resolve_transporter(Dyn('rediss://host:6380'))!.value) == 'Redis'
	assert transporter_type_of(resolve_transporter(Dyn('amqp://localhost'))!.value) == 'AMQP'
	assert transporter_type_of(resolve_transporter(Dyn('amqps://localhost'))!.value) == 'AMQP'
	assert transporter_type_of(resolve_transporter(Dyn('amqp10://localhost'))!.value) == 'AMQP10'
	assert transporter_type_of(resolve_transporter(Dyn('kafka://localhost:9092'))!.value) == 'Kafka'
	assert transporter_type_of(resolve_transporter(Dyn('tcp://localhost:6000'))!.value) == 'TCP'
}

fn test_resolve_transporter_url_keeps_string_in_options() {
	res := resolve_transporter(Dyn('nats://localhost:4222'))!
	assert res.value is TransporterNATS
	t := res.value as TransporterNATS
	assert as_string(t.TransporterBase.opts) == 'nats://localhost:4222'
}

fn test_resolve_transporter_invalid_url_scheme() {
	if _ := resolve_transporter(Dyn('http://example.com')) {
		assert false, 'должно быть ошибкой'
	} else {
		caught := err
		assert caught.msg().contains("Invalid transporter type 'http://example.com'.")
	}
}

fn test_resolve_transporter_map_default_type_is_nats() {
	mut m := map[string]Dyn{}
	res := resolve_transporter(Dyn(m))!
	assert transporter_type_of(res.value) == 'NATS'
}

fn test_resolve_transporter_map_with_type() {
	mut m := map[string]Dyn{}
	m['type'] = Dyn('Redis')
	res := resolve_transporter(Dyn(m))!
	assert transporter_type_of(res.value) == 'Redis'
}

fn test_resolve_transporter_map_invalid_type() {
	mut m := map[string]Dyn{}
	m['type'] = Dyn('nope')
	if _ := resolve_transporter(Dyn(m)) {
		assert false, 'должно быть ошибкой'
	} else {
		caught := err
		assert caught.msg().contains("Invalid transporter type 'nope'.")
	}
}

fn test_resolve_transporter_returns_existing_instance() {
	base := new_transporter_base(none)
	res := resolve_transporter(Dyn(base))!
	// `is &TransporterBase` V 0.5.2 не понимает (`unknown type`); для Dyn,
	// хранящего указатель, работает проверка без амперсанда.
	assert res.value is TransporterBase
}

fn test_is_transporter_instance_false_for_plain_values() {
	assert !is_transporter_instance(Dyn('NATS'))
	assert !is_transporter_instance(Dyn(42))
	assert !is_transporter_instance(Dyn(map[string]Dyn{}))
}

fn test_transporter_type_of_unknown() {
	assert transporter_type_of(Dyn('x')) == ''
	assert transporter_type_of(Dyn(1)) == ''
}
