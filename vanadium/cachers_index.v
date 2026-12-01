module vanadium

// Порт `src/cachers/index.js` (59 строк) из MoleculerJS v0.15.2.
//
// Реестр кешеров: имена `Base`, `Memory`, `MemoryLRU`, `Redis` (в JS это
// объект `Cachers`, у которого `resolve`/`register` висят на самом объекте).
//
// Отличия от оригинала, неизбежные в V:
//   * в JS реестр — глобальный объект модуля; здесь это `CacherRegistry`,
//     который создаётся `new_cacher_registry()` и передаётся явно. Глобальное
//     изменяемое состояние в V требует `__global` и флага `-enable-globals`,
//     который ломает сборку пакета (см. `middlewares_index.v`);
//   * «класс кешера» в JS — конструктор; здесь — `CacherFactory` с
//     `create fn (map[string]Dyn) ?CacherOps`;
//   * `resolve()` в JS возвращает экземпляр или `null`; здесь —
//     `CacherResolved` с полем `cacher ?CacherOps` (`none` = JS `null`),
//     чтобы можно было отличить «не сконфигурировано» от ошибки;
//   * `opt instanceof Cachers.Base` не переносится: у `Dyn` нет `is` по
//     интерфейсу. Готовый экземпляр передаётся в `CacherResolved` напрямую,
//     `resolve` принимает только опции (bool/string/map);
//   * Redis-кешер не портирован: `Cachers.Redis` присутствует в реестре, но
//     его фабрика возвращает `cacher_redis_not_supported()`, и `resolve`
//     с `redis://`/`rediss://` — та же ошибка (TODO(port));
//   * `register()` в JS пишет в `Cachers` и логирует предупреждение при
//     перезаписи; здесь перезапись молчаливая (логгера нет).
//
// TODO(port): `Redis`-кешер (`src/cachers/redis.js`) и его регистрация.

// CacherKind — виды кешеров из JS `Cachers`.
pub enum CacherKind {
	base
	memory
	memory_lru
	redis
}

// CacherFactory — «класс» кешера: каноническое имя + конструктор.
pub struct CacherFactory {
pub mut:
	name   string
	kind   CacherKind
	create fn (opts map[string]Dyn) !CacherOps = unsafe { nil }
}

// CacherResolved — результат `resolve()`: `cacher == none` соответствует
// JS `null` (кешер не сконфигурирован).
pub struct CacherResolved {
pub mut:
	kind   CacherKind
	cacher ?CacherOps
}

// is_none — true для JS `null`.
pub fn (r CacherResolved) is_none() bool {
	return r.cacher == none
}

// CacherRegistry — замена объекта `Cachers` (JS).
pub struct CacherRegistry {
mut:
	// order — канонические имена в порядке регистрации (JS `Object.keys`).
	order    []string
	factories map[string]CacherFactory // ключ — имя в нижнем регистре
}

// new_cacher_registry — реестр с четырьмя встроенными кешерами (JS `Cachers`).
pub fn new_cacher_registry() CacherRegistry {
	mut r := CacherRegistry{
		order:     []string{}
		factories: map[string]CacherFactory{}
	}
	r.register('Base', CacherFactory{
		name:   'Base'
		kind:   .base
		create: cacher_factory_base
	})
	r.register('Memory', CacherFactory{
		name:   'Memory'
		kind:   .memory
		create: cacher_factory_memory
	})
	r.register('MemoryLRU', CacherFactory{
		name:   'MemoryLRU'
		kind:   .memory_lru
		create: cacher_factory_memory_lru
	})
	r.register('Redis', CacherFactory{
		name:   'Redis'
		kind:   .redis
		create: cacher_factory_redis
	})
	return r
}

// register — `Cachers.register(name, value)`: добавить или перезаписать кешер.
pub fn (mut r CacherRegistry) register(name string, factory CacherFactory) {
	key := name.to_lower()
	if key !in r.factories {
		r.order << name
	} else {
		for i, n in r.order {
			if n.to_lower() == key {
				r.order[i] = name
				break
			}
		}
	}
	r.factories[key] = factory
}

// names — имена кешеров в порядке регистрации (JS `Object.keys(Cachers)`).
pub fn (r &CacherRegistry) names() []string {
	mut out := []string{}
	for name in r.order {
		out << name
	}
	return out
}

// get_by_name — `getByName(name)`: каноническое имя без учёта регистра.
pub fn (r &CacherRegistry) get_by_name(name string) ?string {
	key := name.to_lower()
	if key in r.factories {
		return r.factories[key].name
	}
	return none
}

// factory — фабрика по имени без учёта регистра.
pub fn (r &CacherRegistry) factory(name string) ?CacherFactory {
	key := name.to_lower()
	if key in r.factories {
		return r.factories[key]
	}
	return none
}

// resolve — `Cachers.resolve(opt)`: создать кешер из опций.
//
// `opt` — то, что пришло в `broker.options.cacher`: `true` (Memory по
// умолчанию), строка (имя или `redis://`), объект `{type, options}`.
pub fn (r &CacherRegistry) resolve(opt Dyn) !CacherResolved {
	if opt is bool {
		if opt {
			cacher := cacher_factory_memory(map[string]Dyn{})!
			return CacherResolved{
				kind:   .memory
				cacher: cacher
			}
		}
		return CacherResolved{}
	}
	if opt is string {
		name := opt
		return r.resolve_by_name(name, map[string]Dyn{})
	}
	if opt is map[string]Dyn {
		mut type_name := 'Memory'
		if 'type' in opt {
			type_name = as_string(opt['type'])
		}
		mut options := map[string]Dyn{}
		if 'options' in opt {
			options = as_map(opt['options']).clone()
		}
		if type_name == '' {
			type_name = 'Memory'
		}
		return r.resolve_by_name(type_name, options)
	}
	// JS: всё остальное → null.
	return CacherResolved{}
}

// resolve_by_name — общая часть `resolve` для строки и `{type, options}`.
fn (r &CacherRegistry) resolve_by_name(name string, options map[string]Dyn) !CacherResolved {
	factory := r.factory(name) or {
		lower := name.to_lower()
		if lower.starts_with('redis://') || lower.starts_with('rediss://') {
			return cacher_redis_not_supported()
		}
		return broker_options_error("Invalid cacher type '${name}'.", {
			'type': Dyn(name)
		})
	}
	cacher := (factory.create)(options)!
	return CacherResolved{
		kind:   factory.kind
		cacher: cacher
	}
}

// cacher_factory_base — `Cachers.Base`: абстрактный кешер, все методы которого
// возвращают ошибку «Not implemented method!».
fn cacher_factory_base(opts map[string]Dyn) !CacherOps {
	mut b := new_cacher_base_from_map(opts)
	return &b
}

// cacher_factory_memory — `Cachers.Memory`.
fn cacher_factory_memory(opts map[string]Dyn) !CacherOps {
	mut m := new_memory_cacher_from_map(opts)
	m.init(none)
	// `new_memory_cacher_from_map` уже возвращает указатель: `&m` дал бы
	// `&&MemoryCacher` и битую таблицу методов интерфейса.
	return m
}

// cacher_factory_memory_lru — `Cachers.MemoryLRU`.
fn cacher_factory_memory_lru(opts map[string]Dyn) !CacherOps {
	mut m := new_memory_lru_cacher_from_map(opts)
	m.init(none)
	return m
}

// cacher_factory_redis — `Cachers.Redis`: TODO(port), см. шапку файла.
fn cacher_factory_redis(opts map[string]Dyn) !CacherOps {
	_ = opts
	return cacher_redis_not_supported()
}

// cacher_redis_not_supported — ошибка для ещё не портированного Redis-кешера.
pub fn cacher_redis_not_supported() IError {
	return moleculer_error('Redis cacher is not ported yet (TODO(port)).', 500,
		'MOLECULER_ERROR', map[string]Dyn{})
}

// cacher_resolve — удобная обёртка: `new_cacher_registry().resolve(opt)`.
pub fn cacher_resolve(opt Dyn) !CacherResolved {
	r := new_cacher_registry()
	return r.resolve(opt)
}
