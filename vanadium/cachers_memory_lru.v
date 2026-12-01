module vanadium

// Порт `src/cachers/memory-lru.js` (281 строка) из MoleculerJS v0.15.2.
//
// LRU-кешер поверх `LRUCache` из npm-пакета `lru-cache`. Здесь LRU реализован
// вручную: двусвязный список индексов в `entries` + `index: map[string]int`.
//
// Отличия от оригинала, неизбежные в V:
//   * внешней зависимости `lru-cache` нет — свой `CacherLru` с тем же
//     поведением: `max` (вытеснение самого старого), `ttl` (протухание),
//     `updateAgeOnGet` (продление TTL при чтении, включается когда задан
//     `opts.ttl`), `purgeStale()` (чистка протухших);
//   * `setInterval(checkTTL, 30s)` заменён явным `start_ttl_timer()` из `init`
//     (как и в `cachers_memory.v`);
//   * `cache` не потокобезопасен → все операции под `sync.Mutex`;
//   * `lock()`/`tryLock()` возвращают `CacherUnlock` вместо функции;
//   * `clone: true | function` — `CacherOptions.clone_mode`/`clone_fn`;
//   * `getWithTTL` в JS всегда отдаёт `ttl: null` («There are no way to get
//     the ttl of LRU cache») — сохранено: `CacheEntry.ttl` не заполняется;
//   * `init` предупреждает о `lock.staleTime`, как в JS;
//   * `getCacheKeys()` в JS отдаёт `[{key}]` без `expiresAt`; здесь отдаётся
//     `CacheKeyInfo` с `expires_at = none` для совместимости формы.
//
// TODO(port): подписка на `$transporter.connected` в `init` (нет шины
// брокера); `getCacheKeys()` может отдавать реальный `expires_at`, если
// понадобится.

import sync
import time

// LruEntry — запись LRU-списка.
struct LruEntry {
mut:
	key    string
	data   Dyn
	expire i64 // 0 — бессрочно
	prev   int = -1
	next   int = -1
}

// CacherLru — минимальная замена `lru-cache` (см. шапку файла).
@[heap]
struct CacherLru {
mut:
	entries  []LruEntry
	index    map[string]int
	free     []int
	head     int = -1
	tail     int = -1
	max      int
	default_ttl_ms    i64
	update_age_on_get bool
}

// new_cacher_lru — `new LRUCache({ max, ttl, updateAgeOnGet })`.
fn new_cacher_lru(max int, default_ttl_ms i64) CacherLru {
	return CacherLru{
		entries:           []LruEntry{}
		index:             map[string]int{}
		free:              []int{}
		head:              -1
		tail:              -1
		max:               if max > 0 { max } else { 1000 }
		default_ttl_ms:    default_ttl_ms
		update_age_on_get: default_ttl_ms > 0
	}
}

// len — число записей.
fn (mut l CacherLru) len() int {
	return l.index.len
}

// unlink — вынуть узел из списка, не удаляя запись.
fn (mut l CacherLru) unlink(idx int) {
	e := l.entries[idx]
	if e.prev >= 0 {
		l.entries[e.prev].next = e.next
	} else {
		l.head = e.next
	}
	if e.next >= 0 {
		l.entries[e.next].prev = e.prev
	} else {
		l.tail = e.prev
	}
	l.entries[idx].prev = -1
	l.entries[idx].next = -1
}

// push_front — поставить узел в начало списка (самый свежий).
fn (mut l CacherLru) push_front(idx int) {
	l.entries[idx].prev = -1
	l.entries[idx].next = l.head
	if l.head >= 0 {
		l.entries[l.head].prev = idx
	}
	l.head = idx
	if l.tail < 0 {
		l.tail = idx
	}
}

// move_to_front — отметить узел как недавно использованный.
fn (mut l CacherLru) move_to_front(idx int) {
	if l.head == idx {
		return
	}
	l.unlink(idx)
	l.push_front(idx)
}

// index_of — индекс узла по ключу или -1.
fn (mut l CacherLru) index_of(key string) int {
	if key in l.index {
		return l.index[key]
	}
	return -1
}

// touch — продлить TTL (если включено) и поднять узел в начало.
fn (mut l CacherLru) touch(idx int) {
	if l.update_age_on_get && l.default_ttl_ms > 0 && l.entries[idx].expire != 0 {
		l.entries[idx].expire = time.now().unix_milli() + l.default_ttl_ms
	}
	l.move_to_front(idx)
}

// get — значение по ключу; `none`, если ключа нет или запись протухла.
fn (mut l CacherLru) get(key string) ?Dyn {
	idx := l.index_of(key)
	if idx < 0 {
		return none
	}
	if l.entries[idx].expire != 0 && l.entries[idx].expire < time.now().unix_milli() {
		l.remove(key)
		return none
	}
	l.touch(idx)
	return l.entries[idx].data
}

// set — записать значение; `ttl` в секундах, `none` — TTL кеша по умолчанию.
fn (mut l CacherLru) set(key string, data Dyn, ttl ?f64) {
	now := time.now().unix_milli()
	mut expire := i64(0)
	if t := ttl {
		expire = now + i64(t * 1000.0)
	} else if l.default_ttl_ms > 0 {
		expire = now + l.default_ttl_ms
	}
	if key in l.index {
		idx := l.index[key]
		l.entries[idx].data = data
		l.entries[idx].expire = expire
		l.move_to_front(idx)
		return
	}
	if l.index.len >= l.max {
		l.evict_tail()
	}
	mut idx := l.entries.len
	if l.free.len > 0 {
		idx = l.free[l.free.len - 1]
		l.free.delete_last()
		l.entries[idx] = LruEntry{
			key:    key
			data:   data
			expire: expire
		}
	} else {
		l.entries << LruEntry{
			key:    key
			data:   data
			expire: expire
		}
	}
	l.index[key] = idx
	l.push_front(idx)
}

// evict_tail — вытеснить самую старую запись (JS `max` в `lru-cache`).
fn (mut l CacherLru) evict_tail() {
	if l.tail < 0 {
		return
	}
	idx := l.tail
	key := l.entries[idx].key
	l.unlink(idx)
	l.index.delete(key)
	l.entries[idx] = LruEntry{
		data: Dyn(0)
	}
	l.free << idx
}

// remove — удалить запись по ключу; `true`, если запись была.
fn (mut l CacherLru) remove(key string) bool {
	if key !in l.index {
		return false
	}
	idx := l.index[key]
	l.unlink(idx)
	l.index.delete(key)
	l.entries[idx] = LruEntry{
		data: Dyn(0)
	}
	l.free << idx
	return true
}

// purge_stale — `purgeStale()`: удалить протухшие записи, вернуть их ключи.
fn (mut l CacherLru) purge_stale() []string {
	now := time.now().unix_milli()
	mut stale := []string{}
	for key, idx in l.index {
		if l.entries[idx].expire != 0 && l.entries[idx].expire < now {
			stale << key
		}
	}
	for key in stale {
		l.remove(key)
	}
	return stale
}

// keys — ключи в порядке LRU (сначала самые свежие).
fn (mut l CacherLru) keys() []string {
	mut out := []string{}
	mut idx := l.head
	for idx >= 0 {
		out << l.entries[idx].key
		idx = l.entries[idx].next
	}
	return out
}

// expires_at — момент протухания записи (`none` для бессрочных).
fn (mut l CacherLru) expires_at(key string) ?i64 {
	idx := l.index_of(key)
	if idx < 0 {
		return none
	}
	if l.entries[idx].expire == 0 {
		return none
	}
	return l.entries[idx].expire
}

// MemoryLRUCacher — LRU-кешер (JS `class MemoryLRUCacher extends BaseCacher`).
@[heap]
pub struct MemoryLRUCacher {
pub mut:
	base  CacherBase
	mu    &sync.Mutex
	lru   CacherLru
	lck   Lock
	timer_running bool
	stop_timer chan bool
}

// new_memory_lru_cacher — `new MemoryLRUCacher(opts)`.
//
// `opts.max` — предел записей (по умолчанию 1000), `opts.ttl` — TTL в секундах
// (в LRU хранится в миллисекундах, как в JS).
pub fn new_memory_lru_cacher(opts ?CacherOptions) &MemoryLRUCacher {
	o := opts or { cacher_options_default() }
	mut default_ttl_ms := i64(0)
	if ttl := o.ttl {
		default_ttl_ms = i64(ttl * 1000.0)
	}
	mut c := &MemoryLRUCacher{
		base:       new_cacher_base(opts)
		mu:         sync.new_mutex()
		lru:        new_cacher_lru(o.max, default_ttl_ms)
		lck:        new_lock()
		stop_timer: chan bool{cap: 1}
	}
	c.base.ops = c
	return c
}

// new_memory_lru_cacher_from_map — `new MemoryLRUCacher(opts)` из `map[string]Dyn`.
pub fn new_memory_lru_cacher_from_map(opts map[string]Dyn) &MemoryLRUCacher {
	return new_memory_lru_cacher(cacher_options_from_map(opts))
}

// init — инициализация (JS `init(broker)`): базовый `init`, `connected`,
// предупреждение о неподдерживаемом `lock.staleTime`, запуск чистки TTL.
pub fn (mut c MemoryLRUCacher) init(host ?CacherHost) {
	c.base.init(host)
	c.base.connected = true
	c.warn_stale_time()
	c.start_ttl_timer()
}

// warn_stale_time — предупреждение из JS `init`, если задан `lock.staleTime`.
fn (mut c MemoryLRUCacher) warn_stale_time() {
	lock_opts := c.base.opts.lock
	if lock_opts.enabled && lock_opts.stale_time != none {
		c.base.warn('setting lock.staleTime with MemoryLRUCacher is not supported.')
	}
}

// close — остановка таймера.
pub fn (mut c MemoryLRUCacher) close() ! {
	if c.timer_running {
		c.timer_running = false
		select {
			c.stop_timer <- true {}
			else {}
		}
	}
}

// start_ttl_timer — запуск периодической чистки (JS `setInterval(checkTTL, 30s)`).
pub fn (mut c MemoryLRUCacher) start_ttl_timer() {
	if c.timer_running {
		return
	}
	c.timer_running = true
	stop := c.stop_timer
	go c.ttl_loop(stop)
}

// ttl_loop — поток чистки.
fn (mut c MemoryLRUCacher) ttl_loop(stop chan bool) {
	for {
		time.sleep(cacher_ttl_check_interval)
		select {
			_ := <-stop {
				return
			}
			else {}
		}
		c.check_ttl()
	}
}

// clone_data — клонирование значения при записи/чтении.
fn (c &MemoryLRUCacher) clone_data(data Dyn) Dyn {
	if c.base.opts.clone_mode == .deep {
		return clone_deep(data)
	}
	if f := c.base.opts.clone_fn {
		return f(data)
	}
	return data
}

// get — `get(key)`.
pub fn (mut c MemoryLRUCacher) get(key string) !AnyValue {
	entry := c.lookup(key)!
	return any_value(entry.data)
}

// lookup — `get` с явным признаком попадания (расширение порта).
pub fn (mut c MemoryLRUCacher) lookup(key string) !CacheEntry {
	c.base.debug('GET ${key}')
	c.base.metric_inc(moleculer_cacher_get_total)
	start := time.ticks()
	mut entry := CacheEntry{
		data: c.base.missing_response()
	}
	c.mu.lock()
	if value := c.lru.get(key) {
		c.base.debug('FOUND ${key}')
		c.base.metric_inc(moleculer_cacher_found_total)
		entry = CacheEntry{
			data:  c.clone_data(value)
			found: true
		}
	}
	c.mu.unlock()
	c.base.metric_timer_end(moleculer_cacher_get_time, start)
	return entry
}

// set — `set(key, data, ttl)`; `ttl` в секундах.
pub fn (mut c MemoryLRUCacher) set(key string, data Dyn, ttl ?f64) !AnyValue {
	c.base.metric_inc(moleculer_cacher_set_total)
	start := time.ticks()
	mut effective_ttl := ttl
	if effective_ttl == none {
		effective_ttl = c.base.opts.ttl
	}
	cloned := c.clone_data(data)
	c.mu.lock()
	c.lru.set(key, cloned, effective_ttl)
	c.mu.unlock()
	c.base.metric_timer_end(moleculer_cacher_set_time, start)
	return any_value(cloned)
}

// del — `del(key)`: удаляет один или несколько ключей.
pub fn (mut c MemoryLRUCacher) del(keys []string) ! {
	c.base.metric_inc(moleculer_cacher_del_total)
	start := time.ticks()
	c.mu.lock()
	for key in keys {
		c.lru.remove(key)
	}
	c.mu.unlock()
	c.base.metric_timer_end(moleculer_cacher_del_time, start)
}

// clean — `clean(match)`: удаляет ключи, подходящие под шаблоны.
pub fn (mut c MemoryLRUCacher) clean(matches []string) ! {
	c.base.metric_inc(moleculer_cacher_clean_total)
	start := time.ticks()
	mut patterns := []string{}
	for m in matches {
		patterns << m
	}
	if patterns.len == 0 {
		patterns << '**'
	}
	c.mu.lock()
	keys := c.lru.keys()
	mut to_delete := []string{}
	for key in keys {
		for pattern in patterns {
			ok := match(key, pattern)
			if ok {
				to_delete << key
				break
			}
		}
	}
	for key in to_delete {
		c.lru.remove(key)
	}
	c.mu.unlock()
	c.base.metric_timer_end(moleculer_cacher_clean_time, start)
}

// get_with_ttl — `getWithTTL(key)`: в LRU остаток TTL недоступен, `ttl = none`.
pub fn (mut c MemoryLRUCacher) get_with_ttl(key string) !CacheEntry {
	mut entry := CacheEntry{
		data: c.base.missing_response()
	}
	c.mu.lock()
	if value := c.lru.get(key) {
		entry = CacheEntry{
			data:  c.clone_data(value)
			found: true
		}
	}
	c.mu.unlock()
	return entry
}

// lock — `lock(key, ttl)`: блокирующий захват лока.
pub fn (mut c MemoryLRUCacher) lock(key string, ttl ?f64) !CacherUnlock {
	c.lck.acquire(key)
	return new_cacher_unlock(&c.lck, key)
}

// try_lock — `tryLock(key, ttl)`: неблокирующий захват, иначе ошибка `Locked.`.
pub fn (mut c MemoryLRUCacher) try_lock(key string, ttl ?f64) !CacherUnlock {
	if c.lck.is_locked(key) {
		return moleculer_error('Locked.', 500, 'MOLECULER_ERROR', map[string]Dyn{})
	}
	c.lck.acquire(key)
	return new_cacher_unlock(&c.lck, key)
}

// check_ttl — `checkTTL()`: `cache.purgeStale()` в JS.
pub fn (mut c MemoryLRUCacher) check_ttl() {
	c.mu.lock()
	stale := c.lru.purge_stale()
	for key in stale {
		c.base.debug('EXPIRED ${key}')
		c.base.metric_inc(moleculer_cacher_expired_total)
	}
	c.mu.unlock()
}

// get_cache_keys — `getCacheKeys()`: ключи кеша.
pub fn (mut c MemoryLRUCacher) get_cache_keys() ?[]CacheKeyInfo {
	mut out := []CacheKeyInfo{}
	c.mu.lock()
	for key in c.lru.keys() {
		out << CacheKeyInfo{
			key:        key
			expires_at: c.lru.expires_at(key)
		}
	}
	c.mu.unlock()
	return out
}

// middleware — порт `middleware()` базового класса.
pub fn (c &MemoryLRUCacher) middleware() Middleware {
	return c.base.middleware()
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &LruEntry) str() string {
	return 'LruEntry'
}
