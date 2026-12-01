module vanadium

// Тесты поведения `middlewares_cacher.v` (порт `src/middlewares/cacher.js`).
//
// JS-оригинал целиком:
//     module.exports = function CacherMiddleware(broker) {
//         return broker.cacher ? broker.cacher.middleware() : null;
//     };
// Проверяем: без кешера — `none`, с кешером — ровно его хуки, и что фабрика
// не подменяет имя, если кешер его задал.

// FakeCacher — минимальная подставка кешера: только `middleware()`.
@[heap]
struct FakeCacher {
	hooks ?MiddlewareHooks
}

fn (c &FakeCacher) middleware() ?MiddlewareHooks {
	return c.hooks
}

fn test_cacher_middleware_without_cacher_returns_none() {
	// JS: `broker.cacher ? ... : null` — кешера нет, middleware нет.
	assert cacher_middleware(none) == none
}

fn test_cacher_middleware_returns_cacher_hooks() {
	fake := &FakeCacher{
		hooks: MiddlewareHooks{
			name: 'Memory'
		}
	}
	hooks := cacher_middleware(CacherMiddlewareProvider(fake)) or {
		panic('expected hooks')
	}
	assert hooks.name == 'Memory'
}

fn test_cacher_middleware_cacher_without_hooks_returns_none() {
	fake := &FakeCacher{}
	assert cacher_middleware(CacherMiddlewareProvider(fake)) == none
}

fn test_cacher_middleware_named_keeps_cacher_name() {
	fake := &FakeCacher{
		hooks: MiddlewareHooks{
			name: 'MemoryLRU'
		}
	}
	hooks := cacher_middleware_named('Fallback', CacherMiddlewareProvider(fake)) or {
		panic('expected hooks')
	}
	assert hooks.name == 'MemoryLRU'
}

fn test_cacher_middleware_named_fills_empty_name() {
	fake := &FakeCacher{
		hooks: MiddlewareHooks{}
	}
	hooks := cacher_middleware_named('Custom', CacherMiddlewareProvider(fake)) or {
		panic('expected hooks')
	}
	assert hooks.name == 'Custom'
}

fn test_cacher_middleware_named_default_name() {
	fake := &FakeCacher{
		hooks: MiddlewareHooks{}
	}
	hooks := cacher_middleware_named('', CacherMiddlewareProvider(fake)) or {
		panic('expected hooks')
	}
	assert hooks.name == 'Cacher'
}

fn test_cacher_middleware_named_without_cacher() {
	assert cacher_middleware_named('Custom', none) == none
}
