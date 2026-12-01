module vanadium

// Фикстуры для тестов `vanadium/logger_factory.v` (порт `src/logger-factory.js`).
// Лежат отдельным НЕ-тестовым файлом: тесты разбиты на три файла
// (logger_factory_test.v, _wiring_test.v, _hooks_test.v), потому что 30 тестов
// в одном не влезают в лимит памяти компилятора V 0.5.2 (autostr-взрыв на
// структурах с Dyn-полями), а дублировать объявления в трёх файлах нельзя —
// на повторно объявленных символах компилятор падает в
// lower_remaining_match_subtree. В боевой сборке вырезается `-skip-unused`.

// LfLevelProbe — брокер с контрактом `BrokerLogLevelRef`
// (JS: `broker.options.logLevel`).
struct LfLevelProbe {
	level string
}

fn (p &LfLevelProbe) ref_log_level() string {
	return p.level
}

// LfHookProbe — приёмник вызовов хука `newLogEntry`.
@[heap]
struct LfHookProbe {
mut:
	level    string
	args     []Dyn
	mod      string
	calls    int
}

// str — обязателен: без него V генерирует __v3_autostr для структуры, а для
// поля `[]Dyn` раскрывает ВСЕ реализации `Dyn` в пакете (это стоило 15.6 ГБ
// памяти компилятора на самом пакете; см. vanadium/zz_str_overrides.v).
fn (x &LfHookProbe) str() string {
	return 'LfHookProbe'
}

// lf_bindings — биндинги логгера.
fn lf_bindings(node_id string, ns string, mod string) map[string]Dyn {
	mut b := map[string]Dyn{}
	b['nodeID'] = Dyn(node_id)
	b['ns'] = Dyn(ns)
	b['mod'] = Dyn(mod)
	return b
}

// lf_map — карта Dyn из пар ключ/значение.
fn lf_map(pairs map[string]Dyn) map[string]Dyn {
	mut m := map[string]Dyn{}
	for k, v in pairs {
		m[k] = v
	}
	return m
}

// lf_config — конфиг логгера `{type, options}`.
fn lf_config(typ string, options map[string]Dyn) map[string]Dyn {
	mut cfg := map[string]Dyn{}
	cfg['type'] = Dyn(typ)
	cfg['options'] = Dyn(options)
	return cfg
}

// lf_memory_logger — `FormattedLogger` с уровнем `level`, пишущий в `sink`.
fn lf_memory_logger(level string, sink &MemoryLoggerSink) FormattedLogger {
	mut l := new_formatted_logger(FormattedLoggerOpts{
		level: Dyn(level)
	})
	l.set_sink(sink)
	return l
}

// lf_same — идентичность двух логгеров по указателю.
// Сравнивать `&Logger` через `==` нельзя: V делает глубокое сравнение полей,
// а `map[string]Dyn`/`[]LogHandler` заставляют его сгенерировать сравнение для
// ВСЕХ реализаций `Dyn` — сборка теста раздувается до 7 ГБ памяти.
fn lf_same(a &Logger, b &Logger) bool {
	return unsafe { voidptr(a) == voidptr(b) }
}
