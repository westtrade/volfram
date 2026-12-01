module vanadium

// Порт `src/strategies/round-robin.js` из MoleculerJS v0.15.2.
//
// RoundRobinStrategy выдаёт эндпоинты по кругу:
//
//   constructor(...) { super(...); this.counter = 0; }
//   select(list) {
//       if (this.counter >= list.length) this.counter = 0;
//       return list[this.counter++];
//   }
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * наследования нет: `RoundRobinStrategy` встраивает `StrategyBase`,
//     счётчик `counter` — обычное поле структуры;
//   * `select(list)` → `select_endpoint(list []Dyn, ctx Dyn) !AnyValue`;
//     счётчик меняется, поэтому получатель метода — `mut`;
//   * счётчик считается по списку **доступных** эндпоинтов: недоступные
//     (`Endpoint.state == false`) отбрасываются до выбора. В JS фильтрацию
//     делает `EndpointList`; здесь реестра нет, поэтому фильтр продублирован;
//   * пустой список: в JS `counter` сбрасывался бы в 0 и возвращался
//     `undefined`; здесь возвращается ошибка `NO_ENDPOINTS`, счётчик
//     сбрасывается в 0 (как и в JS);
//   * элементы списка — значения `Endpoint` (`Dyn(*ep)` /
//     `strategy_any_endpoint`), элементы другого типа проходят как есть.
//
// Общие хелперы стратегий — в `strategies_random.v`.

// RoundRobinStrategy — выбор эндпоинта по кругу.
pub struct RoundRobinStrategy {
	StrategyBase
pub mut:
	// counter — позиция следующего выбора (в JS `this.counter`).
	counter int
}

// new_round_robin_strategy — конструктор `new RoundRobinStrategy(registry, broker, opts)`.
pub fn new_round_robin_strategy(registry Dyn, broker Dyn, opts ?map[string]Dyn) RoundRobinStrategy {
	return RoundRobinStrategy{
		StrategyBase: new_strategy_base(registry, broker, opts)
		counter:      0
	}
}

// select_endpoint — следующий по кругу доступный эндпоинт.
pub fn (mut s RoundRobinStrategy) select_endpoint(list []Dyn, ctx Dyn) !AnyValue {
	_ = ctx
	available := strategy_available(list)
	// Reset counter — как в JS, до проверки на пустоту.
	if s.counter >= available.len {
		s.counter = 0
	}
	if available.len == 0 {
		return IError(strategy_no_endpoints_error())
	}
	item := available[s.counter]
	s.counter++
	return any_value(item)
}
