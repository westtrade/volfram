module volfram

// Порт `src/logger-factory.js` из MoleculerJS v0.15.2.
//
// В оригинале фабрика:
//
//   class LoggerFactory {
//       constructor(broker) { this.broker = broker; this.appenders = []; this.cache = new Map(); }
//       init(opts)                 // false/null | true | строка | объект | массив
//       stop()                     // Promise.all(appenders.map(a => a.stop()))
//       getLogger(bindings)        // кеш по bindings, объект с методами уровней
//       getBindingsKey(bindings)   // "nodeID|ns|mod"
//       getCallerFromStack()       // V8 CallSite
//   }
//
// Порт:
//   * `LoggerFactory` — структура; `broker` — `Dyn` (в JS — объект брокера,
//     см. `logger_broker_level`), поэтому `broker.options.logLevel` читается из
//     `map[string]Dyn`-брокера или из контракта `BrokerLogLevelRef`;
//   * `init(opts) !` — те же ветки, что в JS: `false`/`0` → нет appenders,
//     `true` → логгер по умолчанию (`Console`), строка → тип логгера,
//     `{type, options}` → один appender, `[]` → несколько; `_.compact` заменён
//     на `is_compact_value`;
//   * `get_logger(bindings)` — кеш по ключу биндингов; `Logger` (в JS —
//     анонимный объект) хранит биндинги, обработчики и appenders;
//   * `levels()` — порт `Loggers.LEVELS` (в JS статическое поле класса,
//     в V — константа `logger_levels`);
//   * `get_log_level(mod)` — расширение порта: в JS уровень отдаёт конкретный
//     логгер (`getLogLevel`), а фабрика его не спрашивает; здесь фабрика
//     опрашивает appenders и при отсутствии ответа отбрасывает последний
//     сегмент модуля (`a.b.c` → `a.b` → `a`) — наследование уровня модуля;
//   * `get_log_handler(bindings)` — расширение порта: объединённый обработчик
//     всех appenders (в JS он собирается внутри `getLogger`);
//   * `append`/`append_appender` — расширение порта (в JS `appenders.push` +
//     ручной `init`); кеш логгеров при этом сбрасывается, иначе старые
//     логгеры остались бы без нового обработчика;
//   * `replace_logger(bindings, logger)` — замена логгера в кеше (в JS кеш
//     трогали напрямую через `factory.cache.set`);
//   * `create_default_logger()` — порт `createDefaultLogger` (в 0.14 жил в
//     фабрике; в 0.15 его нет, логгер по умолчанию создаёт `init(true)`);
//   * `stop()` синхронный: в JS возвращает `Promise.all`, в V промисов нет;
//   * `get_caller_from_stack()` — `none`: в V нет V8 `CallSite`/`Error.prepareStackTrace`,
//     файл и строку дают `@FILE`/`@LINE`;
//   * `auto_replace_console_log` — опция из 0.14: в JS фабрика подменяла
//     `console.log` (и другие методы) на логгер. В V глобального `console` нет,
//     поэтому поле сохранено как опция порта, но ничего не подменяет;
//   * `default_bindings` — опция из 0.14 (`bindings: {nodeID, ns}`):
//     значения по умолчанию подмешиваются в биндинги логгера, явные биндинги
//     побеждают. В 0.15 этих умолчаний в фабрике нет;
//   * `on_new_log_entry` — хук middleware `newLogEntry` (в JS фабрика берёт
//     его из `broker.middlewares.registeredHooks.newLogEntry`); здесь хук
//     передаётся явно через `set_new_log_entry`, иначе фабрика о middleware
//     ничего не знает;
//   * `index` — реестр провайдеров (`loggers_index.v`): конкретные логгеры
//     подключаются через него, жёстких импортов `Console`/`File` нет;
//   * ошибки — `MoleculerError` (`BROKER_OPTIONS_ERROR`), как `BrokerOptionsError`
//     в JS; `init` возвращает их через `!`.
//
// TODO(port): `broker` — `Dyn`; заменить на `&ServiceBroker`, когда появится
// `broker.v` (сейчас в нём только заглушка), и брать `options.logLevel`
// напрямую. TODO(port): `get_caller_from_stack` — когда в V появится
// стек-трейс с именами файлов, вернуть `LoggerCallerInfo`.
// TODO(port): `auto_replace_console_log` — если порт получит глобальный
// `console`-шим, подменять методы как в 0.14.

// NewLogEntryFn — хук middleware `newLogEntry`
// (JS: `broker.middlewares.callSyncHandlers("newLogEntry", [type, args, bindings], {})`).
pub type NewLogEntryFn = fn (level string, args []Dyn, bindings map[string]Dyn)

// LoggerAppender — appender фабрики: один подключённый логгер.
//
// В JS appender — сам объект логгера (`BaseLogger` и наследники), у которого
// вызывают `init(factory)`, `getLogHandler(bindings)` и `stop()`. В V
// наследования нет, а встроенные структуры реализуют эти методы со своими
// сигнатурами, поэтому appender — интерфейс, а конкретные логгеры
// заворачиваются в адаптеры (`new_logger_appender`).
//
// `kind()` — расширение порта: имя типа логгера (`Console`, `Formatted`, ...),
// чтобы фабрика и тесты могли отличить appenders без приведения типов.
pub interface LoggerAppender {
mut:
	init(factory Dyn)
	get_log_handler(bindings map[string]Dyn) ?LogHandler
	get_log_level(mod string) ?string
	stop()
	kind() string
}

// appender_logger_snapshot — собственные поля логгера, который лежит за
// appender-адаптером.
//
// В JS appender — это сам объект логгера (`BaseLogger` и наследники), поэтому
// `LoggerFactory#init` в снимке состояния отдаёт его поля. В порте appender —
// адаптер над логгером, и без этой функции поля логгера наружу не достать.
//
// У `BaseLogger` собственных перечислимых полей два — `opts` и `Promise`
// (`references/moleculer/src/loggers/base.js:41-45`); `Promise` — функция и
// проводом не едет. У `FormattedLogger` к ним добавляются `maxPrefixLength` и
// `levelColorStr` (`references/moleculer/src/loggers/formatted.js:56-66`).
pub fn appender_logger_snapshot(a LoggerAppender) map[string]Dyn {
	if a is FormattedLoggerAppender {
		return formatted_appender_snapshot(a.l)
	}
	if a is ConsoleLoggerAppender {
		return formatted_appender_snapshot(a.l.FormattedLogger)
	}
	if a is FileLoggerAppender {
		return formatted_appender_snapshot(a.l.FormattedLogger)
	}
	if a is BaseLoggerAppender {
		return base_appender_snapshot(a.l)
	}
	if a is BunyanLoggerAppender {
		return base_appender_snapshot(a.l.BaseLogger)
	}
	if a is DebugLoggerAppender {
		return base_appender_snapshot(a.l.BaseLogger)
	}
	if a is Log4jsLoggerAppender {
		return base_appender_snapshot(a.l.BaseLogger)
	}
	if a is PinoLoggerAppender {
		return base_appender_snapshot(a.l.BaseLogger)
	}
	if a is DatadogLoggerAppender {
		return base_appender_snapshot(a.l.BaseLogger)
	}
	if a is WinstonLoggerAppender {
		return base_appender_snapshot(a.l.BaseLogger)
	}
	return map[string]Dyn{}
}

// formatted_appender_snapshot — поля `FormattedLogger` в порядке JS-объекта.
fn formatted_appender_snapshot(l FormattedLogger) map[string]Dyn {
	mut level_colors := map[string]Dyn{}
	for level in logger_levels {
		level_colors[level] = Dyn(l.level_color_str[level] or { '' })
	}
	mut opts := map[string]Dyn{}
	opts['autoPadding'] = Dyn(l.opts.auto_padding)
	opts['colors'] = Dyn(l.opts.colors)
	opts['createLogger'] = null_value()
	opts['formatter'] = Dyn(l.opts.formatter)
	opts['level'] = l.opts.level
	opts['moduleColors'] = l.opts.module_colors or { Dyn(false) }
	opts['objectPrinter'] = null_value()
	mut out := map[string]Dyn{}
	out['levelColorStr'] = level_colors
	out['maxPrefixLength'] = Dyn(l.max_prefix_length)
	out['opts'] = opts
	return out
}

// base_appender_snapshot — поля `BaseLogger` в порядке JS-объекта.
fn base_appender_snapshot(l BaseLogger) map[string]Dyn {
	mut opts := map[string]Dyn{}
	opts['createLogger'] = null_value()
	opts['level'] = l.opts.level
	mut out := map[string]Dyn{}
	out['opts'] = opts
	return out
}

// ── адаптеры appenders ──────────────────────────────────────────────────────
//
// Каждый адаптер хранит логгер по значению и проксирует методы в него.
// `kind_` — имя типа из конфига/реестра (в JS его знает сам класс).

struct BaseLoggerAppender {
pub mut:
	l     BaseLogger
	kind_ string
}

fn (mut a BaseLoggerAppender) init(factory Dyn) {
	a.l.init(factory)
}

fn (mut a BaseLoggerAppender) get_log_handler(bindings map[string]Dyn) ?LogHandler {
	return a.l.get_log_handler(bindings)
}

fn (mut a BaseLoggerAppender) get_log_level(mod string) ?string {
	return a.l.get_log_level(mod)
}

fn (mut a BaseLoggerAppender) stop() {
	a.l.stop()
}

fn (a BaseLoggerAppender) kind() string {
	return a.kind_
}

struct FormattedLoggerAppender {
pub mut:
	l     FormattedLogger
	kind_ string
}

fn (mut a FormattedLoggerAppender) init(factory Dyn) {
	a.l.init(factory)
}

fn (mut a FormattedLoggerAppender) get_log_handler(bindings map[string]Dyn) ?LogHandler {
	return a.l.get_log_handler(bindings)
}

fn (mut a FormattedLoggerAppender) get_log_level(mod string) ?string {
	return a.l.get_log_level(mod)
}

fn (mut a FormattedLoggerAppender) stop() {
	a.l.stop()
}

fn (a FormattedLoggerAppender) kind() string {
	return a.kind_
}

struct BunyanLoggerAppender {
pub mut:
	l     BunyanLogger
	kind_ string
}

fn (mut a BunyanLoggerAppender) init(factory Dyn) {
	a.l.init(factory)
}

fn (mut a BunyanLoggerAppender) get_log_handler(bindings map[string]Dyn) ?LogHandler {
	return a.l.get_log_handler(bindings)
}

fn (mut a BunyanLoggerAppender) get_log_level(mod string) ?string {
	return a.l.get_log_level(mod)
}

fn (mut a BunyanLoggerAppender) stop() {
	a.l.stop()
}

fn (a BunyanLoggerAppender) kind() string {
	return a.kind_
}

struct DebugLoggerAppender {
pub mut:
	l     DebugLogger
	kind_ string
}

fn (mut a DebugLoggerAppender) init(factory Dyn) {
	a.l.init(factory)
}

fn (mut a DebugLoggerAppender) get_log_handler(bindings map[string]Dyn) ?LogHandler {
	return a.l.get_log_handler(bindings)
}

fn (mut a DebugLoggerAppender) get_log_level(mod string) ?string {
	return a.l.get_log_level(mod)
}

fn (mut a DebugLoggerAppender) stop() {
	a.l.stop()
}

fn (a DebugLoggerAppender) kind() string {
	return a.kind_
}

struct Log4jsLoggerAppender {
pub mut:
	l     Log4jsLogger
	kind_ string
}

fn (mut a Log4jsLoggerAppender) init(factory Dyn) {
	a.l.init(factory)
}

fn (mut a Log4jsLoggerAppender) get_log_handler(bindings map[string]Dyn) ?LogHandler {
	return a.l.get_log_handler(bindings)
}

fn (mut a Log4jsLoggerAppender) get_log_level(mod string) ?string {
	return a.l.get_log_level(mod)
}

fn (mut a Log4jsLoggerAppender) stop() {
	a.l.stop()
}

fn (a Log4jsLoggerAppender) kind() string {
	return a.kind_
}

struct PinoLoggerAppender {
pub mut:
	l     PinoLogger
	kind_ string
}

fn (mut a PinoLoggerAppender) init(factory Dyn) {
	a.l.init(factory)
}

fn (mut a PinoLoggerAppender) get_log_handler(bindings map[string]Dyn) ?LogHandler {
	return a.l.get_log_handler(bindings)
}

fn (mut a PinoLoggerAppender) get_log_level(mod string) ?string {
	return a.l.get_log_level(mod)
}

fn (mut a PinoLoggerAppender) stop() {
	a.l.stop()
}

fn (a PinoLoggerAppender) kind() string {
	return a.kind_
}

struct DatadogLoggerAppender {
pub mut:
	l     DatadogLogger
	kind_ string
}

fn (mut a DatadogLoggerAppender) init(factory Dyn) {
	a.l.init(factory)
}

fn (mut a DatadogLoggerAppender) get_log_handler(bindings map[string]Dyn) ?LogHandler {
	return a.l.get_log_handler(bindings)
}

fn (mut a DatadogLoggerAppender) get_log_level(mod string) ?string {
	return a.l.get_log_level(mod)
}

fn (mut a DatadogLoggerAppender) stop() {
	a.l.stop()
}

fn (a DatadogLoggerAppender) kind() string {
	return a.kind_
}


struct ConsoleLoggerAppender {
pub mut:
	l     ConsoleLogger
	kind_ string
}

fn (mut a ConsoleLoggerAppender) init(factory Dyn) {
	a.l.console_init(factory)
}

fn (mut a ConsoleLoggerAppender) get_log_handler(bindings map[string]Dyn) ?LogHandler {
	return a.l.get_console_log_handler(bindings)
}

fn (mut a ConsoleLoggerAppender) get_log_level(mod string) ?string {
	return a.l.get_log_level(mod)
}

fn (mut a ConsoleLoggerAppender) stop() {
	a.l.stop()
}

fn (a ConsoleLoggerAppender) kind() string {
	return a.kind_
}

struct FileLoggerAppender {
pub mut:
	l     FileLogger
	kind_ string
}

fn (mut a FileLoggerAppender) init(factory Dyn) {
	a.l.file_init(factory)
}

fn (mut a FileLoggerAppender) get_log_handler(bindings map[string]Dyn) ?LogHandler {
	return a.l.get_file_log_handler(bindings)
}

fn (mut a FileLoggerAppender) get_log_level(mod string) ?string {
	return a.l.get_log_level(mod)
}

fn (mut a FileLoggerAppender) stop() {
	a.l.file_stop() or {}
}

fn (a FileLoggerAppender) kind() string {
	return a.kind_
}

struct WinstonLoggerAppender {
pub mut:
	l     WinstonLogger
	kind_ string
}

fn (mut a WinstonLoggerAppender) init(factory Dyn) {
	a.l.init(factory)
}

fn (mut a WinstonLoggerAppender) get_log_handler(bindings map[string]Dyn) ?LogHandler {
	return a.l.get_log_handler(bindings)
}

fn (mut a WinstonLoggerAppender) get_log_level(mod string) ?string {
	return a.l.get_log_level(mod)
}

fn (mut a WinstonLoggerAppender) stop() {
	a.l.stop()
}

fn (a WinstonLoggerAppender) kind() string {
	return a.kind_
}

// new_logger_appender — завернуть готовый логгер в appender.
//
// `kind` — имя типа из конфига (`Console`, `Formatted`, ...); оно нужно только
// для `kind()` и диагностики. Незавернутый тип — ошибка конфигурации
// (TODO(port): добавить `ConsoleLogger`/`FileLogger`/`WinstonLogger`, когда
// появятся их файлы).
pub fn new_logger_appender(kind string, logger Dyn) !LoggerAppender {
	if logger is ConsoleLogger {
		return ConsoleLoggerAppender{
			l:     logger
			kind_: kind
		}
	}
	if logger is FileLogger {
		return FileLoggerAppender{
			l:     logger
			kind_: kind
		}
	}
	if logger is WinstonLogger {
		return WinstonLoggerAppender{
			l:     logger
			kind_: kind
		}
	}
	if logger is FormattedLogger {
		return FormattedLoggerAppender{
			l:     logger
			kind_: kind
		}
	}
	if logger is BaseLogger {
		return BaseLoggerAppender{
			l:     logger
			kind_: kind
		}
	}
	if logger is BunyanLogger {
		return BunyanLoggerAppender{
			l:     logger
			kind_: kind
		}
	}
	if logger is DebugLogger {
		return DebugLoggerAppender{
			l:     logger
			kind_: kind
		}
	}
	if logger is Log4jsLogger {
		return Log4jsLoggerAppender{
			l:     logger
			kind_: kind
		}
	}
	if logger is PinoLogger {
		return PinoLoggerAppender{
			l:     logger
			kind_: kind
		}
	}
	if logger is DatadogLogger {
		return DatadogLoggerAppender{
			l:     logger
			kind_: kind
		}
	}
	return IError(invalid_logger_value_error(typeof(logger).name))
}

// logger_instance_kind — имя типа для готового логгера (обратная операция
// к `new_logger_appender`; используется, когда в `init`/`append` пришёл
// экземпляр, а не конфиг).
fn logger_instance_kind(v Dyn) string {
	if v is ConsoleLogger {
		return 'Console'
	}
	if v is FileLogger {
		return 'File'
	}
	if v is WinstonLogger {
		return 'Winston'
	}
	if v is FormattedLogger {
		return 'Formatted'
	}
	if v is BaseLogger {
		return 'Base'
	}
	if v is BunyanLogger {
		return 'Bunyan'
	}
	if v is DatadogLogger {
		return 'Datadog'
	}
	if v is DebugLogger {
		return 'Debug'
	}
	if v is Log4jsLogger {
		return 'Log4js'
	}
	if v is PinoLogger {
		return 'Pino'
	}
	return typeof(v).name
}

// Logger — логгер с биндингами и обработчиками (JS: анонимный объект из
// `getLogger`, у которого методы уровней заменяются на `noop`, если
// обработчиков нет).
//
// В V `noop`-подмены нет: `log()` просто ничего не делает при пустом списке
// обработчиков. `on_new_log_entry` вызывается до обработчиков, как в JS.
@[heap]
pub struct Logger {
pub mut:
	// bindings — `nodeID`/`ns`/`mod` (и `default_bindings` фабрики).
	bindings map[string]Dyn
	// handlers — обработчики appenders (JS: `logHandlers`).
	handlers []LogHandler
	// appenders — appenders фабрики на момент создания логгера
	// (JS: `logger.appenders`).
	appenders []LoggerAppender
	// on_new_log_entry — хук middleware `newLogEntry`.
	on_new_log_entry ?NewLogEntryFn
}

// log — запись сообщения уровня `level` (JS: метод уровня в `getLogger`).
pub fn (mut l Logger) log(level string, args []Dyn) {
	if hook := l.on_new_log_entry {
		hook(level, args, l.bindings)
	}
	for handler in l.handlers {
		handler(level, args)
	}
}

// fatal — сообщение уровня `fatal`.
pub fn (mut l Logger) fatal(msg string) {
	l.log('fatal', [Dyn(msg)])
}

// error — сообщение уровня `error`.
pub fn (mut l Logger) error(msg string) {
	l.log('error', [Dyn(msg)])
}

// warn — сообщение уровня `warn`.
pub fn (mut l Logger) warn(msg string) {
	l.log('warn', [Dyn(msg)])
}

// info — сообщение уровня `info`.
pub fn (mut l Logger) info(msg string) {
	l.log('info', [Dyn(msg)])
}

// debug — сообщение уровня `debug`.
pub fn (mut l Logger) debug(msg string) {
	l.log('debug', [Dyn(msg)])
}

// trace — сообщение уровня `trace`.
pub fn (mut l Logger) trace(msg string) {
	l.log('trace', [Dyn(msg)])
}

// has_handlers — есть ли у логгера обработчики.
pub fn (l &Logger) has_handlers() bool {
	return l.handlers.len > 0
}

// is_noop — логгер ничего не делает (в JS методы заменены на `noop`).
pub fn (l &Logger) is_noop() bool {
	return l.handlers.len == 0 && l.on_new_log_entry == none
}

// BrokerLogLevelRef — контракт брокера, отдающий уровень журналирования
// (порт `broker.options.logLevel`).
//
// TODO(port): заменить на `&ServiceBroker` и поле `options`, когда появится
// `broker.v`; пока уровень читается из `map[string]Dyn`-брокера или из этого
// интерфейса.
pub interface BrokerLogLevelRef {
	ref_log_level() string
}

// LoggerCallerInfo — информация о вызывающем коде (JS: результат
// `getCallerFromStack`).
pub struct LoggerCallerInfo {
pub mut:
	filename      string
	line_number   int
	column_number int
	method_name   string
	function_name string
}

// LoggerFactory — фабрика логгеров (порт класса `LoggerFactory`).
@[heap]
pub struct LoggerFactory {
pub mut:
	// broker — брокер (в JS — объект `ServiceBroker`; в V — `Dyn`).
	broker Dyn
	// appenders — подключённые логгеры (JS: `this.appenders`).
	appenders []LoggerAppender
	// cache — кеш логгеров по ключу биндингов (JS: `this.cache` — `Map`).
	cache map[string]&Logger
	// opts — последние переданные опции `init` (JS: `this.opts`).
	opts Dyn
	// default_level — уровень, если у брокера его нет (JS: `"info"`).
	default_level string
	// default_bindings — умолчания биндингов (опция 0.14
	// `defaultOptions.bindings`); подмешиваются в `get_logger`.
	default_bindings map[string]Dyn
	// auto_replace_console_log — опция 0.14; в V ничего не подменяет
	// (нет глобального `console`), см. TODO(port) в шапке.
	auto_replace_console_log bool
	// new_log_entry — хук middleware `newLogEntry` (в JS берётся из
	// `broker.middlewares.registeredHooks`).
	new_log_entry ?NewLogEntryFn
	// index — реестр провайдеров логгеров (`loggers_index.v`).
	index LoggerIndex
}

// new_logger_factory — создать фабрику (JS: `new LoggerFactory(broker)`).
//
// Значения по умолчанию: уровень `"info"`, пустые appenders/кеш/биндинги,
// `auto_replace_console_log = false` (в 0.14 умолчание было `true`, но в V
// подменять нечего — см. шапку).
pub fn new_logger_factory(broker Dyn) LoggerFactory {
	return LoggerFactory{
		broker:                   broker
		appenders:                []LoggerAppender{}
		cache:                    map[string]&Logger{}
		opts:                     Dyn(0)
		default_level:            'info'
		default_bindings:         map[string]Dyn{}
		auto_replace_console_log: false
		new_log_entry:            none
		index:                    new_logger_index()
	}
}

// ref_broker — брокер фабрики (порт `loggerFactory.broker`; метод нужен
// контракту `LoggerFactoryRef` из `loggers_base.v`).
pub fn (f &LoggerFactory) ref_broker() Dyn {
	return f.broker
}

// global_log_level — уровень по умолчанию (JS: `broker.options.logLevel || "info"`).
pub fn (f &LoggerFactory) global_log_level() string {
	lvl := logger_broker_level(f.broker)
	if lvl != '' {
		return lvl
	}
	if f.default_level != '' {
		return f.default_level
	}
	return 'info'
}

// logger_broker_level — `broker.options.logLevel` из Dyn-брокера.
//
// Поддерживаются: контракт `BrokerLogLevelRef`, карта брокера с
// `options.logLevel`/`options.log_level` и верхнеуровневый `logLevel`.
fn logger_broker_level(broker Dyn) string {
	if broker is BrokerLogLevelRef {
		lvl := broker.ref_log_level()
		if lvl != '' {
			return lvl
		}
	}
	if broker is map[string]Dyn {
		if opts := broker['options'] {
			if opts is map[string]Dyn {
				if 'logLevel' in opts {
					s := as_string(opts['logLevel'])
					if s != '' {
						return s
					}
				}
				if 'log_level' in opts {
					s := as_string(opts['log_level'])
					if s != '' {
						return s
					}
				}
			}
		}
		if 'logLevel' in broker {
			s := as_string(broker['logLevel'])
			if s != '' {
				return s
			}
		}
	}
	return ''
}

// is_compact_value — `_.compact` из JS: отбрасывает «пустые» значения
// (`false`, `""`, `0`, пустые карту/массив, `null`).
fn is_compact_value(v Dyn) bool {
	if v is bool {
		return v
	}
	if v is string {
		return v != ''
	}
	if v is int {
		return v != 0
	}
	if v is i64 {
		return v != 0
	}
	if v is f64 {
		return v != 0.0
	}
	if v is map[string]Dyn {
		return v.len > 0
	}
	if v is []Dyn {
		return v.len > 0
	}
	return true
}

// init — инициализация фабрики (порт `init(opts)`).
//
// Ветки как в JS:
//   * `false`/`0` — без appenders;
//   * `true` — логгер по умолчанию (`create_default_logger`);
//   * строка — тип логгера (`'Console'`, `'formatted'`, ...);
//   * `[]Dyn` — список конфигов (строки, карты `{type, options}`, экземпляры);
//   * карта — один конфиг `{type, options}`.
//
// После сборки каждый appender инициализируется фабрикой (JS:
// `appenders.forEach(app => app.init(this))`). Кеш логгеров, как и в JS,
// не сбрасывается — новый `init` обычно вызывают до первого `get_logger`.
pub fn (mut f LoggerFactory) init(opts Dyn) ! {
	f.opts = opts
	global_level := f.global_log_level()
	mut list := []LoggerAppender{}
	if opts is bool {
		if opts {
			list << f.create_default_logger()
		}
	} else if opts is string {
		if opts != '' {
			list << f.appender_from_config(Dyn(opts), global_level)!
		}
	} else if opts is []Dyn {
		for item in opts {
			if !is_compact_value(item) {
				continue
			}
			list << f.appender_from_config(item, global_level)!
		}
	} else if opts is map[string]Dyn {
		// Смарткаст `opts` в `map[string]Dyn` + `Dyn(opts)` даёт битый C
		// (`incompatible type for argument 2 ... have 'map'`); упаковка через
		// отдельную функцию работает.
		list << f.appender_from_config(logger_dyn_of_map(opts), global_level)!
	}
	f.appenders = list
	for i in 0 .. f.appenders.len {
		mut appender := f.appenders[i]
		appender.init(Dyn(&f))
	}
}

// stop — остановить все appenders (JS: `Promise.all(appenders.map(a => a.stop()))`;
// в V промисов нет — вызовы синхронные).
pub fn (mut f LoggerFactory) stop() {
	for i in 0 .. f.appenders.len {
		mut appender := f.appenders[i]
		appender.stop()
	}
}

// create_default_logger — логгер по умолчанию (`Console`).
//
// Порт `createDefaultLogger` (0.14); в 0.15 то же самое делает ветка
// `init(true)`. Провайдер берётся из реестра (`index`), поэтому
// зарегистрированный пользователем `Console` будет использован.
pub fn (f &LoggerFactory) create_default_logger() LoggerAppender {
	mut opts := map[string]Dyn{}
	opts['level'] = Dyn(f.global_log_level())
	res := f.index.create('Console', opts) or {
		return BaseLoggerAppender{
			l:     new_base_logger(default_logger_opts())
			kind_: 'Base'
		}
	}
	return new_logger_appender('Console', res.value) or {
		BaseLoggerAppender{
			l:     new_base_logger(default_logger_opts())
			kind_: 'Base'
		}
	}
}

// logger_dyn_of_map — упаковка карты в `Dyn` в обход смарткаста.
fn logger_dyn_of_map(m map[string]Dyn) Dyn {
	return Dyn(m)
}

// appender_from_config — собрать appender из одного элемента конфига.
//
// Строка и карта `{type, options}` разрешаются через реестр (порт
// `Loggers.resolve`), готовый экземпляр заворачивается в адаптер.
fn (mut f LoggerFactory) appender_from_config(v Dyn, global_level string) !LoggerAppender {
	if v is string {
		return f.appender_from_resolved(logger_string_config(v, global_level))
	}
	if v is map[string]Dyn {
		return f.appender_from_resolved(logger_config_with_level(v, global_level))
	}
	return new_logger_appender(logger_instance_kind(v), v)
}

// appender_from_resolved — создать логгер по конфигу `{type, options}` и
// завернуть его в appender.
fn (mut f LoggerFactory) appender_from_resolved(cfg map[string]Dyn) !LoggerAppender {
	typ := index_value_name(cfg['type'] or { Dyn('') })
	res := f.index.resolve(cfg)!
	kind := logger_canonical_name(typ) or { typ }
	return new_logger_appender(kind, res.value)
}

// logger_string_config — строка конфига → `{type, options: {level}}`
// (JS: `{ type: o, options: { level: globalLogLevel } }`).
fn logger_string_config(name string, global_level string) map[string]Dyn {
	mut options := map[string]Dyn{}
	options['level'] = Dyn(global_level)
	mut cfg := map[string]Dyn{}
	cfg['type'] = Dyn(name)
	cfg['options'] = Dyn(options)
	return cfg
}

// logger_config_with_level — карта конфига → `{type, options}` с уровнем по
// умолчанию (JS: `_.defaultsDeep({}, o, { options: { level: globalLogLevel } })`:
// явный `options.level` побеждает).
fn logger_config_with_level(cfg map[string]Dyn, global_level string) map[string]Dyn {
	mut out := map[string]Dyn{}
	for k, v in cfg {
		out[k] = v
	}
	mut options := map[string]Dyn{}
	if o := cfg['options'] {
		if o is map[string]Dyn {
			for k, v in o {
				options[k] = v
			}
		}
	}
	if !('level' in options) {
		options['level'] = Dyn(global_level)
	}
	out['options'] = Dyn(options)
	return out
}

// append — добавить appender по конфигу и вернуть его (расширение порта;
// в JS appenders.push + `init` вызывали вручную).
//
// Кеш логгеров сбрасывается: уже выданные логгеры остаются со старым набором
// обработчиков, а новые соберутся заново.
pub fn (mut f LoggerFactory) append(v Dyn) !LoggerAppender {
	global_level := f.global_log_level()
	appender := f.appender_from_config(v, global_level)!
	mut a := appender
	a.init(Dyn(&f))
	f.appenders << a
	f.cache.clear()
	return a
}

// append_appender — добавить готовый appender (расширение порта).
pub fn (mut f LoggerFactory) append_appender(appender LoggerAppender) {
	mut a := appender
	a.init(Dyn(&f))
	f.appenders << a
	f.cache.clear()
}

// get_bindings_key — ключ кеша по биндингам (порт `getBindingsKey`):
// `"nodeID|ns|mod"`, отсутствующее поле — пустая часть, нет биндингов — `""`.
pub fn (f &LoggerFactory) get_bindings_key(bindings map[string]Dyn) string {
	// В JS проверка `if (!bindings) return ""` срабатывает только на
	// `undefined`/`null`: пустой объект даёт `"||"` (три `undefined`,
	// склеенные разделителем). Карта V не может быть «не задана», поэтому
	// пустая карта здесь — это `{}` из JS, а не отсутствие биндингов.
	_ = f
	mut keys := []string{cap: 3}
	keys << 'nodeID'
	keys << 'ns'
	keys << 'mod'
	mut parts := []string{cap: 3}
	for key in keys {
		if key in bindings {
			parts << as_string(bindings[key])
		} else {
			parts << ''
		}
	}
	return parts.join('|')
}

// merged_bindings — биндинги логгера: `default_bindings` + явные (явные
// побеждают; опция 0.14 `defaultOptions.bindings`).
fn (f &LoggerFactory) merged_bindings(bindings map[string]Dyn) map[string]Dyn {
	mut merged := f.default_bindings.clone()
	for k, v in bindings {
		merged[k] = v
	}
	return merged
}

// get_logger — логгер для биндингов (порт `getLogger`).
//
// Один логгер на ключ биндингов (кеш), обработчики собираются из appenders
// (JS: `_.compact(appenders.map(app => app.getLogHandler(bindings)))`).
pub fn (mut f LoggerFactory) get_logger(bindings map[string]Dyn) &Logger {
	key := f.get_bindings_key(bindings)
	if cached := f.cache[key] {
		return cached
	}
	merged := f.merged_bindings(bindings)
	mut handlers := []LogHandler{}
	for i in 0 .. f.appenders.len {
		mut appender := f.appenders[i]
		if handler := appender.get_log_handler(merged) {
			handlers << handler
		}
	}
	mut logger := &Logger{
		bindings:         merged
		handlers:         handlers
		appenders:        f.appenders.clone()
		on_new_log_entry: f.new_log_entry
	}
	f.cache[key] = logger
	return logger
}

// get_log_handler — объединённый обработчик всех appenders (расширение порта:
// в JS он собирается внутри `getLogger`). `none` — нет ни одного обработчика.
pub fn (mut f LoggerFactory) get_log_handler(bindings map[string]Dyn) ?LogHandler {
	mut handlers := []LogHandler{}
	for i in 0 .. f.appenders.len {
		mut appender := f.appenders[i]
		if handler := appender.get_log_handler(bindings) {
			handlers << handler
		}
	}
	if handlers.len == 0 {
		return none
	}
	return LogHandler(fn [handlers] (level string, args []Dyn) {
		for handler in handlers {
			handler(level, args)
		}
	})
}

// get_log_level — уровень для модуля по appenders (расширение порта; в JS
// уровень отдаёт конкретный логгер).
//
// Опрошенные appenders идут в порядке подключения; если ни один не дал
// уровень, от последнего сегмента модуля отбрасывается хвост:
// `a.b.c` → `a.b` → `a` (наследование уровня модуля). `none` — уровень не
// задан нигде, включая корень.
pub fn (f &LoggerFactory) get_log_level(mod string) ?string {
	mut m := mod
	for {
		for i in 0 .. f.appenders.len {
			mut appender := f.appenders[i]
			if lvl := appender.get_log_level(m) {
				return lvl
			}
		}
		idx := m.last_index('.') or { -1 }
		if idx <= 0 {
			break
		}
		m = m[..idx]
	}
	return none
}

// levels — порядок уровней (порт статического `Loggers.LEVELS`).
pub fn (f &LoggerFactory) levels() []string {
	return logger_levels.clone()
}

// replace_logger — заменить логгер в кеше для биндингов (в JS кеш меняли
// напрямую: `factory.cache.set(key, logger)`).
pub fn (mut f LoggerFactory) replace_logger(bindings map[string]Dyn, logger &Logger) &Logger {
	f.cache[f.get_bindings_key(bindings)] = logger
	return logger
}

// set_new_log_entry — задать хук `newLogEntry` (в JS — из
// `broker.middlewares.registeredHooks`). Кеш сбрасывается, чтобы новые
// логгеры получили хук.
pub fn (mut f LoggerFactory) set_new_log_entry(hook ?NewLogEntryFn) {
	f.new_log_entry = hook
	f.cache.clear()
}

// get_caller_from_stack — вызывающий код (порт `getCallerFromStack`).
//
// В JS это V8 `CallSite` (`Error.prepareStackTrace`); в V такого API нет,
// поэтому метод возвращает `none`. Файл и строку дают `@FILE`/`@LINE`.
pub fn (f &LoggerFactory) get_caller_from_stack() ?LoggerCallerInfo {
	return none
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &Logger) str() string {
	return 'Logger'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &LoggerFactory) str() string {
	return 'LoggerFactory'
}
