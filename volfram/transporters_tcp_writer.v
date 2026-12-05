module volfram

import io
import net
import time

// Порт `references/moleculer/src/transporters/tcp/tcp-writer.js` (MoleculerJS).
//
// TCP-писатель: держит исходящие соединения к узлам, ограничивает их число
// (`maxConnections`), кодирует пакеты (6-байтовый заголовок + тело) и шлёт их.
//
// Отличия от оригинала:
// - `EventEmitter` заменён списком слушателей `listeners []TcpWriterListener`
//   с методами `on_error/on_end` (аналог событий 'error'/'end'). Так как в V
//   нет фонового цикла событий сокета, событие 'end' не детектируется
//   автоматически: мёртвое соединение обнаруживается при ошибке записи.
//   Это задокументировано в TODO(port) ниже.
// - `Promise`-цепочки заменены последовательными `!`-вызовами.
// - `socket.lastUsed` в JS висит на сокете; здесь — отдельная карта
//   `last_used map[string]i64` (миллисекунды epoch, `time.now().unix_milli()`).
// - `socket.destroyed` в V недоступен, поэтому «живость» соединения
//   определяется наличием сокета в `sockets` (удаление из карты = закрытие).
// - `transporter` хранится как `Dyn`; `getNode`/`getNodeAddress`/`sendHello`
//   транспортера подключены через `TcpWriterHooks` (`?fn`-поля).
// - `Buffer.alloc/writeInt32BE/writeInt8/concat` заменены явной сборкой `[]u8`
//   (big-endian, как в Node).
// - Логгер заменён буферами `infos/warnings/debugs` (как в
//   `volfram/transporters_base.v`).
// - `opts` типизирован как `TcpWriterOpts` (в JS — произвольный объект);
//   по умолчанию `max_connections = 32`, как в `src/transporters/tcp.js`.

// tcp_writer_default_max_connections — значение `maxConnections` по умолчанию
// (src/transporters/tcp.js:86).
pub const tcp_writer_default_max_connections = 32

// TcpWriterOpts — опции писателя (JS: `opts` транспортера).
pub struct TcpWriterOpts {
pub mut:
	max_connections int
}

// new_tcp_writer_opts — опции по умолчанию.
pub fn new_tcp_writer_opts() TcpWriterOpts {
	return TcpWriterOpts{
		max_connections: tcp_writer_default_max_connections
	}
}

// TcpWriterHooks — точки подключения к ещё не портированному TcpTransporter.
pub struct TcpWriterHooks {
pub mut:
	// get_node — JS `transporter.getNode(nodeID)`.
	get_node ?fn (node_id string) ?&Node
	// get_node_address — JS `transporter.getNodeAddress(node)`.
	get_node_address ?fn (node &Node) string
	// send_hello — JS `transporter.sendHello(nodeID)` (Promise → `!`).
	send_hello ?fn (node_id string) !
}

// TcpWriterListener — слушатель событий 'error'/'end' (JS: EventEmitter).
pub interface TcpWriterListener {
	on_error(err IError, node_id string)
	on_end(node_id string)
}

// NoopTcpWriterListener — слушатель по умолчанию.
pub struct NoopTcpWriterListener {}

pub fn (l NoopTcpWriterListener) on_error(err IError, node_id string) {
	_ = err
	_ = node_id
}

pub fn (l NoopTcpWriterListener) on_end(node_id string) {
	_ = node_id
}

// TcpWriter — исходящие соединения TCP-транспорта.
@[heap]
pub struct TcpWriter {
pub mut:
	sockets   map[string]&net.TcpConn
	last_used map[string]i64
	opts      TcpWriterOpts
	transporter Dyn
	logger      Dyn
	hooks       TcpWriterHooks
	listeners   []TcpWriterListener
	infos       []string
	warnings    []string
	debugs      []string
}

// new_tcp_writer — конструктор (JS: `new TcpWriter(transporter, opts)`).
pub fn new_tcp_writer(transporter Dyn, opts ?TcpWriterOpts) &TcpWriter {
	mut w := &TcpWriter{
		sockets:     map[string]&net.TcpConn{}
		last_used:   map[string]i64{}
		transporter: transporter
	}
	w.opts = if o := opts { o } else { new_tcp_writer_opts() }
	return w
}

// add_listener — подписать слушатель событий.
pub fn (mut w TcpWriter) add_listener(listener TcpWriterListener) {
	w.listeners << listener
}

// log_debug / log_warn / log_info — накопление журнала.
pub fn (mut w TcpWriter) log_debug(msg string) {
	w.debugs << msg
}

pub fn (mut w TcpWriter) log_warn(msg string) {
	w.warnings << msg
}

pub fn (mut w TcpWriter) log_info(msg string) {
	w.infos << msg
}

fn (w &TcpWriter) emit_error(err IError, node_id string) {
	for listener in w.listeners {
		listener.on_error(err, node_id)
	}
}

fn (w &TcpWriter) emit_end(node_id string) {
	for listener in w.listeners {
		listener.on_end(node_id)
	}
}

// get_node — информация об узле (JS: `transporter.getNode(nodeID)`).
fn (w &TcpWriter) get_node(node_id string) ?&Node {
	if f := w.hooks.get_node {
		return f(node_id) or { return none }
	}
	return none
}

// get_node_address — адрес узла (JS: `transporter.getNodeAddress(node)`).
// Фолбэк повторяет tcp.js: первый IP из `ipList`, иначе hostname.
fn (w &TcpWriter) get_node_address(node &Node) string {
	if f := w.hooks.get_node_address {
		return f(node)
	}
	if node.ip_list.len > 0 {
		return node.ip_list[0]
	}
	return node.hostname
}

// is_alive — есть ли живое соединение с узлом.
pub fn (w &TcpWriter) is_alive(node_id string) bool {
	return node_id in w.sockets
}

// get_socket — сокет соединения с узлом, если он есть.
pub fn (w &TcpWriter) get_socket(node_id string) ?&net.TcpConn {
	if s := w.sockets[node_id] {
		return s
	}
	return none
}

// connect — установить соединение с узлом (JS: `connect(nodeID)`).
pub fn (mut w TcpWriter) connect(node_id string) ! {
	node := w.get_node(node_id) or {
		return IError(moleculer_error("Missing node info for '${node_id}'!", 500,
			'TRANSPORT_ERROR', map[string]Dyn{}))
	}
	host := w.get_node_address(node)
	port := node.port
	w.log_debug("Connecting to '${node_id}' via ${host}:${port}")

	conn := net.dial_tcp(format_host_port(host, port)) or {
		err2 := moleculer_error("Unable to connect to '${node_id}' (${host}:${port}): ${err.msg()}",
			500, 'TRANSPORT_ERROR', map[string]Dyn{})
		w.emit_error(err2, node_id)
		return IError(err2)
	}
	// TODO(port): в net 0.5.2 нет TCP_NODELAY (JS: socket.setNoDelay(true)).
	w.add_socket(node_id, conn, true)
	w.log_debug("Connected successfully to '${node_id}'.")

	// HELLO-пакет защищает от гонки при одновременном подключении двух узлов.
	if f := w.hooks.send_hello {
		f(node_id)!
	}

	if w.sockets.len > w.opts.max_connections {
		w.manage_connections()
	}
}

// send — отправить пакет узлу (JS: `send(nodeID, type, data)`).
pub fn (mut w TcpWriter) send(node_id string, typ int, data []u8) ! {
	mut conn := w.socket_for(node_id)!

	if typ != packet_gossip_req_id && typ != packet_gossip_res_id && typ != packet_gossip_hello_id {
		w.last_used[node_id] = time.now().unix_milli()
	}

	mut header := []u8{len: tcp_header_size}
	write_i32_be(mut header, 1, i64(data.len + tcp_header_size))
	header[5] = u8(typ)
	mut crc := u8(0)
	for i in 1 .. tcp_header_size {
		crc ^= header[i]
	}
	header[0] = crc

	mut payload := header.clone()
	payload << data
	w.write_payload(node_id, conn, payload)!
}

// socket_for — вернуть существующее соединение или подключиться.
fn (mut w TcpWriter) socket_for(node_id string) !&net.TcpConn {
	if s := w.sockets[node_id] {
		return s
	}
	w.connect(node_id)!
	return w.sockets[node_id] or {
		return IError(moleculer_error("Socket for '${node_id}' is not connected!", 500,
			'TRANSPORT_ERROR', map[string]Dyn{}))
	}
}

// write_tcp_payload — записать весь кадр, включая частичные записи сокета.
fn write_tcp_payload(mut writer io.Writer, payload []u8) ! {
	mut written := 0
	for written < payload.len {
		n := writer.write(payload[written..])!
		if n <= 0 {
			return error('TCP socket write made no progress')
		}
		if n > payload.len - written {
			return error('TCP socket write returned an invalid byte count: ${n}')
		}
		written += n
	}
}

// write_payload — запись кадра в сокет; ошибка закрывает соединение
// (JS: `socket.write(payload, cb)` + catch → `removeSocket`).
fn (mut w TcpWriter) write_payload(node_id string, conn &net.TcpConn, payload []u8) ! {
	mut socket := conn
	write_tcp_payload(mut socket, payload) or {
		w.remove_socket(node_id)
		return IError(moleculer_error("Unable to send packet to '${node_id}': ${err.msg()}",
			500, 'TRANSPORT_ERROR', map[string]Dyn{}))
	}
}

// manage_connections — закрыть самые давно использованные соединения сверх лимита
// (JS: `manageConnections()`).
pub fn (mut w TcpWriter) manage_connections() {
	mut count := w.sockets.len - w.opts.max_connections
	if count <= 0 {
		return
	}

	mut list := []WriterSocketInfo{}
	for node_id, _ in w.sockets {
		last := w.last_used[node_id] or { i64(0) }
		list << WriterSocketInfo{
			node_id:   node_id
			last_used: last
		}
	}
	list.sort(a.last_used < b.last_used)

	count = if count < list.len - 1 { count } else { list.len - 1 }
	mut removable := []string{}
	for i in 0 .. count {
		removable << list[i].node_id
	}
	w.log_debug('Close ${count} old sockets: ${removable.join(', ')}')
	for node_id in removable {
		w.remove_socket(node_id)
	}
}

// add_socket — сохранить сокет узла (JS: `addSocket(nodeID, socket, force)`).
pub fn (mut w TcpWriter) add_socket(node_id string, conn &net.TcpConn, force bool) {
	if !force && node_id in w.sockets {
		return
	}
	w.sockets[node_id] = conn
	if node_id !in w.last_used {
		w.last_used[node_id] = time.now().unix_milli()
	}
}

// remove_socket — закрыть и удалить сокет узла (JS: `removeSocket(nodeID)`).
pub fn (mut w TcpWriter) remove_socket(node_id string) {
	if conn := w.sockets[node_id] {
		conn.close() or {}
		w.sockets.delete(node_id)
	}
	w.last_used.delete(node_id)
}

// close — закрыть все соединения (JS: `close()`).
pub fn (mut w TcpWriter) close() {
	for _, conn in w.sockets {
		conn.close() or {}
	}
	w.sockets.clear()
	w.last_used.clear()
}

// WriterSocketInfo — строка для сортировки соединений по lastUsed.
struct WriterSocketInfo {
	node_id   string
	last_used i64
}

// write_i32_be — записать знаковое 32-битное big-endian число (JS writeInt32BE).
fn write_i32_be(mut buf []u8, offset int, v i64) {
	mut uv := u32(u32(v) & 0xffffffff)
	buf[offset] = u8((uv >> 24) & 0xff)
	buf[offset + 1] = u8((uv >> 16) & 0xff)
	buf[offset + 2] = u8((uv >> 8) & 0xff)
	buf[offset + 3] = u8(uv & 0xff)
}

// format_host_port — "host:port" с поддержкой IPv6.
fn format_host_port(host string, port int) string {
	if host.contains(':') {
		return '[${host}]:${port}'
	}
	return '${host}:${port}'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &TcpWriter) str() string {
	return 'TcpWriter'
}
