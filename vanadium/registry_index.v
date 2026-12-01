module vanadium

// Порт `src/registry/index.js` из MoleculerJS v0.15.2.
//
// В оригинале файл — чистый реэкспорт класса:
//
//   const Registry = require("./registry");
//   module.exports = Registry;
//
// В V реэкспорта нет: весь порт — один пакет `vanadium`, и `Registry` уже
// доступен из `registry_registry.v`. Поэтому файл, как и соседние index-файлы
// (`serializers_index.v`, `strategies_index.v`), даёт привычный набор функций
// по имени: список известных типов, каноническое имя, проверку экземпляра,
// фабрику и `resolve` для значения из конфига.
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * `resolve` возвращает `!AnyValue` с указателем на `Registry`
//     (в JS — сам класс);
//   * ошибка неизвестного имени — `MoleculerError` с типом `INVALID_REGISTRY`
//     и текстом `Invalid registry type '<name>'.` (в JS `require("./registry")`
//     не бросает ничего: имя класса одно);
//   * `Registry` — единственный тип, поэтому `registry_names()` всегда
//     `['Registry']`; список нужен для единообразия с другими index-файлами.

// registry_names — известные имена типов реестра (по возрастанию).
pub fn registry_names() []string {
	return ['Registry']
}

// registry_canonical_name — каноническое имя по строке без учёта регистра;
// неизвестное имя → `none`.
pub fn registry_canonical_name(name string) ?string {
	if name.to_lower() == 'registry' {
		return 'Registry'
	}
	return none
}

// is_registry_instance — значение уже является реестром.
pub fn is_registry_instance(v Dyn) bool {
	return v is Registry
}

// invalid_registry_error — ошибка неизвестного имени типа реестра.
fn invalid_registry_error(name string) MoleculerError {
	return moleculer_error("Invalid registry type '${name}'.", 500, 'INVALID_REGISTRY', {
		'type': Dyn(name)
	})
}

// new_registry_by_name — фабрика реестра по имени типа.
//
// В JS конструктор один, поэтому имя проверяется, но ни на что не влияет.
pub fn new_registry_by_name(name string, broker RegistryBroker) !AnyValue {
	if registry_canonical_name(name) == none {
		return IError(invalid_registry_error(name))
	}
	registry := new_registry(broker)!
	return any_value(registry.as_dyn())
}

// resolve_registry — порт `resolve(opt)`: экземпляр возвращается как есть,
// строка — имя типа, всё остальное — новый реестр с контрактом `broker`.
pub fn resolve_registry(opt Dyn, broker RegistryBroker) !AnyValue {
	if is_registry_instance(opt) {
		return any_value(opt)
	}
	if opt is string {
		return new_registry_by_name(opt as string, broker)
	}
	return new_registry_by_name('Registry', broker)
}
