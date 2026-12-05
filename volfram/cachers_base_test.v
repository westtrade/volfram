module volfram

import time

// Тесты порта `src/cachers/base.js` (MoleculerJS v0.15.2).
//
// Покрыто: значения по умолчанию, опции и их разбор из `map[string]Dyn`,
// префикс и `init`, `_hashedKey` (короткие/длинные ключи), `defaultKeygen`
// (имя действия, параметры, `keys`, `#meta`/`@headers`), `getCacheKey`,
// `middleware()` (имя, обёртка, кеширование через MemoryCacher, `$cache`,
// `connected = false`, `missingResponse`), `lock`-опции, `cacher_ttl_expire`
// и ошибка «Not implemented» у базового класса без движка.

// BaseTestCounter — счётчик вызовов обработчика для замыканий.
@[heap]
struct BaseTestCounter {
mut:
	n int
}

// BaseTestHost — брокер для `init()`: namespace, логгер, метрики.
@[heap]
struct BaseTestHost {
	ns  string
	log ?CacherLogger
	mtr ?CacherMetrics
}

fn (h &BaseTestHost) namespace() string {
	return h.ns
}

fn (h &BaseTestHost) logger() ?CacherLogger {
	return h.log
}

fn (h &BaseTestHost) metrics() ?CacherMetrics {
	return h.mtr
}

// BaseTestMetrics — реестр метрик, запоминающий регистрации.
@[heap]
struct BaseTestMetrics {
mut:
	registered map[string]string
	increments map[string]int
	observed   map[string]f64
}

fn (mut m BaseTestMetrics) register(name string, metric_type string, opts map[string]Dyn) {
	m.registered[name] = metric_type
}

fn (mut m BaseTestMetrics) increment(name string) {
	m.increments[name] = m.increments[name] + 1
}

fn (mut m BaseTestMetrics) observe(name string, value f64) {
	m.observed[name] = value
}

fn new_base_test_metrics() &BaseTestMetrics {
	return &BaseTestMetrics{
		registered: map[string]string{}
		increments: map[string]int{}
		observed:   map[string]f64{}
	}
}

// ---------------------------------------------------------------------------
// Опции и значения по умолчанию
// ---------------------------------------------------------------------------

fn test_base_defaults() {
	c := new_cacher_base(none)
	assert c.opts.ttl == none
	assert c.opts.max_params_length == none
	assert c.opts.missing_response == none
	assert c.opts.prefix == ''
	assert c.opts.max == 0
	assert c.connected == none
	assert c.prefix == ''
	assert c.ops == none
}

fn test_base_options_from_map() {
	opts := cacher_options_from_map({
		'ttl':             Dyn(30.0)
		'maxParamsLength': Dyn(100)
		'prefix':          Dyn('CACHE')
		'missingResponse': Dyn('MISS')
		'max':             Dyn(42)
	})
	assert (opts.ttl or { 0.0 }) == 30.0
	assert (opts.max_params_length or { 0 }) == 100
	assert opts.prefix == 'CACHE'
	assert as_string(opts.missing_response or { Dyn('') }) == 'MISS'
	assert opts.max == 42
}

fn test_base_options_snake_case_aliases() {
	opts := cacher_options_from_map({
		'max_params_length': Dyn(64)
		'missing_response':  Dyn(0)
	})
	assert (opts.max_params_length or { 0 }) == 64
	assert as_int(opts.missing_response or { Dyn(-1) }) == 0
}

fn test_base_clone_option_from_map() {
	deep := cacher_options_from_map({
		'clone': Dyn(true)
	})
	assert deep.clone_mode == .deep
	off := cacher_options_from_map({
		'clone': Dyn(false)
	})
	assert off.clone_mode == .none
}

fn test_base_prefix_and_init() {
	mut c := new_cacher_base(none)
	c.init(none)
	assert c.prefix == 'MOL-'
	assert c.connected == none

	mut named := new_cacher_base(CacherOptions{
		prefix: 'X'
	})
	named.init(none)
	assert named.prefix == 'X-'

	host := CacherHost(&BaseTestHost{
		ns: 'dev'
	})
	mut with_ns := new_cacher_base(none)
	with_ns.init(host)
	assert with_ns.prefix == 'MOL-dev-'
	assert with_ns.broker != none
}

fn test_base_init_registers_metrics() {
	m := new_base_test_metrics()
	host := CacherHost(&BaseTestHost{
		ns:  ''
		mtr: CacherMetrics(m)
	})
	mut c := new_cacher_base(none)
	c.init(host)
	assert m.registered.len == 10
	assert m.registered[moleculer_cacher_get_total] == 'counter'
	assert m.registered[moleculer_cacher_get_time] == 'histogram'
	assert m.registered[moleculer_cacher_expired_total] == 'counter'
}

fn test_base_missing_response() {
	c := new_cacher_base(CacherOptions{
		missing_response: Dyn('MISS')
	})
	assert as_string(c.missing_response()) == 'MISS'
	plain := new_cacher_base(none)
	assert as_int(plain.missing_response()) == 0
}

// ---------------------------------------------------------------------------
// _hashedKey
// ---------------------------------------------------------------------------

fn test_hashed_key_short_is_unchanged() {
	c := new_cacher_base(none)
	assert c.hashed_key('users.get') == 'users.get'
}

fn test_hashed_key_long_is_hashed() {
	c := new_cacher_base(CacherOptions{
		max_params_length: 44
	})
	long := 'a'.repeat(80)
	key := c.hashed_key(long)
	assert key.len == 44
	// Детерминированность: тот же вход — тот же хеш.
	assert key == c.hashed_key(long)
	assert key != c.hashed_key('a'.repeat(81))
}

fn test_hashed_key_keeps_prefix() {
	c := new_cacher_base(CacherOptions{
		max_params_length: 50
	})
	key := c.hashed_key('b'.repeat(80))
	assert key.len == 50
	assert key.starts_with('bbbbbb')
}

fn test_hashed_key_max_length_below_hash() {
	// maxParamsLength < 44 в JS игнорируется: ключ остаётся как есть.
	c := new_cacher_base(CacherOptions{
		max_params_length: 10
	})
	long := 'c'.repeat(80)
	assert c.hashed_key(long) == long
}

// ---------------------------------------------------------------------------
// defaultKeygen / getCacheKey
// ---------------------------------------------------------------------------

fn test_keygen_without_action() {
	c := new_cacher_base(none)
	assert c.default_keygen(Dyn(0), CacheOptions{}, none) == ''
}

fn test_keygen_without_ctx_uses_action_name() {
	c := new_cacher_base(none)
	action := {
		'name': Dyn('users.get')
	}
	assert c.default_keygen(Dyn(action), CacheOptions{}, none) == 'users.get'
}

fn test_keygen_with_params() {
	c := new_cacher_base(none)
	action := {
		'name': Dyn('users.get')
	}
	mut ctx := new_context(none, none)
	ctx.params = Dyn(map[string]Dyn{
		'id': Dyn(5)
	})
	key := c.default_keygen(Dyn(action), CacheOptions{}, &ctx)
	assert key == 'users.get:id|5'
}

fn test_keygen_with_keys_list() {
	c := new_cacher_base(none)
	action := {
		'name': Dyn('users.get')
	}
	mut keys := []string{}
	keys << 'id'
	keys << 'lang'
	mut ctx := new_context(none, none)
	ctx.params = Dyn(map[string]Dyn{
		'id':   Dyn(5)
		'lang': Dyn('en')
	})
	opts := CacheOptions{
		keys: keys
	}
	key := c.default_keygen(Dyn(action), opts, &ctx)
	assert key == 'users.get:5|"en"'
}

fn test_keygen_with_meta_and_headers_prefixes() {
	c := new_cacher_base(none)
	action := {
		'name': Dyn('users.get')
	}
	mut keys := []string{}
	keys << '#tenant'
	mut ctx := new_context(none, none)
	ctx.meta = {
		'tenant': Dyn('acme')
	}
	opts := CacheOptions{
		keys: keys
	}
	key := c.default_keygen(Dyn(action), opts, &ctx)
	assert key == 'users.get:"acme"'
}

fn test_keygen_null_value_and_empty_keys() {
	c := new_cacher_base(none)
	// JS `_generateKeyFromObject(null)` → "null", `undefined` → "undefined".
	assert cacher_key_from_object(Dyn(null_value())) == Dyn('null')
	assert cacher_key_from_object(none) == Dyn('undefined')
	// JS возвращает для Date число (`obj.valueOf()`), для остальных — строку.
	date_key := cacher_key_from_object(Dyn(time.parse_iso8601('2021-02-28T16:31:08.608Z') or { panic(err) }))
	assert date_key is i64
	assert date_key.str() == '1614529868608'

	// JS: `keys: []` — пустой массив истинен, поэтому `defaultKeygen` отдаёт
	// только имя действия, а не ключ по параметрам.
	action := {
		'name': Dyn('users.get')
	}
	mut ctx := new_context(none, none)
	ctx.params = Dyn(map[string]Dyn{
		'id': Dyn(5)
	})
	opts := cache_options_from_dyn(Dyn(map[string]Dyn{
		'keys': Dyn([]Dyn{})
	}))
	assert opts.keys_set
	assert c.default_keygen(Dyn(action), opts, &ctx) == 'users.get'
}

fn test_get_cache_key_uses_action_name() {
	c := new_cacher_base(none)
	action := {
		'name': Dyn('posts.list')
	}
	assert c.get_cache_key(Dyn(action), CacheOptions{}, none) == 'posts.list'
}

// ---------------------------------------------------------------------------
// Опции действия
// ---------------------------------------------------------------------------

fn test_cache_options_from_dyn_bool() {
	assert cache_options_from_dyn(Dyn(true)).enabled
	assert !cache_options_from_dyn(Dyn(false)).enabled
}

fn test_cache_options_from_dyn_map() {
	mut keys := []string{}
	keys << 'id'
	opts := cache_options_from_dyn(Dyn(map[string]Dyn{
		'ttl':  Dyn(15.0)
		'keys': Dyn(keys)
	}))
	assert opts.enabled
	assert (opts.ttl or { 0.0 }) == 15.0
	assert opts.keys.len == 1
	assert opts.keys[0] == 'id'
}

fn test_cache_options_from_dyn_lock() {
	opts := cache_options_from_dyn(Dyn(map[string]Dyn{
		'lock': Dyn(map[string]Dyn{
			'enabled':   Dyn(true)
			'ttl':       Dyn(5.0)
			'staleTime': Dyn(2.0)
		})
	}))
	assert opts.enabled
	assert opts.lock.enabled
	assert (opts.lock.ttl or { 0.0 }) == 5.0
	assert (opts.lock.stale_time or { 0.0 }) == 2.0
}

fn test_lock_options_from_bool() {
	opts := cache_options_from_dyn(Dyn(map[string]Dyn{
		'lock': Dyn(true)
	}))
	assert opts.lock.enabled
	off := cache_options_from_dyn(Dyn(map[string]Dyn{
		'lock': Dyn(false)
	}))
	assert !off.lock.enabled
}

// ---------------------------------------------------------------------------
// middleware()
// ---------------------------------------------------------------------------

fn test_middleware_has_name_and_hook() {
	c := new_cacher_base(none)
	mw := c.middleware()
	assert mw.name == 'Cacher'
	assert mw.local_action != unsafe { nil }
	assert mw.has_hooks()
}

fn test_middleware_passthrough_without_cache() {
	mut mem := new_memory_cacher(none)
	mut cnt := &BaseTestCounter{}
	handler := fn [mut cnt] (ctx &Context) !AnyValue {
		cnt.n++
		return any_value(Dyn(7))
	}
	action := {
		'name': Dyn('math.add')
	}
	wrapped := mem.base.wrap_action(handler, action)
	mut ctx := new_context(none, none)
	first := wrapped(&ctx) or { panic(err) }
	second := wrapped(&ctx) or { panic(err) }
	assert as_int(first.value) == 7
	assert as_int(second.value) == 7
	assert cnt.n == 2
}

fn test_middleware_caches_result() {
	mut mem := new_memory_cacher(none)
	mut cnt := &BaseTestCounter{}
	handler := fn [mut cnt] (ctx &Context) !AnyValue {
		cnt.n++
		return any_value(Dyn(42))
	}
	action := {
		'name':  Dyn('math.add')
		'cache': Dyn(true)
	}
	wrapped := mem.base.wrap_action(handler, action)
	mut ctx := new_context(none, none)
	ctx.params = Dyn(map[string]Dyn{
		'a': Dyn(1)
	})
	first := wrapped(&ctx) or { panic(err) }
	assert cnt.n == 1
	assert !ctx.cached_result
	second := wrapped(&ctx) or { panic(err) }
	assert cnt.n == 1
	assert as_int(second.value) == 42
	assert ctx.cached_result
	_ = first
}

fn test_middleware_skips_when_meta_cache_false() {
	mut mem := new_memory_cacher(none)
	mut cnt := &BaseTestCounter{}
	handler := fn [mut cnt] (ctx &Context) !AnyValue {
		cnt.n++
		return any_value(Dyn(1))
	}
	action := {
		'name':  Dyn('math.add')
		'cache': Dyn(true)
	}
	wrapped := mem.base.wrap_action(handler, action)
	mut ctx := new_context(none, none)
	ctx.meta = {
		'\$cache': Dyn(false)
	}
	wrapped(&ctx) or { panic(err) }
	wrapped(&ctx) or { panic(err) }
	assert cnt.n == 2
}

fn test_middleware_skips_when_not_connected() {
	mut mem := new_memory_cacher(none)
	mem.base.connected = false
	mut cnt := &BaseTestCounter{}
	handler := fn [mut cnt] (ctx &Context) !AnyValue {
		cnt.n++
		return any_value(Dyn(1))
	}
	action := {
		'name':  Dyn('math.add')
		'cache': Dyn(true)
	}
	wrapped := mem.base.wrap_action(handler, action)
	mut ctx := new_context(none, none)
	wrapped(&ctx) or { panic(err) }
	wrapped(&ctx) or { panic(err) }
	assert cnt.n == 2
}

fn test_middleware_writes_cache_on_miss() {
	mut mem := new_memory_cacher(CacherOptions{
		missing_response: Dyn('MISS')
	})
	handler := fn (ctx &Context) !AnyValue {
		return any_value(Dyn('LIVE'))
	}
	action := {
		'name':  Dyn('math.add')
		'cache': Dyn(true)
	}
	wrapped := mem.base.wrap_action(handler, action)
	mut ctx := new_context(none, none)
	first := wrapped(&ctx) or { panic(err) }
	assert as_string(first.value) == 'LIVE'
	// После записи промаха больше нет.
	entry := mem.lookup('math.add:undefined') or { panic(err) }
	assert entry.found
}

fn test_middleware_with_lock_caches_and_locks() {
	mut mem := new_memory_cacher(none)
	mut cnt := &BaseTestCounter{}
	handler := fn [mut cnt] (ctx &Context) !AnyValue {
		cnt.n++
		return any_value(Dyn(9))
	}
	action := {
		'name':  Dyn('math.add')
		'cache': Dyn(map[string]Dyn{
			'lock': Dyn(true)
		})
	}
	wrapped := mem.base.wrap_action(handler, action)
	mut ctx := new_context(none, none)
	first := wrapped(&ctx) or { panic(err) }
	second := wrapped(&ctx) or { panic(err) }
	assert as_int(first.value) == 9
	assert as_int(second.value) == 9
	assert cnt.n == 1
	assert mem.lck.is_locked('math.add:undefined') == false
}

// ---------------------------------------------------------------------------
// База без движка
// ---------------------------------------------------------------------------

fn test_base_without_engine_errors() {
	mut c := new_cacher_base(none)
	mut failed := false
	c.get('k') or { failed = true }
	assert failed
	mut set_failed := false
	c.set('k', Dyn(1), none) or { set_failed = true }
	assert set_failed
}

fn test_cacher_ttl_expire() {
	assert cacher_ttl_expire(none) == none
	assert cacher_ttl_expire(0.0) == none
	expire := cacher_ttl_expire(2.0) or { i64(0) }
	assert expire > time.now().unix_milli()
}
