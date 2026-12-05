// Резолверы для `src/async-storage.js` MoleculerJS.
//
// В Node.js хранилище сессий привязано к `async_hooks.executionAsyncId()`,
// поэтому спека подменяет и `executionAsyncId`, и методы `store` (`Map`).
// Подменённые вызовы воспроизвести нельзя — их отсекает предикат
// `is_nondeterministic_wire_asyncstorage`; настоящие (integration-спека,
// кладущая данные в реальный `Map`) идут через порт.
module main

import volfram

// Модули, которые обслуживает эта группа резолверов.
const group_asyncstorage_mods = ['async-storage.js']

// as_storage_of — хранилище из снимка получателя.
//
// `store` в порте непубличный, поэтому записи восстанавливаются через
// `restore_entry`. Ключ записи — id сессии (`executionAsyncId()`), он же
// становится текущим: в снимке `getSessionData` читает именно эту запись.
fn as_storage_of(self volfram.Dyn) volfram.AsyncStorage {
	mut s := volfram.new_async_storage(Dyn(Undef{}))
	sm := map_of(self) or { return s }
	if raw := sm['store'] {
		if raw is []volfram.Dyn {
			for pair in raw {
				if pair is []volfram.Dyn && pair.len == 2 {
					id := pair[0]
					if id is int {
						if item := map_of(pair[1]) {
							data := map_of(item['data'] or { volfram.Dyn(Undef{}) }) or {
								map[string]volfram.Dyn{}
							}
							owner := int_of(item['owner'] or { volfram.Dyn(id) })
							s.restore_entry(id, data, owner)
							s.set_async_id(id)
						}
					}
				}
			}
		}
	}
	return s
}

// as_int_arg — целочисленный аргумент вызова; `none`, если пришло не число
// (спека подменяет переменные на строки вроде `"asyncId"`).
fn as_int_arg(args []volfram.Dyn, i int) ?int {
	v := arg(args, i)
	if v is int {
		return v
	}
	if v is f64 {
		return int(v)
	}
	return none
}

fn op_asyncstorage(op string, args []volfram.Dyn, self volfram.Dyn) !volfram.Dyn {
	mut s := as_storage_of(self)
	a0 := arg(args, 0)
	match op {
		// impl: async-storage.js|AsyncStorage#enable
		'AsyncStorage#enable' {
			s.enable()
			return Undef{}
		}
		// impl: async-storage.js|AsyncStorage#disable
		'AsyncStorage#disable' {
			s.disable()
			return Undef{}
		}
		// impl: async-storage.js|AsyncStorage#stop
		'AsyncStorage#stop' {
			s.stop()
			return Undef{}
		}
		// impl: async-storage.js|AsyncStorage#getAsyncId
		'AsyncStorage#getAsyncId' {
			return volfram.Dyn(s.get_async_id())
		}
		// impl: async-storage.js|AsyncStorage#setSessionData
		'AsyncStorage#setSessionData' {
			s.set_session_data(map_of(a0) or { map[string]volfram.Dyn{} })
			return Undef{}
		}
		// impl: async-storage.js|AsyncStorage#getSessionData
		'AsyncStorage#getSessionData' {
			data := s.get_session_data() or { return volfram.Dyn(volfram.null_value()) }
			return volfram.Dyn(data)
		}
		// impl: async-storage.js|AsyncStorage#_init
		'AsyncStorage#_init' {
			async_id := as_int_arg(args, 0) or { return Undef{} }
			trigger := as_int_arg(args, 2) or { return Undef{} }
			s.hook_init(async_id, str_of(arg(args, 1)), trigger)
			return Undef{}
		}
		// impl: async-storage.js|AsyncStorage#_destroy
		'AsyncStorage#_destroy' {
			async_id := as_int_arg(args, 0) or { return Undef{} }
			s.hook_destroy(async_id)
			return Undef{}
		}
		else {}
	}
	return error('нет реализации: ${op}')
}

// is_nondeterministic_wire_asyncstorage — вызов идёт через подменённые
// `executionAsyncId`/`store`: спека делает `store.get/set/delete = jest.fn()`
// и подменяет саму функцию id, поэтому ни результат, ни состояние не
// воспроизводятся (см. `references/moleculer/test/unit/async-storage.spec.js`).
fn is_nondeterministic_wire_asyncstorage(mod string, op string, self volfram.Dyn) bool {
	_ = mod
	if op == 'AsyncStorage#getAsyncId' {
		// В спеке `executionAsyncId` возвращает строку-заглушку.
		return true
	}
	sm := map_of(self) or { return false }
	st := map_of(sm['store'] or { volfram.Dyn(Undef{}) }) or { return false }
	o := omitted_of(st)
	if 'set' in o || 'get' in o || 'delete' in o {
		return true
	}
	return false
}