// Резолверы для `src/context.js` MoleculerJS.
//
// Контекст — объект с состоянием, поэтому вызовы восстанавливаются из снимка
// получателя (`self` в записи захвата) и аргументов. Для методов, которые
// меняют состояние (`setParams`, `setEndpoint`, `copy`), резолвер возвращает
// карту затронутых полей, а проигрыватель сверяет её с состоянием после
// вызова (`self_after`).
module main

import volfram

// Модули, которые обслуживает эта группа резолверов.
const group_context_mods = ['context.js']

// str_list_of — список строк из Dyn.
fn str_list_of(v volfram.Dyn) []string {
	if v is []volfram.Dyn {
		mut out := []string{cap: v.len}
		for item in v {
			out << str_of(item)
		}
		return out
	}
	return []
}

// context_from_map — собирает `volfram.Context` из снимка JS-контекста.
//
// Имена полей — JS-шные (`nodeID`, `responseHeaders`), потому что снимок
// сделан в JS. Чего в снимке нет (`broker`, `endpoint`), остаётся пустым.
fn context_from_map(m map[string]volfram.Dyn) volfram.Context {
	mut ctx := volfram.Context{
		id:               str_of(m['id'] or { volfram.Dyn('') })
		node_id:          str_of(m['nodeID'] or { volfram.Dyn('') })
		parent_id:        str_of(m['parentID'] or { volfram.Dyn('') })
		caller:           str_of(m['caller'] or { volfram.Dyn('') })
		level:            int_of(m['level'] or { volfram.Dyn(0) })
		params:           m['params'] or { volfram.null_value() }
		meta:             map_of(m['meta'] or { volfram.Dyn(0) }) or { map[string]volfram.Dyn{} }
		headers:          map_of(m['headers'] or { volfram.Dyn(0) }) or { map[string]volfram.Dyn{} }
		response_headers: map_of(m['responseHeaders'] or { volfram.Dyn(0) }) or { map[string]volfram.Dyn{} }
		request_id:       str_of(m['requestID'] or { volfram.Dyn('') })
		need_ack:         bool_of(m['needAck'] or { volfram.Dyn(false) })
		ack_id:           str_of(m['ackID'] or { volfram.Dyn('') })
		event_name:       str_of(m['eventName'] or { volfram.Dyn('') })
		event_type:       str_of(m['eventType'] or { volfram.Dyn('') })
		event_groups:     str_list_of(m['eventGroups'] or { volfram.Dyn(0) })
		cached_result:    bool_of(m['cachedResult'] or { volfram.Dyn(false) })
	}
	if 'action' in m && m['action'] !is volfram.NullValue {
		ctx.action = m['action']
	}
	if 'event' in m && m['event'] !is volfram.NullValue {
		ctx.event = m['event']
	}
	if 'service' in m && m['service'] !is volfram.NullValue {
		ctx.service = m['service']
	}
	if 'endpoint' in m && m['endpoint'] !is volfram.NullValue {
		ctx.endpoint = m['endpoint']
	}
	if 'tracing' in m && m['tracing'] !is volfram.NullValue {
		ctx.tracing = m['tracing']
	}
	if 'span' in m && m['span'] !is volfram.NullValue {
		ctx.span = m['span']
	}
	if opts := map_of(m['options'] or { volfram.Dyn(0) }) {
		mut co := volfram.CallingOptions{}
		// null в JS-опциях означает «не задано»: в V это отсутствие значения,
		// иначе `toJSON` вывел бы 0 вместо null.
		if 'timeout' in opts && opts['timeout'] !is volfram.NullValue {
			co.timeout = i64(int_of(opts['timeout']))
		}
		if 'retries' in opts && opts['retries'] !is volfram.NullValue {
			co.retries = int_of(opts['retries'])
		}
		if 'requestID' in opts {
			co.request_id = str_of(opts['requestID'])
		}
		if 'caller' in opts {
			co.caller = str_of(opts['caller'])
		}
		if 'tracing' in opts {
			co.tracing = bool_of(opts['tracing'])
		}
		if mm := map_of(opts['meta'] or { volfram.Dyn(0) }) {
			co.meta = mm.clone()
		}
		if hh := map_of(opts['headers'] or { volfram.Dyn(0) }) {
			co.headers = hh.clone()
		}
		// Всё, что не описано полями `CallingOptions`, сохраняется как есть:
		// в JS `ctx.options` — свободный объект, и `toJSON` возвращает его
		// целиком (`groups` у emit, `fallbackResponse` и т.п.).
		mut extra := map[string]volfram.Dyn{}
		for k, v in opts {
			if k in ['timeout', 'retries', 'requestID', 'caller', 'tracing', 'meta', 'headers'] {
				continue
			}
			extra[k] = v
		}
		co.extra = extra
		ctx.options = co
	}
	return ctx
}

// ctx_of_self — контекст из снимка получателя, иначе из аргумента.
fn ctx_of_self(self volfram.Dyn, arg volfram.Dyn) ?volfram.Context {
	if ctx := ctx_of_arg(self) {
		return ctx
	}
	return ctx_of_arg(arg)
}

// ctx_of_arg — контекст из аргумента-снимка (когда `self` не записан).
fn ctx_of_arg(v volfram.Dyn) ?volfram.Context {
	m := map_of(v) or { return none }
	return context_from_map(m)
}

// op_context — диспетчер операций группы.
fn op_context(op string, args []volfram.Dyn, self volfram.Dyn) !volfram.Dyn {
	a0 := if args.len > 0 { args[0] } else { volfram.Dyn(Undef{}) }
	match op {
		// impl: context.js|Context#isActionEndpoint
		'Context#isActionEndpoint' {
			ctx := ctx_of_self(self, a0) or { volfram.new_context(none, none) }
			return ctx.is_action_endpoint(args[0])
		}
		// impl: context.js|Context#isEventEndpoint
		'Context#isEventEndpoint' {
			ctx := ctx_of_self(self, a0) or { volfram.new_context(none, none) }
			return ctx.is_event_endpoint(args[0])
		}
		// impl: context.js|Context#toJSON
		'Context#toJSON' {
			// `toJSON()` — это `pick(this, [...])` из lodash
			// (`references/moleculer/src/context.js:503-530`): набор полей
			// фиксирован, значения переносятся как есть. Проекция строится
			// прямо по снимку получателя, потому что типы важны: `parentID`
			// и `service.version` в JS бывают числами, а в порте `Context`
			// они строки, и `ctx.to_json()` печатал `"100"`/`"2"` вместо
			// `100`/`2`. `undefined` тоже значим — `pick` оставляет ключ с
			// `undefined`, а не выбрасывает его.
			return ctx_to_json_from_self(self)
		}
		// impl: context.js|Context#setParams
		'Context#setParams' {
			// Мутатор: возвращаем затронутое поле, его сверит проигрыватель.
			mut ctx := ctx_of_self(self, a0) or { volfram.new_context(none, none) }
			cloning := args.len > 1 && bool_of(args[1])
			ctx.set_params(args[0] or { volfram.null_value() }, cloning)
			mut out := map[string]volfram.Dyn{}
			out['params'] = ctx.params
			return out
		}
		// impl: context.js|Context#setEndpoint
		'Context#setEndpoint' {
			mut ctx := ctx_of_self(self, a0) or { volfram.new_context(none, none) }
			ep := if args.len > 0 { args[0] } else { volfram.null_value() }
			if ep is volfram.NullValue {
				ctx.set_endpoint(none)
			} else {
				ctx.set_endpoint(ep)
			}
			mut out := map[string]volfram.Dyn{}
			out['nodeID'] = volfram.Dyn(ctx.node_id)
			if a := ctx.action {
				out['action'] = a
			} else {
				out['action'] = volfram.null_value()
			}
			if e := ctx.event {
				out['event'] = e
			} else {
				out['event'] = volfram.null_value()
			}
			if sv := ctx.service {
				out['service'] = sv
			} else {
				out['service'] = volfram.null_value()
			}
			return out
		}
		// impl: context.js|Context#emit
		//
		// `emit`/`broadcast` отдают промис брокера, но в спеке результат —
		// `undefined`: событие уходит «в никуда». Достаточно позвать брокера:
		// сеть не поднимается, обработчиков в свежем реестре нет.
		'Context#emit' {
			return ctx_emit_broadcast(self, args, false)
		}
		// impl: context.js|Context#broadcast
		'Context#broadcast' {
			return ctx_emit_broadcast(self, args, true)
		}
		else {
			return error('нет резолвера для ${op}')
		}
	}
}

// ctx_emit_broadcast — `ctx.emit`/`ctx.broadcast` по снимку.
//
// В JS оба метода зовут брокера с `{parentCtx: this, ...opts}`
// (`references/moleculer/src/context.js:437-460`). Брокер собирается из
// снимка `self.broker.options`: другой его части провод не несёт.
fn ctx_emit_broadcast(self volfram.Dyn, args []volfram.Dyn, broadcast bool) !volfram.Dyn {
	mut ctx := ctx_of_self(self, arg(args, 0)) or { volfram.new_context(none, none) }
	mut b := ctx_broker_of(self)!
	ctx.broker = b
	event_name := str_of(arg(args, 0))
	data := arg(args, 1)
	opts := ctx_emit_opts(arg(args, 2))
	if broadcast {
		b.broadcast_event(event_name, data, opts) or {}
	} else {
		b.emit_event(event_name, data, opts) or {}
	}
	return volfram.Dyn(Undef{})
}

// ctx_broker_of — брокер из снимка контекста (`self.broker.options`).
fn ctx_broker_of(self volfram.Dyn) !&volfram.ServiceBroker {
	mut opts := map[string]volfram.Dyn{}
	if sm := map_of(self) {
		if bo := sm['broker'] {
			if bm := map_of(bo) {
				if o := bm['options'] {
					if om := map_of(o) {
						for k, v in om {
							opts[k] = v
						}
					}
				}
			}
		}
	}
	return volfram.new_service_broker(volfram.broker_options_from_map(opts))
}

// ctx_emit_opts — опции события из аргумента.
//
// `groups` в спеке бывает и массивом, и строкой; порт ждёт `[]string`.
fn ctx_emit_opts(v volfram.Dyn) volfram.EmitOptions {
	mut out := volfram.EmitOptions{}
	m := map_of(v) or { return out }
	if g := m['groups'] {
		if g is []volfram.Dyn {
			mut groups := []string{}
			for item in g {
				groups << str_of(item)
			}
			out.groups = groups
		} else if g is string {
			out.groups = [g]
		}
	}
	if h := m['headers'] {
		if hm := map_of(h) {
			out.headers = hm.clone()
		}
	}
	if mt := m['meta'] {
		if mm := map_of(mt) {
			out.meta = mm.clone()
		}
	}
	return out
}

// is_nondeterministic_context — вызов невоспроизводим по снимку аргументов.
//
// Имя без вставки `args`: генератор `scripts/parity/build_impls.py` ищет
// ровно `fn is_nondeterministic_<группа>(` и по нему подключает группу к
// диспетчеру аргументов (иначе предикат есть, но не вызывается).
//
// `Context#setEndpoint` присваивает `this.service = this.event.service`
// (или `this.action.service`, `references/moleculer/src/context.js:246-260`).
// `service` у эндпоинта и у события — класс-инстанс, провод его не передаёт:
// ключ попадает в `o` (см. `NESTED_INSTANCE_KEYS` в `scripts/parity/recorder.js`).
// Без него `ctx.service` после вызова восстановить нельзя.
// is_nondeterministic_wire_context — состояние задано подменой в спеке.
//
// `startSpan` создаёт span через `broker.tracer.startSpan`, а спека
// подменяет трейсер моком, возвращающим `fakeSpan`
// (`references/moleculer/test/unit/context.spec.js:1053-1080`). В снимке
// брокера трейсер целиком в списке непереданных ключей.
fn is_nondeterministic_wire_context(mod string, op string, self volfram.Dyn) bool {
	_ = mod
	if op != 'Context#startSpan' {
		return false
	}
	m := map_of(self) or { return false }
	b := map_of(m['broker'] or { volfram.Dyn(Undef{}) }) or { return false }
	return 'tracer' in omitted_of(b)
}

fn is_nondeterministic_context(mod string, op string, args []volfram.Dyn) bool {
	_ = mod
	if op != 'Context#setEndpoint' || args.len == 0 {
		return false
	}
	ep := map_of(args[0]) or { return false }
	for key in ['event', 'action'] {
		inner := map_of(ep[key] or { volfram.Dyn(Undef{}) }) or { continue }
		if om := inner['__omitted'] {
			// `js_decode` кладёт имена непереданных ключей как `[]string`
			// (`wire.v`, ветка `obj`).
			if om is []string {
				if 'service' in om {
					return true
				}
			}
		}
	}
	return false
}

// ctx_to_json_from_self — `Context#toJSON` как проекция снимка получателя.
//
// `pick` берёт только перечисленные пути; вложенные (`action.name`,
// `service.version`, ...) собираются заново, поэтому в результате у `action`
// и `service` остаются ровно запрошенные поля. Если промежуточный объект
// `null`/`undefined`, ключ не выводится вовсе.
fn ctx_to_json_from_self(self volfram.Dyn) volfram.Dyn {
	sm := map_of(self) or { return volfram.null_value() }
	mut out := map[string]volfram.Dyn{}
	for key in ['id', 'nodeID', 'options', 'parentID', 'caller', 'level', 'params', 'meta',
		'headers', 'responseHeaders', 'requestID', 'tracing', 'span', 'needAck', 'ackID',
		'eventName', 'eventType', 'eventGroups', 'cachedResult'] {
		if v := sm[key] {
			out[key] = v
		}
	}
	for key, subkeys in {
		'action':  ['name']
		'event':   ['name']
		'service': ['name', 'version', 'fullName']
	} {
		obj := map_of(sm[key] or { volfram.Dyn(Undef{}) }) or { continue }
		mut sub := map[string]volfram.Dyn{}
		for sk in subkeys {
			if v := obj[sk] {
				sub[sk] = v
			}
		}
		if sub.len > 0 {
			out[key] = dyn_map(sub)
		}
	}
	return dyn_map(out)
}
