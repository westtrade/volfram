module volfram

// Тесты порта `references/moleculer/src/transporters/tcp/parser.js`
// (volfram/transporters_tcp_parser.v).
//
// Запуск (v test сломан):
//   mkdir -p .tmp/build &&
//   v -o .tmp/build/transporters_tcp_parser_test volfram/transporters_tcp_parser_test.v &&
//   ./.tmp/build/transporters_tcp_parser_test

// tcp_test_frame — собрать кадр так, как его пишет `TcpWriter`:
// 6-байтовый заголовок (CRC + длина BE + тип) и тело.
fn tcp_test_frame(typ int, payload []u8) []u8 {
	mut header := []u8{len: tcp_header_size}
	write_i32_be(mut header, 1, i64(payload.len + tcp_header_size))
	header[5] = u8(typ)
	mut crc := u8(0)
	for i in 1 .. tcp_header_size {
		crc ^= header[i]
	}
	header[0] = crc
	mut frame := header.clone()
	frame << payload
	return frame
}

fn test_parser_constants() {
	assert tcp_header_size == 6
}

fn test_parser_single_frame() {
	mut p := new_tcp_parser(0)
	frames := p.write(tcp_test_frame(packet_event_id, 'hello'.bytes()))!
	assert frames.len == 1
	assert frames[0].typ == packet_type_event
	assert frames[0].msg.bytestr() == 'hello'
	assert p.buf.len == 0
}

fn test_parser_all_packet_types() {
	mut p := new_tcp_parser(0)
	frames := p.write(tcp_test_frame(packet_gossip_hello_id, 'x'.bytes()))!
	assert frames.len == 1
	assert frames[0].typ == packet_gossip_hello

	mut p2 := new_tcp_parser(0)
	frames2 := p2.write(tcp_test_frame(packet_pong_id, []u8{}))!
	assert frames2.len == 1
	assert frames2[0].typ == packet_type_pong
	assert frames2[0].msg.len == 0
}

fn test_parser_two_frames_one_chunk() {
	mut p := new_tcp_parser(0)
	mut chunk := tcp_test_frame(packet_event_id, 'one'.bytes())
	chunk << tcp_test_frame(packet_request_id, 'two'.bytes())
	frames := p.write(chunk)!
	assert frames.len == 2
	assert frames[0].msg.bytestr() == 'one'
	assert frames[1].typ == packet_type_request
	assert frames[1].msg.bytestr() == 'two'
}

fn test_parser_split_header() {
	mut p := new_tcp_parser(0)
	frame := tcp_test_frame(packet_event_id, 'hello'.bytes())
	// Первые 3 байта заголовка.
	assert p.write(frame[..3])!.len == 0
	assert p.buf.len == 3
	// Остаток кадра.
	frames := p.write(frame[3..])!
	assert frames.len == 1
	assert frames[0].msg.bytestr() == 'hello'
}

fn test_parser_split_body() {
	mut p := new_tcp_parser(0)
	frame := tcp_test_frame(packet_event_id, 'abcdef'.bytes())
	head := frame[..8]
	tail := frame[8..]
	assert p.write(head)!.len == 0
	assert p.buf.len == 8
	frames := p.write(tail)!
	assert frames.len == 1
	assert frames[0].msg.bytestr() == 'abcdef'
}

fn test_parser_byte_by_byte() {
	mut p := new_tcp_parser(0)
	frame := tcp_test_frame(packet_response_id, 'abc'.bytes())
	mut got := []TcpParsedFrame{}
	for i in 0 .. frame.len {
		got << p.write(frame[i..i + 1])!
	}
	assert got.len == 1
	assert got[0].typ == packet_type_response
	assert got[0].msg.bytestr() == 'abc'
}

fn test_parser_invalid_crc() {
	mut p := new_tcp_parser(0)
	mut frame := tcp_test_frame(packet_event_id, 'hello'.bytes())
	frame[0] = frame[0] ^ 0xff
	p.write(frame) or {
		assert err.msg().starts_with('Invalid packet CRC!')
		assert p.buf.len == 0
		return
	}
	assert false
}

fn test_parser_invalid_length() {
	mut p := new_tcp_parser(0)
	mut frame := tcp_test_frame(packet_event_id, 'hello'.bytes())
	// Длина 4 (< HEADER_SIZE), CRC пересчитывается по новому заголовку.
	write_i32_be(mut frame, 1, 4)
	mut crc := u8(0)
	for i in 1 .. tcp_header_size {
		crc ^= frame[i]
	}
	frame[0] = crc
	p.write(frame) or {
		assert err.msg() == 'Invalid packet length! 4'
		return
	}
	assert false
}

fn test_parser_max_packet_size() {
	mut p := new_tcp_parser(10)
	frame := tcp_test_frame(packet_event_id, '0123456789'.bytes())
	p.write(frame) or {
		assert err.msg().contains("larger than the 'maxPacketSize' limit")
		assert err.msg().contains('(16 > 10)')
		return
	}
	assert false
}

fn test_parser_max_packet_size_exact_boundary_ok() {
	mut p := new_tcp_parser(16)
	frames := p.write(tcp_test_frame(packet_event_id, '0123456789'.bytes()))!
	assert frames.len == 1
	assert frames[0].msg.len == 10
}

fn test_parser_many_frames_and_fragmented_tail() {
	mut p := new_tcp_parser(0)
	mut chunk := []u8{}
	for i in 0 .. 200 {
		chunk << tcp_test_frame(packet_event_id, [u8(i)])
	}
	tail := tcp_test_frame(packet_request_id, 'tail'.bytes())
	chunk << tail[..4]
	frames := p.write(chunk)!
	assert frames.len == 200
	for i in 0 .. 200 {
		assert frames[i].msg == [u8(i)]
	}
	assert p.buf == tail[..4]
	tail_frames := p.write(tail[4..])!
	assert tail_frames.len == 1
	assert tail_frames[0].msg.bytestr() == 'tail'
	assert p.buf.len == 0

	mut got := []TcpParsedFrame{}
	fragmented := tcp_test_frame(packet_response_id, 'fragmented'.bytes())
	for i in 0 .. fragmented.len {
		got << p.write(fragmented[i..i + 1])!
	}
	assert got.len == 1
	assert got[0].msg.bytestr() == 'fragmented'
	assert p.buf.len == 0
}

fn test_parser_rejects_oversized_declared_length_before_body() {
	mut p := new_tcp_parser(32)
	frame := tcp_test_frame(packet_request_id, []u8{len: 100})
	p.write(frame[..tcp_header_size]) or {
		assert err.msg().contains("larger than the 'maxPacketSize' limit")
		assert err.msg().contains('(106 > 32)')
		assert p.buf.len == 0
		return
	}
	assert false
}

fn test_parser_unknown_packet_type() {
	mut p := new_tcp_parser(0)
	p.write(tcp_test_frame(99, 'x'.bytes())) or {
		assert err.msg().contains('99')
		return
	}
	assert false
}

fn test_parser_empty_chunk() {
	mut p := new_tcp_parser(0)
	frames := p.write([]u8{})!
	assert frames.len == 0
	assert p.buf.len == 0
}

fn test_parser_reset() {
	mut p := new_tcp_parser(0)
	frame := tcp_test_frame(packet_event_id, 'hello'.bytes())
	p.write(frame[..4])!
	assert p.buf.len == 4
	p.reset()
	assert p.buf.len == 0
}

fn test_read_i32_be() {
	mut buf := []u8{len: 8}
	write_i32_be(mut buf, 1, 0x01020304)
	assert read_i32_be(buf, 1) == 0x01020304
	write_i32_be(mut buf, 1, -1)
	assert read_i32_be(buf, 1) == -1
	write_i32_be(mut buf, 1, 0)
	assert read_i32_be(buf, 1) == 0
}

fn test_parser_roundtrip_with_writer_header() {
	// Кадр, собранный хелпером теста, совпадает по формату с `TcpWriter.send`:
	// длина = размер тела + 6, тип в 5-м байте, CRC по байтам 1..5.
	payload := 'payload'.bytes()
	frame := tcp_test_frame(packet_request_id, payload)
	assert frame.len == payload.len + 6
	assert int(frame[5]) == packet_request_id
	assert read_i32_be(frame, 1) == frame.len
	mut p := new_tcp_parser(1024)
	frames := p.write(frame)!
	assert frames.len == 1
	assert frames[0].typ == packet_type_request
	assert frames[0].msg == payload
}
