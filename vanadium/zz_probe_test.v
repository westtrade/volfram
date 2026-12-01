module vanadium

fn test_zz_probe_registry_actions() {
	rec := new_recorder()
	mut r := new_registry(make_test_broker(rec)) or {
		assert false, err.msg()
		return
	}
	mut actions := map[string]Dyn{}
	actions['greet'] = Dyn(action_schema('greet'))
	svc := new_service_item(r.nodes.local_node, service_schema('greeter', '', actions,
		map[string]Dyn{}), true)
	r.register_local_service(svc)
	println('after1 services=${r.services.count()} actions=${r.actions.count()} names=${r.actions.names()}')
	r.register_local_service(svc)
	println('after2 services=${r.services.count()} actions=${r.actions.count()} names=${r.actions.names()}')
	println('has greet: ${r.actions.is_available('greet')} get: ${r.actions.get('greet') != none}')
}
