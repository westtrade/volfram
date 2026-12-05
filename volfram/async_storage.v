module volfram

// Порт `src/async-storage.js` из MoleculerJS.
//
// В Node.js AsyncStorage построен на `async_hooks`: рантайм выдаёт каждому
// асинхронному ресурсу числовой id, а контекст (сессия) наследуется от
// родительского ресурса. В V такого рантайма нет: у горутин нет доступного
// из библиотеки идентификатора, а контекст в Volfram передаётся явно.
//
// Поэтому перенесена вся логика хранилища, а «клей» к рантайму заменён:
//   * `get_async_id()` возвращает `current_id` — id текущего контекста;
//   * `set_async_id()` / `new_async_id()` — ручное управление id (V-хелперы);
//   * `hook_init()` / `hook_destroy()` — то, что в JS вызывал createHook.
//
// TODO(port): нет автоматической подписки на async_hooks — в V её не существует.
// Код, которому нужен неявный контекст запроса, должен передавать его явно.

// AsyncStorageItem — запись хранилища: данные сессии и id владельца.
pub struct AsyncStorageItem {
pub mut:
	data  map[string]Dyn
	owner int
}

// AsyncStorage — хранилище сессий по id асинхронного контекста.
pub struct AsyncStorage {
pub mut:
	// broker — ссылка на брокер (в JS `this.broker`); тип Dyn, пока нет ServiceBroker.
	broker  Dyn
	enabled bool
	// current_id — аналог `executionAsyncId()`: id текущего контекста.
	current_id int
mut:
	store   map[int]AsyncStorageItem
	next_id int
}

// new_async_storage — конструктор (в JS — `new AsyncStorage(broker)`).
// Хук в JS создаётся сразу, но выключен до `enable()`; здесь флаг `enabled`
// повторяет это состояние.
pub fn new_async_storage(broker Dyn) AsyncStorage {
	return AsyncStorage{
		broker:     broker
		enabled:    false
		current_id: 1
		store:      map[int]AsyncStorageItem{}
		next_id:    2
	}
}

// enable — включить отслеживание (в JS `hook.enable()`).
pub fn (mut s AsyncStorage) enable() {
	s.enabled = true
}

// disable — выключить отслеживание (в JS `hook.disable()`).
pub fn (mut s AsyncStorage) disable() {
	s.enabled = false
}

// stop — выключить и очистить хранилище (в JS `hook.disable()` + `store.clear()`).
pub fn (mut s AsyncStorage) stop() {
	s.enabled = false
	s.store.clear()
}

// get_async_id — id текущего асинхронного контекста (аналог executionAsyncId()).
pub fn (s &AsyncStorage) get_async_id() int {
	return s.current_id
}

// set_async_id — переключить текущий контекст (V-хелпер; в JS это делал рантайм).
pub fn (mut s AsyncStorage) set_async_id(id int) {
	s.current_id = id
}

// new_async_id — выдать новый id контекста (аналог выдачи id в async_hooks).
pub fn (mut s AsyncStorage) new_async_id() int {
	id := s.next_id
	s.next_id++
	return id
}

// set_session_data — сохранить данные сессии для текущего контекста.
pub fn (mut s AsyncStorage) set_session_data(data map[string]Dyn) {
	current := s.current_id
	s.store[current] = AsyncStorageItem{
		data:  data
		owner: current
	}
}

// get_session_data — данные сессии текущего контекста; none, если их нет
// (в JS `null`).
pub fn (s &AsyncStorage) get_session_data() ?map[string]Dyn {
	item := s.store[s.current_id] or { return none }
	return item.data
}

// restore_entry — положить запись в хранилище напрямую.
//
// Нужен там, где состояние приходит снаружи (проигрыватель восстанавливает
// `store` из снимка JS): `hook_init` наследует запись только при включённом
// хуке и требует родителя, а список сессий уже готов.
pub fn (mut s AsyncStorage) restore_entry(id int, data map[string]Dyn, owner int) {
	s.store[id] = AsyncStorageItem{
		data:  data
		owner: owner
	}
}

// store_ids — id сессий в хранилище (по возрастанию).
pub fn (s &AsyncStorage) store_ids() []int {
	mut ids := s.store.keys()
	ids.sort()
	return ids
}

// hook_init — обработчик создания асинхронного ресурса: наследует сессию
// родителя. Тип TIMERWRAP пропускается, как в оригинале. Как и в JS, при
// выключенном хуке (`disable()`/`stop()`) обработчик ничего не делает.
//
// Отличие от JS: там в `store` кладётся ссылка на тот же объект item, поэтому
// данные сессии ребёнка и родителя — один объект. В V карта копируется при
// присваивании, то есть у ребёнка своя копия данных.
pub fn (mut s AsyncStorage) hook_init(async_id int, typ string, trigger_async_id int) {
	if !s.enabled {
		return
	}
	if typ == 'TIMERWRAP' {
		return
	}
	item := s.store[trigger_async_id] or { return }
	s.store[async_id] = item
}

// hook_destroy — обработчик уничтожения ресурса: удаляет его запись
// (в JS также подписан на promiseResolve).
pub fn (mut s AsyncStorage) hook_destroy(async_id int) {
	if !s.enabled {
		return
	}
	if async_id in s.store {
		s.store.delete(async_id)
	}
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &AsyncStorageItem) str() string {
	return 'AsyncStorageItem'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &AsyncStorage) str() string {
	return 'AsyncStorage'
}
