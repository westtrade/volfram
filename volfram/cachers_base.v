module volfram

// Порт `src/cachers/base.js` (535 строк) из MoleculerJS v0.15.2.
//
// Абстрактный кешер: генерация ключей (`defaultKeygen`, `_hashedKey`,
// `_generateKeyFromObject`), `middleware()` с локом и без, метрики и префикс
// ключей. Конкретные движки — `MemoryCacher` (`cachers_memory.v`) и
// `MemoryLRUCacher` (`cachers_memory_lru.v`).
//
// Отличия от оригинала, неизбежные в V:
//   * в JS абстрактные методы (`get`, `set`, …) переопределяет наследник, а
//     `middleware` вызывает их через `this`. Наследования в V нет, поэтому
//     наследник кладёт указатель на себя в `CacherBase.ops` (интерфейс
//     `CacherOps`), и middleware работает через него. Без `ops` методы базы
//     возвращают ошибку `Not implemented method!` (в JS — `throw`);
//   * `missingResponse` по умолчанию `undefined`, а признак попадания в JS —
//     сравнение `data !== missingResponse`. В V у `Dyn` нет `undefined`, и
//     такое сравнение скрывало бы законные значения (например `0`), поэтому
//     попадание определяется явным флагом `CacheEntry.found`
//     (`CacherOps.lookup`), а `missing_response` — только значение, которое
//     `get` возвращает при промахе;
//   * `clone: true` и `clone: function` в JS — одно поле; в V это
//     `clone_mode` + `clone_fn`, потому что структура не может хранить
//     «bool или функцию»;
//   * `enabled` у `action.cache` в JS может быть функцией; в V — поле
//     `enabled` плюс `enabled_fn ?CacherEnabledCheck`;
//   * `middleware()` возвращает `Middleware` (`volfram/middleware_types.v`),
//     а не литерал `{name, localAction}`; `ctx` типизирован `&Context`, а не
//     `Dyn` (в хуках `MiddlewareHooks` контекст ещё `Dyn`, см.
//     `volfram/middlewares_hooks.v`, поэтому этот кешер намеренно реализует
//     `Middleware`, как `Bulkhead`/`Retry`);
//   * `this.broker.metrics` / `broker.getLogger()` ещё не перенесены: кешер
//     получает логгер и реестр метрик через `init(host ?CacherHost)`
//     (интерфейсы `CacherLogger`/`CacherMetrics`), а не через брокера;
//   * `_.get(obj, path)` — `lodash.get` из `volfram/lodash.v`; `undefined`
//     выражается `?Dyn` (`none`);
//   * `_generateKeyFromObject` сортирует ключи объекта: в JS порядок ключей —
//     порядок вставки, в V у `map` порядка нет, сортировка делает ключ кеша
//     детерминированным (на одном и том же наборе параметров);
//   * `key.substring(0, prefixLength)` в `_hashedKey` режет байты, а не
//     UTF-16 code units, поэтому для не-ASCII параметров ключ может
//     отличаться от JS;
//   * `ttl` везде в секундах, `expire` в памяти — в миллисекундах (как в JS);
//   * `ctx.meta.$cache === false` проверяется через `is bool`, чтобы значение
//     `0`/`''` не считалось запретом кеширования (в JS строгое `=== false`).
//
// TODO(port): когда появится `ServiceBroker`, заменить `CacherHost` на него и
// перенести подписку на `$transporter.connected` (сейчас `init` не подписывается).

import crypto.sha256
import encoding.base64
import time

// CacherLogger — минимальный логгер кешера (JS `broker.getLogger("cacher")`).
pub interface CacherLogger {
	debug(msg string)
	warn(msg string)
}

// CacherMetrics — минимальный реестр метрик (JS `broker.metrics`).
//
// `register` принимает тип метрики и её опции (`rate`, `quantiles`, `unit`).
// TODO(port): заменить на `MetricRegistry`, когда появится `metrics/registry.js`.
pub interface CacherMetrics {
	register(name string, metric_type string, opts map[string]Dyn)
	increment(name string)
	observe(name string, value f64)
}

// CacherHost — то, что кешеру нужно от брокера (JS `init(broker)`).
pub interface CacherHost {
	namespace() string
	logger() ?CacherLogger
	metrics() ?CacherMetrics
}

// CacherEnabledCheck — JS `enabled(ctx)` у `action.cache`: функция-предикат,
// которая решает, кешировать ли конкретный вызов.
pub interface CacherEnabledCheck {
	enabled(ctx &Context) bool
}

// CacheKeygen — JS `keygen(action, opts, ctx)`: пользовательский генератор
// ключа. В JS он вызывается с `this = cacher`, поэтому `cacher` передан первым.
pub interface CacheKeygen {
	generate(cacher &CacherBase, action Dyn, opts CacheOptions, ctx ?&Context) string
}

// CacheCloneFn — JS `clone: function` у memory-кешеров.
pub type CacheCloneFn = fn (data Dyn) Dyn

// CacherCloneMode — режим клонирования значения при записи/чтении.
//
// В JS это `clone: true | false | function`; в V — enum + отдельный `clone_fn`.
pub enum CacherCloneMode {
	none
	deep
	custom
}

// CacherOptions — опции кешера (JS `CacherOptions`).
pub struct CacherOptions {
pub mut:
	// ttl — время жизни записи в секундах; `none` = бессрочно (JS `null`).
	ttl ?f64
	// keygen — пользовательский генератор ключа.
	keygen ?CacheKeygen
	// max_params_length — максимальная длина ключа; длиннее — хешируется.
	max_params_length ?int
	// missing_response — что возвращает `get` при промахе (JS `undefined`).
	missing_response ?Dyn
	// prefix — префикс ключей (JS `opts.prefix`, иначе `MOL-<namespace>-`).
	prefix string
	// clone_mode/clone_fn — клонирование значений (memory/lru).
	clone_mode CacherCloneMode
	clone_fn ?CacheCloneFn
	// max — максимальное число записей; только для `MemoryLRUCacher`
	// (JS `opts.max`, по умолчанию 1000).
	max int
	// lock — опции лока по умолчанию для действий (JS `opts.lock`).
	lock CacheLockOptions
}

// cacher_options_default — значения по умолчанию `new Cacher(opts)`.
pub fn cacher_options_default() CacherOptions {
	return CacherOptions{}
}

// cacher_options_from_map — собрать опции из `map[string]Dyn` (конфиг брокера).
pub fn cacher_options_from_map(m map[string]Dyn) CacherOptions {
	mut o := CacherOptions{}
	if 'ttl' in m {
		o.ttl = as_f64(m['ttl'])
	}
	if 'max_params_length' in m {
		o.max_params_length = as_int(m['max_params_length'])
	}
	if 'maxParamsLength' in m {
		o.max_params_length = as_int(m['maxParamsLength'])
	}
	if 'missing_response' in m {
		o.missing_response = m['missing_response']
	}
	if 'missingResponse' in m {
		o.missing_response = m['missingResponse']
	}
	if 'prefix' in m {
		o.prefix = as_string(m['prefix'])
	}
	if 'clone' in m {
		c := m['clone']
		if c is bool {
			o.clone_mode = if c { .deep } else { .none }
		}
	}
	if 'max' in m {
		o.max = as_int(m['max'])
	}
	if 'lock' in m {
		o.lock = cacher_lock_options(m['lock'])
	}
	return o
}

// CacheLockOptions — опции лока действия (JS `opts.lock`).
//
// `enabled` по умолчанию `false`: в JS лок включается только явно
// (`lock: true` или `lock: { enabled: true }`).
pub struct CacheLockOptions {
pub mut:
	enabled bool
	// ttl — TTL лока в секундах (в JS передаётся движку, но не используется).
	ttl ?f64
	// stale_time — через сколько секунд запись считается устаревшей и
	// обновляется в фоне (JS `staleTime`).
	stale_time ?f64
}

// CacheOptions — опции кеширования одного действия (JS `action.cache`).
pub struct CacheOptions {
pub mut:
	enabled bool = true
	// enabled_fn — JS `enabled: (ctx) => bool`.
	enabled_fn ?CacherEnabledCheck
	ttl ?f64
	// keys — список путей параметров, из которых строится ключ.
	keys []string
	// keys_set — в конфиге был сам ключ `keys`, даже если список пуст.
	//
	// В JS `defaultKeygen` проверяет `if (opts?.keys)`, а пустой массив в JS
	// истинен: при `keys: []` ключ — только имя действия, а НЕ ключ по
	// параметрам. Пустой `[]string` в V не отличает «поля нет» от «поле есть,
	// но пустое», поэтому признак хранится отдельно.
	keys_set bool
	keygen ?CacheKeygen
	lock CacheLockOptions
}

// CacheEntry — запись кеша: значение, остаток TTL и признак попадания.
//
// `found` — расширение порта: в JS попадание определялось сравнением с
// `missingResponse`, что в V скрывало бы законные значения.
pub struct CacheEntry {
pub mut:
	data Dyn
	ttl ?f64
	found bool
}

// CacheKeyInfo — элемент `getCacheKeys()` (JS `{ key, expiresAt }`).
pub struct CacheKeyInfo {
pub mut:
	key string
	expires_at ?i64
}

// CacherUnlock — функция разблокировки (JS `unlock()`), возвращаемая `lock`/`tryLock`.
//
// В V нет замыканий с изменяемым захватом, поэтому это структура с методом
// `unlock()`; повторный вызов безопасен (в JS повторный `release` — ошибка).
pub struct CacherUnlock {
mut:
	lck  &Lock
	key  string
	done bool
}

// new_cacher_unlock — создать разблокировку для ключа `key`.
pub fn new_cacher_unlock(lck &Lock, key string) CacherUnlock {
	return unsafe {
		CacherUnlock{
			lck: lck
			key: key
		}
	}
}

// unlock — освободить лок (JS `unlock()`).
pub fn (mut u CacherUnlock) unlock() {
	if u.done {
		return
	}
	u.done = true
	if u.lck == unsafe { nil } {
		return
	}
	u.lck.release(u.key)
}

// is_released — был ли лок уже освобождён (для тестов и диагностики).
pub fn (u &CacherUnlock) is_released() bool {
	return u.done
}

// CacherOps — абстрактные операции движка кеша (JS-методы наследников).
pub interface CacherOps {
	get(key string) !AnyValue
	lookup(key string) !CacheEntry
	get_with_ttl(key string) !CacheEntry
	set(key string, data Dyn, ttl ?f64) !AnyValue
	del(keys []string) !
	clean(matches []string) !
	lock(key string, ttl ?f64) !CacherUnlock
	try_lock(key string, ttl ?f64) !CacherUnlock
	get_cache_keys() ?[]CacheKeyInfo
}

// CacherBase — база кешера (JS `class Cacher`).
@[heap]
pub struct CacherBase {
pub mut:
	opts CacherOptions
	// connected — `none` = ещё не инициализирован (JS `null`).
	connected ?bool
	broker ?CacherHost
	metrics ?CacherMetrics
	logger ?CacherLogger
	prefix string
	// ops — конкретный движок (наследник), см. шапку файла.
	ops ?CacherOps
}

// new_cacher_base — `new Cacher(opts)`.
pub fn new_cacher_base(opts ?CacherOptions) CacherBase {
	mut o := cacher_options_default()
	if v := opts {
		o = v
	}
	return CacherBase{
		opts: o
	}
}

// new_cacher_base_from_map — `new Cacher(opts)` из `map[string]Dyn`.
pub fn new_cacher_base_from_map(opts map[string]Dyn) CacherBase {
	return new_cacher_base(cacher_options_from_map(opts))
}

// init — инициализация (JS `init(broker)`): логгер, метрики, префикс.
pub fn (mut c CacherBase) init(host ?CacherHost) {
	if h := host {
		c.broker = h
		c.logger = h.logger()
		c.metrics = h.metrics()
		c.prefix = cacher_prefix(c.opts, h.namespace())
	} else {
		c.prefix = cacher_prefix(c.opts, '')
	}
	c.register_moleculer_metrics()
}

// cacher_prefix — префикс ключей (JS: `opts.prefix + "-"` или `MOL-<ns>-`).
pub fn cacher_prefix(opts CacherOptions, namespace string) string {
	if opts.prefix != '' {
		return opts.prefix + '-'
	}
	if namespace != '' {
		return 'MOL-' + namespace + '-'
	}
	return 'MOL-'
}

// missing_response — значение промаха (JS `opts.missingResponse`, `undefined`).
pub fn (c &CacherBase) missing_response() Dyn {
	return c.opts.missing_response or { Dyn(0) }
}

// debug — запись в логгер, если он задан.
fn (c &CacherBase) debug(msg string) {
	if l := c.logger {
		l.debug(msg)
	}
}

// warn — предупреждение в логгер, если он задан.
fn (c &CacherBase) warn(msg string) {
	if l := c.logger {
		l.warn(msg)
	}
}

// metric_inc — инкремент счётчика, если реестр метрик задан.
fn (c &CacherBase) metric_inc(name string) {
	if m := c.metrics {
		m.increment(name)
	}
}

// metric_observe — запись наблюдения (гистограмма), если реестр задан.
fn (c &CacherBase) metric_observe(name string, value f64) {
	if m := c.metrics {
		m.observe(name, value)
	}
}

// metric_timer_start — начало замера (JS `metrics.timer(...)`).
fn (c &CacherBase) metric_timer_start() i64 {
	return time.ticks()
}

// metric_timer_end — конец замера в миллисекундах (JS `timer.end()`).
fn (c &CacherBase) metric_timer_end(name string, start i64) {
	elapsed := time.ticks() - start
	c.metric_observe(name, f64(elapsed) / 1_000_000.0)
}

// cacher_counter_opts — опции счётчика (`{ rate: true }`).
fn cacher_counter_opts() map[string]Dyn {
	mut o := map[string]Dyn{}
	o['rate'] = Dyn(true)
	return o
}

// cacher_histogram_opts — опции гистограммы (`{ quantiles: true, unit: ms }`).
fn cacher_histogram_opts() map[string]Dyn {
	mut o := map[string]Dyn{}
	o['quantiles'] = Dyn(true)
	o['unit'] = Dyn(unit_milliseconds)
	return o
}

// register_moleculer_metrics — регистрация 10 метрик кешера (JS
// `registerMoleculerMetrics`).
pub fn (c &CacherBase) register_moleculer_metrics() {
	m := c.metrics or { return }
	m.register(moleculer_cacher_get_total, 'counter', cacher_counter_opts())
	m.register(moleculer_cacher_get_time, 'histogram', cacher_histogram_opts())
	m.register(moleculer_cacher_found_total, 'counter', cacher_counter_opts())
	m.register(moleculer_cacher_set_total, 'counter', cacher_counter_opts())
	m.register(moleculer_cacher_set_time, 'histogram', cacher_histogram_opts())
	m.register(moleculer_cacher_del_total, 'counter', cacher_counter_opts())
	m.register(moleculer_cacher_del_time, 'histogram', cacher_histogram_opts())
	m.register(moleculer_cacher_clean_total, 'counter', cacher_counter_opts())
	m.register(moleculer_cacher_clean_time, 'histogram', cacher_histogram_opts())
	m.register(moleculer_cacher_expired_total, 'counter', cacher_counter_opts())
}

// close — закрытие кешера (JS `close()` → `Promise.resolve()`).
pub fn (c &CacherBase) close() ! {}

// cacher_not_implemented — JS `throw new Error("Not implemented method!")`.
pub fn cacher_not_implemented() IError {
	return moleculer_error('Not implemented method!', 500, 'MOLECULER_ERROR', map[string]Dyn{})
}

// get — абстрактный `get`; без `ops` — ошибка.
pub fn (mut c CacherBase) get(key string) !AnyValue {
	if ops := c.ops {
		return ops.get(key)
	}
	return cacher_not_implemented()
}

// lookup — `get` с явным признаком попадания (расширение порта).
pub fn (mut c CacherBase) lookup(key string) !CacheEntry {
	if ops := c.ops {
		return ops.lookup(key)
	}
	return cacher_not_implemented()
}

// get_with_ttl — абстрактный `getWithTTL`; без `ops` — ошибка.
pub fn (mut c CacherBase) get_with_ttl(key string) !CacheEntry {
	if ops := c.ops {
		return ops.get_with_ttl(key)
	}
	return cacher_not_implemented()
}

// set — абстрактный `set`; без `ops` — ошибка.
pub fn (mut c CacherBase) set(key string, data Dyn, ttl ?f64) !AnyValue {
	if ops := c.ops {
		return ops.set(key, data, ttl)
	}
	return cacher_not_implemented()
}

// del — абстрактный `del`; без `ops` — ошибка.
pub fn (mut c CacherBase) del(keys []string) ! {
	if ops := c.ops {
		ops.del(keys)!
		return
	}
	return cacher_not_implemented()
}

// clean — абстрактный `clean`; без `ops` — ошибка.
pub fn (mut c CacherBase) clean(matches []string) ! {
	if ops := c.ops {
		ops.clean(matches)!
		return
	}
	return cacher_not_implemented()
}

// lock — абстрактный `lock`; без `ops` — ошибка.
pub fn (mut c CacherBase) lock(key string, ttl ?f64) !CacherUnlock {
	if ops := c.ops {
		return ops.lock(key, ttl)
	}
	return cacher_not_implemented()
}

// try_lock — абстрактный `tryLock`; без `ops` — ошибка.
pub fn (mut c CacherBase) try_lock(key string, ttl ?f64) !CacherUnlock {
	if ops := c.ops {
		return ops.try_lock(key, ttl)
	}
	return cacher_not_implemented()
}

// get_cache_keys — абстрактный `getCacheKeys`; без движка — `none`.
pub fn (c &CacherBase) get_cache_keys() ?[]CacheKeyInfo {
	return none
}

// ---------------------------------------------------------------------------
// Генерация ключей
// ---------------------------------------------------------------------------

// cacher_dyn_to_string — `String(value)` из JS для скалярных `Dyn`.
fn cacher_dyn_to_string(v Dyn) string {
	if v is string {
		return v
	}
	if v is bool {
		return if v { 'true' } else { 'false' }
	}
	if v is int {
		return '${v}'
	}
	if v is i64 {
		return '${v}'
	}
	if v is u64 {
		return '${v}'
	}
	if v is f64 {
		return '${v}'
	}
	if v is map[string]Dyn {
		return cacher_key_from_map(v)
	}
	if v is []Dyn {
		return cacher_key_from_array(v)
	}
	return 'undefined'
}

// cacher_generate_key_from_object — `_generateKeyFromObject(obj)`.
//
// `none` соответствует JS `undefined`; в V `null` отдельного значения нет.
fn cacher_generate_key_from_object(obj ?Dyn) string {
	o := obj or { return 'undefined' }
	return cacher_generate_key_from_value(o)
}

// cacher_key_from_object — публичная обёртка над `_generateKeyFromObject`.
//
// В JS это метод класса (`Cacher.prototype._generateKeyFromObject`), а не
// внутренняя деталь: его вызывают наследники и тесты, поэтому порт не должен
// прятать его. Оставлен отдельной функцией, потому что `cacher_generate_key_from_object`
// принимает `?Dyn` и уже используется внутри `default_keygen`.
//
// Возвращает `Dyn`, а не `string`, потому что JS-функция возвращает РАЗНЫЕ типы:
// для `Date` — число (`obj.valueOf()`), для остального — строку. Внутри
// `defaultKeygen` это не видно (результат сразу склеивается в строку), но при
// прямом вызове тип результата наблюдаем, и разница видна в дифференциальном
// тесте: `_generateKeyFromObject(new Date(1614529868608))` даёт число 1614529868608.
pub fn cacher_key_from_object(obj ?Dyn) Dyn {
	o := obj or { return Dyn('undefined') }
	if o is time.Time {
		return Dyn(o.unix_milli())
	}
	return Dyn(cacher_generate_key_from_value(o))
}

// cacher_generate_key_from_value — ядро `_generateKeyFromObject` для готового
// `Dyn`. Вынесено отдельно: передача `map`/`[]Dyn` в `Dyn`-параметр даёт
// битый C-код (интерфейс не упаковывается), поэтому для них — отдельные
// функции `cacher_key_from_map`/`cacher_key_from_array`.
fn cacher_generate_key_from_value(o Dyn) string {
	if o is time.Time {
		return '${o.unix_milli()}'
	}
	if o is map[string]Dyn {
		return cacher_key_from_map(o)
	}
	if o is []Dyn {
		return cacher_key_from_array(o)
	}
	if o is string {
		return '"' + o + '"'
	}
	if o is bool {
		return if o { 'true' } else { 'false' }
	}
	if o is int {
		return '${o}'
	}
	if o is i64 {
		return '${o}'
	}
	if o is u64 {
		return '${o}'
	}
	if o is f64 {
		return '${o}'
	}
	if o is NullValue {
		// JS: `obj === null` → "null"; `undefined` → "undefined". Маркер
		// `NullValue` до этой ветки доходил до `cacher_dyn_to_string` и давал
		// "undefined" — ключ расходился с эталоном.
		return 'null'
	}
	return cacher_dyn_to_string(o)
}

// cacher_key_from_array — `_generateKeyFromObject` для массива.
fn cacher_key_from_array(o []Dyn) string {
	mut parts := []string{}
	for item in o {
		parts << cacher_generate_key_from_object(item)
	}
	return '[' + cacher_join(parts, '|') + ']'
}

// cacher_key_from_map — `_generateKeyFromObject` для объекта.
//
// Ключи сортируются (в JS порядок вставки `Object.keys`); это отличие
// зафиксировано в шапке файла — детерминированный ключ важнее порядка.
fn cacher_key_from_map(o map[string]Dyn) string {
	mut keys := []string{}
	for k, _ in o {
		keys << k
	}
	keys.sort()
	mut parts := []string{}
	for k in keys {
		parts << k + '|' + cacher_generate_key_from_object(o[k])
	}
	return cacher_join(parts, '|')
}

// cacher_join — `array.join(sep)` без промежуточной строки-аккумулятора.
fn cacher_join(parts []string, sep string) string {
	mut s := ''
	for i, part in parts {
		if i > 0 {
			s += sep
		}
		s += part
	}
	return s
}

// cacher_is_nullish — JS `value == null` (в V `undefined` выражается `Dyn(0)`).
fn cacher_is_nullish(v Dyn) bool {
	if v is int {
		return v == 0
	}
	return false
}

// cacher_hashed_value — `_hashedKey(value)` для скалярного значения.

// hashed_key — `_hashedKey(key)`: длинный ключ заменяется на
// `<префикс><sha256-base64>` (44 символа хеша).
pub fn (c &CacherBase) hashed_key(key string) string {
	max := c.opts.max_params_length or { 0 }
	if max <= 0 || max < 44 || key.len <= max {
		return key
	}
	prefix_len := max - 44
	hash := base64.encode(sha256.sum256(key.bytes()))
	if prefix_len < 1 {
		return hash
	}
	if prefix_len >= key.len {
		return key
	}
	return key[..prefix_len] + hash
}

// cacher_context_params — параметры контекста как `?Dyn` (`none` = JS `undefined`).
fn cacher_context_params(ctx &Context) ?Dyn {
	p := ctx.params
	if p is int {
		if p == 0 {
			return none
		}
	}
	return p
}

// cacher_get_param_meta_value — `_getParamMetaValue(key, params, meta, headers)`.
//
// Семантика JS сохранена вместе с её тонкостью: при ключе `#x` без `meta`
// управление проваливается в ветку `params` (второй `if` — не `else if`).
fn cacher_get_param_meta_value(key string, params ?Dyn, meta map[string]Dyn, headers map[string]Dyn) ?Dyn {
	if key.starts_with('#') {
		return get(Dyn(meta), key[1..])
	}
	if key.starts_with('@') {
		return get(Dyn(headers), key[1..])
	} else if p := params {
		return get(p, key)
	}
	return none
}

// cacher_param_meta_value — публичная обёртка над `_getParamMetaValue`.
//
// В JS это метод класса (им пользуются наследники и спеки кешеров), поэтому
// порт отдаёт его наружу; `?Dyn` оставлен, чтобы различать «нет значения» и
// значение `null`.
pub fn cacher_param_meta_value(key string, params ?Dyn, meta map[string]Dyn, headers map[string]Dyn) ?Dyn {
	return cacher_get_param_meta_value(key, params, meta, headers)
}

// default_keygen — `defaultKeygen(action, opts, ctx)`.
//
// В JS при отсутствии `action` возвращается `undefined`; здесь — пустая строка.
pub fn (c &CacherBase) default_keygen(action Dyn, opts CacheOptions, ctx ?&Context) string {
	if !is_truthy(action) {
		return ''
	}
	name := cacher_action_name(action)
	mut params := ?Dyn(none)
	mut meta := map[string]Dyn{}
	mut headers := map[string]Dyn{}
	mut has_ctx := false
	if ctx_ref := ctx {
		has_ctx = true
		params = cacher_context_params(ctx_ref)
		meta = ctx_ref.meta
		headers = ctx_ref.headers
	}
	if !has_ctx {
		return name
	}
	key_prefix := name + ':'
	if opts.keys.len > 0 || opts.keys_set {
		if opts.keys.len == 1 {
			// Быстрый путь JS для одного ключа (`['id']`).
			val := cacher_get_param_meta_value(opts.keys[0], params, meta, headers)
			return key_prefix + c.hashed_key(cacher_generate_key_from_object(val))
		}
		if opts.keys.len > 0 {
			mut parts := []string{}
			for i, key in opts.keys {
				val := cacher_get_param_meta_value(key, params, meta, headers)
				val_key := cacher_generate_key_from_object(val)
				mut part := val_key
				if v := val {
					if v is map[string]Dyn || v is []Dyn {
						part = c.hashed_key(val_key)
					}
				}
				if i > 0 {
					parts << '|'
				}
				parts << part
			}
			return key_prefix + c.hashed_key(cacher_join(parts, ''))
		}
		// `keys: []` в JS истинно, но ни одну ветку не проходит: ключ — только
		// имя действия. Ветка ниже (ключ по `params`) в JS живёт в `else`.
		return name
	}
	return key_prefix + c.hashed_key(cacher_generate_key_from_object(params))
}

// get_cache_key — `getCacheKey(action, opts, ctx)`.
pub fn (c &CacherBase) get_cache_key(action Dyn, opts CacheOptions, ctx ?&Context) string {
	if k := opts.keygen {
		return k.generate(c, action, opts, ctx)
	}
	if k := c.opts.keygen {
		return k.generate(c, action, opts, ctx)
	}
	return c.default_keygen(action, opts, ctx)
}

// ---------------------------------------------------------------------------
// Опции действия
// ---------------------------------------------------------------------------

// cacher_action_name — имя действия из `Dyn`-описания.
pub fn cacher_action_name(action Dyn) string {
	if action is map[string]Dyn {
		if 'name' in action {
			return as_string(action['name'])
		}
		return ''
	}
	if action is ServiceAction {
		return action.name
	}
	if action is ServiceActionInput {
		return action.raw_name
	}
	return ''
}

// cacher_action_cache — `action.cache` из `Dyn`-описания.
pub fn cacher_action_cache(action Dyn) Dyn {
	if action is map[string]Dyn {
		if 'cache' in action {
			return action['cache']
		}
		return Dyn(0)
	}
	if action is ServiceAction {
		return Dyn(action.cache)
	}
	if action is ServiceActionInput {
		return Dyn(action.cache)
	}
	return Dyn(0)
}

// cacher_lock_options — `opts.lock` (JS: bool или объект).
fn cacher_lock_options(v Dyn) CacheLockOptions {
	mut o := CacheLockOptions{}
	if v is bool {
		o.enabled = v
		return o
	}
	if v is map[string]Dyn {
		// В JS объект лока сам по себе включает лок (`enabled !== false`).
		o.enabled = true
		if 'enabled' in v {
			b := v['enabled']
			if b is bool {
				o.enabled = b
			}
		}
		if 'ttl' in v {
			o.ttl = as_f64(v['ttl'])
		}
		if 'staleTime' in v {
			o.stale_time = as_f64(v['staleTime'])
		}
		if 'stale_time' in v {
			o.stale_time = as_f64(v['stale_time'])
		}
		return o
	}
	return o
}

// cache_options_from_dyn — `_.defaultsDeep({}, action.cache)` из JS.
//
// * `true` → кеширование включено;
// * объект → его поля (`enabled`, `ttl`, `keys`, `lock`);
// * `undefined`/`false` → выключено.
pub fn cache_options_from_dyn(d Dyn) CacheOptions {
	mut o := CacheOptions{}
	if d is bool {
		o.enabled = d
		return o
	}
	if d is map[string]Dyn {
		o.enabled = true
		if 'enabled' in d {
			v := d['enabled']
			if v is bool {
				o.enabled = v
			}
		}
		if 'ttl' in d {
			o.ttl = as_f64(d['ttl'])
		}
		if 'keys' in d {
			o.keys = as_string_list(d['keys'])
			// Пустой массив — тоже «поле есть»: JS `defaultKeygen` тогда
			// берёт только имя действия, а не ключ по параметрам.
			o.keys_set = true
		}
		if 'lock' in d {
			o.lock = cacher_lock_options(d['lock'])
		}
		return o
	}
	o.enabled = is_truthy(d)
	return o
}

// ---------------------------------------------------------------------------
// Middleware
// ---------------------------------------------------------------------------

// wrap_action — порт `localAction` из `middleware()`: обёртка обработчика.
pub fn (c &CacherBase) wrap_action(handler ActionHandler, action Dyn) ActionHandler {
	mut opts := cache_options_from_dyn(cacher_action_cache(action))
	if !opts.enabled {
		return handler
	}
	return fn [c, handler, action, opts] (ctx &Context) !AnyValue {
		return c.cached_action(ctx, handler, action, opts)
	}
}

// middleware — порт `middleware()`: `Middleware` с хуком `local_action`.
pub fn (c &CacherBase) middleware() Middleware {
	return Middleware{
		name:         'Cacher'
		local_action: fn [c] (handler ActionHandler, action Dyn) ActionHandler {
			return c.wrap_action(handler, action)
		}
	}
}

// cached_action — тело `cacherMiddleware(ctx)`.
fn (c &CacherBase) cached_action(ctx &Context, handler ActionHandler, action Dyn, opts CacheOptions) !AnyValue {
	if check := opts.enabled_fn {
		if !check.enabled(ctx) {
			return handler(ctx)
		}
	}

	// JS: `ctx.meta["$cache"] === false`.
	if '\$cache' in ctx.meta {
		v := ctx.meta['\$cache']
		if v is bool {
			if !v {
				return handler(ctx)
			}
		}
	}

	// JS: `this.connected === false` — кешер включён, но не подключён.
	if conn := c.connected {
		if !conn {
			c.debug('Cacher is enabled but it is not connected at the moment... Calling the handler')
			return handler(ctx)
		}
	}

	cache_key := c.get_cache_key(action, opts, ctx)

	if opts.lock.enabled {
		return c.middleware_with_lock(ctx, cache_key, handler, opts)
	}
	return c.middleware_without_lock(ctx, cache_key, handler, opts)
}

// middleware_without_lock — `middlewareWithoutLock`.
fn (c &CacherBase) middleware_without_lock(ctx &Context, cache_key string, handler ActionHandler, opts CacheOptions) !AnyValue {
	entry := c.lookup(cache_key)!
	if entry.found {
		unsafe {
			ctx.cached_result = true
		}
		return any_value(entry.data)
	}
	result := handler(ctx)!
	_ := c.set(cache_key, result.value, opts.ttl) or { any_value(Dyn(0)) }
	return result
}

// middleware_with_lock — `middlewareWithLock`.
//
// Отличие: JS запускает обновление устаревшей записи «в фоне» (не ждёт
// промис), V выполняет его до возврата значения — иначе тест не смог бы
// проверить обновление. Ошибки обновления в JS проглатываются, здесь тоже.
fn (c &CacherBase) middleware_with_lock(ctx &Context, cache_key string, handler ActionHandler, opts CacheOptions) !AnyValue {
	mut entry := CacheEntry{
		data: c.missing_response()
	}
	if stale := opts.lock.stale_time {
		entry = c.get_with_ttl(cache_key)!
		if entry.found {
			if !cacher_is_nullish(entry.data) {
				if ttl := entry.ttl {
					if ttl < stale {
						c.refresh_stale(ctx, cache_key, handler, opts)
					}
				}
			}
			unsafe {
				ctx.cached_result = true
			}
			return any_value(entry.data)
		}
	} else {
		entry = c.lookup(cache_key)!
		if entry.found {
			unsafe {
				ctx.cached_result = true
			}
			return any_value(entry.data)
		}
	}

	mut unlock := c.lock(cache_key, opts.lock.ttl)!
	content := c.lookup(cache_key)!
	if content.found && !cacher_is_nullish(content.data) {
		unsafe {
				ctx.cached_result = true
		}
		unlock.unlock()
		return any_value(content.data)
	}
	result := handler(ctx) or {
		unlock.unlock()
		return err
	}
	_ := c.set(cache_key, result.value, opts.ttl) or { any_value(Dyn(0)) }
	unlock.unlock()
	return result
}

// refresh_stale — обновление устаревшей записи под `tryLock` (JS: фоновая ветка
// `middlewareWithLock` при `lock.staleTime`).
fn (c &CacherBase) refresh_stale(ctx &Context, cache_key string, handler ActionHandler, opts CacheOptions) {
	mut unlock := c.try_lock(cache_key, opts.lock.ttl) or {
		// Запись уже обновляет кто-то другой.
		return
	}
	result := handler(ctx) or {
		c.del([cache_key]) or {}
		unlock.unlock()
		return
	}
	_ := c.set(cache_key, result.value, opts.ttl) or { any_value(Dyn(0)) }
	unlock.unlock()
}

// cacher_ttl_expire — момент протухания записи (`expire`) по TTL в секундах.
//
// В JS `ttl ? Date.now() + ttl * 1000 : null`, т.е. `ttl = 0` — бессрочно.
fn cacher_ttl_expire(ttl ?f64) ?i64 {
	if seconds := ttl {
		if seconds > 0 {
			return time.now().unix_milli() + i64(seconds * 1000.0)
		}
	}
	return none
}

// cacher_keys_from_dyn — аргумент `del`/`clean`: строка, массив или `Dyn`.
pub fn cacher_keys_from_dyn(v Dyn) []string {
	mut keys := []string{}
	if v is string {
		keys << v
		return keys
	}
	if v is []Dyn {
		for item in v {
			if item is string {
				keys << item
			}
		}
		return keys
	}
	if v is []string {
		for item in v {
			keys << item
		}
		return keys
	}
	return keys
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &CacheEntry) str() string {
	return 'CacheEntry'
}

// str — обязателен: без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn (взрыв памяти компилятора).
fn (x &CacherOptions) str() string {
	return 'CacherOptions'
}
