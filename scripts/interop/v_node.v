// Сквозной interop-узел: V-брокер с TCP-транспортом, к которому подключается
// настоящая JS-нода Moleculer (`scripts/interop/js_node.cjs`).
//
// Здесь же лежат два адаптера, которых не хватает порту, чтобы связать
// `ServiceBroker` ↔ `Transit` ↔ `TcpTransporter`:
//   * `BrokerAdapter` реализует `volfram.TransitBrokerAPI` поверх брокера
//     (у `ServiceBroker` другие сигнатуры — см. `volfram/transit.v:114`);
//   * `TransitAdapter` реализует `volfram.TransitAPI` поверх `Transit`
//     и конкретного транспорта (адаптеру нужен `poll`, которого нет
//     в `TransporterBase`).
//
// Строки, которые проверяет `scripts/interop/run.sh`, начинаются с `INTEROP `.
module main

import os
import time
import volfram

// ── мелкие хелперы над Dyn ──────────────────────────────────────────────────

fn dstr(v volfram.Dyn) string {
	if v is string {
		return v
	}
	return ''
}

fn dint(v volfram.Dyn) i64 {
	if v is i64 {
		return v
	}
	if v is int {
		return i64(v)
	}
	if v is f64 {
		return i64(v)
	}
	return 0
}

// ── адаптер брокера для транзита ────────────────────────────────────────────

struct BrokerAdapter {
mut:
	b &volfram.ServiceBroker = unsafe { nil }
}

fn (mut a BrokerAdapter) node_id_str() string {
	return a.b.node_id
}

fn (mut a BrokerAdapter) instance_id_str() string {
	return a.b.instance_id
}

fn (mut a BrokerAdapter) protocol_version_str() string {
	return volfram.protocol_version
}

fn (mut a BrokerAdapter) is_stopping() bool {
	return a.b.stopping
}

fn (mut a BrokerAdapter) context_params_cloning() bool {
	return a.b.options.context_params_cloning
}

fn (mut a BrokerAdapter) is_metrics_enabled() bool {
	return a.b.is_metrics_enabled()
}

fn (mut a BrokerAdapter) generate_uid() string {
	return a.b.generate_uid()
}

// get_local_action_endpoint — в JS возвращает `ActionEndpoint`; адаптеру
// достаточно имени действия, поэтому наружу отдаётся строка, а обработчик
// ищется в `local_action_handlers` (см. `call_action_handler`).
fn (mut a BrokerAdapter) get_local_action_endpoint(action string) ?volfram.Dyn {
	if action in a.b.local_action_handlers {
		return volfram.Dyn(action)
	}
	return none
}

fn (mut a BrokerAdapter) call_action_handler(endpoint volfram.Dyn, mut ctx volfram.Context) !volfram.AnyValue {
	return a.b.local_call(dstr(endpoint), ctx.params, ctx)
}

fn (mut a BrokerAdapter) emit_local_services(mut ctx volfram.Context) !volfram.AnyValue {
	return a.b.emit_local_services(&ctx)
}

fn (mut a BrokerAdapter) broadcast_local(event string, payload map[string]volfram.Dyn) {
	a.b.broadcast_local(event, volfram.Dyn(payload), volfram.BrokerEmitOptions{}) or {}
}

fn (mut a BrokerAdapter) fatal(message string) {
	a.b.fatals << message
}

// ── адаптер транзита для брокера ────────────────────────────────────────────

struct TransitAdapter {
mut:
	t  &volfram.Transit        = unsafe { nil }
	tx &volfram.TcpTransporter = unsafe { nil }
}

fn (mut a TransitAdapter) is_connected() bool {
	return a.t.connected
}

fn (mut a TransitAdapter) has_built_in_balancer() bool {
	return true
}

fn (mut a TransitAdapter) connect() ! {
	a.t.connect()!
}

fn (mut a TransitAdapter) disconnect() ! {
	a.t.disconnect()!
}

fn (mut a TransitAdapter) ready() ! {
	a.t.ready()
}

fn (mut a TransitAdapter) poll(now_ms i64) {
	a.t.poll(now_ms)
}

fn (mut a TransitAdapter) send_node_info(info map[string]volfram.Dyn, node_id string) ! {
	a.t.send_node_info(info, node_id)!
}

fn (mut a TransitAdapter) discover_node(node_id string) ! {
	a.t.discover_node(node_id)!
}

fn (mut a TransitAdapter) discover_nodes() ! {
	a.t.discover_nodes()!
}

fn (mut a TransitAdapter) set_discoverer_hooks(hooks volfram.TransitDiscovererHooks) {
	a.t.set_discoverer_hooks(hooks)
}

// send — шов `TransitAPI` для служебных пакетов (ping/pong/info/discover).
// События сюда больше не ходят: брокер зовёт `send_event` (как в 0.15.2).
fn (mut a TransitAdapter) send(cmd string, packet map[string]volfram.Dyn) ! {
	match cmd {
		'info' {
			a.t.send_node_info(packet, '')
		}
		'ping' {
			a.t.send_ping(dstr(packet['nodeID']), dstr(packet['id']))
		}
		'pong' {
			a.t.send_pong(packet)
		}
		'discover' {
			a.t.publish(volfram.new_packet(volfram.packet_gossip_req, '', volfram.Dyn(packet)))
		}
		else {}
	}
}

// send_event — брокер зовёт его на каждый удалённый эндпоинт
// (`transit.sendEvent(ctx)` в 0.15.2).
fn (mut a TransitAdapter) send_event(mut ctx volfram.Context) ! {
	a.t.send_event(mut ctx)!
}

// request — JS `transit.request(ctx)`. В V промисов нет: отправляем запрос
// и крутим `poll` транспорта и транзита, пока не придёт ответ или не истечёт
// таймаут. Ровно так же устроены синхронные ожидания в тестах транспорта.
fn (mut a TransitAdapter) request(node_id string, packet map[string]volfram.Dyn, timeout i64) !map[string]volfram.Dyn {
	mut ctx := volfram.Context{}
	ctx.id = dstr(packet['id'])
	ctx.node_id = node_id
	ctx.params = packet['params']
	ctx.level = int(dint(packet['level']))
	ctx.action = dstr(packet['action'])

	req := a.t.request(mut ctx)!
	limit := if timeout > 0 { timeout } else { 30000 }
	deadline := time.now().unix_milli() + limit
	for !req.done && time.now().unix_milli() < deadline {
		now := time.now().unix_milli()
		a.tx.poll(now)
		a.t.poll(now)
		time.sleep(2 * time.millisecond)
	}
	if !req.done {
		return IError(volfram.moleculer_error('Request timeout', 504, 'REQUEST_TIMEOUT',
			map[string]volfram.Dyn{}))
	}
	if req.has_error {
		return IError(req.err)
	}
	mut res := map[string]volfram.Dyn{}
	res['data'] = req.data
	return res
}

// ── сервис ──────────────────────────────────────────────────────────────────

fn add_handler(ctx &volfram.Context) !volfram.AnyValue {
	p := ctx.params
	if p is map[string]volfram.Dyn {
		return volfram.any_value(volfram.Dyn(dint(p['a']) + dint(p['b'])))
	}
	return volfram.any_value(volfram.Dyn(0))
}

fn echo_handler(ctx &volfram.Context) !volfram.AnyValue {
	return volfram.any_value(ctx.params)
}

fn slow_handler(ctx &volfram.Context) !volfram.AnyValue {
	time.sleep(120 * time.millisecond)
	return volfram.any_value(volfram.Dyn('slow-ok'))
}

fn fail_handler(ctx &volfram.Context) !volfram.AnyValue {
	return IError(volfram.moleculer_error('boom from V', 422, 'V_BOOM',
		map[string]volfram.Dyn{'reason': volfram.Dyn('test')}))
}

fn on_from_js(ctx &volfram.Context) !volfram.AnyValue {
	println('INTEROP v.event.from.js=${volfram.json_encode_any(ctx.params)}')
	return volfram.any_value(volfram.Dyn(volfram.null_value()))
}

fn main() {
	port := if os.args.len > 1 { os.args[1].int() } else { 4711 }
	run_secs := if os.args.len > 2 { os.args[2].int() } else { 20 }

	mut o := map[string]volfram.Dyn{}
	o['host'] = volfram.Dyn('127.0.0.1')
	o['port'] = volfram.Dyn(port)
	o['udpDiscovery'] = volfram.Dyn(false)
	o['gossipPeriod'] = volfram.Dyn(1)
	mut transporter := volfram.new_tcp_transporter(volfram.Dyn(o))

	ser := volfram.new_json_serializer()
	transporter.TransporterBase.hooks = volfram.TransporterHooks{
		serialize:   fn [ser] (payload map[string]volfram.Dyn, typ string) ![]u8 {
			return ser.serialize(payload, typ)
		}
		deserialize: fn [ser] (buf []u8, typ string) !map[string]volfram.Dyn {
			return ser.deserialize(buf, typ)
		}
	}

	mut broker := volfram.new_service_broker(volfram.BrokerOptions{
		node_id:     'v-node'
		namespace:   'interop'
		transporter: volfram.Dyn(transporter)
		log_level:   'info'
	}) or {
		eprintln('INTEROP v.error=broker: ${err}')
		return
	}

	volfram.new_service(broker.adapter, volfram.ServiceSchema{
		name:    'math'
		events: {
			'from.js': volfram.ServiceEventInput{
				handler: on_from_js
			}
		}
		actions: {
			'add':  volfram.ServiceActionInput{
				handler: add_handler
			}
			'echo': volfram.ServiceActionInput{
				handler: echo_handler
			}
			'slow': volfram.ServiceActionInput{
				handler: slow_handler
			}
			'fail': volfram.ServiceActionInput{
				handler: fail_handler
			}
		}
	}) or {
		eprintln('INTEROP v.error=service: ${err}')
		return
	}

	// Транзит создаётся ДО `start()`: `start()` зовёт `transit.connect()`
	// и `wire_transit()`, который прокидывает транзит-швы в обнаружитель.
	mut opts := volfram.TransitOpts{}
	opts.connect_delay_ms = 0
	transit := volfram.new_transit(BrokerAdapter{
		b: broker
	}, &transporter.TransporterBase, opts)
	mut transit_adapter := TransitAdapter{
		t:  transit
		tx: transporter
	}
	broker.transit = volfram.TransitAPI(transit_adapter)

	broker.start() or {
		eprintln('INTEROP v.error=start: ${err}')
		return
	}
	println('INTEROP v.started=${port}')

	// Готовность: js-node появляется в реестре по HELLO раньше, чем приходит
	// INFO с действиями и событиями, поэтому ждём именно каталог, а не время.
	ready_deadline := time.now().unix_milli() + 15000
	mut ready := false
	for time.now().unix_milli() < ready_deadline {
		now := time.now().unix_milli()
		transporter.poll(now)
		transit.poll(now)
		if broker.registry.actions.get('jsmath.mul') != none
			&& broker.registry.events.all_endpoints('from.v', []).len > 0 {
			ready = true
			break
		}
		time.sleep(2 * time.millisecond)
	}
	println('INTEROP v.ready=${ready}')
	println('INTEROP v.remote.actions=${broker.registry.get_action_list(map[string]volfram.Dyn{}).len}')

	if res := broker.call('jsmath.mul', volfram.Dyn(map[string]volfram.Dyn{
		'a': volfram.Dyn(6)
		'b': volfram.Dyn(7)
	}), volfram.BrokerCallOptions{}) {
		println('INTEROP v.call.mul=${volfram.json_encode_any(res.value)}')
	} else {
		println('INTEROP v.call.mul.error=${err.msg()}')
	}
	if res := broker.call('jsmath.whoami', volfram.Dyn(map[string]volfram.Dyn{}), volfram.BrokerCallOptions{}) {
		println('INTEROP v.call.whoami=${volfram.json_encode_any(res.value)}')
	} else {
		println('INTEROP v.call.whoami.error=${err.msg()}')
	}
	if res := broker.call('math.slow', volfram.Dyn(map[string]volfram.Dyn{}), volfram.BrokerCallOptions{}) {
		println('INTEROP v.call.slow=${volfram.json_encode_any(res.value)}')
	} else {
		println('INTEROP v.call.slow.error=${err.msg()}')
	}
	broker.emit('from.v', volfram.Dyn(map[string]volfram.Dyn{
		'msg': volfram.Dyn('hello-js')
		'n':   volfram.Dyn(9)
	}), volfram.BrokerEmitOptions{}) or {
		println('INTEROP v.emit.error=${err.msg()}')
	}
	println('INTEROP v.emit.ok=1')

	deadline := time.now().unix_milli() + i64(run_secs) * 1000
	for time.now().unix_milli() < deadline {
		now := time.now().unix_milli()
		transporter.poll(now)
		transit.poll(now)
		time.sleep(2 * time.millisecond)
	}

	println('INTEROP v.transit.warnings=${transit.warnings.len}')
	println('INTEROP v.transit.errors=${transit.errors.len}')
	broker.stop() or {}
	println('INTEROP v.stopped=1')
}
