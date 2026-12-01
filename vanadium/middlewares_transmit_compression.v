module vanadium

// Порт `references/moleculer/src/middlewares/transmit/compression.js` (109 строк).
//
// JS-фабрика `CompressionMiddleware(opts)`:
//
//   opts = defaultsDeep(opts, { method: "deflate", threshold: "1kb" });
//   threshold = parseByteString(opts.threshold);
//   switch (opts.method) { deflate | deflateRaw | gzip | default: throw }
//
// и возвращает middleware `"Compression"` с хуками `created`,
// `transporterSend`, `transporterReceive`. Формат пакета: первый байт-флаг
// (`0x00` — данные как есть, `0x01` — сжатые), дальше полезная нагрузка.
//
// Отличия от JS:
//   * промисы не нужны: `compress()`/`decompress()` синхронны и возвращают
//     `![]u8`, а `Promise.reject` заменён на `IError`;
//   * вместо `zlib` из Node — `vlib/compress`: `deflate` = zlib.deflate
//     (обёртка zlib, как в Node), `deflateRaw` = compress.deflate.compress_raw,
//     `gzip` = compress.gzip. Совместимость с Node-пакетами сохраняется на
//     уровне форматов (RFC 1950/1951/1952);
//   * `logger` в JS появляется только в `created(broker)`; здесь логгер можно
//     передать фабрике сразу (`?MwLogger`), а `created`-хук остаётся для
//     совместимости формы;
//   * ошибка метода сохранена с оригинальной опечаткой JS
//     (`"Unknow compression method: "`), чтобы сообщение совпадало;
//   * на приёме пустой пакет (`data.len == 0`) — тоже ошибка декомпрессии:
//     в JS `data.readInt8(0)` на пустом буфере бросает RangeError, здесь —
//     `IError` + счётчик `errors` (пакет дальше не передаётся, как в JS,
//     где после `catch` вызова `next` нет);
//   * `threshold == null` (в JS — `parseByteString` вернул `null`) отключает
//     сжатие: всё уходит с флагом `0x00`. Значение по умолчанию — `"1kb"`.
//
// TODO(port): когда появится `Transit`, навесить эти хуки на его
// `transporterSend`/`transporterReceive`; сейчас обёртки самостоятельны
// (как и в `middlewares_transmit_encryption.v`).
// TODO(port): уровень сжатия (`zlib` level) в JS не настраивался; если
// понадобится, `compress.deflate.compress(params)` принимает `CompressParams`.

import compress.deflate
import compress.gzip
import compress.zlib

// Имена поддерживаемых методов (JS: `opts.method`).
pub const compression_method_deflate = 'deflate'
pub const compression_method_deflate_raw = 'deflateRaw'
pub const compression_method_gzip = 'gzip'
pub const compression_default_method = compression_method_deflate

// Значение порога по умолчанию (JS: `threshold: "1kb"`).
pub const compression_default_threshold = '1kb'

// Байты-флаги формата пакета.
pub const compression_flag_raw = u8(0x00)
pub const compression_flag_compressed = u8(0x01)

// CompressionOptions — параметры фабрики (JS: `{ method, threshold }`).
//
// `threshold == none` — порога нет, сжимать всё (в JS `threshold: null`).
pub struct CompressionOptions {
pub mut:
	method    string = compression_default_method
	threshold ?i64
}

// default_compression_options — `defaultsDeep(opts, { method, threshold })`.
pub fn default_compression_options() CompressionOptions {
	return CompressionOptions{
		method:    compression_default_method
		threshold: i64(1024)
	}
}

// compression_options_from_map — разобрать опции из карты
// (JS: `defaultsDeep(opts, defaults)`).
//
// `threshold` принимает число или строку вида `"1kb"` (`parseByteString`);
// если ключа нет — `"1kb"`, если `threshold` не разбирается — порог отключён
// (в JS `parseByteString` вернул бы `null`/`NaN`).
pub fn compression_options_from_map(opts map[string]Dyn) CompressionOptions {
	mut o := default_compression_options()
	if m := opts['method'] {
		s := as_string(m)
		if s != '' {
			o.method = s
		}
	}
	if t := opts['threshold'] {
		if parsed := parse_byte_string(t) {
			o.threshold = parsed
		} else {
			o.threshold = none
		}
	}
	return o
}

// normalize_compression_method — проверить метод (JS: `switch` + `throw`).
pub fn normalize_compression_method(method string) !string {
	if method == compression_method_deflate || method == compression_method_deflate_raw
		|| method == compression_method_gzip {
		return method
	}
	mut data := map[string]Dyn{}
	data['method'] = method
	// Опечатка `Unknow` — из оригинала.
	return IError(moleculer_error('Unknow compression method: ${method}', 500,
		'COMPRESSION_METHOD', data))
}

// Compressor — сжатие/распаковка пакетов транспорта.
@[heap]
pub struct Compressor {
pub mut:
	method string
}

// new_compressor — построить компрессор из опций (проверяет метод).
pub fn new_compressor(opts CompressionOptions) !Compressor {
	method := normalize_compression_method(opts.method)!
	return Compressor{
		method: method
	}
}

// compress — сжать данные выбранным методом (JS: `compress(data)`).
pub fn (c &Compressor) compress(data []u8) ![]u8 {
	if c.method == compression_method_gzip {
		return gzip.compress(data)!
	}
	if c.method == compression_method_deflate_raw {
		return deflate.compress_raw(data)!
	}
	// `deflate` в Node — это zlib-формат (RFC 1950).
	return zlib.compress(data)!
}

// decompress — распаковать данные выбранным методом (JS: `decompress(data)`).
pub fn (c &Compressor) decompress(data []u8) ![]u8 {
	if c.method == compression_method_gzip {
		return gzip.decompress(data)!
	}
	if c.method == compression_method_deflate_raw {
		// У `compress_raw` нет парной обёртки без consumed-результата.
		res := deflate.decompress_raw_with_consumed(data)!
		return res.decoded
	}
	return zlib.decompress(data)!
}

// CompressionSender — обёртка `transporterSend(next)`.
@[heap]
pub struct CompressionSender {
pub mut:
	compressor &Compressor
	threshold  ?i64
	next       TransporterSendFn
	logger     ?MwLogger
}

// send — сжать (если больше порога) и передать следующему звену.
//
// JS: `data.length < threshold` → флаг `0x00` без сжатия; иначе `compress` и
// флаг `0x01`.
pub fn (mut s CompressionSender) send(topic string, data []u8, meta Dyn) ![]u8 {
	if limit := s.threshold {
		if i64(data.len) < limit {
			if logger := s.logger {
				logger('debug', "Packet '${topic}' is small and not compressed. Size: ${data.len}")
			}
			return s.next(topic, compression_packet(false, data), meta)!
		}
	}
	compressed := s.compressor.compress(data)!
	if logger := s.logger {
		logger('debug', "Packet '${topic}' compressed. ${data.len} -> ${compressed.len}")
	}
	return s.next(topic, compression_packet(true, compressed), meta)!
}

// CompressionReceiver — обёртка `transporterReceive(next)`.
@[heap]
pub struct CompressionReceiver {
pub mut:
	compressor &Compressor
	next       TransporterReceiveFn
	logger     ?MwLogger
mut:
	errors int
}

// receive — распаковать пакет и передать следующему звену.
//
// При ошибке декомпрессии пакет дальше не идёт (в JS после `catch` вызова
// `next` нет), ошибка логируется и считается в `errors`.
pub fn (mut r CompressionReceiver) receive(cmd string, data []u8, info Dyn) ![]u8 {
	if data.len == 0 {
		r.errors++
		if logger := r.logger {
			logger('error', 'Received packet decompression error. Empty packet')
		}
		return []u8{}
	}
	if data[0] == compression_flag_raw {
		if logger := r.logger {
			logger('debug', "Packet '${cmd}' is small and not compressed. Size: ${data.len}")
		}
		return r.next(cmd, data[1..].clone(), info)!
	}
	plain := r.compressor.decompress(data[1..]) or {
		r.errors++
		if logger := r.logger {
			logger('error', 'Received packet decompression error. ${err}')
		}
		return []u8{}
	}
	if logger := r.logger {
		logger('debug', "Packet '${cmd}' decompressed. ${data.len} -> ${plain.len}")
	}
	return r.next(cmd, plain, info)!
}

// compression_packet — собрать пакет: байт-флаг + данные.
pub fn compression_packet(compressed bool, data []u8) []u8 {
	mut out := []u8{}
	out << if compressed { compression_flag_compressed } else { compression_flag_raw }
	out << data
	return out
}

// compression_is_compressed — пакет помечен как сжатый (для тестов/диагностики).
pub fn compression_is_compressed(packet []u8) bool {
	return packet.len > 0 && packet[0] == compression_flag_compressed
}

// CompressionMiddleware — хуки сжатия транспорта
// (JS: `CompressionMiddleware(opts)`).
pub struct CompressionMiddleware {
pub mut:
	compressor &Compressor
	threshold  ?i64
	method     string
	logger     ?MwLogger
}

// new_compression_middleware — фабрика middleware (JS: `CompressionMiddleware`).
pub fn new_compression_middleware(opts CompressionOptions) !MiddlewareHooks {
	compressor := new_compressor(opts)!
	return compression_middleware_with(compressor, opts.threshold, none)
}

// new_compression_middleware_from_map — фабрика из карты опций
// (JS: `CompressionMiddleware({ method: "gzip", threshold: "1kb" })`).
pub fn new_compression_middleware_from_map(opts map[string]Dyn) !MiddlewareHooks {
	return new_compression_middleware(compression_options_from_map(opts))!
}

// compression_middleware_with — собрать хуки для готового компрессора
// (удобно, когда один `Compressor` переиспользуют send и receive).
pub fn compression_middleware_with(compressor &Compressor, threshold ?i64, logger ?MwLogger) !MiddlewareHooks {
	mw := &CompressionMiddleware{
		compressor: compressor
		threshold:  threshold
		method:     compressor.method
		logger:     logger
	}
	return MiddlewareHooks{
		name:                'Compression'
		transporter_send:    TransporterSendHook(mw)
		transporter_receive: TransporterReceiveHook(mw)
	}
}

// wrap_send — реализация `TransporterSendHook`.
pub fn (m &CompressionMiddleware) wrap_send(next TransporterSendFn) TransporterSendFn {
	w := &CompressionSender{
		compressor: m.compressor
		threshold:  m.threshold
		next:       next
		logger:     m.logger
	}
	return w.send
}

// wrap_receive — реализация `TransporterReceiveHook`.
pub fn (m &CompressionMiddleware) wrap_receive(next TransporterReceiveFn) TransporterReceiveFn {
	w := &CompressionReceiver{
		compressor: m.compressor
		next:       next
		logger:     m.logger
	}
	return w.receive
}

// compression_created — хук `created` (JS: `logger.info(...)`).
//
// В JS логгер берётся из брокера; здесь он уже известен на этапе фабрики,
// поэтому хук лишь сообщает о настройках через переданный логгер.
pub fn compression_created(method string, threshold ?i64, logger ?MwLogger) CreatedHook {
	limit := if t := threshold { '${t}' } else { 'none' }
	return fn [method, limit, logger] (broker Dyn) {
		_ = broker
		if l := logger {
			l('info', "The transmission is COMPRESSED by '${method}'. Threshold: ${limit}")
		}
	}
}
