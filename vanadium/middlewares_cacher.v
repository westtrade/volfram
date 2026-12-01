module vanadium

// Порт `src/middlewares/cacher.js` (11 строк).
//
// Оригинал целиком:
//     module.exports = function CacherMiddleware(broker) {
//         return broker.cacher ? broker.cacher.middleware() : null;
//     };
//
// Т.е. middleware кешера — это просто его собственный `middleware()`: хук
// `localAction`, который смотрит на `action.cache` и кеширует ответ. Здесь
// воспроизведена та же фабрика: если кешера нет — `none` (в JS `null`).
//
// Тип кешера (`CacherBase`, `MemoryCacher`, ...) ещё не перенесён, поэтому
// зависимость выражена интерфейсом `CacherMiddlewareProvider`: любой кешер,
// у которого есть `middleware() ?MiddlewareHooks`, подходит без изменения
// фабрики.
//
// TODO(port): когда появится `CacherBase`, объявить
// `CacherBase implements CacherMiddlewareProvider` (или заменить интерфейс на
// `?&CacherBase`) и добавить `cacher_middleware_with(broker &ServiceBroker)` —
// JS-сигнатуру с брокером.

// CacherMiddlewareProvider — минимальная поверхность кешера, нужная фабрике.
pub interface CacherMiddlewareProvider {
	middleware() ?MiddlewareHooks
}

// cacher_middleware — `CacherMiddleware(broker)` без самого брокера:
// на вход идёт кешер (или `none`), на выходе — его хуки (или `none`).
pub fn cacher_middleware(cacher ?CacherMiddlewareProvider) ?MiddlewareHooks {
	if c := cacher {
		return c.middleware()
	}
	return none
}

// cacher_middleware_named — то же, но с проверкой имени: удобно для логов
// и для отладки конфигурации брокера.
pub fn cacher_middleware_named(name string, cacher ?CacherMiddlewareProvider) ?MiddlewareHooks {
	mut hooks := cacher_middleware(cacher) or { return none }
	if hooks.name == '' {
		hooks.name = if name != '' { name } else { 'Cacher' }
	}
	return hooks
}
