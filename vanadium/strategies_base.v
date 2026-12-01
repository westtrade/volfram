module vanadium

// Порт `src/strategies/base.js` из MoleculerJS.
//
// Базовая стратегия выбора эндпоинта. В JS это класс с полями registry,
// broker, opts и методом select(list, ctx), который наследники переопределяют.
//
// В V:
//   * `select` — ключевое слово, поэтому метод называется `select_endpoint`;
//   * наследования и виртуальных методов нет: конкретные стратегии
//     (random/latency/round-robin) встраивают StrategyBase и реализуют
//     `select_endpoint` сами; базовый метод, как и в JS, всегда возвращает
//     ошибку «Not implemented method!»;
//   * `Registry`, `ServiceBroker` и `Endpoint` ещё не портированы, поэтому
//     поля и список эндпоинтов имеют тип `Dyn`.
//
// TODO(port): заменить `Dyn` на `&Registry`, `&ServiceBroker`, `[]Endpoint`,
// когда будут готовы registry.v / broker.v / registry_endpoint.v.

// StrategyBase — базовый класс стратегий.
pub struct StrategyBase {
pub mut:
	registry Dyn
	broker   Dyn
	opts     map[string]Dyn
}

// new_strategy_base — конструктор `new BaseStrategy(registry, broker, opts)`.
// `opts || {}` из JS: отсутствующие опции дают пустую карту.
pub fn new_strategy_base(registry Dyn, broker Dyn, opts ?map[string]Dyn) StrategyBase {
	mut options := map[string]Dyn{}
	if o := opts {
		options = o.clone()
	}
	return StrategyBase{
		registry: registry
		broker:   broker
		opts:     options
	}
}

// select_endpoint — выбрать эндпоинт из списка. Базовая реализация всегда
// возвращает ошибку: наследники обязаны переопределить метод.
//
// Возвращается `!AnyValue`, а не `!Dyn`: в V 0.5.2 структурированная ошибка в
// `!Dyn` упаковывается как обычное значение и вызывающий видит успех.
pub fn (s &StrategyBase) select_endpoint(list []Dyn, ctx Dyn) !AnyValue {
	_ = list
	_ = ctx
	return IError(moleculer_error('Not implemented method!', 500, 'NOT_IMPLEMENTED',
		map[string]Dyn{}))
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &StrategyBase) str() string {
	return 'StrategyBase'
}
