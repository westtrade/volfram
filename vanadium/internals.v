module vanadium

// Порт `src/internals.js` из MoleculerJS — служебный сервис `$node`.
//
// В JS модуль экспортирует функцию, возвращающую схему сервиса `$node` с
// действиями `list`, `services`, `actions`, `events`, `health`, `options`,
// `metrics`. Обработчики обращаются к `this.broker.registry` и
// `this.broker.options`.
//
// Отличия от JS (осознанные):
//   * вместо `this.broker` — интерфейс `InternalsBackend`, который реализует
//     брокер (или тестовая заглушка). Так `internals.v` не зависит от
//     незапортированных `broker.v`/`registry.v`;
//   * `handler(ctx)` — замыкание, захватывающее backend;
//   * `params` схемы остаются «сырыми» картами (`map[string]Dyn`) в том же
//     формате, что и в JS, — их проверяет `middlewares_validator.v`;
//   * `$node.metrics` при выключенных метриках возвращает `IError` с
//     `MoleculerClientError("Metrics feature is disabled", 400, "METRICS_DISABLED")`;
//   * `utils.safetyObject(this.broker.options, this.broker.options)` →
//     `safety_object(...)` (см. `utils.v`).

// InternalsBackend — то, что служебный сервис `$node` берёт у брокера.
pub interface InternalsBackend {
	get_node_list(params map[string]Dyn) AnyValue
	get_service_list(params map[string]Dyn) AnyValue
	get_action_list(params map[string]Dyn) AnyValue
	get_event_list(params map[string]Dyn) AnyValue
	get_health() AnyValue
	get_broker_options() AnyValue
	list_metrics(params map[string]Dyn) AnyValue
	is_metrics_enabled() bool
}

// internals_action_params — `params` действия в формате схемы MoleculerJS.
fn internals_bool_param(def bool) Dyn {
	mut m := map[string]Dyn{}
	m['type'] = Dyn('boolean')
	m['optional'] = Dyn(true)
	m['convert'] = Dyn(true)
	m['default'] = Dyn(def)
	return Dyn(m)
}

fn internals_multi_param() Dyn {
	mut rules := []Dyn{}
	mut r1 := map[string]Dyn{}
	r1['type'] = Dyn('string')
	rules << Dyn(r1)
	mut r2 := map[string]Dyn{}
	r2['type'] = Dyn('array')
	r2['items'] = Dyn('string')
	rules << Dyn(r2)
	mut m := map[string]Dyn{}
	m['type'] = Dyn('multi')
	m['optional'] = Dyn(true)
	m['rules'] = Dyn(rules)
	return Dyn(m)
}

// internals_params_of — параметры вызова контекста как карта.
pub fn internals_params_of(ctx &Context) map[string]Dyn {
	if ctx.params is map[string]Dyn {
		return ctx.params
	}
	return map[string]Dyn{}
}

// node_schema — схема служебного сервиса `$node` (порт `module.exports`).
pub fn node_schema(backend InternalsBackend) ServiceSchema {
	mut actions := map[string]ServiceActionInput{}

	mut list_params := map[string]Dyn{}
	list_params['withServices'] = internals_bool_param(false)
	list_params['onlyAvailable'] = internals_bool_param(false)
	actions['list'] = ServiceActionInput{
		cache:   false
		params:  list_params
		handler: fn [backend] (ctx &Context) !AnyValue {
			return backend.get_node_list(internals_params_of(ctx))
		}
	}

	mut services_params := map[string]Dyn{}
	services_params['onlyLocal'] = internals_bool_param(false)
	services_params['skipInternal'] = internals_bool_param(false)
	services_params['withActions'] = internals_bool_param(false)
	services_params['withEvents'] = internals_bool_param(false)
	services_params['onlyAvailable'] = internals_bool_param(false)
	services_params['grouping'] = internals_bool_param(true)
	actions['services'] = ServiceActionInput{
		cache:   false
		params:  services_params
		handler: fn [backend] (ctx &Context) !AnyValue {
			return backend.get_service_list(internals_params_of(ctx))
		}
	}

	mut actions_params := map[string]Dyn{}
	actions_params['onlyLocal'] = internals_bool_param(false)
	actions_params['skipInternal'] = internals_bool_param(false)
	actions_params['withEndpoints'] = internals_bool_param(false)
	actions_params['onlyAvailable'] = internals_bool_param(false)
	actions['actions'] = ServiceActionInput{
		cache:   false
		params:  actions_params
		handler: fn [backend] (ctx &Context) !AnyValue {
			return backend.get_action_list(internals_params_of(ctx))
		}
	}

	mut events_params := map[string]Dyn{}
	events_params['onlyLocal'] = internals_bool_param(false)
	events_params['skipInternal'] = internals_bool_param(false)
	events_params['withEndpoints'] = internals_bool_param(false)
	events_params['onlyAvailable'] = internals_bool_param(false)
	actions['events'] = ServiceActionInput{
		cache:   false
		params:  events_params
		handler: fn [backend] (ctx &Context) !AnyValue {
			return backend.get_event_list(internals_params_of(ctx))
		}
	}

	actions['health'] = ServiceActionInput{
		cache:   false
		handler: fn [backend] (ctx &Context) !AnyValue {
			return backend.get_health()
		}
	}

	actions['options'] = ServiceActionInput{
		cache:   false
		handler: fn [backend] (ctx &Context) !AnyValue {
			return any_value(safety_object(backend.get_broker_options().value))
		}
	}

	mut metrics_params := map[string]Dyn{}
	metrics_params['types'] = internals_multi_param()
	metrics_params['includes'] = internals_multi_param()
	metrics_params['excludes'] = internals_multi_param()
	actions['metrics'] = ServiceActionInput{
		cache:   false
		params:  metrics_params
		handler: fn [backend] (ctx &Context) !AnyValue {
			if !backend.is_metrics_enabled() {
				return IError(moleculer_client_error('Metrics feature is disabled', 400,
					'METRICS_DISABLED', map[string]Dyn{}))
			}
			return backend.list_metrics(internals_params_of(ctx))
		}
	}

	return ServiceSchema{
		name:    '$node'
		actions: actions
	}
}
