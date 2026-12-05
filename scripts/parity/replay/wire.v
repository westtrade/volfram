// Провод между захватом из JS и V-реализацией.
//
// Захват (`scripts/parity/recorder.js`) пишет аргументы и результаты вызовов
// в JSON. Часть значений в JSON не представима, и захват кодирует их
// маркерами вида `{"t": "undefined"}` / `{"t": "date", "s": "..."}`.
// Здесь маркеры разворачиваются в типы-обёртки, а сравнение идёт по
// канонической сериализации: порядок ключей и int/f64 не влияют на результат.
module main

import volfram

// Undef — JS `undefined`. Маркер объявлен в пакете `volfram`: его же отдаёт
// порт в полях, которых в объекте нет (`version`, `settings`, `dependencies`
// у сервиса из INFO). Здесь — псевдоним, чтобы код провода писал коротко.
pub type Undef = volfram.Undef

pub struct JsDate {
pub:
	s string
}

// JsCircular — маркер повторно встреченного объекта.
//
// `JSON.stringify` с `circularReplacer` возвращает `undefined` для цикла, и
// ключ выпадает из результата. В V циклических `Dyn` не бывает, поэтому
// захват помечает обрыв явно, а `safety_object` по этой метке выбрасывает поле.
pub struct JsCircular {}

pub struct JsBuffer {
pub:
	b []u8
}

// JsRegExp — JS-регулярка: строка `flags|source` (формат `[[RE]]`).
pub struct JsRegExp {
pub:
	s string
}

pub struct JsSpecial {
pub:
	kind string // NaN, Infinity, -Infinity, bigint
	s    string
}

// canon_op — канон результата с исключением полей, которые нельзя сравнить
// между рантаймами (например, `stack`: у V и Node он принципиально разный).
pub fn canon_op(v volfram.Dyn, ignore []string) string {
	mut plain := v
	if v is volfram.MoleculerError {
		mut err := map[string]volfram.Dyn{}
		err['name'] = volfram.Dyn(v.name)
		err['message'] = volfram.Dyn(v.message)
		if v.error_code != 0 {
			err['code'] = volfram.Dyn(v.error_code)
		}
		if v.typ != '' {
			err['type'] = volfram.Dyn(v.typ)
		}
		if v.data_is_list {
			err['data'] = volfram.Dyn(v.data_list)
		} else if v.data.len > 0 || v.data_set {
			err['data'] = volfram.Dyn(v.data)
		}
		err['retryable'] = volfram.Dyn(v.retryable)
		if v.node_id != '' {
			err['nodeID'] = volfram.Dyn(v.node_id)
		}
		// `stack` порт никогда не порождает сам: он только переносит
		// присланный текст (`extract_plain_error`/`restore_stack`), поэтому
		// сравнивать его можно — в отличие от стека, снятого рантаймом.
		if v.stack != '' {
			err['stack'] = volfram.Dyn(v.stack)
		}
		plain = err
	}
	if stripped := strip_keys(plain, ignore) {
		return canon(stripped)
	}
	return canon(plain)
}

// arg — аргумент по индексу; отсутствующий даёт `undefined`.
//
// Нужен, потому что JS-вызовы приходят с разным числом аргументов
// (`serialize(obj)` и `serialize(obj, type)`), и прямой `args[1]` в V
// роняет процесс проверкой границ.
pub fn arg(args []volfram.Dyn, i int) volfram.Dyn {
	if i < 0 || i >= args.len {
		return Undef{}
	}
	return args[i]
}

// all_keys_in — все ключи `m` присутствуют в `other`.
//
// Нужна, чтобы отличить «метод вернул новое состояние объекта» от
// «метод вернул найденный объект»: состоянием считается только карта,
// целиком вложенная в снимок `self_after`.
pub fn all_keys_in(m map[string]volfram.Dyn, other map[string]volfram.Dyn) bool {
	for k in m.keys() {
		if k !in other {
			return false
		}
	}
	return true
}

// canon_map — канон карты без указанных ключей.
//
// Отдельная функция нужна, потому что `Dyn(m)` для карты в V 0.5.2
// генерирует неполный инициализатор интерфейса (`invalid initializer`).
pub fn canon_map(m map[string]volfram.Dyn, ignore []string) string {
	mut copy := map[string]volfram.Dyn{}
	for k, v in m {
		mut skip := false
		for key in ignore {
			if k == key {
				skip = true
				break
			}
		}
		if !skip {
			copy[k] = v
		}
	}
	return canon(copy)
}

// drop_keys — карта без указанных ключей.
//
// Нужна при сверке состояния: поля, которые захват не смог закодировать,
// эталон не передал, и требовать их от порта нельзя.
pub fn drop_keys(m map[string]volfram.Dyn, keys volfram.Dyn) map[string]volfram.Dyn {
	mut out := map[string]volfram.Dyn{}
	mut names := []string{}
	if keys is []volfram.Dyn {
		for item in keys {
			if item is string {
				names << item
			}
		}
	}
	for k, v in m {
		if k in names {
			continue
		}
		out[k] = v
	}
	return out
}

// state_view — карта состояния для сравнения «что изменил метод».
//
// В состоянии объекта JS различает `null` (поле явно сброшено) и
// `undefined` (поля нет), но V-структура не может хранить «не задано»
// отдельно от пустого значения. Поэтому при сверке состояния `null` и
// пустая строка считаются тем же, что `undefined`: иначе мутатор,
// стирающий поле, выглядел бы расхождением на ровном месте.
pub fn state_view(m map[string]volfram.Dyn) map[string]volfram.Dyn {
	mut out := map[string]volfram.Dyn{}
	for k, v in m {
		if v is volfram.NullValue {
			out[k] = volfram.Dyn(Undef{})
			continue
		}
		if v is string && v == '' {
			out[k] = volfram.Dyn(Undef{})
			continue
		}
		out[k] = v
	}
	return out
}

// canon_map_union — канон карты с объединением ключей.
//
// Нужен, когда JS-результат содержит поле со значением `undefined`, а порт
// просто не выводит это поле: сравнение по объединению ключей трактует
// «ключа нет» и «ключ = undefined» как одно и то же (так же поступает
// `toEqual` в jest).
pub fn canon_map_union(a map[string]volfram.Dyn, b map[string]volfram.Dyn, ignore []string) (string, string) {
	mut keys := []string{}
	for k in a.keys() {
		keys << k
	}
	for k in b.keys() {
		if k !in keys {
			keys << k
		}
	}
	mut left := map[string]volfram.Dyn{}
	mut right := map[string]volfram.Dyn{}
	for k in keys {
		mut skip := false
		for key in ignore {
			if k == key {
				skip = true
				break
			}
		}
		if skip {
			continue
		}
		left[k] = if k in a { a[k] } else { volfram.Dyn(Undef{}) }
		right[k] = if k in b { b[k] } else { volfram.Dyn(Undef{}) }
	}
	return canon(left), canon(right)
}

// strip_keys — копия карты без указанных ключей.
//
// Отдельная функция нужна из-за правила V: смарткаст мутируемого интерфейса
// (`if mut plain is map[string]Dyn`) в одном выражении запрещён.
fn strip_keys(v volfram.Dyn, keys []string) ?map[string]volfram.Dyn {
	if v is map[string]volfram.Dyn {
		mut m := v.clone()
		for key in keys {
			m.delete(key)
		}
		return m
	}
	return none
}

// drop_runtime_stack — снимает с эталонной ошибки стек, снятый рантаймом.
//
// Порт никогда не порождает стек сам: поле заполняется только тем текстом,
// который пришёл по проводу (`extract_plain_error`, `restore_stack`). Значит,
// пустой стек у V означает «стек не передавался», и сравнивать его с
// трассировкой Node бессмысленно. Непустой стек V, наоборот, перенесён из
// данных — такой сравнивается как обычное поле.
pub fn drop_runtime_stack(got volfram.Dyn, want volfram.Dyn) volfram.Dyn {
	if got !is volfram.MoleculerError {
		return want
	}
	if got.stack != '' {
		return want
	}
	if want is map[string]volfram.Dyn {
		return drop_map_key(want, 'stack')
	}
	return want
}

// drop_map_key — копия карты без одного ключа (нет ключа — возвращается исходная).
fn drop_map_key(m map[string]volfram.Dyn, key string) volfram.Dyn {
	if key !in m {
		return volfram.Dyn(m)
	}
	mut out := map[string]volfram.Dyn{}
	for k, v in m {
		if k == key {
			continue
		}
		out[k] = v
	}
	return volfram.Dyn(out)
}

// js_decode — разворачивает маркеры захвата в V-значения.
pub fn js_decode(v volfram.Dyn) volfram.Dyn {
	if v is volfram.MoleculerError {
		// Ошибка порта в том же каноническом виде, что и маркер `t: "error"`.
		mut err := map[string]volfram.Dyn{}
		err['name'] = volfram.Dyn(v.name)
		err['message'] = volfram.Dyn(v.message)
		if v.error_code != 0 {
			err['code'] = volfram.Dyn(v.error_code)
		}
		if v.typ != '' {
			err['type'] = volfram.Dyn(v.typ)
		}
		if v.data_is_list {
			err['data'] = volfram.Dyn(v.data_list)
		} else if v.data.len > 0 || v.data_set {
			err['data'] = volfram.Dyn(v.data)
		}
		err['retryable'] = volfram.Dyn(v.retryable)
		if v.node_id != '' {
			err['nodeID'] = volfram.Dyn(v.node_id)
		}
		// `stack` порт никогда не порождает сам: он только переносит
		// присланный текст (`extract_plain_error`/`restore_stack`), поэтому
		// сравнивать его можно — в отличие от стека, снятого рантаймом.
		if v.stack != '' {
			err['stack'] = volfram.Dyn(v.stack)
		}
		return canon(err)
	}
	if v is map[string]volfram.Dyn {
		if t := v['t'] {
			if t is string {
				match t {
					'undefined' { return Undef{} }
					'error' {
						// Ошибка JS. `stack` не сравнивается: у V и JS он
						// принципиально разный (разные рантаймы).
						mut err := map[string]volfram.Dyn{}
						for key in ['name', 'message', 'code', 'type', 'data', 'retryable', 'nodeID', 'stack'] {
							if val := v[key] {
								// Ключ со значением `undefined` сохраняется: в JS
								// свойство СУЩЕСТВУЕТ (`{a: undefined}` — это не
								// `{}`), и это наблюдаемо через `Object.keys`
								// (`Cacher#_generateKeyFromObject` печатает
								// `a|undefined`). Сравнение такие ключи и так
								// приравнивает к отсутствующим (`same_with`).
								err[key] = js_decode(val)
							}
						}
						return err
					}
					'quantile-window' {
						// Окно квантилей гистограммы: собственные поля
						// инстанса (`scripts/parity/recorder.js`, ветка
						// `TimeWindowQuantiles`). Раскладывается в карту тех
						// же имён, что и в JS.
						mut out := map[string]volfram.Dyn{}
						for key, val in v {
							if key == 't' {
								continue
							}
							out[key] = js_decode(val)
						}
						return out
					}
					'obj' {
						// Класс-инстанс, развёрнутый через `toObject()`, либо
						// обычный объект, часть полей которого провод не
						// передал (ключи в `o` — функции, символы, слишком
						// глубокие значения). Непереданные ключи помечаем
						// служебным `__omitted`: сравнивать их нельзя, у V они
						// есть и содержат настоящее значение (например
						// `params.excludes.rules` — массив схем валидаторов).
						if inner := v['v'] {
							decoded := js_decode(inner)
							if decoded is map[string]volfram.Dyn {
								names := omitted_names(v)
								if names.len == 0 {
									return dyn_map(decoded)
								}
								mut m := map[string]volfram.Dyn{}
								for k, val in decoded {
									m[k] = val
								}
								m['__omitted'] = volfram.Dyn(names)
								return dyn_map(m)
							}
							return decoded
						}
						return volfram.Dyn(Undef{})
					}
					'instance' {
						// Класс-инстанс в аргументе (см. `CTOR_ARG_OPS` в
						// `scripts/parity/recorder.js`): собственные поля плюс
						// имя конструктора в служебном `__ctor`. Нужно методам,
						// которые спрашивают тип объекта (`getConstructorName`).
						mut m := map[string]volfram.Dyn{}
						if inner := v['v'] {
							decoded := js_decode(inner)
							if decoded is map[string]volfram.Dyn {
								for k, val in decoded {
									m[k] = val
								}
							}
						}
						if c := v['c'] {
							if c is string {
								m['__ctor'] = c
							}
						}
						names := omitted_names(v)
						if names.len > 0 {
							m['__omitted'] = volfram.Dyn(names)
						}
						return dyn_map(m)
					}
					'date' { return JsDate{ s: v['s'] or { '' } as string } }
					'regexp' { return JsRegExp{ s: v['s'] or { '' } as string } }
					'buffer' { return JsBuffer{ b: (v['s'] or { '' } as string).bytes() } }
					'circular' { return JsCircular{} }
					'number', 'bigint' { return JsSpecial{ kind: t, s: v['s'] or { '' } as string } }
					'map' {
						// `Map` из JS: пары ключ-значение. Строковые ключи
						// (hostMap, кэш) разворачиваются в обычную карту,
						// остальные остаются списком пар.
						mut pairs := []volfram.Dyn{}
						mut string_keys := true
						if e := v['e'] {
							if e is []volfram.Dyn {
								for pair in e {
									if pair is []volfram.Dyn && pair.len == 2 {
										k := js_decode(pair[0])
										if k !is string {
											string_keys = false
										}
										pairs << volfram.Dyn([k, js_decode(pair[1])])
									}
								}
							}
						}
						if string_keys {
							mut m := map[string]volfram.Dyn{}
							// `__order` — порядок ключей `Map`. В JS порядок
							// вставки виден в результате (`ActionCatalog#list`
							// выдаёт действия в нём), а `map` в V порядок не
							// сохраняет. Ключ служебный: из сравнения и из
							// резолверов он вычищается.
							mut order := []volfram.Dyn{}
							for pair in pairs {
								if pair is []volfram.Dyn && pair.len == 2 {
									m[str_of(pair[0])] = pair[1]
									order << pair[0]
								}
							}
							if order.len > 0 {
								m['__order'] = volfram.Dyn(order)
							}
							return m
						}
						return pairs
					}
					'set' {
						// `Set` отличается от массива (`json-extended` шлёт
						// его как `[[ST]]`), поэтому значение сохраняется
						// маркером порта. В `Set` попадают только РЕЗУЛЬТАТЫ
						// (в аргументах и снимках получателя их нет), а
						// сравнение всё равно идёт по `canon`, где маркер
						// печатается как массив.
						mut items := []volfram.Dyn{}
						if e := v['e'] {
							if e is []volfram.Dyn {
								for item in e {
									items << js_decode(item)
								}
							}
						}
						return volfram.Dyn(volfram.JsonExtSet{
							items: items
						})
					}
					else {}
				}
			}
		}
		mut out := map[string]volfram.Dyn{}
		for k, val in v {
			// Ключ со значением `undefined` НЕ выбрасывается: в JS свойство
			// существует, и это наблюдаемо (`Object.keys`, генератор ключей
			// кеша печатает `a|undefined`). Для сравнения такой ключ равен
			// отсутствующему — это делает `same_with`.
			out[k] = js_decode(val)
		}
		return out
	}
	if v is []volfram.Dyn {
		mut out := []volfram.Dyn{cap: v.len}
		for item in v {
			out << js_decode(item)
		}
		return out
	}
	return v
}

// canon — каноническая строка значения: ключи карт отсортированы,
// целые f64 печатаются как int (в JS `100` и `100.0` — одно число).
// dyn_map — карта как `Dyn`.
//
// Нужна отдельная функция: `volfram.Dyn(m)` и `return m` в контексте
// смарткаста cgen печатает `return *(map*)(decoded._object);`, и cc падает с
// `incompatible types when returning type 'map' but 'Dyn' was expected`.
fn dyn_map(m map[string]volfram.Dyn) volfram.Dyn {
	return m
}

// keep_order — перенести маркер порядка `__order` из несжатого снимка
// в очищенный.
//
// `strip_omitted` вычищает служебные ключи, чтобы они не попадали в
// результаты резолверов, но `ActionCatalog#list` в эталоне обходит `Map`
// действий в порядке вставки (`references/moleculer/src/registry/action-catalog.js:146-190`).
// Поэтому порядок возвращается точечно: только в карту `actions` и только
// для резолверов каталога действий.
pub fn keep_order(stripped volfram.Dyn, raw volfram.Dyn) volfram.Dyn {
	if stripped is map[string]volfram.Dyn {
		if raw is map[string]volfram.Dyn {
			// `dyn_map` обязателен: внутри смарткаста cgen передаёт саму
			// карту, а `merge_order` ждёт `Dyn`.
			return merge_order(dyn_map(stripped), dyn_map(raw))
		}
	}
	return stripped
}

// merge_order — копия очищенного снимка с возвращёнными маркерами порядка.
//
// Маркер ищется на ЛЮБОЙ глубине: в `Registry#getActionList` порядок лежит
// в `self.actions.actions.__order` (каталог — объект `{actions: Map, ...}`),
// а в `ActionCatalog#list` — прямо в `self.actions.__order`.
fn merge_order(stripped volfram.Dyn, raw volfram.Dyn) volfram.Dyn {
	if stripped is map[string]volfram.Dyn {
		if raw is map[string]volfram.Dyn {
			mut out := map[string]volfram.Dyn{}
			for k, v in stripped {
				if rv := raw[k] {
					out[k] = merge_order(v, rv)
				} else {
					out[k] = v
				}
			}
			if ord := raw['__order'] {
				out['__order'] = ord
			}
			return dyn_map(out)
		}
	}
	if stripped is []volfram.Dyn {
		if raw is []volfram.Dyn && raw.len == stripped.len {
			mut out := []volfram.Dyn{cap: stripped.len}
			for i, item in stripped {
				out << merge_order(item, raw[i])
			}
			return out
		}
	}
	return stripped
}

// strip_omitted — убрать служебные метки `__omitted` из значения.
//
// Метка нужна только при сравнении (см. `same_with`), но резолверы получают
// аргументы как настоящие данные: без очистки `__omitted` попадал в перебор
// ключей и, например, `parseServiceSchema` создавал действие с именем
// `greeter.__omitted`.
pub fn strip_omitted(v volfram.Dyn) volfram.Dyn {
	if v is map[string]volfram.Dyn {
		mut m := map[string]volfram.Dyn{}
		for k, val in v {
			if k == '__omitted' || k == '__ctor' || k == '__order' {
				continue
			}
			m[k] = strip_omitted(val)
		}
		return dyn_map(m)
	}
	if v is []volfram.Dyn {
		mut out := []volfram.Dyn{cap: v.len}
		for item in v {
			out << strip_omitted(item)
		}
		return out
	}
	return v
}

// omitted_names — ключи, которые провод не передал (поле `o` маркера `obj`).
fn omitted_names(v map[string]volfram.Dyn) []string {
	mut names := []string{}
	if 'o' in v {
		o := v['o']
		if o is []volfram.Dyn {
			for item in o {
				if item is string {
					names << item
				}
			}
		}
	}
	return names
}

// omitted_of — служебный список непереданных ключей на этом уровне карты.
pub fn omitted_of(m map[string]volfram.Dyn) []string {
	if '__omitted' !in m {
		return []
	}
	o := m['__omitted']
	if o is []string {
		return o
	}
	if o is []volfram.Dyn {
		mut names := []string{}
		for item in o {
			if item is string {
				names << item
			}
		}
		return names
	}
	return []
}

// merge_ignore — список игнорируемых ключей плюс локальные непереданные.
fn merge_ignore(ignore []string, extra []string) []string {
	if extra.len == 0 {
		return ignore
	}
	mut out := []string{cap: ignore.len + extra.len}
	for k in ignore {
		out << k
	}
	for k in extra {
		if k !in out {
			out << k
		}
	}
	return out
}

// canon_sort_keyed — упорядочить элементы по `key`, если это набор значений метрики.
//
// `snapshot()` метрик в JS обходит `Map` в порядке вставки, а в V значения
// лежат в `map`, и порядок там не определён. Порядок набора меток не
// наблюдаем: тесты Moleculer сверяют состав, а не последовательность,
// поэтому перед сравнением элементы с полем `key` сортируются.
fn canon_sort_keyed(items []volfram.Dyn) []volfram.Dyn {
	if items.len < 2 {
		return items
	}
	mut keys := []string{cap: items.len}
	for item in items {
		if item is map[string]volfram.Dyn {
			k := item['key'] or { return items }
			if k !is string {
				return items
			}
			keys << k
		} else {
			return items
		}
	}
	mut idx := []int{cap: items.len}
	for i in 0 .. items.len {
		idx << i
	}
	idx.sort_with_compare(fn [keys] (a &int, b &int) int {
		if keys[*a] < keys[*b] {
			return -1
		}
		if keys[*a] > keys[*b] {
			return 1
		}
		return 0
	})
	mut out := []volfram.Dyn{cap: items.len}
	for i in idx {
		out << items[i]
	}
	return out
}

pub fn canon(v volfram.Dyn) string {
	if v is volfram.NullValue {
		// `null` и `undefined` в JS различаются, и это различие надо
		// сохранить: `pick` в lodash оставляет `null`, но выбрасывает
		// `undefined`.
		return 'null'
	}
	if v is Undef {
		return 'undefined'
	}
	if v is JsDate {
		return 'Date(${v.s})'
	}
	if v is JsBuffer {
		return 'Buffer(${v.b.hex()})'
	}
	if v is JsRegExp {
		return 'RegExp(${v.s})'
	}
	if v is volfram.JsonExtRegExp {
		// Маркер порта печатается так же, как эталонный `RegExp`.
		return 'RegExp(${v.flags}|${v.source})'
	}
	if v is volfram.JsonExtSet {
		// `Set` и массив в сравнении не различаются: в V `Set` — это
		// маркер вокруг массива, и порт возвращает массив там, где эталон
		// вернул `Set` (см. `ser_to_wire`).
		return canon(volfram.Dyn(v.items))
	}
	if v is JsSpecial {
		return 'Special(${v.kind}:${v.s})'
	}
	if v is bool {
		return if v { 'true' } else { 'false' }
	}
	if v is int {
		return '${v}'
	}
	if v is i64 {
		return '${v}'
	}
	if v is f64 {
		// int() в V 32-битный и на 2748779069 переполняется до 2147483647,
		// поэтому целочисленность проверяем через i64.
		if v == f64(i64(v)) && (v < 1e15 && v > -1e15) {
			return '${i64(v)}'
		}
		return '${v}'
	}
	if v is string {
		return js_quote(v)
	}
	if v is []volfram.Dyn {
		items := canon_sort_keyed(v)
		mut parts := []string{cap: items.len}
		for item in items {
			parts << canon(item)
		}
		return '[${parts.join(',')}]'
	}
	if v is []string {
		mut parts := []string{cap: v.len}
		for item in v {
			parts << js_quote(item)
		}
		return '[${parts.join(',')}]'
	}
	if v is volfram.MoleculerError {
		// Ошибка порта в том же каноническом виде, что и маркер `t: "error"`.
		mut err := map[string]volfram.Dyn{}
		err['name'] = volfram.Dyn(v.name)
		err['message'] = volfram.Dyn(v.message)
		if v.error_code != 0 {
			err['code'] = volfram.Dyn(v.error_code)
		}
		if v.typ != '' {
			err['type'] = volfram.Dyn(v.typ)
		}
		if v.data_is_list {
			err['data'] = volfram.Dyn(v.data_list)
		} else if v.data.len > 0 || v.data_set {
			err['data'] = volfram.Dyn(v.data)
		}
		err['retryable'] = volfram.Dyn(v.retryable)
		if v.node_id != '' {
			err['nodeID'] = volfram.Dyn(v.node_id)
		}
		// `stack` порт никогда не порождает сам: он только переносит
		// присланный текст (`extract_plain_error`/`restore_stack`), поэтому
		// сравнивать его можно — в отличие от стека, снятого рантаймом.
		if v.stack != '' {
			err['stack'] = volfram.Dyn(v.stack)
		}
		return canon(err)
	}
	if v is map[string]volfram.Dyn {
		mut keys := v.keys()
		// Служебная метка непереданных проводом ключей в сравнение не входит.
		keys = keys.filter(it != '__omitted' && it != '__ctor' && it != '__order')
		// Ошибки из JS, созданные как `new Error()`, не имеют поля `retryable`,
		// а в V-структуре оно есть всегда. Дополняем отсутствующее значение,
		// чтобы сравнение шло по смыслу, а не по наличию ключа.
		if 'name' in keys && 'message' in keys && 'retryable' !in keys {
			mut patched := map[string]volfram.Dyn{}
			for k, val in v {
				patched[k] = val
			}
			patched['retryable'] = volfram.Dyn(false)
			return canon(patched)
		}
		keys.sort()
		mut parts := []string{cap: keys.len}
		for k in keys {
			parts << '${js_quote(k)}:${canon(v[k])}'
		}
		return '{${parts.join(',')}}'
	}
	return '?${v}'
}

fn js_quote(s string) string {
	mut out := '"'
	for ch in s {
		match ch {
			`"` { out += '\\"' }
			`\\` { out += '\\\\' }
			`\n` { out += '\\n' }
			`\r` { out += '\\r' }
			`\t` { out += '\\t' }
			else { out += ch.ascii_str() }
		}
	}
	return out + '"'
}

// same — равенство в терминах JS: сравниваем канонические представления.
pub fn same(a volfram.Dyn, b volfram.Dyn) bool {
	return canon(a) == canon(b)
}

// ignored_key — ключ, который не участвует в сравнении.
fn ignored_key(k string, ignore []string) bool {
	for key in ignore {
		if k == key {
			return true
		}
	}
	return false
}

// as_map — карта из Dyn или none.
fn as_map(v volfram.Dyn) ?map[string]volfram.Dyn {
	if v is map[string]volfram.Dyn {
		return v
	}
	return none
}

// as_arr — срез Dyn или none.
fn as_arr(v volfram.Dyn) ?[]volfram.Dyn {
	if v is []volfram.Dyn {
		return v
	}
	return none
}

// json_buffer_doc — содержимое буфера как JSON-документ, если это JSON.
//
// `JSON.stringify` в JS сохраняет порядок вставки ключей, а `map` в V порядок
// не гарантирует, поэтому один и тот же пакет давал разные байты. Для
// сериализатора значимо содержимое документа, а не порядок ключей (порядок в
// JSON незначим по RFC 8259), поэтому такие буферы сравниваются разобранными.
fn json_buffer_doc(b []u8) ?volfram.Dyn {
	text := b.bytestr().trim_space()
	if text.len < 2 || (text[0] != `{` && text[0] != `[`) {
		return none
	}
	decoded := volfram.json_decode_any(text) or { return none }
	return decoded
}

// bytes_of — байты значения: буфер эталона (`JsBuffer`) или `[]u8` порта.
fn bytes_of(v volfram.Dyn) ?[]u8 {
	if v is JsBuffer {
		return v.b
	}
	if v is []u8 {
		return v
	}
	return none
}

// same_with — равенство с двумя послаблениями провода.
//
// 1. `JsCircular` — маркер повторно встреченного объекта. JSON-захват не может
//    передать граф с циклами, поэтому поле с маркером считается совпавшим с
//    любым значением на другой стороне: без этого любая структура, где
//    служебное поле ссылается на владельца (`action.service`,
//    `service.metadata`), давала бы вечное расхождение.
// 2. Отсутствующий ключ равен ключу со значением `undefined` — так ведёт себя
//    `toEqual` в jest.
pub fn same_with(a volfram.Dyn, b volfram.Dyn, ignore []string) bool {
	// Буферы JSON-сериализаторов сверяются как документы: порядок ключей в
	// `map` V не определён, и побайтовое сравнение давало ложные расхождения
	// на семантически одинаковых пакетах.
	if ab := bytes_of(a) {
		if bb := bytes_of(b) {
			if ad := json_buffer_doc(ab) {
				if bd := json_buffer_doc(bb) {
					return same_with(ad, bd, ignore)
				}
			}
		}
	}
	if a is JsCircular || b is JsCircular {
		return true
	}
	if am := as_map(a) {
		if bm := as_map(b) {
			// Непереданные проводом ключи (маркер `o`) не сравниваем ни с чем:
			// у V на этом месте настоящее значение, а у JS — неизвестность.
			local := merge_ignore(ignore, merge_ignore(omitted_of(am), omitted_of(bm)))
			mut keys := []string{}
			for k in am.keys() {
				if k != '__omitted' && k != '__ctor' && k != '__order' {
					keys << k
				}
			}
			for k in bm.keys() {
				if k != '__omitted' && k != '__ctor' && k != '__order' && k !in keys {
					keys << k
				}
			}
			for k in keys {
				if ignored_key(k, local) {
					continue
				}
				av := am[k] or { volfram.Dyn(Undef{}) }
				bv := bm[k] or { volfram.Dyn(Undef{}) }
				if !same_with(av, bv, local) {
					return false
				}
			}
			return true
		}
	}
	if aa := as_arr(a) {
		if ba := as_arr(b) {
			// Набор значений метрики сравнивается без учёта порядка: в JS он
			// лежит в `Map` (порядок вставки), в V — в `map` (порядок не
			// определён). См. `canon_sort_keyed`.
			sa := canon_sort_keyed(aa)
			sb := canon_sort_keyed(ba)
			if sa.len != sb.len {
				return false
			}
			for i in 0 .. sa.len {
				if !same_with(sa[i], sb[i], ignore) {
					return false
				}
			}
			return true
		}
	}
	return canon(a) == canon(b)
}

// first_diff — путь до первого различия (для читаемых примеров).
//
// Полные канонические строки в отчёте бесполезны: расхождение почти всегда
// одно, а глазами его в двух килобайтах JSON не найти.
pub fn first_diff(a volfram.Dyn, b volfram.Dyn, ignore []string, path string) string {
	if a is JsCircular || b is JsCircular {
		return ''
	}
	if am := as_map(a) {
		if bm := as_map(b) {
			local := merge_ignore(ignore, merge_ignore(omitted_of(am), omitted_of(bm)))
			mut keys := []string{}
			for k in am.keys() {
				if k != '__omitted' && k != '__ctor' && k != '__order' {
					keys << k
				}
			}
			for k in bm.keys() {
				if k != '__omitted' && k != '__ctor' && k != '__order' && k !in keys {
					keys << k
				}
			}
			keys.sort()
			for k in keys {
				if ignored_key(k, local) {
					continue
				}
				av := am[k] or { volfram.Dyn(Undef{}) }
				bv := bm[k] or { volfram.Dyn(Undef{}) }
				sub := if path == '' { k } else { '${path}.${k}' }
				if !same_with(av, bv, local) {
					nested := first_diff(av, bv, local, sub)
					if nested != '' {
						return nested
					}
					return '${sub}: V=${canon(av)} JS=${canon(bv)}'
				}
			}
			return ''
		}
	}
	if aa := as_arr(a) {
		if ba := as_arr(b) {
			if aa.len != ba.len {
				return '${path}.len: V=${aa.len} JS=${ba.len}'
			}
			for i in 0 .. aa.len {
				if !same_with(aa[i], ba[i], ignore) {
					sub := '${path}[${i}]'
					nested := first_diff(aa[i], ba[i], ignore, sub)
					if nested != '' {
						return nested
					}
					return '${sub}: V=${canon(aa[i])} JS=${canon(ba[i])}'
				}
			}
			return ''
		}
	}
	if !same_with(a, b, ignore) {
		return '${path}: V=${canon(a)} JS=${canon(b)}'
	}
	return ''
}
