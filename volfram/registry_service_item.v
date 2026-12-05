module volfram

// Порт `src/registry/service-item.js` из MoleculerJS v0.15.2.
//
// ServiceItem — сервис одного узла в каталоге сервисов: имя, версия, настройки,
// метаданные и зарегистрированные действия/события.
//
// Отличия от оригинала, неизбежные в V:
//   * «Сырая» схема сервиса в JS — объект; здесь `map[string]Dyn` с ключами
//     `name`, `fullName`, `version`, `settings`, `metadata` (как их отдаёт
//     Service.toJSON / INFO-пакет).
//   * `metadata` в JS по умолчанию `{}`; здесь пустая карта — то же самое.
//   * `actions`/`events` — `map[string]Dyn`: ключ — имя действия/события,
//     значение — схема (в JS `this.actions[name] = action`).
//   * Добавлен хелпер `service_full_name_from`: в JS `fullName` вычисляет Service
//     (`version ? version + "." + name : name`); если в схеме `fullName` нет,
//     конструктор склеивает его так же.

// ServiceItem — сервис, зарегистрированный на узле.
pub struct ServiceItem {
pub mut:
	node      &Node = unsafe { nil }
	name      string
	full_name string // JS `fullName`: 'v2.users' либо 'users'
	version   string
	settings  map[string]Dyn
	metadata  map[string]Dyn
	local     bool
	actions   map[string]Dyn
	events    map[string]Dyn
	// version_raw / settings_raw — исходные значения полей.
	// В JS `ServiceItem.version = service.version` и `settings = service.settings`
	// без приведения: версия бывает числом (`{version: 2}` → `2`), а настройки —
	// `undefined`, если сервис их не задал. `version string` и пустая карта
	// такое не выражают, а `list()`/`getLocalNodeServices()` отдают поля как есть.
	version_raw  Dyn
	settings_raw Dyn
}

// new_service_item — конструктор ServiceItem(node, service, local).
pub fn new_service_item(node &Node, service map[string]Dyn, local bool) &ServiceItem {
	mut item := &ServiceItem{
		node:         node
		name:         str_field(service, 'name')
		full_name:    str_field(service, 'fullName')
		version:      str_field(service, 'version')
		settings:     map_field(service, 'settings')
		metadata:     map_field(service, 'metadata')
		local:        local
		actions:      map[string]Dyn{}
		events:       map[string]Dyn{}
		version_raw:  service['version'] or { Dyn(Undef{}) }
		settings_raw: service['settings'] or { Dyn(Undef{}) }
	}
	// В JS `fullName` всегда заполняет Service; при сборке из INFO-пакета
	// (или в тестах) поля может не быть — тогда повторяем правило Service.
	if item.full_name == '' {
		item.full_name = service_full_name_from(item.name, item.version)
	}

	// В JS `ServiceItem` получает действия/события через `addAction`/`addEvent`
	// из экземпляра `Service`, у которого `actions`/`events` уже заполнены.
	// В V `ServiceItem` — единственный носитель схемы, поэтому переносим их из
	// карты сервиса сразу здесь: `registry.registerLocalService` читает
	// `svc.actions`/`svc.events`.
	for key, raw in map_field(service, 'actions') {
		if raw is map[string]Dyn {
			// Явная поверхностная копия: `clone()` алиасит данные исходной карты.
			mut action := map[string]Dyn{}
			for k, v in raw {
				action[k] = v
			}
			if 'name' !in action {
				action['name'] = Dyn(key)
			}
			item.actions[key] = Dyn(action)
		}
	}
	for key, raw in map_field(service, 'events') {
		if raw is map[string]Dyn {
			mut event := map[string]Dyn{}
			for k, v in raw {
				event[k] = v
			}
			if 'name' !in event {
				event['name'] = Dyn(key)
			}
			item.events[key] = Dyn(event)
		}
	}
	return item
}

// service_full_name_from — правило Service: версия и имя через точку.
// Имя с суффиксом `_from`, потому что `service_full_name` уже занято в context.v.
pub fn service_full_name_from(name string, version string) string {
	if version == '' {
		return name
	}
	return '${version}.${name}'
}

// equals — совпадает ли сервис по полному имени и (опционально) по узлу.
// В JS: `fullName == fullName && (nodeID == null || node.id == nodeID)`.
pub fn (s &ServiceItem) equals(full_name string, node_id ?string) bool {
	if s.full_name != full_name {
		return false
	}
	if id := node_id {
		if s.node == unsafe { nil } {
			return false
		}
		return s.node.id == id
	}
	return true
}

// update — обновляет свойства сервиса из новой схемы.
pub fn (mut s ServiceItem) update(svc map[string]Dyn) {
	s.full_name = str_field(svc, 'fullName')
	if s.full_name == '' {
		s.full_name = service_full_name_from(str_field(svc, 'name'), str_field(svc, 'version'))
	}
	s.version = str_field(svc, 'version')
	s.settings = map_field(svc, 'settings')
	s.metadata = map_field(svc, 'metadata')
	s.version_raw = svc['version'] or { Dyn(Undef{}) }
	s.settings_raw = svc['settings'] or { Dyn(Undef{}) }
}

// add_action — регистрирует действие по его имени.
pub fn (mut s ServiceItem) add_action(action map[string]Dyn) {
	s.actions[str_field(action, 'name')] = action
}

// add_event — регистрирует событие по его имени.
pub fn (mut s ServiceItem) add_event(event map[string]Dyn) {
	s.events[str_field(event, 'name')] = event
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &ServiceItem) str() string {
	return 'ServiceItem'
}
