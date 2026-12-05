module volfram

// Порт `src/errors.js` из MoleculerJS.
//
// В JS каждый класс ошибки — отдельный конструктор. В V классов нет, поэтому
// каждая ошибка — это `MoleculerError` с полем `name`, которое хранит имя
// исходного JS-класса. Такое имя использует `recreate_error`, чтобы восстановить
// ошибку на другой стороне транспорта.
//
// Отличия от оригинала: `type` переименовано в `typ` (`type` — ключевое слово V),
// `nodeID` — в `node_id`.

// Dyn — пустой интерфейс: значение произвольного типа.
// Нужен там, где MoleculerJS работает с произвольными объектами (`data`).
pub interface Dyn {}

// Undef — маркер JS `undefined`: поля, которого в объекте нет.
//
// В V нет отдельного значения `undefined`, а отличать «поля нет» от `null`
// обязательно: `_.pick` оставляет `null`, но выбрасывает `undefined`, и от
// этого зависит, например, `version`/`settings`/`dependencies` в
// `ServiceCatalog.getLocalNodeServices()`. Поэтому порт заводит собственный
// пустой тип-маркер: в карте `Dyn` он значит «поле не задано», а слой
// сериализации (`json_encode_any`) пропускает такой ключ.
pub struct Undef {}

// MoleculerError — базовый тип всех ошибок фреймворка.
pub struct MoleculerError {
pub mut:
	name      string // имя JS-класса-аналога, например 'ServiceNotFoundError'
	message   string
	error_code int
	typ       string // JS-поле `type`
	data      map[string]Dyn
	retryable bool
	node_id   string // JS-поле `nodeID`, заполняется при передаче по сети
	stack     string
	// data_list — `data` в виде массива.
	//
	// Валидация присылает в `ValidationError` СПИСОК ошибок полей
	// (`references/moleculer/src/validator.js`, `{action, field, type, message}`),
	// а `data` в порте — карта. Массив держится отдельным полем, чтобы не
	// менять тип `data` у всех остальных ошибок; `data_is_list` говорит,
	// какое из двух полей печатать.
	data_list    []Dyn
	data_is_list bool
	// data_set — `data` была задана явно, пусть и пустым объектом.
	//
	// В JS `{data: {}}` и отсутствие `data` — разные значения (`JSON.stringify`
	// печатает `"data":{}` в первом случае), а `map[string]Dyn{}` в V
	// неотличима от «не задана». Флаг ставится только там, где конструктор
	// получил объект: `new Errors.ValidationError("...", "...", {})`
	// (`references/moleculer/src/errors.js:76-96`).
	data_set bool
}

// msg — текст ошибки. Вместе с code() делает MoleculerError совместимым с IError.
pub fn (e MoleculerError) msg() string {
	return e.message
}

// code — HTTP-код ошибки. Вместе с msg() делает MoleculerError совместимым с IError,
// поэтому в сигнатурах `!T` ошибки возвращаются как `IError(moleculer_error(...))`.
pub fn (e MoleculerError) code() int {
	return e.error_code
}

// str — человекочитаемое представление: 'ServiceNotFoundError: ... (404, SERVICE_NOT_FOUND)'.
pub fn (e &MoleculerError) str() string {
	mut out := '${e.name}: ${e.message}'
	if e.error_code != 0 {
		out += ' (${e.error_code}'
		if e.typ != '' {
			out += ', ${e.typ}'
		}
		out += ')'
	}
	return out
}

// ---- helpers для разбора data ----

// str_field — строковое поле из data; нет ключа или другой тип → ''.
fn str_field(data map[string]Dyn, key string) string {
	v := data[key] or { return '' }
	return if v is string { v as string } else { '' }
}

// int_field — целочисленное поле из data; нет ключа или другой тип → 0.
fn int_field(data map[string]Dyn, key string) int {
	v := data[key] or { return 0 }
	return if v is int { v as int } else { 0 }
}

// js_field_str — значение поля так, как его напечатала бы строка-шаблон JS:
// `undefined` для отсутствующего/`undefined` поля, текст для строки, цифры для
// числа, `true`/`false` для булева. Нужно там, где эталон подставляет поле в
// сообщение БЕЗ проверки (`references/moleculer/src/errors.js:216-260`).
fn js_field_str(data map[string]Dyn, key string) string {
	v := data[key] or { return 'undefined' }
	if v is Undef || is_null(v) {
		return 'undefined'
	}
	if v is string {
		return v as string
	}
	if v is int {
		return (v as int).str()
	}
	if v is i64 {
		return (v as i64).str()
	}
	if v is f64 {
		f := v as f64
		// `String(2)` в JS печатает `2`, а `f.str()` в V — `2.0`; целые
		// значения приводим к целому тексту.
		if f == f64(i64(f)) && f < 9.0e18 && f > -9.0e18 {
			return i64(f).str()
		}
		return f.str()
	}
	if v is bool {
		return if v as bool { 'true' } else { 'false' }
	}
	return json_encode_any(v)
}

// js_truthy — JS-истинность поля: `undefined`/`null`/`0`/`''`/`false` ложны.
fn js_truthy(data map[string]Dyn, key string) bool {
	v := data[key] or { return false }
	if v is Undef || is_null(v) {
		return false
	}
	if v is string {
		return (v as string) != ''
	}
	if v is int {
		return (v as int) != 0
	}
	if v is f64 {
		return (v as f64) != 0
	}
	if v is bool {
		return v as bool
	}
	return true
}

// map_field — вложенный объект из data; нет ключа или другой тип → пустая карта.
fn map_field(data map[string]Dyn, key string) map[string]Dyn {
	v := data[key] or { return map[string]Dyn{} }
	if v is map[string]Dyn {
		return v
	}
	return map[string]Dyn{}
}

// new_error собирает ошибку с общими полями (аналог вызова super() в JS).
fn new_error(name string, message string, code int, typ string, data map[string]Dyn, retryable bool) MoleculerError {
	return MoleculerError{
		name:      name
		message:   message
		error_code: code
		typ:       typ
		data:      data
		retryable: retryable
	}
}

// ---- конструкторы, по одному на JS-класс ----

// timeout_error — TimeoutError.
//
// В оригинале это ПУСТОЙ наследник `ExtendableError`
// (`references/moleculer/src/errors.js:55`): у него есть только имя и текст,
// без кода, типа и признака `retryable`. Код 504 и тип `TIMEOUT` порт раньше
// задавал сам — это расходилось с эталоном (`{name, message, retryable:false}`).
pub fn timeout_error(message string) MoleculerError {
	return new_error('TimeoutError', message, 0, '', map[string]Dyn{}, false)
}

// moleculer_error — MoleculerError(message, code, type, data). Код по умолчанию 500.
pub fn moleculer_error(message string, code int, typ string, data map[string]Dyn) MoleculerError {
	return new_error('MoleculerError', message, if code == 0 { 500 } else { code }, typ, data, false)
}

// moleculer_retryable_error — MoleculerRetryableError. Код по умолчанию 500.
pub fn moleculer_retryable_error(message string, code int, typ string, data map[string]Dyn) MoleculerError {
	return new_error('MoleculerRetryableError', message, if code == 0 { 500 } else { code }, typ, data, true)
}

// moleculer_server_error — MoleculerServerError. Код по умолчанию 500.
pub fn moleculer_server_error(message string, code int, typ string, data map[string]Dyn) MoleculerError {
	return new_error('MoleculerServerError', message, if code == 0 { 500 } else { code }, typ, data, true)
}

// moleculer_client_error — MoleculerClientError. Код по умолчанию 400.
pub fn moleculer_client_error(message string, code int, typ string, data map[string]Dyn) MoleculerError {
	return new_error('MoleculerClientError', message, if code == 0 { 400 } else { code }, typ, data, false)
}

// broker_disconnected_error — BrokerDisconnectedError: транспорт отвалился.
pub fn broker_disconnected_error() MoleculerError {
	return new_error('BrokerDisconnectedError',
		"The broker's transporter has disconnected. Please try again when a connection is reestablished.",
		502, 'BAD_GATEWAY', map[string]Dyn{}, true)
}

// service_not_found_error — ServiceNotFoundError(data).
pub fn service_not_found_error(data map[string]Dyn) MoleculerError {
	node_id := str_field(data, 'nodeID')
	action := str_field(data, 'action')
	service := str_field(data, 'service')
	version := js_field_str(data, 'version')

	mut message := ''
	if node_id != '' && action != '' {
		message = "Service '${action}' is not found on '${node_id}' node."
	} else if action != '' {
		message = "Service '${action}' is not found."
	}

	// В оригинале вторая пара if-ов перекрывает первую: service важнее action.
	// `version` проверяется на JS-истинность: `{service:"greeter", version:123}`
	// даёт `Service '123.greeter' not found.`
	// (`references/moleculer/src/errors.js:177-179`).
	if service != '' && js_truthy(data, 'version') {
		message = "Service '${version}.${service}' not found."
	} else if service != '' {
		message = "Service '${service}' not found."
	}

	return new_error('ServiceNotFoundError', message, 404, 'SERVICE_NOT_FOUND', data, true)
}

// service_not_available_error — ServiceNotAvailableError(data).
pub fn service_not_available_error(data map[string]Dyn) MoleculerError {
	node_id := str_field(data, 'nodeID')
	action := str_field(data, 'action')

	message := if node_id != '' {
		"Service '${action}' is not available on '${node_id}' node."
	} else {
		"Service '${action}' is not available."
	}

	return new_error('ServiceNotAvailableError', message, 404, 'SERVICE_NOT_AVAILABLE', data, true)
}

// request_timeout_error — RequestTimeoutError(data).
pub fn request_timeout_error(data map[string]Dyn) MoleculerError {
	action := js_field_str(data, 'action')
	node_id := js_field_str(data, 'nodeID')
	return new_error('RequestTimeoutError',
		"Request is timed out when call '${action}' action on '${node_id}' node.",
		504, 'REQUEST_TIMEOUT', data, true)
}

// request_skipped_error — RequestSkippedError(data).
pub fn request_skipped_error(data map[string]Dyn) MoleculerError {
	action := js_field_str(data, 'action')
	node_id := js_field_str(data, 'nodeID')
	return new_error('RequestSkippedError',
		"Calling '${action}' is skipped because timeout reached on '${node_id}' node.",
		514, 'REQUEST_SKIPPED', data, false)
}

// request_rejected_error — RequestRejectedError(data).
pub fn request_rejected_error(data map[string]Dyn) MoleculerError {
	action := js_field_str(data, 'action')
	node_id := js_field_str(data, 'nodeID')
	return new_error('RequestRejectedError',
		"Request is rejected when call '${action}' action on '${node_id}' node.",
		503, 'REQUEST_REJECTED', data, true)
}

// queue_is_full_error — QueueIsFullError(data).
pub fn queue_is_full_error(data map[string]Dyn) MoleculerError {
	action := js_field_str(data, 'action')
	node_id := js_field_str(data, 'nodeID')
	return new_error('QueueIsFullError',
		"Queue is full. Request '${action}' action on '${node_id}' node is rejected.",
		429, 'QUEUE_FULL', data, true)
}

// validation_error — ValidationError(message, type, data). Тип по умолчанию VALIDATION_ERROR.
pub fn validation_error(message string, typ string, data map[string]Dyn) MoleculerError {
	return new_error('ValidationError', message, 422,
		if typ == '' { 'VALIDATION_ERROR' } else { typ }, data, false)
}

// validation_error_any — ValidationError с `data` ЛЮБОГО вида.
//
// Валидатор собирает список ошибок полей и кладёт его в `data` массивом
// (`references/moleculer/src/validator.js:38-70`), поэтому `validation_error`
// с картой тут не годится: `data` держится в `data_list`.
pub fn validation_error_list(message string, typ string, data []Dyn) MoleculerError {
	mut err := new_error('ValidationError', message, 422,
		if typ == '' { 'VALIDATION_ERROR' } else { typ }, map[string]Dyn{}, false)
	err.data_list = data
	err.data_is_list = true
	err.data_set = true
	return err
}

// max_call_level_error — MaxCallLevelError(data).
pub fn max_call_level_error(data map[string]Dyn) MoleculerError {
	level := js_field_str(data, 'level')
	node_id := js_field_str(data, 'nodeID')
	return new_error('MaxCallLevelError',
		"Request level is reached the limit (${level}) on '${node_id}' node.",
		500, 'MAX_CALL_LEVEL', data, false)
}

// service_schema_error — ServiceSchemaError(msg, data).
pub fn service_schema_error(message string, data map[string]Dyn) MoleculerError {
	return new_error('ServiceSchemaError', message, 500, 'SERVICE_SCHEMA_ERROR', data, false)
}

// broker_options_error — BrokerOptionsError(msg, data).
pub fn broker_options_error(message string, data map[string]Dyn) MoleculerError {
	return new_error('BrokerOptionsError', message, 500, 'BROKER_OPTIONS_ERROR', data, false)
}

// graceful_stop_timeout_error — GracefulStopTimeoutError(data).
// Если в data есть service — сообщение про конкретный сервис и data = {name, version}.
pub fn graceful_stop_timeout_error(data map[string]Dyn) MoleculerError {
	service := map_field(data, 'service')
	if service.len > 0 {
		name := str_field(service, 'name')
		// `version` переносится КАК ЕСТЬ: в эталоне это поле сервиса, а оно
		// бывает числом (`references/moleculer/src/errors.js:404-415`).
		mut payload := map[string]Dyn{}
		payload['name'] = Dyn(name)
		if v := service['version'] {
			payload['version'] = v
		}
		return new_error('GracefulStopTimeoutError',
			"Unable to stop '${name}' service gracefully.", 500, 'GRACEFUL_STOP_TIMEOUT', payload, false)
	}

	return new_error('GracefulStopTimeoutError',
		'Unable to stop ServiceBroker gracefully.', 500, 'GRACEFUL_STOP_TIMEOUT', map[string]Dyn{}, false)
}

// protocol_version_mismatch_error — ProtocolVersionMismatchError(data).
pub fn protocol_version_mismatch_error(data map[string]Dyn) MoleculerError {
	return new_error('ProtocolVersionMismatchError', 'Protocol version mismatch.',
		500, 'PROTOCOL_VERSION_MISMATCH', data, false)
}

// invalid_packet_data_error — InvalidPacketDataError(data).
pub fn invalid_packet_data_error(data map[string]Dyn) MoleculerError {
	return new_error('InvalidPacketDataError', 'Invalid packet data.',
		500, 'INVALID_PACKET_DATA', data, false)
}

// ---- восстановление ошибки после транспорта ----

// recreate_error — восстанавливает ошибку по имени JS-класса и полям.
// Возвращает none, если имя незнакомо (в JS в этом случае возвращается undefined).
pub fn recreate_error(plain MoleculerError) ?MoleculerError {
	match plain.name {
		'MoleculerError' {
			return moleculer_error(plain.message, plain.error_code, plain.typ, plain.data)
		}
		'MoleculerRetryableError' {
			return moleculer_retryable_error(plain.message, plain.error_code, plain.typ, plain.data)
		}
		'MoleculerServerError' {
			return moleculer_server_error(plain.message, plain.error_code, plain.typ, plain.data)
		}
		'MoleculerClientError' {
			return moleculer_client_error(plain.message, plain.error_code, plain.typ, plain.data)
		}
		'ValidationError' {
			return validation_error(plain.message, plain.typ, plain.data)
		}
		'ServiceNotFoundError' {
			return service_not_found_error(plain.data)
		}
		'ServiceNotAvailableError' {
			return service_not_available_error(plain.data)
		}
		'RequestTimeoutError' {
			return request_timeout_error(plain.data)
		}
		'RequestSkippedError' {
			return request_skipped_error(plain.data)
		}
		'RequestRejectedError' {
			return request_rejected_error(plain.data)
		}
		'QueueIsFullError' {
			return queue_is_full_error(plain.data)
		}
		'MaxCallLevelError' {
			return max_call_level_error(plain.data)
		}
		'GracefulStopTimeoutError' {
			return graceful_stop_timeout_error(plain.data)
		}
		'ProtocolVersionMismatchError' {
			return protocol_version_mismatch_error(plain.data)
		}
		'InvalidPacketDataError' {
			return invalid_packet_data_error(plain.data)
		}
		'ServiceSchemaError' {
			return service_schema_error(plain.message, plain.data)
		}
		'BrokerOptionsError' {
			return broker_options_error(plain.message, plain.data)
		}
		else {
			return none
		}
	}
}

// recreate_error_names — известно ли регенератору имя класса ошибки.
//
// Отдельная проверка нужна там, где решение принимается по имени, а не по
// результату: `MoleculerError` по умолчанию носит имя `MoleculerError`,
// поэтому `recreate_error` «узнаёт» и обычный `Error`, положенный в плоскую
// карту (`references/moleculer/src/errors.js:530-570`).
pub fn recreate_error_names(name string) bool {
	return name in ['MoleculerError', 'MoleculerRetryableError', 'MoleculerServerError',
		'MoleculerClientError', 'ValidationError', 'ServiceNotFoundError',
		'ServiceNotAvailableError', 'RequestTimeoutError', 'RequestSkippedError',
		'RequestRejectedError', 'QueueIsFullError', 'MaxCallLevelError',
		'GracefulStopTimeoutError', 'ProtocolVersionMismatchError',
		'InvalidPacketDataError', 'ServiceSchemaError', 'BrokerOptionsError']
}

// CustomRestorer — хук для восстановления собственных ошибок приложения.
pub type CustomRestorer = fn (plain MoleculerError, payload_sender string) ?MoleculerError

// Regenerator — восстанавливает ошибки, пришедшие по транспорту.
pub struct Regenerator {
pub mut:
	node_id         string
	custom_restorer ?CustomRestorer
}

// init — привязывает регенератор к брокеру (нужен nodeID для восстановления).
pub fn (mut r Regenerator) init(node_id string) {
	r.node_id = node_id
}

// restore — восстановление: кастомный хук → recreate_error → запасная ошибка,
// затем внешние поля и стек.
pub fn (r &Regenerator) restore(plain MoleculerError, payload_sender string) MoleculerError {
	mut err := r.restore_custom_error(plain, payload_sender) or {
		recreate_error(plain) or { r.create_default_error(plain) }
	}
	r.restore_external_fields(plain, mut err, payload_sender)
	r.restore_stack(plain, mut err)
	return err
}

// restore_custom_error — хук приложения; по умолчанию пуст (как в JS).
pub fn (r &Regenerator) restore_custom_error(plain MoleculerError, payload_sender string) ?MoleculerError {
	if restorer := r.custom_restorer {
		return restorer(plain, payload_sender)
	}
	return none
}

// extract_plain_error — готовит ошибку к отправке: подставляет nodeID брокера.
pub fn (r &Regenerator) extract_plain_error(plain MoleculerError) MoleculerError {
	mut out := plain
	if out.node_id == '' {
		out.node_id = r.node_id
	}
	return out
}

// extract_plain_error_map — `extractPlainError` из эталона: ПЛОСКИЙ объект
// ровно с теми ключами, что были у источника.
//
// В JS метод всегда возвращает все восемь полей, но значения берутся как
// есть (`references/moleculer/src/errors.js:559-570`), поэтому у обычного
// `Error` `code`/`type`/`data` остаются `undefined`. В V `MoleculerError`
// такого «отсутствующего» состояния не знает (у него `code = 500`,
// `retryable = false`), поэтому здесь карта собирается по наличию ключей:
// `JSON.stringify` выбрасывает `undefined`-свойства, и на проводе результат
// совпадает с эталонным.
pub fn (r &Regenerator) extract_plain_error_map(plain Dyn) map[string]Dyn {
	mut out := map[string]Dyn{}
	if plain is MoleculerError {
		out['name'] = Dyn(plain.name)
		out['message'] = Dyn(plain.message)
		out['nodeID'] = Dyn(if plain.node_id != '' { plain.node_id } else { r.node_id })
		if plain.error_code != 0 {
			out['code'] = Dyn(plain.error_code)
		}
		if plain.typ != '' {
			out['type'] = Dyn(plain.typ)
		}
		out['retryable'] = Dyn(plain.retryable)
		if plain.stack != '' {
			out['stack'] = Dyn(plain.stack)
		}
		if plain.data.len > 0 {
			out['data'] = Dyn(plain.data)
		}
		return out
	}
	m := as_map(plain)
	for key in ['name', 'message', 'code', 'type', 'retryable', 'stack', 'data'] {
		if val := m[key] {
			if val is Undef {
				continue
			}
			out[key] = val
		}
	}
	node_id := str_field(m, 'nodeID')
	out['nodeID'] = Dyn(if node_id != '' { node_id } else { r.node_id })
	return out
}

// create_default_error — запасная ошибка для незнакомого имени.
// В JS это `new Error(message)` с переносом полей, причём имя берётся из
// исходной ошибки (`err.name = plainError.name`), а не остаётся «Error».
pub fn (r &Regenerator) create_default_error(plain MoleculerError) MoleculerError {
	return MoleculerError{
		name:      plain.name
		message:   plain.message
		error_code: plain.error_code
		typ:       plain.typ
		data:      plain.data
		// `retryable` НЕ копируется: в JS `new Error()` этого поля не имеет,
		// а `_restoreExternalFields` выставит его отдельно, если нужно.
		stack:     plain.stack
	}
}

// restore_external_fields — возвращает retryable и nodeID (из ошибки или от отправителя).
pub fn (r &Regenerator) restore_external_fields(plain MoleculerError, mut err MoleculerError, payload_sender string) {
	err.retryable = plain.retryable
	err.node_id = if plain.node_id != '' { plain.node_id } else { payload_sender }
}

// restore_stack — переносит стек, если он пришёл по сети.
pub fn (r &Regenerator) restore_stack(plain MoleculerError, mut err MoleculerError) {
	if plain.stack != '' {
		err.stack = plain.stack
	}
}

// resolve_regenerator — принимает готовый Regenerator или создаёт новый.
pub fn resolve_regenerator(opt ?Regenerator) Regenerator {
	if r := opt {
		return r
	}
	return Regenerator{}
}
