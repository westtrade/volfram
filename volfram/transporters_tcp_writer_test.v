module volfram

import net
import time

// Тесты порта `references/moleculer/src/transporters/tcp/tcp-writer.js`
// (volfram/transporters_tcp_writer.v).
//
// Запуск (v test сломан):
//   mkdir -p .tmp/build &&
//   v -o .tmp/build/transporters_tcp_writer_test volfram/transporters_tcp_writer_test.v &&
//   ./.tmp/build/transporters_tcp_writer_test

// WriterTestHello — приёмник вызовов хука sendHello.
struct WriterTestHello {
mut:
	ids []string
}

// WriterTestListener — слушатель событий 'error'/'end'.
struct WriterTestListener {
mut:
	errors []string
	ends   []string
}

fn (mut l WriterTestListener) on_error(err IError, node_id string) {
	l.errors << '${node_id}:${err.msg()}'
}

fn (mut l WriterTestListener) on_end(node_id string) {
	l.ends << node_id
}

// WriterPartialConn — детерминированная имитация коротких записей сокета.
struct WriterPartialConn {
mut:
	bytes       []u8
	chunk_size  int
	calls       int
	no_progress bool
}

fn (mut w WriterPartialConn) write(buf []u8) !int {
	w.calls++
	if w.no_progress {
		return 0
	}
	n := if buf.len < w.chunk_size { buf.len } else { w.chunk_size }
	w.bytes << buf[..n]
	return n
}

// WriterTestServer — слушатель и его порт.
struct WriterTestServer {
	listener &net.TcpListener
	port     int
}

// writer_test_start_listener — TCP-слушатель на свободном порту 127.0.0.1.
fn writer_test_start_listener() !WriterTestServer {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	addr := listener.addr()!
	return WriterTestServer{
		listener: listener
		port:     int(addr.port()!)
	}
}

// WriterTestFrame — прочитанный кадр.
struct WriterTestFrame {
	header  []u8
	typ     int
	payload []u8
}

// writer_test_writer — писатель с хуком getNode, отдающим узел с нужным портом.
fn writer_test_writer(port int, max_connections int) (&TcpWriter, &WriterTestListener) {
	mut w := new_tcp_writer(Dyn('transporter'), TcpWriterOpts{
		max_connections: max_connections
	})
	w.hooks.get_node = fn [port] (node_id string) ?&Node {
		return &Node{
			id:      node_id
			port:    port
			ip_list: ['127.0.0.1']
		}
	}
	mut listener := &WriterTestListener{}
	w.add_listener(listener)
	return w, listener
}

// writer_test_read_frame — прочитать один кадр из принятого соединения.
fn writer_test_read_frame(conn &net.TcpConn) !WriterTestFrame {
	conn.set_read_timeout(2 * time.second)
	mut header := []u8{len: tcp_header_size}
	conn.read(mut header)!
	length := read_i32_be(header, 1)
	mut payload := []u8{len: length - tcp_header_size}
	if payload.len > 0 {
		conn.read(mut payload)!
	}
	return WriterTestFrame{
		header:  header
		typ:     int(header[5])
		payload: payload
	}
}

// case: unit/transporters/tcp/tcp-writer.spec.js#01-check-constructor
fn test_writer_defaults() {
	w := new_tcp_writer(Dyn('t'))
	assert w.opts.max_connections == tcp_writer_default_max_connections
	assert w.opts.max_connections == 32
	assert w.sockets.len == 0
	assert !w.is_alive('x')
}

fn test_writer_connect_missing_node() {
	mut w := new_tcp_writer(Dyn('t'))
	w.connect('nope') or {
		assert err.msg() == "Missing node info for 'nope'!"
		return
	}
	assert false
}

fn test_writer_connect_and_send() {
	mut srv := writer_test_start_listener()!
	port := srv.port
	mut w, _ := writer_test_writer(port, 32)

	w.connect('node-a')!
	assert w.is_alive('node-a')

	// Сервер принимает соединение; писатель уже подключился при connect.
	conn := srv.listener.accept()!

	w.send('node-a', packet_event_id, 'hello'.bytes())!
	frame := writer_test_read_frame(conn)!

	// Заголовок: CRC по байтам 1..5, длина = тело + 6, тип в 5-м байте.
	assert frame.typ == packet_event_id
	assert read_i32_be(frame.header, 1) == 6 + 5
	assert frame.payload.bytestr() == 'hello'
	mut crc := u8(0)
	for i in 1 .. tcp_header_size {
		crc ^= frame.header[i]
	}
	assert crc == frame.header[0]

	w.close()
	conn.close() or {}
	srv.listener.close() or {}
}

// case: unit/transporters/tcp/tcp-writer.spec.js#02-should-call-connect-if-no-socket
fn test_writer_send_connects_lazily() {
	mut srv := writer_test_start_listener()!
	port := srv.port
	mut w, _ := writer_test_writer(port, 32)

	// Соединения ещё нет — `send` должен подключиться сам.
	assert !w.is_alive('node-b')
	w.send('node-b', packet_request_id, 'data'.bytes())!
	assert w.is_alive('node-b')

	conn := srv.listener.accept()!
	frame := writer_test_read_frame(conn)!
	assert frame.typ == packet_request_id
	assert frame.payload.bytestr() == 'data'

	w.close()
	conn.close() or {}
	srv.listener.close() or {}
}

// case: unit/transporters/tcp/tcp-writer.spec.js#04-should-not-call-connect-call-write
fn test_writer_send_uses_existing_socket() {
	mut srv := writer_test_start_listener()!
	port := srv.port
	mut w, _ := writer_test_writer(port, 32)

	w.connect('node-c')!
	conn := srv.listener.accept()!
	w.send('node-c', packet_ping_id, 'a'.bytes())!
	w.send('node-c', packet_pong_id, 'b'.bytes())!

	frame1 := writer_test_read_frame(conn)!
	frame2 := writer_test_read_frame(conn)!
	assert frame1.typ == packet_ping_id
	assert frame1.payload.bytestr() == 'a'
	assert frame2.typ == packet_pong_id
	assert frame2.payload.bytestr() == 'b'

	w.close()
	conn.close() or {}
	srv.listener.close() or {}
}

fn test_writer_last_used_updated_only_for_non_gossip() {
	mut srv := writer_test_start_listener()!
	port := srv.port
	mut w, _ := writer_test_writer(port, 32)
	w.connect('node-d')!
	conn := srv.listener.accept()!

	w.last_used['node-d'] = 100
	w.send('node-d', packet_gossip_hello_id, 'h'.bytes())!
	assert w.last_used['node-d'] == 100
	w.send('node-d', packet_gossip_req_id, 'r'.bytes())!
	assert w.last_used['node-d'] == 100
	w.send('node-d', packet_gossip_res_id, 's'.bytes())!
	assert w.last_used['node-d'] == 100

	// Обычный пакет обновляет lastUsed на текущее время.
	w.send('node-d', packet_event_id, 'e'.bytes())!
	assert w.last_used['node-d'] > 100

	w.close()
	conn.close() or {}
	srv.listener.close() or {}
}

// case: unit/transporters/tcp/tcp-writer.spec.js#07-should-call-manageconnections
fn test_writer_manage_connections_closes_oldest() {
	mut srv := writer_test_start_listener()!
	port := srv.port
	// Лимит проверяется явно: при connect он ещё большой, иначе третье
	// соединение закрылось бы автоматически (как в JS).
	mut w, _ := writer_test_writer(port, 32)

	w.connect('old')!
	w.connect('mid')!
	w.connect('new')!
	w.opts.max_connections = 2
	w.last_used['old'] = 100
	w.last_used['mid'] = 200
	w.last_used['new'] = 300
	assert w.sockets.len == 3

	w.manage_connections()
	// Лимит 2 → закрывается самое старое соединение.
	assert w.sockets.len == 2
	assert !w.is_alive('old')
	assert w.is_alive('mid')
	assert w.is_alive('new')
	assert !('old' in w.last_used)
	close_logs := w.debugs.filter(it.contains('Close 1 old sockets'))
	assert close_logs.len == 1

	w.close()
	srv.listener.close() or {}
}

fn test_writer_manage_connections_noop_under_limit() {
	mut srv := writer_test_start_listener()!
	port := srv.port
	mut w, _ := writer_test_writer(port, 2)
	w.connect('a')!
	w.connect('b')!
	w.manage_connections()
	assert w.sockets.len == 2
	assert w.debugs.filter(it.contains('Close')).len == 0
	w.close()
	srv.listener.close() or {}
}

fn test_writer_remove_socket_and_close() {
	mut srv := writer_test_start_listener()!
	port := srv.port
	mut w, _ := writer_test_writer(port, 32)
	w.connect('n1')!
	w.connect('n2')!
	assert w.sockets.len == 2

	w.remove_socket('n1')
	assert !w.is_alive('n1')
	assert w.is_alive('n2')
	// Повторное удаление не падает.
	w.remove_socket('n1')

	w.close()
	assert w.sockets.len == 0
	assert w.last_used.len == 0
	srv.listener.close() or {}
}

// case: unit/transporters/tcp/tcp-writer.spec.js#06-should-connect-send-sendhello
fn test_writer_send_hello_hook_called() {
	mut srv := writer_test_start_listener()!
	port := srv.port
	mut w, _ := writer_test_writer(port, 32)
	mut hello := &WriterTestHello{}
	w.hooks.send_hello = fn [mut hello] (node_id string) ! {
		hello.ids << node_id
	}
	w.connect('hello-node')!
	assert hello.ids == ['hello-node']
	w.close()
	srv.listener.close() or {}
}

// case: unit/transporters/tcp/tcp-writer.spec.js#09-should-reject-if-connect-throw-exception
fn test_writer_connect_error_notifies_listener() {
	mut w := new_tcp_writer(Dyn('t'), TcpWriterOpts{
		max_connections: 32
	})
	// Порт 1 на localhost заведомо закрыт.
	w.hooks.get_node = fn (node_id string) ?&Node {
		return &Node{
			id:      node_id
			port:    1
			ip_list: ['127.0.0.1']
		}
	}
	mut listener := &WriterTestListener{}
	w.add_listener(listener)
	w.connect('dead') or {
		assert listener.errors.len == 1
		assert listener.errors[0].starts_with('dead:')
		return
	}
	assert false
}

fn test_writer_full_write_after_partial_writes() {
	mut conn := &WriterPartialConn{
		chunk_size: 3
	}
	payload := 'abcdefgh'.bytes()
	write_tcp_payload(mut conn, payload)!
	assert conn.bytes == payload
	assert conn.calls == 3
}

fn test_writer_no_progress_is_error() {
	mut conn := &WriterPartialConn{
		chunk_size:  3
		no_progress: true
	}
	write_tcp_payload(mut conn, 'payload'.bytes()) or {
		assert err.msg() == 'TCP socket write made no progress'
		assert conn.calls == 1
		return
	}
	assert false
}

fn test_format_host_port() {
	assert format_host_port('127.0.0.1', 4444) == '127.0.0.1:4444'
	assert format_host_port('::1', 4444) == '[::1]:4444'
}

// case: unit/transporters/tcp/tcp-writer.spec.js#03-should-reject-error-and-call-removesocket-if-write-throw-err
fn test_writer_send_error_removes_socket() {
	mut srv := writer_test_start_listener()!
	port := srv.port
	mut w, _ := writer_test_writer(port, 32)
	w.connect('peer')!
	conn := srv.listener.accept()!
	// Закрываем клиентский сокет сами: следующая запись упадёт, и writer
	// обязан снять соединение из карты (JS: `removeSocket` в catch).
	if s := w.sockets['peer'] {
		s.close() or {}
	}
	mut failed := false
	w.send('peer', packet_event_id, 'x'.bytes()) or {
		failed = true
		assert err.msg().contains("Unable to send packet to 'peer'")
	}
	assert failed
	assert !w.is_alive('peer')
	assert !('peer' in w.last_used)

	w.close()
	conn.close() or {}
	srv.listener.close() or {}
}
