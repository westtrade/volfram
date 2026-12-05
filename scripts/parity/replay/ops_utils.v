// Резолверы для `src/utils.js` MoleculerJS.
//
// Каждый резолвер получает уже декодированные аргументы JS-вызова и обязан
// вернуть ровно то, что вернул бы JS. Если в пакете `volfram` нет
// соответствующей функции — операции не должно быть в `impl_list`, иначе
// проигрыватель посчитает её «сверенной», не проверив ничего.
module main

import volfram

// Модули, которые обслуживает эта группа резолверов.
const group_utils_mods = ['utils.js']

// js_is_function — `typeof fn === "function"`.
// Через JSON функцию передать нельзя: захват такие вызовы помечает `skip`,
// поэтому до резолвера доходят только значения, которые функцией не являются.
fn js_is_function(_ volfram.Dyn) bool {
	return false
}

// js_is_promise — `p != null && typeof p.then === "function"`.
// Promise через JSON тоже не передаётся, поэтому любой дошедший аргумент
// (undefined, null, объект без `then`) даёт false.
fn js_is_promise(_ volfram.Dyn) bool {
	return false
}

// js_is_plain_object — прототип равен `Object.prototype` или `null`.
// Все объекты, пришедшие из JSON, — обычные литералы; массивы и примитивы — нет.
fn js_is_plain_object(v volfram.Dyn) bool {
	if v is Undef || v is JsDate || v is JsBuffer || v is JsSpecial {
		return false
	}
	return v is map[string]volfram.Dyn
}

// js_is_date — `d instanceof Date && !Number.isNaN(d.getTime())`.
fn js_is_date(v volfram.Dyn) bool {
	if v is JsDate {
		return v.s != ''
	}
	return false
}

// js_get_constructor_name — `obj.constructor.name`, для null/undefined — undefined.
fn js_get_constructor_name(v volfram.Dyn) string {
	match v {
		Undef { return 'undefined' }
		JsDate { return 'Date' }
		JsBuffer { return 'Buffer' }
		JsSpecial { return 'Number' }
		string { return 'String' }
		bool { return 'Boolean' }
		int, i64, f64 { return 'Number' }
		[]volfram.Dyn { return 'Array' }
		map[string]volfram.Dyn {
			// Класс-инстанс в аргументе: захват кладёт имя конструктора в
			// служебный `__ctor` (маркер `t: "instance"` в
			// `scripts/parity/recorder.js`).
			if c := v['__ctor'] {
				if c is string {
					return c
				}
			}
			return 'Object'
		}
		else { return 'Object' }
	}
}

// js_flatten — `[].concat(...arr)`; V-версия принимает `[][]volfram.Dyn`, поэтому
// приводим внешний уровень к массиву массивов.
fn js_flatten(v volfram.Dyn) []volfram.Dyn {
	if v !is []volfram.Dyn {
		return []volfram.Dyn{}
	}
	mut groups := [][]volfram.Dyn{cap: v.len}
	for item in v {
		if item is []volfram.Dyn {
			groups << item
		} else {
			groups << [item]
		}
	}
	return volfram.flatten(groups)
}

fn op_utils(op string, args []volfram.Dyn, self volfram.Dyn) !volfram.Dyn {
	_ = self
	a0 := if args.len > 0 { args[0] } else { Undef{} }
	match op {
		// impl: utils.js|isFunction
		'isFunction' { return js_is_function(a0) }
		// impl: utils.js|isString
		'isString' { return volfram.is_string(a0) }
		// impl: utils.js|isObject
		'isObject' {
			// `undefined` в порте не представлен: маркер Undef{} живёт только
			// в проигрывателе, а JS на undefined отвечает false.
			if a0 is Undef {
				return false
			}
			if a0 is JsSpecial {
				// NaN/Infinity — числа, а не объекты.
				return false
			}
			return volfram.is_object(a0)
		}
		// impl: utils.js|isPlainObject
		'isPlainObject' { return js_is_plain_object(a0) }
		// impl: utils.js|isDate
		'isDate' { return js_is_date(a0) }
		// impl: utils.js|isPromise
		'isPromise' { return js_is_promise(a0) }
		// impl: utils.js|getConstructorName
		'getConstructorName' { return js_get_constructor_name(a0) }
		// impl: utils.js|flatten
		'flatten' { return js_flatten(a0) }
		// impl: utils.js|humanize
		'humanize' {
			if a0 is Undef {
				return volfram.humanize(none)
			}
			if a0 is int {
				return volfram.humanize(f64(a0))
			}
			if a0 is f64 {
				return volfram.humanize(a0)
			}
			if a0 is i64 {
				return volfram.humanize(f64(a0))
			}
			return volfram.humanize(none)
		}
		// impl: utils.js|removeFromArray
		'removeFromArray' {
			if a0 !is []volfram.Dyn {
				return a0
			}
			mut list := []volfram.Dyn{}
			if a0 is []volfram.Dyn {
				list << a0
			}
			if args.len > 1 {
				// `arr.indexOf(item)` — строгое равенство, то есть для
				// объектов сравнение по ссылке (`references/moleculer/src/utils.js:145-151`).
				// Через провод ссылка не едет, поэтому объекты и массивы
				// никогда не совпадают и не удаляются.
				target := args[1]
				mut idx := -1
				if js_is_primitive(target) {
					for i, item in list {
						if js_strict_equal(item, target) {
							idx = i
							break
						}
					}
				}
				if idx >= 0 {
					list.delete(idx)
				}
			}
			return list
		}
		// impl: utils.js|uniq
		'uniq' {
			if a0 !is []volfram.Dyn {
				return a0
			}
			// JS uniq сравнивает значения по типу: 1 и "1" — разные элементы,
			// а null и undefined — тоже. Поэтому ключом служит canon, а не строка.
			mut seen := map[string]bool{}
			mut out := []volfram.Dyn{cap: a0.len}
			for item in a0 {
				key := canon(item)
				if key in seen {
					continue
				}
				seen[key] = true
				out << item
			}
			return out
		}
		// impl: utils.js|match
		'match' {
			if args.len < 2 {
				return false
			}
			return volfram.match(str_of(a0), str_of(args[1]))
		}
		// impl: utils.js|dotSet
		'dotSet' {
			mut obj := map[string]volfram.Dyn{}
			if a0 is map[string]volfram.Dyn {
				obj = a0.clone()
			}
			if args.len < 3 {
				return obj
			}
			// JS бросает, если по пути уже лежит не объект: не глотаем ошибку.
			volfram.dot_set(mut obj, str_of(args[1]), args[2])!
			return obj
		}
		// impl: utils.js|safetyObject
		'safetyObject' { return volfram.safety_object(a0) }
		// impl: utils.js|parseByteString
		'parseByteString' {
			// JS на неразборчивой строке возвращает null, а не бросает.
			parsed := volfram.parse_byte_string(a0) or { return volfram.null_value() }
			return parsed
		}
		else { return error('нет резолвера') }
	}
}

// str_of — строковое представление аргумента для функций, ждущих строку.
fn str_of(v volfram.Dyn) string {
	if v is string {
		return v
	}
	// null/undefined в JS-поле строки означают «не задано», а не текст
	// "null": `String(null)` в порт попадать не должен.
	if v is volfram.NullValue || v is Undef {
		return ''
	}
	return canon(v)
}

// is_nondeterministic — операции, значение которых зависит от машины,
// времени или ГПСЧ: сверяем только форму результата (см. `nondet_ok`).
fn is_nondeterministic(mod string, op string) bool {
	if mod != 'utils.js' {
		return false
	}
	return op in ['generateToken', 'getNodeID', 'getIpList', 'random', 'randomInt', 'deprecate',
		'makeDirs', 'clearRequireCache']
}

// js_is_primitive — примитив ли это (всё, кроме объекта, массива и функции).
fn js_is_primitive(v volfram.Dyn) bool {
	return v is string || v is int || v is i64 || v is f64 || v is bool || v is JsSpecial
		|| volfram.is_null(v)
}

// utils_num — число из `Dyn` (в JSON все числа приходят как f64).
fn utils_num(v volfram.Dyn) ?f64 {
	if v is f64 {
		return v
	}
	if v is int {
		return f64(v)
	}
	if v is i64 {
		return f64(v)
	}
	return none
}

// js_strict_equal — `===` для примитивов: числа сравниваются как числа,
// строки как строки, `null`/`undefined` равны только сами себе.
fn js_strict_equal(a volfram.Dyn, b volfram.Dyn) bool {
	if a is string && b is string {
		return a == b
	}
	if a is bool && b is bool {
		return a == b
	}
	if volfram.is_null(a) || volfram.is_null(b) {
		return volfram.is_null(a) && volfram.is_null(b)
	}
	if na := utils_num(a) {
		if nb := utils_num(b) {
			return na == nb
		}
	}
	return false
}

// is_nondeterministic_utils — предикат с доступом к аргументам вызова.
fn is_nondeterministic_utils(mod string, op string, args []volfram.Dyn) bool {
	_ = mod
	// `removeFromArray(arr, item)` ищет элемент через `arr.indexOf(item)`,
	// то есть по ССЫЛКЕ (`references/moleculer/src/utils.js:145-151`). Провод
	// ссылку не несёт: `removeFromArray(arr, {a:1})` и
	// `removeFromArray(arr, arr[2])` выглядят в снимке одинаково, хотя первый
	// массив не меняет, а второй удаляет элемент. Класс — identity-limit
	// (`references/moleculer/test/unit/utils.spec.js:161-168`).
	if op == 'removeFromArray' {
		if args.len < 2 {
			return false
		}
		item := args[1]
		return item is map[string]volfram.Dyn || item is []volfram.Dyn
	}
	if op != 'safetyObject' {
		return false
	}
	// Конечный лимит задан?
	opts := if args.len > 1 { utils_obj(args[1]) } else { map[string]volfram.Dyn{} }
	limit := utils_num(opts['maxSafeObjectSize'] or { volfram.Dyn(0.0) }) or { 0.0 }
	if limit <= 0.0 {
		return false
	}
	// Внутри есть непереданные значения (Set/Map/функции)?
	return utils_has_omitted(args[0], 0)
}

// utils_obj — карта из `Dyn` (пустая, если это не карта).
fn utils_obj(v volfram.Dyn) map[string]volfram.Dyn {
	if v is map[string]volfram.Dyn {
		return v
	}
	return map[string]volfram.Dyn{}
}

// utils_has_omitted — есть ли в значении маркер непереданных ключей.
fn utils_has_omitted(v volfram.Dyn, depth int) bool {
	if depth > 6 {
		return false
	}
	if v is map[string]volfram.Dyn {
		if '__omitted' in v {
			return true
		}
		for _, item in v {
			if utils_has_omitted(item, depth + 1) {
				return true
			}
		}
	}
	if v is []volfram.Dyn {
		for item in v {
			if utils_has_omitted(item, depth + 1) {
				return true
			}
		}
	}
	return false
}
