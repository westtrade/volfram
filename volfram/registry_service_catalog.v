module volfram

// Порт `src/registry/service-catalog.js` из MoleculerJS v0.15.2.
//
// ServiceCatalog — все сервисы кластера: по (полное имя, узел) он отвечает,
// кто что объявил, а `list()` собирает снимок для INFO-пакета и для
// `$services.changed`.
//
// Отличия от оригинала, неизбежные в V:
//   * В JS класс держит `registry`, `broker`, `logger` и при удалении зовёт
//     `registry.actions/events.removeByService`. Здесь этих объектов нет,
//     поэтому каталог только хранит данные.
//   * `version` в JS — `string|number`, в `ServiceItem.version` — строка,
//     поэтому сравнение версий строковое (как в `ServiceItem.equals`).
//   * Ключи снимка `list()` оставлены в camelCase (`fullName`, `nodeID`),
//     чтобы INFO-пакет совпадал с JS-версией.
//   * В JS `remove` делает `services.splice(idx, 1)`; в V итерация с удалением
//     ненадёжна, поэтому список пересобирается (`kept`).
//   * `dependencies` из `getLocalNodeServices()` не переносится: их собирает
//     Service при регистрации (см. TODO(port)).
//   * Группы сервисов (`register`/`unregister`/`getGroupServices`/
//     `getServiceGroups`) — это `Map<string, Set<string>>` в JS; здесь две
//     обратные карты `map[string][]string` с сортировкой на выдаче.

// ServiceCatalogListOptions — флаги `list()` из JS. Значения по умолчанию
// повторяют JS: фильтры выключены (`skipInternal` в JS тоже opt-in).
pub struct ServiceCatalogListOptions {
pub mut:
	only_local     bool
	only_available bool
	skip_internal  bool
	with_actions   bool
	with_events    bool
	grouping       bool
}

// ServiceCatalog — каталог сервисов (`services: []` в JS).
pub struct ServiceCatalog {
pub mut:
	services []&ServiceItem
	// Группы: group → [fullName], и обратная: fullName → [group].
	groups         map[string][]string
	service_groups map[string][]string
}

// new_service_catalog — конструктор (в JS `new ServiceCatalog(registry)`).
pub fn new_service_catalog() &ServiceCatalog {
	return &ServiceCatalog{
		services:       []&ServiceItem{}
		groups:         map[string][]string{}
		service_groups: map[string][]string{}
	}
}

// add — регистрирует сервис узла и возвращает элемент каталога.
// В JS повторная регистрация того же (fullName, nodeID) тоже добавляет запись.
pub fn (mut c ServiceCatalog) add(node &Node, service map[string]Dyn, local bool) &ServiceItem {
	item := new_service_item(node, service, local)
	c.services << item
	return item
}

// count — число записей каталога (`services.length`).
pub fn (c &ServiceCatalog) count() int {
	return c.services.len
}

// has — есть ли сервис с таким полным именем на узле `node_id`.
pub fn (c &ServiceCatalog) has(full_name string, node_id ?string) bool {
	for svc in c.services {
		if svc.equals(full_name, node_id) {
			return true
		}
	}
	return false
}

// get — сервис по полному имени и (опционально) узлу (`get(fullName, nodeID)`).
pub fn (c &ServiceCatalog) get(full_name string, node_id ?string) ?&ServiceItem {
	for svc in c.services {
		if svc.equals(full_name, node_id) {
			return svc
		}
	}
	return none
}

// has_name_version — сервис по name+version (+узел) существует.
pub fn (c &ServiceCatalog) has_name_version(name string, version string, node_id ?string) bool {
	if _ := c.get_by_name_version(name, version, node_id) {
		return true
	}
	return false
}

// get_by_name_version — поиск по name+version; `node_id` не задан — первый
// подходящий сервис с любого узла.
pub fn (c &ServiceCatalog) get_by_name_version(name string, version string, node_id ?string) ?&ServiceItem {
	full_name := service_full_name_from(name, version)
	for svc in c.services {
		if svc.full_name != full_name || svc.name != name {
			continue
		}
		if id := node_id {
			if svc.node == unsafe { nil } || svc.node.id != id {
				continue
			}
		}
		return svc
	}
	return none
}

// get_services_by_name — все сервисы с именем `name` (опционально версии `version`).
pub fn (c &ServiceCatalog) get_services_by_name(name string, version ?string) []&ServiceItem {
	mut out := []&ServiceItem{}
	for svc in c.services {
		if svc.name != name {
			continue
		}
		if v := version {
			if svc.version != v {
				continue
			}
		}
		out << svc
	}
	return out
}

// get_all_services — все записи каталога.
pub fn (c &ServiceCatalog) get_all_services() []&ServiceItem {
	return c.services.clone()
}

// get_local_services — только сервисы локального узла (`onlyLocal`).
pub fn (c &ServiceCatalog) get_local_services() []&ServiceItem {
	mut out := []&ServiceItem{}
	for svc in c.services {
		if svc.local {
			out << svc
		}
	}
	return out
}

// remove — удаляет запись по (fullName, nodeID); true, если что-то удалено.
pub fn (mut c ServiceCatalog) remove(full_name string, node_id ?string) bool {
	mut kept := []&ServiceItem{}
	mut found := false
	for svc in c.services {
		if !found && svc.equals(full_name, node_id) {
			found = true
			c.remove_from_groups(svc.full_name)
			continue
		}
		kept << svc
	}
	if found {
		c.services = kept
	}
	return found
}

// remove_by_name_version — удаление по name+version (+узел).
pub fn (mut c ServiceCatalog) remove_by_name_version(name string, version string, node_id ?string) bool {
	if svc := c.get_by_name_version(name, version, node_id) {
		return c.remove(svc.full_name, node_id)
	}
	return false
}

// remove_all_by_node_id — снимает все сервисы узла (узел отключился).
// В JS возвращает `undefined`; здесь — число удалённых записей.
pub fn (mut c ServiceCatalog) remove_all_by_node_id(node_id string) int {
	mut kept := []&ServiceItem{}
	mut removed := 0
	for svc in c.services {
		if svc.node != unsafe { nil } && svc.node.id == node_id {
			removed++
			c.remove_from_groups(svc.full_name)
			continue
		}
		kept << svc
	}
	if removed > 0 {
		c.services = kept
	}
	return removed
}

// list — снимок сервисов (`list({ onlyLocal, onlyAvailable, skipInternal,
// withActions, withEvents, grouping })`).
pub fn (c &ServiceCatalog) list(opts ServiceCatalogListOptions) []map[string]Dyn {
	mut res := []map[string]Dyn{}
	mut index := map[string]int{}
	for svc in c.services {
		if opts.only_local && !svc.local {
			continue
		}
		if opts.only_available && (svc.node == unsafe { nil } || !svc.node.available) {
			continue
		}
		if opts.skip_internal && svc.name.starts_with('$') {
			continue
		}
		if opts.grouping {
			idx := index[svc.full_name] or { -1 }
			if idx >= 0 {
				mut existing := res[idx]
				service_catalog_merge(mut existing, svc, opts)
				res[idx] = existing
				continue
			}
			index[svc.full_name] = res.len
		}
		res << service_catalog_snapshot(svc, opts)
	}
	return res
}

// get_local_node_services — сервисы локального узла для INFO-пакета.
// В JS это отдельный метод: `local`/`available`/`nodeID` не выводятся,
// `$`-события остаются (комментарий оригинала: «Leave internal event handlers,
// because it can be used for internal events»), protected-действия — нет.
// `dependencies` не переносится: в ServiceItem такого поля нет (TODO(port)).
pub fn (c &ServiceCatalog) get_local_node_services() []map[string]Dyn {
	mut res := []map[string]Dyn{}
	for svc in c.services {
		if !svc.local {
			continue
		}
		mut item := map[string]Dyn{}
		item['name'] = Dyn(svc.name)
		item['version'] = svc.version_raw
		item['fullName'] = Dyn(svc.full_name)
		item['settings'] = svc.settings_raw
		item['metadata'] = Dyn(svc.metadata)
		// `dependencies` в JS отдаётся как есть (`service.dependencies`), а
		// ServiceItem порта их не собирает — значит `undefined`.
		item['dependencies'] = Dyn(Undef{})
		item['actions'] = Dyn(service_catalog_actions(svc))
		item['events'] = Dyn(service_catalog_all_events(svc))
		res << item
	}
	return res
}

// ── Группы сервисов ────────────────────────────────────────────────────────

// register — добавляет сервис в группу (идемпотентно).
pub fn (mut c ServiceCatalog) register(group string, full_name string) {
	mut members := c.groups[group] or { []string{} }
	if full_name !in members {
		members << full_name
		members.sort()
		c.groups[group] = members
	}
	mut groups := c.service_groups[full_name] or { []string{} }
	if group !in groups {
		groups << group
		groups.sort()
		c.service_groups[full_name] = groups
	}
}

// unregister — убирает сервис из группы.
pub fn (mut c ServiceCatalog) unregister(group string, full_name string) {
	if mut members := c.groups[group] {
		members = remove_from_array(members, full_name)
		if members.len == 0 {
			c.groups.delete(group)
		} else {
			c.groups[group] = members
		}
	}
	if mut groups := c.service_groups[full_name] {
		groups = remove_from_array(groups, group)
		if groups.len == 0 {
			c.service_groups.delete(full_name)
		} else {
			c.service_groups[full_name] = groups
		}
	}
}

// get_group_services — полные имена сервисов группы (пустой массив, если нет).
pub fn (c &ServiceCatalog) get_group_services(group string) []string {
	return c.groups[group] or { []string{} }
}

// get_service_groups — группы, в которых состоит сервис.
pub fn (c &ServiceCatalog) get_service_groups(full_name string) []string {
	return c.service_groups[full_name] or { []string{} }
}

// remove_from_groups — сервис удалён из каталога: чистим его группы.
fn (mut c ServiceCatalog) remove_from_groups(full_name string) {
	groups := c.service_groups[full_name] or { []string{} }
	for group in groups {
		if mut members := c.groups[group] {
			members = remove_from_array(members, full_name)
			if members.len == 0 {
				c.groups.delete(group)
			} else {
				c.groups[group] = members
			}
		}
	}
	c.service_groups.delete(full_name)
}

// ── Снимок одной записи ────────────────────────────────────────────────────

// service_catalog_snapshot — элемент `list()`: поля из JS плюс фильтрованные
// действия/события (protected-действия и `$`-события не выводятся).
fn service_catalog_snapshot(svc &ServiceItem, opts ServiceCatalogListOptions) map[string]Dyn {
	mut item := map[string]Dyn{}
	item['name'] = Dyn(svc.name)
	item['version'] = svc.version_raw
	item['fullName'] = Dyn(svc.full_name)
	item['settings'] = svc.settings_raw
	item['metadata'] = Dyn(svc.metadata)
	item['local'] = Dyn(svc.local)
	item['available'] = Dyn(svc.node != unsafe { nil } && svc.node.available)
	if svc.node != unsafe { nil } {
		if opts.grouping {
			mut nodes := []Dyn{}
			nodes << Dyn(svc.node.id)
			item['nodes'] = Dyn(nodes)
		} else {
			item['nodeID'] = Dyn(svc.node.id)
		}
	}
	if opts.with_actions {
		item['actions'] = Dyn(service_catalog_actions(svc))
	}
	if opts.with_events {
		item['events'] = Dyn(service_catalog_events(svc))
	}
	return item
}

// service_catalog_actions — действия сервиса без служебных полей и без
// `protected` (в JS `_.omit(action, ['handler','remoteHandler','service'])`).
fn service_catalog_actions(svc &ServiceItem) map[string]Dyn {
	mut actions := map[string]Dyn{}
	for name, raw in svc.actions {
		schema := as_map(raw)
		if as_bool(schema['protected']) {
			continue
		}
		actions[name] = Dyn(service_catalog_public_schema(schema))
	}
	return actions
}

// service_catalog_events — события для `list()`: `$`-события пропускаются
// (в JS — безусловно, независимо от `skipInternal`).
fn service_catalog_events(svc &ServiceItem) map[string]Dyn {
	mut events := map[string]Dyn{}
	for name, raw in svc.events {
		if name.starts_with('$') {
			continue
		}
		events[name] = Dyn(service_catalog_public_schema(as_map(raw)))
	}
	return events
}

// service_catalog_all_events — события без фильтра `$` (INFO-пакет).
fn service_catalog_all_events(svc &ServiceItem) map[string]Dyn {
	mut events := map[string]Dyn{}
	for name, raw in svc.events {
		events[name] = Dyn(service_catalog_public_schema(as_map(raw)))
	}
	return events
}

// service_catalog_public_schema — копия схемы без несериализуемых полей.
fn service_catalog_public_schema(schema map[string]Dyn) map[string]Dyn {
	mut out := map[string]Dyn{}
	for key, value in schema {
		if key in ['handler', 'remoteHandler', 'service'] {
			continue
		}
		out[key] = value
	}
	return out
}

// service_catalog_merge — склейка записей с одинаковым fullName при
// `grouping: true`: узлы собираются в `nodes`, доступность — логическое ИЛИ,
// действия/события мержатся «первый побеждает» (как `Object.assign` в JS).
fn service_catalog_merge(mut existing map[string]Dyn, svc &ServiceItem, opts ServiceCatalogListOptions) {
	mut nodes := as_array(existing['nodes'] or { Dyn(0) })
	if svc.node != unsafe { nil } {
		node_id := svc.node.id
		mut present := false
		for n in nodes {
			if as_string(n) == node_id {
				present = true
				break
			}
		}
		if !present {
			nodes << Dyn(node_id)
		}
	}
	existing['nodes'] = Dyn(nodes)
	existing.delete('nodeID')

	if opts.with_actions {
		mut merged := as_map(existing['actions'] or { Dyn(0) })
		fresh := service_catalog_actions(svc)
		for name, schema in fresh {
			if name !in merged {
				merged[name] = schema
			}
		}
		existing['actions'] = Dyn(merged)
	}
	if opts.with_events {
		mut merged := as_map(existing['events'] or { Dyn(0) })
		fresh := service_catalog_events(svc)
		for name, schema in fresh {
			if name !in merged {
				merged[name] = schema
			}
		}
		existing['events'] = Dyn(merged)
	}
}
