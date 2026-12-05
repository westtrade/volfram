module volfram

// Порт `src/serializers/index.js` из MoleculerJS v0.15.2.
//
// В оригинале это реестр классов сериализаторов:
//
//   const Serializers = { Base, JSON, JSONExt, MsgPack, Notepack, CBOR };
//   function resolve(opt) { ... }        // строка / объект / экземпляр → экземпляр
//   function register(name, value) { ... }
//
// Порт:
//   * `serializer_names()` — известные имена (отсортированы, как требует
//     детерминированный вывод: в JS порядок задавал литерал объекта);
//   * `new_serializer_by_name(name, opts)` — фабрика по имени (аналог
//     `new Serializers[n](opts)`), имя сравнивается без учёта регистра;
//   * `resolve_serializer(opt)` — порт `resolve`: строка-имя → экземпляр,
//     `{type, options}` → экземпляр, готовый экземпляр → он же, иначе JSON;
//   * `is_serializer_instance(v)` — аналог `isInheritedClass(opt, Base)`.
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * наследования нет, поэтому «экземпляр базового класса» проверяется
//     перечислением конкретных структур (`is_serializer_instance`);
//   * `resolve` возвращает `!AnyValue`, а не `!Dyn`: структурированная ошибка
//     в `!Dyn` упаковывается как значение (см. `result.v`);
//   * ошибка неизвестного имени — `MoleculerError` с типом `INVALID_SERIALIZER`
//     (в JS это `BrokerOptionsError` с типом `BROKER_OPTIONS_ERROR`); текст
//     сообщения оставлен дословно: `Invalid serializer type '<name>'.`;
//   * `register(name, value)` не перенесён: в V нет глобального изменяемого
//     реестра (`__global` требует `-enable-globals`, а глобальное состояние
//     запрещено правилами порта) — см. TODO(port);
//   * опции (`opt.options`) передаются в конструктор: у JSON-Extended
//     разворачивается `customs`, у CBOR — `useRecords`/`useTag259ForMaps`;
//     остальные сериализаторы, как и в JS, просто сохраняют карту в
//     `Serializer.opts`.
//
// TODO(port): `register(name, value)` — пользовательские сериализаторы по
// имени. Понадобится, когда у брокера появится собственный реестр (поле
// `ServiceBroker`), куда можно положить расширения без глобального состояния.

// index_value_name — строковое представление имени из конфига.
//
// В JS `${opt.type}` печатает число/булево как есть. В V интерполяция `Dyn`
// даёт `Dyn(99)`, поэтому базовые типы разворачиваются явно. Хелпер общий для
// трёх index-файлов (`serializers_index.v`, `strategies_index.v`,
// `validators_index.v`) — они всегда собираются в одном пакете.
pub fn index_value_name(v Dyn) string {
	if v is string {
		return v
	}
	// JS `String(undefined)` — так в сообщении об ошибке (`serializers/index.js`,
	// `String(this.opt)`), а `typeof(v).name` даёт имя V-типа `Undef`.
	if v is Undef {
		return 'undefined'
	}
	if is_null(v) {
		return 'null'
	}
	if v is int {
		return v.str()
	}
	if v is i64 {
		return v.str()
	}
	if v is f64 {
		return v.str()
	}
	if v is bool {
		return v.str()
	}
	return typeof(v).name
}

// serializer_names — имена, известные `resolve_serializer`, по возрастанию.
//
// Порядок — лексикографический (`sort` над `[]string` в V 0.5.2 ненадёжен
// для литералов, поэтому список задан явно и проверяется тестом).
pub fn serializer_names() []string {
	mut names := []string{}
	names << 'Base'
	names << 'CBOR'
	names << 'JSON'
	names << 'JSONExt'
	names << 'MsgPack'
	names << 'Notepack'
	return names
}

// serializer_canonical_name — каноническое имя по имени без учёта регистра
// (порт `getByName`: `n.toLowerCase() == name.toLowerCase()`).
fn serializer_canonical_name(name string) ?string {
	match name.to_lower() {
		'base' { return 'Base' }
		'cbor' { return 'CBOR' }
		'json' { return 'JSON' }
		'jsonext' { return 'JSONExt' }
		'msgpack' { return 'MsgPack' }
		'notepack' { return 'Notepack' }
		else { return none }
	}
}

// is_serializer_instance — значение уже является сериализатором
// (порт `isObject(opt) && isInheritedClass(opt, Serializers.Base)`).
//
// В V наследования нет, поэтому проверяются все конкретные структуры.
pub fn is_serializer_instance(v Dyn) bool {
	return v is Serializer || v is JSONSerializer || v is JSONExtSerializer
		|| v is MsgPackSerializer || v is NotepackSerializer || v is CborSerializer
}

// invalid_serializer_error — `Invalid serializer type '<name>'.`
fn invalid_serializer_error(name string) MoleculerError {
	return moleculer_error("Invalid serializer type '${name}'.", 500, 'INVALID_SERIALIZER', {
		'type': Dyn(name)
	})
}

// new_serializer_by_name — создать сериализатор по имени (`new Serializers[n](opts)`).
//
// Имя сравнивается без учёта регистра, как в JS. Неизвестное имя — ошибка
// `INVALID_SERIALIZER`. `opts` — карта `opt.options` из конфига брокера.
pub fn new_serializer_by_name(name string, opts ?map[string]Dyn) !AnyValue {
	mut options := map[string]Dyn{}
	if o := opts {
		options = o.clone()
	}

	canonical := serializer_canonical_name(name) or {
		return IError(invalid_serializer_error(name))
	}

	match canonical {
		'Base' {
			mut s := new_serializer(none)
			s.opts = options
			return any_value(Dyn(s))
		}
		'JSON' {
			mut s := new_json_serializer()
			s.Serializer.opts = options
			return any_value(Dyn(s))
		}
		'JSONExt' {
			mut s := new_json_ext_serializer(json_ext_options(options))
			s.Serializer.opts = options
			return any_value(Dyn(s))
		}
		'MsgPack' {
			mut s := new_msgpack_serializer()
			s.Serializer.opts = options
			return any_value(Dyn(s))
		}
		'Notepack' {
			mut s := new_notepack_serializer()
			s.Serializer.opts = options
			return any_value(Dyn(s))
		}
		'CBOR' {
			mut s := new_cbor_serializer(cbor_options(options))
			s.Serializer.opts = options
			return any_value(Dyn(s))
		}
		else {
			return IError(invalid_serializer_error(name))
		}
	}
}

// resolve_serializer — порт `resolve(opt)`.
//
//   * готовый сериализатор возвращается как есть;
//   * строка — имя (`'JSON'`, `'msgpack'`, ...), без учёта регистра;
//   * объект `{type, options}` — имя из `type` (по умолчанию `'JSON'`) и
//     опции из `options`;
//   * всё остальное (как и в JS) — `JSONSerializer`.
//
// Ошибка: `INVALID_SERIALIZER`, сообщение — `Invalid serializer type '<name>'.`
pub fn resolve_serializer(opt Dyn) !AnyValue {
	if is_serializer_instance(opt) {
		return any_value(opt)
	}
	if opt is string {
		return new_serializer_by_name(opt, none)
	}
	if opt is map[string]Dyn {
		// `opt.type || "JSON"` из JS: ключа нет — берём JSON.
		typ := opt['type'] or { Dyn('JSON') }
		opts := as_map(opt['options'] or { Dyn(0) })
		if typ is string {
			return new_serializer_by_name(typ, opts)
		}
		return IError(invalid_serializer_error(index_value_name(typ)))
	}
	return new_serializer_by_name('JSON', none)
}

// json_ext_options — `opt.options` → `JSONExtSerializerOptions`.
//
// В JS `customs` — массив объектов с fn-полями; в V это `[]JsonExtCustom`
// (см. `serializers_json_extended.v`). Элементы другого типа игнорируются:
// из конфига-карты fn-поля всё равно не собрать.
fn json_ext_options(m map[string]Dyn) JSONExtSerializerOptions {
	mut customs := []JsonExtCustom{}
	if 'customs' in m {
		for item in as_array(m['customs'] or { Dyn(0) }) {
			if item is JsonExtCustom {
				customs << item
			}
		}
	}
	return JSONExtSerializerOptions{
		customs: customs
	}
}

// cbor_options — `opt.options` → `CborSerializerOptions`.
//
// В оригинале опции по умолчанию `{useRecords: false, useTag259ForMaps: false}`
// задаёт сам `cbor-x`; здесь они же — значения по умолчанию структуры.
fn cbor_options(m map[string]Dyn) CborSerializerOptions {
	mut o := CborSerializerOptions{
		use_records:         false
		use_tag259_for_maps: false
	}
	o.use_records = as_bool(m['useRecords'] or { Dyn(false) })
	o.use_tag259_for_maps = as_bool(m['useTag259ForMaps'] or { Dyn(false) })
	return o
}
