module vanadium

fn test_broker_smoke() {
	b := new_service_broker(BrokerOptions{
		node_id:           'test-node'
		internal_services: false
	})!
	assert b.node_id == 'test-node'
}
