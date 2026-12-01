module vanadium

import time

// Тесты LRU-кешера: порт `src/cachers/memory-lru.js`.
//
// Вместо npm-пакета `lru-cache` используется собственный двусвязный список
// (`CacherLru`); проверяются вытеснение по `max`, порядок LRU, продление
// TTL при чтении (`updateAgeOnGet`) и то, что `getWithTTL` не отдаёт TTL.

@[heap]
struct LruTestLogger {
mut:
	warns []string
}

fn (mut l LruTestLogger) debug(msg string) {}

fn (mut l LruTestLogger) warn(msg string) {
	l.warns << msg
}

@[heap]
struct LruTestHost {
	ns  string
	log ?CacherLogger
}

fn (h &LruTestHost) namespace() string {
	return h.ns
}

fn (h &LruTestHost) logger() ?CacherLogger {
	return h.log
}

fn (h &LruTestHost) metrics() ?CacherMetrics {
	return none
}

@[heap]
struct LruTestCounter {
mut:
	n int
}

fn test_lru_defaults() {
	c := new_memory_lru_cacher(none)
	assert c.lru.max == 1000
	assert c.base.opts.ttl == none
	assert !(c.base.connected or { false })
	assert c.lru.len() == 0
}

fn test_lru_init_sets_connected() {
	mut c := new_memory_lru_cacher(none)
	c.init(none)
	assert (c.base.connected or { false })
	c.close() or {}
}

fn test_lru_set_get_roundtrip() {
	mut c := new_memory_lru_cacher(none)
	c.set('a', Dyn(1), none) or {}
	c.set('b', Dyn('text'), none) or {}
	assert as_int(c.get('a') or { any_value(Dyn(0)) }.value) == 1
	assert as_string(c.get('b') or { any_value(Dyn(0)) }.value) == 'text'
}

fn test_lru_missing_response() {
	mut c := new_memory_lru_cacher(CacherOptions{
		missing_response: Dyn('MISS')
	})
	assert as_string(c.get('nope') or { any_value(Dyn('')) }.value) == 'MISS'
}

fn test_lru_evicts_when_max_exceeded() {
	mut c := new_memory_lru_cacher(CacherOptions{
		max: 3
	})
	c.set('a', Dyn(1), none) or {}
	c.set('b', Dyn(2), none) or {}
	c.set('c', Dyn(3), none) or {}
	c.set('d', Dyn(4), none) or {}
	assert c.lru.len() == 3
	assert 'a' !in c.lru.index
	assert 'd' in c.lru.index
}

fn test_lru_evicts_least_recently_used() {
	mut c := new_memory_lru_cacher(CacherOptions{
		max: 3
	})
	c.set('a', Dyn(1), none) or {}
	c.set('b', Dyn(2), none) or {}
	c.set('c', Dyn(3), none) or {}
	// Обращение к `a` делает его свежим, `b` становится самым старым.
	_ := c.get('a') or { any_value(Dyn(0)) }
	c.set('d', Dyn(4), none) or {}
	assert 'b' !in c.lru.index
	assert 'a' in c.lru.index
	assert 'd' in c.lru.index
}

fn test_lru_update_existing_key_keeps_size() {
	mut c := new_memory_lru_cacher(CacherOptions{
		max: 2
	})
	c.set('a', Dyn(1), none) or {}
	c.set('a', Dyn(2), none) or {}
	assert c.lru.len() == 1
	assert as_int(c.get('a') or { any_value(Dyn(0)) }.value) == 2
}

fn test_lru_del_many() {
	mut c := new_memory_lru_cacher(none)
	c.set('a', Dyn(1), none) or {}
	c.set('b', Dyn(2), none) or {}
	c.set('c', Dyn(3), none) or {}
	mut keys := []string{}
	keys << 'a'
	keys << 'c'
	c.del(keys) or {}
	assert c.lru.len() == 1
	assert 'b' in c.lru.index
}

fn test_lru_clean_pattern() {
	mut c := new_memory_lru_cacher(none)
	c.set('users.list', Dyn(1), none) or {}
	c.set('users.get', Dyn(2), none) or {}
	c.set('posts.list', Dyn(3), none) or {}
	mut patterns := []string{}
	patterns << 'users.**'
	c.clean(patterns) or {}
	assert c.lru.len() == 1
	assert 'posts.list' in c.lru.index
}

fn test_lru_clean_all() {
	mut c := new_memory_lru_cacher(none)
	c.set('a', Dyn(1), none) or {}
	c.set('b', Dyn(2), none) or {}
	c.clean([]string{}) or {}
	assert c.lru.len() == 0
}

fn test_lru_ttl_expiry() {
	mut c := new_memory_lru_cacher(none)
	c.set('short', Dyn('v'), 0.01) or {}
	assert as_string(c.get('short') or { any_value(Dyn('')) }.value) == 'v'
	time.sleep(20 * time.millisecond)
	assert as_string(c.get('short') or { any_value(Dyn('')) }.value) == ''
	assert 'short' !in c.lru.index
}

fn test_lru_update_age_on_get_extends_ttl() {
	mut c := new_memory_lru_cacher(CacherOptions{
		ttl: 5.0
	})
	assert c.lru.update_age_on_get
	c.set('k', Dyn('v'), none) or {}
	before := c.lru.expires_at('k') or { i64(0) }
	time.sleep(5 * time.millisecond)
	_ := c.get('k') or { any_value(Dyn(0)) }
	after := c.lru.expires_at('k') or { i64(0) }
	assert after > before
}

fn test_lru_get_with_ttl_has_no_ttl() {
	mut c := new_memory_lru_cacher(none)
	c.set('k', Dyn('v'), 10.0) or {}
	entry := c.get_with_ttl('k') or { CacheEntry{} }
	assert entry.found
	assert entry.ttl == none
	assert as_string(entry.data) == 'v'
}

fn test_lru_check_ttl_purges_stale() {
	mut c := new_memory_lru_cacher(none)
	c.set('k', Dyn(1), 0.005) or {}
	c.set('keep', Dyn(2), none) or {}
	time.sleep(15 * time.millisecond)
	c.check_ttl()
	assert 'k' !in c.lru.index
	assert 'keep' in c.lru.index
}

fn test_lru_get_cache_keys_order() {
	mut c := new_memory_lru_cacher(none)
	c.set('a', Dyn(1), none) or {}
	c.set('b', Dyn(2), none) or {}
	keys := c.get_cache_keys() or { []CacheKeyInfo{} }
	assert keys.len == 2
	// Самый свежий ключ идёт первым.
	assert keys[0].key == 'b'
	assert keys[1].key == 'a'
}

fn test_lru_lock_and_try_lock() {
	mut c := new_memory_lru_cacher(none)
	mut u := c.lock('k', none) or { panic('lock failed') }
	assert c.lck.is_locked('k')
	u.unlock()
	assert !c.lck.is_locked('k')
	mut u2 := c.try_lock('k', none) or { panic('try_lock failed') }
	mut failed := false
	c.try_lock('k', none) or { failed = true }
	assert failed
	u2.unlock()
}

fn test_lru_warns_on_stale_time() {
	mut log := &LruTestLogger{
		warns: []string{}
	}
	host := &LruTestHost{
		ns:  'dev'
		log: CacherLogger(log)
	}
	mut c := new_memory_lru_cacher(CacherOptions{
		lock: CacheLockOptions{
			enabled:    true
			stale_time: 2.0
		}
	})
	c.init(CacherHost(host))
	assert log.warns.len == 1
	assert log.warns[0].contains('staleTime')
	c.close() or {}
}

fn test_lru_no_warning_without_stale_time() {
	mut log := &LruTestLogger{
		warns: []string{}
	}
	host := &LruTestHost{
		ns:  'dev'
		log: CacherLogger(log)
	}
	mut c := new_memory_lru_cacher(none)
	c.init(CacherHost(host))
	assert log.warns.len == 0
	c.close() or {}
}

fn test_lru_from_map_options() {
	c := new_memory_lru_cacher_from_map({
		'max': Dyn(5)
		'ttl': Dyn(2.0)
	})
	assert c.lru.max == 5
	assert (c.base.opts.ttl or { 0.0 }) == 2.0
	assert c.lru.default_ttl_ms == 2000
}

fn test_lru_clone_deep_protects_on_write() {
	mut c := new_memory_lru_cacher(CacherOptions{
		clone_mode: .deep
	})
	mut orig := map[string]Dyn{}
	orig['a'] = Dyn(1)
	c.set('k', Dyn(orig), none) or {}
	orig['a'] = Dyn(99)
	got := c.get('k') or { any_value(Dyn(0)) }.value
	assert as_int(as_map(got)['a']) == 1
}

fn test_lru_middleware_caches_result() {
	mut c := new_memory_lru_cacher(none)
	action := {
		'name':  Dyn('math.add')
		'cache': Dyn(true)
	}
	mw := c.middleware()
	mut counter := &LruTestCounter{}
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
