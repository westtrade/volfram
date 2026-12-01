module vanadium

// Тесты для vanadium/metrics_types_index.v (порт src/metrics/types/index.js).

fn test_types_defaults() {
	t := new_metric_types()
	assert t.names() == ['Base', 'Counter', 'Gauge', 'Histogram', 'Info']
	assert t.kinds() == ['base', 'counter', 'gauge', 'histogram', 'info']
	assert metric_types_defaults == ['Base', 'Counter', 'Gauge', 'Histogram', 'Info']
	assert metric_kind_base == 'base'
}

fn test_types_get_by_name_case_insensitive() {
	t := new_metric_types()
	assert t.get_by_name('Counter') or { '' } == metric_type_counter
	assert t.get_by_name('counter') or { '' } == metric_type_counter
	assert t.get_by_name('COUNTER') or { '' } == metric_type_counter
	assert t.get_by_name('gauge') or { '' } == metric_type_gauge
	assert t.get_by_name('Histogram') or { '' } == metric_type_histogram
	assert t.get_by_name('info') or { '' } == metric_type_info
	assert t.get_by_name('Base') or { '' } == metric_kind_base
	// Пустое имя и неизвестный тип — none (в JS null/undefined).
	assert t.get_by_name('') == none
	assert t.get_by_name('bogus') == none
	assert t.has_type('counter')
	assert !t.has_type('bogus')
}

fn test_types_resolve() {
	t := new_metric_types()
	assert t.resolve('counter') or { '' } == metric_type_counter
	assert t.resolve('INFO') or { '' } == metric_type_info
	// Неизвестный тип — BrokerOptionsError.
	if kind := t.resolve('nope') {
		assert false
		assert kind == ''
	} else {
		assert err.msg() == "Invalid metric type 'nope'."
		assert err.code() == 500
		if err is MoleculerError {
			assert err.typ == 'BROKER_OPTIONS_ERROR'
		} else {
			assert false
		}
	}
}

fn test_types_register_custom() {
	mut t := new_metric_types()
	t.register('Timer', 'histogram')
	assert t.get_by_name('timer') or { '' } == 'histogram'
	assert t.names() == ['Base', 'Counter', 'Gauge', 'Histogram', 'Info', 'Timer']
	// Пользовательский вид виден в kinds, но не в enum-типах.
	assert t.kinds() == ['base', 'counter', 'gauge', 'histogram', 'info']
	t.register('Custom', 'custom-kind')
	assert t.get_by_name('custom') or { '' } == 'custom-kind'
	assert t.kinds().contains('custom-kind')
	// Перерегистрация перезаписывает значение (JS: Types[name] = value).
	t.register('Counter', 'custom-kind')
	assert t.get_by_name('counter') or { '' } == 'custom-kind'
}

fn test_types_metric_type_of() {
	t := new_metric_types()
	assert t.metric_type_of('counter') or { panic('none') } == .counter
	assert t.metric_type_of('gauge') or { panic('none') } == .gauge
	assert t.metric_type_of('histogram') or { panic('none') } == .histogram
	assert t.metric_type_of('info') or { panic('none') } == .info
	// Base — не enum-тип.
	assert t.metric_type_of('Base') == none
	assert t.metric_type_of('bogus') == none
	assert t.resolve_metric_type('Info') or { panic('none') } == .info
	if _ := t.resolve_metric_type('Base') {
		assert false
	} else {
		assert err.msg() == "Invalid metric type 'Base'."
	}
}

fn test_types_isolated_instances() {
	mut a := new_metric_types()
	mut b := new_metric_types()
	a.register('Only', 'counter')
	assert a.has_type('only')
	assert !b.has_type('only')
	assert b.names().len == 5
}
