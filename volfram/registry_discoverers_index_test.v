module volfram

// Тесты порта `src/registry/discoverers/index.js`
// (volfram/registry_discoverers_index.v): список имён, канонизация,
// resolve по строке/URL/объекту, ошибки непортированных и неизвестных
// обнаружителей, разбор опций и аксессоры `DiscovererRef`.

fn test_discoverer_names_sorted_and_complete() {
	names := discoverer_names()
	assert names.len == 4
	assert names[0] == 'Base'
	assert names[1] == 'Etcd3'
	assert names[2] == 'Local'
	assert names[3] == 'Redis'
	// Детерминированный порядок по возрастанию.
	mut prev := ''
	for n in names {
		assert n > prev
		prev = n
	}
}

fn test_discoverer_canonical_name() {
	assert (discoverer_canonical_name('Local') or { '' }) == 'Local'
	assert (discoverer_canonical_name('local') or { '' }) == 'Local'
	assert (discoverer_canonical_name('LOCAL') or { '' }) == 'Local'
	assert (discoverer_canonical_name('base') or { '' }) == 'Base'
	assert (discoverer_canonical_name('Etcd3') or { '' }) == 'Etcd3'
	assert (discoverer_canonical_name('redis') or { '' }) == 'Redis'
	// `getByName` возвращает undefined для неизвестного имени.
	assert discoverer_canonical_name('consul') == none
	assert discoverer_canonical_name('') == none
}

fn test_is_discoverer_instance() {
	base := new_discoverer_base(DiscovererOpts{})
	local := new_local_discoverer(DiscovererOpts{})
	assert is_discoverer_instance(Dyn(base))
	assert is_discoverer_instance(Dyn(local))
	assert !is_discoverer_instance(Dyn('Local'))
	assert !is_discoverer_instance(Dyn(0))
}

fn test_new_discoverer_by_name_local_and_base() {
	// Имя сравнивается без учёта регистра, как `getByName`.
	l := new_discoverer_by_name('local', map[string]Dyn{}) or {
		assert false, err.msg()
		return
	}
	assert l.value is LocalDiscoverer

	b := new_discoverer_by_name('BASE', map[string]Dyn{}) or { assert false, err.msg(); return }
	assert b.value is DiscovererBase
	// У LocalDiscoverer нет транспорта — `hasTransit()` в JS даёт false.
	loc := l.value as LocalDiscoverer
	assert !loc.has_transit()
}

fn test_new_discoverer_by_name_unknown_errors() {
	new_discoverer_by_name('consul', map[string]Dyn{}) or {
		assert err.msg() == "Invalid Discoverer type 'consul'."
		assert err.code() == 500
		return
	}
	assert false, 'ожидалась ошибка INVALID_DISCOVERER'
}

fn test_new_discoverer_by_name_not_ported() {
	new_discoverer_by_name('Etcd3', map[string]Dyn{}) or {
		assert err.msg() == "The 'Etcd3' discoverer is not ported yet."
		assert err.code() == 501
		return
	}
	assert false, 'ожидалась ошибка DISCOVERER_NOT_PORTED (Etcd3)'

	new_discoverer_by_name('Redis', map[string]Dyn{}) or {
		assert err.msg() == "The 'Redis' discoverer is not ported yet."
		return
	}
	assert false, 'ожидалась ошибка DISCOVERER_NOT_PORTED (Redis)'
}

fn test_resolve_discoverer_defaults_to_local() {
	// В конце `resolve` — `return new Discoverers.Local()`.
	r := resolve_discoverer(Dyn(42)) or { assert false, err.msg(); return }
	assert r.value is LocalDiscoverer

	r2 := resolve_discoverer(Dyn(0)) or { assert false, err.msg(); return }
	assert r2.value is LocalDiscoverer
}

fn test_resolve_discoverer_instance_is_rejected() {
	// В JS экземпляр возвращается как есть; в V замыкания не кладутся в Dyn,
	// поэтому это явная ошибка (см. шапку файла).
	local := new_local_discoverer(DiscovererOpts{})
	resolve_discoverer(Dyn(local)) or {
		assert err.msg().contains('cannot be resolved from a Dyn value')
		return
	}
	assert false, 'ожидалась ошибка DISCOVERER_INSTANCE_UNSUPPORTED'
}

fn test_resolve_discoverer_urls_and_unknown() {
	// `redis://` и `rediss://` → Redis (порт есть), `etcd3://` → Etcd3
	// (не портирован).
	rd := resolve_discoverer(Dyn('redis://localhost:6379')) or {
		assert false, err.msg()
		return
	}
	assert rd.value is RedisDiscoverer
	// Строка целиком уходит в опции как `redis`
	// (`references/moleculer/src/registry/discoverers/redis.js:48-51`).
	assert (rd.value as RedisDiscoverer).redis_opts.redis == 'redis://localhost:6379'

	rd2 := resolve_discoverer(Dyn('rediss://host')) or {
		assert false, err.msg()
		return
	}
	assert rd2.value is RedisDiscoverer
	assert (rd2.value as RedisDiscoverer).redis_opts.redis == 'rediss://host'

	resolve_discoverer(Dyn('etcd3://localhost:2379')) or {
		assert err.msg() == "The 'Etcd3' discoverer is not ported yet."
		return
	}
	assert false, 'ожидалась ошибка Etcd3 для etcd3://'

	resolve_discoverer(Dyn('consul://host')) or {
		assert err.msg() == "Invalid Discoverer type 'consul://host'."
		return
	}
	assert false, 'ожидалась ошибка INVALID_DISCOVERER'
}

fn test_resolve_discoverer_object_with_options() {
	mut opts := map[string]Dyn{}
	opts['heartbeatInterval'] = Dyn(7)
	opts['heartbeatTimeout'] = Dyn(11)
	opts['disableHeartbeatChecks'] = Dyn(true)
	opts['disableOfflineNodeRemoving'] = Dyn(true)
	mut cfg := map[string]Dyn{}
	cfg['type'] = Dyn('Local')
	cfg['options'] = Dyn(opts)

	r := resolve_discoverer(Dyn(cfg)) or { assert false, err.msg(); return }
	assert r.value is LocalDiscoverer
	loc := r.value as LocalDiscoverer
	assert loc.opts.heartbeat_interval == 7
	assert loc.opts.heartbeat_timeout == 11
	assert loc.opts.disable_heartbeat_checks
	assert loc.opts.disable_offline_node_removing
	// `new DiscovererOpts()` в JS не задаёт таймаут — умолчание 600 с.
	assert loc.opts.clean_offline_nodes_timeout == 600

	// Объект без `type` — `opt.type || "Local"`.
	empty := map[string]Dyn{}
	r2 := resolve_discoverer(Dyn(empty)) or { assert false, err.msg(); return }
	assert r2.value is LocalDiscoverer
}

fn test_discoverer_opts_from_map_defaults() {
	o := discoverer_opts_from_map(map[string]Dyn{})
	assert o.heartbeat_interval == 0
	assert o.heartbeat_timeout == 0
	assert !o.disable_heartbeat_checks
	assert !o.disable_offline_node_removing
	assert o.clean_offline_nodes_timeout == 600

	mut m := map[string]Dyn{}
	m['cleanOfflineNodesTimeout'] = Dyn(30)
	m['heartbeatInterval'] = Dyn('15')
	o2 := discoverer_opts_from_map(m)
	assert o2.clean_offline_nodes_timeout == 30
	// `as_int` понимает и числовые строки.
	assert o2.heartbeat_interval == 15
}

fn test_discoverer_ref_accessors() {
	ref := new_discoverer_ref_by_name('Local', map[string]Dyn{}) or {
		assert false, err.msg()
		return
	}
	assert ref.is_valid()
	assert ref.name() == 'Local'
	assert ref.instance() is LocalDiscoverer

	base_ref := new_discoverer_ref_by_name('Base', map[string]Dyn{}) or {
		assert false, err.msg()
		return
	}
	assert base_ref.is_valid()
	assert base_ref.name() == 'Base'
	assert base_ref.instance() is DiscovererBase

	empty := DiscovererRef{}
	assert !empty.is_valid()
	assert !empty.is_valid()
}
