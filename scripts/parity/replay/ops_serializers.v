// Резолверы дифференциального проигрывателя для `serializers/*` и
// `validators/*` — порт MoleculerJS 0.15.2 (`src/serializers`, `src/validators`).
//
// Перевод значений между пакетом и проводом:
//   * байты в пакете — `[]u8`; на проводе это `JsBuffer`, у которого поле `b`
//     содержит ТЕКСТ base64 (так его готовит `js_decode` в wire.v);
//   * `Date` в пакете — `time.Time`, на проводе — `JsDate` с ISO-строкой;
//   * `BigInt` в пакете — `JsonExtBigInt`, на проводе — `JsSpecial`.
//
// Один `match` обслуживает все модули группы: диспетчеризация по модулю идёт в
// сгенерированном impl_registry.v, а имена операций внутри группы уникальны.
module main

import encoding.base64
import math
import time
import volfram

const group_serializers_mods = ['serializers/base.js', 'serializers/index.js', 'serializers/json.js', 'serializers/json-extended.js', 'serializers/cbor.js', 'serializers/msgpack.js', 'serializers/notepack.js', 'validators/base.js', 'validators/fastest.js', 'validators/index.js']

// ser_bytes — аргумент провода → байты (`Buffer` в JS).
fn ser_bytes(v volfram.Dyn) []u8 {
	if v is JsBuffer {
		// `b` — текст base64, настоящие байты получаются обратным декодированием.
		return base64.decode(v.b.bytestr())
	}
	if v is []u8 {
		return v
	}
	if v is string {
		return v.bytes()
	}
	return []u8{}
}

// ser_wire_bytes — байты пакета → значение провода.
fn ser_wire_bytes(b []u8) JsBuffer {
	return JsBuffer{
		b: base64.encode(b).bytes()
	}
}

// ser_iso — `time.Time` → ISO-8601 с миллисекундами (`Date.toISOString()`).
fn ser_iso(t time.Time) string {
	return '${t.year}-${ser_pad2(t.month)}-${ser_pad2(t.day)}T${ser_pad2(t.hour)}:${ser_pad2(t.minute)}:${ser_pad2(t.second)}.${ser_pad3(t.nanosecond / 1_000_000)}Z'
}

fn ser_pad2(n int) string {
	return if n < 10 { '0${n}' } else { '${n}' }
}

fn ser_pad3(n int) string {
	if n < 10 {
		return '00${n}'
	}
	if n < 100 {
		return '0${n}'
	}
	return '${n}'
}

// ser_time — ISO-строка провода → `time.Time`.
fn ser_time(s string) time.Time {
	return time.parse_iso8601(s) or { time.unix(0) }
}

// ser_obj — аргумент провода → карта пакета.
fn ser_obj(v volfram.Dyn) map[string]volfram.Dyn {
	converted := ser_pkg(v)
	if converted is map[string]volfram.Dyn {
		return converted
	}
	return map[string]volfram.Dyn{}
}

// ser_obj_ext — карта аргумента для `json-extended` (см. `ser_pkg_ext`).
fn ser_obj_ext(v volfram.Dyn) map[string]volfram.Dyn {
	converted := ser_pkg_ext(v)
	if converted is map[string]volfram.Dyn {
		return converted
	}
	return map[string]volfram.Dyn{}
}

// ser_pkg — значение провода → значение пакета.
// ser_dyn_f64 — нечисловое `f64` в `Dyn` (NaN, ±Infinity).
//
// ГРАБЛЯ V 0.5.2: `return Dyn(f64(...))` из функции теряет индекс типа
// интерфейса — наружу приходит значение, у которого `is f64` ложно, а
// `str()` печатает `unknown interface value` (и `json_encode_any` уходит в
// строковый fallback). Проверено и на `int`/`string`: прямой возврат
// `Dyn(примитив)` негоден. Упаковка через элемент массива сохраняет тип.
fn ser_dyn_f64(x f64) volfram.Dyn {
	mut box := []volfram.Dyn{}
	box << x
	return box[0]
}

fn ser_pkg(v volfram.Dyn) volfram.Dyn {
	if v is JsBuffer {
		// `b` — текст base64; пакету нужны настоящие байты.
		return base64.decode(v.b.bytestr())
	}
	if v is JsDate {
		return ser_dyn_time(ser_time(v.s))
	}
	if v is JsSpecial {
		if v.kind == 'bigint' {
			return ser_dyn_bigint(v.s)
		}
		// `NaN`/`Infinity`/`-Infinity` — это числа, а не отдельный класс:
		// пакетный `json_encode_any` печатает нечисловые `f64` как `null`
		// (`JSON.stringify(NaN)` → `"null"`). Маркер провода, отданный как
		// есть, уходил в fallback и печатался строкой `Dyn(JsSpecial{...})`.
		match v.s {
			'NaN' { return ser_dyn_f64(math.nan()) }
			'Infinity' { return ser_dyn_f64(math.inf(1)) }
			'-Infinity' { return ser_dyn_f64(math.inf(-1)) }
			else { return v }
		}
	}
	if v is map[string]volfram.Dyn {
		mut out := map[string]volfram.Dyn{}
		for k, item in v {
			out[k] = ser_pkg(item)
		}
		// Без явного `Dyn(out)`: cgen для каста карты в интерфейс внутри
		// ветки смарткаста печатает неполный инициализатор (`invalid
		// initializer`), а неявное преобразование по типу возврата работает.
		return out
	}
	if v is []volfram.Dyn {
		mut out := []volfram.Dyn{cap: v.len}
		for item in v {
			out << ser_pkg(item)
		}
		// Без явного `Dyn(out)`: cgen для каста карты в интерфейс внутри
		// ветки смарткаста печатает неполный инициализатор (`invalid
		// initializer`), а неявное преобразование по типу возврата работает.
		return out
	}
	return v
}

// ser_pkg_ext — как `ser_pkg`, но с типами, которые различает json-extended.
//
// Провод кодирует `Map`/`Set`/`RegExp` своими маркерами, а разбор в
// `wire.v` вынужден раскладывать их в обычные карты/массивы (так их читают
// все остальные резолверы). Для `json-extended` разницу надо вернуть:
// `Map` узнаётся по маркеру порядка `__order` (в JS `Map` — это `Map`, а не
// объект), `Set` приходит уже маркером `JsonExtSet`, регулярка — `JsRegExp`.
fn ser_pkg_ext(v volfram.Dyn) volfram.Dyn {
	if v is JsRegExp {
		body := v.s
		pipe := body.index_u8(`|`)
		if pipe >= 0 {
			return volfram.Dyn(volfram.JsonExtRegExp{
				flags:  body[..pipe]
				source: body[pipe + 1..]
			})
		}
		return volfram.Dyn(volfram.JsonExtRegExp{
			source: body
		})
	}
	if v is volfram.JsonExtSet {
		// `Set` остаётся маркером (иначе `replacer` увидит массив и не
		// выдаст `[[ST]]`), но элементы переводятся в типы пакета: внутри
		// лежат `JsSpecial`/`JsDate`, а `[[BI]]`/`[[DT]]` пишет уже
		// `replacer` по `JsonExtBigInt`/`time.Time`.
		mut items := []volfram.Dyn{cap: v.items.len}
		for item in v.items {
			items << ser_pkg_ext(item)
		}
		return volfram.Dyn(volfram.JsonExtSet{
			items: items
		})
	}
	if v is map[string]volfram.Dyn {
		is_js_map := '__order' in v
		mut out := map[string]volfram.Dyn{}
		for k, item in v {
			// `__omitted` — служебный маркер провода (в снимке поле не
			// передано); `JSON.stringify` такие свойства просто выбрасывает.
			if k == '__omitted' || k == '__order' {
				continue
			}
			out[k] = ser_pkg_ext(item)
		}
		if is_js_map {
			return volfram.Dyn(volfram.JsonExtMap{
				entries: out
			})
		}
		return out
	}
	if v is []volfram.Dyn {
		mut out := []volfram.Dyn{cap: v.len}
		for item in v {
			out << ser_pkg_ext(item)
		}
		return out
	}
	return ser_pkg(v)
}

// ser_to_wire — значение пакета → значение провода (для сравнения в main.v).
// ser_dyn_map — карта как значение интерфейса.
//
// Прямой каст `volfram.Dyn(m)` внутри резолвера в V 0.5.2 генерирует
// неполный инициализатор интерфейса (`invalid initializer`); через функцию
// с конкретным типом параметра cgen печатает корректный код.
fn ser_dyn_map(m map[string]volfram.Dyn) volfram.Dyn {
	return m
}

// ser_dyn_bigint — `BigInt` как значение интерфейса (см. комментарий выше).
fn ser_dyn_bigint(s string) volfram.Dyn {
	return volfram.JsonExtBigInt{
		s: s
	}
}

// ser_dyn_time — `Date` как значение интерфейса (см. комментарий выше).
fn ser_dyn_time(t time.Time) volfram.Dyn {
	return t
}

// ser_dyn_bool — `bool` как значение интерфейса (см. комментарий выше).
fn ser_dyn_bool(b bool) volfram.Dyn {
	return b
}

fn ser_to_wire(v volfram.Dyn) volfram.Dyn {
	if v is []u8 {
		return ser_wire_bytes(v)
	}
	if v is time.Time {
		return JsDate{
			s: ser_iso(v)
		}
	}
	if v is volfram.JsonExtBigInt {
		return JsSpecial{
			kind: 'bigint'
			s:    v.s
		}
	}
	// `JsonExtRegExp` — маркер порта для JS-регулярки; на проводе это
	// `{t:"regexp", s:"flags|source"}`.
	if v is volfram.JsonExtRegExp {
		return JsRegExp{
			s: '${v.flags}|${v.source}'
		}
	}
	// `JsonExtMap`/`JsonExtSet` — внутренние маркеры порта для JS-`Map`/`Set`.
	// На проводе они обязаны стать обычной картой/массивом: в захвате `Map`
	// и `Set` кодируются как `{t:"map"}`/`{t:"set"}`, а `js_decode` разворачивает
	// их в те же карту и массив.
	if v is volfram.JsonExtMap {
		mut out := map[string]volfram.Dyn{}
		for k, item in v.entries {
			out[k] = ser_to_wire(item)
		}
		return out
	}
	if v is volfram.JsonExtSet {
		mut out := []volfram.Dyn{cap: v.items.len}
		for item in v.items {
			out << ser_to_wire(item)
		}
		return out
	}
	if v is map[string]volfram.Dyn {
		mut out := map[string]volfram.Dyn{}
		for k, item in v {
			out[k] = ser_to_wire(item)
		}
		// Без явного `Dyn(out)`: cgen для каста карты в интерфейс внутри
		// ветки смарткаста печатает неполный инициализатор (`invalid
		// initializer`), а неявное преобразование по типу возврата работает.
		return out
	}
	if v is []volfram.Dyn {
		mut out := []volfram.Dyn{cap: v.len}
		for item in v {
			out << ser_to_wire(item)
		}
		// Без явного `Dyn(out)`: cgen для каста карты в интерфейс внутри
		// ветки смарткаста печатает неполный инициализатор (`invalid
		// initializer`), а неявное преобразование по типу возврата работает.
		return out
	}
	return v
}

// ser_custom_fields — результат `*CustomFields` с поправкой на `meta`.
//
// В JS строка `obj.meta = JSON.stringify(obj.meta)` в `serializeCustomFields`
// выполняется безусловно, поэтому для отсутствующего `meta` ключ существует
// со значением `undefined`. В V `undefined` не представим и пакет ключ не
// создаёт, поэтому маркер `Undef{}` (см. wire.v) доводит канон до эталона.
// На стороне `deserialize` такой поправки нет: там `JSON.parse` вызывается
// только для существующего `meta`.
fn ser_custom_fields(typ string, out map[string]volfram.Dyn, ensure_meta bool) volfram.Dyn {
	mut res := map[string]volfram.Dyn{}
	for k, val in out {
		res[k] = val
	}
	if ensure_meta && typ in ['EVENT', 'REQ', 'RES'] && 'meta' !in res {
		res['meta'] = volfram.Dyn(Undef{})
	}
	return ser_to_wire(res)
}

// op_serializers — реализация операции из `serializers/*` или `validators/*`.
fn op_serializers(op string, args []volfram.Dyn, self volfram.Dyn) !volfram.Dyn {
	_ = self
	// `middleware()` вызывается без аргументов, хотя ветка его обслуживает.
	if args.len == 0 && op !in ['BaseValidator#middleware', 'Base#middleware'] {
		return Undef{}
	}
	a0 := arg(args, 0)
	// Сырой интерфейс: внутри `if a0 is X` переменная сужается до X, и
	// передать её в функцию с параметром Dyn cgen не умеет.
	a0_dyn := arg(args, 0)
	match op {
		// --- serializers/base.js и serializers/index.js: базовый сериализатор
// impl: serializers/base.js|Serializer#init
// impl: serializers/index.js|Base#init
		'Serializer#init', 'Base#init' {
			mut s := volfram.new_serializer(none)
			s.init(a0)
			return Undef{}
		}
// impl: serializers/base.js|Serializer#serializeCustomFields
// impl: serializers/index.js|Base#serializeCustomFields
		'Serializer#serializeCustomFields', 'Base#serializeCustomFields' {
			typ := str_of(a0)
			mut obj := ser_obj(arg(args, 1))
			s := volfram.new_serializer(none)
			out := s.serialize_custom_fields(typ, mut obj)
			return ser_custom_fields(typ, out, true)
		}
// impl: serializers/base.js|Serializer#deserializeCustomFields
// impl: serializers/index.js|Base#deserializeCustomFields
		'Serializer#deserializeCustomFields', 'Base#deserializeCustomFields' {
			typ := str_of(a0)
			mut obj := ser_obj(arg(args, 1))
			s := volfram.new_serializer(none)
			out := s.deserialize_custom_fields(typ, mut obj)!
			return ser_custom_fields(typ, out, false)
		}
// impl: serializers/base.js|Serializer#convertDataToTransport
// impl: serializers/index.js|Base#convertDataToTransport
		'Serializer#convertDataToTransport', 'Base#convertDataToTransport' {
			// JS возвращает undefined, а мутацию `obj` запись не сохраняет,
			// поэтому проверяется только факт отсутствия исключения.
			mut obj := ser_obj(a0)
			field := str_of(arg(args, 1))
			field_type := str_of(arg(args, 2))
			s := volfram.new_serializer(none)
			s.convert_data_to_transport(mut obj, field, field_type)
			return Undef{}
		}
// impl: serializers/base.js|Serializer#convertDataFromTransport
// impl: serializers/index.js|Base#convertDataFromTransport
		'Serializer#convertDataFromTransport', 'Base#convertDataFromTransport' {
			mut obj := ser_obj(a0)
			field := str_of(arg(args, 1))
			field_type := str_of(arg(args, 2))
			s := volfram.new_serializer(none)
			s.convert_data_from_transport(mut obj, field, field_type)!
			return Undef{}
		}
		// --- serializers/json.js и serializers/index.js: JSON
// impl: serializers/json.js|JSONSerializer#serialize
// impl: serializers/index.js|JSON#serialize
		'JSONSerializer#serialize', 'JSON#serialize' {
			typ := str_of(arg(args, 1))
			s := volfram.new_json_serializer()
			return ser_wire_bytes(s.serialize(ser_obj(a0), typ)!)
		}
// impl: serializers/json.js|JSONSerializer#deserialize
// impl: serializers/index.js|JSON#deserialize
		'JSONSerializer#deserialize', 'JSON#deserialize' {
			typ := str_of(arg(args, 1))
			s := volfram.new_json_serializer()
			m := s.deserialize(ser_bytes(a0), typ)!
			// `volfram.Dyn(m)` для карты здесь cgen печатает без `_typ`
			// (`invalid initializer`), поэтому конвертация — в отдельной
			// функции с конкретным типом параметра.
			return ser_to_wire(ser_dyn_map(m))
		}
		// --- serializers/json-extended.js
// impl: serializers/json-extended.js|JSONExtSerializer#replacer
		'JSONExtSerializer#replacer' {
			key := str_of(arg(args, 1))
			mut value := arg(args, 2)
			// В JS replacer получает контейнер и ключ и берёт `obj[key]`;
			// для ключа "" такого значения нет, поэтому берём аргумент.
			if a0 is map[string]volfram.Dyn {
				value = a0[key] or { arg(args, 2) }
			} else if a0 is []volfram.Dyn && key.len > 0 && key[0] >= `0` && key[0] <= `9` {
				// Родитель может быть массивом: тогда `key` — индекс.
				idx := key.int()
				if idx >= 0 && idx < a0.len {
					value = a0[idx]
				}
			}
			s := volfram.new_json_ext_serializer(none)
			return ser_to_wire(s.replacer(ser_pkg_ext(value), key))
		}
// impl: serializers/json-extended.js|JSONExtSerializer#reviver
		'JSONExtSerializer#reviver' {
			s := volfram.new_json_ext_serializer(none)
			// Прямой вызов `reviver` разворачивает одно значение; обход дерева
			// делает `JSON.parse`, то есть `decode_value`.
			return ser_to_wire(s.reviver(ser_pkg_ext(arg(args, 1))))
		}
// impl: serializers/json-extended.js|JSONExtSerializer#serialize
		'JSONExtSerializer#serialize' {
			typ := str_of(arg(args, 1))
			s := volfram.new_json_ext_serializer(none)
			// `JSON.stringify` принимает и массив: в пакете `serialize` ждёт
			// карту, поэтому массив кодируется тем же обходом напрямую.
			if a0 is []volfram.Dyn {
				// `ser_pkg(a0)` внутри ветки смарткаста cgen печатает с
				// конкретным типом вместо интерфейса (`incompatible type for
				// argument 1 of 'ser_pkg'`), поэтому передаётся сырой Dyn.
				return ser_wire_bytes(volfram.json_encode_any(s.encode_value(ser_pkg_ext(a0_dyn), '')).bytes())
			}
			return ser_wire_bytes(s.serialize(ser_obj_ext(a0), typ)!)
		}
// impl: serializers/json-extended.js|JSONExtSerializer#deserialize
		'JSONExtSerializer#deserialize' {
			typ := str_of(arg(args, 1))
			s := volfram.new_json_ext_serializer(none)
			text := ser_bytes(a0).bytestr()
			// `JSON.parse` может вернуть и массив — пакетный `deserialize`
			// типизирован картой, поэтому массив разбираем тем же reviver'ом.
			if text.trim_space().starts_with('[') {
				return ser_to_wire(s.decode_value(volfram.json_decode_any(text)!))
			}
			m := s.deserialize(ser_bytes(a0), typ)!
			// `volfram.Dyn(m)` для карты здесь cgen печатает без `_typ`
			// (`invalid initializer`), поэтому конвертация — в отдельной
			// функции с конкретным типом параметра.
			return ser_to_wire(ser_dyn_map(m))
		}
		// --- serializers/cbor.js
// impl: serializers/cbor.js|CborSerializer#init
		'CborSerializer#init' {
			mut s := volfram.new_cbor_serializer(none)
			s.init(a0)
			return Undef{}
		}
// impl: serializers/cbor.js|CborSerializer#serialize
		'CborSerializer#serialize' {
			typ := str_of(arg(args, 1))
			s := volfram.new_cbor_serializer(none)
			return ser_wire_bytes(s.serialize(ser_obj(a0), typ)!)
		}
// impl: serializers/cbor.js|CborSerializer#deserialize
		'CborSerializer#deserialize' {
			typ := str_of(arg(args, 1))
			s := volfram.new_cbor_serializer(none)
			m := s.deserialize(ser_bytes(a0), typ)!
			// `volfram.Dyn(m)` для карты здесь cgen печатает без `_typ`
			// (`invalid initializer`), поэтому конвертация — в отдельной
			// функции с конкретным типом параметра.
			return ser_to_wire(ser_dyn_map(m))
		}
		// --- serializers/msgpack.js
// impl: serializers/msgpack.js|MsgPackSerializer#init
		'MsgPackSerializer#init' {
			mut s := volfram.new_msgpack_serializer()
			s.init(a0)
			return Undef{}
		}
// impl: serializers/msgpack.js|MsgPackSerializer#serialize
		'MsgPackSerializer#serialize' {
			typ := str_of(arg(args, 1))
			s := volfram.new_msgpack_serializer()
			return ser_wire_bytes(s.serialize(ser_obj(a0), typ)!)
		}
// impl: serializers/msgpack.js|MsgPackSerializer#deserialize
		'MsgPackSerializer#deserialize' {
			typ := str_of(arg(args, 1))
			s := volfram.new_msgpack_serializer()
			m := s.deserialize(ser_bytes(a0), typ)!
			// `volfram.Dyn(m)` для карты здесь cgen печатает без `_typ`
			// (`invalid initializer`), поэтому конвертация — в отдельной
			// функции с конкретным типом параметра.
			return ser_to_wire(ser_dyn_map(m))
		}
		// --- serializers/notepack.js
// impl: serializers/notepack.js|NotepackSerializer#init
		'NotepackSerializer#init' {
			mut s := volfram.new_notepack_serializer()
			s.init(a0)
			return Undef{}
		}
// impl: serializers/notepack.js|NotepackSerializer#serialize
		'NotepackSerializer#serialize' {
			typ := str_of(arg(args, 1))
			s := volfram.new_notepack_serializer()
			return ser_wire_bytes(s.serialize(ser_obj(a0), typ)!)
		}
// impl: serializers/notepack.js|NotepackSerializer#deserialize
		'NotepackSerializer#deserialize' {
			typ := str_of(arg(args, 1))
			s := volfram.new_notepack_serializer()
			m := s.deserialize(ser_bytes(a0), typ)!
			// `volfram.Dyn(m)` для карты здесь cgen печатает без `_typ`
			// (`invalid initializer`), поэтому конвертация — в отдельной
			// функции с конкретным типом параметра.
			return ser_to_wire(ser_dyn_map(m))
		}
		// --- validators/fastest.js и validators/index.js
// impl: validators/fastest.js|FastestValidator#convertSchemaToMoleculer
// impl: validators/index.js|Fastest#convertSchemaToMoleculer
		'FastestValidator#convertSchemaToMoleculer', 'Fastest#convertSchemaToMoleculer' {
			v := volfram.new_fastest_validator(none)
			m := v.convert_schema_to_moleculer(ser_obj(a0))!
			return ser_to_wire(ser_dyn_map(m))
		}
// impl: validators/fastest.js|FastestValidator#validate
// impl: validators/index.js|Fastest#validate
		'FastestValidator#validate', 'Fastest#validate' {
			v := volfram.new_fastest_validator(none)
			return ser_dyn_bool(v.validate(ser_obj(a0), ser_obj(arg(args, 1)))!)
		}
// impl: validators/base.js|BaseValidator#middleware
// impl: validators/index.js|Base#middleware
		'BaseValidator#middleware', 'Base#middleware' {
			// `middleware(broker)` возвращает объект `{name: "Validator"}` плюс
			// два обработчика — функции, поэтому в снимке они в `o`
			// (`references/moleculer/src/validators/base.js:94-155`).
			v := volfram.new_validator_base(none)
			mw := v.middleware(Undef{})
			return ser_to_wire(ser_dyn_map({
				'name': volfram.Dyn(mw.name)
			}))
		}
		// --- фабрики: serializers/index.js и validators/index.js
// impl: serializers/index.js|resolve
// impl: validators/index.js|resolve
		'resolve' {
			// `dispatch` не передаёт имя модуля, а `resolve` есть в двух
			// модулях с разными фабриками. В захвате все записи — отказы по
			// неизвестному имени (`Invalid serializer/Validator type`), и обе
			// фабрики бросают `BrokerOptionsError` с кодом 500; успешные
			// вызовы возвращают инстанс и помечены `skip`, поэтому сюда не
			// доходят. Порядок: сначала сериализатор, затем валидатор.
			res := volfram.resolve_serializer(a0) or { return volfram.resolve_validator(a0)! }
			_ = res
			return Undef{}
		}
		else {
			return error('no impl: ${op}')
		}
	}
}

// is_nondeterministic_serializers — аргумент потерял поля при захвате.
//
// Имя без вставки `args`: генератор `scripts/parity/build_impls.py` ищет
// ровно `fn is_nondeterministic_<группа>(` и только по нему подключает
// предикат к диспетчеру аргументов.
//
// `json-extended` проверяет значения пользовательскими типами
// (`opts.customs[].check`), а функция проводом не едет. Если в аргументе
// есть непереданные поля (`{"clazz": <class instance>}` → `o: ["clazz"]`),
// эталон может распознать в них свой тип и выдать `[[AB]]...`, а порт видит
// пустой объект и выдаёт `{}` — сверять нечего.
fn is_nondeterministic_serializers(mod string, op string, args []volfram.Dyn) bool {
	_ = mod
	if !op.starts_with('JSONExtSerializer#') {
		return false
	}
	for a in args {
		if ser_has_omitted(a, 0) {
			return true
		}
	}
	return false
}

// ser_has_omitted — есть ли в значении непереданные при захвате поля.
fn ser_has_omitted(v volfram.Dyn, depth int) bool {
	if depth > 8 {
		return false
	}
	if v is map[string]volfram.Dyn {
		if om := v['__omitted'] {
			if om is []string {
				if om.len > 0 {
					return true
				}
			}
		}
		for key, item in v {
			if key == '__omitted' {
				continue
			}
			if ser_has_omitted(item, depth + 1) {
				return true
			}
		}
	}
	if v is []volfram.Dyn {
		for item in v {
			if ser_has_omitted(item, depth + 1) {
				return true
			}
		}
	}
	return false
}

// is_nondeterministic_wire_serializers — подмена, видимая только в снимке.
//
// `FastestValidator#validate` сводится к вызову `this.validator.validate(...)`
// (`references/moleculer/src/validators/fastest.js:60-80`), а спека подменяет
// его на `jest.fn(() => true)` / `jest.fn(() => [])`
// (`references/moleculer/test/unit/validators/fastest.spec.js:56,66`).
// Функция проводом не едет: в снимке `validator` остаётся её имя в `o`,
// поэтому ни вернуть `true`, ни бросить `ValidationError` порт не может.
fn is_nondeterministic_wire_serializers(mod string, op string, self volfram.Dyn) bool {
	_ = mod
	// `compile` спека тоже подменяет — но не у получателя, а у вложенного
	// валидатора (`references/moleculer/test/unit/validators/fastest.spec.js:45`:
	// `v.validator.compile = jest.fn(() => true)`), поэтому `compile({})`
	// вернул `true`, а не функцию-проверку. Признак тот же: `compile`
	// в списке непереданных ключей `self.validator`.
	if op != 'FastestValidator#validate' && op != 'Fastest#validate' && op != 'FastestValidator#compile'
		&& op != 'Fastest#compile' {
		return false
	}
	m := ser_obj(self)
	return ser_has_omitted(m['validator'] or { volfram.Dyn(Undef{}) }, 1)
}
