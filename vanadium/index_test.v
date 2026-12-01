module vanadium

// Тесты контракта публичного API — порт `index.js` из MoleculerJS v0.15.2.
// Проверяем: все 27 экспортов `index.js` на месте, ни один не потерян и не
// задвоен, каждая группа-реестр непуста, константы версий и состояний
// автоматического выключателя совпадают с JS.

fn test_index_has_all_js_exports() {
	names := index_export_names()
	assert names.len == 27
	// порядок как в references/moleculer/index.js
	expected := ['ServiceBroker', 'Loggers', 'Service', 'Context', 'Cachers', 'Transporters',
		'Serializers', 'Strategies', 'Validators', 'TracerExporters', 'MetricTypes',
		'MetricReporters', 'METRIC', 'Transit', 'Registry', 'Discoverers', 'Middlewares',
		'Errors', 'Runner', 'Utils', 'CIRCUIT_CLOSE', 'CIRCUIT_HALF_OPEN',
		'CIRCUIT_HALF_OPEN_WAIT', 'CIRCUIT_OPEN', 'MOLECULER_VERSION', 'PROTOCOL_VERSION',
		'INTERNAL_MIDDLEWARES']!
	assert names == expected
}

fn test_index_no_duplicate_js_names() {
	mut seen := map[string]bool{}
	for e in index_exports() {
		assert !seen[e.js_name], 'дубликат экспорта: ${e.js_name}'
		seen[e.js_name] = true
	}
	assert seen.len == 27
}

fn test_index_every_row_is_filled() {
	for e in index_exports() {
		assert e.js_name.len > 0
		assert e.v_symbol.len > 0
		assert e.kind in ['type', 'function', 'const', 'group']
	}
}

fn test_index_groups_are_not_empty() {
	mut checked := 0
	for e in index_exports() {
		if !e.verify {
			continue
		}
		symbols := index_group_symbols(e.v_symbol)
		assert symbols.len > 0, 'группа ${e.js_name} (${e.v_symbol}) пуста'
		checked++
	}
	// проверяемых групп: Loggers, Cachers, Transporters, Serializers, Strategies,
	// Validators, TracerExporters, MetricTypes, MetricReporters, Discoverers, Middlewares
	assert checked == 11
}

fn test_index_group_symbols_unknown_is_empty() {
	assert index_group_symbols('no_such_symbol').len == 0
	assert index_group_symbols('ServiceBroker').len == 0
}

fn test_index_export_of() {
	e := index_export_of('ServiceBroker') or {
		assert false, 'ServiceBroker должен быть в таблице'
		return
	}
	assert e.v_symbol == 'ServiceBroker'
	assert e.kind == 'type'
	assert e.status == .full
	assert index_export_of('NotAnExport') == none
}

fn test_index_incomplete_exports() {
	incomplete := index_incomplete_exports()
	mut names := []string{cap: 8}
	for e in incomplete {
		names << e.js_name
	}
	assert 'Transporters' in names
	assert 'Validators' in names
	assert 'TracerExporters' in names
	assert 'MetricReporters' in names
	assert 'Discoverers' in names
	assert 'Runner' in names
	// полные экспорты в список не попадают
	assert 'ServiceBroker' !in names
	assert 'Cachers' !in names
	assert 'Middlewares' !in names
}

fn test_index_summary_counts() {
	s := index_summary()
	assert s.contains('27 экспортов')
	assert s.contains('заглушек')
	mut full := 0
	mut partial := 0
	mut stub := 0
	for e in index_exports() {
		match e.status {
			.full { full++ }
			.partial { partial++ }
			.stub { stub++ }
		}
	}
	assert full + partial + stub == 27
	assert s.contains('${full} полных')
	assert s.contains('${partial} частичных')
	assert s.contains('${stub} заглушек')
}

fn test_index_versions_match_js() {
	assert moleculer_version() == '0.15.2'
	assert protocol_version_str() == '5'
	assert broker_moleculer_version == '0.15.2'
	assert broker_protocol_version == '5'
}

fn test_index_internal_middlewares_match_js() {
	ims := internal_middlewares()
	assert ims.len == 14
	assert ims[0] == 'ActionHook'
	assert ims[1] == 'Validator'
	assert ims[2] == 'Bulkhead'
	assert ims[3] == 'Cacher'
	assert ims[4] == 'ContextTracker'
	assert ims[5] == 'CircuitBreaker'
	assert ims[6] == 'Timeout'
	assert ims[7] == 'Retry'
	assert ims[8] == 'Fallback'
	assert ims[9] == 'ErrorHandler'
	assert ims[10] == 'Tracing'
	assert ims[11] == 'Metrics'
	assert ims[12] == 'Debounce'
	assert ims[13] == 'Throttle'
}

fn test_index_circuit_constants() {
	// CIRCUIT_CLOSE / CIRCUIT_HALF_OPEN / CIRCUIT_HALF_OPEN_WAIT / CIRCUIT_OPEN
	states := [CircuitState.close, CircuitState.half_open, CircuitState.half_open_wait,
		CircuitState.open]!
	assert states.len == 4
	assert CircuitState.close.str() == 'close'
	assert CircuitState.half_open.str() == 'half_open'
	assert CircuitState.half_open_wait.str() == 'half_open_wait'
	assert CircuitState.open.str() == 'open'
}

fn test_index_cacher_names_contains_known() {
	names := cacher_names()
	assert names.len > 0
	assert 'Base' in names
	assert 'Memory' in names
	assert 'MemoryLRU' in names
	assert 'Redis' in names
}

fn test_index_metric_type_names_contains_known() {
	names := metric_types_group_names()
	assert names.len > 0
	assert 'Base' in names
	assert 'Counter' in names
	assert 'Gauge' in names
	assert 'Histogram' in names
	assert 'Info' in names
}

fn test_index_every_full_group_is_reachable() {
	// любая группа со статусом full обязана отдавать имена
	for e in index_exports() {
		if e.kind == 'group' && e.status == .full && e.verify {
			assert index_group_symbols(e.v_symbol).len > 0, 'полная группа ${e.js_name} пуста'
		}
	}
}
