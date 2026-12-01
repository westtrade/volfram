module vanadium

// Тесты порта `src/transporters/tcp/constants.js`
// (vanadium/transporters_tcp_constants.v).

fn test_packet_ids_values() {
	assert packet_event_id == 1
	assert packet_request_id == 2
	assert packet_response_id == 3
	assert packet_ping_id == 4
	assert packet_pong_id == 5
	assert packet_gossip_req_id == 6
	assert packet_gossip_res_id == 7
	assert packet_gossip_hello_id == 8
}

fn test_ignorable_errors_exact() {
	assert ignorable_errors.len == 8
	assert ignorable_errors == [
		'ECONNREFUSED',
		'ECONNRESET',
		'ETIMEDOUT',
		'EHOSTUNREACH',
		'ENETUNREACH',
		'ENETDOWN',
		'EPIPE',
		'ENOENT',
	]
}

fn test_is_ignorable_error() {
	assert is_ignorable_error('ECONNRESET')
	assert is_ignorable_error('EPIPE')
	assert !is_ignorable_error('EACCES')
	assert !is_ignorable_error('')
}

fn test_resolve_packet_id_all() {
	assert resolve_packet_id(packet_type_event)! == 1
	assert resolve_packet_id(packet_type_request)! == 2
	assert resolve_packet_id(packet_type_response)! == 3
	assert resolve_packet_id(packet_type_ping)! == 4
	assert resolve_packet_id(packet_type_pong)! == 5
	assert resolve_packet_id(packet_gossip_req)! == 6
	assert resolve_packet_id(packet_gossip_res)! == 7
	assert resolve_packet_id(packet_gossip_hello)! == 8
}

fn test_resolve_packet_type_all() {
	assert resolve_packet_type(1)! == packet_type_event
	assert resolve_packet_type(2)! == packet_type_request
	assert resolve_packet_type(3)! == packet_type_response
	assert resolve_packet_type(4)! == packet_type_ping
	assert resolve_packet_type(5)! == packet_type_pong
	assert resolve_packet_type(6)! == packet_gossip_req
	assert resolve_packet_type(7)! == packet_gossip_res
	assert resolve_packet_type(8)! == packet_gossip_hello
}

fn test_resolve_roundtrip() {
	for id in [1, 2, 3, 4, 5, 6, 7, 8] {
		typ := resolve_packet_type(id)!
		assert resolve_packet_id(typ)! == id
	}
}

fn test_resolve_unknown_errors() {
	mut msg := ''
	_ := resolve_packet_id('NOPE') or {
		msg = err.msg()
		0
	}
	assert msg == 'Unsupported packet type (NOPE)!'

	msg = ''
	_ := resolve_packet_type(42) or {
		msg = err.msg()
		''
	}
	assert msg == 'Unsupported packet ID (42)!'

	// ID 0 и отрицательные тоже неизвестны.
	msg = ''
	_ := resolve_packet_type(0) or {
		msg = err.msg()
		''
	}
	assert msg == 'Unsupported packet ID (0)!'
}
