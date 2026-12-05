// Резолверы группы `strategies/` и `cachers/` для дифференциального
// проигрывателя: те же вызовы, что записаны из MoleculerJS 0.15.2, прогоняются
// через порт `volfram` и сравниваются по канонической сериализации.
//
// Главное ограничение группы. Захват (`scripts/parity/recorder.js`) оборачивает
// методы прототипа и пишет только аргументы и результат: `this` в записи нет.
// Поэтому состояние экземпляра (кольцо `ShardStrategy`, `hostMap`/`hostAvgLatency`
// стратегии latency, счётчик round-robin, `opts.maxParamsLength` кешера) в
// резолвер не попадает. Здесь для каждой операции строится новый экземпляр —
// так проверяется сама логика на аргументах вызова, а операции, чей результат
// зависит от накопленного состояния, честно расходятся с эталоном (перечислены
// в отчёте). Глобальное состояние модуля потребовало бы `-enable-globals`, а
// бинарник проигрывателя собирается без этого флага.
module main

import time
import volfram

// group_strategies_mods — модули группы. Строка обязана быть одной строкой:
// `scripts/parity/build_impls.py` читает объявление построчно.
const group_strategies_mods = ['lock.js', 'cachers/base.js', 'cachers/index.js', 'cachers/memory-lru.js', 'cachers/memory.js', 'cachers/redis.js', 'strategies/base.js', 'strategies/cpu-usage.js', 'strategies/index.js', 'strategies/latency.js', 'strategies/random.js', 'strategies/round-robin.js', 'strategies/shard.js']

// ---------------------------------------------------------------------------
// Разбор аргументов захвата
// ---------------------------------------------------------------------------

// strat_arg — аргумент по индексу; отсутствующий аргумент — JS `undefined`.
fn strat_arg(args []volfram.Dyn, i int) volfram.Dyn {
	if i < args.len {
		return args[i]
	}
	return Undef{}
}

// strat_obj — объект как карта; всё остальное (в том числе `undefined`) — пустая.
fn strat_obj(v volfram.Dyn) map[string]volfram.Dyn {
	if v is map[string]volfram.Dyn {
		return v
	}
	return map[string]volfram.Dyn{}
}

// strat_list — массив как `[]Dyn`.
fn strat_list(v volfram.Dyn) []volfram.Dyn {
	if v is []volfram.Dyn {
		return v
	}
	return []volfram.Dyn{}
}

// strat_num — число из `Dyn` (в JSON все числа приходят как f64).
fn strat_num(v volfram.Dyn) ?f64 {
	if v is f64 {
		return v
	}
	if v is int {
		return f64(v)
	}
	if v is i64 {
		return f64(v)
	}
	return none
}

// strat_str — строка из `Dyn`; не строка — пустая.
fn strat_str(v volfram.Dyn) string {
	if v is string {
		return v
	}
	return ''
}

// dyn_map — упаковка карты в `Dyn`.
//
// Прямой каст `Dyn(m)` для карт cgen печатает неверно (см. комментарий у
// `cacher_generate_key_from_value` в `volfram/cachers_base.v`), а возврат из
// функции с типом `Dyn` упаковывается корректно.
fn dyn_map(m map[string]volfram.Dyn) volfram.Dyn {
	return m
}

// dyn_time — упаковка `time.Time` в `Dyn` (та же причина, что у `dyn_map`).
fn dyn_time(t time.Time) volfram.Dyn {
	return t
}

// dyn_list — упаковка массива в `Dyn` (та же причина, что у `dyn_map`).
fn dyn_list(l []volfram.Dyn) volfram.Dyn {
	return l
}

// strat_node — `Node` из JS-подобного объекта `{id, hostname, cpu, local}`.
//
// В спеках оригинала узлы заданы частично (`{id: "a"}`, `{hostname: "host-a"}`),
// стратегии читают только нужные поля, поэтому отсутствующие остаются
// дефолтными.
fn strat_node(v volfram.Dyn) &volfram.Node {
	m := strat_obj(v)
	mut node := volfram.new_node(strat_str(m['id']))
	if h := m['hostname'] {
		node.hostname = strat_str(h)
	}
	if c := m['cpu'] {
		if n := strat_num(c) {
			node.cpu = int(n)
		}
	}
	if l := m['local'] {
		if l is bool {
			node.local = l
		}
	}
	return node
}

// StratEndpoints — элементы списка, разложенные в эндпоинты, и их id.
struct StratEndpoints {
mut:
	eps []volfram.Dyn
	ids []string
}

// strat_endpoints — превратить элементы JS-списка в эндпоинты.
//
// `select_endpoint` порта работает с `Endpoint`, а захват содержит элементы
// вида `{a: "hello", node: {id: "a"}}` (в спеках оригинала это произвольные
// объекты). Поэтому на каждый элемент строится эндпоинт с синтетическим id
// `ep-<i>`, а исходный элемент возвращается по этому id в `strat_select`.
fn strat_endpoints(list []volfram.Dyn) StratEndpoints {
	mut r := StratEndpoints{
		eps: []volfram.Dyn{}
		ids: []string{}
	}
	for i, item in list {
		m := strat_obj(item)
		node := strat_node(m['node'])
		mut ep := volfram.new_endpoint(volfram.Dyn(0), volfram.Dyn(0), node)
		// id узла сохраняется, когда он есть: от него зависят `endpoint_cpu`
		// (расширение порта) и выбор по nodeID в shard. Синтетический id —
		// только для элементов без узла, иначе такие вызовы не сопоставить.
		//
		// `rebuild` получает не эндпоинты, а узлы (`[{id: "node-100"}]`), и
		// тогда id лежит в самом элементе, а не в `node.id`.
		if ep.id == '' {
			ep.id = strat_str(m['id'] or { volfram.Dyn('') })
		}
		if ep.id == '' {
			ep.id = 'ep-${i}'
		}
		r.ids << ep.id
		r.eps << volfram.strategy_any_endpoint(ep)
	}
	return r
}

// strat_select — общий путь для `select` всех стратегий.
//
// `kind` — имя стратегии, а не имя операции: одна и та же операция `select`
// приходит от четырёх классов, и модуль в резолвер не передаётся.
fn strat_select(kind string, args []volfram.Dyn, self volfram.Dyn) !volfram.Dyn {
	list := strat_list(strat_arg(args, 0))
	if list.len == 0 {
		// JS: `select` без эндпоинтов бросает `StrategyNoEndpointsError`.
		return error('select: пустой список эндпоинтов')
	}
	built := strat_endpoints(list)
	ctx := volfram.Dyn(0)
	mut res := volfram.any_value(volfram.Dyn(0))
	if kind == 'random' {
		mut s := volfram.new_random_strategy(volfram.Dyn(0), volfram.Dyn(0), none)
		res = s.select_endpoint(built.eps, ctx)!
	} else if kind == 'round_robin' {
		// Счётчик — состояние экземпляра: без него каждый вызов начинался бы
		// с первого эндпоинта и половина вызовов расходилась бы с эталоном.
		mut s := volfram.new_round_robin_strategy(volfram.Dyn(0), volfram.Dyn(0), strat_self_opts(self))
		s.counter = strat_self_int(self, 'counter', 0)
		res = s.select_endpoint(built.eps, ctx)!
	} else if kind == 'latency' {
		mut s := strat_latency_from_self(self)
		res = s.select_endpoint(built.eps, ctx)!
	} else {
		mut s := volfram.new_cpu_usage_strategy(volfram.Dyn(0), volfram.Dyn(0), strat_self_opts(self))
		for id, cpu in strat_self_int_map(self, 'endpoint_cpu') {
			s.set_endpoint_cpu(id, cpu)
		}
		res = s.select_endpoint(built.eps, ctx)!
	}
	chosen := res.value
	if chosen is volfram.Endpoint {
		idx := built.ids.index(chosen.id)
		if idx >= 0 && idx < list.len {
			return list[idx]
		}
	}
	return chosen
}

// strat_cache_opts — `CacheOptions` из JS-объекта `{enabled, ttl, keys}`.
// strat_js_time — `Date` из захвата в `time.Time` порта.
//
// В записях дата лежит маркером `{"t":"date","s":"2021-02-28T16:31:08.608Z"}`
// (`JsDate`), а пакет ждёт `time.Time`: `_generateKeyFromObject` для даты берёт
// `valueOf()` (миллисекунды), и без конвертации ключ получался "undefined".
fn strat_js_time(v volfram.Dyn) volfram.Dyn {
	if v is JsDate {
		t := time.parse_rfc3339(v.s) or { return v }
		return dyn_time(t)
	}
	if v is map[string]volfram.Dyn {
		mut out := map[string]volfram.Dyn{}
		for k, item in v {
			out[k] = strat_js_time(item)
		}
		return dyn_map(out)
	}
	if v is []volfram.Dyn {
		mut out := []volfram.Dyn{cap: v.len}
		for item in v {
			out << strat_js_time(item)
		}
		return dyn_list(out)
	}
	return v
}

// strat_js_time_map — то же для карты: `Dyn`-параметр с картой cgen упаковывает
// неверно, поэтому рекурсивный обход идёт по конкретному типу.
fn strat_js_time_map(m map[string]volfram.Dyn) map[string]volfram.Dyn {
	mut out := map[string]volfram.Dyn{}
	for k, item in m {
		out[k] = strat_js_time(item)
	}
	return out
}

fn strat_cache_opts(v volfram.Dyn) volfram.CacheOptions {
	m := strat_obj(v)
	mut o := volfram.CacheOptions{
		enabled: true
	}
	if e := m['enabled'] {
		if e is bool {
			o.enabled = e
		}
	}
	if t := m['ttl'] {
		if n := strat_num(t) {
			o.ttl = n
		}
	}
	if k := m['keys'] {
		if k is []volfram.Dyn {
			mut keys := []string{}
			for item in k {
				if item is string {
					keys << item
				}
			}
			o.keys = keys
		}
		// Пустой список ключей в JS истинен: `defaultKeygen` тогда отдаёт
		// только имя действия. Без флага порт шёл бы по ветке `params`.
		o.keys_set = true
	}
	return o
}

// strat_ctx — контекст из JS-объекта `{params, meta, headers}`.
//
// В JS `defaultKeygen(action, opts, ctx)` смотрит на `ctx && ctx.params`:
// `{params: {}}` — истина (ключ получает хвост `":"`), отсутствующий или
// `undefined`/`null` — ложь. Поэтому `none` возвращается только тогда, когда
// параметров нет вовсе.
fn strat_ctx(v volfram.Dyn) ?&volfram.Context {
	m := strat_obj(v)
	if m.len == 0 {
		return none
	}
	// JS: `if (params || meta || headers)` — достаточно любого из трёх, поэтому
	// контекст только с `meta` (ключи вида `#a.b.c`) тоже даёт ключ.
	mut present := false
	mut p := volfram.Dyn(Undef{})
	if v := m['params'] {
		if v !is Undef && !volfram.is_null(v) {
			present = true
			p = v
		}
	}
	if x := m['meta'] {
		if x is map[string]volfram.Dyn {
			if x.len > 0 {
				present = true
			}
		}
	}
	if x := m['headers'] {
		if x is map[string]volfram.Dyn {
			if x.len > 0 {
				present = true
			}
		}
	}
	if !present {
		return none
	}
	mut ctx := volfram.new_context(none, none)
	ctx.params = strat_js_time(p)
	if x := m['meta'] {
		if x is map[string]volfram.Dyn {
			ctx.meta = strat_js_time_map(x)
		}
	}
	if x := m['headers'] {
		if x is map[string]volfram.Dyn {
			ctx.headers = strat_js_time_map(x)
		}
	}
	return &ctx
}

// strat_host_latency — `HostLatency` в JS-форме `{historicLatency, nodeList}`.
fn strat_host_latency(h &volfram.HostLatency) volfram.Dyn {
	mut hist := []volfram.Dyn{}
	for x in h.historic_latency {
		hist << volfram.Dyn(x)
	}
	mut nodes := []volfram.Dyn{}
	for x in h.node_list {
		nodes << volfram.Dyn(x)
	}
	mut m := map[string]volfram.Dyn{}
	m['historicLatency'] = dyn_list(hist)
	m['nodeList'] = dyn_list(nodes)
	return dyn_map(m)
}

// strat_latency_state — состояние latency-стратегии в JS-форме.
//
// Проигрыватель сверяет состояние объекта после мутирующего вызова
// (`self_after`). В `self_after` попадают только сериализуемые поля: `opts` и
// `brokerStopped`, а `hostMap`/`hostAvgLatency` — это `Map`, они уходят в
// `self_omitted`. Поэтому карта содержит лишь те поля, которые снимок реально
// несёт; если захват начнёт кодировать `Map`, сюда достаточно добавить ключи
// `hostMap`/`hostAvgLatency` — сравнение подхватит их автоматически.
fn strat_latency_state(s volfram.LatencyStrategy) volfram.Dyn {
	mut out := map[string]volfram.Dyn{}
	out['brokerStopped'] = volfram.Dyn(s.broker_stopped)
	return dyn_map(out)
}

// ---------------------------------------------------------------------------
// Состояние экземпляра (`self` из записи захвата)
// ---------------------------------------------------------------------------
//
// Захват пишет снимок получателя метода в поле `self` (см. `encodeSelf` в
// `scripts/parity/recorder.js`): собственные перечислимые поля объекта.
// Без него `getHash` не знал бы `ringSize`, `getNodeIDByKey` — кольцо,
// round-robin — счётчик, а `_hashedKey` — `maxParamsLength`, и половина
// вызовов расходилась бы с эталоном на ровном месте.
//
// Поля-объекты чужого класса (`registry`, `broker`, LRU-кеш) в `self` не
// попадают — их имена перечислены в `self_omitted`; для нашей группы это
// значит, что состояние кеша и `Map`-поля latency восстановить нельзя.

// strat_self_obj — снимок получателя как карта; нет снимка — пустая карта.
fn strat_self_obj(self volfram.Dyn) map[string]volfram.Dyn {
	if self is map[string]volfram.Dyn {
		return self
	}
	return map[string]volfram.Dyn{}
}

// strat_self_field — поле снимка; отсутствующее поле — `undefined`.
fn strat_self_field(self volfram.Dyn, key string) volfram.Dyn {
	m := strat_self_obj(self)
	if v := m[key] {
		return v
	}
	return Undef{}
}

// strat_self_opts — `self.opts` (опции стратегии/кешера).
// strat_has_omitted — среди непереданных проводом ключей есть `name`.
fn strat_has_omitted(m map[string]volfram.Dyn, name string) bool {
	om := m['__omitted'] or { return false }
	// `js_decode` кладёт имена непереданных ключей как `[]string`
	// (`wire.v`, ветка `obj`), а не `[]Dyn`.
	if om is []string {
		return name in om
	}
	if om is []volfram.Dyn {
		for item in om {
			if strat_str(item) == name {
				return true
			}
		}
	}
	return false
}

fn strat_self_opts(self volfram.Dyn) map[string]volfram.Dyn {
	return strat_obj(strat_self_field(self, 'opts'))
}

// strat_self_int — целое поле снимка; отсутствующее — `def`.
fn strat_self_int(self volfram.Dyn, key string, def int) int {
	if n := strat_num(strat_self_field(self, key)) {
		return int(n)
	}
	return def
}

// strat_self_int_map — карта «строка → целое» из снимка.
//
// Понимает и обычный объект, и маркер `{t: "map", e: [[k, v], …]}`: `Map`
// в `encode` кодируется вторым способом, если запись сделана с поддержкой
// `Map` (см. `encode` в `scripts/parity/recorder.js`).
fn strat_self_int_map(self volfram.Dyn, key string) map[string]int {
	mut out := map[string]int{}
	v := strat_self_field(self, key)
	if v is map[string]volfram.Dyn {
		for k, item in v {
			if n := strat_num(item) {
				out[k] = int(n)
			}
		}
	}
	return out
}

// strat_self_f64_map — то же для дробных значений (`hostAvgLatency`).
fn strat_self_f64_map(self volfram.Dyn, key string) map[string]f64 {
	mut out := map[string]f64{}
	v := strat_self_field(self, key)
	if v is map[string]volfram.Dyn {
		for k, item in v {
			if n := strat_num(item) {
				out[k] = n
			}
		}
	}
	return out
}

// strat_self_ring — кольцо `ShardStrategy` из снимка (`[{key, nodeID}]`).
fn strat_self_ring(self volfram.Dyn) []volfram.ShardRingItem {
	items := strat_list(strat_self_field(self, 'ring'))
	mut ring := []volfram.ShardRingItem{cap: items.len}
	for item in items {
		m := strat_obj(item)
		mut key := i64(0)
		if n := strat_num(strat_self_field(item, 'key')) {
			key = i64(n)
		}
		ring << volfram.ShardRingItem{
			key:     key
			node_id: strat_str(m['nodeID'] or { volfram.Dyn('') })
		}
	}
	return ring
}

// strat_shard_from_self — `ShardStrategy` с восстановленными опциями и кольцом.
fn strat_shard_from_self(self volfram.Dyn) volfram.ShardStrategy {
	mut s := volfram.new_shard_strategy(volfram.Dyn(0), volfram.Dyn(0), strat_self_opts(self))
	s.ring = strat_self_ring(self)
	s.need_rebuild = false
	return s
}

// strat_latency_from_self — `LatencyStrategy` с восстановленным состоянием.
//
// `hostMap`/`hostAvgLatency` в JS — `Map`, а `encodeSelf` кодирует только
// обычные объекты, поэтому в снимке их нет (имена попадают в `self_omitted`).
// Здесь они восстанавливаются, если захват всё-таки их прислал, — тогда
// `select` и `getHostLatency` проверяются на реальном состоянии.
fn strat_latency_from_self(self volfram.Dyn) volfram.LatencyStrategy {
	mut s := volfram.new_latency_strategy(volfram.Dyn(0), volfram.Dyn(0), strat_self_opts(self))
	for host, avg in strat_self_f64_map(self, 'hostAvgLatency') {
		s.host_avg_latency[host] = avg
	}
	host_map := strat_self_field(self, 'hostMap')
	if host_map is map[string]volfram.Dyn {
			for host, info in host_map {
				m := strat_obj(info)
				mut h := &volfram.HostLatency{
					historic_latency: []f64{}
					node_list:        []string{}
				}
				for x in strat_list(m['historicLatency'] or { volfram.Dyn(Undef{}) }) {
					if n := strat_num(x) {
						h.historic_latency << n
					}
				}
				for x in strat_list(m['nodeList'] or { volfram.Dyn(Undef{}) }) {
					h.node_list << strat_str(x)
				}
				s.host_map[host] = h
			}
		}
	return s
}

// is_nondeterministic_strategies — операции группы, значение которых зависит
// от генератора случайных чисел.
//
// Сверять их с конкретным захваченным результатом бессмысленно: совпадение
// было бы лотереей. Аргументы нужны, потому что `CpuUsageStrategy#select`
// случаен не всегда: при списке не длиннее `sampleCount` (по умолчанию 3)
// JS перебирает все элементы по порядку и выбор детерминирован — эти вызовы
// обязаны совпадать.
//
// `LatencyStrategy#select` сюда НЕ входит: `hostAvgLatency` теперь кодируется
// как `{t:"map"}`, состояние восстанавливается, и выбор детерминирован.
// is_nondeterministic_state_strategies — предикат, которому нужен снимок
// получателя. `Latency#select` случаен только когда карта задержек пуста:
// при непустой он детерминированно берёт минимальную латентность, и такие
// записи обязаны сверяться.
fn is_nondeterministic_state_strategies(mod string, op string, self volfram.Dyn) bool {
	_ = mod
	if op.ends_with('#select') && (op.starts_with('LatencyStrategy') || op.starts_with('Latency')) {
		return strat_self_f64_map(self, 'hostAvgLatency').len == 0
	}
	// `this.opts.keygen` — функция: она не едет проводом, и в снимке опций
	// остаётся только имя ключа (`else if (isFunction(this.opts.keygen))
	// return this.opts.keygen.call(...)`,
	// `references/moleculer/src/cachers/base.js:360-361`).
	if op.ends_with('#getCacheKey') {
		return strat_has_omitted(strat_self_opts(self), 'keygen')
	}
	// Пустое кольцо — ответ берётся только из LRU-кеша
	// (`if (this.cache) { const cached = this.cache.get(key); if (cached) return cached; }`,
	// `references/moleculer/src/strategies/shard.js:110-113`), а записи
	// `lru-cache` — `Map`, и `encodeSelf` их не передаёт: в снимке от кеша
	// остаются только его настройки. Восстановить попадание нельзя.
	if op.ends_with('#getNodeIDByKey') {
		return strat_list(strat_self_field(self, 'ring')).len == 0
	}
	return false
}

fn is_nondeterministic_strategies(mod string, op string, args []volfram.Dyn) bool {
	_ = mod
	if op == 'RandomStrategy#select' {
		return true
	}
	// `keygen` — функция: проводом она не едет, в снимке аргумента остаётся
	// только имя ключа в `__omitted`. Возвращаемое значение такого
	// генератора неизвестно (`opts.keygen.call(this, action, opts, ctx)`,
	// `references/moleculer/src/cachers/base.js:358-363`), поэтому сверять
	// результат нельзя.
	if op.ends_with('#getCacheKey') {
		cache_opts := strat_obj(strat_arg(args, 1))
		if strat_has_omitted(cache_opts, 'keygen') {
			return true
		}
		// Значения-символы проводом не едут: в `params` остаётся только имя
		// ключа, и `defaultKeygen` в эталоне печатает `Symbol(something)`
		// (`references/moleculer/src/cachers/base.js:246-268`).
		ctx := strat_obj(strat_arg(args, 2))
		params := strat_obj(ctx['params'] or { volfram.Dyn(Undef{}) })
		if '__omitted' in params {
			return true
		}
	}
	// Спековый вызов `defaultKeygen(action, opts, ctx)` идёт в обход
	// `getCacheKey` (`references/moleculer/test/unit/cachers/base.spec.js:82-190`),
	// поэтому символ в `params` надо ловить и здесь: в снимке от него остаётся
	// только имя ключа, а эталон печатает `Symbol(something)`.
	if op.ends_with('#defaultKeygen') {
		ctx := strat_obj(strat_arg(args, 2))
		params := strat_obj(ctx['params'] or { volfram.Dyn(Undef{}) })
		if '__omitted' in params {
			return true
		}
	}
	// `_generateKeyFromObject(obj)` получает объект целиком: пропущенный ключ —
	// это символ или функция, и в ключе эталона от него остаётся `Symbol(...)`.
	if op.ends_with('#_generateKeyFromObject') {
		if '__omitted' in strat_obj(strat_arg(args, 0)) {
			return true
		}
	}
	if op == 'CpuUsageStrategy#select' {
		// Случайность в двух местах: выборка при списке длиннее `sampleCount`
		// (по умолчанию 3) и запасной `list[random(...)]`, когда ни у одного
		// эндпоинта нет данных о CPU.
		list := strat_list(strat_arg(args, 0))
		if list.len > 3 {
			return true
		}
		for item in list {
			m := strat_obj(item)
			node := strat_obj(m['node'])
			cpu := node['cpu'] or { volfram.Dyn(Undef{}) }
			if !(cpu is Undef) && !(cpu is volfram.NullValue) {
				return false
			}
		}
		return true
	}
	return false
}

// ---------------------------------------------------------------------------
// Резолверы
// ---------------------------------------------------------------------------

fn op_strategies(op string, args []volfram.Dyn, self volfram.Dyn) !volfram.Dyn {
	_ = self
	match op {
		// impl: cachers/base.js|Cacher#_generateKeyFromObject
		// impl: cachers/index.js|Base#_generateKeyFromObject
		'Cacher#_generateKeyFromObject', 'Base#_generateKeyFromObject' {
			v := strat_arg(args, 0)
			if v is Undef {
				return volfram.cacher_key_from_object(none)
			}
			return volfram.cacher_key_from_object(strat_js_time(v))
		}
		// impl: cachers/base.js|Cacher#_hashedKey
		// impl: cachers/index.js|Base#_hashedKey
		'Cacher#_hashedKey', 'Base#_hashedKey' {
			// `maxParamsLength` живёт в опциях кешера: без восстановления из
			// `self` длинные ключи не хешировались и расходились с эталоном.
			base := volfram.new_cacher_base_from_map(strat_self_opts(self))
			return volfram.Dyn(base.hashed_key(strat_str(strat_arg(args, 0))))
		}
		// impl: cachers/base.js|Cacher#middleware
		// impl: cachers/index.js|Base#middleware
		'Cacher#middleware', 'Base#middleware' {
			// `middleware()` возвращает объект с одним полем-данными: `name`.
			// Второе поле — `localAction` — функция, поэтому в снимке она
			// уходит в список `o` и сверяется только её наличие.
			base := volfram.new_cacher_base(none)
			mw := base.middleware()
			mut out := map[string]volfram.Dyn{}
			out['name'] = volfram.Dyn(mw.name)
			return out
		}
		// impl: lock.js|Lock#isLocked
		'Lock#isLocked' {
			// `isLocked(key)` — это `!!this.locked.get(key)`
			// (`references/moleculer/src/lock.js:33-35`). Занятые ключи
			// восстанавливаются из снимка: `acquire` свободного ключа
			// возвращается сразу и помечает его занятым.
			mut l := volfram.new_lock()
			if sm := map_of(self) {
				if locked := sm['locked'] {
					if lm := map_of(locked) {
						for k, _ in lm {
							l.acquire(k)
						}
					}
				}
			}
			return volfram.Dyn(l.is_locked(strat_str(strat_arg(args, 0))))
		}
		// impl: cachers/base.js|Cacher#registerMoleculerMetrics
		// impl: cachers/index.js|Base#registerMoleculerMetrics
		'Cacher#registerMoleculerMetrics', 'Base#registerMoleculerMetrics' {
			// Без `init` метрик нет: JS-метод молча выходит, ничего не возвращая.
			base := volfram.new_cacher_base(none)
			base.register_moleculer_metrics()
			return Undef{}
		}
		// impl: cachers/base.js|Cacher#getCacheKey
		// impl: cachers/index.js|Base#getCacheKey
		'Cacher#getCacheKey', 'Base#getCacheKey' {
			action := strat_arg(args, 0)
			if action is Undef {
				return Undef{}
			}
			base := volfram.new_cacher_base_from_map(strat_self_opts(self))
			return volfram.Dyn(base.get_cache_key(action, strat_cache_opts(strat_arg(args, 1)), strat_ctx(strat_arg(args, 2))))
		}
		// impl: cachers/base.js|Cacher#defaultKeygen
		// impl: cachers/index.js|Base#defaultKeygen
		'Cacher#defaultKeygen', 'Base#defaultKeygen' {
			action := strat_arg(args, 0)
			if action is Undef {
				return Undef{}
			}
			base := volfram.new_cacher_base_from_map(strat_self_opts(self))
			return volfram.Dyn(base.default_keygen(action, strat_cache_opts(strat_arg(args, 1)), strat_ctx(strat_arg(args, 2))))
		}
		// impl: cachers/base.js|Cacher#_getParamMetaValue
		// impl: cachers/index.js|Base#_getParamMetaValue
		'Cacher#_getParamMetaValue', 'Base#_getParamMetaValue' {
			key := strat_str(strat_arg(args, 0))
			p := strat_arg(args, 1)
			params := if p is Undef { ?volfram.Dyn(none) } else { ?volfram.Dyn(p) }
			meta := strat_obj(strat_arg(args, 2))
			headers := strat_obj(strat_arg(args, 3))
			if r := volfram.cacher_param_meta_value(key, params, meta, headers) {
				return r
			}
			return Undef{}
		}
		// impl: cachers/memory.js|MemoryCacher#checkTTL
		// impl: cachers/index.js|Memory#checkTTL
		'MemoryCacher#checkTTL', 'Memory#checkTTL' {
			mut c := volfram.new_memory_cacher_from_map(map[string]volfram.Dyn{})
			c.check_ttl()
			return Undef{}
		}
		// impl: cachers/redis.js|RedisCacher#close
		// impl: cachers/index.js|Redis#close
		'RedisCacher#close', 'Redis#close' {
			// Без `init` клиента нет: закрывать нечего, JS-промис резолвится в undefined.
			mut c := volfram.new_redis_cacher_from_map(map[string]volfram.Dyn{})
			c.close() or {}
			return Undef{}
		}
		// impl: cachers/index.js|resolve
		// impl: strategies/index.js|resolve
		'resolve' {
			// Имя `resolve` есть в двух модулях группы, а `dispatch` передаёт
			// только имя операции. Различия по аргументу достаточно: реестр
			// кешеров в активных записях вызывается с `null`/`false`/`true`
			// (готовый экземпляр в захват не попадает), реестр стратегий — со
			// строкой или `{type}`. На строке/объекте оба реестра бросают
			// ошибку, поэтому расхождение с эталоном здесь не зависит от выбора.
			v := strat_arg(args, 0)
			if v is Undef || v is bool || volfram.is_null(v) {
				r := volfram.new_cacher_registry().resolve(v)!
				if r.is_none() {
					return volfram.null_value()
				}
				return error('resolve: экземпляр кешера не сериализуем')
			}
			volfram.resolve_strategy(v)!
			return error('resolve: экземпляр стратегии не сериализуем')
		}
		// impl: strategies/shard.js|ShardStrategy#getHash
		// impl: strategies/index.js|Shard#getHash
		'ShardStrategy#getHash', 'Shard#getHash' {
			// `ringSize` — опция экземпляра (`this.opts.ringSize`), поэтому
			// берётся из снимка получателя, а не из аргументов.
			s := strat_shard_from_self(self)
			return volfram.Dyn(s.get_hash(strat_str(strat_arg(args, 0))))
		}
		// impl: strategies/shard.js|ShardStrategy#rebuild
		// impl: strategies/index.js|Shard#rebuild
		'ShardStrategy#rebuild', 'Shard#rebuild' {
			// Кольцо строится из списка в аргументах, поэтому `rebuild`
			// проверяется полностью. Результат в JS — `undefined`, но
			// проигрыватель сверяет состояние объекта после вызова
			// (`self_after`), поэтому возвращается карта изменённых полей.
			mut s := volfram.new_shard_strategy(volfram.Dyn(0), volfram.Dyn(0), strat_self_opts(self))
			s.rebuild(strat_endpoints(strat_list(strat_arg(args, 0))).eps)
			mut ring := []volfram.Dyn{cap: s.ring.len}
			for item in s.ring {
				mut m := map[string]volfram.Dyn{}
				m['key'] = volfram.Dyn(item.key)
				m['nodeID'] = volfram.Dyn(item.node_id)
				ring << dyn_map(m)
			}
			mut out := map[string]volfram.Dyn{}
			out['ring'] = dyn_list(ring)
			out['needRebuild'] = volfram.Dyn(s.need_rebuild)
			return dyn_map(out)
		}
		// impl: strategies/shard.js|ShardStrategy#getNodeIDByKey
		// impl: strategies/index.js|Shard#getNodeIDByKey
		'ShardStrategy#getNodeIDByKey', 'Shard#getNodeIDByKey' {
			// Кольцо строит предыдущий `rebuild`, в аргументах его нет:
			// восстанавливаем из снимка получателя.
			mut s := strat_shard_from_self(self)
			if r := s.get_node_id_by_key(strat_arg(args, 0)) {
				return volfram.Dyn(r)
			}
			return volfram.null_value()
		}
		// impl: strategies/latency.js|LatencyStrategy#getHostLatency
		// impl: strategies/index.js|Latency#getHostLatency
		'LatencyStrategy#getHostLatency', 'Latency#getHostLatency' {
			mut s := strat_latency_from_self(self)
			return strat_host_latency(s.get_host_latency(strat_node(strat_arg(args, 0))))
		}
		// impl: strategies/latency.js|LatencyStrategy#addNode
		// impl: strategies/index.js|Latency#addNode
		'LatencyStrategy#addNode', 'Latency#addNode' {
			m := strat_obj(strat_arg(args, 0))
			mut s := strat_latency_from_self(self)
			s.add_node(strat_node(m['node']))
			return strat_latency_state(s)
		}
		// impl: strategies/latency.js|LatencyStrategy#removeHostMap
		// impl: strategies/index.js|Latency#removeHostMap
		'LatencyStrategy#removeHostMap', 'Latency#removeHostMap' {
			m := strat_obj(strat_arg(args, 0))
			mut s := strat_latency_from_self(self)
			s.remove_host_map(strat_node(m['node'])) or {}
			return strat_latency_state(s)
		}
		// impl: strategies/latency.js|LatencyStrategy#updateLatency
		// impl: strategies/index.js|Latency#updateLatency
		'LatencyStrategy#updateLatency', 'Latency#updateLatency' {
			m := strat_obj(strat_arg(args, 0))
			mut s := strat_latency_from_self(self)
			mut avg := f64(0)
			if a := m['avgLatency'] {
				if n := strat_num(a) {
					avg = n
				}
			}
			s.update_latency(strat_str(m['hostname']), avg)
			return strat_latency_state(s)
		}
		// impl: strategies/latency.js|LatencyStrategy#processPong
		// impl: strategies/index.js|Latency#processPong
		'LatencyStrategy#processPong', 'Latency#processPong' {
			m := strat_obj(strat_arg(args, 0))
			mut s := strat_latency_from_self(self)
			mut elapsed := f64(0)
			if e := m['elapsedTime'] {
				if n := strat_num(e) {
					elapsed = n
				}
			}
			s.process_pong(strat_node(m['nodeID']), elapsed) or {}
			return strat_latency_state(s)
		}
		// impl: strategies/latency.js|LatencyStrategy#removeHostLatency
		// impl: strategies/index.js|Latency#removeHostLatency
		'LatencyStrategy#removeHostLatency', 'Latency#removeHostLatency' {
			mut s := strat_latency_from_self(self)
			s.remove_host_latency(strat_str(strat_arg(args, 0)))
			return strat_latency_state(s)
		}
		// impl: strategies/latency.js|LatencyStrategy#select
		// impl: strategies/index.js|Latency#select
		'LatencyStrategy#select', 'Latency#select' {
			return strat_select('latency', args, self)
		}
		// impl: strategies/cpu-usage.js|CpuUsageStrategy#select
		'CpuUsageStrategy#select' {
			return strat_select('cpu_usage', args, self)
		}
		// impl: strategies/round-robin.js|RoundRobinStrategy#select
		'RoundRobinStrategy#select' {
			return strat_select('round_robin', args, self)
		}
		// impl: strategies/random.js|RandomStrategy#select
		'RandomStrategy#select' {
			return strat_select('random', args, self)
		}
		else {
			return error('нет резолвера: ${op}')
		}
	}
}

// is_nondeterministic_wire_strategies — вызов невоспроизводим по снимку.
//
// `Lock#isLocked` читает очередь ожидающих (`this.locked`), а её элементы —
// промисы-резолверы. Функции проводом не едут, и всё поле `locked` уходит в
// `self_omitted` (`references/moleculer/src/lock.js:33-35`,
// `locked.shift()()`). Без снимка поля ответ не восстановить: свободный
// ключ и занятый выглядят одинаково.
pub fn is_nondeterministic_wire_strategies(mod string, op string, self volfram.Dyn) bool {
	_ = mod
	if op == 'Lock#isLocked' {
		sm := map_of(self) or { return true }
		return 'locked' !in sm
	}
	// `this.opts.keygen` — функция, и она не едет проводом: в снимке опций
	// остаётся только имя ключа (`references/moleculer/src/cachers/base.js:360-361`).
	// Предикат состояния видит уже очищенный снимок, поэтому имя
	// непереданной функции проверяется здесь — по несжатому.
	if op.ends_with('#getCacheKey') {
		return strat_has_omitted(strat_self_opts(self), 'keygen')
	}
	return false
}
