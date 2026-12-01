module vanadium

// AnyValue — обёртка над `Dyn` для функций, которые возвращают произвольное значение
// через `!`.
//
// Зачем обёртка. В V функция `fn f() !Dyn` не может вернуть структурированную ошибку:
// `return IError(some_err)` компилируется, но ошибка «упаковывается» в `Dyn` как
// обычное значение, и вызывающая сторона видит успех. Проверено на V 0.5.2.
//
// Поэтому там, где результат — произвольное значение, используется `!AnyValue`:
//   res := broker.call('users.get', params, opts) or { ...обработка ошибки... }
//   println(res.value)
//
// Там, где результат конкретного типа (`!string`, `!int`, `!Node`), структурированные
// ошибки возвращаются напрямую: `return IError(moleculer_error(...))`.
pub struct AnyValue {
pub mut:
	value Dyn
}

// dyn_of — приведение произвольного интерфейса к `Dyn`.
//
// Нужно там, где значение имеет тип другого интерфейса (например
// `TransitBrokerAPI`): `Dyn(x)` и `mut d := Dyn(b)` cgen печатает как
// `vanadium__Dyn d = b;`, и C не принимает такое (`invalid initializer`),
// а вызов функции `dyn_of(v Dyn) Dyn` компилируется корректно.
pub fn dyn_of(v Dyn) Dyn {
	return v
}

// any_value — создаёт обёртку над значением.
pub fn any_value(v Dyn) AnyValue {
	return AnyValue{
		value: v
	}
}

// str — строковое представление обёрнутого значения.
pub fn (a AnyValue) str() string {
	// НЕ `'${a.value}'`: интерполяция `Dyn` заставляет V генерировать
	// `__v3_autostr_Dyn`, а он рекурсивно раскрывает ВСЕ реализации `Dyn`
	// (244 КБ C только на эту функцию, и рост квадратичный по пакету).
	return dyn_str(a.value)
}

// dyn_str — безопасное строковое представление `Dyn` без autostr.
//
// Разворачиваются только базовые типы; остальное печатается именем типа,
// чтобы не тянуть `__v3_autostr` для каждой структуры пакета.
pub fn dyn_str(v Dyn) string {
	if v is string {
		return v
	}
	if v is int {
		return '${v}'
	}
	if v is i64 {
		return '${v}'
	}
	if v is f64 {
		return '${v}'
	}
	if v is bool {
		return '${v}'
	}
	return type_name_of_dyn(v)
}

// type_name_of_dyn — имя типа для значения в `Dyn`.
fn type_name_of_dyn(v Dyn) string {
	if v is []Dyn {
		return '[]Dyn'
	}
	if v is map[string]Dyn {
		return 'map[string]Dyn'
	}
	if v is []string {
		return '[]string'
	}
	if v is []u8 {
		return '[]u8'
	}
	return 'Dyn'
}
