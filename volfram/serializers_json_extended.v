module volfram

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
//   [[BI]] bigint          → `JsonExtBigInt` (в JS это отдельный тип BigInt,
//                            а не Number; `i64` в V — обычное число, поэтому
//                            нужен маркер, иначе значение после разбора
//                            теряло бы метку и уезжало обратно числом);
//   [[DT]] Date            → `time.Time`, сериализуется как unix-миллисекунды;
//   [[MP]] Map             → `JsonExtMap` (в V обычная карта — это объект,
//                            отдельного типа Map нет, поэтому нужен маркер);
//   [[ST]] Set             → `JsonExtSet` (маркер, внутри массив);
//   [[BF]] Buffer          → `[]u8`, base64;
//   [[RE]] RegExp          → `JsonExtRegExp` (маркер: `flags` + `|` + `source`,
//                            в V регулярки как типа нет);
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

// JsonExtRegExp — маркер JS-`RegExp` внутри `Dyn`.
//
// В JS регулярка — отдельный тип, и `json-extended` помечает её строкой
// `[[RE]]` + `flags` + `|` + `source`. В V регулярки нет, поэтому значение
// хранится маркером: без него строка `[[RE]]i|^[a-z]+$` после разбора
// оставалась бы строкой и уезжала обратно без префикса.
pub struct JsonExtRegExp {
pub:
	flags  string
	source string
}

// JsonExtBigInt — маркер JS-`BigInt` внутри `Dyn`.
//
// В JS `typeof 1n === "bigint"` — это отдельный тип, и `JSON.stringify` без
// `replacer` на нём падает; `json-extended` помечает его префиксом `[[BI]]`.
// В V `i64` — обычное число, поэтому без отдельного маркера разобранное
// значение уезжало бы обратно числом, а JS-узел получил бы `Number`.
pub struct JsonExtBigInt {
pub:
	s string // десятичная запись, как у `BigInt.prototype.toString()`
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

// replacer — порт `replacer`: замена ОДНОГО значения по ключу `key`.
//
// Рекурсии здесь нет намеренно: в JS `JSON.stringify` сам обходит дерево и
// вызывает replacer для каждой пары ключ/значение, а обход в порте живёт в
// `encode_value`. Если рекурсию оставить и тут, прямой вызов `replacer`
// (он есть в тестах MoleculerJS) возвращал бы уже переписанное поддерево —
// например, объект с `BigInt` внутри вместо самого объекта.
pub fn (s &JSONExtSerializer) replacer(v Dyn, key string) Dyn {
	// `if (value == null) return value` — null и undefined не трогаем.
	if is_null(v) {
		return v
	}
	if v is time.Time {
		return Dyn(prefix_date + v.unix_milli().str())
	}
	if v is []u8 {
		return Dyn(prefix_buffer + base64.encode(v))
	}
	if v is JsonExtBigInt {
		return Dyn(prefix_bigint + v.s)
	}
	if v is JsonExtMap {
		inner := json_encode_any(s.encode_value(Dyn(v.entries), key))
		return Dyn(prefix_map + inner)
	}
	if v is JsonExtSet {
		inner := json_encode_any(s.encode_value(Dyn(v.items), key))
		return Dyn(prefix_set + inner)
	}
	if v is JsonExtRegExp {
		return Dyn(prefix_regexp + v.flags + '|' + v.source)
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

// encode_value — порт `JSON.stringify` с replacer: заменяет значение и
// рекурсивно обходит получившиеся контейнеры.
pub fn (s &JSONExtSerializer) encode_value(v Dyn, key string) Dyn {
	replaced := s.replacer(v, key)
	if replaced is map[string]Dyn {
		mut out := map[string]Dyn{}
		for k, item in replaced {
			out[k] = s.encode_value(item, k)
		}
		return Dyn(out)
	}
	if replaced is []Dyn {
		mut out := []Dyn{cap: replaced.len}
		for item in replaced {
			out << s.encode_value(item, key)
		}
		return Dyn(out)
	}
	return replaced
}

// reviver — порт `reviver`: разворачивает ОДНО значение по префиксу.
//
// Рекурсии здесь нет намеренно: в JS дерево обходит `JSON.parse`, вызывая
// reviver для каждой пары ключ/значение, а прямой вызов `reviver` (он есть в
// тестах MoleculerJS) не должен трогать вложенные значения. Обход дерева
// живёт в `decode_value`.
pub fn (s &JSONExtSerializer) reviver(v Dyn) Dyn {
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
					// В JS внутри стоит `this.deserialize(...)`, то есть
					// вложенный JSON разбирается тем же reviver'ом.
					inner := json_decode_any(v[6..]) or { return v }
					return Dyn(JsonExtMap{
						entries: as_map(s.decode_value(inner))
					})
				}
				prefix_set {
					inner := json_decode_any(v[6..]) or { return v }
					return Dyn(JsonExtSet{
						items: as_array(s.decode_value(inner))
					})
				}
				prefix_escaped_string {
					return Dyn(v[6..])
				}
				prefix_regexp {
					// `[[RE]]` + `flags` + `|` + `source`.
					body := v[6..]
					pipe := body.index_u8(`|`)
					if pipe >= 0 {
						return Dyn(JsonExtRegExp{
							flags:  body[..pipe]
							source: body[pipe + 1..]
						})
					}
					return v
				}
				prefix_bigint {
					// Оставляем маркером: `i64` в V — обычное число, и
					// разобранный BigInt должен уехать обратно как `[[BI]]`.
					return Dyn(JsonExtBigInt{
						s: v[6..]
					})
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
	return v
}

// decode_value — порт `JSON.parse` с reviver: обходит дерево и разворачивает
// каждое значение через `reviver`.
pub fn (s &JSONExtSerializer) decode_value(v Dyn) Dyn {
	replaced := s.reviver(v)
	if replaced is map[string]Dyn {
		mut out := map[string]Dyn{}
		for k, item in replaced {
			out[k] = s.decode_value(item)
		}
		return Dyn(out)
	}
	if replaced is []Dyn {
		mut out := []Dyn{cap: replaced.len}
		for item in replaced {
			out << s.decode_value(item)
		}
		return Dyn(out)
	}
	return replaced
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

// str — явный метод по той же причине, что и у `JsonExtMap`: маркер входит в
// снимки и примеры расхождений.
pub fn (x &JsonExtRegExp) str() string {
	return 'JsonExtRegExp(${x.flags}|${x.source})'
}

// str — явный метод по той же причине, что и у `JsonExtMap`: маркер входит в
// `Dyn`, и без `str()` компилятор раскрывает autostr для всех реализаций.
pub fn (x &JsonExtBigInt) str() string {
	return 'JsonExtBigInt'
}
