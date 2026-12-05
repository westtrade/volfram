module volfram

// Порт `src/loggers/base.js` из MoleculerJS v0.15.2.
//
// BaseLogger — база всех логгеров: хранит опции (уровень журналирования и
// фабрику `createLogger`), умеет отдавать уровень для модуля (`getLogLevel`)
// и обработчик записи (`getLogHandler`, в базе — `null`). Конкретные
// транспорты (console/file/formatted/debug/pino/…) не портируются.
//
// Отличия от оригинала, неизбежные в V:
//   * наследования нет: конкретный логгер встраивает `BaseLogger` и реализует
//     свой `get_log_handler`; базовый, как и в JS, возвращает `none`;
//   * `this.Promise` (Promise брокера) отсутствует — V синхронный, `stop()`
//     просто ничего не делает; `init()` больше не тянет `broker.Promise`;
//   * `LoggerFactory` ещё не портирован, поэтому `init()` принимает `Dyn` и
//     достаёт брокера через необязательный контракт `LoggerFactoryRef`
//     (метод с префиксом `ref_`, чтобы не конфликтовать с полями будущего
//     `LoggerFactory`: `broker`, `logger`, `cache`). TODO(port): сузить
//     `logger_factory`/`broker` до `&LoggerFactory`/`&ServiceBroker`, когда
//     появятся `logger_factory.v` и рабочий `broker.v`;
//   * `createLogger` — функция в JS; в V функции как значения в полях дают
//     битый C, поэтому это однометодный интерфейс `LogCreator`;
//   * `LEVELS` — статическое поле класса; в V — константа `logger_levels` и
//     метод `levels()`;
//   * добавлены (в JS живут в `logger-factory.js`/`formatted.js`):
//     `bindings` + `child()` (биндинги `nodeID`/`ns`/`mod`),
//     `get_bindings_key()` (ключ кеша фабрики), `set_level()`/`get_level()`
//     и `is_level_enabled()` — проверка «уровень сообщения не ниже
//     настроенного» (её делают наследники через `LEVELS.indexOf`);
//   * `level` может быть строкой или картой `модуль → уровень`; в JS это
//     `string | object`, в V — `Dyn` (проверки через `is`).

// logger_levels — порядок уровней от самого важного к самому подробному
// (JS: `BaseLogger.LEVELS`).
pub const logger_levels = ['fatal', 'error', 'warn', 'info', 'debug', 'trace']

// LogHandler — обработчик записи журнала (JS: `(level, args) => void`).
pub type LogHandler = fn (level string, args []Dyn)

// LogCreator — фабрика логгеров (JS: `opts.createLogger`).
// В V функции-значения в полях структур генерируют битый C, поэтому это
// однометодный интерфейс.
pub interface LogCreator {
	create(opts LoggerOpts) Dyn
}

// LoggerFactoryRef — минимальный контракт `LoggerFactory`, нужный базе:
// `init()` берёт из фабрики брокера (JS: `this.broker = loggerFactory.broker`).
// TODO(port): заменить на `&LoggerFactory` после порта `logger-factory.js`.
pub interface LoggerFactoryRef {
	ref_broker() Dyn
}

// LoggerOpts — опции логгера (JS: `LoggerOptions`).
pub struct LoggerOpts {
pub mut:
	// level — строка (`"debug"`) или карта `модуль → уровень`
	// (`{"DB": "trace", "**": "info"}`). По умолчанию `"info"`.
	level Dyn
	// create_logger — пользовательская фабрика (JS: `createLogger: null`).
	create_logger ?LogCreator
}

// default_logger_opts — умолчания JS: `{ level: "info", createLogger: null }`.
pub fn default_logger_opts() LoggerOpts {
	return LoggerOpts{
		level: Dyn('info')
	}
}

// BaseLogger — базовый логгер (JS: class BaseLogger).
pub struct BaseLogger {
pub mut:
	opts LoggerOpts
	// logger_factory/broker — ещё не портированные объекты (см. шапку).
	logger_factory Dyn
	broker         Dyn
	// bindings — биндинги логгера (`nodeID`, `ns`, `mod`), в JS их передают
	// в `getLogHandler(bindings)` и в `LoggerFactory.getLogger`.
	bindings map[string]Dyn
}

// new_base_logger — конструктор `new BaseLogger(opts)`.
// `_.defaultsDeep` из JS: отсутствующий/нестроковый уровень становится `info`.
pub fn new_base_logger(opts ?LoggerOpts) BaseLogger {
	mut o := default_logger_opts()
	if v := opts {
		o = v
		if !is_log_level_value(o.level) {
			o.level = Dyn('info')
		}
	}
	return BaseLogger{
		opts:           o
		logger_factory: Dyn(0)
		broker:         Dyn(0)
		bindings:       map[string]Dyn{}
	}
}

// is_log_level_value — значение годится в `level`: строка или карта.
fn is_log_level_value(v Dyn) bool {
	if v is string {
		return true
	}
	if v is map[string]Dyn {
		return true
	}
	return false
}

// init — инициализация логгера фабрикой (JS: `init(loggerFactory)`).
// В JS здесь ещё и `this.Promise = this.broker.Promise`; в V промисов нет.
pub fn (mut b BaseLogger) init(logger_factory Dyn) {
	b.logger_factory = logger_factory
	if logger_factory is LoggerFactoryRef {
		b.broker = logger_factory.ref_broker()
	}
}

// stop — остановка логгера. В JS возвращает `Promise.resolve()`; в V — no-op.
pub fn (b &BaseLogger) stop() {
}

// levels — порядок уровней (JS: статическое `BaseLogger.LEVELS`).
pub fn (b &BaseLogger) levels() []string {
	return logger_levels.clone()
}

// get_log_level — уровень для модуля (JS: `getLogLevel(mod)`).
// `mod` приводится к верхнему регистру; строка возвращается как есть; для
// карты сначала ищется точный ключ, затем первый подходящий по `match`
// (кроме `"**"`), затем `"**"`. `none` — уровень не задан.
pub fn (b &BaseLogger) get_log_level(mod string) ?string {
	m := if mod != '' { mod.to_upper() } else { '' }
	level := b.opts.level
	if level is string {
		return level
	}
	if level is map[string]Dyn {
		// Порядок ключей в JS — порядок вставки; карта V неупорядочена,
		// поэтому ключи сортируются (детерминированный результат).
		mut keys := level.keys()
		keys.sort()
		// Точное совпадение. JS сравнивает `level[mod]` с `mod` в верхнем
		// регистре, то есть ключи карты ожидаются заглавными; расширение
		// порта: дополнительно принимаются ключи в любом регистре.
		for key in keys {
			if key.to_upper() == m {
				found := as_string(level[key])
				if found != '' {
					return found
				}
			}
		}
		for key in keys {
			if key != '**' {
				// `match` — ключевое слово V: в условии `if` его вызывать нельзя.
				matched := logger_match(m, key.to_upper())
				if matched {
					found := as_string(level[key])
					if found != '' {
						return found
					}
				}
			}
		}
		for key in keys {
			if key == '**' {
				found := as_string(level[key])
				if found != '' {
					return found
				}
			}
		}
	}
	return none
}

// get_log_level_dyn — как `get_log_level`, но сохраняет `false` в значении
// карты уровней: в JS `false` — законное значение, оно выключает модуль и
// возвращается из `getLogLevel` как есть, а не превращается в `null`
// (`references/moleculer/src/loggers/base.js:64-83`). `none` — уровня нет.
pub fn (b &BaseLogger) get_log_level_dyn(mod string) Dyn {
	m := if mod != '' { mod.to_upper() } else { '' }
	level := b.opts.level
	if level is string {
		return level
	}
	if level is map[string]Dyn {
		mut keys := level.keys()
		keys.sort()
		// Точное совпадение берётся только для «истинного» значения:
		// `if (level[mod]) return level[mod]` — пустая строка и `false`
		// проваливаются к поиску по шаблону.
		for key in keys {
			if key.to_upper() == m {
				lv := logger_level_value(level[key])
				if lv is string && lv != '' {
					return lv
				}
				if lv is bool && lv {
					return lv
				}
			}
		}
		for key in keys {
			if key != '**' && logger_match(m, key.to_upper()) {
				return logger_level_value(level[key])
			}
		}
		for key in keys {
			if key == '**' {
				return logger_level_value(level[key])
			}
		}
	}
	return null_value()
}

// logger_level_value — значение уровня из карты: строка или `false`;
// прочее (например, `null`) считается незаданным уровнем.
fn logger_level_value(v Dyn) Dyn {
	if v is string {
		return v
	}
	if v is bool {
		return Dyn(v)
	}
	return null_value()
}

// logger_match — обёртка над `match` из utils.v.
// Обходит падение `match` на шаблоне «prefix*», когда текст равен prefix:
// utils.v берёт `text[pattern.len..]` и выходит за границу строки
// (`substr(3, 2) out of bounds`). Такой текст шаблону соответствует.
fn logger_match(text string, pattern string) bool {
	if !pattern.contains('?') && pattern.ends_with('*') && text == pattern[..pattern.len - 1] {
		return true
	}
	return match(text, pattern)
}

// get_level — синоним `get_log_level` (удобство порта).
pub fn (b &BaseLogger) get_level(mod string) ?string {
	return b.get_log_level(mod)
}

// set_level — сменить уровень журналирования (расширение порта).
// Принимает строку или карту `модуль → уровень`; прочие значения игнорируются.
pub fn (mut b BaseLogger) set_level(level Dyn) bool {
	if !is_log_level_value(level) {
		return false
	}
	b.opts.level = level
	return true
}

// is_level_enabled — нужно ли писать сообщение уровня `level` при текущей
// настройке для модуля `mod`. В JS наследники сравнивают индексы в `LEVELS`
// (`typeIdx > levelIdx` → пропуск); здесь та же логика.
// Неизвестный уровень или незаданный уровень модуля → false.
pub fn (b &BaseLogger) is_level_enabled(level string, mod string) bool {
	if level !in logger_levels {
		return false
	}
	cfg := b.get_log_level_dyn(mod)
	// `false` — модуль выключен явно (`if (level === false) return false` в
	// наследниках, `references/moleculer/src/loggers/bunyan.js`).
	if cfg is bool {
		return false
	}
	if cfg !is string {
		return false
	}
	configured := cfg as string
	configured_idx := logger_levels.index(configured)
	if configured_idx < 0 {
		return false
	}
	return logger_levels.index(level) <= configured_idx
}

// get_log_handler — обработчик записи для биндингов (JS: `getLogHandler`).
// База, как и JS-класс, возвращает `none`: наследники переопределяют.
pub fn (b &BaseLogger) get_log_handler(bindings map[string]Dyn) ?LogHandler {
	_ = bindings
	return none
}

// child — логгер с дополнительными биндингами (расширение порта; в JS
// биндинги передаются в `LoggerFactory.getLogger(bindings)`).
// Исходный логгер не меняется: биндинги сливаются в копию.
pub fn (b &BaseLogger) child(bindings map[string]Dyn) BaseLogger {
	mut merged := b.bindings.clone()
	for k, v in bindings {
		merged[k] = v
	}
	return BaseLogger{
		opts:           b.opts
		logger_factory: b.logger_factory
		broker:         b.broker
		bindings:       merged
	}
}

// get_bindings_key — ключ кеша логгеров по биндингам
// (JS: `LoggerFactory.getBindingsKey`: `["nodeID","ns","mod"].map(...).join("|")`).
// Нет биндингов — пустая строка; отсутствующее поле даёт пустую часть.
pub fn (b &BaseLogger) get_bindings_key() string {
	if b.bindings.len == 0 {
		return ''
	}
	mut parts := []string{cap: 3}
	for key in ['nodeID', 'ns', 'mod'] {
		if key in b.bindings {
			parts << as_string(b.bindings[key])
		} else {
			parts << ''
		}
	}
	return parts.join('|')
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &LoggerOpts) str() string {
	return 'LoggerOpts'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &BaseLogger) str() string {
	return 'BaseLogger'
}
