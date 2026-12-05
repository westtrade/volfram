module volfram

// Порт `src/registry/discoverers/index.js` из MoleculerJS v0.15.2.
//
// В оригинале это реестр классов обнаружения:
//
//   const Discoverers = { Base, Local, Etcd3, Redis };
//   function getByName(name) { ... }     // поиск без учёта регистра
//   function resolve(opt) { ... }        // экземпляр / строка / URL / {type, options}
//   function register(name, value) { ... }
//
// `resolve` возвращает **экземпляр** обнаружения: `new DiscovererClass(...)`.
//
// В V тип — не значение, поэтому «реестр классов» разложен на части:
//   * `DiscovererRef` — ссылка на экземпляр (kind + указатели `Base`/`Local`);
//     наследования в V нет, а `LocalDiscoverer` встраивает `DiscovererBase`,
//     поэтому хранятся оба указателя;
//   * `new_discoverer_ref_by_name(name, opts)` — фабрика (то самое
//     `new DiscovererClass(opt.options)`);
//   * `resolve_discoverer_ref(opt)` — порт `resolve` для конфига;
//   * `resolve_discoverer(opt)` — он же, но результат завёрнут в `AnyValue`;
//   * `discoverer_names()` — известные имена по возрастанию;
//   * `is_discoverer_instance(v)` — аналог `isInheritedClass(opt, Discoverers.Base)`.
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * `Etcd3` не портирован (см. TODO(port)): имя известно (чтобы конфиг с
//     `etcd3://` падал внятно), но фабрика возвращает `MoleculerError`
//     с типом `DISCOVERER_NOT_PORTED`. `Redis` портирован целиком
//     (`registry_discoverers_redis.v`) и создаётся фабрикой без клиента:
//     `ioredis` в порте нет, клиент внедряется в поле `client`;
//   * экземпляр через `Dyn` не передать: указатель, положенный в интерфейс,
//     достаётся только копией значения, поэтому `resolve_discoverer_ref` на
//     экземпляре возвращает `DISCOVERER_INSTANCE_UNSUPPORTED`. Готовый
//     `DiscovererRef` присваивается полю `Registry.discoverer` напрямую;
//   * ошибка неизвестного имени — `MoleculerError` с типом
//     `INVALID_DISCOVERER` (в JS — `BrokerOptionsError`/`BROKER_OPTIONS_ERROR`);
//     текст сообщения дословный: `Invalid Discoverer type '<name>'.`;
//   * `register(name, value)` не перенесён: в V нет глобального изменяемого
//     реестра (см. TODO(port)).
//
// Общий хелпер `index_value_name` (печать значения из конфига в тексте ошибки)
// объявлен в `serializers_index.v` — index-файлы всегда собираются вместе.

// DiscovererKind — тип экземпляра в `DiscovererRef`.
pub enum DiscovererKind {
	base
	local
	redis
	// TODO(port): `etcd3` — после порта `discoverers/etcd3.js`.
}

// DiscovererRef — ссылка на экземпляр обнаружения (в JS — сам экземпляр).
//
// Поле `kind` задаёт, какой из указателей значим; второй при этом `nil`.
pub struct DiscovererRef {
pub mut:
	kind  DiscovererKind    = .local
	base  &DiscovererBase   = unsafe { nil }
	local &LocalDiscoverer  = unsafe { nil }
	redis &RedisDiscoverer  = unsafe { nil }
}

// is_valid — в ссылке есть живой экземпляр.
pub fn (d &DiscovererRef) is_valid() bool {
	return d.base != unsafe { nil } || d.local != unsafe { nil } || d.redis != unsafe { nil }
}

// name — каноническое имя типа (`'Base'`, `'Local'`).
pub fn (d &DiscovererRef) name() string {
	return match d.kind {
		.base { 'Base' }
		.local { 'Local' }
		.redis { 'Redis' }
	}
}

// instance — экземпляр как `Dyn` (в JS — сам объект).
pub fn (d &DiscovererRef) instance() Dyn {
	if d.local != unsafe { nil } {
		return Dyn(d.local)
	}
	if d.base != unsafe { nil } {
		return Dyn(d.base)
	}
	if d.redis != unsafe { nil } {
		return Dyn(d.redis)
	}
	return Dyn(0)
}

// init — `discoverer.init(registry)` из конструктора `Registry`.
pub fn (mut d DiscovererRef) init(registry Dyn) {
	if d.local != unsafe { nil } {
		d.local.init(registry)
		return
	}
	if d.base != unsafe { nil } {
		d.base.init(registry)
	}
	if d.redis != unsafe { nil } {
		d.redis.init(registry)
	}
}

// stop — `discoverer.stop()` из `Registry.stop()`.
pub fn (mut d DiscovererRef) stop() {
	if d.local != unsafe { nil } {
		d.local.stop()
		return
	}
	if d.base != unsafe { nil } {
		d.base.stop()
	}
	if d.redis != unsafe { nil } {
		// `RedisDiscoverer.stop()` закрывает клиент и может бросить ошибку
		// (`quit()`); в JS `stop()` возвращает промис, и вызывающий его не
		// ждёт — здесь ошибка так же не меняет состояние ссылки.
		d.redis.stop() or {}
	}
}

// discoverer_names — известные имена обнаружений по возрастанию
// (`Object.keys(Discoverers)` в JS).
pub fn discoverer_names() []string {
	return ['Base', 'Etcd3', 'Local', 'Redis']
}

// discoverer_canonical_name — каноническое имя по строке без учёта регистра
// (`getByName`); неизвестное имя → `none`.
pub fn discoverer_canonical_name(name string) ?string {
	match name.to_lower() {
		'base' { return 'Base' }
		'etcd3' { return 'Etcd3' }
		'local' { return 'Local' }
		'redis' { return 'Redis' }
		else { return none }
	}
}

// is_discoverer_instance — аналог `isInheritedClass(opt, Discoverers.Base)`.
//
// Проверяются обе структуры: `LocalDiscoverer` встраивает `DiscovererBase`,
// но в V встроенная структура не делает значение «экземпляром» базовой.
pub fn is_discoverer_instance(v Dyn) bool {
	return v is DiscovererBase || v is LocalDiscoverer
}

// invalid_discoverer_error — `new BrokerOptionsError("Invalid Discoverer type ...")`.
fn invalid_discoverer_error(name string) MoleculerError {
	return moleculer_error("Invalid Discoverer type '${name}'.", 500, 'INVALID_DISCOVERER', {
		'type': Dyn(name)
	})
}

// not_ported_discoverer_error — обнаружение известно в MoleculerJS, но ещё не
// портировано (расширение порта; в JS такой ошибки нет).
fn not_ported_discoverer_error(name string) MoleculerError {
	return moleculer_error("The '${name}' discoverer is not ported yet.", 501,
		'DISCOVERER_NOT_PORTED', {
		'type': Dyn(name)
	})
}

// instance_unsupported_error — экземпляр пришёл через `Dyn` (расширение порта).
fn discoverer_instance_unsupported_error() MoleculerError {
	return moleculer_error('Discoverer instance cannot be resolved from a Dyn value. Assign it to `Registry.discoverer` directly.',
		500, 'DISCOVERER_INSTANCE_UNSUPPORTED', map[string]Dyn{})
}

// discoverer_opts_from_map — `opt.options` → `DiscovererOpts`.
//
// В JS опции уходят в конструктор как есть; в V структура типизирована, поэтому
// читаются известные ключи (camelCase, как в конфиге MoleculerJS). Дробные
// секунды не поддерживаются: поле `int`.
pub fn discoverer_opts_from_map(m map[string]Dyn) DiscovererOpts {
	mut o := DiscovererOpts{}
	o.heartbeat_interval = as_int(m['heartbeatInterval'] or { Dyn(0) })
	o.heartbeat_timeout = as_int(m['heartbeatTimeout'] or { Dyn(0) })
	o.disable_heartbeat_checks = as_bool(m['disableHeartbeatChecks'] or { Dyn(false) })
	o.disable_offline_node_removing = as_bool(m['disableOfflineNodeRemoving'] or { Dyn(false) })
	o.clean_offline_nodes_timeout = as_int(m['cleanOfflineNodesTimeout'] or { Dyn(0) })
	return new_discoverer_opts(o)
}

// new_discoverer_ref_by_name — `new DiscovererClass(opts)`.
//
// `opts` — карта опций (`opt.options` в JS); для `Base`/`Local` она
// разбирается `discoverer_opts_from_map`. `Etcd3`/`Redis` → `DISCOVERER_NOT_PORTED`.
pub fn new_discoverer_ref_by_name(name string, opts map[string]Dyn) !DiscovererRef {
	canonical := discoverer_canonical_name(name) or {
		return IError(invalid_discoverer_error(name))
	}
	match canonical {
		'Base' {
			return DiscovererRef{
				kind: .base
				base: new_discoverer_base(discoverer_opts_from_map(opts))
			}
		}
		'Local' {
			return DiscovererRef{
				kind:  .local
				local: new_local_discoverer(discoverer_opts_from_map(opts))
			}
		}
		'Redis' {
			return DiscovererRef{
				kind:  .redis
				redis: new_redis_discoverer(redis_discoverer_opts_from_map(opts))
			}
		}
		'Etcd3' { return IError(not_ported_discoverer_error(canonical)) }
		else { return IError(invalid_discoverer_error(name)) }
	}
}

// new_discoverer_by_name — фабрика экземпляра (порт `new DiscovererClass(...)`),
// результат — `AnyValue` с указателем на экземпляр.
//
// `opts` — карта опций (`opt.options` в JS).
pub fn new_discoverer_by_name(name string, opts ?map[string]Dyn) !AnyValue {
	mut options := map[string]Dyn{}
	if o := opts {
		options = o.clone()
	}
	ref := new_discoverer_ref_by_name(name, options)!
	return any_value(ref.instance())
}

// resolve_discoverer_ref — порт `resolve(opt)`.
//
//   * строка — имя (`'Local'`, `'base'`, ...) без учёта регистра, затем URL
//     (`redis://`, `rediss://`, `etcd3://`) — как в JS;
//   * объект `{type, options}` — имя из `type` (по умолчанию `'Local'`) и
//     опции из `options`;
//   * всё остальное (как и в JS) — `Local`.
//
// Ошибки: `INVALID_DISCOVERER`, `DISCOVERER_NOT_PORTED`,
// `DISCOVERER_INSTANCE_UNSUPPORTED` (см. шапку файла).
pub fn resolve_discoverer_ref(opt Dyn) !DiscovererRef {
	if is_discoverer_instance(opt) {
		return IError(discoverer_instance_unsupported_error())
	}
	if opt is string {
		s := opt as string
		if canonical := discoverer_canonical_name(s) {
			return new_discoverer_ref_by_name(canonical, map[string]Dyn{})
		}
		if s.starts_with('redis://') || s.starts_with('rediss://') {
			// `new Discoverers.Redis(opt)`: строка превращается в `{ redis: opt }`
			// (`references/moleculer/src/registry/discoverers/redis.js:48-51`),
			// остальные опции — по умолчанию.
			mut opts := map[string]Dyn{}
			opts['redis'] = Dyn(s)
			return DiscovererRef{
				kind:  .redis
				redis: new_redis_discoverer(redis_discoverer_opts_from_map(opts))
			}
		}
		if s.starts_with('etcd3://') {
			return IError(not_ported_discoverer_error('Etcd3'))
		}
		return IError(invalid_discoverer_error(s))
	}
	if opt is map[string]Dyn {
		typ := opt['type'] or { Dyn('Local') }
		opts := as_map(opt['options'] or { Dyn(0) })
		if typ is string {
			return new_discoverer_ref_by_name(typ, opts)
		}
		return IError(invalid_discoverer_error(index_value_name(typ)))
	}
	return new_discoverer_ref_by_name('Local', map[string]Dyn{})
}

// resolve_discoverer — `resolve(opt)`, результат в `AnyValue`
// (в JS — сам экземпляр).
pub fn resolve_discoverer(opt Dyn) !AnyValue {
	ref := resolve_discoverer_ref(opt)!
	return any_value(ref.instance())
}
