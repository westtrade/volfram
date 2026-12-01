module vanadium

// Тесты порта `src/async-storage.js`: наследование сессии, уничтожение,
// очистка, переключение контекста.

fn session_len(s &AsyncStorage) int {
	return (s.get_session_data() or { map[string]Dyn{} }).len
}

fn session_str(s &AsyncStorage, key string) string {
	data := s.get_session_data() or { return '' }
	raw := data[key] or { return '' }
	return raw as string
}

fn test_defaults() {
	s := new_async_storage(Dyn('broker'))
	assert !s.enabled
	assert s.get_async_id() == 1
	// Данных ещё нет: get_session_data возвращает none (в JS null).
	fallback := s.get_session_data() or { map[string]Dyn{'none': Dyn(true)} }
	assert 'none' in fallback
}

fn test_set_and_get_session_data() {
	mut s := new_async_storage(Dyn('broker'))
	s.set_session_data(map[string]Dyn{
		'request_id': Dyn('req-1')
		'action':     Dyn('math.add')
	})

	assert session_len(s) == 2
	assert session_str(s, 'request_id') == 'req-1'
	assert session_str(s, 'action') == 'math.add'
	// owner — id контекста, в котором сохранены данные.
	item := s.store[1] or { AsyncStorageItem{} }
	assert item.owner == 1
}

fn test_session_data_is_isolated_by_async_id() {
	mut s := new_async_storage(Dyn(0))
	s.set_session_data(map[string]Dyn{'owner': Dyn('first')})

	second := s.new_async_id()
	s.set_async_id(second)
	assert session_len(s) == 0

	s.set_session_data(map[string]Dyn{'owner': Dyn('second')})
	assert session_str(s, 'owner') == 'second'

	s.set_async_id(1)
	assert session_str(s, 'owner') == 'first'
}

fn test_hook_init_inherits_session_from_trigger() {
	mut s := new_async_storage(Dyn(0))
	s.enable()
	s.set_session_data(map[string]Dyn{'trace': Dyn('t-1')})

	child := s.new_async_id()
	s.hook_init(child, 'PROMISE', 1)

	s.set_async_id(child)
	assert session_str(s, 'trace') == 't-1'
	// Копируется та же запись: owner остаётся родительским, как в JS
	// (там в Map кладётся ссылка на объект item).
	item := s.store[child] or { AsyncStorageItem{} }
	assert item.owner == 1
}

fn test_hook_init_skips_timerwrap() {
	mut s := new_async_storage(Dyn(0))
	s.enable()
	s.set_session_data(map[string]Dyn{'x': Dyn(1)})

	child := s.new_async_id()
	s.hook_init(child, 'TIMERWRAP', 1)
	assert child !in s.store
}

fn test_hook_init_without_trigger_does_nothing() {
	mut s := new_async_storage(Dyn(0))
	s.enable()
	child := s.new_async_id()
	s.hook_init(child, 'PROMISE', 999)
	assert child !in s.store
}

fn test_hook_destroy_removes_only_that_id() {
	mut s := new_async_storage(Dyn(0))
	s.enable()
	s.set_session_data(map[string]Dyn{'a': Dyn(1)})
	child := s.new_async_id()
	s.hook_init(child, 'PROMISE', 1)
	assert child in s.store

	s.hook_destroy(child)
	assert child !in s.store
	// Родительская сессия не тронута.
	assert session_len(s) == 1

	// Повторное уничтожение — no-op.
	s.hook_destroy(child)
	assert child !in s.store
}

fn test_enable_disable_stop() {
	mut s := new_async_storage(Dyn(0))
	s.enable()
	assert s.enabled
	s.disable()
	assert !s.enabled

	s.set_session_data(map[string]Dyn{'a': Dyn(1)})
	s.enable()
	s.stop()
	assert !s.enabled
	assert s.store.len == 0
}

fn test_hooks_do_nothing_when_disabled() {
	mut s := new_async_storage(Dyn(0))
	s.set_session_data(map[string]Dyn{'a': Dyn(1)})
	child := s.new_async_id()
	// Хук выключен: init не наследует сессию, destroy не удаляет записи.
	s.hook_init(child, 'PROMISE', 1)
	assert child !in s.store
	s.enable()
	s.hook_init(child, 'PROMISE', 1)
	assert child in s.store
	s.disable()
	s.hook_destroy(child)
	assert child in s.store
	s.enable()
	s.hook_destroy(child)
	assert child !in s.store
}

fn test_new_async_id_is_monotonic() {
	mut s := new_async_storage(Dyn(0))
	a := s.new_async_id()
	b := s.new_async_id()
	assert b == a + 1
	assert a > s.get_async_id()
}
