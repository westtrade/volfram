module vanadium

// Порт `src/serializers/json.js` из MoleculerJS.
//
// JSON-сериализатор: `serialize` = `JSON.stringify`, `deserialize` = `JSON.parse`.
// Опирается на кодировщик/декодировщик `Dyn` из `serializers_base.v`
// (`json_encode_any`/`json_decode_any`), потому что встроенный `json.encode` в
// V 0.5.2 не умеет работать с `Dyn`.
//
// Отличия от оригинала:
//   * вместо `Buffer` — `[]u8`;
//   * `undefined` в V отсутствует: ключ, которого нет в карте, не попадает в
//     JSON (как и в JS); `null` представлен маркером `NullValue`.
//
// В JS `serialize(obj)` не принимает тип пакета. В V у базового сериализатора
// сигнатура с `typ` (он нужен наследникам), поэтому сохранена и здесь —
// параметр игнорируется, как и в JS-версии.

// JSONSerializer — сериализатор по умолчанию.
pub struct JSONSerializer {
	Serializer
}

// new_json_serializer — конструктор `new JSONSerializer()`.
pub fn new_json_serializer() JSONSerializer {
	return JSONSerializer{
		Serializer: new_serializer(none)
	}
}

// serialize — объект → JSON-байты.
pub fn (s &JSONSerializer) serialize(obj map[string]Dyn, typ string) ![]u8 {
	_ = typ
	return json_encode_any(Dyn(obj)).bytes()
}

// deserialize — JSON-байты → объект.
pub fn (s &JSONSerializer) deserialize(buf []u8, typ string) !map[string]Dyn {
	_ = typ
	text := buf.bytestr()
	value := json_decode_any(text)!
	if value is map[string]Dyn {
		return value
	}
	return IError(moleculer_error('Invalid JSON: object expected', 500, 'INVALID_PACKET_DATA',
		map[string]Dyn{}))
}
