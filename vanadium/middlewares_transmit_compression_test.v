module vanadium

// Тесты `middlewares_transmit_compression.v`
// (порт `src/middlewares/transmit/compression.js`).
//
// Проверяем контракт JS: формат пакета (байт-флаг + нагрузка), три метода,
// порог (`threshold`), отключение порога (`null`), ошибку неизвестного метода
// и поведение при ошибке декомпрессии (пакет не уходит дальше).

// ---- журнал отправленных/принятых пакетов ----

@[heap]
struct CzPipe {
mut:
	sent     []u8
	received []u8
	calls    int
	lines    []string
}

fn (mut p CzPipe) send_next(topic string, data []u8, meta Dyn) ![]u8 {
	_ = topic
	_ = meta
	p.sent = data.clone()
	p.calls++
	return data.clone()
}

fn (mut p CzPipe) recv_next(cmd string, data []u8, info Dyn) ![]u8 {
	_ = cmd
	_ = info
	p.received = data.clone()
	p.calls++
	return data.clone()
}

fn (mut p CzPipe) log(level string, message string) {
	p.lines << '${level}:${message}'
}

fn cz_payload(n int) []u8 {
	mut out := []u8{}
	for i in 0 .. n {
		out << u8(65 + i % 26)
	}
	return out
}

fn cz_send(mw MiddlewareHooks, wire &CzPipe, topic string, data []u8) []u8 {
	hook := mw.transporter_send or { panic('no send hook') }
	return hook.wrap_send(wire.send_next)(topic, data, Dyn(0)) or { panic(err) }
}

fn cz_recv(mw MiddlewareHooks, wire &CzPipe, cmd string, data []u8) []u8 {
	hook := mw.transporter_receive or { panic('no receive hook') }
	return hook.wrap_receive(wire.recv_next)(cmd, data, Dyn(0)) or { panic(err) }
}

fn cz_opts(method string, threshold ?i64) CompressionOptions {
	return CompressionOptions{
		method:    method
		threshold: threshold
	}
}

// ---- 1. фабрика: имя, хуки, значения по умолчанию ----

fn test_compression_factory_defaults() {
	opts := default_compression_options()
	assert opts.method == 'deflate'
	assert opts.threshold? == i64(1024)

	mw := new_compression_middleware(opts) or { panic(err) }
	assert mw.name == 'Compression'
	assert mw.transporter_send != none
	assert mw.transporter_receive != none

	// Пустые опции из карты — те же умолчания.
	from_map := compression_options_from_map(map[string]Dyn{})
	assert from_map.method == 'deflate'
	assert from_map.threshold? == i64(1024)
}

// ---- 2. неизвестный метод — ошибка с текстом из оригинала ----

fn test_compression_unknown_method() {
	if _ := new_compressor(cz_opts('lz4', none)) {
		assert false, 'expected an error'
	} else {
		assert err.msg() == 'Unknow compression method: lz4'
	}
	if _ := new_compression_middleware(cz_opts('', none)) {
		assert false, 'expected an error'
	} else {
		assert err.msg() == 'Unknow compression method: '
	}
}

// ---- 3. roundtrip deflate (zlib-формат, как Node `zlib.deflate`) ----

fn test_compression_deflate_roundtrip() {
	mut wire := &CzPipe{}
	compressor := new_compressor(cz_opts('deflate', none))!
	mw := compression_middleware_with(compressor, none, wire.log)!

	sender := mw.transporter_send or { panic('no send hook') }.wrap_send(wire.send_next)
	receiver := mw.transporter_receive or { panic('no receive hook') }.wrap_receive(wire.recv_next)

	payload := cz_payload(4096)
	sender('users.get', payload, Dyn(0)) or { panic(err) }
	assert compression_is_compressed(wire.sent)
	assert wire.sent.len < payload.len + 1

	out := receiver('users.get', wire.sent, Dyn(0)) or { panic(err) }
	assert out == payload
}

// ---- 4. roundtrip gzip ----

fn test_compression_gzip_roundtrip() {
	mut wire := &CzPipe{}
	compressor := new_compressor(cz_opts('gzip', none))!
	mw := compression_middleware_with(compressor, none, none)!

	payload := cz_payload(2000)
	wire.sent = cz_send(mw, wire, 'posts.list', payload)
	assert compression_is_compressed(wire.sent)
	// gzip-магия внутри полезной нагрузки после байта-флага.
	assert wire.sent[1] == u8(0x1f) && wire.sent[2] == u8(0x8b)

	out := cz_recv(mw, wire, 'posts.list', wire.sent)
	assert out == payload
}

// ---- 5. roundtrip deflateRaw ----

fn test_compression_deflate_raw_roundtrip() {
	mut wire := &CzPipe{}
	compressor := new_compressor(cz_opts('deflateRaw', none))!
	mw := compression_middleware_with(compressor, none, none)!

	payload := cz_payload(1500)
	wire.sent = cz_send(mw, wire, 'a.b', payload)
	assert compression_is_compressed(wire.sent)

	out := cz_recv(mw, wire, 'a.b', wire.sent)
	assert out == payload
}

// ---- 6. порог: маленький пакет уходит без сжатия ----

fn test_compression_threshold_skips_small_packet() {
	mut wire := &CzPipe{}
	compressor := new_compressor(cz_opts('deflate', i64(1024)))!
	mw := compression_middleware_with(compressor, i64(1024), wire.log)!

	small := cz_payload(10)
	wire.sent = cz_send(mw, wire, 'tiny', small)
	assert !compression_is_compressed(wire.sent)
	assert wire.sent.len == small.len + 1
	assert wire.sent[1..] == small

	// Получатель отдаёт данные как есть (без флага).
	out := cz_recv(mw, wire, 'tiny', wire.sent)
	assert out == small

	// Большой пакет с тем же порогом — сжимается.
	big := cz_payload(4096)
	wire.sent = cz_send(mw, wire, 'big', big)
	assert compression_is_compressed(wire.sent)
}

// ---- 7. порог отключён (`null`) — сжимается всё ----

fn test_compression_without_threshold_compresses_everything() {
	mut wire := &CzPipe{}
	compressor := new_compressor(cz_opts('deflate', none))!
	mw := compression_middleware_with(compressor, none, none)!

	small := cz_payload(3)
	wire.sent = cz_send(mw, wire, 'tiny', small)
	assert compression_is_compressed(wire.sent)
	out := cz_recv(mw, wire, 'tiny', wire.sent)
	assert out == small
}

// ---- 8. ошибка декомпрессии: пакет не уходит дальше, лог и счётчик ----

fn test_compression_decompression_error() {
	mut wire := &CzPipe{}
	compressor := new_compressor(cz_opts('gzip', none))!
	mw := compression_middleware_with(compressor, none, wire.log)!

	mut broken := []u8{}
	broken << compression_flag_compressed
	broken << [u8(1), 2, 3, 4, 5]

	out := cz_recv(mw, wire, 'broken', broken)
	assert out.len == 0
	assert wire.calls == 0 // next не вызван, как в JS после `catch`
	assert wire.lines.len == 1
	assert wire.lines[0].starts_with('error:Received packet decompression error.')
}

// ---- 9. пустой пакет — тоже ошибка декомпрессии ----

fn test_compression_empty_packet() {
	mut wire := &CzPipe{}
	compressor := new_compressor(cz_opts('deflate', none))!
	mw := compression_middleware_with(compressor, none, wire.log)!

	out := cz_recv(mw, wire, 'empty', []u8{})
	assert out.len == 0
	assert wire.calls == 0
	assert wire.lines[0].contains('Empty packet')
}

// ---- 10. разбор опций из карты (`threshold: "1kb"`, число, метод) ----

fn test_compression_options_from_map() {
	mut opts := map[string]Dyn{}
	opts['threshold'] = Dyn('1kb')
	assert compression_options_from_map(opts).threshold? == i64(1024)
	assert compression_options_from_map(opts).method == 'deflate'

	mut opts2 := map[string]Dyn{}
	opts2['method'] = Dyn('gzip')
	opts2['threshold'] = Dyn(2048)
	o2 := compression_options_from_map(opts2)
	assert o2.method == 'gzip'
	assert o2.threshold? == i64(2048)

	// Неразбираемый порог — сжатие без порога (в JS `parseByteString` → null).
	mut opts3 := map[string]Dyn{}
	opts3['threshold'] = Dyn('none')
	assert compression_options_from_map(opts3).threshold == none

	// Фабрика из карты работает end-to-end.
	mut wire := &CzPipe{}
	mw := new_compression_middleware_from_map(opts2) or { panic(err) }
	assert mw.name == 'Compression'
	payload := cz_payload(3000)
	wire.sent = cz_send(mw, wire, 'x.y', payload)
	assert compression_is_compressed(wire.sent)
	assert cz_recv(mw, wire, 'x.y', wire.sent) == payload
}

// ---- 11. хук `created` пишет info о настройках ----

fn test_compression_created_logs_settings() {
	mut wire := &CzPipe{}
	hook := compression_created('gzip', i64(1024), wire.log)
	hook(Dyn(0))
	assert wire.lines.len == 1
	assert wire.lines[0].contains("COMPRESSED by 'gzip'")
	assert wire.lines[0].contains('1024')

	pipe2 := &CzPipe{}
	compression_created('deflate', none, pipe2.log)(Dyn(0))
	assert pipe2.lines[0].contains('Threshold: none')
}
