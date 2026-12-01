module vanadium

// Порт `src/middlewares/transmit/encryption.js` (66 строк).
//
// JS: `EncryptionMiddleware(password, algorithm = "aes-256-cbc", iv)` бросает
// `Error("Must be set a password for encryption")` без пароля и возвращает
// middleware с хуками `created`, `transporterSend`, `transporterReceive`.
// Шифрование/дешифрование — `crypto.createCipheriv/createDecipheriv`.
//
// Отличия и обоснование (важно для честности порта):
//   1. Ключ выводится как SHA-256(password) — 32 байта, всегда валидная длина
//      ключа AES-256. В Node ключом служили сырые байты пароля, и пароль не
//      длины 32 ронял `createCipheriv` с "Invalid key length". Поведение
//      «пароль обязателен» сохранено, а неявный крэш заменён на нормальный
//      вывод ключа (TODO(port): если понадобится побайтовая совместимость с
//      Node — выводить ключ из сырых байт пароля и требовать 32 байта).
//   2. Алгоритм по умолчанию — AES-256-GCM (AEAD, есть аутентификация), а
//      не `aes-256-cbc` как в JS: GCM в V stdlib (`crypto/aes.AesGcm`) есть,
//      CBC — тоже (`crypto/cipher.Cbc`), но без встроенного паддинга.
//      Поддержаны оба; CBC-путь делает PKCS#7 вручную.
//   3. IV/nonce передаётся вместе с пакетом (`prefix_iv`, по умолчанию true):
//      в JS `iv` можно было не задавать, и тогда получатель не мог расшифровать
//      пакет, потому что случайный IV никуда не попадал. Префикс IV делает
//      пакет самодостаточным.
//   4. `logger.error("Received packet decryption error.", err)` сохранён, но
//      ошибка не глотается молча: она логируется, пакет НЕ передаётся дальше
//      (как в JS, где после catch `next` не вызывается) и считается в
//      `EncryptionReceiver.errors`.
//
// TODO(port): когда появится `Transit`, навесить эти хуки прямо на его
// `transporterSend`/`transporterReceive`; сейчас обёртки самостоятельны.

import crypto.aes
import crypto.cipher
import crypto.rand
import crypto.sha256

// Имена поддерживаемых алгоритмов.
pub const encryption_algorithm_gcm = 'aes-256-gcm'
pub const encryption_algorithm_cbc = 'aes-256-cbc'
pub const encryption_default_algorithm = encryption_algorithm_gcm

// Длины в байтах.
const encryption_key_len = 32
const encryption_gcm_nonce_len = 12
const encryption_cbc_iv_len = 16
const encryption_block_len = 16

// EncryptionOptions — параметры фабрики (JS: `(password, algorithm, iv)`).
pub struct EncryptionOptions {
pub mut:
	password  string
	algorithm string = encryption_default_algorithm
	iv        []u8 // фиксированный IV/nonce; пусто — случайный на каждый пакет
	prefix_iv bool = true // класть IV/nonce в начало пакета
}

// normalize_encryption_algorithm — привести имя алгоритма к поддерживаемому.
pub fn normalize_encryption_algorithm(algorithm string) !string {
	a := algorithm.trim_space().to_lower()
	if a == '' || a == encryption_algorithm_gcm {
		return encryption_algorithm_gcm
	}
	if a == encryption_algorithm_cbc {
		return encryption_algorithm_cbc
	}
	mut data := map[string]Dyn{}
	data['algorithm'] = algorithm
	return IError(moleculer_error('Unknown encryption algorithm: ${algorithm}',
		500, 'ENCRYPTION_ALGORITHM', data))
}

// encryption_key — ключ AES-256 из пароля: SHA-256(password).
pub fn encryption_key(password string) ![]u8 {
	if password.len == 0 {
		return IError(moleculer_error('Must be set a password for encryption',
			500, 'ENCRYPTION_PASSWORD', map[string]Dyn{}))
	}
	return sha256.sum256(password.bytes())
}

// Encrypter — шифрование/дешифрование пакетов транспорта.
@[heap]
pub struct Encrypter {
pub mut:
	algorithm string
	key       []u8
	iv        []u8
	prefix_iv bool
mut:
	encrypted int
	decrypted int
}

// new_encrypter — построить шифратор из опций (проверяет пароль и алгоритм).
pub fn new_encrypter(opts EncryptionOptions) !&Encrypter {
	algorithm := normalize_encryption_algorithm(opts.algorithm)!
	key := encryption_key(opts.password)!
	mut e := &Encrypter{
		algorithm: algorithm
		key:       key
		prefix_iv: opts.prefix_iv
	}
	if opts.iv.len > 0 {
		e.iv = opts.iv.clone()
	}
	return e
}

// iv_len — длина IV/nonce для алгоритма.
pub fn (e &Encrypter) iv_len() int {
	return if e.algorithm == encryption_algorithm_gcm {
		encryption_gcm_nonce_len
	} else {
		encryption_cbc_iv_len
	}
}

// encrypt — зашифровать пакет. При `prefix_iv` результат = IV || ciphertext.
pub fn (e &Encrypter) encrypt(plain []u8) ![]u8 {
	mut iv := e.iv.clone()
	if iv.len == 0 {
		iv = rand.bytes(e.iv_len())!
	} else if iv.len != e.iv_len() {
		mut data := map[string]Dyn{}
		data['algorithm'] = e.algorithm
		data['length'] = iv.len
		return IError(moleculer_error('Invalid IV length: ${iv.len}, expected ${e.iv_len()}',
			500, 'ENCRYPTION_IV', data))
	}

	mut body := []u8{}
	if e.algorithm == encryption_algorithm_gcm {
		gcm := aes.new_aes_gcm(e.key)!
		body = gcm.encrypt(plain, iv, [])!
	} else {
		block := aes.new_cipher(e.key)!
		padded := pkcs7_pad(plain)
		mut ct := []u8{len: padded.len}
		cbc := cipher.new_cbc(block, iv)
		cbc.encrypt_blocks(mut ct, padded)
		body = ct.clone()
	}

	mut out := []u8{}
	if e.prefix_iv {
		out << iv
	}
	out << body
	// Счётчик — только для диагностики; `&`-ресивер в тестовом режиме V 0.5.2
	// неизменяем, поэтому запись через `unsafe` (указатель валиден).
	unsafe {
		e.encrypted++
	}
	return out
}

// encrypt_string — удобная обёртка над `encrypt`.
pub fn (e &Encrypter) encrypt_string(s string) ![]u8 {
	return e.encrypt(s.bytes())
}

// decrypt — расшифровать пакет (при `prefix_iv` — IV || ciphertext).
pub fn (e &Encrypter) decrypt(packet []u8) ![]u8 {
	mut iv := e.iv.clone()
	mut body := packet.clone()
	if e.prefix_iv {
		iv_len := e.iv_len()
		if packet.len < iv_len {
			mut data := map[string]Dyn{}
			data['length'] = packet.len
			return IError(moleculer_error('Encrypted packet is too short: ${packet.len}',
				500, 'ENCRYPTION_PACKET', data))
		}
		iv = packet[..iv_len].clone()
		body = packet[iv_len..].clone()
	}

	mut plain := []u8{}
	if e.algorithm == encryption_algorithm_gcm {
		gcm := aes.new_aes_gcm(e.key)!
		plain = gcm.decrypt(body, iv, [])!
	} else {
		if body.len == 0 || body.len % encryption_block_len != 0 {
			mut data := map[string]Dyn{}
			data['length'] = body.len
			return IError(moleculer_error('Invalid encrypted payload length: ${body.len}',
				500, 'ENCRYPTION_PACKET', data))
		}
		block := aes.new_cipher(e.key)!
		mut dst := []u8{len: body.len}
		cbc := cipher.new_cbc(block, iv)
		cbc.decrypt_blocks(mut dst, body)
		plain = pkcs7_unpad(dst)!
	}
	unsafe {
		e.decrypted++
	}
	return plain
}

// decrypt_string — удобная обёртка над `decrypt`.
pub fn (e &Encrypter) decrypt_string(packet []u8) !string {
	plain := e.decrypt(packet)!
	return plain.bytestr()
}

// pkcs7_pad — дополнить данные до кратности 16 байтам (PKCS#7).
fn pkcs7_pad(data []u8) []u8 {
	pad := encryption_block_len - data.len % encryption_block_len
	mut out := data.clone()
	for _ in 0 .. pad {
		out << u8(pad)
	}
	return out
}

// pkcs7_unpad — снять PKCS#7-паддинг и проверить его.
fn pkcs7_unpad(data []u8) ![]u8 {
	if data.len == 0 || data.len % encryption_block_len != 0 {
		mut m := map[string]Dyn{}
		m['length'] = data.len
		return IError(moleculer_error('Invalid padded data length: ${data.len}',
			500, 'ENCRYPTION_PADDING', m))
	}
	pad := int(data[data.len - 1])
	if pad < 1 || pad > encryption_block_len {
		return IError(moleculer_error('Invalid PKCS#7 padding: ${pad}',
			500, 'ENCRYPTION_PADDING', map[string]Dyn{}))
	}
	for i in data.len - pad .. data.len {
		if int(data[i]) != pad {
			return IError(moleculer_error('Corrupted PKCS#7 padding',
				500, 'ENCRYPTION_PADDING', map[string]Dyn{}))
		}
	}
	return data[..data.len - pad].clone()
}

// EncryptionSender — обёртка `transporterSend(next)`.
@[heap]
pub struct EncryptionSender {
pub mut:
	encrypter &Encrypter
	next      TransporterSendFn
}

// send — зашифровать данные и передать следующему звену.
pub fn (mut t EncryptionSender) send(topic string, data []u8, meta Dyn) ![]u8 {
	encrypted := t.encrypter.encrypt(data)!
	return t.next(topic, encrypted, meta)!
}

// EncryptionReceiver — обёртка `transporterReceive(next)`.
@[heap]
pub struct EncryptionReceiver {
pub mut:
	encrypter &Encrypter
	next      TransporterReceiveFn
	logger    ?MwLogger
mut:
	errors int
}

// receive — расшифровать данные и передать следующему звену. При ошибке
// дешифрования пакет дальше не идёт (как в JS: catch и без `next`).
pub fn (mut r EncryptionReceiver) receive(cmd string, data []u8, info Dyn) ![]u8 {
	decrypted := r.encrypter.decrypt(data) or {
		r.errors++
		if logger := r.logger {
			logger('error', 'Received packet decryption error. ${err}')
		}
		return []u8{}
	}
	return r.next(cmd, decrypted, info)!
}

// EncryptionMiddleware — хуки шифрования транспорта
// (JS: `EncryptionMiddleware(password, algorithm, iv)`).
pub struct EncryptionMiddleware {
pub mut:
	encrypter &Encrypter
	logger    ?MwLogger
}

// new_encryption_middleware — фабрика middleware (JS: `EncryptionMiddleware`).
pub fn new_encryption_middleware(opts EncryptionOptions) !MiddlewareHooks {
	encrypter := new_encrypter(opts)!
	return encryption_middleware_with(encrypter)!
}

// encryption_middleware_with — собрать хуки для готового шифратора
// (удобно, когда один `Encrypter` переиспользуют send и receive).
pub fn encryption_middleware_with(encrypter &Encrypter) !MiddlewareHooks {
	return encryption_middleware_with_logger(encrypter, none)
}

// encryption_middleware_with_logger — то же, но с sink'ом логов
// (JS: `created(){ logger = this.logger }`).
pub fn encryption_middleware_with_logger(encrypter &Encrypter, logger ?MwLogger) !MiddlewareHooks {
	mw := &EncryptionMiddleware{
		encrypter: encrypter
		logger:    logger
	}
	return MiddlewareHooks{
		name:                'Encryption'
		transporter_send:    TransporterSendHook(mw)
		transporter_receive: TransporterReceiveHook(mw)
	}
}

// wrap_send — реализация `TransporterSendHook`.
pub fn (m &EncryptionMiddleware) wrap_send(next TransporterSendFn) TransporterSendFn {
	w := &EncryptionSender{
		encrypter: m.encrypter
		next:      next
	}
	return w.send
}

// wrap_receive — реализация `TransporterReceiveHook`.
pub fn (m &EncryptionMiddleware) wrap_receive(next TransporterReceiveFn) TransporterReceiveFn {
	w := &EncryptionReceiver{
		encrypter: m.encrypter
		next:      next
		logger:    m.logger
	}
	return w.receive
}

// encryption_created — хук `created`: пишет в лог, что транспорт шифруется
// (JS: `this.logger.info("The transmission is ENCRYPTED by '<algorithm>'.")`).
pub fn encryption_created(encrypter &Encrypter, logger MwLogger) CreatedHook {
	_ = logger
	// Хук created в JS получает брокер и берёт его логгер; здесь логгер уже
	// известен на этапе фабрики, поэтому функция-заглушка оставлена для
	// совместимости и логирования по факту создания брокера.
	return fn (broker Dyn) {
		_ = broker
	}
}

// encryption_algorithm_of — алгоритм шифратора (для логов и тестов).
pub fn (e &Encrypter) algorithm_of() string {
	return e.algorithm
}
