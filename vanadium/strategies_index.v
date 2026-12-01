module vanadium

// Порт `src/strategies/index.js` из MoleculerJS v0.15.2.
//
// В оригинале это реестр классов стратегий балансировки:
//
//   const Strategies = { Base, RoundRobin, Random, CpuUsage, Latency, Shard };
//   function resolve(opt) { ... }        // строка / объект / экземпляр → КЛАСС
//   function register(name, value) { ... }
//
// `resolve` в JS возвращает **конструктор**, а не экземпляр: брокер потом сам
// делает `new StrategyClass(registry, broker, opts)`, потому что экземпляру
// нужны реестр и брокер.
//
// В V тип — не значение, поэтому конструктор вернуть нельзя. Роли разделены:
//   * `resolve_strategy(opt)` — порт `resolve`: возвращает КАНОНИЧЕСКОЕ ИМЯ
//     стратегии (`Dyn('RoundRobin')`) либо готовый экземпляр, если он передан;
//   * `new_strategy_by_name(name, registry, broker, opts)` — фабрика
//     экземпляра (то самое `new StrategyClass(...)`);
//   * `resolve_strategy_instance(opt, registry, broker)` — оба шага сразу:
//     именно это вызывает брокер;
//   * `strategy_names()` — известные имена по возрастанию;
//   * `is_strategy_instance(v)` — аналог `isPrototypeOf(Strategies.Base, opt)`.
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * наследования нет — конкретные стратегии встраивают `StrategyBase`,
//     «экземпляр» проверяется перечислением структур;
//   * `resolve` возвращает `!AnyValue`, а не `!Dyn`: структурированная ошибка
//     в `!Dyn` упаковывается как значение (см. `result.v`);
//   * ошибка неизвестного имени — `MoleculerError` с типом `INVALID_STRATEGY`
//     (в JS — `BrokerOptionsError`/`BROKER_OPTIONS_ERROR`); текст сообщения
//     дословный: `Invalid strategy type '<name>'.`;
//   * `register(name, value)` не перенесён: в V нет глобального изменяемого
//     реестра (см. TODO(port));
//
// Общий хелпер `index_value_name` (печать значения из конфига в тексте ошибки)
// объявлен в `serializers_index.v` — index-файлы всегда собираются вместе.
//   * `Shard` в JS подключён лениво (`require("./shard")`), здесь — обычная
//     ветка `match`.
//
// TODO(port): `register(name, value)` — пользовательские стратегии по имени.
// Понадобится реестр в `ServiceBroker`, глобальное состояние запрещено.

// strategy_names — имена, известные `resolve_strategy`, по возрастанию.
pub fn strategy_names() []string {
	mut names := []string{}
	names << 'Base'
	names << 'CpuUsage'
	names << 'Latency'
	names << 'Random'
	names << 'RoundRobin'
	names << 'Shard'
	return names
}

// strategy_canonical_name — каноническое имя по имени без учёта регистра
// (порт `getByName`).
fn strategy_canonical_name(name string) ?string {
	match name.to_lower() {
		'base' { return 'Base' }
		'cpuusage' { return 'CpuUsage' }
		'latency' { return 'Latency' }
		'random' { return 'Random' }
		'roundrobin' { return 'RoundRobin' }
		'shard' { return 'Shard' }
		else { return none }
	}
}

// is_strategy_instance — значение уже является стратегией
// (порт `Object.prototype.isPrototypeOf.call(Strategies.Base, opt)`).
pub fn is_strategy_instance(v Dyn) bool {
	return v is StrategyBase || v is RoundRobinStrategy || v is RandomStrategy
		|| v is CpuUsageStrategy || v is LatencyStrategy || v is ShardStrategy
}

// invalid_strategy_error — `Invalid strategy type '<name>'.`
fn invalid_strategy_error(name string) MoleculerError {
	return moleculer_error("Invalid strategy type '${name}'.", 500, 'INVALID_STRATEGY', {
		'type': Dyn(name)
	})
}

// strategy_options — `opt.options` из объекта конфига; для строки/экземпляра — none.
fn strategy_options(opt Dyn) ?map[string]Dyn {
	if opt is map[string]Dyn {
		if 'options' in opt {
			return as_map(opt['options'] or { Dyn(0) })
		}
	}
	return none
}

// resolve_strategy — порт `resolve(opt)`.
//
//   * готовый экземпляр стратегии возвращается как есть;
//   * строка — имя (`'RoundRobin'`, `'cpuusage'`, ...), без учёта регистра,
//     результат — каноническое имя;
//   * объект `{type, options}` — имя из `type` (по умолчанию `'RoundRobin'`);
//   * всё остальное (как и в JS) — `'RoundRobin'`.
//
// Ошибка: `INVALID_STRATEGY`, сообщение — `Invalid strategy type '<name>'.`
pub fn resolve_strategy(opt Dyn) !AnyValue {
	if is_strategy_instance(opt) {
		return any_value(opt)
	}
	if opt is string {
		name := strategy_canonical_name(opt) or { return IError(invalid_strategy_error(opt)) }
		return any_value(Dyn(name))
	}
	if opt is map[string]Dyn {
		// `opt.type || "RoundRobin"` из JS.
		typ := opt['type'] or { Dyn('RoundRobin') }
		if typ is string {
			name := strategy_canonical_name(typ) or {
				return IError(invalid_strategy_error(index_value_name(typ)))
			}
			return any_value(Dyn(name))
		}
		return IError(invalid_strategy_error(index_value_name(typ)))
	}
	return any_value(Dyn('RoundRobin'))
}

// new_strategy_by_name — создать стратегию по имени
// (`new StrategyClass(registry, broker, opts)`).
//
// Имя сравнивается без учёта регистра. Неизвестное имя — `INVALID_STRATEGY`.
pub fn new_strategy_by_name(name string, registry Dyn, broker Dyn, opts ?map[string]Dyn) !AnyValue {
	canonical := strategy_canonical_name(name) or {
		return IError(invalid_strategy_error(name))
	}
	match canonical {
		'Base' { return any_value(Dyn(new_strategy_base(registry, broker, opts))) }
		'RoundRobin' { return any_value(Dyn(new_round_robin_strategy(registry, broker, opts))) }
		'Random' { return any_value(Dyn(new_random_strategy(registry, broker, opts))) }
		'CpuUsage' { return any_value(Dyn(new_cpu_usage_strategy(registry, broker, opts))) }
		'Latency' { return any_value(Dyn(new_latency_strategy(registry, broker, opts))) }
		'Shard' { return any_value(Dyn(new_shard_strategy(registry, broker, opts))) }
		else { return IError(invalid_strategy_error(name)) }
	}
}

// resolve_strategy_instance — resolve + конструктор: то, что делает брокер
// (`new (Strategies.resolve(opt))(this.registry, this.broker, opt.options)`).
//
// Готовый экземпляр возвращается как есть (опции из `opt` не применяются —
// как и в JS, где `resolve` для экземпляра просто возвращает его).
pub fn resolve_strategy_instance(opt Dyn, registry Dyn, broker Dyn) !AnyValue {
	if is_strategy_instance(opt) {
		return any_value(opt)
	}
	resolved := resolve_strategy(opt)!
	name := as_string(resolved.value)
	if name == '' {
		return IError(invalid_strategy_error(index_value_name(opt)))
	}
	return new_strategy_by_name(name, registry, broker, strategy_options(opt))
}
