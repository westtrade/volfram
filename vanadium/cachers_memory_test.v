module vanadium

import time

// Тесты кешера в памяти: порт `src/cachers/memory.js`.
//
// Часы не подменяются: `MemoryCacher` берёт `time.now().unix_milli()`
// напрямую (как JS `Date.now()`), поэтому протухание проверяется короткими
// TTL и `time.sleep`.

// MemTestCounter — счётчик вызовов для замыканий (захват по указателю).
@[heap]
struct MemTestCounter {
mut:
	n int
}

@[heap]
struct MemTestMetrics {
mut:
	registered map[string]string
	increments map[string]int
}

fn (mut m MemTestMetrics) register(name string, metric_type string, opts map[string]Dyn) {
	m.registered[name] = metric_type
}

fn (mut m MemTestMetrics) increment(name string) {
	m.increments[name] = m.increments[name] + 1
}

fn (mut m MemTestMetrics) observe(name string, value f64) {}

fn mem_test_metrics() CacherMetrics {
	mut m := &MemTestMetrics{
		registered: map[string]string{}
		increments: map[string]int{}
	}
	return CacherMetrics(m)
}

fn test_memory_defaults() {
	c := new_memory_cacher(none)
	assert c.base.opts.ttl == none
	assert !(c.base.connected or { false })
	assert c.cache.len == 0
	assert c.timer_running == false
}

fn test_memory_init_sets_connected_and_prefix() {
	mut c := new_memory_cacher(none)
	c.init(none)
	assert (c.base.connected or { false })
	assert c.base.prefix == 'MOL-'
	c.close() or {}
}

fn test_memory_set_get_roundtrip() {
	mut c := new_memory_cacher(none)
	c.set('a', Dyn(1), none) or {}
	c.set('b', Dyn('text'), none) or {}
	assert as_int(c.get('a') or { any_value(Dyn(0)) }.value) == 1
	assert as_string(c.get('b') or { any_value(Dyn(0)) }.value) == 'text'
}

fn test_memory_missing_response_default() {
	mut c := new_memory_cacher(none)
	assert as_int(c.get('nope') or { any_value(Dyn(-1)) }.value) == 0
}

fn test_memory_missing_response_custom() {
	mut c := new_memory_cacher(CacherOptions{
		missing_response: Dyn('MISS')
	})
	assert as_string(c.get('nope') or { any_value(Dyn('')) }.value) == 'MISS'
}

fn test_memory_lookup_found_flag() {
	mut c := new_memory_cacher(none)
	c.set('a', Dyn(7), none) or {}
	hit := c.lookup('a') or { CacheEntry{} }
	assert hit.found
	assert as_int(hit.data) == 7
	miss := c.lookup('b') or { CacheEntry{} }
	assert miss.found == false
}

fn test_memory_del_single_and_many() {
	mut c := new_memory_cacher(none)
	c.set('a', Dyn(1), none) or {}
	c.set('b', Dyn(2), none) or {}
	c.set('c', Dyn(3), none) or {}
	mut keys := []string{}
	keys << 'a'
	c.del(keys) or {}
	assert c.cache.len == 2
	mut more := []string{}
	more << 'b'
	more << 'c'
	c.del(more) or {}
	assert c.cache.len == 0
}

fn test_memory_clean_all() {
	mut c := new_memory_cacher(none)
	c.set('a', Dyn(1), none) or {}
	c.set('b', Dyn(2), none) or {}
	c.clean([]string{}) or {}
	assert c.cache.len == 0
}

fn test_memory_clean_pattern() {
	mut c := new_memory_cacher(none)
	c.set('users.list', Dyn(1), none) or {}
	c.set('users.get', Dyn(2), none) or {}
	c.set('posts.list', Dyn(3), none) or {}
	mut patterns := []string{}
	patterns << 'users.**'
	c.clean(patterns) or {}
	assert c.cache.len == 1
	assert 'posts.list' in c.cache
}

fn test_memory_ttl_expiry() {
	mut c := new_memory_cacher(none)
	c.set('short', Dyn('v'), 0.01) or {}
	assert as_string(c.get('short') or { any_value(Dyn('')) }.value) == 'v'
	time.sleep(20 * time.millisecond)
	assert as_string(c.get('short') or { any_value(Dyn('')) }.value) == ''
	assert 'short' !in c.cache
}

fn test_memory_expired_metric() {
	mut c := new_memory_cacher(none)
	m := mem_test_metrics()
	c.base.metrics = m
	c.set('k', Dyn(1), 0.005) or {}
	time.sleep(15 * time.millisecond)
	_ := c.get('k') or { any_value(Dyn(0)) }
	if m is MemTestMetrics {
		assert m.increments[moleculer_cacher_expired_total] == 1
	}
}

fn test_memory_found_metric() {
	mut c := new_memory_cacher(none)
	m := mem_test_metrics()
	c.base.metrics = m
	c.set('k', Dyn(1), none) or {}
	_ := c.get('k') or { any_value(Dyn(0)) }
	_ = c.get('missing') or { any_value(Dyn(0)) }
	if m is MemTestMetrics {
		assert m.increments[moleculer_cacher_found_total] == 1
		assert m.increments[moleculer_cacher_get_total] == 2
	}
}

fn test_memory_get_with_ttl() {
	mut c := new_memory_cacher(none)
	c.set('k', Dyn('v'), 10.0) or {}
	entry := c.get_with_ttl('k') or { CacheEntry{} }
	assert entry.found
	assert (entry.ttl or { 0.0 }) > 8.0
	assert (entry.ttl or { 0.0 }) <= 10.0
}

fn test_memory_get_with_ttl_extends_default_ttl() {
	mut c := new_memory_cacher(CacherOptions{
		ttl: 5.0
	})
	c.set('k', Dyn('v'), 1.0) or {}
	before := c.cache['k'].expire or { i64(0) }
	time.sleep(5 * time.millisecond)
	_ := c.get_with_ttl('k') or { CacheEntry{} }
	after := c.cache['k'].expire or { i64(0) }
	assert after > before
}

fn test_memory_get_with_ttl_missing() {
	mut c := new_memory_cacher(CacherOptions{
		missing_response: Dyn('MISS')
	})
	entry := c.get_with_ttl('nope') or { CacheEntry{} }
	assert entry.found == false
	assert as_string(entry.data) == 'MISS'
	assert entry.ttl == none
}

fn test_memory_clone_deep_protects_on_write() {
	mut c := new_memory_cacher(CacherOptions{
		clone_mode: .deep
	})
	mut orig := map[string]Dyn{}
	orig['a'] = Dyn(1)
	c.set('k', Dyn(orig), none) or {}
	orig['a'] = Dyn(99)
	got := c.get('k') or { any_value(Dyn(0)) }.value
	assert as_int(as_map(got)['a']) == 1
}

fn test_memory_clone_custom_function() {
	mut counter := &MemTestCounter{}
	c := new_memory_cacher(CacherOptions{
		clone_mode: .custom
		clone_fn:   fn [mut counter] (data Dyn) Dyn {
			counter.n++
			return data
		}
	})
	mut cc := c
	cc.set('k', Dyn(1), none) or {}
	assert counter.n > 0
}

fn test_memory_lock_and_try_lock() {
	mut c := new_memory_cacher(none)
	mut u := c.lock('k', none) or { panic('lock failed') }
	assert c.lck.is_locked('k')
	u.unlock()
	assert c.lck.is_locked('k') == false
}

fn test_memory_try_lock_conflict() {
	mut c := new_memory_cacher(none)
	mut u := c.try_lock('k', none) or { panic('try_lock failed') }
	mut failed := false
	c.try_lock('k', none) or { failed = true }
	assert failed
	u.unlock()
	mut u2 := c.try_lock('k', none) or { panic('try_lock after unlock failed') }
	u2.unlock()
}

fn test_memory_check_ttl_removes_expired() {
	mut c := new_memory_cacher(none)
	c.set('k', Dyn(1), 0.005) or {}
	c.set('keep', Dyn(2), none) or {}
	time.sleep(15 * time.millisecond)
	c.check_ttl()
	assert 'k' !in c.cache
	assert 'keep' in c.cache
}

fn test_memory_get_cache_keys() {
	mut c := new_memory_cacher(none)
	c.set('with_ttl', Dyn(1), 10.0) or {}
	c.set('forever', Dyn(2), none) or {}
	keys := c.get_cache_keys() or { []CacheKeyInfo{} }
	assert keys.len == 2
	mut found_expire := false
	for info in keys {
		if info.key == 'with_ttl' {
			assert info.expires_at != none
			found_expire = true
		}
		if info.key == 'forever' {
			assert info.expires_at == none
		}
	}
	assert found_expire
}

fn test_memory_from_map_options() {
	c := new_memory_cacher_from_map({
		'ttl':   Dyn(30.0)
		'clone': Dyn(true)
	})
	assert (c.base.opts.ttl or { 0.0 }) == 30.0
	assert c.base.opts.clone_mode == .deep
}

fn test_memory_middleware_caches_result() {
	mut c := new_memory_cacher(none)
	action := {
		'name':  Dyn('math.add')
		'cache': Dyn(true)
	}
	mw := c.middleware()
	assert mw.name == 'Cacher'
	mut counter := &MemTestCounter{}
	inner := ActionHandler(fn [mut counter] (ctx &Context) !AnyValue {
		counter.n++
		return any_value(Dyn(counter.n))
	})
	wrapped := mw.local_action(inner, Dyn(action))
	mut ctx := new_context(none, none)
	first := wrapped(&ctx) or { any_value(Dyn(0)) }
	assert as_int(first.value) == 1
	assert counter.n == 1
	mut ctx2 := new_context(none, none)
	second := wrapped(&ctx2) or { any_value(Dyn(0)) }
	assert as_int(second.value) == 1
	assert counter.n == 1
	assert ctx2.cached_result
}
