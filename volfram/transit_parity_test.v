module volfram

struct ParityTransitDriver {
mut:
	connects      int
	disconnects   int
	subscriptions []string
	balanced_reqs []string
	balanced_evts []string
	topics        []string
	payloads      []map[string]Dyn
	metas         []map[string]Dyn
	fail_connect  bool
	fail_send     bool
}

fn (mut d ParityTransitDriver) connect(error_handler ?TransporterErrorHandler) ! {
	_ = error_handler
	d.connects++
	if d.fail_connect {
		return IError(moleculer_error('connect failed', 500, 'TEST', map[string]Dyn{}))
	}
}
fn (mut d ParityTransitDriver) disconnect() ! { d.disconnects++ }
fn (mut d ParityTransitDriver) subscribe(cmd string, node_id string) ! { d.subscriptions << '${cmd}|${node_id}' }
fn (mut d ParityTransitDriver) subscribe_balanced_request(action string) ! { d.balanced_reqs << action }
fn (mut d ParityTransitDriver) subscribe_balanced_event(event string, group string) ! { d.balanced_evts << '${group}|${event}' }
fn (mut d ParityTransitDriver) send(topic string, data []u8, meta Dyn) ! {
	if d.fail_send { return IError(moleculer_error('send failed', 500, 'TEST', map[string]Dyn{})) }
	d.topics << topic
	value := json_decode_any(data.bytestr()) or { return err }
	d.payloads << as_map(value)
	d.metas << as_map(meta)
}

struct ParityTransitBroker {
mut:
	stopping   bool
	cloning    bool
	calls      int
	events     int
	fatals     []string
	broadcasts []string
	uids       int
	actions    map[string]Dyn
	last_params Dyn
	fail_call  bool
}
fn (mut b ParityTransitBroker) node_id_str() string { return 'node-99' }
fn (mut b ParityTransitBroker) instance_id_str() string { return 'instance-99' }
fn (mut b ParityTransitBroker) protocol_version_str() string { return '5' }
fn (mut b ParityTransitBroker) is_stopping() bool { return b.stopping }
fn (mut b ParityTransitBroker) context_params_cloning() bool { return b.cloning }
fn (mut b ParityTransitBroker) is_metrics_enabled() bool { return false }
fn (mut b ParityTransitBroker) generate_uid() string { b.uids++; return 'generated-${b.uids}' }
fn (mut b ParityTransitBroker) get_local_action_endpoint(action string) ?Dyn {
	return b.actions[action] or { return none }
}
fn (mut b ParityTransitBroker) call_action_handler(endpoint Dyn, mut ctx Context) !AnyValue {
	_ = endpoint
	b.calls++
	b.last_params = ctx.params
	if b.fail_call { return IError(moleculer_error('handler failed', 500, 'HANDLER', map[string]Dyn{})) }
	return any_value(Dyn(true))
}
fn (mut b ParityTransitBroker) emit_local_services(mut ctx Context) !AnyValue { b.events++; b.last_params = ctx.params; return any_value(Dyn(0)) }
fn (mut b ParityTransitBroker) broadcast_local(event string, payload map[string]Dyn) { _ = payload; b.broadcasts << event }
fn (mut b ParityTransitBroker) fatal(message string) { b.fatals << message }

fn parity_transit() (&Transit, &ParityTransitDriver, &ParityTransitBroker) {
	mut driver := &ParityTransitDriver{}
	mut broker := &ParityTransitBroker{}
	mut tx := new_transporter_base(none)
	tx.driver = driver
	tx.hooks.serialize = fn (payload map[string]Dyn, typ string) ![]u8 {
		_ = typ
		return json_encode_any(Dyn(payload)).bytes()
	}
	mut transit := new_transit(broker, tx, TransitOpts{connect_delay_ms: 0})
	tx.connected = true
	transit.connected = true
	transit.is_ready = true
	return transit, driver, broker
}

fn parity_packet(typ string, sender string, extra map[string]Dyn) Packet {
	mut payload := map[string]Dyn{'ver': Dyn('5'), 'sender': Dyn(sender)}
	for k, v in extra { payload[k] = v }
	return new_packet(typ, '', payload)
}

fn parity_buffer_len(value Dyn) int {
	return as_array(as_map(value)['data'] or { Dyn([]Dyn{}) }).len
}

fn parity_request_context(action string, id string, node_id string) Context {
	mut endpoint := &ServiceAction{name: action}
	mut ctx := new_context(none, Dyn(endpoint))
	ctx.action = Dyn(action)
	ctx.id = id
	ctx.request_id = id
	ctx.node_id = node_id
	ctx.set_params(Dyn(map[string]Dyn{'a': Dyn(1)}), false)
	return ctx
}

struct ParityTransitCalls {
mut:
	info_sends    []string
	info_nodes    []string
	info_payloads []map[string]Dyn
	disconnected  []string
	heartbeats    []string
	local_disc    int
}

// case: unit/transit.spec.js#04-should-call-transporter-connect
// case: unit/transit.spec.js#07-should-call-transporter-disconnect-localnodedisconnected
// case: unit/transit.spec.js#08-should-call-publish-with-correct-params
// case: unit/transit.spec.js#09-should-call-makesubscriptions-of-transporter-with-all-topics
fn test_parity_transit_connect_disconnect_subscriptions() {
	mut t, mut driver, _ := parity_transit()
	t.connect() or { assert false; return }
	assert driver.connects == 1
	t.disconnect() or { assert false; return }
	assert driver.disconnects == 1
	t.send_disconnect_packet() or { assert false; return }
	assert driver.topics[driver.topics.len - 1] == 'MOL.DISCONNECT'
	t.make_subscriptions() or { assert false; return }
	assert driver.subscriptions.len >= 4
}

// case: unit/transit.spec.js#16-should-call-requesthandler-if-topic-is-req
// case: unit/transit.spec.js#18-should-call-responsehandler-if-topic-is-res
// case: unit/transit.spec.js#20-should-call-eventhandler-if-topic-is-event
fn test_parity_transit_dispatch_request_response_event() {
	mut t, _, mut broker := parity_transit()
	mut endpoint := &ServiceAction{name: 'users.get'}
	broker.actions['users.get'] = Dyn(endpoint)
	t.message_handler(packet_type_request, parity_packet(packet_type_request, 'node-1', {
		'id': Dyn('r1'), 'action': Dyn('users.get'), 'params': Dyn(map[string]Dyn{'x': Dyn(2)})
	})) or { assert false; return }
	assert broker.calls == 1
	mut req := &TransitPendingRequest{id: 'r2', action: 'users.get', node_id: 'node-1'}
	t.pending_requests['r2'] = req
	t.message_handler(packet_type_response, parity_packet(packet_type_response, 'node-1', {
		'id': Dyn('r2'), 'data': Dyn('answer'), 'success': Dyn(true)
	})) or { assert false; return }
	assert req.done
	assert req.success
	t.message_handler(packet_type_event, parity_packet(packet_type_event, 'node-1', {
		'id': Dyn('e1'), 'event': Dyn('user.created'), 'data': Dyn(map[string]Dyn{'id': Dyn(1)})
	})) or { assert false; return }
	assert broker.events == 1
}

// case: unit/transit.spec.js#22-should-call-sendnodeinfo-if-topic-is-discover
// case: unit/transit.spec.js#23-should-call-broker-registry-nodes-processnodeinfo-if-topic-i
// case: unit/transit.spec.js#24-should-call-broker-registry-disconnected-if-topic-is-disconn
// case: unit/transit.spec.js#25-should-call-broker-registry-nodeheartbeat-if-topic-is-heartb
fn test_parity_transit_discoverer_dispatch() {
	mut t, _, _ := parity_transit()
	mut calls := &ParityTransitCalls{}
	t.set_discoverer_hooks(TransitDiscovererHooks{
		send_local_node_info: fn [mut calls] (node_id string) ! { calls.info_sends << node_id }
		process_remote_node_info: fn [mut calls] (node_id string, payload map[string]Dyn) ! {
			calls.info_nodes << node_id
			calls.info_payloads << payload
		}
		remote_node_disconnected: fn [mut calls] (node_id string, unexpected bool) ! { calls.disconnected << '${node_id}|${unexpected}' }
		heartbeat_received: fn [mut calls] (node_id string, payload map[string]Dyn) ! { _ = payload; calls.heartbeats << node_id }
	})
	t.message_handler(packet_type_discover, parity_packet(packet_type_discover, 'node-1', {})) or { assert false; return }
	t.message_handler(packet_type_info, parity_packet(packet_type_info, 'node-1', {'cpu': Dyn(3)})) or { assert false; return }
	t.message_handler(packet_type_disconnect, parity_packet(packet_type_disconnect, 'node-1', {})) or { assert false; return }
	t.message_handler(packet_type_heartbeat, parity_packet(packet_type_heartbeat, 'node-1', {})) or { assert false; return }
	assert calls.info_sends == ['node-1']
	assert calls.info_nodes == ['node-1']
	assert calls.disconnected == ['node-1|false']
	assert calls.heartbeats == ['node-1']
}

// case: unit/transit.spec.js#26-should-call-broker-registry-nodes-heartbeat-if-topic-is-ping
// case: unit/transit.spec.js#27-should-call-broker-registry-nodes-heartbeat-if-topic-is-pong
fn test_parity_transit_ping_pong_dispatch() {
	mut t, mut driver, _ := parity_transit()
	t.message_handler(packet_type_ping, parity_packet(packet_type_ping, 'node-1', {'id': Dyn('p1'), 'time': Dyn(123)})) or { assert false; return }
	assert driver.topics.len == 1
	assert driver.topics[0] == 'MOL.PONG.node-1'
	t.opts.discoverer.local_node_disconnected = fn () ! {}
	t.message_handler(packet_type_pong, parity_packet(packet_type_pong, 'node-1', {'id': Dyn('p1'), 'time': Dyn(123), 'arrived': Dyn(124)})) or { assert false; return }
}

// case: unit/transit.spec.js#30-should-not-create-packet-if-broker-is-stopping
fn test_parity_transit_stopping_request() {
	mut t, mut driver, mut broker := parity_transit()
	broker.stopping = true
	t.message_handler(packet_type_request, parity_packet(packet_type_request, 'node-1', {'id': Dyn('r-stop'), 'action': Dyn('users.get')})) or { assert false; return }
	assert broker.calls == 0
	assert driver.payloads.len == 1
	assert 'error' in driver.payloads[0]
}


// case: unit/transit.spec.js#72-should-create-packet
// case: unit/transit.spec.js#74-should-create-packet
// case: unit/transit.spec.js#85-should-add-to-pendingrequest-list
fn test_parity_transit_request_packet_and_result() {
	mut t, mut driver, _ := parity_transit()
	mut ctx := parity_request_context('users.get', 'r-basic', 'node-2')
	ctx.meta['trace'] = Dyn('yes')
	mut req := t.request(mut ctx) or { assert false; return }
	assert req.id == 'r-basic'
	assert t.pending_requests.len == 1
	assert driver.topics[0] == 'MOL.REQ.node-2'
	p := driver.payloads[0]
	assert as_string(p['id']) == 'r-basic'
	assert as_string(p['action']) == 'users.get'
	assert as_int(p['level']) == 1
	assert as_bool(p['tracing']) == false
	assert as_string(p['caller']) == ''
	assert as_string(p['requestID']) == 'r-basic'
	assert as_int(p['seq']) == 0
}

// case: unit/transit.spec.js#75-should-broadcast-an-error
fn test_parity_transit_request_send_error() {
	mut t, mut driver, _ := parity_transit()
	driver.fail_send = true
	mut ctx := parity_request_context('users.get', 'r-error', 'node-2')
	mut req := t.request(mut ctx) or { assert false; return }
	assert req.done
	assert req.has_error
	assert !req.success
	assert t.errors.len > 0
	assert 'r-error' !in t.pending_requests
}

// case: unit/transit.spec.js#76-should-send-stream-chunks
// case: unit/transit.spec.js#79-should-send-stream-error
// case: unit/transit.spec.js#80-should-send-stream-objects
fn test_parity_transit_outgoing_request_stream() {
	mut t, mut driver, _ := parity_transit()
	mut stream := new_transit_stream('stream-1', true)
	t.streams['stream-1'] = stream
	mut ctx := parity_request_context('users.upload', 'r-stream', 'node-2')
	ctx.stream = Dyn('stream-1')
	mut req := t.request(mut ctx) or { assert false; return }
	assert as_bool(driver.payloads[0]['stream'])
	assert as_bool(as_map(driver.payloads[0]['headers'])['\$streamObjectMode'])
	t.request_stream_chunk_ref(req, Dyn('chunk')) or { assert false; return }
	assert as_int(driver.payloads[1]['seq']) == 1
	assert as_string(driver.payloads[1]['params']) == 'chunk'
	t.request_stream_end_ref(req) or { assert false; return }
	assert !as_bool(driver.payloads[2]['stream'])
	assert stream.state == .ended
	mut req2 := &TransitPendingRequest{
		id: 'r-stream-error', action: 'users.upload', node_id: 'node-2',
		base_payload: req.base_payload.clone(), ctx: req.ctx, stream: stream,
	}
	t.request_stream_error_ref(req2, moleculer_error('stream failed', 500, 'STREAM', map[string]Dyn{})) or { assert false; return }
	last := driver.payloads[driver.payloads.len - 1]
	assert '\$streamError' in as_map(last['headers'])
	driver.fail_send = true
	t.request_stream_chunk_ref(req2, Dyn('x')) or { assert true; return }
	assert false
}

// case: unit/transit.spec.js#77-should-send-splitted-stream-chunks
// case: unit/transit.spec.js#78-should-send-splitted-stream-chunks-from-finished-stream
fn test_parity_transit_split_request_stream() {
	mut t, mut driver, _ := parity_transit()
	t.opts.max_chunk_size = 3
	mut ctx := parity_request_context('users.upload', 'r-split', 'node-2')
	ctx.stream = Dyn('split-stream')
	mut req := t.request(mut ctx) or { assert false; return }
	data := []u8{len: 8, init: u8(index + 1)}
	t.request_stream_chunk_ref(req, Dyn(data)) or { assert false; return }
	assert driver.payloads.len == 4
	assert parity_buffer_len(driver.payloads[1]['params']) == 3
	assert parity_buffer_len(driver.payloads[2]['params']) == 3
	assert parity_buffer_len(driver.payloads[3]['params']) == 2
	assert as_int(driver.payloads[3]['seq']) == 3
}

// case: unit/transit.spec.js#81-should-call-publish-with-groups-nodeid
// case: unit/transit.spec.js#82-should-call-publish-with-groups-without-nodeid
// case: unit/transit.spec.js#83-should-broadcast-an-error
fn test_parity_transit_send_events() {
	mut t, mut driver, mut broker := parity_transit()
	mut ctx := new_context(none, none)
	ctx.id = 'event-id'
	ctx.request_id = 'event-request'
	ctx.event_name = 'user.created'
	ctx.node_id = 'node-2'
	ctx.endpoint = Dyn('users')
	ctx.event_groups = ['users']
	ctx.set_params(Dyn(map[string]Dyn{'id': Dyn(5)}), false)
	t.send_event(mut ctx) or { assert false; return }
	assert driver.topics[0] == 'MOL.EVENT.node-2'
	assert as_string(driver.payloads[0]['event']) == 'user.created'
	mut broadcast := new_context(none, none)
	broadcast.id = 'event-2'
	broadcast.event_name = 'user.created'
	broadcast.event_type = 'broadcast'
	broadcast.event_groups = ['users', 'audit']
	t.send_event(mut broadcast) or { assert false; return }
	assert driver.topics.len == 3
	assert driver.topics[1].contains('EVENTB.users')
	assert driver.topics[2].contains('EVENTB.audit')
	assert as_bool(driver.payloads[1]['broadcast'])
	driver.fail_send = true
	t.send_event(mut ctx) or {
		assert broker.broadcasts.len > 0
		return
	}
	assert false
}

fn test_parity_transit_remove_pending_by_node() {
	mut t, _, _ := parity_transit()
	mut one := &TransitPendingRequest{id: 'one', action: 'a', node_id: 'node-1'}
	mut two := &TransitPendingRequest{id: 'two', action: 'b', node_id: 'node-2'}
	t.pending_requests['one'] = one
	t.pending_requests['two'] = two
	t.streams['one'] = new_transit_stream('one', false)
	t.streams['two'] = new_transit_stream('two', false)
	t.remove_pending_request_by_node_id('node-1')
	assert 'one' !in t.pending_requests
	assert 'two' in t.pending_requests
	assert 'one' !in t.streams
	assert 'two' in t.streams
	assert one.done && one.has_error
	assert !two.done
}

fn test_parity_transit_response_success_error() {
	mut t, _, _ := parity_transit()
	mut ok := &TransitPendingRequest{id: 'ok', action: 'a', node_id: 'node-1'}
	t.pending_requests['ok'] = ok
	t.response_handler({'id': Dyn('ok'), 'sender': Dyn('node-1'), 'success': Dyn(true), 'data': Dyn(42)})
	assert ok.done && ok.success && !ok.has_error
	assert as_int(ok.data) == 42
	mut bad := &TransitPendingRequest{id: 'bad', action: 'a', node_id: 'node-1'}
	t.pending_requests['bad'] = bad
	t.response_handler({'id': Dyn('bad'), 'sender': Dyn('node-1'), 'success': Dyn(false), 'error': Dyn({'message': Dyn('bad'), 'name': Dyn('MoleculerError')})})
	assert bad.done && bad.has_error && !bad.success
	assert bad.err.message == 'bad'
	assert 'bad' !in t.pending_requests
	t.response_handler({'id': Dyn('missing'), 'sender': Dyn('node-1'), 'success': Dyn(true)})
	assert t.orphan_responses == 1
}

// case: unit/transit.spec.js#90-should-call-publish-with-the-data
// case: unit/transit.spec.js#92-should-broadcast-an-error
fn test_parity_transit_send_response() {
	mut t, mut driver, mut broker := parity_transit()
	meta := map[string]Dyn{'some': Dyn('thing')}
	headers := map[string]Dyn{'contentType': Dyn('json')}
	t.send_response('node-2', '12345', meta, headers, Dyn(map[string]Dyn{'id': Dyn(1)}), none) or { assert false; return }
	assert driver.topics[0] == 'MOL.RES.node-2'
	assert as_string(driver.payloads[0]['id']) == '12345'
	assert as_bool(driver.payloads[0]['success'])
	driver.fail_send = true
	t.send_response('node-2', '12345', meta, headers, Dyn(0), none) or { assert false; return }
	assert broker.broadcasts.len > 0
	assert broker.broadcasts[broker.broadcasts.len - 1] == '\$transit.error'
}

// case: unit/transit.spec.js#93-should-send-stream-chunks
// case: unit/transit.spec.js#94-should-send-stream-chunks
fn test_parity_transit_send_response_stream() {
	mut t, mut driver, _ := parity_transit()
	meta := map[string]Dyn{}
	headers := map[string]Dyn{}
	t.send_response_stream('node-2', 's-res', meta, headers, [Dyn('first'), Dyn('second')], none) or { assert false; return }
	assert driver.payloads.len == 4
	assert as_bool(driver.payloads[0]['stream'])
	assert as_int(driver.payloads[0]['seq']) == 0
	assert as_string(driver.payloads[1]['data']) == 'first'
	assert as_string(driver.payloads[2]['data']) == 'second'
	assert !as_bool(driver.payloads[3]['stream'])
	assert as_int(driver.payloads[3]['seq']) == 3
	mut t2, mut driver2, _ := parity_transit()
	t2.send_response_stream('node-2', 's-err', meta, headers, [Dyn('first')], moleculer_error('stream failed', 500, 'STREAM', map[string]Dyn{})) or { assert false; return }
	assert !as_bool(driver2.payloads[2]['success'])
	assert 'error' in driver2.payloads[2]
}

// case: unit/transit.spec.js#95-should-send-splitted-stream-chunks
fn test_parity_transit_split_response_stream() {
	mut t, mut driver, _ := parity_transit()
	t.opts.max_chunk_size = 4
	data := []u8{len: 10, init: u8(index)}
	t.send_response_stream('node-2', 's-split', map[string]Dyn{}, map[string]Dyn{}, [Dyn(data)], none) or { assert false; return }
	assert driver.payloads.len == 5
	assert parity_buffer_len(driver.payloads[1]['data']) == 4
	assert parity_buffer_len(driver.payloads[2]['data']) == 4
	assert parity_buffer_len(driver.payloads[3]['data']) == 2
	assert as_int(driver.payloads[4]['seq']) == 4
	assert !as_bool(driver.payloads[4]['stream'])
}

// case: unit/transit.spec.js#31-should-not-call-sendresponse-if-stream-chunk-is-received
// case: unit/transit.spec.js#39-should-create-new-stream
// case: unit/transit.spec.js#42-should-create-new-stream
// case: unit/transit.spec.js#45-should-create-new-stream
// case: unit/transit.spec.js#47-should-create-new-stream
fn test_parity_transit_incoming_request_stream() {
	mut t, _, mut broker := parity_transit()
	mut endpoint := &ServiceAction{name: 'users.upload'}
	broker.actions['users.upload'] = Dyn(endpoint)
	mut base := map[string]Dyn{
		'id': Dyn('in-stream'), 'action': Dyn('users.upload'), 'sender': Dyn('node-1'),
		'stream': Dyn(true), 'seq': Dyn(0), 'params': Dyn(map[string]Dyn{}),
		'headers': Dyn(map[string]Dyn{'\$streamObjectMode': Dyn(true)}),
	}
	t.request_handler(base) or { assert false; return }
	assert broker.calls == 1
	assert 'in-stream' in t.pending_req_streams
	stream := t.streams['in-stream'] or { assert false; return }
	mut chunk := base.clone()
	chunk['seq'] = Dyn(1)
	chunk['params'] = Dyn('part')
	t.request_handler(chunk) or { assert false; return }
	assert stream.chunks.len == 1
	mut end := base.clone()
	end['seq'] = Dyn(2)
	end['stream'] = Dyn(false)
	end['params'] = Dyn(0)
	t.request_handler(end) or { assert false; return }
	assert stream.state == .ended
	assert 'in-stream' !in t.pending_req_streams
	assert 'in-stream' !in t.streams
	mut error_stream := base.clone()
	error_stream['id'] = Dyn('in-error')
	error_stream['seq'] = Dyn(0)
	t.request_handler(error_stream) or { assert false; return }
	failed_stream := t.streams['in-error'] or { assert false; return }
	error_stream['seq'] = Dyn(1)
	error_stream['stream'] = Dyn(false)
	error_stream['headers'] = Dyn(map[string]Dyn{'\$streamError': Dyn({'name': Dyn('MoleculerError'), 'message': Dyn('bad')})})
	t.request_handler(error_stream) or { assert false; return }
	assert failed_stream.has_error
	assert 'in-error' !in t.pending_req_streams
	assert 'in-error' !in t.streams
}

fn test_parity_transit_incoming_response_stream() {
	mut t, _, _ := parity_transit()
	mut req := &TransitPendingRequest{id: 'out-stream', action: 'users.get', node_id: 'node-1'}
	t.pending_requests['out-stream'] = req
	t.response_handler({'id': Dyn('out-stream'), 'sender': Dyn('node-1'), 'stream': Dyn(true), 'seq': Dyn(0), 'success': Dyn(true)})
	assert req.done && req.success
	assert 'out-stream' in t.pending_res_streams
	stream := t.streams['out-stream'] or { assert false; return }
	t.response_handler({'id': Dyn('out-stream'), 'sender': Dyn('node-1'), 'stream': Dyn(true), 'seq': Dyn(1), 'data': Dyn('part'), 'success': Dyn(true)})
	assert stream.chunks.len == 1
	t.response_handler({'id': Dyn('out-stream'), 'sender': Dyn('node-1'), 'stream': Dyn(false), 'seq': Dyn(2), 'success': Dyn(true)})
	assert stream.state == .ended
	assert 'out-stream' !in t.pending_requests
	assert 'out-stream' !in t.pending_res_streams
	assert 'out-stream' !in t.streams
}

fn test_parity_transit_invalid_stream_action_allocates_nothing() {
	mut t, _, _ := parity_transit()
	t.request_handler({
		'id': Dyn('missing-action'), 'action': Dyn('missing.action'), 'sender': Dyn('node-1'),
		'stream': Dyn(true), 'seq': Dyn(2), 'params': Dyn('not retained'),
	}) or { assert false; return }
	assert 'missing-action' !in t.pending_req_streams
	assert 'missing-action' !in t.pending_res_streams
	assert 'missing-action' !in t.pending_requests
	assert 'missing-action' !in t.streams
}

fn test_parity_transit_request_stream_pool_chunk_cap_cleans_all_maps() {
	mut t, _, mut broker := parity_transit()
	t.opts.max_stream_pool_chunks = 1
	mut endpoint := &ServiceAction{name: 'users.upload'}
	broker.actions['users.upload'] = Dyn(endpoint)
	mut base := map[string]Dyn{
		'id': Dyn('request-pool-cap'), 'action': Dyn('users.upload'), 'sender': Dyn('node-1'),
		'stream': Dyn(true), 'seq': Dyn(2), 'params': Dyn('second'),
	}
	t.request_handler(base) or { assert false; return }
	stream := t.streams['request-pool-cap'] or { assert false; return }
	pending := t.pending_req_streams['request-pool-cap'] or { assert false; return }
	assert pending.pool.len == 1
	assert pending.pool_bytes == json_encode_any(Dyn(base)).len
	mut third := base.clone()
	third['seq'] = Dyn(3)
	third['params'] = Dyn('third')
	t.request_handler(third) or { assert false; return }
	assert stream.is_destroyed()
	assert broker.calls == 0
	assert 'request-pool-cap' !in t.pending_req_streams
	assert 'request-pool-cap' !in t.pending_res_streams
	assert 'request-pool-cap' !in t.pending_requests
	assert 'request-pool-cap' !in t.streams
}

fn test_parity_transit_response_stream_pool_byte_cap_cleans_all_maps() {
	mut t, _, _ := parity_transit()
	t.opts.max_stream_pool_bytes = 128
	mut req := &TransitPendingRequest{id: 'response-pool-cap', action: 'users.get', node_id: 'node-1'}
	t.pending_requests['response-pool-cap'] = req
	t.response_handler({
		'id': Dyn('response-pool-cap'), 'sender': Dyn('node-1'), 'stream': Dyn(true),
		'seq': Dyn(0), 'success': Dyn(true),
	})
	stream := t.streams['response-pool-cap'] or { assert false; return }
	t.response_handler({
		'id': Dyn('response-pool-cap'), 'sender': Dyn('node-1'), 'stream': Dyn(true),
		'seq': Dyn(2), 'success': Dyn(true), 'data': Dyn('x'.repeat(256)),
	})
	assert stream.is_destroyed()
	assert req.done && req.has_error && !req.success
	assert req.err.typ == 'STREAM_POOL_LIMIT'
	assert 'response-pool-cap' !in t.pending_req_streams
	assert 'response-pool-cap' !in t.pending_res_streams
	assert 'response-pool-cap' !in t.pending_requests
	assert 'response-pool-cap' !in t.streams
}

fn test_parity_transit_out_of_order_request_pool_drains_and_closes() {
	mut t, _, mut broker := parity_transit()
	mut endpoint := &ServiceAction{name: 'users.upload'}
	broker.actions['users.upload'] = Dyn(endpoint)
	mut base := map[string]Dyn{
		'id': Dyn('request-out-of-order'), 'action': Dyn('users.upload'), 'sender': Dyn('node-1'),
		'stream': Dyn(true), 'seq': Dyn(2), 'params': Dyn('second'),
	}
	mut initial := base.clone()
	initial['seq'] = Dyn(0)
	initial['params'] = Dyn(map[string]Dyn{})
	t.request_handler(initial) or { assert false; return }
	t.request_handler(base) or { assert false; return }
	mut first := base.clone()
	first['seq'] = Dyn(1)
	first['params'] = Dyn('first')
	t.request_handler(first) or { assert false; return }
	assert broker.calls == 1
	stream := t.streams['request-out-of-order'] or { assert false; return }
	pending := t.pending_req_streams['request-out-of-order'] or { assert false; return }
	assert stream.chunks.len == 2
	assert as_string(stream.chunks[0]) == 'first'
	assert as_string(stream.chunks[1]) == 'second'
	assert pending.pool.len == 0
	assert pending.pool_bytes == 0
	mut end := base.clone()
	end['seq'] = Dyn(3)
	end['stream'] = Dyn(false)
	end['params'] = Dyn(0)
	t.request_handler(end) or { assert false; return }
	assert stream.state == .ended
	assert 'request-out-of-order' !in t.pending_req_streams
	assert 'request-out-of-order' !in t.streams
}

fn test_parity_transit_out_of_order_response_pool_drains_and_closes() {
	mut t, _, _ := parity_transit()
	mut req := &TransitPendingRequest{id: 'response-out-of-order', action: 'users.get', node_id: 'node-1'}
	t.pending_requests['response-out-of-order'] = req
	t.response_handler({
		'id': Dyn('response-out-of-order'), 'sender': Dyn('node-1'), 'stream': Dyn(true),
		'seq': Dyn(0), 'success': Dyn(true),
	})
	stream := t.streams['response-out-of-order'] or { assert false; return }
	t.response_handler({
		'id': Dyn('response-out-of-order'), 'sender': Dyn('node-1'), 'stream': Dyn(true),
		'seq': Dyn(2), 'success': Dyn(true), 'data': Dyn('second'),
	})
	t.response_handler({
		'id': Dyn('response-out-of-order'), 'sender': Dyn('node-1'), 'stream': Dyn(true),
		'seq': Dyn(1), 'success': Dyn(true), 'data': Dyn('first'),
	})
	pending := t.pending_res_streams['response-out-of-order'] or { assert false; return }
	assert stream.chunks.len == 2
	assert as_string(stream.chunks[0]) == 'first'
	assert as_string(stream.chunks[1]) == 'second'
	assert pending.pool.len == 0
	assert pending.pool_bytes == 0
	t.response_handler({
		'id': Dyn('response-out-of-order'), 'sender': Dyn('node-1'), 'stream': Dyn(false),
		'seq': Dyn(3), 'success': Dyn(true),
	})
	assert stream.state == .ended
	assert 'response-out-of-order' !in t.pending_res_streams
	assert 'response-out-of-order' !in t.pending_requests
	assert 'response-out-of-order' !in t.streams
}

fn test_parity_transit_poll_expires_request_and_response_streams() {
	mut t, _, mut broker := parity_transit()
	mut endpoint := &ServiceAction{name: 'users.upload'}
	broker.actions['users.upload'] = Dyn(endpoint)
	t.request_handler({
		'id': Dyn('expire-request'), 'action': Dyn('users.upload'), 'sender': Dyn('node-1'),
		'stream': Dyn(true), 'seq': Dyn(0), 'params': Dyn(map[string]Dyn{}),
	}) or { assert false; return }
	mut req := &TransitPendingRequest{id: 'expire-response', action: 'users.get', node_id: 'node-1'}
	t.pending_requests['expire-response'] = req
	t.response_handler({
		'id': Dyn('expire-response'), 'sender': Dyn('node-1'), 'stream': Dyn(true),
		'seq': Dyn(0), 'success': Dyn(true),
	})
	request_pending := t.pending_req_streams['expire-request'] or { assert false; return }
	response_pending := t.pending_res_streams['expire-response'] or { assert false; return }
	request_stream := t.streams['expire-request'] or { assert false; return }
	response_stream := t.streams['expire-response'] or { assert false; return }
	assert request_pending.timeout_at > 0
	assert response_pending.timeout_at > 0
	deadline := if request_pending.timeout_at > response_pending.timeout_at {
		request_pending.timeout_at
	} else {
		response_pending.timeout_at
	}
	t.poll(deadline)
	assert request_stream.is_destroyed()
	assert response_stream.is_destroyed()
	assert req.done && req.has_error && !req.success
	assert req.err.typ == 'REQUEST_TIMEOUT'
	assert 'expire-request' !in t.pending_req_streams
	assert 'expire-request' !in t.streams
	assert 'expire-response' !in t.pending_res_streams
	assert 'expire-response' !in t.pending_requests
	assert 'expire-response' !in t.streams
}

fn test_parity_transit_repeated_publish_failures_do_not_exhaust_queue() {
	mut t, mut driver, _ := parity_transit()
	t.opts.max_queue_size = 1
	driver.fail_send = true
	for i in 0 .. 3 {
		id := 'publish-failure-${i}'
		mut ctx := parity_request_context('users.upload', id, 'node-2')
		ctx.stream = Dyn(id)
		t.streams[id] = new_transit_stream(id, false)
		req := t.request(mut ctx) or { assert false; return }
		assert req.done && req.has_error && !req.success
		assert id !in t.pending_requests
		assert id !in t.pending_req_streams
		assert id !in t.pending_res_streams
		assert id !in t.streams
	}
	assert t.pending_requests.len == 0
}

// case: unit/transit.spec.js#96-should-call-publish-with-correct-params
// case: unit/transit.spec.js#97-should-broadcast-an-error
// case: unit/transit.spec.js#98-should-call-publish-with-correct-params
// case: unit/transit.spec.js#99-should-broadcast-an-error
// case: unit/transit.spec.js#100-should-not-call-publish-while-not-connected
// case: unit/transit.spec.js#101-should-not-call-publish-while-not-ready
// case: unit/transit.spec.js#102-should-call-publish-with-correct-params-if-has-nodeid
// case: unit/transit.spec.js#103-should-call-publish-with-correct-params-if-has-no-nodeid-dis
// case: unit/transit.spec.js#104-should-broadcast-an-error
fn test_parity_transit_discovery_helpers() {
	mut t, mut driver, mut broker := parity_transit()
	t.discover_nodes() or { assert false; return }
	assert driver.topics[0] == 'MOL.DISCOVER'
	t.discover_node('node-2') or { assert false; return }
	assert driver.topics[1] == 'MOL.DISCOVER.node-2'
	t.connected = false
	t.send_node_info({'cpu': Dyn(1)}, 'node-2') or { assert false; return }
	assert driver.topics.len == 2
	t.connected = true
	t.is_ready = false
	t.send_node_info({'cpu': Dyn(1)}, 'node-2') or { assert false; return }
	assert driver.topics.len == 2
	t.is_ready = true
	t.send_node_info({'cpu': Dyn(1)}, 'node-2') or { assert false; return }
	assert driver.topics[2] == 'MOL.INFO.node-2'
	t.send_node_info({'cpu': Dyn(1)}, '') or { assert false; return }
	assert driver.topics[3] == 'MOL.INFO'
	driver.fail_send = true
	t.discover_nodes() or { assert broker.broadcasts.len > 0 }
	t.discover_node('') or { assert broker.broadcasts.len > 1 }
	t.send_node_info({'cpu': Dyn(1)}, 'node-2') or { assert broker.broadcasts.len > 2; return }
	assert false
}

// case: unit/transit.spec.js#107-should-call-publish-with-correct-params
// case: unit/transit.spec.js#108-should-broadcast-an-error
fn test_parity_transit_ping_pong_packets() {
	mut t, mut driver, mut broker := parity_transit()
	t.send_ping('node-2', 'ping-1') or { assert false; return }
	assert as_string(driver.payloads[0]['id']) == 'ping-1'
	t.send_ping('node-2', '') or { assert false; return }
	assert broker.uids == 1
	assert as_string(driver.payloads[1]['id']) == 'generated-1'
	t.send_pong({'sender': Dyn('node-2'), 'id': Dyn('ping-1'), 'time': Dyn(10)}) or { assert false; return }
	assert driver.topics[2] == 'MOL.PONG.node-2'
	driver.fail_send = true
	t.send_pong({'sender': Dyn('node-2'), 'id': Dyn('ping-1'), 'time': Dyn(10)}) or { assert true; return }
	assert false
}

// case: unit/transit.spec.js#110-should-call-publish-with-correct-params
// case: unit/transit.spec.js#111-should-broadcast-an-error
fn test_parity_transit_heartbeat_packets() {
	mut t, mut driver, _ := parity_transit()
	mut node := new_node('node-99')
	node.cpu = 12
	node.seq = 7
	t.send_heartbeat(node) or { assert false; return }
	assert driver.topics[0] == 'MOL.HEARTBEAT'
	assert as_int(driver.payloads[0]['cpu']) == 12
	driver.fail_send = true
	t.send_heartbeat(node) or { assert true; return }
	assert false
}

// case: unit/transit.spec.js#112-should-call-transporter-prepublish
fn test_parity_transit_publish_errors() {
	mut t, mut driver, _ := parity_transit()
	t.publish(new_packet(packet_type_info, 'node-2', Dyn({'x': Dyn(1)}))) or { assert false; return }
	assert driver.topics.len == 1
	driver.fail_send = true
	t.publish(new_packet(packet_type_info, 'node-2', Dyn({'x': Dyn(1)}))) or { assert true; return }
	assert false
}
