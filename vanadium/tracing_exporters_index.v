module vanadium

// Порт `src/tracing/exporters/index.js` из MoleculerJS v0.15.2.
//
// В оригинале это реестр классов экспортёров трейсинга:
//
//   const Exporters = { Base, Console, Datadog, Event, Jaeger, Zipkin, NewRelic };
//   function resolve(opt) { ... }   // строка / {type, options} / экземпляр
//   function register(name, value) { ... }
//
// Порт:
//   * `exporter_names()` — известные имена в порядке литерала JS-объекта;
//   * `new_exporter_by_name(name, opts)` — фабрика по имени;
//   * `resolve_exporter(opt)` — порт `resolve`;
//   * `is_exporter_instance(v)` — аналог `isInheritedClass(opt, Exporters.Base)`.
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * наследования нет, поэтому «экземпляр базового класса» проверяется
//     перечислением конкретных структур (`is_exporter_instance`); `Base`
//     представлен структурой `BaseTraceExporter`;
//   * `DatadogSimple` в оригинале закомментирован и в реестр не входит —
//     здесь он так же НЕ входит в `exporter_names()`, но остаётся доступен
//     как отдельная структура (`new_datadog_simple_trace_exporter`);
//   * `resolve` возвращает `!AnyValue`, а не `!Dyn` (см. `result.v`);
//   * ошибка неизвестного имени — `MoleculerError` с типом
//     `INVALID_TRACE_EXPORTER` (в JS это `BrokerOptionsError`); тексты
//     сообщений дословно: `Invalid tracing exporter type '<name>'.`;
//   * `register(name, value)` не перенесён — в V нет глобального изменяемого
//     реестра (`__global` требует `-enable-globals`), см. TODO(port);
//   * все конструкторы экспортёров уже принимают `?map[string]Dyn`, поэтому
//     `opt.options` передаётся как есть (в JS — `new Class(opt.options)`).
//
// TODO(port): `register(name, value)` — пользовательские экспортёры по имени.
// Понадобится реестр внутри `ServiceBroker`.

// exporter_names — имена, известные `resolve_exporter`, в порядке JS-объекта.
pub fn exporter_names() []string {
	mut names := []string{}
	names << 'Base'
	names << 'Console'
	names << 'Datadog'
	names << 'Event'
	names << 'Jaeger'
	names << 'Zipkin'
	names << 'NewRelic'
	return names
}

// exporter_canonical_name — каноническое имя по имени без учёта регистра
// (порт `getByName`).
fn exporter_canonical_name(name string) ?string {
	match name.to_lower() {
		'base' { return 'Base' }
		'console' { return 'Console' }
		'datadog' { return 'Datadog' }
		'event' { return 'Event' }
		'jaeger' { return 'Jaeger' }
		'zipkin' { return 'Zipkin' }
		'newrelic' { return 'NewRelic' }
		else { return none }
	}
}

// is_exporter_instance — значение уже является экспортёром трейсинга
// (порт `isObject(opt) && isInheritedClass(opt, Exporters.Base)`).
pub fn is_exporter_instance(v Dyn) bool {
	return v is BaseTraceExporter || v is ConsoleTraceExporter || v is DatadogTraceExporter
		|| v is DatadogSimpleTraceExporter || v is EventTraceExporter
		|| v is JaegerTraceExporter || v is ZipkinTraceExporter || v is NewRelicTraceExporter
}

// invalid_exporter_error — `Invalid tracing exporter type '<name>'.`
fn invalid_exporter_error(name string) MoleculerError {
	return moleculer_error("Invalid tracing exporter type '${name}'.", 500, 'INVALID_TRACE_EXPORTER', {
		'type': Dyn(name)
	})
}

// new_exporter_by_name — создать экспортёр по имени
// (`new Exporters[n](opts)`).
//
// Имя сравнивается без учёта регистра, как в JS. Неизвестное имя — ошибка
// `INVALID_TRACE_EXPORTER`. `opts` — карта `opt.options` из конфига брокера.
pub fn new_exporter_by_name(name string, opts ?map[string]Dyn) !AnyValue {
	mut options := map[string]Dyn{}
	if o := opts {
		options = o.clone()
	}

	canonical := exporter_canonical_name(name) or {
		return IError(invalid_exporter_error(name))
	}

	match canonical {
		'Base' {
			return any_value(Dyn(new_base_trace_exporter(options)))
		}
		'Console' {
			return any_value(Dyn(new_console_trace_exporter(options)))
		}
		'Datadog' {
			return any_value(Dyn(new_datadog_trace_exporter(options)))
		}
		'Event' {
			return any_value(Dyn(new_event_trace_exporter(options)))
		}
		'Jaeger' {
			return any_value(Dyn(new_jaeger_trace_exporter(options)))
		}
		'Zipkin' {
			return any_value(Dyn(new_zipkin_trace_exporter(options)))
		}
		'NewRelic' {
			return any_value(Dyn(new_newrelic_trace_exporter(options)))
		}
		else {
			return IError(invalid_exporter_error(name))
		}
	}
}

// resolve_exporter — порт `resolve(opt)`.
//
//   * готовый экспортёр возвращается как есть;
//   * строка — имя (`'Console'`, `'jaeger'`, ...), без учёта регистра;
//   * объект `{type, options}` — имя из `type` и опции из `options`;
//   * остальное — ошибка, как в JS (`Invalid tracing exporter type '<x>'.`).
pub fn resolve_exporter(opt Dyn) !AnyValue {
	if is_exporter_instance(opt) {
		return any_value(opt)
	}
	if opt is string {
		return new_exporter_by_name(opt, none)
	}
	if opt is map[string]Dyn {
		typ := opt['type'] or { Dyn(0) }
		opts := as_map(opt['options'] or { Dyn(0) })
		if typ is string {
			return new_exporter_by_name(typ, opts)
		}
		return IError(invalid_exporter_error(index_value_name(typ)))
	}
	return IError(invalid_exporter_error(index_value_name(opt)))
}
