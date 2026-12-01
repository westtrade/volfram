module vanadium

// Порт `src/cachers/memory.js` (292 строки) из MoleculerJS v0.15.2.
//
// Кеш в памяти процесса: `Map` ключ → `{data, expire}`, TTL в секундах,
// периодическая чистка протухших записей, клонирование значений и лок на ключ.
//
// Отличия от оригинала, неизбежные в V:
//   * `setInterval(checkTTL, 30s)` из конструктора заменён явным
//     `start_ttl_timer()` (вызывается из `init`): в V поток нельзя запускать
//     в конструкторе — тесты и `close()` от этого зависят. Интервал тот же,
//     30 секунд, `unref()` не нужен (поток завершается по `close`);
//   * `this.cache` — `Map` с порядком вставки; в V `map` без порядка, но
//     `MemoryCacher` порядок и не использует (в отличие от LRU);
//   * `Map` в V не потокобезопасен, а таймер чистит его из другого потока,
//     поэтому все операции с `cache` взяты под `sync.Mutex` (`mu`). В JS
//     однопоточность делала это ненужным;
//   * `lock()`/`tryLock()` в JS возвращают функцию `unlock`, в V —
//     `CacherUnlock` с методом `unlock()`; `ttl` лока, как и в JS, не
//     используется (`Lock` его не поддерживает);
//   * `clone: true | function` в JS — одно поле; здесь `CacherOptions.clone_mode`
//     и `clone_fn` (см. `cachers_base.v`);
//   * `getWithTTL` возвращает `CacheEntry` с явным `found` вместо `{data, ttl}`,
//     где промах — это `data === missingResponse`;
//   * `del(key)` в JS принимает строку или массив; в V — `[]string`
//     (`CacherOps.del`), для одиночного ключа используйте `[key]`;
//   * `clean()` без аргументов в JS означает `"**"`; здесь то же для пустого
//     списка `matches`;
//   * `broker.localBus.on("$transporter.connected", () => this.clean())` не
//     перенесён: шины брокера ещё нет (TODO(port)).
//
// TODO(port): подписка на `$transporter.connected` в `init`, когда появится
// `ServiceBroker`; `getCacheKeys()` в JS отдаёт `{key, expiresAt}` — здесь
// `CacheKeyInfo`.

import sync
import time

// cacher_ttl_check_interval — период чистки протухших записей (JS 30 секунд).
const cacher_ttl_check_interval = 30 * time.second

// MemoryCacheItem — запись кеша в памяти (JS `{ data, expire }`).
pub struct MemoryCacheItem {
pub mut:
	data Dyn
	// expire — момент протухания в миллисекундах; `none` = бессрочно.
	expire ?i64
}

// MemoryCacher — кешер в памяти (JS `class MemoryCacher extends Cacher`).
@[heap]
pub struct MemoryCacher {
pub mut:
	base CacherBase
	mu   &sync.Mutex
	cache map[string]MemoryCacheItem
	// lck — лок на ключи (JS `this._lock = new Lock()`).
	lck Lock
	timer_running bool
	stop_timer chan bool
}

// new_memory_cacher — `new MemoryCacher(opts)`.
//
// В отличие от JS, таймер здесь не запускается: см. `start_ttl_timer`/`init`.
pub fn new_memory_cacher(opts ?CacherOptions) &MemoryCacher {
	mut c := &MemoryCacher{
		base:       new_cacher_base(opts)
		mu:         sync.new_mutex()
		cache:      map[string]MemoryCacheItem{}
		lck:        new_lock()
		stop_timer: chan bool{cap: 1}
	}
	c.base.ops = c
	return c
}

// new_memory_cacher_from_map — `new MemoryCacher(opts)` из `map[string]Dyn`.
pub fn new_memory_cacher_from_map(opts map[string]Dyn) &MemoryCacher {
	return new_memory_cacher(cacher_options_from_map(opts))
}

// init — инициализация (JS `init(broker)`): базовый `init` + `connected` +
// запуск чистки TTL.
pub fn (mut c MemoryCacher) init(host ?CacherHost) {
	c.base.init(host)
	c.base.connected = true
	c.start_ttl_timer()
}

// close — остановка таймера (JS `clearInterval(this.timer)`).
pub fn (mut c MemoryCacher) close() ! {
	if c.timer_running {
		c.timer_running = false
		select {
			c.stop_timer <- true {}
			else {}
		}
	}
}

// start_ttl_timer — запуск периодической чистки (JS `setInterval(checkTTL, 30s)`).
pub fn (mut c MemoryCacher) start_ttl_timer() {
	if c.timer_running {
		return
	}
	c.timer_running = true
	stop := c.stop_timer
	go c.ttl_loop(stop)
}

// ttl_loop — поток чистки: спит 30 секунд, затем проверяет стоп-канал.
fn (mut c MemoryCacher) ttl_loop(stop chan bool) {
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
fn (c &MemoryCacher) clone_data(data Dyn) Dyn {
	if c.base.opts.clone_mode == .deep {
		return clone_deep(data)
	}
	if f := c.base.opts.clone_fn {
		return f(data)
	}
	return data
}

// get — `get(key)`.
pub fn (mut c MemoryCacher) get(key string) !AnyValue {
	entry := c.lookup(key)!
	return any_value(entry.data)
}

// lookup — `get` с явным признаком попадания (расширение порта).
pub fn (mut c MemoryCacher) lookup(key string) !CacheEntry {
	c.base.debug('GET ${key}')
	c.base.metric_inc(moleculer_cacher_get_total)
	start := time.ticks()
	mut entry := CacheEntry{
		data: c.base.missing_response()
	}
	c.mu.lock()
	if key in c.cache {
		item := c.cache[key]
		now := time.now().unix_milli()
		mut is_expired := false
		if expire := item.expire {
			if expire < now {
				is_expired = true
			}
		}
		if is_expired {
			c.cache.delete(key)
			c.base.debug('EXPIRED ${key}')
			c.base.metric_inc(moleculer_cacher_expired_total)
		} else {
			c.base.debug('FOUND ${key}')
			c.base.metric_inc(moleculer_cacher_found_total)
			entry = CacheEntry{
				data:  c.clone_data(item.data)
				found: true
			}
		}
	}
	c.mu.unlock()
	c.base.metric_timer_end(moleculer_cacher_get_time, start)
	return entry
}

// set — `set(key, data, ttl)`; `ttl` в секундах, `0` — бессрочно.
pub fn (mut c MemoryCacher) set(key string, data Dyn, ttl ?f64) !AnyValue {
	c.base.metric_inc(moleculer_cacher_set_total)
	start := time.ticks()
	mut effective_ttl := ttl
	if effective_ttl == none {
		effective_ttl = c.base.opts.ttl
	}
	cloned := c.clone_data(data)
	item := MemoryCacheItem{
		data:   cloned
		expire: cacher_ttl_expire(effective_ttl)
	}
	c.mu.lock()
	c.cache[key] = item
	c.mu.unlock()
	c.base.metric_timer_end(moleculer_cacher_set_time, start)
	return any_value(cloned)
}

// del — `del(key)`: удаляет один или несколько ключей.
pub fn (mut c MemoryCacher) del(keys []string) ! {
	c.base.metric_inc(moleculer_cacher_del_total)
	start := time.ticks()
	c.mu.lock()
	for key in keys {
		c.cache.delete(key)
	}
	c.mu.unlock()
	c.base.metric_timer_end(moleculer_cacher_del_time, start)
}

// clean — `clean(match)`: удаляет ключи, подходящие под шаблоны.
//
// Пустой список шаблонов означает `"**"`, как вызов без аргумента в JS.
pub fn (mut c MemoryCacher) clean(matches []string) ! {
	c.base.metric_inc(moleculer_cacher_clean_total)
	start := time.ticks()
	mut patterns := []string{}
	for m in matches {
		patterns << m
	}
	if patterns.len == 0 {
		patterns << '**'
	}
	mut keys := []string{}
	c.mu.lock()
	for key, _ in c.cache {
		keys << key
	}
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
		c.cache.delete(key)
	}
	c.mu.unlock()
	c.base.metric_timer_end(moleculer_cacher_clean_time, start)
}

// get_with_ttl — `getWithTTL(key)`: значение и остаток TTL (в секундах).
//
// Как и в JS, протухание здесь не проверяется: для протухшей записи
// возвращается отрицательный остаток, который превращается в `none`.
pub fn (mut c MemoryCacher) get_with_ttl(key string) !CacheEntry {
	mut entry := CacheEntry{
		data: c.base.missing_response()
	}
	c.mu.lock()
	if key in c.cache {
		mut item := c.cache[key]
		now := time.now().unix_milli()
		if expire := item.expire {
			seconds := f64(expire - now) / 1000.0
			if seconds > 0 {
				entry.ttl = seconds
			}
		}
		// JS: `if (this.opts.ttl) item.expire = Date.now() + this.opts.ttl * 1000`
		if default_ttl := c.base.opts.ttl {
			if default_ttl > 0 {
				item.expire = now + i64(default_ttl * 1000.0)
				c.cache[key] = item
			}
		}
		entry = CacheEntry{
			data:  c.clone_data(item.data)
			ttl:   entry.ttl
			found: true
		}
	}
	c.mu.unlock()
	return entry
}

// lock — `lock(key, ttl)`: блокирующий захват лока.
pub fn (mut c MemoryCacher) lock(key string, ttl ?f64) !CacherUnlock {
	c.lck.acquire(key)
	return new_cacher_unlock(&c.lck, key)
}

// try_lock — `tryLock(key, ttl)`: неблокирующий захват, иначе ошибка `Locked.`.
pub fn (mut c MemoryCacher) try_lock(key string, ttl ?f64) !CacherUnlock {
	if c.lck.is_locked(key) {
		return moleculer_error('Locked.', 500, 'MOLECULER_ERROR', map[string]Dyn{})
	}
	c.lck.acquire(key)
	return new_cacher_unlock(&c.lck, key)
}

// check_ttl — `checkTTL()`: удалить протухшие записи.
pub fn (mut c MemoryCacher) check_ttl() {
	now := time.now().unix_milli()
	c.mu.lock()
	mut expired := []string{}
	for key, item in c.cache {
		if expire := item.expire {
			if expire < now {
				expired << key
			}
		}
	}
	for key in expired {
		c.cache.delete(key)
		c.base.debug('EXPIRED ${key}')
		c.base.metric_inc(moleculer_cacher_expired_total)
	}
	c.mu.unlock()
}

// get_cache_keys — `getCacheKeys()`: ключи с моментами протухания.
pub fn (mut c MemoryCacher) get_cache_keys() ?[]CacheKeyInfo {
	mut out := []CacheKeyInfo{}
	c.mu.lock()
	for key, item in c.cache {
		out << CacheKeyInfo{
			key:        key
			expires_at: item.expire
		}
	}
	c.mu.unlock()
	return out
}

// middleware — порт `middleware()` базового класса.
pub fn (c &MemoryCacher) middleware() Middleware {
	return c.base.middleware()
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MemoryCacheItem) str() string {
	return 'MemoryCacheItem'
}
