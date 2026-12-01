module vanadium

// Порт `test/unit/context.spec.js` из MoleculerJS.

// FakeBroker — минимальная реализация BrokerAPI для тестов контекста.
struct FakeBroker {
mut:
	calls []string
}

fn (b FakeBroker) node_id_str() string {
	return 'node-test'
}

fn (b FakeBroker) generate_uid() string {
	return generate_token()
}

fn (b FakeBroker) max_call_level() int {
	return 3
}

fn (b FakeBroker) call_action(action string, params Dyn, opts CallingOptions) !AnyValue {
	return any_value(params)
}

fn (b FakeBroker) mcall_actions(defs []CallDefinition, opts CallingOptions) ![]AnyValue {
	mut out := []AnyValue{cap: defs.len}
	for d in defs {
		out << any_value(d.params)
	}
	return out
}

fn (b FakeBroker) emit_event(event string, data Dyn, opts EmitOptions) !AnyValue {
	return any_value(data)
}

fn (b FakeBroker) broadcast_event(event string, data Dyn, opts EmitOptions) !AnyValue {
	return any_value(data)
}

fn test_new_context_has_node_and_id() {
	broker := BrokerAPI(FakeBroker{})
	ctx := new_context(broker, none)
	assert ctx.node_id == 'node-test'
	assert ctx.id != ''
	assert ctx.request_id == ctx.id
	assert ctx.level == 1
	assert ctx.parent_id == ''
}

fn test_context_create_with_parent_increments_level() {
	broker := BrokerAPI(FakeBroker{})
	mut parent := new_context(broker, none)
	child := context_create(broker, none, none, CallingOptions{
		parent_ctx: &parent
	})
	assert child.level == 2
	assert child.parent_id == parent.id
	assert child.request_id == parent.request_id
}

fn test_context_create_merges_meta() {
	broker := BrokerAPI(FakeBroker{})
	mut parent := new_context(broker, none)
	parent.meta['from_parent'] = Dyn('p')
	child := context_create(broker, none, none, CallingOptions{
		parent_ctx: &parent
		meta:       {
			'from_child': Dyn('c')
		}
	})
	assert as_string(child.meta['from_parent'] or { Dyn('') }) == 'p'
	assert as_string(child.meta['from_child'] or { Dyn('') }) == 'c'
}

fn test_context_create_sets_params() {
	broker := BrokerAPI(FakeBroker{})
	ctx := context_create(broker, none, Dyn(map[string]Dyn{'id': Dyn(12)}), CallingOptions{})
	params := as_map(ctx.params)
	assert as_int(params['id'] or { Dyn(0) }) == 12
}

fn test_context_create_request_id_from_opts() {
	broker := BrokerAPI(FakeBroker{})
	ctx := context_create(broker, none, none, CallingOptions{
		request_id: 'req-42'
	})
	assert ctx.request_id == 'req-42'
}

fn test_context_copy_keeps_fields() {
	broker := BrokerAPI(FakeBroker{})
	mut ctx := new_context(broker, none)
	ctx.meta['a'] = Dyn(1)
	ctx.params = Dyn('payload')
	ctx.level = 5
	cp := ctx.copy(none)
	assert cp.meta['a'] or { Dyn(0) } == Dyn(1)
	assert as_string(cp.params) == 'payload'
	assert cp.level == 5
	assert cp.request_id == ctx.request_id
	assert cp.id != ctx.id
}

fn test_context_call_without_broker_fails() {
	mut ctx := new_context(none, none)
	ctx.call('a.b', Dyn(''), CallingOptions{}) or {
		assert err.msg().contains('no broker')
		return
	}
	assert false
}

fn test_context_call_passes_params() {
	broker := BrokerAPI(FakeBroker{})
	mut ctx := new_context(broker, none)
	res := ctx.call('a.b', Dyn('hello'), CallingOptions{}) or { panic(err) }
	assert as_string(res.value) == 'hello'
}

fn test_context_call_respects_max_call_level() {
	broker := BrokerAPI(FakeBroker{})
	mut ctx := new_context(broker, none)
	ctx.level = 3
	ctx.call('a.b', Dyn(''), CallingOptions{}) or {
		assert err.msg().contains('Request level is reached the limit')
		return
	}
	assert false
}

fn test_context_mcall_returns_results() {
	broker := BrokerAPI(FakeBroker{})
	mut ctx := new_context(broker, none)
	res := ctx.mcall([
		CallDefinition{
			action: 'a.one'
			params: Dyn(1)
		},
		CallDefinition{
			action: 'a.two'
			params: Dyn(2)
		},
	], CallingOptions{}) or { panic(err) }
	assert res.len == 2
	assert as_int(res[0].value) == 1
	assert as_int(res[1].value) == 2
}

fn test_merge_meta() {
	mut ctx := Context{
		meta: map[string]Dyn{}
	}
	merge_meta(mut ctx, {
		'a': Dyn(1)
		'b': Dyn(2)
	})
	assert ctx.meta.len == 2
}

fn test_to_info() {
	broker := BrokerAPI(FakeBroker{})
	mut ctx := new_context(broker, none)
	ctx.action = Dyn('users.get')
	info := ctx.to_info()
	assert info.id == ctx.id
	assert info.level == 1
	assert info.action or { '' } == 'users.get'
}
