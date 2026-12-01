module vanadium

fn test_circuit_state_enum() {
    // Проверяем, что enum значения корректны
    state := CircuitState.close
    assert state == .close
    
    // Проверяем все состояния
    states := [CircuitState.close, CircuitState.half_open, CircuitState.half_open_wait, CircuitState.open]
    assert states.len == 4
    
    // Проверяем строковое представление
    assert states[0].str() == "close"
    assert states[1].str() == "half_open"
    assert states[2].str() == "half_open_wait"
    assert states[3].str() == "open"
}

fn test_error_code_constants() {
    // Проверяем значения констант
    assert failed_processing_packet == "failedProcessingPacket"
    assert failed_send_request_packet == "failedSendRequestPacket"
    assert failed_send_event_packet == "failedSendEventPacket"
    assert failed_send_response_packet == "failedSendResponsePacket"
    
    assert failed_nodes_discovery == "failedNodesDiscovery"
    assert failed_node_discovery == "failedNodeDiscovery"
    assert failed_send_info_packet == "failedSendInfoPacket"
    assert failed_send_ping_packet == "failedSendPingPacket"
    assert failed_send_pong_packet == "failedSendPongPacket"
    assert failed_send_heartbeat_packet == "failedSendHeartbeatPacket"
    
    assert failed_stopping_services == "failedServicesStop"
    assert failed_load_service == "failedServiceLoad"
    assert failed_restart_service == "failedServiceRestart"
    assert failed_destruction_service == "failedServiceDestruction"
    
    assert client_error == "clientError"
    assert failed_send_ping == "failedSendPing"
    assert failed_collect_keys == "failedCollectKeys"
    assert failed_send_info == "failedSendInfo"
    assert failed_key_scan == "failedKeyScan"
    assert failed_publisher_error == "publisherError"
    assert failed_consumer_error == "consumerError"
    assert failed_topic_creation == "failedTopicCreation"
    assert failed_connection_error == "failedConnection"
    assert failed_channel_error == "failedChannel"
    assert failed_request_ack == "requestAck"
    assert failed_disconnection == "failedDisconnection"
    assert failed_publish_balanced_event == "failedPublishBalancedEvent"
    assert failed_publish_balanced_request == "publishBalancedRequest"
}

fn test_protocol_constants() {
    // Проверяем версию протокола
    assert protocol_version == "5"
    
    // Проверяем типы пакетов
    assert packet_type_request == "REQ"
    assert packet_type_response == "RES"
    assert packet_type_event == "EVENT"
    assert packet_type_discover == "DISCOVER"
    assert packet_type_info == "INFO"
    assert packet_type_disconnect == "DISCONNECT"
    assert packet_type_heartbeat == "HEARTBEAT"
    assert packet_type_ping == "PING"
    assert packet_type_pong == "PONG"
}

fn test_circuit_state_usage() {
    // Проверяем, что enum можно использовать в match
    mut state := CircuitState.close
    
    // Используем отдельные переменные вместо mut result
    result_closed := match state {
        .close { "closed" }
        .half_open { "half-open" }
        .half_open_wait { "half-open-wait" }
        .open { "open" }
    }
    assert result_closed == "closed"
    
    state = .open
    result_open := match state {
        .close { "closed" }
        .half_open { "half-open" }
        .half_open_wait { "half-open-wait" }
        .open { "open" }
    }
    assert result_open == "open"
}

fn test_error_codes_are_unique() {
    // Проверяем, что все коды ошибок уникальны
    codes := [
        failed_processing_packet,
        failed_send_request_packet,
        failed_send_event_packet,
        failed_send_response_packet,
        failed_nodes_discovery,
        failed_node_discovery,
        failed_send_info_packet,
        failed_send_ping_packet,
        failed_send_pong_packet,
        failed_send_heartbeat_packet,
        failed_stopping_services,
        failed_load_service,
        failed_restart_service,
        failed_destruction_service,
        client_error,
        failed_send_ping,
        failed_collect_keys,
        failed_send_info,
        failed_key_scan,
        failed_publisher_error,
        failed_consumer_error,
        failed_topic_creation,
        failed_connection_error,
        failed_channel_error,
        failed_request_ack,
        failed_disconnection,
        failed_publish_balanced_event,
        failed_publish_balanced_request,
    ]
    
    // Проверяем уникальность
    mut seen := map[string]bool{}
    for code in codes {
        assert !(code in seen), "Duplicate error code: ${code}"
        seen[code] = true
    }
}