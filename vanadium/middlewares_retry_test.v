module vanadium

// Тесты порта `src/middlewares/retry.js`:
//   * выключенная политика не оборачивает вызов;
//   * повтор до успеха, число вызовов/задержек/метрик как в JS;
//   * исчерпание `retries` возвращает последнюю ошибку;
//   * не-retryable ошибка не повторяется;
//   * удалённый вызов с локальным endpoint не повторяется на исполнителе;
//   * `ctx.options.retries` перекрывает политику, `action.retryPolicy`
//     сливается с политикой middleware;
//   * формула задержки, `retry_attempts_from_error`/`retry_delay_from_error`
//     (расширения порта) и `created()`-регистрация метрики.

@[heap]
struct RetryTestCounter {
mut:
	calls      int
	fail_until int
}

@[heap]
struct RetryTestRecorder {
mut:
	sleeps  []i64
	logs    []string
	metrics []string
}

fn (r &RetryTestRecorder) sleep(ms i64) {
	unsafe {
		r.sleeps << ms
	}
}

fn (r &RetryTestRecorder) log(message string, meta map[string]Dyn) {
	_ = meta
	unsafe {
		r.logs << message
	}
}

fn (r &RetryTestRecorder) metric(name string, labels map[string]Dyn, value f64) {
	_ = labels
	_ = value
	unsafe {
		r.metrics << name
	}
}

// retry_test_state — состояние middleware с политикой и хуками.
fn retry_test_state(r &RetryTestRecorder, policy RetryPolicy) &RetryMiddleware {
	return &RetryMiddleware{
		policy:  policy
		logger:  r.log
		metrics: r.metric
		sleeper: r.sleep
	}
}

fn retry_test_policy() RetryPolicy {
	mut policy := retry_default_policy()
	policy.enabled = true
	policy.retries = 3
	policy.delay = 10
	policy.max_delay = 1000
	policy.factor = 2.0
	return policy
}

fn retry_test_ctx() &Context {
	return &Context{
		id:         'ctx-1'
		node_id:    'node-1'
		request_id: 'req-1'
		params:     Dyn(0)
	}
}

fn retry_test_action() Dyn {
	mut m := map[string]Dyn{}
	m['name'] = Dyn('posts.find')
	m['service'] = Dyn(map[string]Dyn{'fullName': Dyn('posts')})
	return Dyn(m)
}

// retry_test_flaky — падает `fail_until` раз, затем возвращает значение.
fn retry_test_flaky(c &RetryTestCounter, fail_until int) ActionHandler {
	return fn [c, fail_until] (ctx &Context) !AnyValue {
		unsafe {
			c.calls++
		}
		if c.calls <= fail_until {
			return IError(moleculer_retryable_error('flaky', 500, 'FLAKY', map[string]Dyn{}))
		}
		return any_value(Dyn('ok'))
	}
}

fn test_retry_disabled_passes_handler_through() {
	r := &RetryTestRecorder{}
	mut policy := retry_default_policy()
	policy.enabled = false
	state := retry_test_state(r, policy)
	c := &RetryTestCounter{}
	handler := retry_local_action(state, retry_test_flaky(c, 5), retry_test_action())
	ctx := retry_test_ctx()
	handler(ctx) or {
		assert c.calls == 1
		assert r.sleeps.len == 0
		return
	}
	assert false, 'expected error'
}

fn test_retry_repeats_until_success() {
	r := &RetryTestRecorder{}
	state := retry_test_state(r, retry_test_policy())
	c := &RetryTestCounter{}
	handler := retry_local_action(state, retry_test_flaky(c, 2), retry_test_action())
	ctx := retry_test_ctx()
	res := handler(ctx) or {
		assert false, 'unexpected error: ${err}'
		return
	}
	assert as_string(res.value) == 'ok'
	assert c.calls == 3
	assert r.sleeps.len == 2
	assert r.sleeps[0] == 10
	assert r.sleeps[1] == 20
	assert r.metrics.len == 2
	assert r.metrics[0] == moleculer_request_retry_attempts_total
	assert r.logs.len == 2
	assert state.retried() == 2
}

fn test_retry_gives_up_after_retries() {
	r := &RetryTestRecorder{}
	state := retry_test_state(r, retry_test_policy())
	c := &RetryTestCounter{}
	handler := retry_local_action(state, retry_test_flaky(c, 100), retry_test_action())
	ctx := retry_test_ctx()
	handler(ctx) or {
		assert c.calls == 4
		assert r.sleeps.len == 3
		assert r.sleeps[2] == 40
		assert r.metrics.len == 4
		assert err is MoleculerError
		assert (err as MoleculerError).name == 'MoleculerRetryableError'
		return
	}
	assert false, 'expected error'
}

fn test_retry_skips_non_retryable_error() {
	r := &RetryTestRecorder{}
	state := retry_test_state(r, retry_test_policy())
	c := &RetryTestCounter{}
	inner := fn [c] (ctx &Context) !AnyValue {
		unsafe {
			c.calls++
		}
		return IError(moleculer_error('fatal', 400, 'FATAL', map[string]Dyn{}))
	}
	handler := retry_local_action(state, inner, retry_test_action())
	ctx := retry_test_ctx()
	handler(ctx) or {
		assert c.calls == 1
		assert r.sleeps.len == 0
		assert r.metrics.len == 0
		return
	}
	assert false, 'expected error'
}

fn test_retry_skips_remote_call_with_local_endpoint() {
	r := &RetryTestRecorder{}
	mut policy := retry_test_policy()
	mut state := retry_test_state(r, policy)
	state.broker_node_id = 'node-A'
	c := &RetryTestCounter{}
	handler := retry_local_action(state, retry_test_flaky(c, 100), retry_test_action())
	mut ctx := retry_test_ctx()
	ctx.node_id = 'node-B'
	ctx.endpoint = Dyn(map[string]Dyn{'local': Dyn(true)})
	handler(ctx) or {
		assert c.calls == 1
		assert r.sleeps.len == 0
		return
	}
	assert false, 'expected error'
}

fn test_retry_context_retries_overrides_policy() {
	r := &RetryTestRecorder{}
	state := retry_test_state(r, retry_test_policy())
	c := &RetryTestCounter{}
	handler := retry_local_action(state, retry_test_flaky(c, 100), retry_test_action())
	mut ctx := retry_test_ctx()
	ctx.options.retries = 1
	handler(ctx) or {
		assert c.calls == 2
		assert r.sleeps.len == 1
		return
	}
	assert false, 'expected error'
}

fn test_retry_action_policy_is_merged() {
	r := &RetryTestRecorder{}
	mut policy := retry_default_policy()
	policy.enabled = false
	policy.retries = 5
	policy.delay = 100
	state := retry_test_state(r, policy)
	c := &RetryTestCounter{}
	mut action_map := map[string]Dyn{}
	action_map['name'] = Dyn('posts.find')
	action_map['service'] = Dyn(map[string]Dyn{'fullName': Dyn('posts')})
	mut action_policy := map[string]Dyn{}
	action_policy['enabled'] = Dyn(true)
	action_policy['retries'] = Dyn(1)
	action_policy['delay'] = Dyn(7)
	action_map['retryPolicy'] = Dyn(action_policy)
	handler := retry_local_action(state, retry_test_flaky(c, 1), Dyn(action_map))
	ctx := retry_test_ctx()
	res := handler(ctx) or {
		assert false, 'unexpected error: ${err}'
		return
	}
	assert as_string(res.value) == 'ok'
	assert c.calls == 2
	assert r.sleeps.len == 1
	assert r.sleeps[0] == 7
}

fn test_retry_delay_formula() {
	assert retry_policy_delay(.exponential, 100, 2.0, 1000, 1) == 100
	assert retry_policy_delay(.exponential, 100, 2.0, 1000, 2) == 200
	assert retry_policy_delay(.exponential, 100, 2.0, 1000, 3) == 400
	assert retry_policy_delay(.exponential, 100, 2.0, 1000, 10) == 1000
	assert retry_policy_delay(.fixed, 100, 2.0, 1000, 3) == 100
	assert retry_policy_delay(.linear, 100, 2.0, 1000, 3) == 300
	assert retry_policy_delay(.open, 100, 2.0, 1000, 3) == 0
	assert retry_policy_delay(.exponential, 100, 2.0, 0, 3) == 400
	assert retry_policy_kind('FIXED') == .fixed
	assert retry_policy_kind('linear') == .linear
	assert retry_policy_kind('unknown') == .exponential
}

fn test_retry_helpers_from_error() {
	mut data := map[string]Dyn{}
	data['retryAttempts'] = Dyn(2)
	data['retryDelay'] = Dyn(250)
	err := IError(moleculer_retryable_error('flaky', 500, 'FLAKY', data))
	mut policy := retry_test_policy()
	assert retry_attempts_from_error(err) == 2
	assert retry_delay_from_error(err, policy) == 250

	mut data2 := map[string]Dyn{}
	data2['retries'] = Dyn(3)
	err2 := IError(moleculer_retryable_error('flaky', 500, 'FLAKY', data2))
	assert retry_attempts_from_error(err2) == 3
	assert retry_delay_from_error(err2, policy) == 40

	assert retry_attempts_from_error(error('plain')) == 0
	assert retry_delay_from_error(error('plain'), policy) == policy.delay
	policy.max_delay = 100
	assert retry_delay_from_error(err, policy) == 100
}

fn test_retry_call_hook_used_for_retries() {
	r := &RetryTestRecorder{}
	mut policy := retry_test_policy()
	policy.retries = 2
	mut state := retry_test_state(r, policy)
	c := &RetryTestCounter{}
	hook_calls := &RetryTestCounter{}
	state.call_hook = fn [hook_calls] (action_name string, params Dyn, ctx &Context) !AnyValue {
		_ = action_name
		_ = params
		_ = ctx
		unsafe {
			hook_calls.calls++
		}
		if hook_calls.calls < 2 {
			return IError(moleculer_retryable_error('hook fail', 500, 'HOOK', map[string]Dyn{}))
		}
		return any_value(Dyn('hooked'))
	}
	handler := retry_local_action(state, retry_test_flaky(c, 100), retry_test_action())
	ctx := retry_test_ctx()
	res := handler(ctx) or {
		assert false, 'unexpected error: ${err}'
		return
	}
	assert as_string(res.value) == 'hooked'
	assert c.calls == 0
	assert hook_calls.calls == 2
	assert r.sleeps.len == 1
}

fn test_retry_created_marks_registration() {
	r := &RetryTestRecorder{}
	state := retry_test_state(r, retry_test_policy())
	mw := retry_middleware_from(state)
	assert !state.registration()
	mw.created(Dyn(0)) or { assert false, 'created failed: ${err}' }
	assert state.registration()
	reg := retry_metric_registration()
	assert reg.name == moleculer_request_retry_attempts_total
	assert reg.typ == 'counter'
	assert reg.label_names.len == 2
	assert reg.description == 'Number of retries'
}

fn test_retry_remote_action_wraps_too() {
	r := &RetryTestRecorder{}
	state := retry_test_state(r, retry_test_policy())
	c := &RetryTestCounter{}
	handler := retry_remote_action(state, retry_test_flaky(c, 1), retry_test_action())
	ctx := retry_test_ctx()
	res := handler(ctx) or {
		assert false, 'unexpected error: ${err}'
		return
	}
	assert as_string(res.value) == 'ok'
	assert c.calls == 2
	assert r.sleeps.len == 1
}
