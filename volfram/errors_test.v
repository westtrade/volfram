module volfram

// any_str — значение Dyn как строка (для проверок data в тестах).
fn any_str(v Dyn) string {
	return v as string
}

fn test_timeout_error() {
	// Эталон: `class TimeoutError extends ExtendableError {}` —
	// `references/moleculer/src/errors.js:55`. У него только `name` и `message`:
	// ни `code`, ни `type` не заданы (`undefined` в JS), `retryable` = false.
	err := timeout_error('Operation timed out')
	assert err.name == 'TimeoutError'
	assert err.message == 'Operation timed out'
	assert err.code() == 0
	assert err.typ == ''
	assert err.retryable == false
}

fn test_moleculer_error() {
	data := map[string]Dyn{'key': 'value'}
	err := moleculer_error('Something went wrong', 500, 'INTERNAL_ERROR', data)
	assert err.message == 'Something went wrong'
	assert err.code() == 500
	assert err.typ == 'INTERNAL_ERROR'
	assert any_str(err.data['key']) == 'value'
	assert err.retryable == false
}

fn test_moleculer_retryable_error() {
	data := map[string]Dyn{'key': 'value'}
	err := moleculer_retryable_error('Temporary failure', 503, 'SERVICE_UNAVAILABLE', data)
	assert err.message == 'Temporary failure'
	assert err.code() == 503
	assert err.typ == 'SERVICE_UNAVAILABLE'
	assert err.retryable == true
}

fn test_broker_disconnected_error() {
	err := broker_disconnected_error()
	assert err.code() == 502
	assert err.typ == 'BAD_GATEWAY'
	assert err.retryable == true
	assert err.message.contains('disconnected')
}

fn test_moleculer_server_error() {
	data := map[string]Dyn{'key': 'value'}
	err := moleculer_server_error('Server error', 500, 'SERVER_ERROR', data)
	assert err.code() == 500
	assert err.retryable == true
}

fn test_moleculer_client_error_default_code() {
	err := moleculer_client_error('Bad request', 0, 'CLIENT_ERROR', {})
	assert err.code() == 400
	assert err.retryable == false
}

fn test_moleculer_client_error_custom_code() {
	err := moleculer_client_error('Bad request', 418, 'TEAPOT', {})
	assert err.code() == 418
	assert err.retryable == false
}

fn test_service_not_found_error_with_node_and_action() {
	data := map[string]Dyn{
		'nodeID': 'node-1'
		'action': 'math.add'
	}
	err := service_not_found_error(data)
	assert err.code() == 404
	assert err.typ == 'SERVICE_NOT_FOUND'
	assert err.retryable == true
	assert err.message == "Service 'math.add' is not found on 'node-1' node."
}

fn test_service_not_found_error_with_action_only() {
	data := map[string]Dyn{'action': 'math.add'}
	err := service_not_found_error(data)
	assert err.message == "Service 'math.add' is not found."
}

fn test_service_not_found_error_with_service_and_version() {
	data := map[string]Dyn{
		'service': 'math'
		'version': 'v1'
	}
	err := service_not_found_error(data)
	assert err.message == "Service 'v1.math' not found."
}

fn test_service_not_found_error_with_service_only() {
	data := map[string]Dyn{'service': 'math'}
	err := service_not_found_error(data)
	assert err.message == "Service 'math' not found."
}

fn test_service_not_available_error_with_node() {
	data := map[string]Dyn{
		'nodeID': 'node-1'
		'action': 'math.add'
	}
	err := service_not_available_error(data)
	assert err.code() == 404
	assert err.typ == 'SERVICE_NOT_AVAILABLE'
	assert err.retryable == true
	assert err.message == "Service 'math.add' is not available on 'node-1' node."
}

fn test_service_not_available_error_without_node() {
	data := map[string]Dyn{'action': 'math.add'}
	err := service_not_available_error(data)
	assert err.message == "Service 'math.add' is not available."
}

fn test_request_timeout_error() {
	data := map[string]Dyn{
		'action': 'math.add'
		'nodeID': 'node-1'
	}
	err := request_timeout_error(data)
	assert err.code() == 504
	assert err.typ == 'REQUEST_TIMEOUT'
	assert err.retryable == true
	assert err.message.contains('timed out')
	assert err.message.contains('math.add')
}

fn test_request_skipped_error() {
	data := map[string]Dyn{
		'action': 'math.add'
		'nodeID': 'node-1'
	}
	err := request_skipped_error(data)
	assert err.code() == 514
	assert err.typ == 'REQUEST_SKIPPED'
	assert err.retryable == false
	assert err.message.contains('skipped')
}

fn test_request_rejected_error() {
	data := map[string]Dyn{
		'action': 'math.add'
		'nodeID': 'node-1'
	}
	err := request_rejected_error(data)
	assert err.code() == 503
	assert err.typ == 'REQUEST_REJECTED'
	assert err.retryable == true
	assert err.message.contains('rejected')
}

fn test_queue_is_full_error() {
	data := map[string]Dyn{
		'action': 'math.add'
		'nodeID': 'node-1'
	}
	err := queue_is_full_error(data)
	assert err.code() == 429
	assert err.typ == 'QUEUE_FULL'
	assert err.retryable == true
	assert err.message.contains('Queue is full')
}

fn test_validation_error_default_type() {
	err := validation_error('Invalid parameter', '', {})
	assert err.code() == 422
	assert err.typ == 'VALIDATION_ERROR'
	assert err.retryable == false
}

fn test_validation_error_custom_type() {
	err := validation_error('Invalid parameter', 'CUSTOM_VALIDATION', {})
	assert err.typ == 'CUSTOM_VALIDATION'
}

fn test_max_call_level_error() {
	data := map[string]Dyn{
		'level':  Dyn(10)
		'nodeID': Dyn('node-1')
	}
	err := max_call_level_error(data)
	assert err.code() == 500
	assert err.typ == 'MAX_CALL_LEVEL'
	assert err.retryable == false
	assert err.message.contains('10')
	assert err.message.contains('node-1')
}

fn test_service_schema_error() {
	err := service_schema_error('Invalid schema', {})
	assert err.code() == 500
	assert err.typ == 'SERVICE_SCHEMA_ERROR'
	assert err.retryable == false
}

fn test_broker_options_error() {
	err := broker_options_error('Invalid options', {})
	assert err.code() == 500
	assert err.typ == 'BROKER_OPTIONS_ERROR'
	assert err.retryable == false
}

fn test_graceful_stop_timeout_error_with_service() {
	data := map[string]Dyn{
		'service': Dyn(map[string]Dyn{
			'name':    'math'
			'version': 'v1'
		})
	}
	err := graceful_stop_timeout_error(data)
	assert err.code() == 500
	assert err.typ == 'GRACEFUL_STOP_TIMEOUT'
	assert err.retryable == false
	assert err.message.contains('math')
	assert any_str(err.data['name']) == 'math'
	assert any_str(err.data['version']) == 'v1'
}

fn test_graceful_stop_timeout_error_without_service() {
	err := graceful_stop_timeout_error({})
	assert err.message == "Unable to stop ServiceBroker gracefully."
}

fn test_protocol_version_mismatch_error() {
	err := protocol_version_mismatch_error({})
	assert err.code() == 500
	assert err.typ == 'PROTOCOL_VERSION_MISMATCH'
	assert err.retryable == false
	assert err.message == 'Protocol version mismatch.'
}

fn test_invalid_packet_data_error() {
	err := invalid_packet_data_error({})
	assert err.code() == 500
	assert err.typ == 'INVALID_PACKET_DATA'
	assert err.retryable == false
	assert err.message == 'Invalid packet data.'
}