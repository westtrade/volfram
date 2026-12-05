module volfram

import net
import time

// Тесты порта `src/transporters/tcp/tcp-reader.js` (MoleculerJS v0.15.2).
//
// Все тесты работают на реальном loopback-сокете: `TcpReader.listen()` на
// 127.0.0.1:0, клиент — `net.dial_tcp`. Это повторяет приёмы
// `transporters_tcp_writer_test.v` и `transporters_tcp_udp_broadcaster_test.v`.

// tcp_reader_test_frame — собрать пакет транспорта: 6-байтовый заголовок
// (CRC, длина big-endian, тип) + тело. CRC — XOR байтов 1..5, как в парсере.
fn tcp_reader_test_frame(typ_id int, payload []u8) []u8 {
	length := tcp_header_size + payload.len
	mut header := []u8{len: tcp_header_size}
	header[1] = u8((length >> 24) & 0xff)
	header[2] = u8((length >> 16) & 0xff)
	header[3] = u8((length >> 8) & 0xff)
	header[4] = u8(length & 0xff)
	header[5] = u8(typ_id)
	mut crc := u8(0)
	for i in 1 .. tcp_header_size {
		crc ^= header[i]
	}
	header[0] = crc
	mut out := header.clone()
	out << payload
	return out
}

// tcp_reader_test_dial — подключиться к читателю по loopback.
fn tcp_reader_test_dial(port int) !&net.TcpConn {
	return net.dial_tcp('127.0.0.1:${port}')!
}

// ReaderCapture — накопитель кадров, пришедших в хук `on_incoming`.
@[heap]
struct ReaderCapture {
mut:
	types []string
	msgs  []string
}

// ConnectCounter — слушатель события 'connect'.
@[heap]
struct ConnectCounter {
mut:
	count int
	addrs []string
}

fn (mut c ConnectCounter) on_connect(address string) {
	c.count++
	c.addrs << address
}

// case: unit/transporters/tcp/tcp-reader.spec.js#01-check-constructor
fn test_tcp_reader_default_opts() {
	o := new_tcp_reader_opts()
	assert o.port == 0
	assert o.max_packet_size == tcp_reader_default_max_packet_size
	assert o.max_packet_size == 1024 * 1024
	assert o.max_connections == tcp_reader_default_max_connections
	assert o.max_connections == 32
	assert o.host == '0.0.0.0'
}

// case: unit/transporters/tcp/tcp-reader.spec.js#02-should-create-server-listen
fn test_tcp_reader_listen_random_port() {
	mut r := new_tcp_reader(Dyn(map[string]Dyn{}), TcpReaderOpts{
		host: '127.0.0.1'
	})
	defer {
		r.close()
	}
	port := r.listen()!
	assert port > 0
	assert r.opts.port == port
	assert r.listening
	assert r.server != unsafe { nil }
	assert r.infos.len == 1
	assert r.infos[0] == 'TCP server is listening on port ${port}'
}

fn test_tcp_reader_accept_registers_client() {
	mut r := new_tcp_reader(Dyn(map[string]Dyn{}), TcpReaderOpts{
		host: '127.0.0.1'
	})
	defer {
		r.close()
	}
	mut counter := &ConnectCounter{}
	r.add_listener(counter)
	port := r.listen()!
	mut c := tcp_reader_test_dial(port)!
	defer {
		c.close() or {}
	}
	conn := r.accept()!
	assert conn != unsafe { nil }
	assert r.socket_count() == 1
	assert r.accepted == 1
	assert counter.count == 1
	assert counter.addrs[0] == '127.0.0.1'
	assert r.debugs.len == 1
	assert r.debugs[0] == "New TCP client connected from '127.0.0.1'"
}

fn test_tcp_reader_poll_parses_frame() {
	mut cap := &ReaderCapture{}
	mut r := new_tcp_reader(Dyn(map[string]Dyn{}), TcpReaderOpts{
		host: '127.0.0.1'
	})
	r.hooks.on_incoming = fn [mut cap] (typ string, msg []u8, conn &net.TcpConn) {
		_ = conn
		cap.types << typ
		cap.msgs << msg.bytestr()
	}
	defer {
		r.close()
	}
	port := r.listen()!
	mut c := tcp_reader_test_dial(port)!
	defer {
		c.close() or {}
	}
	r.accept()!
	c.write(tcp_reader_test_frame(packet_request_id, 'hello'.bytes()))!
	handled := r.poll(50)
	assert handled == 1
	assert cap.types == ['REQ']
	assert cap.msgs == ['hello']
	assert r.clients[0].frames == 1
}

fn test_tcp_reader_poll_waits_for_rest_of_frame() {
	mut cap := &ReaderCapture{}
	mut r := new_tcp_reader(Dyn(map[string]Dyn{}), TcpReaderOpts{
		host: '127.0.0.1'
	})
	r.hooks.on_incoming = fn [mut cap] (typ string, msg []u8, conn &net.TcpConn) {
		_ = conn
		cap.types << typ
		cap.msgs << msg.bytestr()
	}
	defer {
		r.close()
	}
	port := r.listen()!
	mut c := tcp_reader_test_dial(port)!
	defer {
		c.close() or {}
	}
	r.accept()!
	frame := tcp_reader_test_frame(packet_response_id, 'abc'.bytes())
	c.write(frame[..3])!
	assert r.poll(20) == 0
	assert cap.types.len == 0
	c.write(frame[3..])!
	assert r.poll(50) == 1
	assert cap.types == ['RES']
	assert cap.msgs == ['abc']
}

fn test_tcp_reader_poll_multiple_frames_in_one_chunk() {
	mut cap := &ReaderCapture{}
	mut r := new_tcp_reader(Dyn(map[string]Dyn{}), TcpReaderOpts{
		host: '127.0.0.1'
	})
	r.hooks.on_incoming = fn [mut cap] (typ string, msg []u8, conn &net.TcpConn) {
		_ = conn
		cap.types << typ
		cap.msgs << msg.bytestr()
	}
	defer {
		r.close()
	}
	port := r.listen()!
	mut c := tcp_reader_test_dial(port)!
	defer {
		c.close() or {}
	}
	r.accept()!
	mut chunk := tcp_reader_test_frame(packet_event_id, 'e1'.bytes())
	chunk << tcp_reader_test_frame(packet_ping_id, []u8{})
	c.write(chunk)!
	assert r.poll(50) == 2
	assert cap.types == ['EVENT', 'PING']
	assert cap.msgs == ['e1', '']
}

fn test_tcp_reader_bad_crc_drops_data_and_keeps_socket_open() {
	mut r := new_tcp_reader(Dyn(map[string]Dyn{}), TcpReaderOpts{
		host: '127.0.0.1'
	})
	defer {
		r.close()
	}
	port := r.listen()!
	mut c := tcp_reader_test_dial(port)!
	r.accept()!
	mut frame := tcp_reader_test_frame(packet_request_id, 'x'.bytes())
	frame[0] = frame[0] ^ 0xff
	c.write(frame)!
	assert r.poll(50) == 0
	assert r.warnings.len == 1
	assert r.warnings[0] == 'Packet parser error!'
	assert r.socket_count() == 1
	assert !r.clients[0].closed
	c.close() or {}
}

fn test_tcp_reader_too_large_packet() {
	mut r := new_tcp_reader(Dyn(map[string]Dyn{}), TcpReaderOpts{
		host: '127.0.0.1'
		max_packet_size: 8
	})
	defer {
		r.close()
	}
	port := r.listen()!
	mut c := tcp_reader_test_dial(port)!
	r.accept()!
	// Заголовок обещает 100 байт, но лимит — 8.
	mut header := []u8{len: tcp_header_size}
	header[4] = 100
	header[5] = u8(packet_request_id)
	mut crc := u8(0)
	for i in 1 .. tcp_header_size {
		crc ^= header[i]
	}
	header[0] = crc
	mut chunk := header.clone()
	chunk << []u8{len: 4} // 10 байт в буфере — уже больше лимита 8
	c.write(chunk)!
	assert r.poll(50) == 0
	assert r.warnings.len == 1
	assert r.warnings[0] == 'Packet parser error!'
	assert r.socket_count() == 1
	assert !r.clients[0].closed
	c.close() or {}
}

fn test_tcp_reader_client_disconnect() {
	mut r := new_tcp_reader(Dyn(map[string]Dyn{}), TcpReaderOpts{
		host: '127.0.0.1'
	})
	defer {
		r.close()
	}
	port := r.listen()!
	mut c := tcp_reader_test_dial(port)!
	r.accept()!
	assert r.socket_count() == 1
	c.close() or {}
	time.sleep(20 * time.millisecond)
	assert r.poll(50) == 0
	assert r.socket_count() == 0
	assert r.clients.len == 0
	mut found := false
	for d in r.debugs {
		if d.starts_with('TCP client disconnected from') {
			found = true
		}
	}
	assert found
}

fn test_tcp_reader_accept_pending() {
	mut r := new_tcp_reader(Dyn(map[string]Dyn{}), TcpReaderOpts{
		host: '127.0.0.1'
	})
	defer {
		r.close()
	}
	port := r.listen()!
	assert r.accept_pending(5) == 0
	mut c1 := tcp_reader_test_dial(port)!
	mut c2 := tcp_reader_test_dial(port)!
	assert r.accept_pending(100) == 2
	assert r.socket_count() == 2
	c1.close() or {}
	c2.close() or {}
}

fn test_tcp_reader_accept_pending_respects_connection_limit() {
	mut r := new_tcp_reader(Dyn(map[string]Dyn{}), TcpReaderOpts{
		host:            '127.0.0.1'
		max_connections: 2
	})
	defer {
		r.close()
	}
	port := r.listen()!
	mut c1 := tcp_reader_test_dial(port)!
	mut c2 := tcp_reader_test_dial(port)!
	mut c3 := tcp_reader_test_dial(port)!
	defer {
		c1.close() or {}
		c2.close() or {}
		c3.close() or {}
	}
	assert r.accept_pending(100) == 2
	assert r.socket_count() == 2
	assert r.accepted == 2
	assert r.accept_pending(1) == 0
}

fn test_tcp_reader_poll_bounds_reads_per_client() {
	mut cap := &ReaderCapture{}
	mut r := new_tcp_reader(Dyn(map[string]Dyn{}), TcpReaderOpts{
		host: '127.0.0.1'
	})
	r.hooks.on_incoming = fn [mut cap] (typ string, msg []u8, conn &net.TcpConn) {
		_ = conn
		cap.types << typ
		cap.msgs << msg.bytestr()
	}
	defer {
		r.close()
	}
	port := r.listen()!
	mut c := tcp_reader_test_dial(port)!
	defer {
		c.close() or {}
	}
	r.accept()!
	payload := []u8{len: tcp_reader_max_reads_per_poll * 65536 + 1, init: u8(0x5a)}
	c.write(tcp_reader_test_frame(packet_request_id, payload))!
	// Одного poll с четырьмя чтениями заведомо не хватает на весь кадр.
	assert r.poll(50) == 0
	mut handled := 0
	for _ in 0 .. 8 {
		handled += r.poll(50)
		if handled == 1 {
			break
		}
	}
	assert handled == 1
	assert cap.types == ['REQ']
	assert cap.msgs[0].len == payload.len
}

fn test_tcp_reader_poll_shares_wait_budget() {
	mut r := new_tcp_reader(Dyn(map[string]Dyn{}), TcpReaderOpts{
		host: '127.0.0.1'
	})
	defer {
		r.close()
	}
	port := r.listen()!
	mut c1 := tcp_reader_test_dial(port)!
	mut c2 := tcp_reader_test_dial(port)!
	mut c3 := tcp_reader_test_dial(port)!
	defer {
		c1.close() or {}
		c2.close() or {}
		c3.close() or {}
	}
	assert r.accept_pending(100) == 3
	start := time.sys_mono_now()
	assert r.poll(60) == 0
	elapsed_ms := (time.sys_mono_now() - start) / 1_000_000
	// Старый код ждал read_timeout_ms (100 мс) на каждом из трёх клиентов.
	assert elapsed_ms < 180
}

fn test_tcp_reader_close() {
	mut r := new_tcp_reader(Dyn(map[string]Dyn{}), TcpReaderOpts{
		host: '127.0.0.1'
	})
	port := r.listen()!
	mut c := tcp_reader_test_dial(port)!
	r.accept()!
	assert r.socket_count() == 1
	r.close()
	assert !r.listening
	assert r.socket_count() == 0
	assert r.clients.len == 0
	assert r.server == unsafe { nil }
	c.close() or {}
	// После закрытия повторный accept невозможен.
	if _ := r.accept() {
		assert false
	}
}

fn test_tcp_reader_poll_without_clients() {
	mut r := new_tcp_reader(Dyn(map[string]Dyn{}), TcpReaderOpts{
		host: '127.0.0.1'
	})
	defer {
		r.close()
	}
	r.listen()!
	assert r.poll(10) == 0
	assert r.prune_clients() == 0
}

// case: unit/transporters/tcp/tcp-reader.spec.js#03-should-reject-on-server-error
fn test_tcp_reader_listen_error_on_busy_port() {
	mut first := new_tcp_reader(Dyn(map[string]Dyn{}), TcpReaderOpts{
		host: '127.0.0.1'
	})
	port := first.listen()!
	mut second := new_tcp_reader(Dyn(map[string]Dyn{}), TcpReaderOpts{
		host: '127.0.0.1'
		port: port
	})
	mut failed := false
	second.listen() or {
		failed = true
		// JS: `this.logger.warn("TCP server error", err)`.
		assert second.warnings.len == 1
		assert second.warnings[0].starts_with('TCP server error:')
	}
	assert failed
	assert !second.listening
	first.close()
}
