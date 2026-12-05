module volfram

// Порт `src/strategies/cpu-usage.js` из MoleculerJS v0.15.2.
//
// CpuUsageStrategy выбирает эндпоинт с наименьшей загрузкой CPU. Список не
// перебирается целиком (он может быть большим): берётся до `sampleCount`
// проб, и если встретился эндпоинт с загрузкой ниже `lowCpuUsage` —
// возвращается сразу; иначе возвращается минимальный из просмотренных, а без
// данных — случайный эндпоинт.
//
//   opts: sampleCount = 3, lowCpuUsage = 10 (по умолчанию)
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * наследования нет: `CpuUsageStrategy` встраивает `StrategyBase`;
//   * `select(list)` → `select_endpoint(list []Dyn, ctx Dyn) !AnyValue`;
//   * загрузка читается из `node.cpu` (`Node` — int, 0 = «неизвестно»;
//     в JS `null`). Значение 0 поэтому считается отсутствующим: отличить
//     «0 %» от «не измеряли» в int-поле нельзя — `Node.cpu_seq` для этого
//     не годится (при переходе 0 → 0 счётчик не растёт);
//   * добавлено `endpoint_cpu` (id эндпоинта → %): в порте у `Endpoint` нет
//     поля `cpu`, а метрика может быть привязана к эндпоинту;
//   * пустой список: в JS был бы `undefined`, здесь — ошибка `NO_ENDPOINTS`;
//   * сам сэмплер `CpuUsage` живёт в `cpu_usage.v`; он не вызывается
//     стратегией, а заполняет `Node.cpu` через `Node.update_local_info`
//     (в JS — `registry.nodes.localNode.updateLocalInfo(...)`), поэтому
//     стратегия остаётся чистой функцией выбора.
//
// Общие хелперы стратегий — в `strategies_random.v`.

// CpuUsageStrategy — выбор по наименьшей загрузке CPU.
pub struct CpuUsageStrategy {
	StrategyBase
pub mut:
	// endpoint_cpu — id эндпоинта → загрузка CPU, % (расширение порта:
	// у `Endpoint` нет поля `cpu`). Приоритетнее `node.cpu`.
	endpoint_cpu map[string]int
}

// new_cpu_usage_strategy — конструктор `new CpuUsageStrategy(registry, broker, opts)`.
// Опции по умолчанию как в JS: sampleCount 3, lowCpuUsage 10.
pub fn new_cpu_usage_strategy(registry Dyn, broker Dyn, opts ?map[string]Dyn) CpuUsageStrategy {
	mut options := map[string]Dyn{}
	if o := opts {
		options = o.clone()
	}
	defaults := map[string]Dyn{
		'sampleCount': Dyn(3)
		'lowCpuUsage': Dyn(10)
	}
	defaults_deep(mut options, defaults)

	return CpuUsageStrategy{
		StrategyBase: new_strategy_base(registry, broker, options)
		endpoint_cpu: map[string]int{}
	}
}

// set_endpoint_cpu — задать загрузку конкретного эндпоинта (расширение порта:
// у `Endpoint` нет поля `cpu`).
pub fn (mut s CpuUsageStrategy) set_endpoint_cpu(endpoint_id string, cpu int) {
	s.endpoint_cpu[endpoint_id] = cpu
}

// cpu_for — загрузка эндпоинта: `endpoint_cpu`, затем `node.cpu`.
//
// `cpu > 0` — не небрежность: в JS условие `if (cpu != null)` отсекает
// `null`/`undefined`, а `Node.cpu` в порте — `int`, где 0 означает «не
// измеряли» (см. шапку файла). Вернуть 0 как настоящую загрузку нельзя:
// тогда узел без данных о CPU считался бы «холодным» и выбирался первым.
fn (s &CpuUsageStrategy) cpu_for(ep Endpoint) ?int {
	if ep.id in s.endpoint_cpu {
		return s.endpoint_cpu[ep.id]
	}
	if ep.node != unsafe { nil } && ep.node.cpu > 0 {
		return ep.node.cpu
	}
	return none
}
// select_endpoint — эндпоинт с наименьшей загрузкой CPU.
// Логика как в JS: до `sampleCount` проб, «холодный» эндпоинт (< lowCpuUsage)
// возвращается сразу, иначе — минимальный, иначе случайный.
pub fn (s &CpuUsageStrategy) select_endpoint(list []Dyn, ctx Dyn) !AnyValue {
	_ = ctx
	available := strategy_available(list)
	if available.len == 0 {
		return IError(strategy_no_endpoints_error())
	}

	sample_count := strategy_int_opt(s.opts, 'sampleCount', 3)
	count := if sample_count <= 0 || sample_count > available.len {
		available.len
	} else {
		sample_count
	}
	low_cpu_usage := strategy_int_opt(s.opts, 'lowCpuUsage', 10)

	mut min_idx := -1
	mut min_cpu := 0
	for i in 0 .. count {
		// Как в JS: при полном переборе идём по списку, иначе берём случайные.
		idx := if count == available.len { i } else { random_int(0, available.len - 1) }
		item := available[idx]
		ep := strategy_endpoint(item) or { continue }
		cpu := s.cpu_for(ep) or { continue }

		if cpu < low_cpu_usage {
			return any_value(item)
		}
		if min_idx < 0 || cpu < min_cpu {
			min_cpu = cpu
			min_idx = idx
		}
	}

	if min_idx >= 0 {
		return any_value(available[min_idx])
	}
	// Нет данных о CPU — случайный, как в JS.
	return any_value(strategy_pick(available))
}
