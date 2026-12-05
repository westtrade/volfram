module volfram

import io
import net
import time

// Порт `src/transporters/tcp/tcp-reader.js` из MoleculerJS v0.15.2.
//
// TCP-читатель: слушает порт, принимает входящие соединения и разбирает
// поток байтов в пакеты (6-байтовый заголовок + тело), передавая каждый
// распакованный кадр транспорту через `TcpReaderHooks.on_incoming`.
//
// Отличия от оригинала:
// - `EventEmitter` заменён списком слушателей `listeners []TcpReaderListener`
//   (событие 'connect' → `on_connect`). События 'error'/'close' самого
//   сокета не эмитятся: в V нет цикла событий, ошибки чтения возвращаются
//   из `poll`/`read_client`, а закрытие сокета фиксируется флагом `closed`.
// - `socket.pipe(parser)` заменён явным циклом чтения: `read_client` читает
//   из сокета с таймаутом (`read_timeout_ms`) и кормит байты `TcpParser`.
//   Таймаут — единственный способ «не блокироваться навсегда» без потоков;
//   по таймауту цикл просто выходит, накопленный хвост остаётся в парсере.
// - Парсер создаётся на каждое соединение (`TcpReaderClient.parser`), как
//   `new Parser(undefined, opts.maxPacketSize)` в JS.
// - `server.listen({port, exclusive: true})` заменён `net.listen_tcp`; опция
//   `exclusive` у Node про то, что порт не делится между воркерами, в V
//   аналога нет. Адрес прослушивания вынесен в `TcpReaderOpts.host`
//   (в JS слушаются все интерфейсы) — нужно для loopback-тестов.
// - `closeSocket` не удаляет сокет из массива сразу (нельзя мутировать
//   массив во время обхода): сокет закрывается и помечается `closed`,
//   а `prune_clients` убирает такие записи в конце `poll`.
// - Логгер заменён буферами `infos/warnings/debugs` (как в
//   `volfram/transporters_base.v`).
// - `opts` типизирован как `TcpReaderOpts` (в JS — произвольный объект).
//
// TODO(port):
// - `socket.setNoDelay(true)`: в `net` V 0.5.2 нет `TCP_NODELAY` для
//   принятого соединения (см. TODO в `transporters_tcp_writer.v`) —
//   задержка Нагла не отключается.
// - Событие 'error' сервера в JS логируется и реджектит `listen()`;
//   здесь ошибка `net.listen_tcp` возвращается из `listen()` и пишется
//   в `warnings`, но повторные ошибки уже слушающего сервера не
//   отслеживаются (в V нет асинхронного канала ошибок).
// - `maxPacketSize` по умолчанию берётся из опций транспортера
//   (`tcp_reader_default_max_packet_size`, 1 MB), как `tcp.js:87`.

// tcp_reader_default_max_packet_size — значение `maxPacketSize` по умолчанию
// (src/transporters/tcp.js:87): 1 MB.
pub const tcp_reader_default_max_packet_size = 1 * 1024 * 1024
// tcp_reader_default_max_connections — общий лимит активных входящих сокетов.
pub const tcp_reader_default_max_connections = 32
// tcp_reader_max_reads_per_poll — ограничение чтений одного клиента за poll.
const tcp_reader_max_reads_per_poll = 4

// TcpReaderOpts — опции читателя (подмножество опций TCP-транспорта).
pub struct TcpReaderOpts {
pub mut:
	port            int    // JS opts.port; 0 — случайный свободный порт
	max_packet_size int    // JS opts.maxPacketSize
	max_connections int    // JS opts.maxConnections; < 0 — без ограничения
	host            string // адрес прослушивания (в JS — все интерфейсы)
}

// new_tcp_reader_opts — опции по умолчанию.
pub fn new_tcp_reader_opts() TcpReaderOpts {
	return TcpReaderOpts{
		port:            0
		max_packet_size: tcp_reader_default_max_packet_size
		max_connections: tcp_reader_default_max_connections
		host:            '0.0.0.0'
	}
}

// TcpReaderListener — слушатель события 'connect' (JS: EventEmitter).
pub interface TcpReaderListener {
	on_connect(address string)
}

// NoopTcpReaderListener — слушатель по умолчанию.
pub struct NoopTcpReaderListener {}

pub fn (l NoopTcpReaderListener) on_connect(address string) {
	_ = address
}

// TcpReaderHooks — точки подключения к TcpTransporter.
pub struct TcpReaderHooks {
pub mut:
	// on_incoming — JS `transporter.onIncomingMessage(type, message, socket)`.
	on_incoming ?fn (typ string, msg []u8, conn &net.TcpConn)
}

// TcpReaderClient — принятое соединение и его состояние разбора.
@[heap]
pub struct TcpReaderClient {
pub mut:
	conn    &net.TcpConn = unsafe { nil }
	parser  TcpParser
	address string // JS `socket.remoteAddress`
	closed  bool
	frames  int // сколько кадров принято с этого соединения
}

// TcpReader — входящие соединения TCP-транспорта.
@[heap]
pub struct TcpReader {
pub mut:
	server     &net.TcpListener = unsafe { nil }
	listening  bool
	opts       TcpReaderOpts
	transporter Dyn
	logger      Dyn
	clients     []&TcpReaderClient
	listeners   []TcpReaderListener
	hooks       TcpReaderHooks
	// Журналы вместо логгера (см. шапку файла).
	infos    []string
	warnings []string
	debugs   []string
	// read_timeout_ms — сколько ждать данных в одном `read` (JS ждёт вечно,
	// потому что его будит цикл событий).
	read_timeout_ms int
	// accepted — сколько соединений принято за всё время.
	accepted int
}

// new_tcp_reader — конструктор (JS: `new TcpReader(transporter, opts)`).
pub fn new_tcp_reader(transporter Dyn, opts ?TcpReaderOpts) &TcpReader {
	mut o := new_tcp_reader_opts()
	if x := opts {
		o = x
		if o.host == '' {
			o.host = '0.0.0.0'
		}
		if o.max_packet_size == 0 {
			o.max_packet_size = tcp_reader_default_max_packet_size
		}
		if o.max_connections == 0 {
			o.max_connections = tcp_reader_default_max_connections
		}
	}
	return &TcpReader{
		opts:            o
		transporter:     transporter
		clients:         []&TcpReaderClient{}
		listeners:       []TcpReaderListener{}
		read_timeout_ms: 100
	}
}

// add_listener — подписаться на события читателя.
pub fn (mut r TcpReader) add_listener(l TcpReaderListener) {
	r.listeners << l
}

// log_info / log_warn / log_debug — накопление журнала вместо логгера.
pub fn (mut r TcpReader) log_info(msg string) {
	r.infos << msg
}

pub fn (mut r TcpReader) log_warn(msg string) {
	r.warnings << msg
}

pub fn (mut r TcpReader) log_debug(msg string) {
	r.debugs << msg
}

// listen — начать слушать порт и вернуть фактический порт
// (JS: `listen()` → Promise<port>).
pub fn (mut r TcpReader) listen() !int {
	addr := '${r.opts.host}:${r.opts.port}'
	mut listener := net.listen_tcp(.ip, addr) or {
		r.log_warn('TCP server error: ${err.msg()}')
		return err
	}
	a := listener.addr() or {
		listener.close() or {}
		return err
	}
	r.opts.port = int(a.port() or { 0 })
	r.server = listener
	r.listening = true
	r.log_info('TCP server is listening on port ${r.opts.port}')
	return r.opts.port
}

fn (r &TcpReader) at_connection_limit() bool {
	return r.opts.max_connections > 0 && r.socket_count() >= r.opts.max_connections
}

// accept — принять одно соединение (блокирующе) и зарегистрировать его.
//
// Сбрасывает таймаут accept (в JS ожидание бесконечное).
pub fn (mut r TcpReader) accept() !&net.TcpConn {
	if r.server == unsafe { nil } {
		return IError(transporter_not_implemented('listen'))
	}
	if r.at_connection_limit() {
		return error('TCP reader connection limit reached (${r.opts.max_connections})')
	}
	r.server.set_accept_timeout(0)
	conn := r.server.accept() or {
		r.log_debug('Accept error: ${err.msg()}')
		return err
	}
	r.on_tcp_client_connected(conn)
	return conn
}

// accept_pending — принять все соединения, ожидающие в очереди, за
// `timeout_ms`; возвращает их количество. Неблокирующий аналог accept-цикла
// Node: если очередь пуста, ждём не дольше таймаута.
pub fn (mut r TcpReader) accept_pending(timeout_ms int) int {
	if r.server == unsafe { nil } {
		return 0
	}
	r.server.set_accept_timeout(timeout_ms * time.millisecond)
	mut accepted := 0
	for {
		if r.at_connection_limit() {
			break
		}
		conn := r.server.accept() or {
			break
		}
		r.on_tcp_client_connected(conn)
		accepted++
	}
	r.server.set_accept_timeout(0)
	return accepted
}

// on_tcp_client_connected — регистрация нового соединения
// (JS: `onTcpClientConnected(socket)`).
pub fn (mut r TcpReader) on_tcp_client_connected(conn &net.TcpConn) {
	address := conn.peer_ip() or { '' }
	client := &TcpReaderClient{
		conn:    conn
		parser:  new_tcp_parser(r.opts.max_packet_size)
		address: address
	}
	r.clients << client
	r.accepted++
	r.log_debug("New TCP client connected from '${address}'")
	for l in r.listeners {
		l.on_connect(address)
	}
}

// read_client_at — прочитать доступные данные по соединению с индексом
// `index` в пределах обычного read_timeout и раздать кадры.
pub fn (mut r TcpReader) read_client_at(index int) int {
	timeout_ms := if r.read_timeout_ms > 0 { r.read_timeout_ms } else { 1 }
	deadline := time.sys_mono_now() + u64(timeout_ms) * u64(time.millisecond)
	return r.read_client_at_until(index, 0, deadline)
}

// read_client_at_until — max_reads == 0 сохраняет старый режим без лимита
// чтений; poll передаёт явный лимит и общий монотонный дедлайн.
fn (mut r TcpReader) read_client_at_until(index int, max_reads int, deadline u64) int {
	if index < 0 || index >= r.clients.len {
		return 0
	}
	if r.clients[index].closed || r.clients[index].conn == unsafe { nil } {
		return 0
	}
	mut buf := []u8{len: 65536}
	mut frames := 0
	mut reads := 0
	for max_reads == 0 || reads < max_reads {
		now := time.sys_mono_now()
		if now >= deadline {
			break
		}
		r.clients[index].conn.set_read_timeout(time.Duration(deadline - now))
		n := r.clients[index].conn.read(mut buf) or {
			if err is io.Eof {
				r.log_debug("TCP client disconnected from '${r.clients[index].address}'!")
				r.close_socket(r.clients[index].conn)
			}
			break
		}
		reads++
		if n <= 0 {
			r.log_debug("TCP client disconnected from '${r.clients[index].address}'!")
			r.close_socket(r.clients[index].conn)
			break
		}
		parsed := r.clients[index].parser.write(buf[..n]) or {
			r.log_warn('Packet parser error!')
			r.log_debug(err.msg())
			break
		}
		for frame in parsed {
			frames++
			r.clients[index].frames++
			if f := r.hooks.on_incoming {
				f(frame.typ, frame.msg, r.clients[index].conn)
			}
		}
	}
	return frames
}

// poll — прочитать доступные данные по всем соединениям и вернуть число
// разобранных кадров. timeout_ms — общий бюджет ожидания всех клиентов;
// каждый получает долю оставшегося времени и не более четырёх чтений.
pub fn (mut r TcpReader) poll(timeout_ms int) int {
	mut handled := 0
	budget_ms := if timeout_ms > 0 { timeout_ms } else { 1 }
	deadline := time.sys_mono_now() + u64(budget_ms) * u64(time.millisecond)
	mut remaining_clients := r.socket_count()
	for i in 0 .. r.clients.len {
		if r.clients[i].closed {
			continue
		}
		now := time.sys_mono_now()
		if now >= deadline {
			break
		}
		remaining := deadline - now
		share := (remaining + u64(remaining_clients) - 1) / u64(remaining_clients)
		handled += r.read_client_at_until(i, tcp_reader_max_reads_per_poll, now + share)
		remaining_clients--
	}
	r.prune_clients()
	return handled
}

// prune_clients — убрать закрытые соединения из списка
// (JS: `splice` в `closeSocket`).
pub fn (mut r TcpReader) prune_clients() int {
	mut removed := 0
	mut i := r.clients.len - 1
	for i >= 0 {
		if r.clients[i].closed {
			r.clients.delete(i)
			removed++
		}
		i--
	}
	return removed
}

// close_socket — закрыть соединение и пометить его закрытым
// (JS: `closeSocket(socket)`).
pub fn (mut r TcpReader) close_socket(conn &net.TcpConn) {
	if conn == unsafe { nil } {
		return
	}
	conn.close() or {}
	for i in 0 .. r.clients.len {
		if r.clients[i].conn == conn {
			r.clients[i].closed = true
		}
	}
}

// socket_count — число открытых соединений (JS: `this.sockets.length`).
pub fn (r &TcpReader) socket_count() int {
	mut total := 0
	for client in r.clients {
		if !client.closed {
			total++
		}
	}
	return total
}

// get_socket — соединение по адресу клиента (для тестов и отладки).
pub fn (r &TcpReader) get_socket(address string) ?&net.TcpConn {
	for client in r.clients {
		if client.address == address && !client.closed {
			return client.conn
		}
	}
	return none
}

// close — остановить сервер и закрыть все соединения (JS: `close()`).
pub fn (mut r TcpReader) close() {
	if r.server != unsafe { nil } && r.listening {
		r.server.close() or {}
		r.log_debug('TCP server closed.')
	}
	for i in 0 .. r.clients.len {
		if r.clients[i].conn != unsafe { nil } {
			r.clients[i].conn.close() or {}
			r.clients[i].closed = true
		}
	}
	r.clients = []&TcpReaderClient{}
	r.server = unsafe { nil }
	r.listening = false
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &TcpReader) str() string {
	return 'TcpReader'
}
