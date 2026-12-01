module vanadium

// ═══════════════════════════════════════════════════════════════════════════
// Порт `src/tracing/index.js` из MoleculerJS v0.15.2.
//
// В JS файл — агрегатор из трёх реэкспортов:
//   Tracer     → `./tracer`     (класс `Tracer`)
//   Span       → `./span`       (класс `Span`)
//   Exporters  → `./exporters`  (объект-реестр экспортёров)
//
// В V реэкспорта нет (все публичные символы пакета и так доступны), поэтому
// здесь зафиксировано соответствие и функции-доступы для тех мест, где
// нужен именно «объект Exporters» как в JS: `tracing_exporters()` даёт
// имена, `tracing_exporter_resolve()` — экземпляр.
//
// Отличия от JS:
//  * `Exporters.register(name, value)` не перенесён — глобального изменяемого
//    реестра в V нет (нужен `-enable-globals`). TODO(port): передавать
//    реестр явным параметром, если понадобится расширение извне.
// ═══════════════════════════════════════════════════════════════════════════

// tracing_module_names — ключи объекта `module.exports` в `tracing/index.js`.
pub fn tracing_module_names() []string {
	mut out := []string{cap: 3}
	out << 'Tracer'
	out << 'Span'
	out << 'Exporters'
	return out
}

// tracing_exporters — содержимое `Exporters` (имена экспортёров).
pub fn tracing_exporters() []string {
	return exporter_names()
}

// tracing_exporter_canonical — каноническое имя экспортёра, либо `none`.
pub fn tracing_exporter_canonical(name string) ?string {
	return exporter_canonical_name(name)
}

// tracing_exporter_resolve — `new Exporters.X(opts)` по имени.
pub fn tracing_exporter_resolve(name string, opts ?map[string]Dyn) !AnyValue {
	return new_exporter_by_name(name, opts)
}

// tracing_new_tracer — `new Tracer(opts)` с умолчаниями `TracerOptions`.
//
// В JS `new Tracer(opts)` принимает частичный объект; здесь — полная
// структура, поэтому предусмотрены три входа: из `bool`, из карты и явно.
pub fn tracing_new_tracer(opts TracerOptions) Tracer {
	return new_tracer(opts)
}

// tracing_new_tracer_from_map — `new Tracer(opts)` где opts — карта.
pub fn tracing_new_tracer_from_map(opts map[string]Dyn) Tracer {
	return new_tracer_from_map(opts)
}

// tracing_span_type_name — имя типа `Span` (проверка, что символ на месте).
pub fn tracing_span_type_name() string {
	return 'Span'
}
