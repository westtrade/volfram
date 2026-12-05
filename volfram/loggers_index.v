module volfram

// Порт `src/loggers/index.js` из MoleculerJS v0.15.2.
//
// В оригинале это карта «имя типа → класс логгера» плюс резолвер:
//
//   const Loggers = { Base, Formatted, Bunyan, Console, Datadog, Debug, File,
//                     Log4js, Pino, Winston, LEVELS: Base.LEVELS };
//   getByName(name)  // поиск без учёта регистра, null для пустого имени
//   resolve(opt)     // экземпляр / строка-имя / {type, options}
//   register(name, value)  // дописать/заменить класс в модульном объекте
//
// Порт:
//   * `LoggerIndex` — реестр провайдеров «имя → фабрика» (см. `LoggerProviderFn`);
//   * `new_logger_index()` — реестр со встроенными провайдерами порта;
//   * `logger_names()` — все имена карты `Loggers` (без `LEVELS`, см. ниже);
//   * `new_logger_by_name(name, opts)` — аналог `new Loggers[name](opts)`;
//   * `resolve_logger(opt)` — порт `resolve` (экземпляр / строка / `{type, options}`);
//   * `register(name, provider)` — порт `register`, метод реестра, а не глобальная
//     мутация модульного объекта.
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * глобального изменяемого реестра нет (`__global` требует `-enable-globals`,
//     а глобальное состояние запрещено правилами порта), поэтому `Loggers` —
//     это значение `LoggerIndex`; `resolve_logger`/`new_logger_by_name` работают
//     со свежим встроенным реестром, а расширения регистрируются в своём
//     `LoggerIndex` и передаются в `LoggerFactory` (поле `index`);
//   * `LEVELS` в JS — поле того же объекта, поэтому `getByName('levels')`
//     вернул бы массив уровней; в V это константа `logger_levels`
//     (`loggers_base.v`), в `logger_names()` её нет — `getByName('levels')`
//     даёт «неизвестное имя»;
//   * наследования классов нет, поэтому «экземпляр логгера» (в JS —
//     `isInheritedClass(opt, Loggers.Base)`) проверяется перечислением
//     конкретных структур в `is_logger_instance`;
//   * Console/File/Winston в V-порте ещё не написаны. Чтобы index не зависел
//     от ненаписанных файлов, встроенный провайдер `Console` создаёт
//     `FormattedLogger` (в JS `ConsoleLogger` — наследник `FormattedLogger`,
//     отличие только в `colors` и в проверке уровня; уровень проверяет и база).
//     `File` и `Winston` не зарегистрированы: `create` вернёт
//     `BrokerOptionsError` «недоступен в V-порте» (тип в `data.type` сохранён).
//     Когда `loggers_console.v`/`loggers_file.v`/`loggers_winston.v` появятся,
//     их достаточно зарегистрировать через `LoggerIndex.register` — этот файл
//     править не нужно;
//   * `getByName` для пустого имени в JS отдаёт `null`; в V `?LoggerProviderFn`
//     в этой сборке возвращает `none` даже для существующего значения
//     (проверено), поэтому «нет провайдера» выражается `has_provider()` +
//     `get_by_name()` (последний отдаёт `logger_missing_provider`);
//   * `resolve` возвращает `!AnyValue`, а не `!Dyn`: структурированная ошибка
//     в `!Dyn` упаковывается как значение (см. `result.v`);
//   * `_.defaultsDeep` для опций нет: опции передаются в конструктор как есть,
//     а значения по умолчанию досыпает сам конструктор (как в JS-классах).
//
// TODO(port): когда появятся `loggers_console.v`/`loggers_file.v`/
// `loggers_winston.v` — зарегистрировать их провайдеры в `logger_has_builtin`/
// `logger_builtin_provider` и добавить их структуры в `is_logger_instance`.

// LoggerProviderFn — фабрика логгера: опции (`opt.options`) → готовый логгер.
//
// В JS провайдер — класс (`new Loggers[n](opts)`); в V классов нет, поэтому
// провайдер — функция, возвращающая `AnyValue` (структура с fn-полем требовала
// бы `@[heap]` и копировалась бы при каждом чтении из карты реестра).
pub type LoggerProviderFn = fn (opts map[string]Dyn) !AnyValue

// LoggerIndex — реестр провайдеров логгеров (порт модульного объекта `Loggers`).
//
// Ключ карты — имя в том виде, в каком его зарегистрировали (обычно
// каноническое: `Base`, `Formatted`, ...); поиск — без учёта регистра, как
// `getByName` в JS.
pub struct LoggerIndex {
pub mut:
	providers map[string]LoggerProviderFn
}

// logger_names — имена, известные карте `Loggers`, по возрастанию.
//
// В JS порядок задавал литерал объекта; здесь список явный и
// лексикографический, чтобы вывод был детерминированным.
pub fn logger_names() []string {
	mut names := []string{}
	names << 'Base'
	names << 'Bunyan'
	names << 'Console'
	names << 'Datadog'
	names << 'Debug'
	names << 'File'
	names << 'Formatted'
	names << 'Log4js'
	names << 'Pino'
	names << 'Winston'
	return names
}

// logger_available_names — имена, для которых в V-порте есть провайдер.
//
// Сейчас это все имена из `logger_names()`: File и Winston реализованы.
pub fn logger_available_names() []string {
	mut names := []string{}
	for name in logger_names() {
		if logger_has_builtin(name) {
			names << name
		}
	}
	return names
}

// logger_canonical_name — каноническое имя по имени без учёта регистра
// (порт `getByName`: `n.toLowerCase() == name.toLowerCase()`).
pub fn logger_canonical_name(name string) ?string {
	match name.to_lower() {
		'base' { return 'Base' }
		'bunyan' { return 'Bunyan' }
		'console' { return 'Console' }
		'datadog' { return 'Datadog' }
		'debug' { return 'Debug' }
		'file' { return 'File' }
		'formatted' { return 'Formatted' }
		'log4js' { return 'Log4js' }
		'pino' { return 'Pino' }
		'winston' { return 'Winston' }
		else { return none }
	}
}

// logger_has_builtin — есть ли в порте встроенная реализация этого типа.
//
// `File` и `Winston` известны по имени (см. `logger_canonical_name`), но
// провайдера нет — TODO(port).
fn logger_has_builtin(name string) bool {
	canonical := logger_canonical_name(name) or { return false }
	match canonical {
		'Base', 'Bunyan', 'Console', 'Datadog', 'Debug', 'File', 'Formatted', 'Log4js', 'Pino', 'Winston' {
			return true
		}
		else {
			return false
		}
	}
}

// is_logger_instance — значение уже является логгером
// (порт `isObject(opt) && isInheritedClass(opt, Loggers.Base)`).
//
// В V наследования нет, поэтому проверяются все конкретные структуры порта.
// TODO(port): добавить `ConsoleLogger`/`FileLogger`/`WinstonLogger`, когда
// появятся их файлы.
pub fn is_logger_instance(v Dyn) bool {
	return v is BaseLogger || v is FormattedLogger || v is BunyanLogger
		|| v is ConsoleLogger || v is DatadogLogger || v is DebugLogger || v is FileLogger
		|| v is Log4jsLogger || v is PinoLogger || v is WinstonLogger
}

// invalid_logger_error — `Invalid logger configuration. Type: '<name>'`
// (JS: `throw new BrokerOptionsError(...)` с `{ type: opt.type }`).
fn invalid_logger_error(name string) MoleculerError {
	return broker_options_error("Invalid logger configuration. Type: '${name}'.", {
		'type': Dyn(name)
	})
}

// invalid_logger_value_error — `Invalid logger configuration: '<value>'`
// (ветка JS, когда в `resolve` пришло не строка и не объект).
fn invalid_logger_value_error(value string) MoleculerError {
	return broker_options_error("Invalid logger configuration: '${value}'.", {
		'type': Dyn(value)
	})
}

// logger_unavailable_error — тип известен, но в V-порте не реализован.
fn logger_unavailable_error(name string) MoleculerError {
	return broker_options_error("Logger type '${name}' is not available in the V port (TODO(port)).", {
		'type': Dyn(name)
	})
}

// logger_missing_provider — провайдер-заглушка: `get_by_name` отдаёт его для
// незарегистрированного имени. Проверяйте `has_provider()`: вызвать заглушку
// можно только по ошибке.
fn logger_missing_provider(opts map[string]Dyn) !AnyValue {
	_ = opts
	return IError(invalid_logger_value_error('no provider'))
}

// new_logger_index — реестр со встроенными провайдерами V-порта.
pub fn new_logger_index() LoggerIndex {
	mut ix := LoggerIndex{
		providers: map[string]LoggerProviderFn{}
	}
	for name in logger_names() {
		if logger_has_builtin(name) {
			ix.providers[name] = logger_builtin_provider(name)
		}
	}
	return ix
}

// logger_builtin_provider — встроенная фабрика по каноническому имени.
//
// Для незарегистрированных типов (`File`, `Winston`) отдаёт заглушку —
// `new_logger_index` такие имена в карту не кладёт, поэтому заглушка
// недостижима через `create`.
fn logger_builtin_provider(name string) LoggerProviderFn {
	match name {
		'Base' { return logger_create_base }
		'Bunyan' { return logger_create_bunyan }
		'Console' { return logger_create_console }
		'Datadog' { return logger_create_datadog }
		'Debug' { return logger_create_debug }
		'File' { return logger_create_file }
		'Formatted' { return logger_create_formatted }
		'Log4js' { return logger_create_log4js }
		'Pino' { return logger_create_pino }
		'Winston' { return logger_create_winston }
		else { return logger_missing_provider }
	}
}

// names — имена зарегистрированных провайдеров по возрастанию.
pub fn (ix &LoggerIndex) names() []string {
	mut names := ix.providers.keys()
	names.sort()
	return names
}

// has_provider — есть ли провайдер для имени (без учёта регистра).
pub fn (ix &LoggerIndex) has_provider(name string) bool {
	if name == '' {
		return false
	}
	lc := name.to_lower()
	for key in ix.providers.keys() {
		if key.to_lower() == lc {
			return true
		}
	}
	return false
}

// get_by_name — провайдер по имени без учёта регистра (порт `getByName`).
//
// Для незарегистрированного (и пустого) имени возвращает
// `logger_missing_provider` — сначала проверяйте `has_provider`: опция
// `?LoggerProviderFn` в V 0.5.2 отдаёт `none` даже для существующей функции.
pub fn (ix &LoggerIndex) get_by_name(name string) LoggerProviderFn {
	if name == '' {
		return logger_missing_provider
	}
	lc := name.to_lower()
	for key in ix.providers.keys() {
		if key.to_lower() == lc {
			return ix.providers[key]
		}
	}
	return logger_missing_provider
}

// register — зарегистрировать (или заменить) провайдер по имени
// (порт `register(name, value)`).
//
// Замена идёт без учёта регистра: имя существующего ключа сохраняется, чтобы в
// реестре не появилось двух провайдеров, отличающихся только регистром.
pub fn (mut ix LoggerIndex) register(name string, provider LoggerProviderFn) {
	if name == '' {
		return
	}
	lc := name.to_lower()
	for key in ix.providers.keys() {
		if key.to_lower() == lc {
			ix.providers[key] = provider
			return
		}
	}
	ix.providers[name] = provider
}

// create — создать логгер по имени и опциям (`new Loggers[name](opts)`).
//
// Ошибки: `INVALID` — имя не из карты `Loggers`; `unavailable` — тип известен,
// но в V-порте не реализован (`File`, `Winston`).
pub fn (ix &LoggerIndex) create(name string, opts map[string]Dyn) !AnyValue {
	canonical := logger_canonical_name(name) or { return IError(invalid_logger_error(name)) }
	if !ix.has_provider(canonical) {
		return IError(logger_unavailable_error(canonical))
	}
	provider := ix.get_by_name(canonical)
	return provider(opts)
}

// resolve — порт `resolve(opt)`.
//
//   * готовый логгер возвращается как есть;
//   * строка — имя типа (`'Console'`, `'formatted'`, ...), без учёта регистра;
//   * `{type, options}` — имя из `type`, опции из `options`;
//   * всё остальное — ошибка `Invalid logger configuration: '<value>'`.
//
// В отличие от `resolve_serializer` подстановки типа по умолчанию нет:
// в JS `resolve` без `type` падает, а не подставляет `Console`.
pub fn (ix &LoggerIndex) resolve(opt Dyn) !AnyValue {
	if is_logger_instance(opt) {
		return any_value(opt)
	}
	if opt is string {
		return ix.create(opt, map[string]Dyn{})
	}
	if opt is map[string]Dyn {
		typ := index_value_name(opt['type'] or { Dyn('') })
		return ix.create(typ, as_map(opt['options'] or { Dyn(0) }))
	}
	return IError(invalid_logger_value_error(index_value_name(opt)))
}

// new_logger_by_name — создать логгер по имени во встроенном реестре
// (аналог `new Loggers[name](opts)`).
//
// Имя сравнивается без учёта регистра. Опции — карта `opt.options`; пустая
// карта означает «значения по умолчанию конструктора».
pub fn new_logger_by_name(name string, opts map[string]Dyn) !AnyValue {
	return new_logger_index().create(name, opts)
}

// resolve_logger — порт `resolve(opt)` для встроенного реестра.
//
// В JS `resolve` смотрел в модульный `Loggers`, куда писал `register`.
// Глобального реестра в V нет: чтобы расширения учитывались, создайте
// `LoggerIndex`, зарегистрируйте провайдеры и вызывайте `LoggerIndex.resolve`.
pub fn resolve_logger(opt Dyn) !AnyValue {
	return new_logger_index().resolve(opt)
}

// ── провайдеры встроенных логгеров ──────────────────────────────────────────
//
// Каждый провайдер повторяет `new XxxLogger(opts)` из JS-класса: карта
// `opt.options` → структура опций → конструктор. Ключи карты — как в JS
// (`level`, `colors`, `formatter`, ...); для V-полей с подчёркиваниями
// принимаются оба написания. Fn-поля (`createLogger`, `customFormatter`,
// `objectPrinter`) из карты не восстанавливаются — в JS их тоже нельзя
// получить из JSON-конфига, только из живого объекта.

// logger_base_opts_from_map — `opt.options` → `LoggerOpts` (JS: `new BaseLogger(opts)`).
fn logger_base_opts_from_map(m map[string]Dyn) LoggerOpts {
	mut o := default_logger_opts()
	if v := m['level'] {
		if is_log_level_value(v) {
			o.level = v
		}
	}
	return o
}

// logger_formatted_opts_from_map — `opt.options` → `FormattedLoggerOpts`.
//
// Значения по умолчанию — как у `FormattedLogger` в JS
// (`references/moleculer/src/loggers/formatted.js:58-64`):
// `{colors: true, moduleColors: false, formatter: 'full', objectPrinter: null,
// autoPadding: false}`; `level`/`createLogger` приходят из `BaseLogger`
// (`references/moleculer/src/loggers/base.js:41-45`).
fn logger_formatted_opts_from_map(m map[string]Dyn) FormattedLoggerOpts {
	mut o := FormattedLoggerOpts{
		level:         Dyn('info')
		colors:        true
		formatter:     'full'
		module_colors: Dyn(false)
		auto_padding:  false
	}
	if v := m['level'] {
		if is_log_level_value(v) {
			o.level = v
		}
	}
	if 'colors' in m {
		o.colors = as_bool(m['colors'])
	}
	if 'formatter' in m {
		s := as_string(m['formatter'])
		if s != '' {
			o.formatter = s
		}
	}
	if 'moduleColors' in m {
		o.module_colors = m['moduleColors']
	}
	if 'module_colors' in m {
		o.module_colors = m['module_colors']
	}
	if 'autoPadding' in m {
		o.auto_padding = as_bool(m['autoPadding'])
	}
	if 'auto_padding' in m {
		o.auto_padding = as_bool(m['auto_padding'])
	}
	return o
}

// logger_create_base — провайдер `Base`.
fn logger_create_base(opts map[string]Dyn) !AnyValue {
	return any_value(Dyn(new_base_logger(logger_base_opts_from_map(opts))))
}

// logger_create_formatted — провайдер `Formatted`.
fn logger_create_formatted(opts map[string]Dyn) !AnyValue {
	return any_value(Dyn(new_formatted_logger(logger_formatted_opts_from_map(opts))))
}

// logger_create_console — провайдер `Console`.
//
// В JS `ConsoleLogger` — наследник `FormattedLogger`; в V-порте отдельного
// файла нет (TODO(port) в шапке), поэтому провайдер создаёт `FormattedLogger`.
// Отличие — цвета: в JS `colors` по умолчанию `process.stdout.isTTY`, в V
// определения TTY нет, поэтому по умолчанию `true` (как в терминале);
// `{colors: false}` в конфиге отключает раскраску.
fn logger_create_console(opts map[string]Dyn) !AnyValue {
	mut o := logger_formatted_opts_from_map(opts)
	if !('colors' in opts) {
		o.colors = true
	}
	return any_value(Dyn(new_console_logger(o)))
}

// logger_create_bunyan — провайдер `Bunyan`.
fn logger_create_bunyan(opts map[string]Dyn) !AnyValue {
	mut o := BunyanLoggerOpts{
		level:       Dyn('info')
		bunyan_name: 'moleculer'
	}
	if v := opts['level'] {
		if is_log_level_value(v) {
			o.level = v
		}
	}
	if 'bunyan_name' in opts {
		s := as_string(opts['bunyan_name'])
		if s != '' {
			o.bunyan_name = s
		}
	}
	return any_value(Dyn(new_bunyan_logger(o)))
}

// logger_create_file — провайдер `File`.
//
// `opts.colors` в JS принудительно `false` (файл без ANSI-кодов), поэтому
// значение из конфига игнорируется.
fn logger_create_file(opts map[string]Dyn) !AnyValue {
	mut o := FileLoggerOpts{
		level:     Dyn('info')
		colors:    false
		formatter: 'full'
		folder:    file_logger_default_folder
		filename:  file_logger_default_filename
		eol:       '\n'
		interval:  file_logger_default_interval
	}
	if v := opts['level'] {
		if is_log_level_value(v) {
			o.level = v
		}
	}
	if 'folder' in opts {
		s := as_string(opts['folder'])
		if s != '' {
			o.folder = s
		}
	}
	if 'filename' in opts {
		s := as_string(opts['filename'])
		if s != '' {
			o.filename = s
		}
	}
	if 'eol' in opts {
		o.eol = as_string(opts['eol'])
	}
	if 'interval' in opts {
		o.interval = as_int(opts['interval'])
	}
	return any_value(Dyn(new_file_logger(o)))
}

// logger_create_winston — провайдер `Winston`.
fn logger_create_winston(opts map[string]Dyn) !AnyValue {
	mut o := WinstonLoggerOpts{
		level:         Dyn('info')
		default_level: 'silly'
	}
	if v := opts['level'] {
		if is_log_level_value(v) {
			o.level = v
		}
	}
	if 'default_level' in opts {
		s := as_string(opts['default_level'])
		if s != '' {
			o.default_level = s
		}
	}
	if 'defaultLevel' in opts {
		s := as_string(opts['defaultLevel'])
		if s != '' {
			o.default_level = s
		}
	}
	return any_value(Dyn(new_winston_logger(o)))
}

// logger_create_debug — провайдер `Debug`.
fn logger_create_debug(opts map[string]Dyn) !AnyValue {
	mut o := DebugLoggerOpts{
		level:     Dyn('info')
		namespace: 'moleculer'
		enabled:   true
	}
	if v := opts['level'] {
		if is_log_level_value(v) {
			o.level = v
		}
	}
	if 'namespace' in opts {
		s := as_string(opts['namespace'])
		if s != '' {
			o.namespace = s
		}
	}
	if 'enabled' in opts {
		o.enabled = as_bool(opts['enabled'])
	}
	return any_value(Dyn(new_debug_logger(o)))
}

// logger_create_log4js — провайдер `Log4js`.
fn logger_create_log4js(opts map[string]Dyn) !AnyValue {
	mut o := Log4jsLoggerOpts{
		level: Dyn('info')
	}
	if v := opts['level'] {
		if is_log_level_value(v) {
			o.level = v
		}
	}
	return any_value(Dyn(new_log4js_logger(o)))
}

// logger_create_pino — провайдер `Pino`.
fn logger_create_pino(opts map[string]Dyn) !AnyValue {
	mut o := PinoLoggerOpts{
		level: Dyn('info')
	}
	if v := opts['level'] {
		if is_log_level_value(v) {
			o.level = v
		}
	}
	return any_value(Dyn(new_pino_logger(o)))
}

// logger_create_datadog — провайдер `Datadog`.
//
// В JS опции — `{level, url, apiKey, ddSource, env, hostname, interval}`;
// ключ API берётся из `apiKey` или `DATADOG_API_KEY` (это делает конструктор).
// Без ключа конструктор возвращает ошибку — провайдер её пробрасывает.
fn logger_create_datadog(opts map[string]Dyn) !AnyValue {
	mut o := DatadogLoggerOpts{
		level:     Dyn('info')
		dd_source: 'moleculer'
		interval:  10000
	}
	if v := opts['level'] {
		if is_log_level_value(v) {
			o.level = v
		}
	}
	if 'url' in opts {
		s := as_string(opts['url'])
		if s != '' {
			o.url = s
		}
	}
	if 'apiKey' in opts {
		o.api_key = as_string(opts['apiKey'])
	}
	if 'api_key' in opts {
		o.api_key = as_string(opts['api_key'])
	}
	if 'ddSource' in opts {
		s := as_string(opts['ddSource'])
		if s != '' {
			o.dd_source = s
		}
	}
	if 'dd_source' in opts {
		s := as_string(opts['dd_source'])
		if s != '' {
			o.dd_source = s
		}
	}
	if 'env' in opts {
		o.env = as_string(opts['env'])
	}
	if 'hostname' in opts {
		o.hostname = as_string(opts['hostname'])
	}
	if 'interval' in opts {
		o.interval = as_int(opts['interval'])
	}
	logger := new_datadog_logger(o)!
	return any_value(Dyn(logger))
}
