module volfram

// Порт тех функций lodash, которые MoleculerJS использует в `src/`.
//
// Частотность в референсе: `defaultsDeep` (54), `forIn` (15), `compact` (14),
// `omit` (12), `cloneDeep` (10), `pick` (8), `get` (6), `debounce` (4),
// `remove` (3), `uniqWith` (2), `padStart` (2), `uniqBy`/`repeat`/`padEnd`/`isEqual`/`flatMap` (по 1).
//
// `forIn` в V не нужен — это обычный `for k, v in map`. `debounce` требует таймера
// и портируется вместе с `middlewares/debounce.js`.

// defaults_deep — рекурсивно заполняет отсутствующие ключи `target` значениями из `defaults`.
pub fn defaults_deep(mut target map[string]Dyn, defaults map[string]Dyn) {
	for k, def in defaults {
		if k !in target {
			target[k] = clone_deep(def)
			continue
		}
		cur := target[k] or { continue }
		if cur is map[string]Dyn && def is map[string]Dyn {
			mut child := cur.clone()
			defaults_deep(mut child, def)
			target[k] = child
		}
	}
}

// compact — убирает «пустые» значения (null, false, 0, '' и пустые коллекции).
pub fn compact(arr []Dyn) []Dyn {
	mut out := []Dyn{cap: arr.len}
	for v in arr {
		if is_truthy(v) {
			out << v
		}
	}
	return out
}

// omit — карта без перечисленных ключей.
//
// Ключ с точками — это ПУТЬ, а не имя ключа: `auth.pass` убирает вложенное
// поле. Так ведёт себя lodash `_.omit`, а MoleculerJS полагается на это в
// `$secureSettings` (`_.omit(settings, ["auth.pass", "$secureSettings"])`).
pub fn omit(m map[string]Dyn, keys []string) map[string]Dyn {
	mut out := map[string]Dyn{}
	for k, v in m {
		out[k] = clone_deep(v)
	}
	for key in keys {
		parts := key.split('.')
		if parts.len == 1 {
			out.delete(key)
			continue
		}
		out = omit_path(out, parts)
	}
	return out
}

// omit_path — карта без значения по пути.
//
// Новая карта вместо мутации клона: `clone()` у карты поверхностный, и V
// запрещает писать в слот, пришедший из неизменяемого значения
// (`out aliases mutable data from an immutable value`).
fn omit_path(m map[string]Dyn, parts []string) map[string]Dyn {
	if parts.len == 0 {
		return m
	}
	head := parts[0]
	mut out := map[string]Dyn{}
	for k, v in m {
		if k != head {
			out[k] = v
			continue
		}
		if parts.len == 1 {
			// ключ удаляем
			continue
		}
		out[k] = omit_nested(v, parts[1..])
	}
	return out
}

// omit_nested — удаление по пути во вложенном значении.
fn omit_nested(v Dyn, parts []string) Dyn {
	if v is map[string]Dyn {
		return omit_path(v, parts)
	}
	return v
}

// pick — карта только с перечисленными ключами.
pub fn pick(m map[string]Dyn, keys []string) map[string]Dyn {
	mut out := map[string]Dyn{}
	for k in keys {
		if k in m {
			out[k] = m[k]
		}
	}
	return out
}

// clone_deep — глубокое копирование карт/массивов.
pub fn clone_deep(v Dyn) Dyn {
	if v is map[string]Dyn {
		mut out := map[string]Dyn{}
		for k, val in v {
			out[k] = clone_deep(val)
		}
		return out
	}
	if v is []Dyn {
		mut out := []Dyn{cap: v.len}
		for val in v {
			out << clone_deep(val)
		}
		return out
	}
	return v
}

// get_step — один шаг по пути: ключ карты или индекс массива.
fn get_step(cur Dyn, part string) ?Dyn {
	if cur is map[string]Dyn {
		if part in cur {
			return cur[part]
		}
		return none
	}
	if cur is []Dyn {
		idx := part.int()
		if idx < 0 || idx >= cur.len {
			return none
		}
		return cur[idx]
	}
	return none
}

// get — значение по точечному пути (`a.b.c`). none, если путь не найден.
pub fn get(v Dyn, path string) ?Dyn {
	mut cur := v
	for part in path.split('.') {
		if part == '' {
			continue
		}
		cur = get_step(cur, part) or { return none }
	}
	return cur
}

// is_equal — глубокое сравнение (порт `_.isEqual` для JSON-подобных значений).
pub fn is_equal(a Dyn, b Dyn) bool {
	if a is map[string]Dyn && b is map[string]Dyn {
		if a.len != b.len {
			return false
		}
		for k, av in a {
			bv := b[k] or { return false }
			if !is_equal(av, bv) {
				return false
			}
		}
		return true
	}
	if a is []Dyn && b is []Dyn {
		if a.len != b.len {
			return false
		}
		for i in 0 .. a.len {
			if !is_equal(a[i], b[i]) {
				return false
			}
		}
		return true
	}
	if a is string && b is string {
		return a == b
	}
	if a is bool && b is bool {
		return a == b
	}
	if a is int && b is int {
		return a == b
	}
	if a is i64 && b is i64 {
		return a == b
	}
	if a is f64 && b is f64 {
		return a == b
	}
	return '${a}' == '${b}'
}

// is_truthy — приведение к bool по правилам JS.
pub fn is_truthy(v Dyn) bool {
	if v is bool {
		return v
	}
	if v is int {
		return v != 0
	}
	if v is i64 {
		return v != 0
	}
	if v is f64 {
		return v != 0.0
	}
	if v is string {
		return v != ''
	}
	if v is map[string]Dyn {
		return v.len > 0
	}
	if v is []Dyn {
		return v.len > 0
	}
	return true
}

// pad_start — дополняет строку слева до длины `length`.
pub fn pad_start(s string, length int, pad string) string {
	if s.len >= length || pad == '' {
		return s
	}
	mut out := s
	for out.len < length {
		out = pad + out
	}
	return out
}

// pad_end — дополняет строку справа до длины `length`.
pub fn pad_end(s string, length int, pad string) string {
	if s.len >= length || pad == '' {
		return s
	}
	mut out := s
	for out.len < length {
		out = out + pad
	}
	return out
}

// repeat — повторяет строку `n` раз.
pub fn repeat(s string, n int) string {
	if n <= 0 {
		return ''
	}
	return s.repeat(n)
}

// flat_map — применяет функцию и склеивает результаты.
pub fn flat_map(arr []Dyn, f fn (Dyn) []Dyn) []Dyn {
	mut out := []Dyn{}
	for v in arr {
		out << f(v)
	}
	return out
}

// remove_where — удаляет элементы, удовлетворяющие предикату; возвращает удалённые.
pub fn remove_where(mut arr []Dyn, pred fn (Dyn) bool) []Dyn {
	mut removed := []Dyn{}
	mut kept := []Dyn{cap: arr.len}
	for v in arr {
		if pred(v) {
			removed << v
		} else {
			kept << v
		}
	}
	unsafe {
		arr = kept
	}
	return removed
}

// uniq_by — убирает дубликаты по ключу, сохраняя порядок.
pub fn uniq_by(arr []Dyn, key fn (Dyn) string) []Dyn {
	mut seen := map[string]bool{}
	mut out := []Dyn{}
	for v in arr {
		k := key(v)
		if k in seen {
			continue
		}
		seen[k] = true
		out << v
	}
	return out
}

// uniq_with — убирает дубликаты по предикату равенства, сохраняя порядок.
pub fn uniq_with(arr []Dyn, eq fn (Dyn, Dyn) bool) []Dyn {
	mut out := []Dyn{}
	for v in arr {
		mut dup := false
		for o in out {
			if eq(v, o) {
				dup = true
				break
			}
		}
		if !dup {
			out << v
		}
	}
	return out
}
