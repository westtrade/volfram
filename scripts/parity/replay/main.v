// Дифференциальный проигрыватель: берёт вызовы, снятые из JS-тестов
// MoleculerJS (`references/moleculer/.capture/calls.jsonl`), повторяет их
// на V-реализации из пакета `volfram` и сравнивает результат.
//
//   v run scripts/parity/replay/ -- <calls.jsonl> <report.json>
//
// Что считается:
//   match    — результат совпал с эталоном;
//   differ   — не совпал (печатается пример);
//   no-impl  — для операции нет V-резолвера (в пакете нет функции);
//   nondet   — операция недетерминирована (UUID, время, сеть), сверяется
//              только инвариант формы, а не значение.
module main

import os
import volfram

struct OpStat {
mut:
	total    int
	match    int
	differ   int
	no_impl  int
	nondet   int
	examples []string
}

// CaseStat — итог по одному кейсу спеки (spec + заголовок теста).
//
// Отчёт по операциям отвечает «какой метод расходится», но не «какой тест
// ещё падает»: одна расходящаяся запись делает подозрительными все кейсы,
// которые вызывают тот же метод. Поэтому тот же проход копит счётчики и по
// кейсам.
struct CaseStat {
mut:
	total   int
	match   int
	differ  int
	no_impl int
	nondet  int
}

fn main() {
	args := os.args[1..]
	if args.len < 1 {
		eprintln('использование: replay <calls.jsonl> [report.json]')
		exit(1)
	}
	// REPLAY_TRACE — трассировка перед вызовом: нужна, когда резолвер
	// паникует (V не даёт поймать panic), чтобы видеть последнюю запись.
	trace := os.getenv('REPLAY_TRACE') != ''
	calls_path := args[0]
	report_path := if args.len > 1 { args[1] } else { '' }

	lines := os.read_lines(calls_path) or {
		eprintln('не прочитать ${calls_path}: ${err}')
		exit(1)
	}

	mut stats := map[string]&OpStat{}
	mut seen := map[string]bool{}
	mut order := []string{}
	mut cases := map[string]&CaseStat{}
	mut case_seen := map[string]bool{}
	mut case_order := []string{}
	for line in lines {
		if line.trim_space() == '' {
			continue
		}
		decoded := volfram.json_decode_any(line) or { continue }
		if decoded !is map[string]volfram.Dyn {
			continue
		}
		rec := decoded as map[string]volfram.Dyn
		mod := rec['mod'] or { '' } as string
		op := rec['op'] or { '' } as string
		key := '${mod}\t${op}'
		// Пропущенные при захвате вызовы (несериализуемые аргументы)
		// не проигрываются, но и не считаются проверенными.
		if rec['skip'] or { volfram.Dyn('') } != volfram.Dyn('') {
			continue
		}
		// Метод был подменён моком в спеке: эталон его не выполнял, поэтому
		// ни результат, ни состояние не воспроизводимы (см. `hasMock` в
		// `scripts/parity/recorder.js`).
		if rec['mocked'] or { volfram.Dyn(false) } == volfram.Dyn(true) {
			continue
		}
		if !seen[key] {
			seen[key] = true
			order << key
			stats[key] = &OpStat{}
		}
		mut st := stats[key]
		st.total++
		// Ключ кейса: спека и заголовок теста. Вне `it` (в `beforeAll` и
		// `beforeEach`) jest не знает текущего теста, и заголовок пуст —
		// такие вызовы остаются в строке с пустым `test`.
		ckey := '${str_of(rec['spec'] or { volfram.Dyn('') })}\t${str_of(rec['test'] or { volfram.Dyn('') })}'
		if !case_seen[ckey] {
			case_seen[ckey] = true
			case_order << ckey
			cases[ckey] = &CaseStat{}
		}
		mut cs := cases[ckey]
		cs.total++

		mut call_args := []volfram.Dyn{}
		if a := rec['args'] {
			if a is []volfram.Dyn {
				for item in a {
					call_args << js_decode(item)
				}
			}
		}

		if is_nondeterministic(mod, op) || is_nondeterministic_args(mod, op, call_args) {
			st.nondet++
			cs.nondet++
			continue
		}

		// Получатель метода (`this`) передаётся отдельным аргументом: часть
		// резолверов восстанавливает из него состояние объекта.
		self_raw := if 'self' in rec { js_decode(rec['self']) } else { volfram.Dyn(Undef{}) }
		mut self_dyn := strip_omitted(self_raw)
		// Порядок вставки действий/событий живёт только в несжатом снимке.
		if op.starts_with('ActionCatalog#') || op.starts_with('EventCatalog#')
			|| op.ends_with('#getActionList') || op.ends_with('#getEventList') {
			self_dyn = keep_order(self_dyn, self_raw)
		}

		// Часть методов получает поведение функцией из настроек
		// (`opts.metricNameFormatter: name => name.toUpperCase()`,
		// `references/moleculer/test/unit/metrics/reporters/base.spec.js`).
		// Функция проводом не передаётся — в снимке от неё остаётся только
		// имя в `o`, поэтому её вывод в V невоспроизводим.
		if is_nondeterministic_wire(mod, op, self_raw) {
			st.nondet++
			cs.nondet++
			continue
		}

		// Часть операций случайна только при определённом состоянии объекта
		// (LatencyStrategy#select — лишь пока не накоплены задержки).
		if is_nondeterministic_state(mod, op, self_dyn) {
			st.nondet++
			cs.nondet++
			continue
		}

		// Подмена может быть видна только в снимке после вызова: спека
		// подменяет функцию модуля (`Loggers.resolve = jest.fn(...)`), а не
		// поле получателя.
		if after_raw := rec['self_after'] {
			if is_nondeterministic_after(mod, op, js_decode(after_raw)) {
				st.nondet++
				cs.nondet++
				continue
			}
		}

		// Проверка «в порте нет резолвера» идёт ПОСЛЕ предикатов: иначе
		// невоспроизводимые вызовы (например `ServiceBroker#generateUid`)
		// попадали в «нет в V» и портили отчёт вместо честного «недетерм.».
		if !has_impl(mod, op) {
			st.no_impl++
			cs.no_impl++
			continue
		}

		// REPLAY_TRACE — трассировка перед вызовом: нужна, когда резолвер
		// паникует (V не даёт поймать panic), чтобы видеть последнюю запись.
		if trace {
			println('TRACE ${mod}|${op}|${rec['spec'] or { '' }}|${rec['test'] or { '' }}')
		}
		got := dispatch(mod, op, call_args, self_dyn) or {
			// Резолвер не смог выполнить операцию. Если эталон тоже бросил —
			// это совпадение: порт обязан падать там же, где падает JS.
			// Сравнивать текст ошибки нельзя (в V нет JS-классов, а `IError`
			// несёт только сообщение), поэтому сверяется сам факт исключения.
			if e := rec['error'] {
				st.match++
				cs.match++
				if st.examples.len < 3 && st.match == 1 {
					st.examples << '${op}: JS бросил ${e}, V бросил ${err.msg()} — совпало по факту'
				}
			} else {
				st.differ++
				cs.differ++
				if st.examples.len < 3 {
					st.examples << '${op}: исключение ${err.msg()}'
				}
			}
			continue
		}

		if e := rec['error'] {
			// Эталон бросил исключение — V должен тоже не вернуть значение.
			st.differ++
			cs.differ++
			if st.examples.len < 3 {
				st.examples << '${op}: JS бросил ${e}, V вернул ${canon(got)}'
			}
			continue
		}

		want := js_decode(rec['result'])
		// Результат эталона тоже бывает недетерминированным: метод могли
		// подменить моком в спеке, и тогда он вернул `undefined`, хотя порт
		// обязан вернуть настоящее значение.
		if is_nondeterministic_result(mod, op, call_args, want) {
			st.nondet++
			cs.nondet++
			continue
		}
		ign := ignored_fields(mod, op, call_args)
		// Стек, снятый рантаймом Node, сравнивать не с чем: порт переносит
		// только присланный текст (см. `drop_runtime_stack`).
		want_cmp := drop_runtime_stack(got, want)
		mut matched := false
		// Сравнение идёт по объединению ключей: отсутствующее поле и поле со
		// значением `undefined` для `toEqual` в jest — одно и то же, а порт
		// часть полей не выводит. Маркеры циклов считаются совпавшими с любым
		// значением (см. `same_with`).
		matched = same_with(got, want_cmp, ign)
		if !matched {
			// Порядок ключей в карте V не сохраняет, а JSON/CBOR/MsgPack от
			// него зависят побайтово. Для `serialize` сверяем не байты, а
			// данные: обе стороны разбираются десериализатором порта, и если
			// структуры совпали, кодировки семантически эквивалентны.
			matched = same_after_roundtrip(mod, op, call_args, got, want_cmp, ign)
		}
		mut compared_as_state := false
		if !matched {
			// Мутаторы возвращают не результат (в JS это `undefined`), а
			// карту изменённых полей; сверяем её с состоянием после вызова.
			// Признак мутатора — эталон вернул `undefined`; тогда сравнение
			// по состоянию идёт без требования вложенности ключей.
			// Сначала пробуется прямое сравнение с результатом: методы,
			// возвращающие новый объект (например `toJSON`), сравниваются
			// именно так, даже если ключи результата совпали с полями `self`.
			if after_dyn := rec['self_after'] {
				if after := map_of(js_decode(after_dyn)) {
					if got_map := map_of(got) {
						// Поля, которые захват не смог закодировать, не
						// сравниваем: эталон их просто не передал.
						after_omitted := rec['self_after_omitted'] or { volfram.Dyn(0) }
						gmap := drop_keys(got_map, after_omitted)
						// Сверка по состоянию — только для мутаторов: в JS они
						// возвращают `undefined`. Если эталон вернул объект
						// (например `toJSON`), сравнивать его с состоянием
						// получателя нельзя: это разные вещи.
						want_is_undef := want is Undef
						if gmap.len > 0 && want_is_undef {
							compared_as_state = true
							vstate := state_view(gmap)
							jstate := state_view(subset(after, gmap.keys()))
							matched = same_with(vstate, jstate, ign)
							if !matched && st.examples.len < 3 {
								st.examples << '${op}(${short(call_args)}): ${first_diff(vstate, jstate, ign, '')}'
							}
						}
					}
				}
			}
		}
		if matched {
			st.match++
			cs.match++
		} else {
			st.differ++
			cs.differ++
			if st.examples.len < 3 && !compared_as_state {
				// Сначала точное место расхождения: полные значения бывают
				// длиннее лимита и прячут нужный ключ.
				diff := first_diff(got, want, ign, '')
				if diff.len > 0 {
					st.examples << '${op}(${short(call_args)}): ${diff}'
				} else {
					st.examples << '${op}(${short(call_args)}): V=${short([got])} JS=${short([want])}'
				}
			}
		}
	}

	report(mut stats, order, report_path)
	report_cases(mut cases, case_order, report_path)
}

// same_after_roundtrip — семантическое равенство закодированных данных.
//
// Побайтовое сравнение `serialize` бессмысленно: V-карта неупорядочена, а JS
// пишет ключи в порядке вставки. Зато обе стороны можно разобрать обратно —
// если десериализатор порта даёт из них одну и ту же структуру, кодировки
// переносят одни и те же данные.
fn same_after_roundtrip(mod string, op string, args []volfram.Dyn, got volfram.Dyn, want volfram.Dyn, ign []string) bool {
	if !op.ends_with('#serialize') {
		return false
	}
	if got !is JsBuffer || want !is JsBuffer {
		return false
	}
	typ := str_of(arg(args, 1))
	left := decode_with(mod, got, typ) or { return false }
	right := decode_with(mod, want, typ) or { return false }
	return canon_op(left, ign) == canon_op(right, ign)
}

// decode_with — разбор буфера тем же форматом, что и `serialize`.
fn decode_with(mod string, buf volfram.Dyn, typ string) ?volfram.Dyn {
	raw := ser_bytes(buf)
	decoded := match mod {
		'serializers/json.js', 'serializers/index.js' {
			volfram.new_json_serializer().deserialize(raw, typ) or {
				return none
			}
		}
		'serializers/json-extended.js' {
			volfram.new_json_ext_serializer(volfram.JSONExtSerializerOptions{}).deserialize(raw, typ) or {
				return none
			}
		}
		'serializers/cbor.js' {
			volfram.new_cbor_serializer(volfram.CborSerializerOptions{}).deserialize(raw, typ) or {
				return none
			}
		}
		'serializers/msgpack.js' {
			volfram.new_msgpack_serializer().deserialize(raw, typ) or {
				return none
			}
		}
		'serializers/notepack.js' {
			volfram.new_notepack_serializer().deserialize(raw, typ) or {
				return none
			}
		}
		else {
			return none
		}
	}
	return decoded
}

// subset — карта из перечисленных ключей, которых в исходной нет, пропускает.
fn subset(m map[string]volfram.Dyn, keys []string) map[string]volfram.Dyn {
	mut out := map[string]volfram.Dyn{}
	for k in keys {
		if k in m {
			out[k] = m[k]
		}
	}
	return out
}

// ignored_fields — поля, которые нельзя сравнить между рантаймами.
//
// `stack` отбрасывается всегда: он описывает стек конкретного рантайма.
// `nodeID` у `extractPlainError` подставляет брокер, а в вызов он не попадает.
// `timestamp` у мутаторов метрик — см. `metric_time_passed`.
fn ignored_fields(mod string, op string, args []volfram.Dyn) []string {
	mut out := ['stack']
	if mod == 'errors.js' && op == 'Regenerator#extractPlainError' {
		out << 'nodeID'
	}
	if metric_time_implicit(op, args) {
		out << 'timestamp'
	}
	// `ServiceBroker#getLocalNodeInfo` собирает снимок ЖИВОГО реестра:
	//  * `client` — идентичность рантайма (эталон печатает
	//    `{type:"nodejs", version, langVersion}`, у V она своя);
	//  * `ipList` — адреса интерфейсов машины в момент захвата;
	//  * `seq` — счётчик регенераций за время жизни брокера (`start`/`stop`
	//    двигают его, `references/moleculer/src/registry/registry.js:488-511`);
	//  * `services` — сервисы, зарегистрированные в ТОМ брокере: снимок несёт
	//    объекты `Service`, а каталог реестра из них не восстанавливается.
	// Остальные поля (`hostname`, `instanceID`, `config`, `port`, `metadata`)
	// сверяются как обычно.
	// `params` действия в снимке обрезаны глубиной кодировщика
	// (`MAX_DEPTH = 8` в `scripts/parity/recorder.js`, комментарий,
	// `self.actions → Map → endpoints → action → params`) — захват оставил
	// пустые объекты со списком `o`. Восстанавливать поля правил из ничего
	// нельзя, поэтому у списка действий сравниваются имя, флаги и счётчики.
	if op == 'Registry#getActionList' || op == 'ActionCatalog#list' {
		out << 'params'
	}
	if op == 'ServiceBroker#getLocalNodeInfo' {
		out << 'client'
		out << 'ipList'
		out << 'seq'
		out << 'services'
	}
	// `rate` метрики — значение в минуту, посчитанное по стенным часам между
	// обновлениями (`references/moleculer/src/metrics/rates.js`): в снимке
	// эталона оно зависит от момента захвата, воспроизвести его нельзя.
	// Те же `rate` приходят и в возвращаемых элементах `set`/`increment`:
	// спеки подменяют модуль `metrics/rates` целиком
	// (`jest.mock("../../../../src/metrics/rates")` в
	// `references/moleculer/test/unit/metrics/types/gauge.spec.js:3-11`), и
	// тогда `rate` — литерал `{rate: 123}` из мока, а не вычисленное значение.
	if op in ['BaseMetric#snapshot', 'BaseMetric#toObject', 'GaugeMetric#snapshot',
		'GaugeMetric#toObject', 'CounterMetric#snapshot', 'CounterMetric#toObject',
		'GaugeMetric#set', 'CounterMetric#set', 'InfoMetric#set', 'MetricRegistry#set',
		'MetricRegistry#increment', 'MetricRegistry#decrement',
		// Короткие имена реэкспортных модулей (`metrics/types/index.js`
		// экспортирует `Base`/`Gauge`/`Counter`) и генераторы снимков: в них
		// `rate` тоже приходит из мока `metrics/rates`.
		'Base#snapshot', 'Base#toObject', 'Gauge#snapshot', 'Gauge#toObject',
		'Counter#snapshot', 'Counter#toObject', 'GaugeMetric#generateSnapshot',
		'HistogramMetric#generateSnapshot', 'BaseMetric#generateSnapshot'] {
		out << 'rate'
	}
	// `rate` гистограммы пересчитывается таймером `MetricRate` раз в 5 с
	// (`references/moleculer/src/metrics/rates.js:56-70`): к моменту снимка он
	// зависит от того, сколько тиков успело пройти, а не от вызова.
	if op == 'HistogramMetric#observe' || op == 'MetricRegistry#observe' {
		out << 'rate'
	}
	return out
}

// metric_time_implicit — время метки подставил сам рантайм, а не вызывающий.
//
// В JS `set`/`observe`/`increment`/`decrement` берут `timestamp` аргументом, а
// при отсутствии подставляют `Date.now()` — значение зависит от момента
// прогона, а не от логики порта. Сверять его между JS-захватом и прогоном V
// бессмысленно, поэтому поле отбрасывается ТОЛЬКО там, где время не передали;
// когда время задано явно, оно обязано совпасть.
fn metric_time_implicit(op string, args []volfram.Dyn) bool {
	idx := metric_ts_index(op)
	if idx < 0 {
		return false
	}
	if args.len <= idx {
		return true
	}
	v := args[idx]
	return v is Undef || v is volfram.NullValue
}

// metric_ts_index — позиция аргумента `timestamp` у метода метрики (-1 — нет).
//
// Порядок аргументов взят из `references/moleculer/src/metrics/registry.js`
// (`set(name, value, labels, timestamp)`) и
// `references/moleculer/src/metrics/types/histogram.js:75`
// (`observe(value, labels, timestamp)`).
fn metric_ts_index(op string) int {
	match op {
		'MetricRegistry#set', 'MetricRegistry#increment', 'MetricRegistry#decrement',
		'MetricRegistry#observe' {
			return 3
		}
		'HistogramMetric#observe', 'HistogramMetric#reset', 'GaugeMetric#set',
		'GaugeMetric#increment', 'GaugeMetric#decrement', 'CounterMetric#increment',
		'InfoMetric#set' {
			return 2
		}
		else {
			return -1
		}
	}
}

fn report_cases(mut cases map[string]&CaseStat, order []string, path string) {
	if path == '' {
		return
	}
	mut lines := []string{}
	for key in order {
		c := cases[key]
		lines << '${key}\t${c.total}\t${c.match}\t${c.differ}\t${c.no_impl}\t${c.nondet}'
	}
	os.write_file(path.replace('.tsv', '.cases.tsv'), lines.join('\n') + '\n') or {}
}

fn short(v []volfram.Dyn) string {
	mut s := canon(v)
	// Длину примера можно поднять переменной окружения: при разборе
	// расхождений обрезанный JSON часто скрывает нужный ключ.
	raw := os.getenv('REPLAY_EXAMPLE_LEN')
	limit := if raw == '' { 160 } else { raw.int() }
	if s.len > limit {
		s = s[..limit] + '…'
	}
	return s
}

fn report(mut stats map[string]&OpStat, order []string, path string) {
	mut tot := OpStat{}
	mut lines := []string{}
	mut differ_lines := []string{}
	for key in order {
		st := stats[key]
		tot.total += st.total
		tot.match += st.match
		tot.differ += st.differ
		tot.no_impl += st.no_impl
		tot.nondet += st.nondet
		lines << '${key}\t${st.total}\t${st.match}\t${st.differ}\t${st.no_impl}\t${st.nondet}'
		if st.differ > 0 {
			differ_lines << '### ${key}  (расхождений: ${st.differ} из ${st.total})'
			for ex in st.examples {
				differ_lines << '  - ${ex}'
			}
		}
	}
	checked := tot.match + tot.differ
	rate := if checked > 0 { f64(tot.match) * 100.0 / f64(checked) } else { 0.0 }
	println('проиграно вызовов: ${tot.total}')
	println('  совпало:    ${tot.match}')
	println('  расхождений: ${tot.differ}')
	println('  нет в V:    ${tot.no_impl}')
	println('  недетерм.:  ${tot.nondet}')
	println('совпадение: ${rate:.2f}% из ${checked} сверенных')
	if path != '' {
		os.write_file(path, lines.join('\n') + '\n') or {}
		os.write_file(path.replace('.tsv', '.diff.md'), differ_lines.join('\n') + '\n') or {}
		println('отчёт: ${path}')
	}
}
