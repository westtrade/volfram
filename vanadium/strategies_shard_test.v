module vanadium

// Поведенческие тесты для ShardStrategy (порт `src/strategies/shard.js`).
// Эталонные значения хешей и точек кольца взяты из `test/unit/strategies/
// shard.spec.js` оригинального MoleculerJS v0.15.2.

// shard_ep — эндпоинт с заданным id.
fn shard_ep(id string) Dyn {
	n := new_node(id)
	return strategy_any_endpoint(new_endpoint(Dyn(0), Dyn(0), n))
}

fn shard_list(ids []string) []Dyn {
	mut out := []Dyn{}
	for id in ids {
		out << shard_ep(id)
	}
	return out
}

// ShardTestKey — провайдер ключа: берёт `ctx.params['key']`.
struct ShardTestKey {}

fn (p ShardTestKey) shard_key(ctx &Context) Dyn {
	return get(ctx.params, 'key') or { Dyn('') }
}

// shard_endpoint_id — id эндпоинта из значения `select_endpoint`.
fn shard_endpoint_id(v Dyn) string {
	if ep := strategy_endpoint(v) {
		return ep.id
	}
	return ''
}

fn test_shard_defaults() {
	s := new_shard_strategy(Dyn(0), Dyn(0), none)

	assert s.ring.len == 0
	assert s.need_rebuild
	assert s.cache_len() == 0
	assert s.vnodes() == 10
	assert s.ring_size_opt() == 0
	assert s.cache_size == 1000
	assert s.shard_key() == none
}

fn test_shard_custom_opts() {
	opts := map[string]Dyn{
		'shardKey':  Dyn('user.id')
		'vnodes':    Dyn(3)
		'ringSize':  Dyn(1000)
		'cacheSize': Dyn(10)
	}
	s := new_shard_strategy(Dyn(0), Dyn(0), opts)

	assert s.shard_key() or { '' } == 'user.id'
	assert s.vnodes() == 3
	assert s.ring_size_opt() == 1000
	assert s.cache_size == 10
}

fn test_shard_get_hash_matches_js() {
	s := new_shard_strategy(Dyn(0), Dyn(0), none)

	// JS: getHash("John") == 1631623841
	assert s.get_hash('John') == 1631623841
	assert s.get_hash('Jane') == 731224371
	assert s.get_hash('Adam') == 2130539036
	assert s.get_hash('0') == 3486326916
}

fn test_shard_get_hash_with_ring_size() {
	opts := map[string]Dyn{
		'ringSize': Dyn(1000)
	}
	s := new_shard_strategy(Dyn(0), Dyn(0), opts)

	// JS: с ringSize = 1000 хеши берутся по модулю.
	assert s.get_hash('John') == 841
	assert s.get_hash('Jane') == 371
	assert s.get_hash('Adam') == 36
}

fn test_shard_get_key_from_context_params() {
	opts := map[string]Dyn{
		'shardKey': Dyn('user.id')
	}
	s := new_shard_strategy(Dyn(0), Dyn(0), opts)

	mut ctx := new_context(none, none)
	ctx.set_params(Dyn(map[string]Dyn{
		'user': Dyn(map[string]Dyn{
			'id': Dyn('john')
		})
	}), false)

	key := s.get_key_from_context(&ctx) or {
		assert false
		return
	}
	assert shard_key_string(key) == 'john'
}

fn test_shard_get_key_from_context_meta() {
	opts := map[string]Dyn{
		'shardKey': Dyn('#user.id')
	}
	s := new_shard_strategy(Dyn(0), Dyn(0), opts)

	mut ctx := new_context(none, none)
	ctx.meta['user'] = Dyn(map[string]Dyn{
		'id': Dyn(42)
	})
	// params намеренно не содержат ключа: `#` смотрит в meta.
	ctx.set_params(Dyn(map[string]Dyn{}), false)

	key := s.get_key_from_context(&ctx) or {
		assert false
		return
	}
	assert shard_key_string(key) == '42'
}

fn test_shard_get_key_from_context_without_shard_key() {
	s := new_shard_strategy(Dyn(0), Dyn(0), none)
	ctx := new_context(none, none)

	assert s.get_key_from_context(&ctx) == none
}

fn test_shard_get_key_from_context_custom_provider() {
	s := new_shard_strategy_with_key(Dyn(0), Dyn(0), none, ShardTestKey{})

	mut ctx := new_context(none, none)
	ctx.set_params(Dyn(map[string]Dyn{
		'key': Dyn('from-provider')
	}), false)

	key := s.get_key_from_context(&ctx) or {
		assert false
		return
	}
	assert shard_key_string(key) == 'from-provider'
}

fn test_shard_rebuild_default_ring() {
	mut s := new_shard_strategy(Dyn(0), Dyn(0), none)
	s.rebuild(shard_list(['node-500', 'node-100', 'node-300', 'node-200', 'node-400']))

	// 5 узлов * 10 vnodes = 50 точек кольца.
	assert s.ring.len == 50
	assert s.ring[0].key == 85899345
	assert s.ring[0].node_id == 'node-100'
	assert s.ring[1].key == 171798691
	assert s.ring[1].node_id == 'node-200'
	assert s.ring[49].key == 4294967296
	assert s.ring[49].node_id == 'node-500'
	assert !s.need_rebuild
}

fn test_shard_rebuild_is_order_independent() {
	mut s := new_shard_strategy(Dyn(0), Dyn(0), none)
	s.rebuild(shard_list(['node-1', 'node-2', 'node-3']))
	mut first := []ShardRingItem{}
	for item in s.ring {
		first << item
	}

	mut s2 := new_shard_strategy(Dyn(0), Dyn(0), none)
	s2.rebuild(shard_list(['node-3', 'node-1', 'node-2']))

	assert first.len == s2.ring.len
	for i in 0 .. first.len {
		assert first[i].key == s2.ring[i].key
		assert first[i].node_id == s2.ring[i].node_id
	}
}

fn test_shard_rebuild_with_vnodes_and_ring_size() {
	opts := map[string]Dyn{
		'vnodes':   Dyn(2)
		'ringSize': Dyn(1000)
	}
	mut s := new_shard_strategy(Dyn(0), Dyn(0), opts)
	s.rebuild(shard_list(['0', '1', '2', '3', '4', '5', '6', '7', '8']))

	// 9 узлов * 2 vnodes = 18 точек.
	assert s.ring.len == 18
	assert s.ring[0].key == 55
	assert s.ring[17].key == 1000
}

fn test_shard_get_node_id_by_key_and_cache() {
	mut s := new_shard_strategy(Dyn(0), Dyn(0), none)
	s.rebuild(shard_list(['node-1', 'node-2', 'node-3']))

	node_id := s.get_node_id_by_key(Dyn('John')) or {
		assert false
		return
	}
	assert node_id != ''
	assert node_id in ['node-1', 'node-2', 'node-3']

	// Тот же ключ — тот же узел (и значение попало в кеш).
	assert s.cache_len() == 1
	again := s.get_node_id_by_key(Dyn('John')) or {
		assert false
		return
	}
	assert again == node_id
}

fn test_shard_cache_evicts_least_recently_used() {
	opts := map[string]Dyn{
		'cacheSize': Dyn(2)
	}
	mut s := new_shard_strategy(Dyn(0), Dyn(0), opts)
	s.rebuild(shard_list(['node-1', 'node-2', 'node-3']))

	s.get_node_id_by_key(Dyn('a')) or { '' }
	s.get_node_id_by_key(Dyn('b')) or { '' }
	assert s.cache_len() == 2

	// Ключ "a" использован снова — теперь старейший "b".
	s.get_node_id_by_key(Dyn('a')) or { '' }
	s.get_node_id_by_key(Dyn('c')) or { '' }

	assert s.cache_len() == 2
	assert 'a' in s.cache
	assert 'c' in s.cache
	assert 'b' !in s.cache
}

fn test_shard_select_is_stable_for_same_key() {
	opts := map[string]Dyn{
		'shardKey': Dyn('user.id')
	}
	mut s := new_shard_strategy(Dyn(0), Dyn(0), opts)
	list := shard_list(['node-1', 'node-2', 'node-3'])

	mut ctx := new_context(none, none)
	ctx.set_params(Dyn(map[string]Dyn{
		'user': Dyn(map[string]Dyn{
			'id': Dyn('john')
		})
	}), false)

	first := s.select_endpoint(list, Dyn(ctx))!
	second := s.select_endpoint(list, Dyn(ctx))!

	assert shard_endpoint_id(first.value) == shard_endpoint_id(second.value)
	// Кольцо построено один раз: 3 узла * 10 vnodes.
	assert s.ring.len == 30
}

fn test_shard_select_returns_random_endpoint_without_key() {
	mut s := new_shard_strategy(Dyn(0), Dyn(0), none)
	list := shard_list(['node-1', 'node-2'])

	ctx := new_context(none, none)
	picked := s.select_endpoint(list, Dyn(ctx))!

	id := shard_endpoint_id(picked.value)
	assert id in ['node-1', 'node-2']
	// Без ключа кольцо не строится.
	assert s.ring.len == 0
}

fn test_shard_select_empty_list_fails() {
	mut s := new_shard_strategy(Dyn(0), Dyn(0), none)
	ctx := new_context(none, none)

	s.select_endpoint([]Dyn{}, Dyn(ctx)) or {
		assert err.msg() == 'No available endpoints'
		return
	}
	assert false
}

fn test_shard_select_rebuilds_after_node_change() {
	opts := map[string]Dyn{
		'shardKey': Dyn('user.id')
	}
	mut s := new_shard_strategy(Dyn(0), Dyn(0), opts)
	mut ctx := new_context(none, none)
	ctx.set_params(Dyn(map[string]Dyn{
		'user': Dyn(map[string]Dyn{
			'id': Dyn('john')
		})
	}), false)

	_ := s.select_endpoint(shard_list(['node-1', 'node-2']), Dyn(ctx))!
	assert s.ring.len == 20

	// Новый узел: подписка на `$node.**` помечает кольцо устаревшим.
	assert s.on_event('$node.connected')
	assert s.need_rebuild

	_ := s.select_endpoint(shard_list(['node-1', 'node-2', 'node-3']), Dyn(ctx))!
	assert s.ring.len == 30
	assert !s.need_rebuild
}

fn test_shard_on_event_ignores_other_events() {
	mut s := new_shard_strategy(Dyn(0), Dyn(0), none)
	s.need_rebuild = false

	assert !s.on_event('user.created')
	assert !s.need_rebuild

	s.on_node_change()
	assert s.need_rebuild
}

fn test_shard_key_string() {
	assert shard_key_string(Dyn('abc')) == 'abc'
	assert shard_key_string(Dyn(42)) == '42'
	assert shard_key_string(Dyn(true)) == 'true'
}
