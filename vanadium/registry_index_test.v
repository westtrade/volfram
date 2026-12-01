module vanadium

// Тесты порта `src/registry/index.js` (vanadium/registry_index.v):
// список имён, канонизация, проверка экземпляра, фабрика по имени и `resolve`.
// В оригинале файл — реэкспорт `require("./registry")`; тесты фиксируют, что
// реестр доступен через index-API и что неизвестное имя даёт `INVALID_REGISTRY`.

fn new_test_registry() &Registry {
	broker := new_registry_broker('index-test-node')
	return new_registry(broker) or {
		assert false, 'new_registry: ${err.msg()}'
		return unsafe { nil }
	}
}

fn test_registry_names() {
	names := registry_names()
	assert names.len == 1
	assert names[0] == 'Registry'
}

fn test_registry_canonical_name() {
	r1 := registry_canonical_name('Registry') or { '' }
	assert r1 == 'Registry'
	r2 := registry_canonical_name('registry') or { '' }
	assert r2 == 'Registry'
	r3 := registry_canonical_name('REGISTRY') or { '' }
	assert r3 == 'Registry'
	assert registry_canonical_name('broker') == none
	assert registry_canonical_name('') == none
}

fn test_is_registry_instance() {
	r := new_test_registry()
	assert is_registry_instance(r.as_dyn())
	assert is_registry_instance(Dyn(r))
	assert !is_registry_instance(Dyn('Registry'))
	assert !is_registry_instance(Dyn(0))
}

fn test_new_registry_by_name() {
	broker := new_registry_broker('index-test-node')
	val := new_registry_by_name('registry', broker) or {
		assert false, 'new_registry_by_name: ${err.msg()}'
		return
	}
	assert val.value is Registry
	r := val.value as Registry
	assert r.nodes.local_node.id == 'index-test-node'

	// Имя типа одно, поэтому верхний регистр тоже проходит.
	val2 := new_registry_by_name('REGISTRY', broker) or { assert false; return }
	assert val2.value is Registry
}

fn test_new_registry_by_name_unknown_errors() {
	broker := new_registry_broker('index-test-node')
	new_registry_by_name('broker', broker) or {
		assert err.msg() == "Invalid registry type 'broker'."
		assert err.code() == 500
		return
	}
	assert false, 'ожидалась ошибка INVALID_REGISTRY'
}

fn test_resolve_registry_defaults_and_string() {
	broker := new_registry_broker('index-test-node')
	// Значение не строка и не экземпляр — реестр по умолчанию.
	val := resolve_registry(Dyn(0), broker) or { assert false, err.msg(); return }
	assert val.value is Registry

	val2 := resolve_registry(Dyn('Registry'), broker) or { assert false, err.msg(); return }
	assert val2.value is Registry

	resolve_registry(Dyn('nope'), broker) or {
		assert err.msg() == "Invalid registry type 'nope'."
		return
	}
	assert false, 'ожидалась ошибка INVALID_REGISTRY'
}

fn test_resolve_registry_instance_passthrough() {
	broker := new_registry_broker('index-test-node')
	r := new_test_registry()
	val := resolve_registry(Dyn(r), broker) or { assert false, err.msg(); return }
	assert val.value is Registry
	// Тот же экземпляр: локальный узел совпадает.
	got := val.value as Registry
	assert got.nodes.local_node.id == r.nodes.local_node.id
	assert got.nodes.local_node.id == 'index-test-node'
}
