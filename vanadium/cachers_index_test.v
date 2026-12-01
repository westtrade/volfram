module vanadium

// Тесты реестра кешеров: порт `src/cachers/index.js`.
//
// `Cachers` из JS — объект-словарь; здесь это `CacherRegistry` с явным
// порядком регистрации (он же порядок `names()`), а `resolve()` возвращает
// `CacherResolved` (`cacher == none` — JS `null`).

fn test_index_registry_names_order() {
	r := new_cacher_registry()
	names := r.names()
	assert names.len == 4
	assert names[0] == 'Base'
	assert names[1] == 'Memory'
	assert names[2] == 'MemoryLRU'
	assert names[3] == 'Redis'
}

fn test_index_get_by_name_case_insensitive() {
	r := new_cacher_registry()
	assert (r.get_by_name('memory') or { '' }) == 'Memory'
	assert (r.get_by_name('MEMORYLRU') or { '' }) == 'MemoryLRU'
	assert (r.get_by_name('redis') or { '' }) == 'Redis'
}

fn test_index_get_by_name_unknown() {
	r := new_cacher_registry()
	assert r.get_by_name('nats') == none
}

fn test_index_factory_lookup() {
	r := new_cacher_registry()
	f := r.factory('memory') or { panic('factory missing') }
	assert f.name == 'Memory'
	assert f.kind == .memory
	assert r.factory('nope') == none
}

fn test_index_register_custom() {
	mut r := new_cacher_registry()
	r.register('Custom', CacherFactory{
		name:   'Custom'
		kind:   .memory
		create: cacher_factory_memory
	})
	assert r.names().len == 5
	assert (r.get_by_name('custom') or { '' }) == 'Custom'
}

fn test_index_register_overwrite_keeps_order() {
	mut r := new_cacher_registry()
	r.register('memory', CacherFactory{
		name:   'Memory',
		kind:   .memory_lru,
		create: cacher_factory_memory_lru
	})
	assert r.names().len == 4
	assert (r.get_by_name('Memory') or { '' }) == 'Memory'
	f := r.factory('Memory') or { panic('factory missing') }
	assert f.kind == .memory_lru
}

fn test_index_resolve_true_gives_memory() {
	r := new_cacher_registry()
	res := r.resolve(Dyn(true)) or { panic('resolve failed') }
	assert res.kind == .memory
	assert !res.is_none()
}

fn test_index_resolve_false_gives_none() {
	r := new_cacher_registry()
	res := r.resolve(Dyn(false)) or { panic('resolve failed') }
	assert res.is_none()
}

fn test_index_resolve_other_value_gives_none() {
	r := new_cacher_registry()
	res := r.resolve(Dyn(42)) or { panic('resolve failed') }
	assert res.is_none()
}

fn test_index_resolve_string_name() {
	r := new_cacher_registry()
	res := r.resolve(Dyn('Memory')) or { panic('resolve failed') }
	assert res.kind == .memory
	assert !res.is_none()
}

fn test_index_resolve_string_lru() {
	r := new_cacher_registry()
	res := r.resolve(Dyn('memorylru')) or { panic('resolve failed') }
	assert res.kind == .memory_lru
}

fn test_index_resolve_invalid_name_errors() {
	r := new_cacher_registry()
	if _ := r.resolve(Dyn('nats')) {
		assert false
	} else {
		assert err.msg().contains("Invalid cacher type 'nats'")
	}
}

fn test_index_resolve_redis_url_errors() {
	r := new_cacher_registry()
	if _ := r.resolve(Dyn('redis://localhost:6379')) {
		assert false
	} else {
		assert err.msg().contains('Redis cacher is not ported yet')
	}
}

fn test_index_resolve_redis_name_errors() {
	r := new_cacher_registry()
	if _ := r.resolve(Dyn('Redis')) {
		assert false
	} else {
		assert err.msg().contains('Redis cacher is not ported yet')
	}
}

fn test_index_resolve_map_defaults_to_memory() {
	r := new_cacher_registry()
	res := r.resolve(Dyn(map[string]Dyn{})) or { panic('resolve failed') }
	assert res.kind == .memory
}

fn test_index_resolve_map_with_type_and_options() {
	r := new_cacher_registry()
	res := r.resolve(Dyn(map[string]Dyn{
		'type':    Dyn('MemoryLRU')
		'options': Dyn(map[string]Dyn{
			'max': Dyn(2)
		})
	})) or { panic('resolve failed') }
	assert res.kind == .memory_lru
	mut c := res.cacher or { panic('cacher is none') }
	c.set('a', Dyn(1), none) or {}
	c.set('b', Dyn(2), none) or {}
	c.set('c', Dyn(3), none) or {}
	keys := c.get_cache_keys() or { []CacheKeyInfo{} }
	assert keys.len == 2
}

fn test_index_resolve_map_unknown_type_errors() {
	r := new_cacher_registry()
	if _ := r.resolve(Dyn(map[string]Dyn{
		'type': Dyn('Unknown')
	})) {
		assert false
	} else {
		assert err.msg().contains("Invalid cacher type 'Unknown'")
	}
}

fn test_index_resolve_map_empty_type_uses_memory() {
	r := new_cacher_registry()
	res := r.resolve(Dyn(map[string]Dyn{
		'type': Dyn('')
	})) or { panic('resolve failed') }
	assert res.kind == .memory
}

fn test_index_resolved_cacher_roundtrip() {
	r := new_cacher_registry()
	res := r.resolve(Dyn(true)) or { panic('resolve failed') }
	mut c := res.cacher or { panic('cacher is none') }
	c.set('k', Dyn('v'), none) or {}
	assert as_string(c.get('k') or { any_value(Dyn('')) }.value) == 'v'
	assert (c.lookup('k') or { CacheEntry{} }).found
}

fn test_index_base_factory_not_implemented() {
	r := new_cacher_registry()
	res := r.resolve(Dyn('Base')) or { panic('resolve failed') }
	assert res.kind == .base
	mut c := res.cacher or { panic('cacher is none') }
	if _ := c.get('k') {
		assert false
	} else {
		assert err.msg().contains('Not implemented method!')
	}
}

fn test_index_cacher_resolve_helper() {
	res := cacher_resolve(Dyn(true)) or { panic('resolve failed') }
	assert res.kind == .memory
	assert !res.is_none()
}
