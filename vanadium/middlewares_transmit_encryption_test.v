module vanadium

// Тесты поведения `middlewares_transmit_encryption.v`
// (порт `src/middlewares/transmit/encryption.js`).
//
// JS-логика: фабрика `EncryptionMiddleware(password, algorithm, iv)` проверяет
// пароль, а хуки `transporterSend`/`transporterReceive` шифруют исходящие
// пакеты и расшифровывают входящие; ошибка дешифрования логируется и пакет
// дальше НЕ передаётся. Здесь проверяем round-trip, оба алгоритма,
// префикс IV, обработку ошибок и то, что `next` реально вызывается.

// ---- запись вызовов следующего звена ----

@[heap]
struct TxRecorder {
mut:
	topics []string
	bytes  [][]u8
	metas  []string
	logs   []string
}

fn (mut r TxRecorder) send(topic string, data []u8, meta Dyn) ![]u8 {
	r.topics << topic
	r.bytes << data.clone()
	r.metas << '${meta as string}'
	return data
}

fn (mut r TxRecorder) receive(cmd string, data []u8, info Dyn) ![]u8 {
	r.topics << cmd
	r.bytes << data.clone()
	r.metas << '${info as string}'
	return data
}

fn (mut r TxRecorder) log(level string, message string) {
	r.logs << '${level}: ${message}'
}

fn test_encryption_password_is_required() {
	// JS: `throw new Error("Must be set a password for encryption")`.
	if _ := new_encrypter(EncryptionOptions{}) {
		assert false, 'expected an error for empty password'
	} else {
		assert err.msg().contains('Must be set a password')
	}
}

fn test_encryption_default_algorithm_is_gcm() {
	e := new_encrypter(EncryptionOptions{
		password: 'secret'
	}) or { panic(err) }
	assert e.algorithm_of() == 'aes-256-gcm'
	assert e.iv_len() == 12
	// SHA-256 всегда даёт 32 байта → AES-256.
	assert e.key.len == 32
}

fn test_encryption_unknown_algorithm_is_rejected() {
	if _ := new_encrypter(EncryptionOptions{
		password:  'secret'
		algorithm: 'aes-128-ecb'
	}) {
		assert false, 'expected an error for unknown algorithm'
	} else {
		assert err.msg().contains('Unknown encryption algorithm')
	}
}

fn test_encryption_normalize_algorithm() {
	assert normalize_encryption_algorithm('')! == 'aes-256-gcm'
	assert normalize_encryption_algorithm('AES-256-GCM')! == 'aes-256-gcm'
	assert normalize_encryption_algorithm('aes-256-cbc')! == 'aes-256-cbc'
	assert normalize_encryption_algorithm('  AES-256-CBC  ')! == 'aes-256-cbc'
}

fn test_encryption_gcm_roundtrip() {
	e := new_encrypter(EncryptionOptions{
		password: 'secret'
	}) or { panic(err) }
	plain := 'hello moleculer'.bytes()
	packet := e.encrypt(plain) or { panic(err) }

	// nonce (12) + ciphertext + GCM tag (16).
	assert packet.len == 12 + plain.len + 16
	// Открытый текст в пакете не встречается.
	assert packet.bytestr().contains('hello') == false

	back := e.decrypt(packet) or { panic(err) }
	assert back == plain
	assert back.bytestr() == 'hello moleculer'
	assert e.encrypted == 1
	assert e.decrypted == 1
}

fn test_encryption_cbc_roundtrip_with_padding() {
	e := new_encrypter(EncryptionOptions{
		password:  'secret'
		algorithm: 'aes-256-cbc'
	}) or { panic(err) }
	// 5 байт → PKCS#7 добивает до 16, IV — 16 байт.
	plain := 'hello'.bytes()
	packet := e.encrypt(plain) or { panic(err) }
	assert e.iv_len() == 16
	assert packet.len == 16 + 16

	back := e.decrypt(packet) or { panic(err) }
	assert back.bytestr() == 'hello'
}

fn test_encryption_cbc_padding_block_boundary() {
	e := new_encrypter(EncryptionOptions{
		password:  'secret'
		algorithm: 'aes-256-cbc'
	}) or { panic(err) }
	// Ровно 16 байт → добавляется целый блок паддинга (как в PKCS#7).
	plain := '0123456789abcdef'.bytes()
	packet := e.encrypt(plain) or { panic(err) }
	assert packet.len == 16 + 32
	assert e.decrypt(packet)! == plain
}

fn test_encryption_iv_is_unique_per_packet() {
	e := new_encrypter(EncryptionOptions{
		password: 'secret'
	}) or { panic(err) }
	a := e.encrypt('same'.bytes()) or { panic(err) }
	b := e.encrypt('same'.bytes()) or { panic(err) }
	// Случайный nonce на каждый пакет — шифртексты различаются.
	assert a != b
	assert e.decrypt(a)! == 'same'.bytes()
	assert e.decrypt(b)! == 'same'.bytes()
}

fn test_encryption_fixed_iv() {
	iv := []u8{len: 12, init: u8(7)}
	e := new_encrypter(EncryptionOptions{
		password: 'secret'
		iv:       iv
	}) or { panic(err) }
	a := e.encrypt('data'.bytes()) or { panic(err) }
	b := e.encrypt('data'.bytes()) or { panic(err) }
	// Одинаковый IV + одинаковый текст → одинаковый пакет (как в JS с `iv`).
	assert a == b
	assert e.decrypt(a)! == 'data'.bytes()
}

fn test_encryption_wrong_iv_length_is_rejected() {
	e := new_encrypter(EncryptionOptions{
		password: 'secret'
		iv:       []u8{len: 5}
	}) or { panic(err) }
	if _ := e.encrypt('data'.bytes()) {
		assert false, 'expected an error for bad IV length'
	} else {
		assert err.msg().contains('Invalid IV length')
	}
}

fn test_encryption_without_iv_prefix() {
	e := new_encrypter(EncryptionOptions{
		password:  'secret'
		prefix_iv: false
	}) or { panic(err) }
	packet := e.encrypt('data'.bytes()) or { panic(err) }
	// Без префикса пакет = ciphertext + tag, IV не передаётся.
	assert packet.len == 4 + 16
	// Расшифровать без IV нельзя — получаем ошибку, а не мусор.
	if _ := e.decrypt(packet) {
		assert false, 'expected decryption failure without IV'
	}
}

fn test_encryption_truncated_packet_is_rejected() {
	e := new_encrypter(EncryptionOptions{
		password: 'secret'
	}) or { panic(err) }
	if _ := e.decrypt([]u8{len: 5}) {
		assert false, 'expected an error for short packet'
	} else {
		assert err.msg().contains('too short')
	}
}

fn test_encryption_tampered_packet_fails() {
	e := new_encrypter(EncryptionOptions{
		password: 'secret'
	}) or { panic(err) }
	mut packet := e.encrypt('data'.bytes()) or { panic(err) }
	// Портим последний байт (часть GCM-тега).
	packet[packet.len - 1] = packet[packet.len - 1] ^ 0xff
	// GCM обязан отвергнуть подделку (тег не сходится).
	assert (e.decrypt(packet) or { []u8{} }).len == 0
}

fn test_encryption_send_hook_encrypts_before_next() {
	enc := new_encrypter(EncryptionOptions{
		password: 'secret'
	}) or { panic(err) }
	mw := encryption_middleware_with(enc) or { panic(err) }
	hook := mw.transporter_send or { panic('no send hook') }

	mut rec := &TxRecorder{}
	wrapped := hook.wrap_send(rec.send)
	out := wrapped('EVENT', 'payload'.bytes(), 'meta') or { panic(err) }

	assert rec.topics == ['EVENT']
	assert rec.metas == ['meta']
	// До следующего звена дошёл ШИФРТЕКСТ, а не открытый текст.
	assert rec.bytes.len == 1
	assert rec.bytes[0] != 'payload'.bytes()
	assert rec.bytes[0].len == 12 + 7 + 16
	assert out == rec.bytes[0]

	// Получатель расшифровывает тот же пакет.
	back := enc.decrypt(out) or { panic(err) }
	assert back.bytestr() == 'payload'
}

fn test_encryption_receive_hook_decrypts_before_next() {
	enc := new_encrypter(EncryptionOptions{
		password: 'secret'
	}) or { panic(err) }
	mw := encryption_middleware_with(enc) or { panic(err) }
	hook := mw.transporter_receive or { panic('no receive hook') }

	packet := enc.encrypt('payload'.bytes()) or { panic(err) }
	mut rec := &TxRecorder{}
	wrapped := hook.wrap_receive(rec.receive)
	out := wrapped('EVENT', packet, 'info') or { panic(err) }

	assert rec.topics == ['EVENT']
	assert rec.metas == ['info']
	// До следующего звена дошёл РАСШИФРОВАННЫЙ текст.
	assert rec.bytes.len == 1
	assert rec.bytes[0].bytestr() == 'payload'
	assert out.bytestr() == 'payload'
}

fn test_encryption_receive_error_is_logged_and_swallowed() {
	enc := new_encrypter(EncryptionOptions{
		password: 'secret'
	}) or { panic(err) }
	mut rec := &TxRecorder{}
	mw := encryption_middleware_with_logger(enc, rec.log) or { panic(err) }
	hook := mw.transporter_receive or { panic('no receive hook') }
	wrapped := hook.wrap_receive(rec.receive)
	// Мусор вместо пакета: дешифрование падает.
	out := wrapped('EVENT', 'not encrypted at all'.bytes(), 'info') or { panic(err) }

	// JS: catch → logger.error, `next` не вызывается, ошибка не пробрасывается.
	assert out.len == 0
	assert rec.bytes.len == 0
	assert rec.logs.len == 1
	assert rec.logs[0].contains('decryption error')
}

fn test_encryption_middleware_metadata() {
	mw := new_encryption_middleware(EncryptionOptions{
		password: 'secret'
	}) or { panic(err) }
	assert mw.name == 'Encryption'
	assert mw.transporter_send != none
	assert mw.transporter_receive != none
	assert mw.local_event == none
	assert mw.hook_names() == ['transporter_send', 'transporter_receive']
}

fn test_encryption_middleware_requires_password() {
	if _ := new_encryption_middleware(EncryptionOptions{}) {
		assert false, 'expected an error for empty password'
	} else {
		assert err.msg().contains('Must be set a password')
	}
}

fn test_encryption_string_helpers() {
	e := new_encrypter(EncryptionOptions{
		password: 'secret'
	}) or { panic(err) }
	packet := e.encrypt_string('строка') or { panic(err) }
	assert e.decrypt_string(packet)! == 'строка'
}
