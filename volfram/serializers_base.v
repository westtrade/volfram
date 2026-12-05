module volfram

// Порт `src/serializers/base.js` из MoleculerJS.
//
// Абстрактный сериализатор: держит брокера и опции, объявляет `serialize`/
// `deserialize` (их реализуют JSON/JSON-Extended/MsgPack/CBOR/Notepack) и
// реализует общую часть протокола — преобразование «пользовательских» полей
// пакета в транспортный вид и обратно.
//
// Отличия от оригинала, неизбежные в V:
//   * `Buffer` в V нет — `serialize` возвращает `[]u8`, `deserialize` принимает `[]u8`;
//   * `undefined`/`null` в V нет: отсутствие ключа в `map[string]Dyn` — это
//     `undefined`, а явный `null` представлен маркером `NullValue` (см. `null_value`);
//   * встроенный `json.encode`/`json.decode` в V 0.5.2 не работают с `Dyn`
//     (encode возвращает пустую строку, decode не принимает `Dyn`), поэтому
//     JSON.stringify/JSON.parse для `Dyn` реализованы здесь (`json_encode_any`/
//     `json_decode_any`); они же пригодятся порту `serializers/json.v`;
//   * абстрактные методы возвращают `IError(moleculer_error(...))` с сообщением
//     оригинала «Not implemented method!»;
//   * добавлены `to_any_packet`/`from_any_packet`: в JS сериализатор получает
//     уже «plain»-объект пакета, в V пакет — структура `Packet`.
//
// TODO(port): когда появится `serializers/json.v`, `json_encode_any`/
// `json_decode_any` можно перенести туда (сейчас они живут в базовом файле,
// чтобы не заводить четвёртый файл вне задания).

import math
import strings

// SerializerOpts — опции сериализатора. В JS это произвольный объект
// (`opts` у CBOR: useRecords/useTag259ForMaps; у JSON-Extended: customs).
pub type SerializerOpts = map[string]Dyn

// NullValue — маркер JSON-`null` внутри `Dyn`.
//
// В V нет `null`, а отличать «ключа нет» (`undefined`) от «значение null»
// обязательно: в протоколе Moleculer это разные `DATATYPE_UNDEFINED` (0) и
// `DATATYPE_NULL` (1). Маркер переносится сериализаторами как есть.
pub struct NullValue {}

// null_value — значение-маркер JSON-`null`.
pub fn null_value() Dyn {
	return Dyn(NullValue{})
}

// is_null — значение является маркером `null` (а не `undefined`).
pub fn is_null(v Dyn) bool {
	return v is NullValue
}

// Serializer — базовый сериализатор.
//
// `broker` хранится как `Dyn`: `ServiceBroker` ещё не портирован. После порта
// поле можно сузить до `&ServiceBroker`.
pub struct Serializer {
pub mut:
	broker Dyn
	opts   SerializerOpts
}

// new_serializer — конструктор `new Serializer(opts)`. В JS базовый
// конструктор опции игнорирует, но наследники их читают.
pub fn new_serializer(opts ?SerializerOpts) Serializer {
	mut o := SerializerOpts{}
	if v := opts {
		o = v.clone()
	}
	return Serializer{
		opts: o
	}
}

// init — инициализация сериализатора брокером (`serializer.init(broker)`).
pub fn (mut s Serializer) init(broker Dyn) {
	s.broker = broker
}

// serialize — объект → буфер. Абстрактный метод: наследники обязаны
// переопределить (в V — задать собственную реализацию, а не вызывать базовую).
pub fn (s &Serializer) serialize(obj map[string]Dyn, typ string) ![]u8 {
	_ = obj
	_ = typ
	return IError(moleculer_error('Not implemented method!', 500, 'NOT_IMPLEMENTED',
		map[string]Dyn{}))
}

// deserialize — буфер → объект. Абстрактный метод.
pub fn (s &Serializer) deserialize(buf []u8, typ string) !map[string]Dyn {
	_ = buf
	_ = typ
	return IError(moleculer_error('Not implemented method!', 500, 'NOT_IMPLEMENTED',
		map[string]Dyn{}))
}

// serialize_custom_fields — JSON.stringify «пользовательских» полей пакета
// (порт `serializeCustomFields`).
//
// Мутирует и возвращает ту же карту, как и оригинал.
pub fn (s &Serializer) serialize_custom_fields(typ string, mut obj map[string]Dyn) map[string]Dyn {
	match typ {
		packet_type_info {
			stringify_json_field(mut obj, 'services')
			stringify_json_field(mut obj, 'config')
			stringify_json_field(mut obj, 'metadata')
		}
		packet_type_event {
			s.convert_data_to_transport(mut obj, 'data', 'dataType')
			stringify_json_field(mut obj, 'meta')
		}
		packet_type_request {
			s.convert_data_to_transport(mut obj, 'params', 'paramsType')
			stringify_json_field(mut obj, 'meta')
		}
		packet_type_response {
			s.convert_data_to_transport(mut obj, 'data', 'dataType')
			stringify_json_field(mut obj, 'meta')
			stringify_json_field(mut obj, 'error')
		}
		packet_gossip_req {
			stringify_json_field(mut obj, 'online')
			stringify_json_field(mut obj, 'offline')
		}
		packet_gossip_res {
			stringify_json_field(mut obj, 'online')
			stringify_json_field(mut obj, 'offline')
		}
		else {}
	}
	return obj
}

// deserialize_custom_fields — JSON.parse «пользовательских» полей пакета
// (порт `deserializeCustomFields`).
//
// В отличие от `serialize_custom_fields`, может вернуть ошибку: `JSON.parse`
// в оригинале бросает исключение на битом JSON.
pub fn (s &Serializer) deserialize_custom_fields(typ string, mut obj map[string]Dyn) !map[string]Dyn {
	match typ {
		packet_type_info {
			parse_json_field(mut obj, 'services')!
			parse_json_field(mut obj, 'config')!
			parse_json_field(mut obj, 'metadata')!
		}
		packet_type_event {
			s.convert_data_from_transport(mut obj, 'data', 'dataType')!
			parse_json_field(mut obj, 'meta')!
		}
		packet_type_request {
			s.convert_data_from_transport(mut obj, 'params', 'paramsType')!
			parse_json_field(mut obj, 'meta')!
		}
		packet_type_response {
			s.convert_data_from_transport(mut obj, 'data', 'dataType')!
			parse_json_field(mut obj, 'meta')!
			parse_json_field(mut obj, 'error')!
		}
		packet_gossip_req {
			parse_json_field(mut obj, 'online')!
			parse_json_field(mut obj, 'offline')!
		}
		packet_gossip_res {
			parse_json_field(mut obj, 'online')!
			parse_json_field(mut obj, 'offline')!
		}
		else {}
	}
	return obj
}

// convert_data_to_transport — записывает тип поля и готовит значение к передаче
// (порт `convertDataToTransport`).
//
// undefined → `DATATYPE_UNDEFINED` (поле не трогаем), null → `DATATYPE_NULL`,
// `[]u8` → `DATATYPE_BUFFER` (как есть), остальное → `DATATYPE_JSON` +
// JSON-байты (`Buffer.from(JSON.stringify(v))` в оригинале).
pub fn (s &Serializer) convert_data_to_transport(mut obj map[string]Dyn, field string, field_type string) {
	if field !in obj {
		obj[field_type] = Dyn(datatype_undefined)
		return
	}
	v := obj[field] or { return }
	if is_null(v) {
		obj[field_type] = Dyn(datatype_null)
	} else if v is []u8 {
		obj[field_type] = Dyn(datatype_buffer)
	} else {
		obj[field_type] = Dyn(datatype_json)
		// В оригинале `Buffer.from(JSON.stringify(v))`: на проводе лежит
		// БАЙТОВАЯ строка, а не JSON-строка. В V `Buffer` — это `[]u8`
		// (см. шапку файла), а `json_encode_any` печатает `[]u8` как
		// `{"type":"Buffer",...}`. Если оставить здесь `string`, JSON- и
		// MsgPack-сериализаторы отправят узел-строку вместо бинарного поля,
		// и пакет разойдётся с JS-узлом на проводе.
		obj[field] = Dyn(json_encode_any(v).bytes())
	}
}

// convert_data_from_transport — читает тип поля и восстанавливает значение
// (порт `convertDataFromTransport`). В конце удаляет служебное поле типа.
pub fn (s &Serializer) convert_data_from_transport(mut obj map[string]Dyn, field string, field_type string) ! {
	ft := obj[field_type] or { Dyn(datatype_json) }
	typ := as_int(ft)
	match typ {
		datatype_undefined {
			obj.delete(field)
		}
		datatype_null {
			obj[field] = null_value()
		}
		datatype_buffer {
			v := obj[field] or { Dyn([]u8{}) }
			if v !is []u8 {
				// Аналог `Buffer.from(obj[field])`: строку превращаем в байты.
				obj[field] = Dyn(as_string(v).bytes())
			}
		}
		else {
			// `JSON.parse(obj[field])`: в JS поле приходит Buffer'ом, и
			// `JSON.parse` сам приводит его к строке. В V байты разворачиваем
			// явно, строку (пакет мог прийти от чужого кодировщика) оставляем.
			mut raw := ''
			if vv := obj[field] {
				if vv is []u8 {
					raw = vv.bytestr()
				} else {
					raw = as_string(vv)
				}
			}
			// ВАЖНО: `!` вместо `or { return err }` — в V 0.5.2 перевыброс
			// ошибки через `or { return err }` теряется в функциях, отдающих
			// `Dyn`/`!Dyn` (см. `json_decode_any`).
			parsed := json_decode_any(raw)!
			obj[field] = parsed
		}
	}
	obj.delete(field_type)
}

// stringify_json_field — JSON.stringify поля, если оно есть (и не null).
fn stringify_json_field(mut obj map[string]Dyn, field string) {
	if field !in obj {
		return
	}
	v := obj[field] or { return }
	if is_null(v) {
		return
	}
	obj[field] = Dyn(json_encode_any(v))
}

// parse_json_field — JSON.parse поля, если оно есть и является строкой.
// Нестроковое значение оставляем как есть: конкретный сериализатор мог уже
// отдать готовую структуру (например, MsgPack).
fn parse_json_field(mut obj map[string]Dyn, field string) ! {
	if field !in obj {
		return
	}
	v := obj[field] or { return }
	if v is string {
		parsed := json_decode_any(v)!
		obj[field] = parsed
	}
}

// ── Packet ⇄ map[string]Dyn ────────────────────────────────────────────────

// to_any_packet — `Packet` → plain-объект пакета (как его видит JS-сериализатор).
//
// Ключи — имена полей протокола (`type`, `target`, `payload`), а не V-полей
// (`typ`), потому что карта уходит на провод и читается `from_any_packet`.
pub fn to_any_packet(p &Packet) map[string]Dyn {
	mut out := map[string]Dyn{}
	out['type'] = Dyn(p.typ)
	out['target'] = Dyn(p.target)
	payload := p.payload
	if payload is map[string]Dyn {
		out['payload'] = Dyn(payload.clone())
	} else {
		out['payload'] = payload
	}
	return out
}

// from_any_packet — plain-объект пакета → `Packet`.
//
// Отсутствующий `type` даёт `'???'` (как `new Packet()` в JS), отсутствующий
// `payload` — пустую карту.
pub fn from_any_packet(m map[string]Dyn) Packet {
	typ := as_string(m['type'] or { Dyn('') })
	target := as_string(m['target'] or { Dyn('') })
	mut p := new_packet(typ, target)
	if 'payload' in m {
		p.payload = m['payload'] or { Dyn(map[string]Dyn{}) }
	}
	return p
}

// ── JSON-кодек для Dyn ─────────────────────────────────────────────────────
//
// V 0.5.2 `json.encode`/`json.decode` не поддерживают `Dyn`:
//   json.encode(Dyn(5))                       → ''
//   json.decode(map[string]Dyn, '{"a":5}')    → ошибка
// Поэтому нужен собственный кодек. Поддерживаются: string, bool, int, i64,
// f64, map[string]Dyn, []Dyn, []u8 (как Node Buffer), NullValue.

const json_hex_digits = '0123456789abcdef'

// json_encode_any — JSON.stringify для `Dyn`.
//
// Порядок ключей объектов сортируется (карты V неупорядочены) — это делает
// результат детерминированным; для JSON-совместимости порядок не важен.
pub fn json_encode_any(v Dyn) string {
	if v is string {
		return json_quote(v)
	}
	if v is bool {
		return if v { 'true' } else { 'false' }
	}
	if v is int {
		return v.str()
	}
	if v is i64 {
		return v.str()
	}
	if v is f64 {
		if math.is_nan(v) || math.is_inf(v, 0) {
			return 'null'
		}
		return v.str()
	}
	if v is NullValue {
		return 'null'
	}
	if v is []u8 {
		// Node: JSON.stringify(Buffer.from([1,2])) → {"type":"Buffer","data":[1,2]}
		mut out := strings.Builder{}
		out.write_string('{"type":"Buffer","data":[')
		for i, b in v {
			if i > 0 {
				out.write_u8(`,`)
			}
			out.write_string(b.str())
		}
		out.write_string(']}')
		return out.str()
	}
	if v is map[string]Dyn {
		mut keys := v.keys()
		keys.sort()
		mut out := strings.Builder{}
		out.write_u8(`{`)
		mut n := 0
		for key in keys {
			value := v[key] or { null_value() }
			// `JSON.stringify` выбрасывает свойства со значением `undefined`
			// (у `null` печатает `null`). От этого зависит вид пакета:
			// `getLocalNodeInfo()` кладёт в описание сервиса `version` и
			// `dependencies` как `undefined`, и в эталонном JSON их нет.
			if value is Undef {
				continue
			}
			if n > 0 {
				out.write_u8(`,`)
			}
			n++
			out.write_string(json_quote(key))
			out.write_u8(`:`)
			out.write_string(json_encode_any(value))
		}
		out.write_u8(`}`)
		return out.str()
	}
	if v is []Dyn {
		return json_encode_list(v)
	}
	// Типизированные срезы. Без этих веток `Dyn([]string)` уходил в fallback
	// ниже и печатался как `"Dyn(['jsmath'])"` — так `groups` в пакете события
	// приезжал в JS строкой, и обработчик события падал.
	if v is []string {
		mut items := []Dyn{}
		for item in v {
			items << Dyn(item)
		}
		return json_encode_list(items)
	}
	if v is []int {
		mut items := []Dyn{}
		for item in v {
			items << Dyn(item)
		}
		return json_encode_list(items)
	}
	if v is []i64 {
		mut items := []Dyn{}
		for item in v {
			items << Dyn(item)
		}
		return json_encode_list(items)
	}
	if v is []f64 {
		mut items := []Dyn{}
		for item in v {
			items << Dyn(item)
		}
		return json_encode_list(items)
	}
	if v is []bool {
		mut items := []Dyn{}
		for item in v {
			items << Dyn(item)
		}
		return json_encode_list(items)
	}
	if v is MoleculerError {
		return json_encode_any(Dyn(error_to_plain_map(v)))
	}
	// Неизвестный тип: строковое представление — как fallback.
	return json_quote('${v}')
}

// json_encode_list — JSON-массив из элементов `Dyn`.
fn json_encode_list(items []Dyn) string {
	mut out := strings.Builder{}
	out.write_u8(`[`)
	for i, item in items {
		if i > 0 {
			out.write_u8(`,`)
		}
		// В массиве `JSON.stringify` печатает `undefined` как `null`
		// (свойство он выбрасывает, элемент массива — нет).
		if item is Undef {
			out.write_string('null')
			continue
		}
		out.write_string(json_encode_any(item))
	}
	out.write_u8(`]`)
	return out.str()
}

// json_decode_any — JSON.parse для `Dyn`.
//
// Бросает ошибку на битом JSON (аналог исключения `JSON.parse`).
pub fn json_decode_any(text string) !Dyn {
	mut sc := JSONScanner{
		s: text
	}
	sc.skip_ws()
	// ВАЖНО: `!` (не `or { return err }`): в V 0.5.2 перевыброс ошибки из
	// функции с возвратом `Dyn` через `or { return err }` молча теряется и
	// наружу уходит нулевой `Dyn` вместо ошибки.
	value := sc.parse_value(0)!
	sc.skip_ws()
	if sc.i != sc.s.len {
		return error('Unexpected token at position ${sc.i}')
	}
	return value
}

// error_to_plain_map — поля MoleculerError в виде карты для JSON.
// Соответствует перечислимым полям JS-ошибки (name/message/code/type/…).
fn error_to_plain_map(e MoleculerError) map[string]Dyn {
	mut m := map[string]Dyn{}
	m['name'] = Dyn(e.name)
	m['message'] = Dyn(e.message)
	m['code'] = Dyn(e.error_code)
	m['type'] = Dyn(e.typ)
	m['data'] = Dyn(e.data)
	m['retryable'] = Dyn(e.retryable)
	if e.node_id != '' {
		m['nodeID'] = Dyn(e.node_id)
	}
	if e.stack != '' {
		m['stack'] = Dyn(e.stack)
	}
	return m
}

// json_quote — строка в двойных кавычках с JSON-экранированием.
fn json_quote(s string) string {
	mut out := strings.Builder{}
	out.write_u8(`"`)
	for ch in s.bytes() {
		match ch {
			`"` {
				out.write_string('\\"')
			}
			`\\` {
				out.write_string('\\\\')
			}
			`\n` {
				out.write_string('\\n')
			}
			`\r` {
				out.write_string('\\r')
			}
			`\t` {
				out.write_string('\\t')
			}
			`\x08` {
				out.write_string('\\b')
			}
			`\x0c` {
				out.write_string('\\f')
			}
			else {
				if int(ch) < 32 {
					out.write_string('\\u00')
					out.write_u8(json_hex_digits[int(ch) >> 4])
					out.write_u8(json_hex_digits[int(ch) & 0x0f])
				} else {
					out.write_u8(ch)
				}
			}
		}
	}
	out.write_u8(`"`)
	return out.str()
}

// JSONScanner — рекурсивный разборщик JSON в `Dyn`.
struct JSONScanner {
mut:
	s string
	i int
}

// peek — текущий символ без сдвига.
fn (sc &JSONScanner) peek() ?u8 {
	if sc.i >= sc.s.len {
		return none
	}
	return sc.s[sc.i]
}

// skip_ws — пропустить пробельные символы.
fn (mut sc JSONScanner) skip_ws() {
	for sc.i < sc.s.len {
		ch := sc.s[sc.i]
		if ch == ` ` || ch == `\t` || ch == `\n` || ch == `\r` {
			sc.i++
		} else {
			break
		}
	}
}

// parse_value — разобрать значение; `depth` ограничивает вложенность.
fn (mut sc JSONScanner) parse_value(depth int) !Dyn {
	if depth > 64 {
		return error('JSON nesting is too deep')
	}
	ch := sc.peek() or { return error('Unexpected end of JSON input') }
	match ch {
		`{` {
			return sc.parse_object(depth)!
		}
		`[` {
			return sc.parse_array(depth)!
		}
		`"` {
			return Dyn(sc.parse_string()!)
		}
		`t` {
			sc.expect_word('true')!
			return Dyn(true)
		}
		`f` {
			sc.expect_word('false')!
			return Dyn(false)
		}
		`n` {
			sc.expect_word('null')!
			return null_value()
		}
		else {
			return sc.parse_number()!
		}
	}
}

// parse_object — `{ "key": value, … }`.
fn (mut sc JSONScanner) parse_object(depth int) !Dyn {
	sc.i++ // {
	sc.skip_ws()
	mut m := map[string]Dyn{}
	if ch := sc.peek() {
		if ch == `}` {
			sc.i++
			return Dyn(m)
		}
	}
	for {
		sc.skip_ws()
		key := sc.parse_string()!
		sc.skip_ws()
		if ch := sc.peek() {
			if ch != `:` {
				return error('Expected ":" at position ${sc.i}')
			}
			sc.i++
		} else {
			return error('Unexpected end of JSON input')
		}
		sc.skip_ws()
		value := sc.parse_value(depth + 1)!
		m[key] = value
		sc.skip_ws()
		ch := sc.peek() or { return error('Unexpected end of JSON input') }
		if ch == `,` {
			sc.i++
			continue
		}
		if ch == `}` {
			sc.i++
			return Dyn(m)
		}
		return error('Expected "," or "}" at position ${sc.i}')
	}
}

// parse_array — `[ value, … ]`.
fn (mut sc JSONScanner) parse_array(depth int) !Dyn {
	sc.i++ // [
	sc.skip_ws()
	mut arr := []Dyn{}
	if ch := sc.peek() {
		if ch == `]` {
			sc.i++
			return Dyn(arr)
		}
	}
	for {
		sc.skip_ws()
		value := sc.parse_value(depth + 1)!
		arr << value
		sc.skip_ws()
		ch := sc.peek() or { return error('Unexpected end of JSON input') }
		if ch == `,` {
			sc.i++
			continue
		}
		if ch == `]` {
			sc.i++
			return Dyn(arr)
		}
		return error('Expected "," or "]" at position ${sc.i}')
	}
}

// parse_string — строка в кавычках с escape-последовательностями.
fn (mut sc JSONScanner) parse_string() !string {
	ch := sc.peek() or { return error('Unexpected end of JSON input') }
	if ch != `"` {
		return error('Expected string at position ${sc.i}')
	}
	sc.i++
	mut out := strings.Builder{}
	for sc.i < sc.s.len {
		c := sc.s[sc.i]
		sc.i++
		if c == `"` {
			return out.str()
		}
		if c != `\\` {
			out.write_u8(c)
			continue
		}
		if sc.i >= sc.s.len {
			return error('Unterminated string')
		}
		esc := sc.s[sc.i]
		sc.i++
		match esc {
			`"` {
				out.write_u8(`"`)
			}
			`\\` {
				out.write_u8(`\\`)
			}
			`/` {
				out.write_u8(`/`)
			}
			`b` {
				out.write_u8(`\x08`)
			}
			`f` {
				out.write_u8(`\x0c`)
			}
			`n` {
				out.write_u8(`\n`)
			}
			`r` {
				out.write_u8(`\r`)
			}
			`t` {
				out.write_u8(`\t`)
			}
			`u` {
				mut code := sc.parse_hex4()!
				// Суррогатная пара: \uD83D\uDE00.
				if code >= 0xD800 && code <= 0xDBFF && sc.i + 1 < sc.s.len
					&& sc.s[sc.i] == `\\` && sc.s[sc.i + 1] == `u` {
					sc.i += 2
					low := sc.parse_hex4()!
					if low >= 0xDC00 && low <= 0xDFFF {
						code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
					}
				}
				out.write_string(rune(code).str())
			}
			else {
				return error('Invalid escape character at position ${sc.i - 1}')
			}
		}
	}
	return error('Unterminated string')
}

// parse_hex4 — четыре hex-цифры после `\u`.
fn (mut sc JSONScanner) parse_hex4() !int {
	if sc.i + 4 > sc.s.len {
		return error('Invalid unicode escape at position ${sc.i}')
	}
	mut code := 0
	for _ in 0 .. 4 {
		ch := sc.s[sc.i]
		sc.i++
		d := match ch {
			`0`..`9` {
				int(ch - `0`)
			}
			`a`..`f` {
				int(ch - `a`) + 10
			}
			`A`..`F` {
				int(ch - `A`) + 10
			}
			else {
				return error('Invalid unicode escape at position ${sc.i - 1}')
			}
		}
		code = code * 16 + d
	}
	return code
}

// expect_word — ожидаемое ключевое слово (`true`/`false`/`null`).
fn (mut sc JSONScanner) expect_word(word string) ! {
	if sc.i + word.len > sc.s.len {
		return error('Unexpected end of JSON input')
	}
	if sc.s[sc.i..sc.i + word.len] != word {
		return error('Unexpected token at position ${sc.i}')
	}
	sc.i += word.len
}

// parse_number — число: целое, если нет `.`/`e`/`E`, иначе f64.
fn (mut sc JSONScanner) parse_number() !Dyn {
	start := sc.i
	mut is_float := false
	for sc.i < sc.s.len {
		ch := sc.s[sc.i]
		if ch == `-` || ch == `+` || (ch >= `0` && ch <= `9`) {
			sc.i++
		} else if ch == `.` || ch == `e` || ch == `E` {
			is_float = true
			sc.i++
		} else {
			break
		}
	}
	if sc.i == start {
		return error('Unexpected token at position ${start}')
	}
	txt := sc.s[start..sc.i]
	if is_float {
		return Dyn(txt.f64())
	}
	// В V 0.5.2 `string.int()` не возвращает Option: невалидная строка даёт 0,
	// а ПЕРЕПОЛНЕНИЕ насыщает до 2147483647 вместо ошибки. JSON-числа больше
	// 2^31 встречаются в реальных данных (метки времени в мс, хеши, размер
	// кольца шардинга), поэтому сначала пробуем i64.
	if txt == '' || txt == '-' || txt == '+' {
		return error('Invalid number: ${txt}')
	}
	v64 := txt.i64()
	if v64 > i64(max_i32) || v64 < i64(min_i32) {
		return Dyn(v64)
	}
	return Dyn(int(v64))
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &Serializer) str() string {
	return 'Serializer'
}
