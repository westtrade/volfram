module vanadium

// Порт `src/strategies/random.js` из MoleculerJS v0.15.2.
//
// RandomStrategy выбирает случайный эндпоинт из списка:
//
//   select(list) { return list[random(0, list.length - 1)]; }
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * наследования нет: `RandomStrategy` встраивает `StrategyBase`;
//   * `select(list)` → `select_endpoint(list []Dyn, ctx Dyn) !AnyValue`
//     (`select` — ключевое слово V);
//   * пустой список в JS даёт `undefined`, здесь возвращается ошибка
//     `NO_ENDPOINTS`: молчаливый `undefined` в V невозможен без `?T`, а
//     вызывающему нужен признак «выбирать не из чего»;
//   * элементы списка — значения `Endpoint` (`Dyn(*ep)` или
//     `strategy_any_endpoint(ep)`): в V 0.5.2 нет `is &Endpoint`, поэтому
//     указатель в `Dyn` не распознать. Элементы другого типа (как в
//     JS-спеках: `{ a: "hello" }`) сохраняются как есть — стратегия
//     работает с любым списком;
//   * недоступные эндпоинты (`Endpoint.state == false`) отфильтровываются.
//     В JS список уже отфильтрован `EndpointList`, здесь реестра ещё нет,
//     поэтому фильтр продублирован (идемпотентно).
//
// Общие хелперы четырёх стратегий (`strategy_endpoint`, `strategy_available`,
// `strategy_int_opt`, `strategy_f64_opt`, `strategy_pick`,
// `strategy_any_endpoint`) объявлены в этом файле: random — самая простая
// стратегия, и так они гарантированно попадают в пакет вместе с ней.

// RandomStrategy — случайный выбор эндпоинта.
pub struct RandomStrategy {
	StrategyBase
}

// new_random_strategy — конструктор `new RandomStrategy(registry, broker, opts)`.
pub fn new_random_strategy(registry Dyn, broker Dyn, opts ?map[string]Dyn) RandomStrategy {
	return RandomStrategy{
		StrategyBase: new_strategy_base(registry, broker, opts)
	}
}

// select_endpoint — случайный доступный эндпоинт.
// `ctx` в оригинале не используется (сигнатура базовая).
pub fn (s &RandomStrategy) select_endpoint(list []Dyn, ctx Dyn) !AnyValue {
	_ = s
	_ = ctx
	available := strategy_available(list)
	if available.len == 0 {
		return IError(strategy_no_endpoints_error())
	}
	return any_value(strategy_pick(available))
}

// ---- общие хелперы стратегий ----

// strategy_any_endpoint — упаковать эндпоинт в `Dyn` для `select_endpoint`.
// Указатель в `Dyn` в V 0.5.2 не распознаётся (`is &Endpoint` не парсится),
// поэтому в список кладётся значение; `node` внутри остаётся указателем,
// так что метрики узла не копируются.
pub fn strategy_any_endpoint(ep &Endpoint) Dyn {
	return Dyn(*ep)
}

// strategy_endpoint — достать `Endpoint` из элемента списка.
// `none`, если элемент другого типа (например, произвольный объект из тестов
// оригинала или будущий ServiceItem).
fn strategy_endpoint(v Dyn) ?Endpoint {
	if v is Endpoint {
		return v
	}
	return none
}

// strategy_available — оставить доступные элементы.
// Недоступные `Endpoint` (state == false) отбрасываются; элементы других
// типов считаются доступными, чтобы стратегии работали с любым списком.
fn strategy_available(list []Dyn) []Dyn {
	mut out := []Dyn{cap: list.len}
	for item in list {
		if ep := strategy_endpoint(item) {
			if ep.is_available() {
				out << item
			}
		} else {
			out << item
		}
	}
	return out
}

// strategy_pick — случайный элемент непустого списка.
fn strategy_pick(list []Dyn) Dyn {
	return list[random_int(0, list.len - 1)]
}

// strategy_int_opt — целочисленная опция стратегии с значением по умолчанию.
// Понимает int/i64/f64: опции приходят из конфига, где число может быть любым.
fn strategy_int_opt(opts map[string]Dyn, key string, def int) int {
	v := opts[key] or { return def }
	if v is int {
		return v
	}
	if v is i64 {
		return int(v)
	}
	if v is f64 {
		return int(v)
	}
	return def
}

// strategy_f64_opt — вещественная опция стратегии с значением по умолчанию.
fn strategy_f64_opt(opts map[string]Dyn, key string, def f64) f64 {
	v := opts[key] or { return def }
	if v is f64 {
		return v
	}
	if v is int {
		return f64(v)
	}
	if v is i64 {
		return f64(v)
	}
	return def
}

// strategy_no_endpoints_error — ошибка «выбирать не из чего».
// В JS стратегии вернули бы `undefined` и вызов упал бы позже; явная ошибка
// диагностичнее.
fn strategy_no_endpoints_error() MoleculerError {
	return moleculer_error('No available endpoints', 500, 'NO_ENDPOINTS', map[string]Dyn{})
}
