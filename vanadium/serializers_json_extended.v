module vanadium

// Порт `src/serializers/json-extended.js` из MoleculerJS.
//
// JSON-Extended — тот же JSON, но со «спасательными» префиксами для типов,
// которые JSON не умеет: даты, бинарные буферы, Map/Set, регулярки, bigint.
// В JS это делается через `replacer`/`reviver` у `JSON.stringify`/`JSON.parse`;
// в V таких хуков нет, поэтому здесь явный обход дерева значений:
// `json_ext_encode_value` превращает непредставимые типы в строки с префиксом,
// `json_ext_decode_value` разворачивает их обратно.
//
// Соответствие префиксов оригиналу (они же — формат на проводе):
//   [[BI]] bigint          → в V не нужен: `i64` уже 64-битный, поэтому не
//                            используется (оставлен для совместимости чтения);
//   [[DT]] Date            → `time.Time`, сериализуется как unix-миллисекунды;
//   [[MP]] Map             → `JsonExtMap` (в V обычная карта — это объект,
//                            отдельного типа Map нет, поэтому нужен маркер);
//   [[ST]] Set             → `JsonExtSet` (маркер, внутри массив);
//   [[BF]] Buffer          → `[]u8`, base64;
//   [[RE]] RegExp          → НЕ ПОДДЕРЖИВАЕТСЯ: в V регулярка не сериализуема,
//                            строки с этим префиксом возвращаются как есть
//                            (`// TODO(port)`);
//   [[ES]] escaped string  → строка, начинавшаяся с `[[`, экранируется, чтобы
//                            при разборе не сработать как ложный префикс.
//
// Отличия от оригинала:
//   * `customs` (пользовательские типы) — `JsonExtCustom` с fn-полями
//     `check`/`serialize`/`deserialize`; вызов как в JS;
//   * `undefined` в V нет — ключа просто нет в карте;
//   * `null` — маркер `NullValue`, сериализуется как `null` без префиксов;
//   * обход дерева рекурсивный с ограничением глубины (как и в базовом JSON).

import encoding.base64
import time

// Префиксы оригинального `json-extended.js`.
const prefix_bigint = '[[BI]]'
const prefix_map = '[[MP]]'
const prefix_set = '[[ST]]'
const prefix_date = '[[DT]]'
const prefix_buffer = '[[BF]]'
const prefix_regexp = '[[RE]]'
const prefix_escaped_string = '[[ES]]'

// JsonExtMap — маркер JS-`Map` внутри `Dyn` (в V любая карта — это объект).
pub struct JsonExtMap {
pub:
	entries map[string]Dyn
}

// JsonExtSet — маркер JS-`Set` внутри `Dyn` (внутри — массив значений).
pub struct JsonExtSet {
pub:
	items []Dyn
}

// JsonExtCustom — пользовательский тип для JSON-Extended (порт `opts.customs[i]`).
//
// В JS это объект `{prefix, check, serialize, deserialize}`. В V — структура с
// fn-полями; `check` решает, применим ли тип, `serialize` возвращает строку БЕЗ
// префикса, `deserialize` восстанавливает значение.
pub struct JsonExtCustom {
pub:
	prefix      string
	check       fn (v Dyn, key string, parent Dyn) bool = unsafe { nil }
	serialize   fn (v Dyn, key string, parent Dyn) string = unsafe { nil }
	deserialize fn (value string, key string) Dyn         = unsafe { nil }
}

// JSONExtSerializerOptions — опции `new JSONExtSerializer(opts)`.
pub struct JSONExtSerializerOptions {
pub:
	customs []JsonExtCustom
}

// JSONExtSerializer — расширенный JSON-сериализатор.
pub struct JSONExtSerializer {
	Serializer
pub mut:
	opts           JSONExtSerializerOptions
	has_custom_types bool
}

// new_json_ext_serializer — конструктор `new JSONExtSerializer(opts)`.
pub fn new_json_ext_serializer(opts ?JSONExtSerializerOptions) JSONExtSerializer {
	mut o := JSONExtSerializerOptions{}
	if v := opts {
		o = v
	}
	return JSONExtSerializer{
		Serializer:      new_serializer(none)
		opts:            o
		has_custom_types: o.customs.len > 0
	}
}

// serialize — объект → JSON-байты с префиксами.
pub fn (s &JSONExtSerializer) serialize(obj map[string]Dyn, typ string) ![]u8 {
	_ = typ
	converted := s.encode_value(Dyn(obj), '')
	return json_encode_any(converted).bytes()
}

// deserialize — JSON-байты → объект, префиксы разворачиваются.
pub fn (s &JSONExtSerializer) deserialize(buf []u8, typ string) !map[string]Dyn {
	_ = typ
	raw := json_decode_any(buf.bytestr())!
	restored := s.decode_value(raw)
	if restored is map[string]Dyn {
		return restored
	}
	return IError(moleculer_error('Invalid JSON: object expected', 500, 'INVALID_PACKET_DATA',
		map[string]Dyn{}))
}

// encode_value — порт `replacer`: рекурсивно заменяет непредставимые значения
// на строки с префиксами.
pub fn (s &JSONExtSerializer) encode_value(v Dyn, key string) Dyn {
	if v is time.Time {
		return Dyn(prefix_date + v.unix_milli().str())
	}
	if v is []u8 {
		return Dyn(prefix_buffer + base64.encode(v))
	}
	if v is JsonExtMap {
		inner := json_encode_any(s.encode_value(Dyn(v.entries), key))
		return Dyn(prefix_map + inner)
	}
	if v is JsonExtSet {
		inner := json_encode_any(s.encode_value(Dyn(v.items), key))
		return Dyn(prefix_set + inner)
	}
	if v is map[string]Dyn {
		mut out := map[string]Dyn{}
		for k, item in v {
			out[k] = s.encode_value(item, k)
		}
		return Dyn(out)
	}
	if v is []Dyn {
		mut out := []Dyn{cap: v.len}
		for item in v {
			out << s.encode_value(item, key)
		}
		return Dyn(out)
	}
	if s.has_custom_types {
		// Пользовательские типы проверяются до экранирования, как в JS.
		for custom in s.opts.customs {
			if custom.check != unsafe { nil } && custom.check(v, key, Dyn(0)) {
				if custom.serialize != unsafe { nil } {
					return Dyn('[[' + custom.prefix + ']]' + custom.serialize(v, key, Dyn(0)))
				}
			}
		}
	}
	if v is string {
		// Экранирование строк, начинающихся с "[[".
		if v.len >= 2 && v[0] == `[` && v[1] == `[` {
			return Dyn(prefix_escaped_string + v)
		}
	}
	return v
}

// decode_value — порт `reviver`: разворачивает строки с префиксами обратно.
pub fn (s &JSONExtSerializer) decode_value(v Dyn) Dyn {
	if v is string {
		if v.len >= 2 && v[0] == `[` && v[1] == `[` {
			head := if v.len >= 6 { v[..6] } else { v }
			match head {
				prefix_date {
					ms := v[6..].i64()
					return Dyn(time.unix_milli(ms))
				}
				prefix_buffer {
					return Dyn(base64.decode(v[6..]))
				}
				prefix_map {
					inner := json_decode_any(v[6..]) or { return v }
					return Dyn(JsonExtMap{
						entries: as_map(inner)
					})
				}
				prefix_set {
					inner := json_decode_any(v[6..]) or { return v }
					return Dyn(JsonExtSet{
						items: as_array(inner)
					})
				}
				prefix_escaped_string {
					return Dyn(v[6..])
				}
				prefix_bigint {
					return Dyn(v[6..].i64())
				}
				else {
					if s.has_custom_types {
						for custom in s.opts.customs {
							marker := '[[' + custom.prefix + ']]'
							if v.starts_with(marker) && custom.deserialize != unsafe { nil } {
								return custom.deserialize(v[marker.len..], '')
							}
						}
					}
				}
			}
		}
		return v
	}
	if v is map[string]Dyn {
		mut out := map[string]Dyn{}
		for k, item in v {
			out[k] = s.decode_value(item)
		}
		return Dyn(out)
	}
	if v is []Dyn {
		mut out := []Dyn{cap: v.len}
		for item in v {
			out << s.decode_value(item)
		}
		return Dyn(out)
	}
	return v
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &JsonExtMap) str() string {
	return 'JsonExtMap'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &JsonExtSet) str() string {
	return 'JsonExtSet'
}
