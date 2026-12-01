module vanadium

// Тесты порта `src/packets.js`: значения констант и поведение конструктора
// Packet (подстановка '???' и пустого payload).

fn test_packet_type_constants() {
	assert packet_unknown == '???'
	assert packet_gossip_req == 'GOSSIP_REQ'
	assert packet_gossip_res == 'GOSSIP_RES'
	assert packet_gossip_hello == 'GOSSIP_HELLO'

	// Базовые типы живут в constants.v — сверяем, что порт их видит.
	assert packet_type_event == 'EVENT'
	assert packet_type_request == 'REQ'
	assert packet_type_response == 'RES'
	assert packet_type_discover == 'DISCOVER'
	assert packet_type_info == 'INFO'
	assert packet_type_disconnect == 'DISCONNECT'
	assert packet_type_heartbeat == 'HEARTBEAT'
	assert packet_type_ping == 'PING'
	assert packet_type_pong == 'PONG'
}

fn test_datatype_constants() {
	assert datatype_undefined == 0
	assert datatype_null == 1
	assert datatype_json == 2
	assert datatype_buffer == 3
}

fn test_new_packet_defaults() {
	p := new_packet('', 'node-1')
	assert p.typ == packet_unknown
	assert p.target == 'node-1'
	// payload || {} — отсутствующий payload становится пустой картой.
	assert p.payload is map[string]Dyn
	assert p.payload_map().len == 0
}

fn test_new_packet_keeps_type_and_target() {
	p := new_packet(packet_type_request, 'node-2', Dyn(map[string]Dyn{}))
	assert p.typ == 'REQ'
	assert p.target == 'node-2'
}

fn test_new_packet_map_payload() {
	payload := map[string]Dyn{
		'id':   Dyn('req-1')
		'name': Dyn('math.add')
	}
	p := new_packet(packet_type_request, 'node-3', Dyn(payload))
	assert p.payload_map().len == 2
	id := p.payload_map()['id'] as string
	assert id == 'req-1'
	name := p.payload_map()['name'] as string
	assert name == 'math.add'
}

fn test_new_packet_string_payload() {
	p := new_packet(packet_type_event, '', Dyn('raw-payload'))
	raw := p.payload as string
	assert raw == 'raw-payload'
	// Не-карта в payload_map даёт пустую карту, а не панику.
	assert p.payload_map().len == 0
}

fn test_new_packet_int_payload() {
	p := new_packet(packet_type_response, 'n', Dyn(42))
	assert p.payload as int == 42
}

fn test_payload_map_returns_same_map() {
	payload := map[string]Dyn{'k': Dyn(1)}
	p := new_packet('REQ', 'n', Dyn(payload))
	m := p.payload_map()
	assert m.len == 1
	k := m['k'] as int
	assert k == 1
}
