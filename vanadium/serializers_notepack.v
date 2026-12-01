module vanadium

// Порт `src/serializers/notepack.js` из MoleculerJS.
//
// В оригинале используется npm-пакет `notepack.io` — это ещё одна реализация
// MessagePack, совместимая по проводу с `msgpack5` для базовых типов.
// Поэтому здесь переиспользуется кодек из `vanadium/serializers_msgpack.v`,
// а файл добавляет только сам класс сериализатора и специфику notepack:
// `Buffer` кодируется как bin, объекты — как карты, а ключи объектов
// кодируются строкой (notepack.io кодирует ключи-строки напрямую).
//
// Отличия от оригинала:
//   * внешней зависимости нет — кодек свой (см. `serializers_msgpack.v`);
//   * `undefined` в V нет (отсутствующий ключ — отсутствие пары);
//   * ext-типы notepack.io не поддерживаются: неизвестный код → ошибка
//     `INVALID_PACKET_DATA`.
//
// TODO(port): notepack.io поддерживает `Date`/`RegExp`/`undefined`/`BigInt`
// через ext-типы; для протокола Moleculer они не нужны.

// NotepackSerializer — сериализатор notepack.io.
pub struct NotepackSerializer {
	Serializer
}

// new_notepack_serializer — конструктор `new NotepackSerializer()`.
pub fn new_notepack_serializer() NotepackSerializer {
	return NotepackSerializer{
		Serializer: new_serializer(none)
	}
}

// serialize — объект → байты MessagePack (notepack-совместимые).
pub fn (s &NotepackSerializer) serialize(obj map[string]Dyn, typ string) ![]u8 {
	_ = typ
	return msgpack_encode(Dyn(obj))
}

// deserialize — байты MessagePack → объект.
pub fn (s &NotepackSerializer) deserialize(buf []u8, typ string) !map[string]Dyn {
	_ = typ
	value := msgpack_decode(buf)!
	if value is map[string]Dyn {
		return value
	}
	return IError(moleculer_error('Invalid Notepack: object expected', 500,
		'INVALID_PACKET_DATA', map[string]Dyn{}))
}
