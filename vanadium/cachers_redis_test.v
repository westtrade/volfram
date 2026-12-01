module vanadium

// Тесты порта `src/cachers/redis.js`.
//
// Реального Redis в V 0.5.2 нет, поэтому контракт `RedisCacherClient`
// реализует `MemoryRedisClient`: те же операции над `map` в памяти, с TTL,
// сканированием по `match()` и управляемыми ошибками. Redlock — `MemoryRedisLockClient`.

import time

// MemoryRedisClient — клиент Redis в памяти для тестов.
@[heap]
struct MemoryRedisClient {
mut:
	data        map[string][]u8
	expires     map[string]i64
	scan_calls  []string
	deleted     [][]string
	pings       int
	quit_called bool
	cluster     bool
	masters     []RedisCacherClient
	fail_get    bool
	fail_set    bool
	fail_del    bool
	fail_keys   bool
	fail_ttl    bool
	fail_expire bool
	fail_ping   bool
}

fn new_memory_redis_client() &MemoryRedisClient {
	return &MemoryRedisClient{
		data:    map[string][]u8{}
		expires: map[string]i64{}
	}
}

fn (mut m MemoryRedisClient) get(key string) ![]u8 {
	if m.fail_get {
		return error('get failed')
	}
	if key in m.expires && m.expires[key] <= time.now().unix_milli() {
		m.data.delete(key)
		m.expires.delete(key)
	}
	if key !in m.data {
		return []u8{}
	}
	return m.data[key].clone()
}

fn (mut m MemoryRedisClient) set(key string, value []u8, ttl_seconds ?i64) ! {
	if m.fail_set {
		return error('set failed')
	}
	m.data[key] = value.clone()
	if ttl := ttl_seconds {
		m.expires[key] = time.now().unix_milli() + ttl * 1000
	} else {
		m.expires.delete(key)
	}
}

fn (mut m MemoryRedisClient) del(keys []string) !int {
	if m.fail_del {
		return error('del failed')
	}
	m.deleted << keys.clone()
	mut count := 0
	for key in keys {
		if key in m.data {
			m.data.delete(key)
			count++
		}
		m.expires.delete(key)
	}
	return count
}

fn (mut m MemoryRedisClient) keys(pattern string) ![]string {
	if m.fail_keys {
		return error('keys failed')
	}
	m.scan_calls << pattern
	now := time.now().unix_milli()
	mut out := []string{}
	for key, _ in m.data {
		if key in m.expires && m.expires[key] <= now {
			continue
		}
		ok := match(key, pattern)
		if ok {
			out << key
		}
	}
	out.sort()
	return out
}

fn (mut m MemoryRedisClient) ttl(key string) !i64 {
	if m.fail_ttl {
		return error('ttl failed')
	}
	if key !in m.data {
		return -2
	}
	if key !in m.expires {
		return -1
	}
	remaining := m.expires[key] - time.now().unix_milli()
	if remaining < 0 {
		return -2
	}
	return remaining / 1000
}

fn (mut m MemoryRedisClient) expire(key string, seconds i64) !bool {
	if m.fail_expire {
		return error('expire failed')
	}
	if key !in m.data {
		return false
	}
	m.expires[key] = time.now().unix_milli() + seconds * 1000
	return true
}

fn (mut m MemoryRedisClient) ping() ! {
	if m.fail_ping {
		return error('ping failed')
	}
	m.pings++
}

fn (mut m MemoryRedisClient) quit() ! {
	m.quit_called = true
}

fn (m &MemoryRedisClient) is_cluster() bool {
	return m.cluster
}

fn (m &MemoryRedisClient) nodes() []RedisCacherClient {
	return m.masters
}

// MemoryRedisLockHandle — захваченный лок.
@[heap]
struct MemoryRedisLockHandle {
mut:
	owner &MemoryRedisLockClient = unsafe { nil }
	key   string
}

fn (mut h MemoryRedisLockHandle) unlock() ! {
	if h.owner != unsafe { nil } {
		h.owner.unlocks++
	}
}

// MemoryRedisLockClient — redlock в памяти.
@[heap]
struct MemoryRedisLockClient {
mut:
	lock_keys  []string
	try_keys   []string
	unlocks    int
	fail       bool
	fail_try   bool
}

fn (mut l MemoryRedisLockClient) lock(key string, ttl_ms i64) !RedisLock {
	if l.fail {
		return error('redlock unavailable')
	}
	_ = ttl_ms
	l.lock_keys << key
	return RedisLock(&MemoryRedisLockHandle{
		owner: l
		key:   key
	})
}

fn (mut l MemoryRedisLockClient) try_lock(key string, ttl_ms i64) !RedisLock {
	if l.fail || l.fail_try {
		return error('redlock busy')
	}
	_ = ttl_ms
	l.try_keys << key
	return RedisLock(&MemoryRedisLockHandle{
		owner: l
		key:   key
	})
}

// RedisTestMetrics — реестр метрик для тестов.
@[heap]
struct RedisTestMetrics {
mut:
	registered []string
	counters   []string
	values     []f64
}

fn (mut m RedisTestMetrics) register(name string, metric_type string, opts map[string]Dyn) {
	_ = opts
	m.registered << '${name}:${metric_type}'
}

fn (mut m RedisTestMetrics) increment(name string) {
	m.counters << name
}

fn (mut m RedisTestMetrics) observe(name string, value f64) {
	_ = name
	m.values << value
}

// RedisTestHost — хост кешера (namespace + метрики).
@[heap]
struct RedisTestHost {
mut:
	ns       string
	metrics_ ?CacherMetrics
}

fn (h &RedisTestHost) namespace() string {
	return h.ns
}

fn (h &RedisTestHost) logger() ?CacherLogger {
	return none
}

fn (h &RedisTestHost) metrics() ?CacherMetrics {
	return h.metrics_
}

fn new_test_redis_cacher(prefix string) (&RedisCacher, &MemoryRedisClient) {
	mem := new_memory_redis_client()
	mut c := new_redis_cacher(RedisCacherOptions{
		cacher: CacherOptions{
			prefix: prefix
			ttl:    f64(60)
		}
	})
	c.client = RedisCacherClient(mem)
	c.init(none)
	return c, mem
}

fn test_redis_cacher_defaults() {
	c := new_redis_cacher(none)
	assert c.base.prefix == ''
	assert c.connected == false
	c.init(none)
	assert c.base.prefix == 'MOL-'
	assert c.warnings.len == 1
	assert c.warnings[0].contains('client is not initialized')
}

fn test_redis_cacher_init_uses_prefix_and_metrics() {
	mut metrics := &RedisTestMetrics{}
	host := &RedisTestHost{
		ns:       'test'
		metrics_: CacherMetrics(metrics)
	}
	mem := new_memory_redis_client()
	mut c := new_redis_cacher(RedisCacherOptions{
		cacher: CacherOptions{
			prefix: 'CACHE'
		}
	})
	c.client = RedisCacherClient(mem)
	c.init(CacherHost(host))
	assert c.base.prefix == 'CACHE-'
	assert c.connected
	assert c.infos.contains('Redis cacher connected.')
	assert c.debugs.contains('Redis Cacher created. Prefix: CACHE-')
	assert metrics.registered.contains('${moleculer_cacher_get_total}:counter')
	assert metrics.registered.contains('${moleculer_cacher_set_time}:histogram')
}

fn test_redis_cacher_set_get_roundtrip() {
	mut c, mut mem := new_test_redis_cacher('MOL')
	data := map[string]Dyn{
		'id':   Dyn(1)
		'name': Dyn('John')
	}
	c.set('user', Dyn(data), none)!
	assert 'MOL-user' in mem.data
	assert mem.data['MOL-user'].len > 0

	got := c.get('user')!
	m := as_map(got.value)
	assert as_int(m['id']) == 1
	assert as_string(m['name']) == 'John'

	entry := c.lookup('user')!
	assert entry.found
	assert as_map(entry.data).len == 2
}

fn test_redis_cacher_missing_response() {
	mut c, _ := new_test_redis_cacher('MOL')
	c.base.opts.missing_response = Dyn('MISS')
	got := c.get('absent')!
	assert as_string(got.value) == 'MISS'
	entry := c.lookup('absent')!
	assert !entry.found
	assert as_string(entry.data) == 'MISS'
}

fn test_redis_cacher_set_uses_ttl() {
	mut c, mut mem := new_test_redis_cacher('MOL')
	c.set('with-ttl', Dyn(1), f64(30))!
	assert 'MOL-with-ttl' in mem.expires

	c.set('fallback', Dyn(2), none)!
	assert 'MOL-fallback' in mem.expires
	left := mem.expires['MOL-fallback'] - time.now().unix_milli()
	assert left > 55_000 && left <= 60_000
}

fn test_redis_cacher_del_prefixes_keys() {
	mut c, mut mem := new_test_redis_cacher('MOL')
	c.set('a', Dyn(1), none)!
	c.set('b', Dyn(2), none)!
	c.set('c', Dyn(3), none)!
	c.del(['a', 'b'])!
	assert mem.deleted.len == 1
	assert mem.deleted[0] == ['MOL-a', 'MOL-b']
	assert 'MOL-a' !in mem.data
	assert 'MOL-c' in mem.data
}

fn test_redis_cacher_clean_normalizes_double_star() {
	mut c, mut mem := new_test_redis_cacher('MOL')
	c.set('aa', Dyn(1), none)!
	c.set('ab', Dyn(2), none)!
	c.set('zz', Dyn(3), none)!
	c.clean(['a**'])!
	assert mem.scan_calls[0] == 'MOL-a*'
	assert 'MOL-aa' !in mem.data
	assert 'MOL-ab' !in mem.data
	assert 'MOL-zz' in mem.data
}

fn test_redis_cacher_clean_default_pattern() {
	mut c, mut mem := new_test_redis_cacher('MOL')
	c.set('x', Dyn(1), none)!
	c.set('y', Dyn(2), none)!
	c.clean([])!
	assert mem.scan_calls[0] == 'MOL-*'
	assert mem.data.len == 0
}

fn test_redis_cacher_get_with_ttl() {
	mut c, _ := new_test_redis_cacher('MOL')
	c.set('ttl-key', Dyn(map[string]Dyn{'v': Dyn(5)}), f64(30))!
	entry := c.get_with_ttl('ttl-key')!
	assert entry.found
	assert as_int(as_map(entry.data)['v']) == 5
	ttl := entry.ttl or { -2.0 }
	assert ttl > 0 && ttl <= 30

	// `opts.ttl` снимаем ДО записи: иначе ключ уходит с TTL по умолчанию
	// (60 с из хелпера), и Redis честно возвращает остаток, а не -1.
	c.base.opts.ttl = none
	c.set('no-ttl', Dyn(1), none)!
	plain := c.get_with_ttl('no-ttl')!
	assert plain.found
	assert (plain.ttl or { -99.0 }) == -1.0
}

fn test_redis_cacher_parse_error_returns_missing() {
	mut c, mut mem := new_test_redis_cacher('MOL')
	mem.data['MOL-bad'] = 'not json'.bytes()
	entry := c.lookup('bad')!
	assert !entry.found
	assert c.errors.len == 1
	assert c.errors[0].contains('Redis result parse error.')
}

fn test_redis_cacher_get_cache_keys_strips_prefix() {
	mut c, mut mem := new_test_redis_cacher('MOL')
	c.set('b', Dyn(2), none)!
	c.set('a', Dyn(1), none)!
	mem.data['other'] = 'x'.bytes()
	keys := c.get_cache_keys() or { panic('keys expected') }
	assert keys.len == 2
	assert keys[0].key == 'a'
	assert keys[1].key == 'b'
}

fn test_redis_cacher_lock_without_redlock() {
	mut c, _ := new_test_redis_cacher('MOL')
	c.acquire_lock('job', none) or {
		assert err.msg().contains("The 'redlock' package is missing or redlock is disabled.")
	}
	assert c.errors.len == 1
	assert c.errors[0].contains("'redlock' package is missing")

	unlock := c.lock('job', none)!
	assert unlock.is_released()
	unlock2 := c.try_lock('job', none)!
	assert unlock2.is_released()
}

fn test_redis_cacher_lock_with_redlock() {
	mut c, _ := new_test_redis_cacher('MOL')
	mut locks := &MemoryRedisLockClient{}
	c.redlock = RedisLockClient(locks)
	c.acquire_lock('job', f64(5))!
	assert locks.lock_keys == ['MOL-job-lock']
	c.release_lock('job')!
	assert locks.unlocks == 1
}

fn test_redis_cacher_ping_poll() {
	mut mem := new_memory_redis_client()
	mut c := new_redis_cacher(RedisCacherOptions{
		cacher:        CacherOptions{prefix: 'MOL'}
		ping_interval: i64(1000)
	})
	c.client = RedisCacherClient(mem)
	c.init(none)
	c.next_ping_ms = 1000
	c.poll(999)
	assert mem.pings == 0
	c.poll(1000)
	assert mem.pings == 1
	assert c.connected
	assert c.debugs.contains('Sent PING to Redis Server')

	mem.fail_ping = true
	c.poll(2000)
	assert !c.connected
	assert c.events.len == 1
	assert c.events[0].typ == failed_send_ping
}

fn test_redis_cacher_close_quits_client() {
	mut c, mut mem := new_test_redis_cacher('MOL')
	c.close()!
	assert mem.quit_called
	assert !c.connected
}

fn test_redis_cacher_del_error_logs_and_returns() {
	mut c, mut mem := new_test_redis_cacher('MOL')
	mem.fail_del = true
	c.del(['x']) or {
		assert err.msg() == 'del failed'
	}
	assert c.errors.len == 1
	assert c.errors[0].contains("Redis 'del' error. Key: MOL-x")
}

fn test_redis_cacher_cluster_scan_del() {
	mut c, mut mem := new_test_redis_cacher('MOL')
	mut master1 := new_memory_redis_client()
	mut master2 := new_memory_redis_client()
	master1.data['MOL-a'] = '1'.bytes()
	master2.data['MOL-b'] = '2'.bytes()
	mem.cluster = true
	mem.masters = [RedisCacherClient(master1), RedisCacherClient(master2)]

	c.clean(['*'])!
	assert master1.data.len == 0
	assert master2.data.len == 0
	assert mem.scan_calls.len == 0
}
