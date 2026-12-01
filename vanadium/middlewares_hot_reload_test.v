module vanadium

// Поведенческие тесты для HotReloadMiddleware (порт
// `src/middlewares/hot-reload.js`). В JS наблюдение шло через `fs.watch`;
// здесь `poll(now_ms)` опрашивает mtime, а часы подменяются `FakeClock`,
// чтобы тесты были детерминированными.

import os

// FakeClock — подменяемые часы: mtime из карты, отсутствующий файл → -1.
struct FakeClock {
mut:
	mtimes map[string]i64
}

fn (c FakeClock) mtime(path string) i64 {
	return c.mtimes[path] or { -1 }
}

fn test_hot_reload_defaults() {
	m := new_hot_reload_middleware(none)

	assert m.enabled
	assert !m.running
	assert m.name == 'HotReload'
	assert m.debounce == 500
	assert m.scan_debounce == 2000
	assert m.tracked_files().len == 0
	assert m.reloads == 0
}

fn test_hot_reload_enabled_with_opts() {
	// `[]string{'services'}` в V 0.5.2 молча даёт пустой массив — собираем императивно.
	mut folders := []string{}
	folders << 'services'
	opts := map[string]Dyn{
		'debounce':     Dyn(100)
		'scanDebounce': Dyn(50)
		'folders':      Dyn(folders)
	}
	m := new_hot_reload_middleware(opts)

	assert m.enabled
	assert m.debounce == 100
	assert m.scan_debounce == 50
	assert m.folders == ['services']
}

fn test_hot_reload_track_file() {
	mut m := new_hot_reload_middleware(none)

	m.track_file('b.js')
	m.track_file('a.js')
	m.track_file('a.js') // повторная регистрация ничего не меняет

	assert m.is_watched('a.js')
	assert !m.is_watched('zzz.js')
	assert m.tracked_files() == ['a.js', 'b.js']
	assert m.file_item('zzz.js') == none

	item := m.file_item('a.js') or {
		assert false
		return
	}
	assert item.services.len == 0
	assert !item.broker_restart
}

fn test_hot_reload_track_service_graph() {
	mut m := new_hot_reload_middleware(none)
	m.track_service('users', 'svc/users.service.js', ['lib/db.js'])

	svc := m.file_item('svc/users.service.js') or {
		assert false
		return
	}
	assert svc.services == ['users']
	assert svc.others == ['lib/db.js']
	assert !svc.broker_restart

	// Зависимость — не файл сервиса: её изменение требует перезапуска.
	dep := m.file_item('lib/db.js') or {
		assert false
		return
	}
	assert dep.broker_restart
	assert dep.others == ['svc/users.service.js']
}

fn test_hot_reload_service_dependency_does_not_restart_broker() {
	mut m := new_hot_reload_middleware(none)
	m.track_service('a', 'a.service.js', [])
	m.track_service('b', 'b.service.js', ['a.service.js'])

	dep := m.file_item('a.service.js') or {
		assert false
		return
	}
	assert dep.services == ['a']
	assert dep.others == ['b.service.js']
	assert !dep.broker_restart
}

fn test_hot_reload_track_config_restarts_broker() {
	mut m := new_hot_reload_middleware(none)
	m.track_config('moleculer.config.js')

	item := m.file_item('moleculer.config.js') or {
		assert false
		return
	}
	assert item.broker_restart
}

fn test_hot_reload_track_extra_file() {
	mut m := new_hot_reload_middleware(none)

	// "broker" → перезапуск брокера.
	m.track_extra_file('config.js', Dyn('broker'))
	cfg := m.file_item('config.js') or {
		assert false
		return
	}
	assert cfg.broker_restart

	// "allServices" → перезагрузить всё.
	m.track_extra_file('shared.js', Dyn('allServices'))
	shared := m.file_item('shared.js') or {
		assert false
		return
	}
	assert shared.all_services

	// Строка → один сервис.
	m.track_extra_file('one.js', Dyn('users'))
	one := m.file_item('one.js') or {
		assert false
		return
	}
	assert one.services == ['users']

	// Массив → несколько сервисов.
	mut names := []Dyn{}
	names << Dyn('a')
	names << Dyn('b')
	m.track_extra_file('many.js', Dyn(names))
	many := m.file_item('many.js') or {
		assert false
		return
	}
	assert many.services == ['a', 'b']
}

fn test_hot_reload_is_moleculer_config() {
	assert is_moleculer_config('moleculer.config.js')
	assert is_moleculer_config('moleculer.config.ts')
	assert is_moleculer_config('moleculer.config.json')
	assert !is_moleculer_config('service.js')
}

fn test_hot_reload_poll_debounces_service_change() {
	mut clock := FakeClock{
		mtimes: map[string]i64{
			'svc/a.service.js': 1000
		}
	}
	mut m := new_hot_reload_middleware_with_clock(none, clock)
	m.track_service('a', 'svc/a.service.js', [])

	m.started(Dyn(0))
	assert m.running
	// `started` фиксирует текущие mtime: первый опрос ничего не находит.
	assert m.poll(1000).len == 0

	clock.mtimes['svc/a.service.js'] = 2000
	// Изменение замечено, но дебаунс 500 мс ещё не истёк.
	assert m.poll(1500).len == 0

	actions := m.poll(2000)
	assert actions.len == 1
	assert actions[0].services == ['a']
	assert actions[0].files == ['svc/a.service.js']
	assert !actions[0].restart_broker
	assert !actions[0].reload_all_services
	assert m.reloads == 1

	// Изменение обработано — следующий опрос пуст.
	assert m.poll(3000).len == 0
}

fn test_hot_reload_poll_restarts_broker_on_config_change() {
	mut clock := FakeClock{
		mtimes: map[string]i64{
			'moleculer.config.js': 500
		}
	}
	mut m := new_hot_reload_middleware_with_clock(none, clock)
	m.track_config('moleculer.config.js')
	m.started(Dyn(0))

	clock.mtimes['moleculer.config.js'] = 900
	assert m.poll(1000).len == 0

	actions := m.poll(1600)
	assert actions.len == 1
	assert actions[0].restart_broker
	assert actions[0].files == ['moleculer.config.js']
}

fn test_hot_reload_poll_ignores_changes_when_stopped() {
	mut clock := FakeClock{
		mtimes: map[string]i64{
			'svc/a.service.js': 1000
		}
	}
	mut m := new_hot_reload_middleware_with_clock(none, clock)
	m.track_service('a', 'svc/a.service.js', [])
	m.started(Dyn(0))
	m.stopped()

	clock.mtimes['svc/a.service.js'] = 2000
	assert m.poll(5000).len == 0
	assert !m.running
}

fn test_hot_reload_rescan_drops_missing_files() {
	mut clock := FakeClock{
		mtimes: map[string]i64{
			'gone.js': 1000
			'kept.js': 1000
		}
	}
	mut m := new_hot_reload_middleware_with_clock(none, clock)
	m.track_file('gone.js')
	m.track_file('kept.js')
	m.started(Dyn(0))

	assert m.tracked_files() == ['gone.js', 'kept.js']

	clock.mtimes.delete('gone.js')
	m.rescan()

	assert m.tracked_files() == ['kept.js']
}

fn test_hot_reload_service_started_schedules_rescan() {
	opts := map[string]Dyn{
		'scanDebounce': Dyn(100)
	}
	mut clock := FakeClock{
		mtimes: map[string]i64{
			'a.service.js': 1000
		}
	}
	mut m := new_hot_reload_middleware_with_clock(opts, clock)
	m.track_file('a.service.js')
	m.started(Dyn(0))
	assert !m.need_scan

	// Новый сервис мог добавить файлы в граф (JS: debounce(watchProjectFiles, 2000)).
	m.service_started()
	assert m.need_scan

	m.poll(2000)
	assert m.need_scan // ещё не истёк scanDebounce

	m.poll(2100)
	assert !m.need_scan
}

fn test_hot_reload_scan_folders_finds_new_service_files() {
	dir := os.join_path(os.temp_dir(), 'vanadium_hot_reload_${os.getpid()}')
	make_dirs(dir) or {
		assert false
		return
	}
	defer {
		os.rmdir_all(dir) or {}
	}

	os.write_file(os.join_path(dir, 'a.service.js'), 'module.exports = {}') or {
		assert false
		return
	}

	mut clock := FakeClock{
		mtimes: map[string]i64{}
	}
	mut m := new_hot_reload_middleware_with_clock(none, clock)
	m.track_folder(dir)
	m.started(Dyn(0))

	// Первый опрос замечает файл, но дебаунс ещё не истёк.
	assert m.poll(1000).len == 0

	actions := m.poll(1600)
	assert actions.len == 1
	assert actions[0].load_services.len == 1
	assert actions[0].load_services[0].ends_with('a.service.js')

	// Файл уже предложен — второй раз не попадает.
	assert m.poll(3000).len == 0
}

fn test_hot_reload_mtime_of_real_file() {
	dir := os.join_path(os.temp_dir(), 'vanadium_hot_mtime_${os.getpid()}')
	make_dirs(dir) or {
		assert false
		return
	}
	defer {
		os.rmdir_all(dir) or {}
	}

	path := os.join_path(dir, 'x.js')
	os.write_file(path, 'x') or {
		assert false
		return
	}

	assert hot_reload_mtime(path) > 0
	assert hot_reload_mtime(os.join_path(dir, 'missing.js')) == -1
}
