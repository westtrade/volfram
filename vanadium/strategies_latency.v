module vanadium

// Порт `src/strategies/latency.js` из MoleculerJS v0.15.2.
//
// LatencyStrategy выбирает эндпоинт с наименьшей задержкой. Устройство
// оригинала (мастер/слейв через localBus и transit):
//
//   * мастер периодически пингует по одному узлу с каждого хоста
//     (`pingHosts`), на `$node.pong` считает среднее по последним
//     `collectCount` замерам (`processPong`) и рассылает его слейвам
//     событием `$node.latencySlave`;
//   * каждый экземпляр стратегии хранит `hostAvgLatency` (hostname → мс);
//   * `select(list)` берёт до `sampleCount` эндпоинтов: если задержка хоста
//     меньше `lowLatency` — возвращает сразу, иначе запоминает минимум и
//     возвращает его; без данных — случайный эндпоинт.
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * наследования нет: `LatencyStrategy` встраивает `StrategyBase`;
//   * `select(list)` → `select_endpoint(list []Dyn, ctx Dyn) !AnyValue`;
//   * `transit`/`localBus`/`registry` ещё не портированы, поэтому сетевая
//     часть — заглушки `discovery()`/`ping_hosts()` с `TODO(port)`, а
//     `process_pong` принимает узел напрямую (`process_pong(node, elapsed)`),
//     а не ищет его в `registry.nodes`. Рассылку `$node.latencySlave`
//     заменяет прямая запись в `host_avg_latency`: в JS мастер сам слушает
//     это событие через `updateLatency`, так что результат тот же;
//   * `remove_host_map` возвращает hostname, если узел был последним на хосте
//     (в JS в этот момент эмитится `$node.latencySlave.removeHost`);
//   * пустой список: в JS `list[random(0, -1)]` дал бы `undefined`, здесь —
//     ошибка `NO_ENDPOINTS`;
//   * добавлено `endpoint_latency` (id эндпоинта → мс): в порте у `Endpoint`
//     нет поля `latency`, а метрика бывает не на уровне хоста;
//   * `sampleCount <= 0` или больше списка — как в JS, опрашивается весь список.
//
// Общие хелперы стратегий — в `strategies_random.v`.

// HostLatency — данные хоста у мастера (в JS `hostMap` value).
pub struct HostLatency {
pub mut:
	historic_latency []f64
	node_list        []string
}

// LatencyStrategy — выбор по наименьшей задержке.
pub struct LatencyStrategy {
	StrategyBase
pub mut:
	// broker_stopped — в JS выставляется на `$broker.stopped`, чтобы
	// остановить цикл пингов.
	broker_stopped bool
	// host_map — hostname → история замеров и узлы хоста (мастер).
	host_map map[string]&HostLatency
	// host_avg_latency — hostname → средняя задержка, мс (мастер и слейвы).
	host_avg_latency map[string]f64
	// endpoint_latency — id эндпоинта → задержка, мс (расширение порта:
	// у `Endpoint` нет поля `latency`).
	endpoint_latency map[string]f64
}

// new_latency_strategy — конструктор `new LatencyStrategy(registry, broker, opts)`.
// Опции по умолчанию как в JS: sampleCount 5, lowLatency 10, collectCount 5,
// pingInterval 10.
pub fn new_latency_strategy(registry Dyn, broker Dyn, opts ?map[string]Dyn) LatencyStrategy {
	mut options := map[string]Dyn{}
	if o := opts {
		options = o.clone()
	}
	defaults := map[string]Dyn{
		'sampleCount':  Dyn(5)
		'lowLatency':   Dyn(10)
		'collectCount': Dyn(5)
		'pingInterval': Dyn(10)
	}
	defaults_deep(mut options, defaults)

	return LatencyStrategy{
		StrategyBase:     new_strategy_base(registry, broker, options)
		host_map:         map[string]&HostLatency{}
		host_avg_latency: map[string]f64{}
		endpoint_latency: map[string]f64{}
	}
}

// get_host_latency — данные хоста узла; при первом обращении создаётся запись
// с пустой историей и списком из одного узла (как в JS).
pub fn (mut s LatencyStrategy) get_host_latency(node &Node) &HostLatency {
	if node.hostname in s.host_map {
		return s.host_map[node.hostname] or { unsafe { nil } }
	}
	mut info := &HostLatency{
		historic_latency: []f64{}
		node_list:        [node.id]
	}
	s.host_map[node.hostname] = info
	return info
}

// add_node — добавить узел к хосту (мастер, `$node.connected`).
// Повторный узел не дублируется.
pub fn (mut s LatencyStrategy) add_node(node &Node) {
	mut info := s.get_host_latency(node)
	if node.id !in info.node_list {
		info.node_list << node.id
	}
}

// remove_host_map — убрать узел с хоста (мастер, `$node.disconnected`).
// Возвращает hostname, если узел был последним на хосте: в JS в этот момент
// эмитится `$node.latencySlave.removeHost` и запись удаляется. `none` —
// узел не был последним (или хоста вообще не было).
pub fn (mut s LatencyStrategy) remove_host_map(node &Node) ?string {
	if node.hostname !in s.host_map {
		return none
	}
	mut info := s.host_map[node.hostname] or { unsafe { nil } }
	mut remaining := []string{cap: info.node_list.len}
	for id in info.node_list {
		if id != node.id {
			remaining << id
		}
	}
	info.node_list = remaining

	if info.node_list.len == 0 {
		s.host_map.delete(node.hostname)
		return node.hostname
	}
	return none
}

// process_pong — обработка PONG мастера: сдвиг истории до `collectCount`,
// добавление замера, среднее по истории. Возвращает среднее (мс).
// В JS при неизвестном узле возвращается `undefined`; здесь `none`.
pub fn (mut s LatencyStrategy) process_pong(node &Node, elapsed_time f64) ?f64 {
	if node == unsafe { nil } {
		return none
	}
	mut info := s.get_host_latency(node)

	collect_count := strategy_int_opt(s.opts, 'collectCount', 5)
	if collect_count > 0 && info.historic_latency.len > collect_count - 1 {
		info.historic_latency.delete(0)
	}
	info.historic_latency << elapsed_time

	mut sum := 0.0
	for latency in info.historic_latency {
		sum += latency
	}
	avg := sum / f64(info.historic_latency.len)

	// В JS здесь emit("$node.latencySlave"); мастер сам слушает его и
	// вызывает updateLatency — поэтому пишем в карту напрямую.
	s.host_avg_latency[node.hostname] = avg
	return avg
}

// update_latency — обновить среднюю задержку хоста (`$node.latencySlave`).
pub fn (mut s LatencyStrategy) update_latency(hostname string, avg_latency f64) {
	s.host_avg_latency[hostname] = avg_latency
}

// remove_host_latency — удалить задержку хоста (`$node.latencySlave.removeHost`).
pub fn (mut s LatencyStrategy) remove_host_latency(hostname string) {
	s.host_avg_latency.delete(hostname)
}

// set_endpoint_latency — задать задержку конкретного эндпоинта (расширение
// порта: у `Endpoint` нет поля `latency`).
pub fn (mut s LatencyStrategy) set_endpoint_latency(endpoint_id string, latency f64) {
	s.endpoint_latency[endpoint_id] = latency
}

// ping_targets — узлы для следующего круга пингов: по одному случайному узлу
// с каждого хоста (чистая часть `pingHosts`). Отправка пингов — TODO(port).
pub fn (s &LatencyStrategy) ping_targets() []string {
	mut targets := []string{cap: s.host_map.len}
	for _, info in s.host_map {
		if info.node_list.len > 0 {
			targets << info.node_list[random_int(0, info.node_list.len - 1)]
		}
	}
	return targets
}

// discovery — в JS: `transit.sendPing()` и таймер до `pingHosts()`.
// TODO(port): нет `transit` и `localBus` — вызов вернёт ошибку.
pub fn (s &LatencyStrategy) discovery() ! {
	_ = s
	return IError(moleculer_error('LatencyStrategy.discovery requires transit (not ported)', 500,
		'NOT_IMPLEMENTED', map[string]Dyn{}))
}

// ping_hosts — в JS: параллельные `transit.sendPing(nodeID)` по хостам и
// перепланирование. TODO(port): нет `transit` — вызов вернёт ошибку;
// выбранные узлы доступны через `ping_targets()`.
pub fn (s &LatencyStrategy) ping_hosts() ! {
	_ = s
	return IError(moleculer_error('LatencyStrategy.ping_hosts requires transit (not ported)', 500,
		'NOT_IMPLEMENTED', map[string]Dyn{}))
}

// latency_for — задержка эндпоинта: сначала по hostname (как в JS), затем по
// id эндпоинта (расширение). `none`, если данных нет.
fn (s &LatencyStrategy) latency_for(ep Endpoint) ?f64 {
	if ep.node != unsafe { nil } && ep.node.hostname != '' {
		host := ep.node.hostname
		if host in s.host_avg_latency {
			return s.host_avg_latency[host]
		}
	}
	if ep.id in s.endpoint_latency {
		return s.endpoint_latency[ep.id]
	}
	return none
}

// select_endpoint — эндпоинт с наименьшей известной задержкой.
// Логика как в JS: до `sampleCount` проб, «горячий» хост (< lowLatency)
// возвращается сразу, иначе — минимальный из просмотренных, иначе случайный.
pub fn (s &LatencyStrategy) select_endpoint(list []Dyn, ctx Dyn) !AnyValue {
	_ = ctx
	available := strategy_available(list)
	if available.len == 0 {
		return IError(strategy_no_endpoints_error())
	}

	sample_count := strategy_int_opt(s.opts, 'sampleCount', 5)
	count := if sample_count <= 0 || sample_count > available.len {
		available.len
	} else {
		sample_count
	}
	low_latency := strategy_f64_opt(s.opts, 'lowLatency', 10)

	mut min_idx := -1
	mut min_latency := 0.0
	for i in 0 .. count {
		// Как в JS: при полном переборе идём по списку, иначе берём случайные.
		idx := if count == available.len { i } else { random_int(0, available.len - 1) }
		item := available[idx]
		ep := strategy_endpoint(item) or { continue }
		latency := s.latency_for(ep) or { continue }

		if latency < low_latency {
			return any_value(item)
		}
		if min_idx < 0 || latency < min_latency {
			min_latency = latency
			min_idx = idx
		}
	}

	if min_idx >= 0 {
		return any_value(available[min_idx])
	}
	// Нет данных о задержке — случайный, как в JS.
	return any_value(strategy_pick(available))
}
