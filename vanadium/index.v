module vanadium

// ═══════════════════════════════════════════════════════════════════════════
// Порт `index.js` / `index.mjs` / `index.d.ts` из MoleculerJS v0.15.2.
//
// В JS `index.js` — это агрегатор: он ничего не реализует, а только
// реэкспортирует символы из `src/*`. В V модуль `vanadium` сам является
// таким агрегатором (все публичные символы пакета доступны по имени), а
// языкового механизма «реэкспорта» нет. Поэтому здесь зафиксирована
// ТАБЛИЦА СООТВЕТСТВИЯ: какое JS-имя из `index.js` чем представлено в V
// и в каком состоянии порт.
//
// Это же — контракт полноты публичного API: тест `index_test.v` падает,
// если имя из `index.js` потерялось или если группа реестра опустела.
//
// Отличия от JS:
//  * `MOLECULER_VERSION` / `PROTOCOL_VERSION` / `INTERNAL_MIDDLEWARES` —
//    константы `broker_*` из `service_broker.v` (в JS объявлены там же).
//  * `CIRCUIT_CLOSE` и т.д. — значения `enum CircuitState` из `constants.v`.
//  * `Cachers` и `MetricTypes` в JS — классы-реестры; в V это структуры
//    `CacherRegistry` / `MetricTypes` с методом `names()`, а одноимённые
//    функции ниже дают тот же список имён без создания объекта.
//  * `types/extends.d.ts` не переносится: это глобальные расширения
//    прототипов JS (`Promise.delay`, `PromiseConstructor.mapSeries`,
//    `NodeJS.Process.getActiveResourcesInfo`), аналога в V нет.
// ═══════════════════════════════════════════════════════════════════════════

// Состояние порта отдельного экспорта.
pub enum IndexStatus {
	full     // реализовано и покрыто тестами
	partial  // реализовано частично (есть TODO(port))
	stub     // объявлено, но реализации нет
}

// Одна строка таблицы соответствия: имя из `index.js` → символ в V.
pub struct IndexExport {
pub:
	js_name  string      // имя экспорта в `index.js`
	v_symbol string      // имя символа в пакете `vanadium`
	kind     string      // 'type' | 'function' | 'const' | 'group'
	status   IndexStatus
	verify   bool        // true, если группа проверяема через index_group_symbols
	note     string      // что именно осталось не перенесённым
}

// Публичный API MoleculerJS в том порядке, в каком он перечислен в
// `references/moleculer/index.js`, с указанием V-представления.
pub fn index_exports() []IndexExport {
	mut out := []IndexExport{cap: 32}
	out << IndexExport{'ServiceBroker', 'ServiceBroker', 'type', .full, false, ''}
	out << IndexExport{'Loggers', 'logger_names', 'group', .full, true, ''}
	out << IndexExport{'Service', 'Service', 'type', .full, false, ''}
	out << IndexExport{'Context', 'Context', 'type', .full, false, ''}
	out << IndexExport{'Cachers', 'cacher_names', 'group', .full, true, ''}
	out << IndexExport{'Transporters', 'transporter_names', 'group', .partial, true,
		'внешние клиенты (nats/mqtt/redis/amqp/kafka) — интерфейсы без реальных драйверов'}
	out << IndexExport{'Serializers', 'serializer_names', 'group', .full, true, ''}
	out << IndexExport{'Strategies', 'strategy_names', 'group', .full, true, ''}
	out << IndexExport{'Validators', 'validator_names', 'group', .partial, true,
		'FastestValidator: без custom/date/email/url/uuid/regexp и локализации'}
	out << IndexExport{'TracerExporters', 'exporter_names', 'group', .partial, true,
		'сетевые экспортёры копят запросы вместо отправки (нет fetch)'}
	out << IndexExport{'MetricTypes', 'metric_type_names', 'group', .full, true, ''}
	out << IndexExport{'MetricReporters', 'reporter_names', 'group', .partial, true,
		'сетевые репортёры копят запросы вместо отправки'}
	out << IndexExport{'METRIC', 'metric_constants', 'group', .full, false,
		'146 констант в metrics_constants.v; единого списка имён в JS-порте нет'}
	out << IndexExport{'Transit', 'Transit', 'type', .full, false, ''}
	out << IndexExport{'Registry', 'Registry', 'type', .full, false, ''}
	out << IndexExport{'Discoverers', 'discoverer_names', 'group', .partial, true,
		'local/redis/etcd3 — клиенты подменены интерфейсами'}
	out << IndexExport{'Middlewares', 'builtin_middleware_names', 'group', .full, true, ''}
	out << IndexExport{'Errors', 'moleculer_error', 'function', .full, false,
		'класс один — MoleculerError; конструкторы — отдельные функции'}
	out << IndexExport{'Runner', 'MoleculerRunner', 'type', .partial, false,
		'нет исполнения .js-конфигурации, cluster-воркеров и --repl'}
	out << IndexExport{'Utils', 'match', 'group', .full, false,
		'набор функций в utils.v/lodash.v; в JS это объект'}
	out << IndexExport{'CIRCUIT_CLOSE', 'CircuitState.close', 'const', .full, false, ''}
	out << IndexExport{'CIRCUIT_HALF_OPEN', 'CircuitState.half_open', 'const', .full, false, ''}
	out << IndexExport{'CIRCUIT_HALF_OPEN_WAIT', 'CircuitState.half_open_wait', 'const', .full, false, ''}
	out << IndexExport{'CIRCUIT_OPEN', 'CircuitState.open', 'const', .full, false, ''}
	out << IndexExport{'MOLECULER_VERSION', 'broker_moleculer_version', 'const', .full, false, ''}
	out << IndexExport{'PROTOCOL_VERSION', 'broker_protocol_version', 'const', .full, false, ''}
	out << IndexExport{'INTERNAL_MIDDLEWARES', 'broker_internal_middlewares', 'const', .full, false, ''}
	return out
}

// Имена, которые `index.js` экспортирует, — без подробностей.
pub fn index_export_names() []string {
	mut out := []string{cap: 32}
	for e in index_exports() {
		out << e.js_name
	}
	return out
}

// Строка таблицы по JS-имени.
pub fn index_export_of(js_name string) ?IndexExport {
	for e in index_exports() {
		if e.js_name == js_name {
			return e
		}
	}
	return none
}

// Экспорты, которые ещё не полные (partial + stub).
pub fn index_incomplete_exports() []IndexExport {
	mut out := []IndexExport{cap: 8}
	for e in index_exports() {
		if e.status != .full {
			out << e
		}
	}
	return out
}

// Сводка: сколько экспортов полных, частичных и заглушек.
pub fn index_summary() string {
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
	return 'index.js: ${full + partial + stub} экспортов — ${full} полных, ${partial} частичных, ${stub} заглушек'
}

// Имена из группы-реестра по имени символа в таблице. Пустой список —
// либо символ не группа, либо группа пуста (это ловит `index_test.v`).
pub fn index_group_symbols(v_symbol string) []string {
	match v_symbol {
		'logger_names' { return logger_names() }
		'cacher_names' { return cacher_names() }
		'transporter_names' { return transporter_names() }
		'serializer_names' { return serializer_names() }
		'strategy_names' { return strategy_names() }
		'validator_names' { return validator_names() }
		'exporter_names' { return exporter_names() }
		'metric_type_names' { return metric_types_group_names() }
		'reporter_names' { return reporter_names() }
		'discoverer_names' { return discoverer_names() }
		'builtin_middleware_names' { return builtin_middleware_names() }
		else { return []string{} }
	}
}

// Имена кешеров — как `Object.keys(Cachers)` в JS.
pub fn cacher_names() []string {
	r := new_cacher_registry()
	return r.names()
}

// Имена типов метрик — как `Object.keys(MetricTypes)` в JS.
//
// Имя функции отличается от константы `metric_type_names` из
// `metrics_constants.v` (там список строк JS-типов): в C одинаковые имена
// функции и переменной конфликтуют (`redeclared as different kind of symbol`).
pub fn metric_types_group_names() []string {
	t := new_metric_types()
	return t.names()
}

// Версия фреймворка в том же виде, что `MOLECULER_VERSION` в JS.
pub fn moleculer_version() string {
	return broker_moleculer_version
}

// Версия протокола в том же виде, что `PROTOCOL_VERSION` в JS.
pub fn protocol_version_str() string {
	return broker_protocol_version
}

// Список внутренних middleware в том же виде, что `INTERNAL_MIDDLEWARES`.
pub fn internal_middlewares() []string {
	return broker_internal_middlewares
}
