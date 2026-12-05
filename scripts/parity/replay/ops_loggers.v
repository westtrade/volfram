module main

import strings
import volfram

// Группа `logger-factory.js` и `loggers/*`: фабрика логгеров и сами логгеры.
//
// Модули `loggers/index.js` — реэкспорт (`exports.Base = require("./base")`),
// поэтому те же операции приходят под двумя именами и должны давать один
// результат. Методы экземпляров (`#`) получают снимок получателя в `self`.
const group_loggers_mods = ['logger-factory.js', 'loggers/index.js', 'loggers/base.js', 'loggers/formatted.js', 'loggers/console.js', 'loggers/file.js', 'loggers/datadog.js', 'loggers/debug.js', 'loggers/bunyan.js', 'loggers/pino.js', 'loggers/winston.js', 'loggers/log4js.js']

// formatted_of — логгер с опциями из снимка получателя.
//
// `getNextColor`, `padLeft` и `render` зависят только от `opts`, поэтому
// состояние получателя (счётчики, sink) восстанавливать не нужно.
fn formatted_of(self volfram.Dyn) volfram.FormattedLogger {
	mut opts := volfram.FormattedLoggerOpts{
		level: volfram.Dyn('info')
	}
	if sm := map_of(self) {
		if o := map_of(sm['opts'] or { volfram.Dyn(0) }) {
			if 'colors' in o {
				opts.colors = bool_of(o['colors'])
			}
			if 'autoPadding' in o {
				opts.auto_padding = bool_of(o['autoPadding'])
			}
			if 'formatter' in o {
				opts.formatter = str_of(o['formatter'])
			}
			if 'moduleColors' in o {
				// Сначала в локальную переменную: внутри `is`-ветки V
				// подставляет конкретный тип и ломает конверсию в Dyn.
				mc := o['moduleColors']
				if mc is []volfram.Dyn {
					mut colors := []string{cap: mc.len}
					for c in mc {
						colors << str_of(c)
					}
					opts.module_colors = str_list_opt(colors)
				} else if mc is bool {
					opts.module_colors = dyn_opt(mc)
				}
			}
		}
	}
	mut l := volfram.new_formatted_logger(opts)
	// `getNextColor`/`padLeft`/`render` читают поля, которые заполняет
	// `ensure_ready`; конструктор этого не делает.
	l.init(volfram.Dyn(Undef{}))
	if sm := map_of(self) {
		// Имя поля — как в снимке JS-объекта (`maxPrefixLength`).
		if 'maxPrefixLength' in sm {
			l.max_prefix_length = int_of(sm['maxPrefixLength'])
		}
	}
	return l
}

// base_of — базовый логгер с уровнем из снимка получателя.
fn base_of(self volfram.Dyn) volfram.BaseLogger {
	mut opts := volfram.default_logger_opts()
	if sm := map_of(self) {
		if 'opts' in sm {
			if o := map_of(sm['opts']) {
				if 'level' in o {
					opts.level = o['level']
				}
			}
		}
	}
	return volfram.new_base_logger(opts)
}

// factory_of — фабрика с опциями из снимка получателя.
fn factory_of(self volfram.Dyn) volfram.LoggerFactory {
	mut f := volfram.LoggerFactory{
		broker: volfram.Dyn(Undef{})
		// Реестр провайдеров обязателен: без него `init(true)` падает с
		// `Logger type 'Console' is not available`, хотя Console в порте есть.
		index:  volfram.new_logger_index()
	}
	if sm := map_of(self) {
		if 'opts' in sm {
			f.opts = sm['opts']
		}
	}
	return f
}

// dyn_opt — упаковка Dyn в `?Dyn`.
//
// Прямое `field = v` для опционального поля интерфейса V 0.5.2 печатает
// сломанный инициализатор (`incompatible types ... 'void *' ... 'Array'`).
fn dyn_opt(v volfram.Dyn) ?volfram.Dyn {
	return v
}

// str_list_opt — список цветов в `?Dyn` (в `opts.module_colors` порт
// ожидает именно `[]string`, см. `FormattedLogger.ensure_ready`).
fn str_list_opt(items []string) ?volfram.Dyn {
	return items
}

// dyn_list — обёртка вокруг среза интерфейсов.
//
// Прямое `out['key'] = list` в V 0.5.2 печатает неверный инициализатор
// интерфейса (`incompatible types when initializing type 'void *' using type
// 'Array'`), поэтому конверсия спрятана за функцией с конкретным типом.
fn dyn_list(items []volfram.Dyn) volfram.Dyn {
	return items
}

// ansi_strip — снять ANSI-раскраску.
//
// Снимок эталона снимался не в TTY, поэтому `kleur.enabled === false` и
// `levelColorStr` там без escape-последовательностей. В порте цвета берутся
// прямо из `opts.colors`, поэтому для сверки раскраску надо снять.
fn ansi_strip(s string) string {
	mut out := strings.Builder{}
	mut i := 0
	for i < s.len {
		if s[i] == `\x1b` && i + 1 < s.len && s[i + 1] == `[` {
			i += 2
			for i < s.len && s[i] != `m` {
				i++
			}
			i++
			continue
		}
		out.write_u8(s[i])
		i++
	}
	return out.str()
}

// appender_snapshots — снимки подключённых логгеров.
//
// В JS appender — сам объект логгера, поэтому `LoggerFactory#init` отдаёт его
// поля (`{levelColorStr, maxPrefixLength, opts}` у `FormattedLogger`, `{opts}` у
// `BaseLogger`); имена типов здесь сверять не с чем.
fn appender_snapshots(appenders []volfram.LoggerAppender) []volfram.Dyn {
	mut out := []volfram.Dyn{cap: appenders.len}
	for a in appenders {
		mut snap := volfram.appender_logger_snapshot(a)
		if colors := snap['levelColorStr'] {
			if cm := map_of(colors) {
				mut plain := map[string]volfram.Dyn{}
				for k, v in cm {
					plain[k] = if v is string { volfram.Dyn(ansi_strip(v)) } else { v }
				}
				snap['levelColorStr'] = plain
			}
		}
		out << volfram.Dyn(snap)
	}
	return out
}

// logger_object_dyn — снимок объекта, который отдаёт `getLogger`.
//
// В JS (`references/moleculer/src/logger-factory.js:126-165`) это
// `{ fatal, error, warn, info, debug, trace, appenders }`: уровни — функции
// (`noop` либо замыкание над `logHandlers`), проводом они не едут и попадают
// в список `o`. Сверяется только `appenders`: пустой массив инстансов
// сериализуется как `[]`, непустой тоже уходит в `o` (элементы — классы).
fn logger_object_dyn(appenders volfram.Dyn) volfram.Dyn {
	mut out := map[string]volfram.Dyn{}
	if appenders is []volfram.Dyn {
		// Аппендеры едут в результат как есть: элементы — инстансы, поэтому
		// в снимке от них остаются только пустые карты со списком `o`
		// (`[], [{}, {}, {}]`), но длина списка сверяется.
		//
		// Копия в типизированную переменную обязательна: прямая запись
		// смарткаста в карту роняет cgen
		// (`src.c: invalid initializer ... *(Array*)(appenders._object)`).
		list := appenders
		out['appenders'] = volfram.Dyn(list)
	} else {
		out['appenders'] = dyn_list([]volfram.Dyn{})
	}
	return out
}

// op_loggers — диспетчер операций группы логгеров.
fn op_loggers(op string, args []volfram.Dyn, self volfram.Dyn) !volfram.Dyn {
	a0 := arg(args, 0)
	a1 := arg(args, 1)
	match op {
		// impl: logger-factory.js|LoggerFactory#getLogger
		'LoggerFactory#getLogger' {
			mut f := factory_of(self)
			bindings := map_of(a0) or { map[string]volfram.Dyn{} }
			// Кэш логгеров проверяется первым: `getLogger` отдаёт уже
			// созданный объект, даже если `appenders` с тех пор заменили
			// (`references/moleculer/src/logger-factory.js:126-128`; спека
			// ставит `loggerFactory.appenders = []`, а логгер с прежними
			// обработчиками остаётся в кэше).
			key := f.get_bindings_key(bindings)
			if sm := map_of(self) {
				if cached := sm['cache'] {
					if cm := map_of(cached) {
						if hit := cm[key] {
							return hit
						}
					}
				}
			}
			f.get_logger(bindings)
			mut appenders := volfram.Dyn(Undef{})
			if sm := map_of(self) {
				if ap := sm['appenders'] {
					appenders = ap
				}
			}
			return logger_object_dyn(appenders)
		}
		// impl: logger-factory.js|LoggerFactory#getBindingsKey
		'LoggerFactory#getBindingsKey' {
			f := factory_of(self)
			// `getBindingsKey(undefined)` в JS возвращает пустую строку;
			// пустой объект даёт `"||"`.
			if a0 is Undef || a0 is volfram.NullValue {
				return ''
			}
			bindings := map_of(a0) or { map[string]volfram.Dyn{} }
			return f.get_bindings_key(bindings)
		}
		// impl: logger-factory.js|LoggerFactory#init
		'LoggerFactory#init' {
			mut f := factory_of(self)
			f.init(a0)!
			mut out := map[string]volfram.Dyn{}
			out['appenders'] = dyn_list(appender_snapshots(f.appenders))
			mut cache := map[string]volfram.Dyn{}
			for k, _ in f.cache {
				cache[k] = volfram.Dyn(true)
			}
			out['cache'] = cache
			return out
		}
		// impl: loggers/formatted.js|FormattedLogger#getNextColor
		// impl: loggers/index.js|Formatted#getNextColor
		'FormattedLogger#getNextColor', 'Formatted#getNextColor' {
			l := formatted_of(self)
			return l.get_next_color(str_of(a0))
		}
		// impl: loggers/formatted.js|FormattedLogger#padLeft
		// impl: loggers/index.js|Formatted#padLeft
		'FormattedLogger#padLeft', 'Formatted#padLeft' {
			l := formatted_of(self)
			return l.pad_left(int_of(a0))
		}
		// impl: loggers/formatted.js|FormattedLogger#render
		// impl: loggers/index.js|Formatted#render
		'FormattedLogger#render', 'Formatted#render' {
			l := formatted_of(self)
			mut obj := map[string]string{}
			if m := map_of(a1) {
				for k, v in m {
					obj[k] = str_of(v)
				}
			}
			return l.render(str_of(a0), obj)
		}
		// impl: loggers/base.js|BaseLogger#getLogLevel
		// impl: loggers/index.js|Base#getLogLevel
		'BaseLogger#getLogLevel', 'Base#getLogLevel' {
			b := base_of(self)
			// Уровень `false` в карте — законное значение и возвращается как
			// `false`, поэтому берём вариант с `Dyn`, а не `?string`.
			return b.get_log_level_dyn(str_of(a0))
		}
		// impl: loggers/datadog.js|DatadogLogger#getTags
		// impl: loggers/index.js|Datadog#getTags
		'DatadogLogger#getTags', 'Datadog#getTags' {
			l := dd_logger_of(self)
			return volfram.Dyn(l.get_tags(dd_row_of(a0)))
		}
		// impl: loggers/base.js|BaseLogger#getLogHandler
		// impl: loggers/index.js|Base#getLogHandler
		'BaseLogger#getLogHandler', 'Base#getLogHandler' {
			// Эталон (`references/moleculer/src/loggers/base.js:139-149`)
			// возвращает обработчик из `opts.handler`; без него — `null`.
			// Сам обработчик — функция, проводом она не едет.
			b := base_of(self)
			_ = b.get_log_handler(map[string]volfram.Dyn{})
			return volfram.Dyn(volfram.null_value())
		}
		// impl: loggers/index.js|resolve
		'resolve' {
			// Эталон (`references/moleculer/src/loggers/index.js:resolve`) отдаёт
			// готовый логгер; своих перечислимых полей у него нет, поэтому
			// провод кодирует его как `null`.
			volfram.resolve_logger(a0) or { return error(err.msg()) }
			return volfram.Dyn(volfram.null_value())
		}
		else {
			return error('нет реализации: loggers|${op}')
		}
	}
}

// dd_logger_of — логгер Datadog с опциями из снимка получателя.
//
// В снимке `self.opts` есть всё, что читает `getTags`: `env`, `hostname`,
// `apiKey`, `ddSource`, `interval`. Поля-функции (`createLogger`,
// `objectPrinter`) проводом не едут и остаются пустыми.
fn dd_logger_of(self volfram.Dyn) volfram.DatadogLogger {
	mut opts := volfram.DatadogLoggerOpts{}
	if sm := map_of(self) {
		if o := map_of(sm['opts'] or { volfram.Dyn(0) }) {
			if 'env' in o {
				opts.env = str_of(o['env'])
			}
			if 'apiKey' in o {
				opts.api_key = str_of(o['apiKey'])
			}
			if 'hostname' in o {
				opts.hostname = str_of(o['hostname'])
			}
			if 'ddSource' in o {
				opts.dd_source = str_of(o['ddSource'])
			}
			if 'interval' in o {
				opts.interval = int_of(o['interval'])
			}
			if 'level' in o {
				opts.level = o['level']
			}
		}
	}
	return volfram.DatadogLogger{
		opts: opts
	}
}

// dd_row_of — запись очереди Datadog из аргумента `getTags(row)`.
fn dd_row_of(v volfram.Dyn) volfram.DatadogLogRow {
	mut row := volfram.DatadogLogRow{
		bindings: map[string]volfram.Dyn{}
	}
	if m := map_of(v) {
		if b := map_of(m['bindings'] or { volfram.Dyn(0) }) {
			row.bindings = b
		}
		row.level = str_of(m['level'] or { volfram.Dyn('') })
		row.msg = str_of(m['msg'] or { volfram.Dyn('') })
		row.ts = i64(int_of(m['ts'] or { volfram.Dyn(0) }))
	}
	return row
}

// is_nondeterministic_after_loggers — подмена, видимая только после вызова.
//
// Спека `references/moleculer/test/unit/logger-factory.spec.js:32` подменяет
// функцию модуля целиком: `Loggers.resolve = jest.fn(() => ({ init: mockInit }))`.
// Созданные так appenders — пустые объекты с одной функцией `init`, поэтому
// `LoggerFactory#init` в эталоне оставляет в них `{}` (а `init` уходит в `o`),
// тогда как порт разрешает настоящие логгеры и заполняет их поля. Воспроизвести
// это нечем: подмена живёт в модуле, а не в получателе.
// is_nondeterministic_wire_loggers — имя файла зависит от подменённых часов.
//
// Спека ставит `lolex.install()` и ждёт `moleculer-1970-01-01.log`
// (`references/moleculer/test/unit/loggers/file.spec.js:128-147`); в порте
// дата берётся из системного времени.
fn is_nondeterministic_wire_loggers(mod string, op string, self volfram.Dyn) bool {
	_ = mod
	_ = self
	return op == 'FileLogger#getFilename' || op == 'File#getFilename'
}

fn is_nondeterministic_after_loggers(mod string, op string, after volfram.Dyn) bool {
	if op != 'LoggerFactory#init' {
		return false
	}
	m := map_of(after) or { return false }
	appenders := m['appenders'] or { return false }
	items := as_arr(appenders) or { return false }
	for item in items {
		im := map_of(item) or { continue }
		// После `js_decode` пустой объект с одним функциональным полем — это
		// карта с единственным служебным ключом `__omitted`.
		if im.len == 1 && '__omitted' in im {
			return true
		}
	}
	return false
}

// is_nondeterministic_result_loggers — имя зарегистрировано только в спеке.
//
// `Loggers.register("MyCustom", MyLogger)` живёт в тесте
// (`references/moleculer/test/unit/loggers/index.spec.js`), провод её не несёт.
// Если порт имени не знает, а эталон вернул логгер — сверять нечего. Случай,
// когда JS бросил исключение, сюда не доходит: он разбирается раньше.
fn is_nondeterministic_result_loggers(mod string, op string, args []volfram.Dyn, want volfram.Dyn) bool {
	_ = mod
	_ = want
	if op != 'resolve' {
		return false
	}
	a0 := arg(args, 0)
	volfram.resolve_logger(a0) or { return true }
	return false
}
