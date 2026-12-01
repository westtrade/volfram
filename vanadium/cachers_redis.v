module vanadium

// Порт `src/cachers/redis.js` (503 строки) из MoleculerJS v0.15.2.
//
// Redis-кешер: префикс ключей, JSON-сериализация, TTL, `del`/`clean` через
// сканирование, `getWithTTL`, распределённый лок через redlock, PING-таймер и
// метрики. Сетевого клиента Redis в V 0.5.2 нет, поэтому весь обмен идёт через
// контракт `RedisCacherClient`; в тестах его реализует `MemoryRedisClient`.
//
// Отличия от оригинала, неизбежные в V:
//   * вместо пакета `ioredis` — интерфейс `RedisCacherClient` (`get`, `set`,
//     `del`, `keys`, `ttl`, `expire`, `ping`, `quit`). `scanStream` заменён на
//     `keys(pattern)`: в реальном клиенте это `SCAN` с `MATCH`, но контракт
//     отдаёт уже готовый срез ключей (батчи по 100 остаются за клиентом);
//   * `client.nodes("master")` заменён на `is_cluster()`/`nodes()` того же
//     контракта; для не-кластера `_scanDel` работает как `_nodeScanDel`;
//   * `redlock` — интерфейс `RedisLockClient` с `lock`/`try_lock`; сам redlock
//     в V не портирован. `CacherOps.lock` не может вернуть чужой `unlock`,
//     поэтому захват отдаётся напрямую через `acquire_lock`, а `lock`/`try_lock`
//     только логируют и возвращают уже освобождённый `CacherUnlock`;
//   * `setInterval(pingInterval)` заменён на `poll(now_ms)`/`tick()`: таймеров
//     в порту нет, момент следующего PING хранится в `next_ping_ms`;
//   * логгер заменён буферами `debugs`/`infos`/`warnings`/`errors`; события
//     `$cacher.error` складываются в `events` (шины брокера ещё нет);
//   * `set` в JS возвращает ответ Redis (`"OK"`); здесь возвращается
//     `Dyn("OK")`, потому что `RedisCacherClient.set` ничего не возвращает;
//   * `del` в JS возвращает число удалённых ключей; `CacherOps.del` в V
//     возвращает только ошибку — счётчик доступен из клиента;
//   * `Buffer` → `[]u8`, `Promise` → синхронные методы с `!`;
//   * `Serializer.resolve(opts.serializer)` не используется: по умолчанию
//     `DefaultPortSerializer` (JSON), пользовательский можно передать в
//     `serializer` (интерфейс `PortSerializer`); остальные имена сериализаторов
//     из Moleculer (CBOR/MsgPack/...) — TODO(port);
//   * `monitor()` ioredis не перенесён: при `monitor: true` пишется debug-запись,
//     сам поток команд клиента — TODO(port).
//
// TODO(port): реальный клиент Redis (`ioredis`-аналог) и redlock; `monitor`;
// `Serializer.resolve` для CBOR/MsgPack/Notepack/JSON-Ext; подписка на
// `$transporter.connected` (сейчас `init` не подписывается).

import time

// PortSerializer — минимальный контракт сериализатора для redis-кешера и
// redis/etcd3-обнаружителей.
//
// В JS `serialize(data)` принимает любое значение, поэтому здесь тоже `Dyn`, а
// не `map[string]Dyn`. Обнаружители дополнительно проверяют, что распакованное
// значение — объект.
pub interface PortSerializer {
	serialize(value Dyn, typ string) ![]u8
	deserialize(buf []u8, typ string) !Dyn
}

// DefaultPortSerializer — JSON-сериализатор по умолчанию.
pub struct DefaultPortSerializer {}

// serialize — `JSON.stringify` для `Dyn`.
pub fn (s DefaultPortSerializer) serialize(value Dyn, typ string) ![]u8 {
	_ = s
	_ = typ
	return json_encode_any(value).bytes()
}

// deserialize — `JSON.parse` для `Dyn`.
pub fn (s DefaultPortSerializer) deserialize(buf []u8, typ string) !Dyn {
	_ = s
	_ = typ
	return json_decode_any(buf.bytestr())
}

// default_port_serializer — сериализатор по умолчанию.
pub fn default_port_serializer() PortSerializer {
	return PortSerializer(DefaultPortSerializer{})
}

// RedisCacherClient — контракт клиента Redis, который использует кешер.
//
// `set` принимает TTL в секундах (`SET ... EX ttl`); `keys` — уже готовый
// результат `SCAN MATCH` (клиент сам ходит по курсору); `mget` не нужен
// кешеру. `is_cluster`/`nodes` заменяют `client instanceof Redis.Cluster`.
pub interface RedisCacherClient {
	get(key string) ![]u8
	set(key string, value []u8, ttl_seconds ?i64) !
	del(keys []string) !int
	keys(pattern string) ![]string
	ttl(key string) !i64
	expire(key string, seconds i64) !bool
	ping() !
	quit() !
	is_cluster() bool
	nodes() []RedisCacherClient
}

// RedisLock — захваченный распределённый лок (JS `redlock.lock()` → `unlock`).
pub interface RedisLock {
	unlock() !
}

// RedisLockClient — контракт redlock-клиента (JS `redlock`).
pub interface RedisLockClient {
	lock(key string, ttl_ms i64) !RedisLock
	try_lock(key string, ttl_ms i64) !RedisLock
}

// RedisCacherEvent — событие `$cacher.error` (JS `broadcastLocal`).
pub struct RedisCacherEvent {
pub mut:
	typ     string
	module  string = 'cacher'
	message string
}

// RedisRedlockOptions — опции redlock (JS `opts.redlock`).
pub struct RedisRedlockOptions {
pub mut:
	// clients — адреса redlock; пусто = использовать клиент кешера.
	clients []string
	// retry_count — число повторов (JS `retryCount`).
	retry_count int
}

// RedisCacherOptions — опции redis-кешера (JS `opts`).
pub struct RedisCacherOptions {
pub mut:
	// cacher — общие опции кешера (ttl, prefix, missingResponse, ...).
	cacher CacherOptions
	// ping_interval — период PING в миллисекундах (JS `pingInterval`).
	ping_interval ?i64
	// redlock_enabled — `opts.redlock !== false`.
	redlock_enabled bool = true
	// redlock — опции redlock.
	redlock RedisRedlockOptions
	// monitor — включить monitor-режим (JS `opts.monitor`).
	monitor bool
	// serializer — пользовательский сериализатор; `none` = JSON.
	serializer ?PortSerializer
}

// redis_cacher_options_from_map — собрать опции из `map[string]Dyn` (конфиг).
pub fn redis_cacher_options_from_map(m map[string]Dyn) RedisCacherOptions {
	mut o := RedisCacherOptions{
		cacher: cacher_options_from_map(m)
	}
	if 'pingInterval' in m {
		o.ping_interval = i64(as_int(m['pingInterval']))
	}
	if 'ping_interval' in m {
		o.ping_interval = i64(as_int(m['ping_interval']))
	}
	if 'redlock' in m {
		v := m['redlock']
		if v is bool {
			o.redlock_enabled = v
		} else if v is map[string]Dyn {
			if 'clients' in v {
				for item in as_array(v['clients']) {
					o.redlock.clients << as_string(item)
				}
			}
			if 'retryCount' in v {
				o.redlock.retry_count = as_int(v['retryCount'])
			}
			if 'retry_count' in v {
				o.redlock.retry_count = as_int(v['retry_count'])
			}
		}
	}
	if 'monitor' in m {
		o.monitor = as_bool(m['monitor'])
	}
	return o
}

// RedisCacher — redis-кешер (JS `class RedisCacher extends Cacher`).
@[heap]
pub struct RedisCacher {
pub mut:
	base CacherBase
	// client — внедрённый клиент Redis (JS `this.client = new Redis(...)`).
	client ?RedisCacherClient
	// connected — состояние соединения (JS `this.connected`).
	connected bool
	// ping_interval — период PING в мс (JS `opts.pingInterval`).
	ping_interval ?i64
	// next_ping_ms — момент следующего PING (замена `setInterval`).
	next_ping_ms i64
	// serializer — сериализатор значений (JS `this.serializer`).
	serializer PortSerializer
	// redlock — клиент распределённых локов (JS `this.redlock`).
	redlock ?RedisLockClient
	// redlock_enabled — `opts.redlock !== false`.
	redlock_enabled bool = true
	// monitor — включён ли monitor-режим.
	monitor bool
	// warnings/debugs/infos/errors — буферы лога (логгер ещё не портирован).
	warnings []string
	debugs   []string
	infos    []string
	errors   []string
	// events — события `$cacher.error` (JS `broadcastLocal`).
	events []RedisCacherEvent
	// held_locks — захваченные redlock-локи по ключам (для release_lock/close).
	held_locks map[string][]RedisLock
}

// new_redis_cacher — `new RedisCacher(opts)`.
pub fn new_redis_cacher(opts ?RedisCacherOptions) &RedisCacher {
	mut o := RedisCacherOptions{}
	if v := opts {
		o = v
	}
	mut ser := default_port_serializer()
	if s := o.serializer {
		ser = s
	}
	mut c := &RedisCacher{
		base:            new_cacher_base(o.cacher)
		ping_interval:   o.ping_interval
		serializer:      ser
		redlock_enabled: o.redlock_enabled
		monitor:         o.monitor
		warnings:        []string{}
		debugs:          []string{}
		infos:           []string{}
		errors:          []string{}
		events:          []RedisCacherEvent{}
		held_locks:      map[string][]RedisLock{}
	}
	c.base.ops = c
	return c
}

// new_redis_cacher_from_map — `new RedisCacher(opts)` из `map[string]Dyn`.
pub fn new_redis_cacher_from_map(opts map[string]Dyn) &RedisCacher {
	return new_redis_cacher(redis_cacher_options_from_map(opts))
}

// init — `init(broker)`: префикс, логгер, метрики, PING-таймер.
pub fn (mut c RedisCacher) init(host ?CacherHost) {
	c.base.init(host)
	c.connected = c.client != none
	c.base.connected = c.connected
	if c.connected {
		c.log_info('Redis cacher connected.')
	} else {
		c.log_warn('Redis cacher client is not initialized.')
	}
	if c.monitor {
		c.log_debug('Redis cacher entering monitoring mode...')
	}
	if interval := c.ping_interval {
		if interval > 0 {
			c.next_ping_ms = time.now().unix_milli() + interval
		}
	}
	c.log_debug('Redis Cacher created. Prefix: ' + c.base.prefix)
}

// on_ready — событие `ready` клиента (JS `client.on("ready")`).
pub fn (mut c RedisCacher) on_ready() {
	c.connected = true
	c.base.connected = true
	c.log_info('Redis cacher connected.')
}

// on_error — событие `error` клиента (JS `client.on("error")`).
pub fn (mut c RedisCacher) on_error(message string) {
	c.connected = false
	c.base.connected = false
	c.log_error(message)
	c.events << RedisCacherEvent{
		typ:     client_error
		message: message
	}
}

// close — `close()`: остановить PING и закрыть клиент.
pub fn (mut c RedisCacher) close() ! {
	c.next_ping_ms = 0
	c.connected = false
	c.base.connected = false
	c.release_all_locks() or {}
	if mut cl := c.client {
		cl.quit()!
	}
}

// get — `get(key)`: значение или `missingResponse`.
pub fn (mut c RedisCacher) get(key string) !AnyValue {
	entry := c.lookup(key)!
	return any_value(entry.data)
}

// lookup — `get` с явным признаком попадания (расширение порта, см. base).
pub fn (mut c RedisCacher) lookup(key string) !CacheEntry {
	c.base.debug('GET ${key}')
	c.base.metric_inc(moleculer_cacher_get_total)
	start := c.base.metric_timer_start()

	mut entry := CacheEntry{
		data: c.base.missing_response()
	}
	if mut cl := c.client {
		data := cl.get(c.base.prefix + key)!
		if data.len > 0 {
			c.base.debug('FOUND ${key}')
			c.base.metric_inc(moleculer_cacher_found_total)
			mut ok := true
			value := c.serializer.deserialize(data, '') or {
				ok = false
				c.log_error('Redis result parse error. ${err.msg()} data=${data.bytestr()}')
				Dyn(0)
			}
			if ok {
				entry.data = value
				entry.found = true
			}
		}
	}
	c.base.metric_timer_end(moleculer_cacher_get_time, start)
	return entry
}

// set — `set(key, data, ttl)`.
pub fn (mut c RedisCacher) set(key string, data Dyn, ttl ?f64) !AnyValue {
	c.base.metric_inc(moleculer_cacher_set_total)
	start := c.base.metric_timer_start()

	mut effective_ttl := ttl
	if effective_ttl == none {
		effective_ttl = c.base.opts.ttl
	}
	serialized := c.serializer.serialize(data, '')!
	c.base.debug('SET ${key}')
	if mut cl := c.client {
		if t := effective_ttl {
			cl.set(c.base.prefix + key, serialized, i64(t))!
		} else {
			cl.set(c.base.prefix + key, serialized, none)!
		}
	}
	c.base.metric_timer_end(moleculer_cacher_set_time, start)
	return any_value(Dyn('OK'))
}

// del — `del(keys)`: удалить ключи (с префиксом).
pub fn (mut c RedisCacher) del(keys []string) ! {
	c.base.metric_inc(moleculer_cacher_del_total)
	start := c.base.metric_timer_start()

	mut prefixed := []string{cap: keys.len}
	for key in keys {
		prefixed << c.base.prefix + key
	}
	c.base.debug('DELETE ${prefixed.join(',')}')
	if mut cl := c.client {
		cl.del(prefixed) or {
			c.log_error("Redis 'del' error. Key: ${prefixed.join(',')}. ${err.msg()}")
			return err
		}
	}
	c.base.metric_timer_end(moleculer_cacher_del_time, start)
}

// clean — `clean(matches)`: удалить ключи по шаблонам (`**` → `*`).
pub fn (mut c RedisCacher) clean(matches []string) ! {
	c.base.metric_inc(moleculer_cacher_clean_total)
	start := c.base.metric_timer_start()

	mut list := matches
	if list.len == 0 {
		list = ['*']
	}
	for m in list {
		pattern := c.base.prefix + m.replace('**', '*')
		c.base.debug('CLEAN ${m}')
		c.scan_del(pattern) or {
			c.log_error("Redis 'scanDel' error. Pattern: ${pattern}. ${err.msg()}")
			return err
		}
	}
	c.base.metric_timer_end(moleculer_cacher_clean_time, start)
}

// get_with_ttl — `getWithTTL(key)`: значение и остаток TTL в секундах.
pub fn (mut c RedisCacher) get_with_ttl(key string) !CacheEntry {
	mut entry := CacheEntry{
		data: c.base.missing_response()
	}
	if mut cl := c.client {
		data := cl.get(c.base.prefix + key)!
		ttl := cl.ttl(c.base.prefix + key)!
		entry.ttl = f64(ttl)
		if data.len > 0 {
			c.base.debug('FOUND ${key}')
			mut ok := true
			value := c.serializer.deserialize(data, '') or {
				ok = false
				c.log_error('Redis result parse error. ${err.msg()} data=${data.bytestr()}')
				Dyn(0)
			}
			if ok {
				entry.data = value
				entry.found = true
			}
		}
	}
	return entry
}

// get_cache_keys — `getCacheKeys()`: ключи без префикса.
pub fn (mut c RedisCacher) get_cache_keys() ?[]CacheKeyInfo {
	mut cl := c.client or { return none }
	keys := cl.keys(c.base.prefix + '*') or {
		c.log_error('Error occured while listing keys from node. ${err.msg()}')
		return none
	}
	mut out := []CacheKeyInfo{cap: keys.len}
	for key in keys {
		mut short := key
		if short.starts_with(c.base.prefix) {
			short = short[c.base.prefix.len..]
		}
		out << CacheKeyInfo{
			key: short
		}
	}
	return out
}

// lock — `lock(key, ttl)`: захватить redlock и вернуть `CacherUnlock`.
//
// В JS возвращается функция `unlock`; `CacherUnlock` в V не может нести
// произвольное замыкание, поэтому сам redlock-лок доступен через
// `acquire_lock`, а `release_lock`/`close` освобождают его по ключу.
pub fn (mut c RedisCacher) lock(key string, ttl ?f64) !CacherUnlock {
	c.acquire_lock(key, ttl) or {
		return unsafe { CacherUnlock{ lck: nil, done: true } }
	}
	return unsafe { CacherUnlock{ lck: nil, done: true } }
}

// try_lock — `tryLock(key, ttl)`.
pub fn (mut c RedisCacher) try_lock(key string, ttl ?f64) !CacherUnlock {
	c.acquire_lock_non_blocking(key, ttl) or {
		return unsafe { CacherUnlock{ lck: nil, done: true } }
	}
	return unsafe { CacherUnlock{ lck: nil, done: true } }
}

// acquire_lock — `redlock.lock(prefix + key + "-lock", ttl)`.
pub fn (mut c RedisCacher) acquire_lock(key string, ttl ?f64) !RedisLock {
	return c.acquire_lock_impl(key, ttl, false)
}

// acquire_lock_non_blocking — `redlockNonBlocking.lock(...)` (JS `tryLock`).
pub fn (mut c RedisCacher) acquire_lock_non_blocking(key string, ttl ?f64) !RedisLock {
	return c.acquire_lock_impl(key, ttl, true)
}

// acquire_lock_impl — общая часть `lock`/`tryLock`.
fn (mut c RedisCacher) acquire_lock_impl(key string, ttl ?f64, non_blocking bool) !RedisLock {
	if !c.redlock_enabled || c.redlock == none {
		c.handle_missing_redlock()
		return IError(moleculer_error(redis_redlock_missing_message(), 500, 'MOLECULER_ERROR',
			map[string]Dyn{}))
	}
	ttl_ms := i64(ttl or { 15000 })
	lock_key := c.base.prefix + key + '-lock'
	mut rl := c.redlock or {
		return IError(moleculer_error(redis_redlock_missing_message(), 500, 'MOLECULER_ERROR',
			map[string]Dyn{}))
	}
	handle := if non_blocking {
		rl.try_lock(lock_key, ttl_ms)!
	} else {
		rl.lock(lock_key, ttl_ms)!
	}
	if lock_key !in c.held_locks {
		c.held_locks[lock_key] = []RedisLock{}
	}
	c.held_locks[lock_key] << handle
	return handle
}

// release_lock — освободить первый redlock-лок по ключу (расширение порта).
pub fn (mut c RedisCacher) release_lock(key string) ! {
	lock_key := c.base.prefix + key + '-lock'
	if lock_key !in c.held_locks {
		return
	}
	mut handles := c.held_locks[lock_key]
	if handles.len == 0 {
		return
	}
	mut handle := handles[0]
	handles.delete(0)
	if handles.len == 0 {
		c.held_locks.delete(lock_key)
	} else {
		c.held_locks[lock_key] = handles
	}
	handle.unlock()!
}

// release_all_locks — освободить все захваченные redlock-локи.
fn (mut c RedisCacher) release_all_locks() ! {
	for key, hs in c.held_locks {
		_ = key
		mut handles := hs.clone()
		for mut handle in handles {
			handle.unlock() or {}
		}
	}
	c.held_locks.clear()
}

// handle_missing_redlock — `_handleMissingRedlock()`.
fn (mut c RedisCacher) handle_missing_redlock() {
	c.log_error(redis_redlock_missing_message())
}

// redis_redlock_missing_message — текст ошибки из оригинала.
fn redis_redlock_missing_message() string {
	return "The 'redlock' package is missing or redlock is disabled. If you want to enable cache lock, please install it with 'npm install redlock --save' command."
}

// poll — замена `setInterval(pingInterval)`: выполнить PING, если пора.
pub fn (mut c RedisCacher) poll(now_ms i64) {
	interval := c.ping_interval or { return }
	if interval <= 0 {
		return
	}
	if c.next_ping_ms == 0 {
		c.next_ping_ms = now_ms + interval
	}
	if now_ms < c.next_ping_ms {
		return
	}
	c.next_ping_ms = now_ms + interval
	c.ping() or {
		c.connected = false
		c.base.connected = false
		c.log_error('Failed to send PING to Redis Server. ${err.msg()}')
		c.events << RedisCacherEvent{
			typ:     failed_send_ping
			message: err.msg()
		}
		return
	}
	c.connected = true
	c.base.connected = true
	c.log_debug('Sent PING to Redis Server')
}

// tick — `poll` по текущим часам.
pub fn (mut c RedisCacher) tick() {
	c.poll(time.now().unix_milli())
}

// ping — отправить PING клиенту (JS `client.ping()`).
pub fn (mut c RedisCacher) ping() ! {
	if mut cl := c.client {
		cl.ping()!
	}
}

// scan_del — `_scanDel(pattern)`: кластер или один узел.
fn (mut c RedisCacher) scan_del(pattern string) ! {
	mut cl := c.client or { return }
	if cl.is_cluster() {
		for node in cl.nodes() {
			c.node_scan_del(node, pattern)!
		}
		return
	}
	c.node_scan_del(cl, pattern)!
}

// node_scan_del — `_nodeScanDel(node, pattern)`.
fn (mut c RedisCacher) node_scan_del(node RedisCacherClient, pattern string) ! {
	keys := node.keys(pattern)!
	if keys.len == 0 {
		return
	}
	node.del(keys) or {
		c.log_error("Error occured while deleting keys '${pattern}' from node. ${err.msg()}")
		return err
	}
}

// ---- буферы лога ----

fn (mut c RedisCacher) log_debug(msg string) {
	c.debugs << msg
	c.base.debug(msg)
}

fn (mut c RedisCacher) log_info(msg string) {
	c.infos << msg
}

fn (mut c RedisCacher) log_warn(msg string) {
	c.warnings << msg
	c.base.warn(msg)
}

fn (mut c RedisCacher) log_error(msg string) {
	c.errors << msg
	c.base.warn(msg)
}
