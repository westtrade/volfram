module vanadium

// Circuit-breaker states
pub enum CircuitState {
    close
    half_open
    half_open_wait
    open
}

// Error codes emitted by core modules
// These are used as event identifiers when transit/broker fails
pub const (
    // Packet processing errors
    failed_processing_packet      = "failedProcessingPacket"
    failed_send_request_packet    = "failedSendRequestPacket"
    failed_send_event_packet      = "failedSendEventPacket"
    failed_send_response_packet   = "failedSendResponsePacket"
    
    // Discovery errors
    failed_nodes_discovery        = "failedNodesDiscovery"
    failed_node_discovery         = "failedNodeDiscovery"
    failed_send_info_packet       = "failedSendInfoPacket"
    failed_send_ping_packet       = "failedSendPingPacket"
    failed_send_pong_packet       = "failedSendPongPacket"
    failed_send_heartbeat_packet  = "failedSendHeartbeatPacket"
    
    // Service lifecycle errors
    failed_stopping_services      = "failedServicesStop"
    failed_load_service           = "failedServiceLoad"
    failed_restart_service        = "failedServiceRestart"
    failed_destruction_service    = "failedServiceDestruction"
    
    // Client/transport errors
    client_error                  = "clientError"
    failed_send_ping              = "failedSendPing"
    failed_collect_keys           = "failedCollectKeys"
    failed_send_info              = "failedSendInfo"
    failed_key_scan               = "failedKeyScan"
    failed_publisher_error        = "publisherError"
    failed_consumer_error         = "consumerError"
    failed_topic_creation         = "failedTopicCreation"
    failed_connection_error       = "failedConnection"
    failed_channel_error          = "failedChannel"
    failed_request_ack            = "requestAck"
    failed_disconnection          = "failedDisconnection"
    failed_publish_balanced_event = "failedPublishBalancedEvent"
    failed_publish_balanced_request = "publishBalancedRequest"
)

// Protocol version (Moleculer v0.15 uses protocol v5)
pub const protocol_version = "5"

// Packet types in Moleculer protocol v5
pub const (
    packet_type_request    = "REQ"
    packet_type_response   = "RES"
    packet_type_event      = "EVENT"
    packet_type_discover   = "DISCOVER"
    packet_type_info       = "INFO"
    packet_type_disconnect = "DISCONNECT"
    packet_type_heartbeat  = "HEARTBEAT"
    packet_type_ping       = "PING"
    packet_type_pong       = "PONG"
)