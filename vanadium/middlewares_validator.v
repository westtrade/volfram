module vanadium

// Порт `references/moleculer/src/middlewares/validator.js` (17 строк).
//
// JS-фабрика предельно тонкая:
//
//   module.exports = function ValidatorMiddleware(broker) {
//       if (broker.validator && isFunction(broker.validator.middleware))
//           return broker.validator.middleware(broker);
//       return null;
//   };
//
// То есть middleware проверки параметров создаёт сам валидатор, а фабрика лишь
// находит его у брокера и вызывает. Сама проверка живёт в
// `vanadium/validators_base.v` (`ValidatorBase.middleware()` /
// `middleware_with()`), здесь она не дублируется.
//
// Отличия от JS:
//   * вместо `null` — `?Middleware` (`none`);
//   * `broker.validator` в V — `Dyn`: брокер (`ServiceBroker`) не портирован,
//     поэтому валидатор ищется как ключ `"validator"` в карте брокера. Значение
//     может быть `ValidatorBase` (вызывается его `middleware(broker)`) либо
//     `ValidatorRef` с готовой «функцией middleware» (JS:
//     `isFunction(broker.validator.middleware)`). Функции в `Dyn` не помещаются
//     (V: "function does not implement interface"), поэтому ссылка на валидатор —
//     структура `ValidatorRef`, а не голая функция;
//   * `isFunction` заменён проверкой `ValidatorMiddlewareFn != unsafe { nil }`.
//
// TODO(port): когда появится `ServiceBroker`, добавить в него поле
// `validator ?ValidatorRef` и типизированную перегрузку
// `validator_middleware_for_broker(broker &ServiceBroker)`, чтобы вызов был
// прямым, как `broker.validator.middleware(broker)`.

// ValidatorMiddlewareFn — «метод middleware» валидатора
// (JS: `broker.validator.middleware`). Получает брокер, возвращает middleware.
pub type ValidatorMiddlewareFn = fn (broker Dyn) Middleware

// ValidatorRef — ссылка на валидатор для `broker.validator`.
//
// Нужна потому, что функция не реализует интерфейс `Dyn`; структуру же можно
// положить в карту брокера и достать обратно.
pub struct ValidatorRef {
pub mut:
	// middleware_fn — JS `validator.middleware` (если у валидатора есть свой
	// метод middleware, он важнее базового класса).
	middleware_fn ValidatorMiddlewareFn = unsafe { nil }
	// base — базовый валидатор (JS: `validator instanceof BaseValidator`).
	base ?ValidatorBase
}

// validator_ref_from_fn — ссылка на валидатор с готовой функцией middleware.
pub fn validator_ref_from_fn(f ValidatorMiddlewareFn) ValidatorRef {
	return ValidatorRef{
		middleware_fn: f
	}
}

// validator_ref_from_base — ссылка на базовый валидатор.
pub fn validator_ref_from_base(v ValidatorBase) ValidatorRef {
	return ValidatorRef{
		base: v
	}
}

// is_valid — ссылка работоспособна
// (JS: `broker.validator && isFunction(broker.validator.middleware)`).
pub fn (r &ValidatorRef) is_valid() bool {
	if r.middleware_fn != unsafe { nil } {
		return true
	}
	return r.base != none
}

// validator_of — найти валидатор у брокера: `broker.validator` в JS.
//
// Принимает:
//   * карту брокера с ключом `"validator"` (значение — `ValidatorBase` или
//     `ValidatorRef`);
//   * сам валидатор (`ValidatorBase`/`ValidatorRef`) — возвращает его как есть
//     (удобно в тестах и при передаче «брокера-заглушки»);
//   * всё остальное — `none`.
pub fn validator_of(broker Dyn) ?ValidatorRef {
	if broker is ValidatorBase {
		return validator_ref_from_base(broker)
	}
	if broker is ValidatorRef {
		return broker
	}
	if broker is map[string]Dyn {
		v := broker['validator'] or { return none }
		if v is ValidatorBase {
			return validator_ref_from_base(v)
		}
		if v is ValidatorRef {
			return v
		}
	}
	return none
}

// has_validator — есть ли у брокера рабочий валидатор.
pub fn has_validator(broker Dyn) bool {
	ref := validator_of(broker) or { return false }
	return ref.is_valid()
}

// validator_middleware — фабрика middleware `"Validator"` (порт JS-модуля).
//
// `none` — у брокера нет валидатора (JS: `return null`), и вызывающая сторона
// просто не добавляет middleware в список.
pub fn validator_middleware(broker Dyn) ?Middleware {
	ref := validator_of(broker) or { return none }
	return validator_ref_middleware(ref, broker)
}

// validator_ref_middleware — вызвать `middleware(broker)` у валидатора.
//
// Порядок как в JS: сначала собственный `validator.middleware`, затем
// базовый класс `ValidatorBase.middleware()`.
pub fn validator_ref_middleware(ref ValidatorRef, broker Dyn) ?Middleware {
	if ref.middleware_fn != unsafe { nil } {
		return ref.middleware_fn(broker)
	}
	if base := ref.base {
		return base.middleware(broker)
	}
	return none
}

// validator_middleware_or_none — вариант для списка middleware: `[]Middleware`
// из нуля или одного элемента, чтобы вызывающий код не разбирал `?Middleware`.
pub fn validator_middleware_or_none(broker Dyn) []Middleware {
	mut out := []Middleware{}
	if mw := validator_middleware(broker) {
		out << mw
	}
	return out
}

// validator_middleware_from — фабрика из явной ссылки на валидатор
// (без поиска по брокеру-карте).
pub fn validator_middleware_from(validator ValidatorRef, broker Dyn) ?Middleware {
	return validator_ref_middleware(validator, broker)
}
