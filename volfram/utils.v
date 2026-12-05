module volfram

// Порт `src/utils.js` из MoleculerJS.
//
// Отличия от оригинала, неизбежные в V:
//   * нет `typeof fn === "function"` — в V функции не являются значениями-объектами,
//     поэтому is_function/polyfill_promise/promise_all_control/clear_require_cache не переносятся;
//   * нет прототипов — get_constructor_name/is_inherited_class заменены на проверку `is`/`as`;
//   * Promises отсутствуют — is_promise всегда false.

import os
import rand
import time

const units = ['h', 'm', 's', 'ms', 'μs', 'ns']
const divisors = [60 * 60 * 1000.0, 60 * 1000.0, 1000.0, 1.0, 1e-3, 1e-6]

const byte_multipliers = {
	'b': 1.0
	'kb': 1024.0
	'mb': 1048576.0
	'gb': 1073741824.0
	'tb': 1099511627776.0
	'pb': 1125899906842624.0
}

// ── Проверки типов ──────────────────────────────────────────────────────────

// is_string — значение является строкой.
pub fn is_string(v Dyn) bool {
	return v is string
}

// is_object — значение является непустым объектом (картой, массивом или структурой).
// Явный `null` объектом не считается: в JS `isObject(null) === false`, а
// `NullValue` — это маркер null, а не структура данных.
pub fn is_object(v Dyn) bool {
	if v is NullValue {
		return false
	}
	return v !is string && v !is int && v !is i64 && v !is f64 && v !is bool
}

// is_map — значение является картой строк.
pub fn is_map(v Dyn) bool {
	return v is map[string]Dyn
}

// is_array — значение является массивом.
pub fn is_array(v Dyn) bool {
	return v is []Dyn
}

// is_date — в V нет Date; принимаем time.Time.
pub fn is_date(v Dyn) bool {
	return v is time.Time
}

// flatten — склеивает массив массивов в один массив.
pub fn flatten(arr [][]Dyn) []Dyn {
	mut out := []Dyn{cap: arr.len}
	for a in arr {
		out << a
	}
	return out
}

// ── Время и идентификаторы ──────────────────────────────────────────────────

// humanize — «1h», «3m», «250ms», «now». null → «?».
pub fn humanize(milli ?f64) string {
	m := milli or { return '?' }
	for i in 0 .. divisors.len {
		val := m / divisors[i]
		if val >= 1.0 {
			return '${int(val)}${units[i]}'
		}
	}
	return 'now'
}

// generate_token — быстрый UUID v4 (аналог generateToken из utils.js).
pub fn generate_token() string {
	h := '${rand.u32():08x}${rand.u32():08x}${rand.u32():08x}${rand.u32():08x}'
	// 8-4-4-4-12, версия 4 в третьей группе
	return '${h[0..8]}-${h[8..12]}-4${h[13..16]}-${h[16..20]}-${h[20..32]}'
}

// get_node_id — hostname в нижнем регистре плюс PID процесса.
pub fn get_node_id() string {
	host := os.hostname() or { 'localhost' }
	return '${host.to_lower()}-${os.getpid()}'
}

// get_ip_list — список IPv4-адресов машины. Если внешних нет — локальные.
pub fn get_ip_list() []string {
	mut list := []string{}
	mut ilist := []string{}
	// V не умеет перечислять интерфейсы в stdlib — используем системную утилиту.
	res := os.execute('hostname -I')
	if res.exit_code == 0 {
		for ip in res.output.trim_space().split(' ') {
			if ip == '' || ip.contains(':') {
				continue
			}
			if ip.starts_with('127.') {
				ilist << ip
			} else {
				list << ip
			}
		}
	}
	if list.len > 0 {
		return list
	}
	if ilist.len > 0 {
		return ilist
	}
	return ['127.0.0.1']
}

// ── Массивы ─────────────────────────────────────────────────────────────────

// remove_from_array — удаляет первое вхождение элемента, возвращает новый массив.
pub fn remove_from_array(arr []string, item string) []string {
	mut out := []string{}
	mut removed := false
	for v in arr {
		if !removed && v == item {
			removed = true
			continue
		}
		out << v
	}
	return out
}

// uniq — убирает дубликаты, сохраняя порядок.
pub fn uniq(arr []string) []string {
	mut seen := map[string]bool{}
	mut out := []string{}
	for v in arr {
		if v in seen {
			continue
		}
		seen[v] = true
		out << v
	}
	return out
}

// ── Случайные числа ─────────────────────────────────────────────────────────

// random — случайное число с плавающей точкой между границами включительно.
pub fn random(a f64, b f64) f64 {
	lower := if a < b { a } else { b }
	upper := if a > b { a } else { b }
	return lower + f64(rand.u32()) / f64(0xFFFFFFFF) * (upper - lower)
}

// random_int — случайное целое между границами включительно.
pub fn random_int(a int, b int) int {
	lower := if a < b { a } else { b }
	upper := if a > b { a } else { b }
	if upper == lower {
		return lower
	}
	return lower + int(rand.u32() % u32(upper - lower + 1))
}

// ── Сопоставление имён ──────────────────────────────────────────────────────

// match — сопоставление имени действия/события с шаблоном.
// Поддерживает `*` (один сегмент), `**` (любое число сегментов) и `?` (один символ).
pub fn match(text string, pattern string) bool {
	// Простые шаблоны без `?`.
	if !pattern.contains('?') {
		first_star := pattern.index('*') or { -1 }
		if first_star == -1 {
			return pattern == text
		}
		len := pattern.len
		// "prefix**"
		if len > 2 && pattern.ends_with('**') && first_star == len - 2 {
			prefix := pattern[..len - 2]
			return text.starts_with(prefix)
		}
		// "prefix*"
		if len > 1 && pattern.ends_with('*') && first_star == len - 1 {
			prefix := pattern[..len - 1]
			if text.starts_with(prefix) {
				// JS: `text.indexOf(".", len)` — поиск начинается с длины
				// ИСХОДНОГО шаблона (`len`), а не префикса без звёздочки.
				if text.len <= len {
					return true
				}
				return !text[len..].contains('.')
			}
			return false
		}
		// "*" — только один сегмент без точки
		if len == 1 && first_star == 0 {
			return !text.contains('.')
		}
		// "**" — всё
		if len == 2 && first_star == 0 && (pattern.last_index('*') or { -1 }) == 1 {
			return true
		}
	}

	// Сложные шаблоны разбираются собственным сопоставителем, а не vlib-regex.
	//
	// Причина: `regex_opt` в vlib 0.5.2 некорректно обрабатывает классы после
	// квантификатора — `^[^.]*[.]cc$` совпадает с `a.b.cc`, а `^a\\..*$`
	// падает с `err_consecutive_dots`. Семантика JS-версии (подстановки
	// `?`→`.`, `*`→`[^\.]*`, `**`→`.*`) выражается напрямую.
	return match_tokens(text, tokenize_pattern(pattern))
}

// MatchTokKind — вид токена шаблона.
enum MatchTokKind {
	lit  // обычный символ
	any  // `.` в шаблоне: любой символ, как в JS-regex
	one  // `?`: ровно один символ
	seg  // `*`: любая последовательность без точки
	deep // `**`: любая последовательность, включая точки
}

struct MatchTok {
	kind MatchTokKind
	ch   u8
}

// tokenize_pattern — разбирает шаблон в токены.
fn tokenize_pattern(pattern string) []MatchTok {
	mut toks := []MatchTok{cap: pattern.len}
	mut i := 0
	for i < pattern.len {
		c := pattern[i]
		// `$` в начале JS-версия экранирует, то есть он литерален.
		if c == `*` {
			if i + 1 < pattern.len && pattern[i + 1] == `*` {
				toks << MatchTok{ kind: .deep }
				i += 2
			} else {
				toks << MatchTok{ kind: .seg }
				i++
			}
			continue
		}
		if c == `?` {
			toks << MatchTok{ kind: .one }
			i++
			continue
		}
		if c == `.` {
			toks << MatchTok{ kind: .any }
			i++
			continue
		}
		toks << MatchTok{ kind: .lit, ch: c }
		i++
	}
	return toks
}

// match_tokens — полное (анкорированное) сопоставление текста с токенами.
fn match_tokens(text string, toks []MatchTok) bool {
	mut memo := map[i64]i8{}
	return match_tokens_at(text, toks, 0, 0, mut memo)
}

fn match_tokens_at(text string, toks []MatchTok, ti int, si int, mut memo map[i64]i8) bool {
	key := i64(ti) * i64(text.len + 1) + i64(si)
	if cached := memo[key] {
		return cached == 1
	}
	mut result := false
	if ti == toks.len {
		result = si == text.len
	} else {
		tok := toks[ti]
		match tok.kind {
			.lit {
				result = si < text.len && text[si] == tok.ch
					&& match_tokens_at(text, toks, ti + 1, si + 1, mut memo)
			}
			.any, .one {
				result = si < text.len && match_tokens_at(text, toks, ti + 1, si + 1, mut memo)
			}
			.seg {
				// Пустое совпадение и любое число символов до ближайшей точки.
				mut k := si
				for {
					if match_tokens_at(text, toks, ti + 1, k, mut memo) {
						result = true
						break
					}
					if k >= text.len || text[k] == `.` {
						break
					}
					k++
				}
			}
			.deep {
				mut k := si
				for k <= text.len {
					if match_tokens_at(text, toks, ti + 1, k, mut memo) {
						result = true
						break
					}
					k++
				}
			}
		}
	}
	memo[key] = if result { i8(1) } else { i8(2) }
	return result
}

// ── Предупреждения ──────────────────────────────────────────────────────────

// deprecate — печатает предупреждение об устаревшем API.
// В отличие от JS-версии не дедуплицирует: глобальное состояние в V требует
// флага `-enable-globals`, а предупреждение и так выводится в stderr.
pub fn deprecate(msg string) {
	eprintln('\x1b[33m\x1b[1mDeprecationWarning: ${msg}\x1b[0m')
}

// ── Структуры данных ────────────────────────────────────────────────────────

// dot_set — устанавливает значение по точечному пути (`a.b.c`), создавая вложенные карты.
pub fn dot_set(mut obj map[string]Dyn, path string, value Dyn) ! {
	parts := path.split('.')
	part := parts[0]
	if parts.len > 1 {
		mut child := map[string]Dyn{}
		if existing := obj[part] {
			if existing is map[string]Dyn {
				child = existing.clone()
			} else if existing is NullValue {
				// JS: `obj[part] == null` заменяется на пустой объект.
			} else {
				return error("Value already set and it's not an object")
			}
		}
		rest := parts[1..].join('.')
		dot_set(mut child, rest, value)!
		obj[part] = child
		return
	}
	obj[path] = value
}

// ── Приведение Dyn к конкретным типам ───────────────────────────────────────
//
// ВАЖНО: оператор `as` для интерфейса `Dyn` → `map[string]Dyn`/`[]Dyn` в V 0.5.2
// генерирует битый C (`invalid initializer`). Поэтому приведение выполняется
// только через проверку `is` (смарткаст), как в этих функциях.

// as_map — приводит Dyn к map[string]Dyn; пустая карта, если тип не совпал.
// as_string_list — привести значение к списку строк (принимает `[]string` и `[]Dyn`).
pub fn as_string_list(v Dyn) []string {
	mut out := []string{}
	if v is []string {
		for item in v {
			out << item
		}
	} else if v is []Dyn {
		for item in v {
			out << as_string(item)
		}
	} else if v is string {
		out << v
	}
	return out
}

pub fn as_map(v Dyn) map[string]Dyn {
	if v is map[string]Dyn {
		return v
	}
	return map[string]Dyn{}
}

// as_array — приводит Dyn к []Dyn; пустой массив, если тип не совпал.
pub fn as_array(v Dyn) []Dyn {
	if v is []Dyn {
		return v
	}
	return []Dyn{}
}

// as_string — приводит Dyn к string; пустая строка, если тип не совпал.
pub fn as_string(v Dyn) string {
	if v is string {
		return v
	}
	return ''
}

// as_int — приводит Dyn к int; 0, если тип не совпал.
// is_numeric_string — целое число со знаком (без дробной части и экспоненты).
pub fn is_numeric_string(s string) bool {
	if s == '' {
		return false
	}
	mut start := 0
	if s[0] == `-` || s[0] == `+` {
		start = 1
	}
	if start >= s.len {
		return false
	}
	for i in start .. s.len {
		if s[i] < `0` || s[i] > `9` {
			return false
		}
	}
	return true
}

// is_float_string — число с плавающей точкой (цифры, одна точка, знак).
pub fn is_float_string(s string) bool {
	if s == '' {
		return false
	}
	mut start := 0
	if s[0] == `-` || s[0] == `+` {
		start = 1
	}
	mut dots := 0
	mut digits := 0
	for i in start .. s.len {
		c := s[i]
		if c == `.` {
			dots++
			if dots > 1 {
				return false
			}
			continue
		}
		if c < `0` || c > `9` {
			return false
		}
		digits++
	}
	return digits > 0
}

pub fn as_int(v Dyn) int {
	if v is int {
		return v
	}
	if v is i64 {
		return int(v)
	}
	if v is f64 {
		return int(v)
	}
	// Числовые строки: JS-код Moleculer активно делает `Number(value)` над
	// значениями из конфига и окружения (например `heartbeatInterval: "15"`).
	if v is string {
		s := (v as string).trim_space()
		if s == '' {
			return 0
		}
		if is_numeric_string(s) {
			return s.int()
		}
		if is_float_string(s) {
			return int(s.f64())
		}
	}
	return 0
}

// as_f64 — приводит Dyn к f64; 0.0, если тип не совпал.
pub fn as_f64(v Dyn) f64 {
	if v is f64 {
		return v
	}
	if v is f32 {
		return f64(v)
	}
	if v is int {
		return f64(v)
	}
	if v is i64 {
		return f64(v)
	}
	return 0.0
}

// as_bool — приводит Dyn к bool; false, если тип не совпал.
pub fn as_bool(v Dyn) bool {
	if v is bool {
		return v
	}
	return false
}

// ── JSON-безопасное представление ───────────────────────────────────────────

// safety_object — убирает функции и циклические ссылки, оставляя JSON-совместимые данные.
pub fn safety_object(v Dyn) Dyn {
	return safe_value(v, 0)
}

fn safe_value(v Dyn, depth int) Dyn {
	if depth > 20 {
		return Dyn('[Circular]')
	}
	if v is map[string]Dyn {
		mut out := map[string]Dyn{}
		for k, val in v {
			out[k] = safe_value(val, depth + 1)
		}
		return out
	}
	if v is []Dyn {
		mut out := []Dyn{cap: v.len}
		for val in v {
			out << safe_value(val, depth + 1)
		}
		return out
	}
	return v
}

// ── Файловая система ────────────────────────────────────────────────────────

// make_dirs — рекурсивно создаёт каталоги.
pub fn make_dirs(p string) ! {
	os.mkdir_all(p)!
}

// ── Размер в байтах ─────────────────────────────────────────────────────────

// parse_byte_string — «1kb» → 1024, «2.5 mb» → 2621440. null при неразборчивой строке.
pub fn parse_byte_string(v Dyn) ?i64 {
	if v is int {
		return i64(v as int)
	}
	if v is i64 {
		return v as i64
	}
	if v is f64 {
		return i64(v as f64)
	}
	if v !is string {
		return none
	}
	s := (v as string).trim_space().to_lower()
	if s == '' {
		return none
	}
	// Отделяем число от единицы измерения.
	mut num_end := 0
	for num_end < s.len {
		c := s[num_end]
		if (c >= `0` && c <= `9`) || c == `.` || c == `-` || c == `+` {
			num_end++
		} else {
			break
		}
	}
	num_part := s[..num_end].trim_space()
	unit_part := s[num_end..].trim_space()
	if num_part == '' {
		return none
	}
	value := num_part.f64()
	unit := if unit_part == '' { 'b' } else { unit_part }
	if unit !in byte_multipliers {
		return none
	}
	return i64(byte_multipliers[unit] * value)
}
