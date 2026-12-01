module vanadium

// Порт `src/middlewares/hot-reload.js` из MoleculerJS v0.15.2.
//
// Оригинал — middleware, который следит за файлами проекта через `fs.watch`,
// строит граф зависимостей сервисов по `require.cache` и после 500 мс тишины
// перезагружает сервисы (или перезапускает брокер, если изменился конфиг или
// общий модуль). В V 0.5.2 нет `fs.watch`, `require.cache` и таймеров, поэтому
// перенесена сама логика, а не механизм:
//
//   * набор отслеживаемых файлов (`files`) с ролями: `services`,
//     `all_services`, `broker_restart`, `others` — как `WatchItem` в JS;
//   * `poll(now_ms)` опрашивает mtime файлов (`os.stat().mtime`, через
//     подменяемые `clock`) и, когда после последнего изменения прошло
//     `debounce` мс, возвращает одно агрегированное действие
//     `HotReloadAction` (в JS действие исполнялось прямо в колбэке);
//   * разрешение зависимостей сервиса — `track_service(name, filename, deps)`:
//     файл сервиса перезагружает сервис, файл-зависимость без собственных
//     сервисов требует перезапуска брокера (как `brokerRestart` для
//     не-сервисных модулей с `parents` в JS);
//   * вместо `recursive-watch` каталоги опрашиваются в `poll`:
//     `scan_folders()` находит новые `*.service.js`/`*.service.ts`;
//   * `setTimeout(debounce)` заменён на сравнение `now_ms` (вызывающий даёт
//     время), поэтому тесты детерминированы.
//
// TODO(port): подключить `poll()` к тикеру брокера (`time.channel()`/`select`),
// когда появится `ServiceBroker`; `clearRequireCache` не нужен — в V нет
// require-кеша, вместо него действие отдаёт список файлов `files`;
// `hotReload.modules` (исключения для node_modules) не перенесён — в V нет
// node_modules.
//
// Отличия: `os.last_modification_time` в V 0.5.2 отсутствует, используется
// `os.stat(path).mtime` (секунды → миллисекунды).

import os

// hot_reload_name — имя middleware (JS: `name: "HotReload"`).
pub const hot_reload_name = 'HotReload'

// HotReloadClock — источник mtime файла в миллисекундах; -1 — файла нет.
// В JS часы и mtime не подменяются; в V интерфейс с одним методом нужен, чтобы
// тесты были детерминированными (поле-функция и функция, принимающая функцию,
// в V 0.5.2 дают битый C).
pub interface HotReloadClock {
	mtime(path string) i64
}

// HotReloadFsClock — часы по умолчанию: `os.stat` (JS: `fs.watch`).
pub struct HotReloadFsClock {}

// mtime — mtime файла через файловую систему.
pub fn (c HotReloadFsClock) mtime(path string) i64 {
	return hot_reload_mtime(path)
}

// hot_reload_mtime — mtime файла в миллисекундах или -1, если файла нет.
// В JS используется `fs.watch`; здесь — `os.stat`, у которого mtime в секундах.
pub fn hot_reload_mtime(path string) i64 {
	if !os.exists(path) {
		return -1
	}
	st := os.stat(path) or { return -1 }
	return st.mtime * 1000
}

// HotReloadFile — отслеживаемый файл (JS: элемент `projectFiles` / `WatchItem`).
pub struct HotReloadFile {
pub mut:
	path           string
	services       []string // полные имена сервисов, которые надо перезагрузить
	all_services   bool     // перезагрузить все сервисы
	broker_restart bool     // перезапустить брокер
	others         []string // зависимые файлы (JS: `others`)
	mtime          i64      // последний известный mtime, мс
	seen           bool     // mtime уже зафиксирован (первый poll не считается изменением)
	changed        bool     // изменение ждёт дебаунса
	last_change    i64      // мс, когда изменение замечено
}

// HotReloadAction — что делать после пачки изменений.
// В JS эти действия выполнялись в колбэке `fs.watch`; здесь их исполняет
// вызывающий (runner/брокер).
pub struct HotReloadAction {
pub mut:
	restart_broker      bool
	reload_all_services bool
	services            []string // имена сервисов на перезагрузку
	files               []string // изменённые файлы и их зависимости
	load_services       []string // новые файлы сервисов из отслеживаемых каталогов
}

// is_empty — действие не содержит работы.
pub fn (a HotReloadAction) is_empty() bool {
	return !a.restart_broker && !a.reload_all_services && a.services.len == 0
		&& a.files.len == 0 && a.load_services.len == 0
}

// str — краткое описание действия (для логов и тестов).
pub fn (a HotReloadAction) str() string {
	mut parts := []string{}
	if a.restart_broker {
		parts << 'restart_broker'
	}
	if a.reload_all_services {
		parts << 'reload_all_services'
	}
	if a.services.len > 0 {
		parts << 'services=${a.services.len}'
	}
	if a.files.len > 0 {
		parts << 'files=${a.files.len}'
	}
	if a.load_services.len > 0 {
		parts << 'load=${a.load_services.len}'
	}
	return 'HotReloadAction<${parts.join(',')}>'
}

// HotReloadMiddleware — состояние hot-reload middleware.
@[heap]
pub struct HotReloadMiddleware {
pub mut:
	name          string = hot_reload_name
	enabled       bool = true
	running       bool
	debounce      i64 = 500
	scan_debounce i64 = 2000
	files         map[string]HotReloadFile
	extra_files   map[string]Dyn
	folders       []string
	loaded        map[string]bool
	reloads       int
	clock         ?HotReloadClock
mut:
	last_scan       i64
	need_scan       bool
	pending_load    []string
	pending_load_at i64
}

// new_hot_reload_middleware — конструктор `HotReloadMiddleware(broker)`.
// `opts` — это `broker.options.hotReload`: задаёт `debounce`, `scanDebounce`,
// `folders`, `extraFiles` и `enabled`. В JS сам middleware создаётся только
// когда `hotReload` включён (`if (!this.broker.options.hotReload) return;` в
// `started`), поэтому здесь он включён по умолчанию, а `opts['enabled'] =
// false` воспроизводит выключенный hot-reload.
pub fn new_hot_reload_middleware(opts ?map[string]Dyn) &HotReloadMiddleware {
	return hot_reload_build(opts, none)
}

// new_hot_reload_middleware_with_clock — то же с подменяемым источником mtime
// (детерминированные тесты; в JS часы и system mtime не подменяются).
pub fn new_hot_reload_middleware_with_clock(opts ?map[string]Dyn, clock HotReloadClock) &HotReloadMiddleware {
	return hot_reload_build(opts, clock)
}

fn hot_reload_build(opts ?map[string]Dyn, clock ?HotReloadClock) &HotReloadMiddleware {
	mut m := &HotReloadMiddleware{
		enabled:     true
		debounce:    500
		scan_debounce: 2000
		files:       map[string]HotReloadFile{}
		extra_files: map[string]Dyn{}
		folders:     []string{}
		loaded:      map[string]bool{}
		clock:       clock
		last_scan:   -1
	}
	if o := opts {
		if v := o['enabled'] {
			if v is bool {
				m.enabled = v
			}
		}
		if v := o['debounce'] {
			m.debounce = hot_reload_i64(v, 500)
		}
		if v := o['scanDebounce'] {
			m.scan_debounce = hot_reload_i64(v, 2000)
		}
		if v := o['folders'] {
			m.folders = hot_reload_strings(v)
		}
		if v := o['extraFiles'] {
			if v is map[string]Dyn {
				for fname, restart_type in v {
					m.track_extra_file(fname, restart_type)
				}
			}
		}
	}
	return m
}

fn hot_reload_i64(v Dyn, def i64) i64 {
	if v is int {
		return i64(v)
	}
	if v is i64 {
		return v
	}
	if v is f64 {
		return i64(v)
	}
	return def
}

fn hot_reload_strings(v Dyn) []string {
	mut out := []string{}
	if v is string {
		out << v
	} else if v is []string {
		out << v
	} else if v is []Dyn {
		for x in v {
			if x is string {
				out << x
			}
		}
	}
	return out
}

fn hot_reload_push_uniq(mut arr []string, value string) {
	if value !in arr {
		arr << value
	}
}

// ---- отслеживание файлов ----

// track_file — начать отслеживать файл (создать пустой `WatchItem`).
pub fn (mut s HotReloadMiddleware) track_file(path string) {
	if path in s.files {
		return
	}
	s.files[path] = HotReloadFile{
		path: path
	}
}

// file_item — копия записи об отслеживаемом файле (`none`, если не отслеживается).
pub fn (s &HotReloadMiddleware) file_item(path string) ?HotReloadFile {
	if path in s.files {
		return s.files[path]
	}
	return none
}

// tracked_files — отслеживаемые файлы в стабильном (отсортированном) порядке.
pub fn (s &HotReloadMiddleware) tracked_files() []string {
	mut paths := s.files.keys()
	paths.sort()
	return paths
}

// is_watched — файл отслеживается.
pub fn (s &HotReloadMiddleware) is_watched(path string) bool {
	return path in s.files
}

// is_service_file — файл является файлом сервиса (у него есть `services`).
fn (s &HotReloadMiddleware) is_service_file(path string) bool {
	item := s.files[path] or { return false }
	return item.services.len > 0
}

// track_service — зарегистрировать сервис и его зависимости.
// JS: обход `require.cache` от файла сервиса; здесь граф задаётся явно.
// Файл-зависимость, не являющийся файлом сервиса, требует перезапуска
// брокера — как `brokerRestart` для не-сервисных модулей с `parents` в JS.
pub fn (mut s HotReloadMiddleware) track_service(name string, filename string, deps []string) {
	mut item := s.files[filename] or { HotReloadFile{ path: filename } }
	hot_reload_push_uniq(mut item.services, name)
	for dep in deps {
		hot_reload_push_uniq(mut item.others, dep)
	}
	s.files[filename] = item

	for dep in deps {
		mut dep_item := s.files[dep] or { HotReloadFile{ path: dep } }
		hot_reload_push_uniq(mut dep_item.others, filename)
		if !s.is_service_file(dep) {
			dep_item.broker_restart = true
		}
		s.files[dep] = dep_item
	}
}

// track_config — файл конфигурации: изменение перезапускает брокер.
pub fn (mut s HotReloadMiddleware) track_config(filename string) {
	mut item := s.files[filename] or { HotReloadFile{ path: filename } }
	item.broker_restart = true
	s.files[filename] = item
}

// track_extra_file — `hotReload.extraFiles` из JS:
// `"broker"` → перезапуск брокера, `"allServices"` → все сервисы,
// строка → один сервис, массив строк → несколько сервисов.
pub fn (mut s HotReloadMiddleware) track_extra_file(filename string, restart_type Dyn) {
	s.extra_files[filename] = restart_type
	if restart_type is string {
		if restart_type == 'broker' {
			s.track_config(filename)
		} else if restart_type == 'allServices' {
			mut item := s.files[filename] or { HotReloadFile{ path: filename } }
			item.all_services = true
			s.files[filename] = item
		} else {
			mut item := s.files[filename] or { HotReloadFile{ path: filename } }
			hot_reload_push_uniq(mut item.services, restart_type)
			s.files[filename] = item
		}
	} else if restart_type is []Dyn {
		mut item := s.files[filename] or { HotReloadFile{ path: filename } }
		for v in restart_type {
			if v is string {
				hot_reload_push_uniq(mut item.services, v)
			}
		}
		s.files[filename] = item
	}
}

// track_folder — отслеживать каталог с файлами сервисов (JS: `runner.folders`).
pub fn (mut s HotReloadMiddleware) track_folder(folder string) {
	if folder !in s.folders {
		s.folders << folder
	}
}

// mark_loaded — файл сервиса уже загружен (не предлагать его в `load_services`).
pub fn (mut s HotReloadMiddleware) mark_loaded(path string) {
	s.loaded[path] = true
}

// ---- хуки жизненного цикла ----

// started — `started(broker)` из JS: запустить наблюдение и зафиксировать
// текущие mtime (иначе первое же изменение «старого» файла считалось бы новым).
pub fn (mut s HotReloadMiddleware) started(broker Dyn) {
	_ = broker
	if !s.enabled {
		return
	}
	s.running = true
	s.rescan()
}

// service_started — `serviceStarted()`: новый сервис мог добавить файлы в граф,
// нужен отложенный rescan (в JS — `debounce(watchProjectFiles, 2000)`).
pub fn (mut s HotReloadMiddleware) service_started() {
	if s.running {
		s.need_scan = true
		s.last_scan = -1
	}
}

// stopped — `stopped()`: прекратить наблюдение (в JS закрывает folder watchers).
pub fn (mut s HotReloadMiddleware) stopped() {
	s.running = false
	s.need_scan = false
}

// rescan — перечитать набор файлов: удалить исчезнувшие, зафиксировать mtime
// у новых (JS: `watchProjectFiles` + `fs.existsSync`).
pub fn (mut s HotReloadMiddleware) rescan() {
	mut paths := s.files.keys()
	paths.sort()
	for path in paths {
		mtime := s.mtime(path)
		mut item := s.files[path] or { continue }
		if mtime < 0 {
			s.files.delete(path)
			continue
		}
		if !item.seen {
			item.seen = true
			item.mtime = mtime
			s.files[path] = item
		}
	}
}

// ---- опрос ----

// poll — «тик» наблюдения: сравнить mtime, выдержать дебаунс и вернуть
// действие (пустой массив — делать нечего). В JS это делал `fs.watch`.
pub fn (mut s HotReloadMiddleware) poll(now_ms i64) []HotReloadAction {
	mut actions := []HotReloadAction{}
	if !s.enabled || !s.running {
		return actions
	}

	// Отложенный rescan после `service_started()`.
	if s.need_scan {
		if s.last_scan < 0 {
			s.last_scan = now_ms
		} else if now_ms - s.last_scan >= s.scan_debounce {
			s.rescan()
			s.last_scan = now_ms
			s.need_scan = false
		}
	}

	// Новые файлы сервисов в отслеживаемых каталогах.
	s.scan_folders(now_ms)

	mut changed := []string{}
	for path in s.tracked_files() {
		mtime := s.mtime(path)
		mut item := s.files[path] or { continue }
		if !item.seen {
			item.seen = true
			item.mtime = mtime
			s.files[path] = item
			continue
		}
		if mtime != item.mtime {
			item.mtime = mtime
			item.changed = true
			item.last_change = now_ms
			s.files[path] = item
		}
		if item.changed {
			changed << path
		}
	}

	if changed.len == 0 && s.pending_load.len == 0 {
		return actions
	}

	// Дебаунс: ждём тишины `debounce` мс после последнего изменения.
	mut latest := i64(0)
	for path in changed {
		item := s.files[path] or { continue }
		if item.last_change > latest {
			latest = item.last_change
		}
	}
	if s.pending_load_at > latest {
		latest = s.pending_load_at
	}
	if now_ms - latest < s.debounce {
		return actions
	}

	mut action := HotReloadAction{}
	for path in changed {
		item := s.files[path] or { continue }
		hot_reload_push_uniq(mut action.files, path)
		if item.broker_restart {
			action.restart_broker = true
		}
		if item.all_services {
			action.reload_all_services = true
		}
		for svc in item.services {
			hot_reload_push_uniq(mut action.services, svc)
		}
		for other in item.others {
			hot_reload_push_uniq(mut action.files, other)
		}
	}
	if s.pending_load.len > 0 {
		action.load_services = s.pending_load.clone()
	}

	// Сброс: изменения обработаны.
	for path in changed {
		mut item := s.files[path] or { continue }
		item.changed = false
		s.files[path] = item
	}
	s.pending_load = []string{}
	s.pending_load_at = 0
	s.reloads++
	actions << action
	return actions
}

// scan_folders — найти новые `*.service.js`/`*.service.ts` в отслеживаемых
// каталогах (JS: `recursive-watch` + `broker.loadService`).
fn (mut s HotReloadMiddleware) scan_folders(now_ms i64) {
	mut found := []string{}
	for folder in s.folders {
		entries := os.ls(folder) or { continue }
		for entry in entries {
			if !entry.ends_with('.service.js') && !entry.ends_with('.service.ts') {
				continue
			}
			full := os.join_path(folder, entry)
			if full in s.loaded || full in s.files || !os.exists(full) {
				continue
			}
			s.loaded[full] = true
			found << full
		}
	}
	if found.len > 0 {
		if s.pending_load.len == 0 {
			s.pending_load_at = now_ms
		}
		for f in found {
			s.pending_load << f
		}
	}
}

// mtime — mtime файла: подменённые часы либо `os.stat`.
fn (s &HotReloadMiddleware) mtime(path string) i64 {
	if c := s.clock {
		return c.mtime(path)
	}
	return hot_reload_mtime(path)
}

// is_moleculer_config — файл конфигурации Moleculer (JS: `isMoleculerConfig`).
pub fn is_moleculer_config(fname string) bool {
	return fname.ends_with('moleculer.config.js') || fname.ends_with('moleculer.config.ts')
		|| fname.ends_with('moleculer.config.json')
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &HotReloadMiddleware) str() string {
	return 'HotReloadMiddleware'
}
