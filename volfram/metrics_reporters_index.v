module volfram

// Порт `src/metrics/reporters/index.js` из MoleculerJS v0.15.2.
//
// В оригинале это реестр классов репортёров метрик:
//
//   const Reporters = { Base, Console, CSV, Event, Datadog, Prometheus, StatsD };
//   function resolve(opt) { ... }   // строка / {type, options} / экземпляр
//   function register(name, value) { ... }
//
// Порт:
//   * `reporter_names()` — известные имена в порядке литерала JS-объекта;
//   * `new_reporter_by_name(name, opts)` — фабрика по имени (аналог
//     `new Reporters[n](opts)`), имя сравнивается без учёта регистра;
//   * `resolve_reporter(opt)` — порт `resolve`: экземпляр → он же,
//     строка-имя → экземпляр, `{type, options}` → экземпляр;
//   * `is_reporter_instance(v)` — аналог `isInheritedClass(opt, Reporters.Base)`.
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * наследования нет, поэтому «экземпляр базового класса» проверяется
//     перечислением конкретных структур (`is_reporter_instance`), а `Base`
//     представлен структурой `MetricBaseReporter`;
//   * `resolve` возвращает `!AnyValue`, а не `!Dyn`: структурированная ошибка
//     в `!Dyn` упаковывается как значение (см. `result.v`);
//   * ошибка неизвестного имени — `MoleculerError` с типом `INVALID_REPORTER`
//     (в JS это `BrokerOptionsError`); тексты сообщений оставлены дословно:
//     `Invalid metric reporter type '<name>'.`;
//   * `register(name, value)` не перенесён: в V нет глобального изменяемого
//     реестра (`__global` требует `-enable-globals`), см. TODO(port);
//   * опции `opt.options` разворачиваются в типизированные структуры
//     (`console_reporter_options` и т.п.): в JS это `new Class(opt.options)`,
//     а у V-конструкторов параметр — конкретный тип, а не карта.
//
// TODO(port): `register(name, value)` — пользовательские репортёры по имени.
// Понадобится реестр внутри `ServiceBroker`.

// reporter_names — имена, известные `resolve_reporter`, в порядке JS-объекта.
pub fn reporter_names() []string {
	mut names := []string{}
	names << 'Base'
	names << 'Console'
	names << 'CSV'
	names << 'Event'
	names << 'Datadog'
	names << 'Prometheus'
	names << 'StatsD'
	return names
}

// reporter_canonical_name — каноническое имя по имени без учёта регистра
// (порт `getByName`).
fn reporter_canonical_name(name string) ?string {
	match name.to_lower() {
		'base' { return 'Base' }
		'console' { return 'Console' }
		'csv' { return 'CSV' }
		'event' { return 'Event' }
		'datadog' { return 'Datadog' }
		'prometheus' { return 'Prometheus' }
		'statsd' { return 'StatsD' }
		else { return none }
	}
}

// is_reporter_instance — значение уже является репортёром метрик
// (порт `isObject(opt) && isInheritedClass(opt, Reporters.Base)`).
pub fn is_reporter_instance(v Dyn) bool {
	return v is MetricBaseReporter || v is ConsoleReporter || v is CsvReporter
		|| v is EventReporter || v is DatadogReporter || v is PrometheusReporter
		|| v is StatsdReporter
}

// invalid_reporter_error — `Invalid metric reporter type '<name>'.`
fn invalid_reporter_error(name string) MoleculerError {
	return moleculer_error("Invalid metric reporter type '${name}'.", 500, 'INVALID_REPORTER', {
		'type': Dyn(name)
	})
}

// reporter_common_opts — общие поля `MetricReporterOpts` из карты опций.
fn reporter_common_opts(m map[string]Dyn) MetricReporterOpts {
	mut o := default_metric_reporter_opts()
	if 'includes' in m {
		o.includes = m['includes']
	}
	if 'excludes' in m {
		o.excludes = m['excludes']
	}
	o.metric_name_prefix = as_string(m['metricNamePrefix'] or { Dyn('') })
	o.metric_name_suffix = as_string(m['metricNameSuffix'] or { Dyn('') })
	return o
}

// console_reporter_options — `opt.options` → `ConsoleReporterOptions`.
fn console_reporter_options(m map[string]Dyn) ConsoleReporterOptions {
	mut o := ConsoleReporterOptions{
		MetricReporterOpts: reporter_common_opts(m)
		interval:           5
		colors:             true
		only_changes:       true
	}
	if 'interval' in m {
		o.interval = as_int(m['interval'])
	}
	if 'colors' in m {
		o.colors = as_bool(m['colors'])
	}
	if 'onlyChanges' in m {
		o.only_changes = as_bool(m['onlyChanges'])
	}
	o.verbose = as_bool(m['verbose'] or { Dyn(false) })
	return o
}

// csv_reporter_options — `opt.options` → `CsvReporterOptions`.
fn csv_reporter_options(m map[string]Dyn) CsvReporterOptions {
	mut o := CsvReporterOptions{
		MetricReporterOpts: reporter_common_opts(m)
		folder:             './reports/metrics'
		delimiter:          ','
		row_delimiter:      '\n'
		mode:               csv_mode_metric
		interval:           5
	}
	if v := m['folder'] {
		o.folder = as_string(v)
	}
	if v := m['delimiter'] {
		o.delimiter = as_string(v)
	}
	if v := m['rowDelimiter'] {
		o.row_delimiter = as_string(v)
	}
	if v := m['mode'] {
		o.mode = as_string(v)
	}
	if v := m['types'] {
		o.types = as_string_list(v)
	}
	if v := m['interval'] {
		o.interval = as_int(v)
	}
	o.verbose = as_bool(m['verbose'] or { Dyn(false) })
	return o
}

// event_reporter_options — `opt.options` → `EventReporterOptions`.
fn event_reporter_options(m map[string]Dyn) EventReporterOptions {
	mut o := EventReporterOptions{
		MetricReporterOpts: reporter_common_opts(m)
		event_name:         '$metrics.snapshot'
		interval:           5
	}
	if v := m['eventName'] {
		o.event_name = as_string(v)
	}
	if v := m['broadcast'] {
		o.broadcast = as_bool(v)
	}
	if v := m['groups'] {
		o.groups = as_string_list(v)
	}
	if v := m['onlyChanges'] {
		o.only_changes = as_bool(v)
	}
	if v := m['interval'] {
		o.interval = as_int(v)
	}
	o.verbose = as_bool(m['verbose'] or { Dyn(false) })
	return o
}

// datadog_reporter_options — `opt.options` → `DatadogReporterOptions`.
fn datadog_reporter_options(m map[string]Dyn) DatadogReporterOptions {
	mut o := DatadogReporterOptions{
		MetricReporterOpts: reporter_common_opts(m)
		base_url:           datadog_base_url
		api_version:        'v1'
		path:               '/series'
		interval:           10
	}
	if v := m['host'] {
		o.host = as_string(v)
	}
	if v := m['baseUrl'] {
		o.base_url = as_string(v)
	}
	if v := m['apiVersion'] {
		o.api_version = as_string(v)
	}
	if v := m['path'] {
		o.path = as_string(v)
	}
	if v := m['apiKey'] {
		o.api_key = as_string(v)
	}
	if v := m['defaultLabels'] {
		o.default_labels = as_map(v)
	}
	if v := m['interval'] {
		o.interval = as_int(v)
	}
	o.verbose = as_bool(m['verbose'] or { Dyn(false) })
	return o
}

// prometheus_reporter_options — `opt.options` → `PrometheusReporterOptions`.
fn prometheus_reporter_options(m map[string]Dyn) PrometheusReporterOptions {
	mut o := PrometheusReporterOptions{
		MetricReporterOpts: reporter_common_opts(m)
		port:               3030
		path:               '/metrics'
	}
	if v := m['host'] {
		o.host = as_string(v)
	}
	if v := m['port'] {
		o.port = as_int(v)
	}
	if v := m['path'] {
		o.path = as_string(v)
	}
	if v := m['defaultLabels'] {
		o.default_labels = as_map(v)
	}
	o.verbose = as_bool(m['verbose'] or { Dyn(false) })
	return o
}

// statsd_reporter_options — `opt.options` → `StatsdReporterOptions`.
fn statsd_reporter_options(m map[string]Dyn) StatsdReporterOptions {
	mut o := StatsdReporterOptions{
		MetricReporterOpts: reporter_common_opts(m)
		host:               'localhost'
		port:               8125
		max_payload_size:   1300
	}
	if v := m['host'] {
		o.host = as_string(v)
	}
	if v := m['port'] {
		o.port = as_int(v)
	}
	if v := m['types'] {
		o.types = as_string_list(v)
	}
	if v := m['maxPayloadSize'] {
		o.max_payload_size = as_int(v)
	}
	o.verbose = as_bool(m['verbose'] or { Dyn(false) })
	return o
}

// new_reporter_by_name — создать репортёр по имени (`new Reporters[n](opts)`).
//
// Имя сравнивается без учёта регистра, как в JS. Неизвестное имя — ошибка
// `INVALID_REPORTER`. `opts` — карта `opt.options` из конфига брокера.
pub fn new_reporter_by_name(name string, opts ?map[string]Dyn) !AnyValue {
	mut options := map[string]Dyn{}
	if o := opts {
		options = o.clone()
	}

	canonical := reporter_canonical_name(name) or {
		return IError(invalid_reporter_error(name))
	}

	match canonical {
		'Base' {
			mut r := new_metric_base_reporter(reporter_common_opts(options))
			r.opts.metric_name_prefix = as_string(options['metricNamePrefix'] or { Dyn('') })
			return any_value(Dyn(r))
		}
		'Console' {
			return any_value(Dyn(new_console_reporter(console_reporter_options(options))))
		}
		'CSV' {
			return any_value(Dyn(new_csv_reporter(csv_reporter_options(options))))
		}
		'Event' {
			return any_value(Dyn(new_event_reporter(event_reporter_options(options))))
		}
		'Datadog' {
			// Конструктор бросает свою ошибку (например «Datadog API key is
			// missing»), и в JS она уходит наружу как есть. Подменять её на
			// `Invalid metric reporter type` нельзя: теряется причина.
			r := new_datadog_reporter(datadog_reporter_options(options))!
			return any_value(Dyn(r))
		}
		'Prometheus' {
			return any_value(Dyn(new_prometheus_reporter(prometheus_reporter_options(options))))
		}
		'StatsD' {
			return any_value(Dyn(new_statsd_reporter(statsd_reporter_options(options))))
		}
		else {
			return IError(invalid_reporter_error(name))
		}
	}
}

// resolve_reporter — порт `resolve(opt)`.
//
//   * готовый репортёр возвращается как есть;
//   * строка — имя (`'Console'`, `'statsd'`, ...), без учёта регистра;
//   * объект `{type, options}` — имя из `type` и опции из `options`;
//   * остальное — ошибка, как в JS (`Invalid metric reporter type '<x>'.`).
pub fn resolve_reporter(opt Dyn) !AnyValue {
	if is_reporter_instance(opt) {
		return any_value(opt)
	}
	if opt is string {
		return new_reporter_by_name(opt, none)
	}
	if opt is map[string]Dyn {
		typ := opt['type'] or { Dyn(0) }
		opts := as_map(opt['options'] or { Dyn(0) })
		if typ is string {
			return new_reporter_by_name(typ, opts)
		}
		return IError(invalid_reporter_error(index_value_name(typ)))
	}
	return IError(invalid_reporter_error(index_value_name(opt)))
}
