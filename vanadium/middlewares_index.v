module vanadium

// Порт `src/middlewares/index.js` (65 строк) из MoleculerJS v0.15.2.
//
// В JS это обычный объект-карта «имя → фабрика middleware» плюс `register`:
//
//     const Middlewares = {
//         ActionHook: require("./action-hook"),
//         Cacher: require("./cacher"),
//         ...
//         Transmit: { Encryption: ..., Compression: ... },
//         Debugging: { TransitLogger: ..., ActionLogger: ... }
//     };
//     function register(name, value) { Middlewares[name] = value; }
//     module.exports = Object.assign(Middlewares, { register });
//
// Отличия от JS:
//   * вложенные группы (`Transmit.Encryption`, `Debugging.TransitLogger`) в V
//     плоские имена: `'Transmit.Encryption'`, `'Debugging.TransitLogger'` —
//     так `broker.middlewares.add("Transmit.Compression")` работает строкой,
//     как в JS через `_.get`;
//   * в JS любая фабрика вызывается как `mw.call(broker, broker)`. В V у
//     фабрик разные сигнатуры (часть берёт опции, часть — брокер, часть
//     возвращает `!MiddlewareHooks`), поэтому в карте лежат
//     `BuiltinMiddlewareFactory = fn (broker BrokerAPI) Middleware`, а каждая
//     запись — замыкание с дефолтными опциями. Брокер, если фабрике нужен
//     `Dyn`-брокер, передаётся как `Dyn(broker)`;
//   * `register(name, value)` сохраняет JS-семантику: пользовательская
//     регистрация перетирает встроенную с тем же именем.

// BuiltinMiddlewareFactory — фабрика встроенного middleware.
pub type BuiltinMiddlewareFactory = fn (broker BrokerAPI) Middleware

// builtin_middleware_names — имена встроенных middleware в порядке JS-объекта.
//
// Порядок фиксирован и проверяется тестом: он же порядок `names`.
pub fn builtin_middleware_names() []string {
	mut names := []string{}
	names << 'ActionHook'
	names << 'Cacher'
	names << 'Validator'
	names << 'Bulkhead'
	names << 'ContextTracker'
	names << 'CircuitBreaker'
	names << 'Timeout'
	names << 'Retry'
	names << 'Fallback'
	names << 'ErrorHandler'
	names << 'Metrics'
	names << 'Tracing'
	names << 'Debounce'
	names << 'Throttle'
	names << 'HotReload'
	names << 'Transmit.Encryption'
	names << 'Transmit.Compression'
	names << 'Debugging.TransitLogger'
	names << 'Debugging.ActionLogger'
	return names
}

// MiddlewareRegistry — карта «имя → фабрика» (JS-объект `Middlewares`).
@[heap]
pub struct MiddlewareRegistry {
pub mut:
	factories map[string]BuiltinMiddlewareFactory
}

// new_middleware_registry — реестр с встроенными middleware.
pub fn new_middleware_registry() &MiddlewareRegistry {
	mut r := &MiddlewareRegistry{
		factories: map[string]BuiltinMiddlewareFactory{}
	}
	r.factories['ActionHook'] = fn (_ BrokerAPI) Middleware {
		return action_hook_middleware()
	}
	r.factories['Cacher'] = fn (_ BrokerAPI) Middleware {
		// В JS `CacherMiddleware(broker)` возвращает `broker.cacher.middleware()`
		// или `null`. Кешера в `BrokerAPI` нет, поэтому без кешера — `none`;
		// рабочий вариант — `cacher_middleware(broker.cacher)`.
		return Middleware{
			name: 'Cacher'
		}
	}
	r.factories['Validator'] = fn (_ BrokerAPI) Middleware {
		// В JS `ValidatorMiddleware(broker)` читает `broker.validator`.
		// `validator_middleware(broker Dyn)` возвращает `?Middleware`; без
		// валидатора — пустой middleware с именем.
		if mw := validator_middleware(Dyn('')) {
			return mw
		}
		return Middleware{
			name: 'Validator'
		}
	}
	r.factories['Bulkhead'] = fn (_ BrokerAPI) Middleware {
		return bulkhead_middleware()
	}
	r.factories['ContextTracker'] = fn (_ BrokerAPI) Middleware {
		return context_tracker_middleware(&AsyncStorage{})
	}
	r.factories['CircuitBreaker'] = fn (_ BrokerAPI) Middleware {
		return circuit_breaker_middleware()
	}
	r.factories['Timeout'] = fn (_ BrokerAPI) Middleware {
		return timeout_middleware()
	}
	r.factories['Retry'] = fn (_ BrokerAPI) Middleware {
		return retry_middleware()
	}
	r.factories['Fallback'] = fn (_ BrokerAPI) Middleware {
		return fallback_middleware()
	}
	r.factories['ErrorHandler'] = fn (_ BrokerAPI) Middleware {
		return error_handler_middleware()
	}
	r.factories['Metrics'] = fn (_ BrokerAPI) Middleware {
		// В JS `MetricsMiddleware(broker)` читает `broker.metrics`. Реестр
		// метрик в `BrokerAPI` не выражен, поэтому без реестра — пустой
		// middleware; рабочий вариант — `new_metrics_middleware(api).middleware()`.
		return Middleware{
			name: 'Metrics'
		}
	}
	r.factories['Tracing'] = fn (_ BrokerAPI) Middleware {
		return tracing_middleware(TracingOptions{})
	}
	r.factories['Debounce'] = fn (_ BrokerAPI) Middleware {
		return middleware_from_hooks(debounce_middleware())
	}
	r.factories['Throttle'] = fn (_ BrokerAPI) Middleware {
		return middleware_from_hooks(throttle_middleware())
	}
	r.factories['HotReload'] = fn (_ BrokerAPI) Middleware {
		// В JS `HotReloadMiddleware(broker)` возвращает объект хуков
		// (`started`, `serviceStarted`, `stopped`). V-объект
		// `HotReloadMiddleware` те же методы имеет, но как методы структуры,
		// поэтому здесь — middleware с `started`/`stopped` через адаптер.
		return hot_reload_as_middleware(new_hot_reload_middleware(none))
	}
	r.factories['Transmit.Encryption'] = fn (_ BrokerAPI) Middleware {
		// В JS фабрика возвращает `null`, если шифрование не задано.
		if hooks := new_encryption_middleware(EncryptionOptions{}) {
			return middleware_from_hooks(hooks)
		}
		return Middleware{
			name: 'Encryption'
		}
	}
	r.factories['Transmit.Compression'] = fn (_ BrokerAPI) Middleware {
		if hooks := new_compression_middleware(CompressionOptions{}) {
			return middleware_from_hooks(hooks)
		}
		return Middleware{
			name: 'Compression'
		}
	}
	r.factories['Debugging.TransitLogger'] = fn (_ BrokerAPI) Middleware {
		return transit_logger_as_middleware(transit_logger_middleware(TransitLoggerOptions{}))
	}
	r.factories['Debugging.ActionLogger'] = fn (_ BrokerAPI) Middleware {
		return action_logger_as_middleware(action_logger_middleware(ActionLoggerOptions{}))
	}
	return r
}

// register — пользовательская регистрация (JS `register(name, value)`).
// Перетирает встроенную запись с тем же именем, как `Object.assign` в JS.
pub fn (mut r MiddlewareRegistry) register(name string, factory BuiltinMiddlewareFactory) {
	r.factories[name] = factory
}

// has — есть ли middleware с таким именем.
pub fn (r &MiddlewareRegistry) has(name string) bool {
	return name in r.factories
}

// get — фабрика по имени (`?` вместо `undefined`).
pub fn (r &MiddlewareRegistry) get(name string) ?BuiltinMiddlewareFactory {
	return r.factories[name] or { return none }
}

// names — имена зарегистрированных middleware, по возрастанию.
pub fn (r &MiddlewareRegistry) names() []string {
	mut out := []string{}
	for name, _ in r.factories {
		out << name
	}
	out.sort()
	return out
}

// count — сколько middleware зарегистрировано.
pub fn (r &MiddlewareRegistry) count() int {
	return r.factories.len
}

// resolve_builtin — найти встроенную фабрику по имени (JS `_.get(Middlewares, name)`).
//
// В JS `Middlewares` — модульный синглтон. В V глобальные переменные требуют
// флага `-enable-globals`, поэтому реестр строится на месте: 19 замыканий —
// дёшево, а состояние пользовательских регистраций живёт в
// `MiddlewareHandler.registry` (см. `vanadium/middleware.v`).
pub fn resolve_builtin(name string) ?BuiltinMiddlewareFactory {
	return new_middleware_registry().get(name)
}

// resolve_builtin_in — найти встроенную фабрику в конкретном реестре.
pub fn resolve_builtin_in(reg &MiddlewareRegistry, name string) ?BuiltinMiddlewareFactory {
	return reg.get(name)
}

// middleware_from_hooks — привести `MiddlewareHooks` (ранняя форма контракта,
// см. `vanadium/middlewares_hooks.v`) к `Middleware`.
//
// Конвертируется только `created`: у него совпадают и смысл, и форма
// (`fn (arg Dyn) !` против `fn (broker Dyn)`). Остальные хуки `MiddlewareHooks`
// описаны интерфейсами с другими обработчиками (`LocalActionHandler` получает
// `Dyn`-контекст, `ActionHandler` — `&Context`), поэтому переносятся
// по-настоящему при унификации контрактов.
//
// TODO(port): убрать `MiddlewareHooks` целиком, переведя debounce/throttle/
// encryption/compression на `Middleware`.
pub fn middleware_from_hooks(hooks MiddlewareHooks) Middleware {
	mut mw := Middleware{
		name: hooks.name
	}
	if h := hooks.created {
		mw.created = fn [h] (arg Dyn) ! {
			h(arg)
		}
	}
	return mw
}

// hot_reload_as_middleware — адаптер объекта `HotReloadMiddleware` к `Middleware`.
pub fn hot_reload_as_middleware(h &HotReloadMiddleware) Middleware {
	return Middleware{
		name:    'HotReload'
		started: fn [h] (arg Dyn) ! {
			unsafe {
				h.started(arg)
			}
		}
		stopped: fn [h] (arg Dyn) ! {
			unsafe {
				h.stopped()
			}
		}
	}
}

// transit_logger_as_middleware — адаптер `TransitLoggerMiddleware` к `Middleware`.
pub fn transit_logger_as_middleware(m &TransitLoggerMiddleware) Middleware {
	return Middleware{
		name:    'TransitLogger'
		created: fn [m] (arg Dyn) ! {
			unsafe {
				m.created(arg)
			}
		}
	}
}

// action_logger_as_middleware — адаптер `ActionLoggerMiddleware` к `Middleware`.
pub fn action_logger_as_middleware(m &ActionLoggerMiddleware) Middleware {
	return Middleware{
		name:    'ActionLogger'
		created: fn [m] (arg Dyn) ! {
			unsafe {
				m.created(arg)
			}
		}
	}
}
