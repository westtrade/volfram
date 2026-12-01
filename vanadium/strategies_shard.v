module vanadium

// Порт `src/strategies/shard.js` из MoleculerJS v0.15.2.
//
// ShardStrategy выбирает эндпоинт по consistent hashing: ключ шардирования
// (shardKey) хешируется MD5, по кольцу виртуальных узлов находится nodeID, и
// из списка берётся эндпоинт с этим id. Без ключа — случайный эндпоинт.
//
//   opts: shardKey = null, vnodes = 10, ringSize = null, cacheSize = 1000
//
// Что перенесено 1:1:
//   * `getKeyFromContext`: нет shardKey → null; shardKey — функция; строка
//     с `#` — путь в `ctx.meta`; иначе путь в `ctx.params` (lodash `_.get`);
//   * `getHash`: `parseInt(md5(key)[0..8], 16)`, при `ringSize` — `% ringSize`;
//   * `rebuild`: id сортируются, кольцо из `ids.len * vnodes` точек,
//     `slice = ringSize / total`, `key = floor(slice * (i + 1))`, последняя
//     точка приравнивается к `ringSize`;
//   * `getNodeIDByKey`: кеш → хеш → первая точка кольца с `hash <= key`;
//   * `select`: ключ → (rebuild при необходимости) → nodeID → эндпоинт по id,
//     иначе случайный из доступных;
//   * LRU-кеш `key → nodeID` размера `cacheSize` (как `lru-cache` в JS);
//   * `needRebuild` сбрасывается на `$node.**` — `on_event(name)`.
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * наследования нет: `ShardStrategy` встраивает `StrategyBase`;
//   * `select(list, ctx)` → `select_endpoint(list []Dyn, ctx Dyn) !AnyValue`
//     (`select` — ключевое слово V), ресивер `mut` — кеш и кольцо меняются;
//   * `shardKey`-функция задаётся интерфейсом с одним методом
//     (`ShardKeyProvider`): поля-функции и функции, принимающие функции,
//     дают битый C;
//   * `null`-ключ в V — `?Dyn`; `ctx` не типа `Context` трактуется как «ключа
//     нет» (в JS `_.get(undefined, …)` тоже даёт undefined);
//   * пустой список: в JS `rebuild([])` падал бы на `ring[-1]`, здесь —
//     ошибка `NO_ENDPOINTS` (как в остальных стратегиях порта);
//   * `Math.pow(2, 32)` → константа `shard_default_ring_size`;
//   * `crypto.createHash("md5")` → `crypto.md5.hexhash`.

import crypto.md5
import math

// shard_default_ring_size — размер кольца по умолчанию: `Math.pow(2, 32)`.
pub const shard_default_ring_size = i64(4294967296)

// ShardKeyProvider — `shardKey`-функция из JS.
// В JS `this.opts.shardKey.call(this, ctx)`; здесь сама функция — отдельный
// тип с одним методом (поля-функции в V 0.5.2 дают битый C).
pub interface ShardKeyProvider {
	shard_key(ctx &Context) Dyn
}

// ShardRingItem — точка кольца (JS: `{ key, nodeID }`).
pub struct ShardRingItem {
pub mut:
	key     i64
	node_id string
}

// ShardStrategy — стратегия шардирования по consistent hashing.
@[heap]
pub struct ShardStrategy {
	StrategyBase
pub mut:
	// ring — кольцо виртуальных узлов, ключи по возрастанию.
	ring []ShardRingItem
	// need_rebuild — кольцо устарело (JS: `needRebuild`, изначально true).
	need_rebuild bool
	// cache — LRU-кеш `key → nodeID` (JS: `LRUCache({ max: cacheSize })`).
	cache map[string]string
	// cache_order — порядок использования ключей: старые в начале.
	cache_order []string
	// cache_size — предел кеша (JS: `opts.cacheSize`).
	cache_size int
	// key_provider — `shardKey`-функция, если задана.
	key_provider ?ShardKeyProvider
}

// new_shard_strategy — конструктор `new ShardStrategy(registry, broker, opts)`.
// Опции по умолчанию как в JS: shardKey null, vnodes 10, ringSize null,
// cacheSize 1000.
pub fn new_shard_strategy(registry Dyn, broker Dyn, opts ?map[string]Dyn) ShardStrategy {
	mut options := map[string]Dyn{}
	if o := opts {
		options = o.clone()
	}
	defaults := map[string]Dyn{
		'shardKey':  Dyn('')
		'vnodes':    Dyn(10)
		'ringSize':  Dyn(0)
		'cacheSize': Dyn(1000)
	}
	defaults_deep(mut options, defaults)

	return ShardStrategy{
		StrategyBase: new_strategy_base(registry, broker, options)
		ring:         []ShardRingItem{}
		need_rebuild: true
		cache:        map[string]string{}
		cache_order:  []string{}
		cache_size:   strategy_int_opt(options, 'cacheSize', 1000)
	}
}

// new_shard_strategy_with_key — конструктор с `shardKey`-функцией
// (в JS — `opts.shardKey = ctx => …`).
pub fn new_shard_strategy_with_key(registry Dyn, broker Dyn, opts ?map[string]Dyn, provider ShardKeyProvider) ShardStrategy {
	mut s := new_shard_strategy(registry, broker, opts)
	s.key_provider = provider
	return s
}

// shard_key — путь шардирования (`opts.shardKey`), если это строка.
pub fn (s &ShardStrategy) shard_key() ?string {
	v := s.opts['shardKey'] or { return none }
	if v is string && v != '' {
		return v
	}
	return none
}

// vnodes — число виртуальных узлов на эндпоинт.
pub fn (s &ShardStrategy) vnodes() int {
	return strategy_int_opt(s.opts, 'vnodes', 10)
}

// ring_size_opt — `opts.ringSize` (0 — не задан, как `null` в JS).
pub fn (s &ShardStrategy) ring_size_opt() i64 {
	v := s.opts['ringSize'] or { return 0 }
	if v is int {
		return i64(v)
	}
	if v is i64 {
		return v
	}
	if v is f64 {
		return i64(v)
	}
	return 0
}

// on_event — реакция на событие шины: `$node.**` помечает кольцо устаревшим
// (JS: `broker.localBus.on("$node.**", () => this.needRebuild = true)`).
// Возвращает true, если событие требовало перестройки.
pub fn (mut s ShardStrategy) on_event(name string) bool {
	if name == '$node.**' || name.starts_with('$node.') {
		s.need_rebuild = true
		return true
	}
	return false
}

// on_node_change — узел добавлен/удалён: перестроить кольцо при следующем
// выборе. В JS это делает подписка на `$node.**`.
pub fn (mut s ShardStrategy) on_node_change() {
	s.need_rebuild = true
}

// get_key_from_context — ключ шардирования из контекста
// (`getKeyFromContext` из JS). `none` — ключа нет (в JS `null`).
pub fn (s &ShardStrategy) get_key_from_context(ctx &Context) ?Dyn {
	if provider := s.key_provider {
		return provider.shard_key(ctx)
	}
	key := s.shard_key() or { return none }

	if key.starts_with('#') {
		return get(Dyn(ctx.meta), key[1..])
	}
	return get(ctx.params, key)
}

// get_hash — 8-байтовый целочисленный хеш ключа по MD5 (`getHash` из JS).
pub fn (s &ShardStrategy) get_hash(key string) i64 {
	hex := md5.hexhash(key)
	hash_num := shard_hex_to_i64(hex[0..8])
	ring_size := s.ring_size_opt()
	if ring_size > 0 {
		return hash_num % ring_size
	}
	return hash_num
}

// rebuild — перестроить кольцо по списку эндпоинтов (`rebuild` из JS).
pub fn (mut s ShardStrategy) rebuild(list []Dyn) {
	s.cache_clear()
	s.ring = []ShardRingItem{}

	mut ids := []string{}
	for item in list {
		ep := strategy_endpoint(item) or { continue }
		ids << ep.id
	}
	ids.sort()

	vnodes := s.vnodes()
	total := ids.len * vnodes
	ring_size := s.ring_size_opt()
	size := if ring_size > 0 { ring_size } else { shard_default_ring_size }
	if total <= 0 {
		s.need_rebuild = false
		return
	}
	slice := f64(size) / f64(total)

	for _ in 0 .. vnodes {
		for node_id in ids {
			key := i64(math.floor(slice * f64(s.ring.len + 1)))
			s.ring << ShardRingItem{
				key:     key
				node_id: node_id
			}
		}
	}

	// Последняя точка закрывает кольцо: `ring[last].key = ringSize`.
	mut last := s.ring[s.ring.len - 1]
	last.key = size
	s.ring[s.ring.len - 1] = last

	s.need_rebuild = false
}

// get_node_id_by_key — nodeID по хешу ключа (`getNodeIDByKey` из JS).
// Сначала LRU-кеш, затем первая точка кольца с `hash <= key`.
pub fn (mut s ShardStrategy) get_node_id_by_key(key Dyn) ?string {
	k := shard_key_string(key)
	if cached := s.cache_get(k) {
		return cached
	}
	if s.ring.len == 0 {
		return none
	}
	hash_num := s.get_hash(k)
	for item in s.ring {
		if hash_num <= item.key {
			s.cache_set(k, item.node_id)
			return item.node_id
		}
	}
	return none
}

// select_endpoint — эндпоинт по ключу шардирования либо случайный.
// В JS: `select(list, ctx)`.
pub fn (mut s ShardStrategy) select_endpoint(list []Dyn, ctx Dyn) !AnyValue {
	available := strategy_available(list)
	if available.len == 0 {
		return IError(strategy_no_endpoints_error())
	}

	mut key := ?Dyn(none)
	if ctx is Context {
		key = s.get_key_from_context(ctx)
	}

	if k := key {
		if s.need_rebuild {
			s.rebuild(available)
		}
		if node_id := s.get_node_id_by_key(k) {
			for item in available {
				ep := strategy_endpoint(item) or { continue }
				if ep.id == node_id {
					return any_value(item)
				}
			}
		}
	}

	// Нет ключа или узла с таким id — случайный, как в JS.
	return any_value(strategy_pick(available))
}

// ---- LRU-кеш ключей ----

// cache_get — значение из кеша с обновлением порядка использования.
pub fn (mut s ShardStrategy) cache_get(key string) ?string {
	if key !in s.cache {
		return none
	}
	s.cache_touch(key)
	return s.cache[key]
}

// cache_set — положить значение, вытеснив самый старый ключ при переполнении.
pub fn (mut s ShardStrategy) cache_set(key string, node_id string) {
	if key in s.cache {
		s.cache[key] = node_id
		s.cache_touch(key)
		return
	}
	s.cache[key] = node_id
	s.cache_order << key
	limit := if s.cache_size > 0 { s.cache_size } else { 0 }
	for s.cache_order.len > limit && s.cache_order.len > 0 {
		old := s.cache_order[0]
		s.cache_order.delete(0)
		s.cache.delete(old)
	}
}

// cache_touch — отметить ключ как недавно использованный.
fn (mut s ShardStrategy) cache_touch(key string) {
	idx := s.cache_order.index(key)
	if idx >= 0 {
		s.cache_order.delete(idx)
	}
	s.cache_order << key
}

// cache_clear — очистить кеш (JS: `this.cache.clear()` в `rebuild`).
pub fn (mut s ShardStrategy) cache_clear() {
	s.cache.clear()
	s.cache_order = []string{}
}

// cache_len — сколько ключей в кеше.
pub fn (s &ShardStrategy) cache_len() int {
	return s.cache.len
}

// ---- хелперы ----

// shard_key_string — ключ шардирования в строку (JS: `key.toString()`).
// Неподдерживаемый тип даёт пустую строку.
pub fn shard_key_string(key Dyn) string {
	if key is string {
		return key
	}
	if key is int {
		return '${key}'
	}
	if key is i64 {
		return '${key}'
	}
	if key is f64 {
		return '${key}'
	}
	if key is bool {
		return '${key}'
	}
	return ''
}

// shard_hex_to_i64 — `parseInt(hex, 16)` для 8 шестнадцатеричных цифр.
fn shard_hex_to_i64(hex string) i64 {
	mut n := i64(0)
	for c in hex.bytes() {
		d := if c >= `0` && c <= `9` {
			int(c - `0`)
		} else if c >= `a` && c <= `f` {
			int(c - `a`) + 10
		} else if c >= `A` && c <= `F` {
			int(c - `A`) + 10
		} else {
			0
		}
		n = n * 16 + i64(d)
	}
	return n
}
