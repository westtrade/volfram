// Сгенерировано scripts/parity/build_impls.py — не править руками.
module main

const impl_list = [
	'async-storage.js|AsyncStorage#_destroy',
	'async-storage.js|AsyncStorage#_init',
	'async-storage.js|AsyncStorage#disable',
	'async-storage.js|AsyncStorage#enable',
	'async-storage.js|AsyncStorage#getAsyncId',
	'async-storage.js|AsyncStorage#getSessionData',
	'async-storage.js|AsyncStorage#setSessionData',
	'async-storage.js|AsyncStorage#stop',
	'cachers/base.js|Cacher#_generateKeyFromObject',
	'cachers/base.js|Cacher#_getParamMetaValue',
	'cachers/base.js|Cacher#_hashedKey',
	'cachers/base.js|Cacher#defaultKeygen',
	'cachers/base.js|Cacher#getCacheKey',
	'cachers/base.js|Cacher#middleware',
	'cachers/base.js|Cacher#registerMoleculerMetrics',
	'cachers/index.js|Base#_generateKeyFromObject',
	'cachers/index.js|Base#_getParamMetaValue',
	'cachers/index.js|Base#_hashedKey',
	'cachers/index.js|Base#defaultKeygen',
	'cachers/index.js|Base#getCacheKey',
	'cachers/index.js|Base#middleware',
	'cachers/index.js|Base#registerMoleculerMetrics',
	'cachers/index.js|Memory#checkTTL',
	'cachers/index.js|Redis#close',
	'cachers/index.js|resolve',
	'cachers/memory.js|MemoryCacher#checkTTL',
	'cachers/redis.js|RedisCacher#close',
	'context.js|Context#broadcast',
	'context.js|Context#emit',
	'context.js|Context#isActionEndpoint',
	'context.js|Context#isEventEndpoint',
	'context.js|Context#setEndpoint',
	'context.js|Context#setParams',
	'context.js|Context#toJSON',
	'errors.js|BrokerDisconnectedError#new',
	'errors.js|BrokerOptionsError#new',
	'errors.js|GracefulStopTimeoutError#new',
	'errors.js|InvalidPacketDataError#new',
	'errors.js|MaxCallLevelError#new',
	'errors.js|MoleculerClientError#new',
	'errors.js|MoleculerError#new',
	'errors.js|MoleculerRetryableError#new',
	'errors.js|MoleculerServerError#new',
	'errors.js|ProtocolVersionMismatchError#new',
	'errors.js|QueueIsFullError#new',
	'errors.js|Regenerator#_createDefaultError',
	'errors.js|Regenerator#_restoreExternalFields',
	'errors.js|Regenerator#_restoreStack',
	'errors.js|Regenerator#extractPlainError',
	'errors.js|Regenerator#restore',
	'errors.js|Regenerator#restoreCustomError',
	'errors.js|RequestRejectedError#new',
	'errors.js|RequestSkippedError#new',
	'errors.js|RequestTimeoutError#new',
	'errors.js|ServiceNotAvailableError#new',
	'errors.js|ServiceNotFoundError#new',
	'errors.js|ServiceSchemaError#new',
	'errors.js|TimeoutError#new',
	'errors.js|ValidationError#new',
	'errors.js|recreateError',
	'health.js|getHealthStatus',
	'lock.js|Lock#isLocked',
	'logger-factory.js|LoggerFactory#getBindingsKey',
	'logger-factory.js|LoggerFactory#getLogger',
	'logger-factory.js|LoggerFactory#init',
	'loggers/base.js|BaseLogger#getLogHandler',
	'loggers/base.js|BaseLogger#getLogLevel',
	'loggers/datadog.js|DatadogLogger#getTags',
	'loggers/formatted.js|FormattedLogger#getNextColor',
	'loggers/formatted.js|FormattedLogger#padLeft',
	'loggers/formatted.js|FormattedLogger#render',
	'loggers/index.js|Base#getLogHandler',
	'loggers/index.js|Base#getLogLevel',
	'loggers/index.js|Datadog#getTags',
	'loggers/index.js|Formatted#getNextColor',
	'loggers/index.js|Formatted#padLeft',
	'loggers/index.js|Formatted#render',
	'loggers/index.js|resolve',
	'metrics/commons.js|registerCommonMetrics',
	'metrics/index.js|BaseMetric#changed',
	'metrics/index.js|BaseMetric#clearDirty',
	'metrics/index.js|BaseMetric#get',
	'metrics/index.js|BaseMetric#hashingLabels',
	'metrics/index.js|BaseMetric#setDirty',
	'metrics/index.js|BaseMetric#snapshot',
	'metrics/index.js|BaseMetric#toObject',
	'metrics/index.js|CounterMetric#decrement',
	'metrics/index.js|GaugeMetric#decrement',
	'metrics/index.js|GaugeMetric#generateSnapshot',
	'metrics/index.js|GaugeMetric#increment',
	'metrics/index.js|GaugeMetric#set',
	'metrics/index.js|HistrogramMetric#createBucketValues',
	'metrics/index.js|HistrogramMetric#generateItemSnapshot',
	'metrics/index.js|HistrogramMetric#generateSnapshot',
	'metrics/index.js|InfoMetric#generateSnapshot',
	'metrics/index.js|InfoMetric#set',
	'metrics/index.js|MetricRegistry#changed',
	'metrics/index.js|MetricRegistry#decrement',
	'metrics/index.js|MetricRegistry#getMetric',
	'metrics/index.js|MetricRegistry#hasMetric',
	'metrics/index.js|MetricRegistry#increment',
	'metrics/index.js|MetricRegistry#init',
	'metrics/index.js|MetricRegistry#isEnabled',
	'metrics/index.js|MetricRegistry#list',
	'metrics/index.js|MetricRegistry#observe',
	'metrics/index.js|MetricRegistry#pluralizeUnit',
	'metrics/index.js|MetricRegistry#register',
	'metrics/index.js|MetricRegistry#reset',
	'metrics/index.js|MetricRegistry#resetAll',
	'metrics/index.js|MetricRegistry#set',
	'metrics/index.js|MetricRegistry#stop',
	'metrics/rates.js|MetricRate#reset',
	'metrics/rates.js|MetricRate#tick',
	'metrics/rates.js|MetricRate#update',
	'metrics/registry.js|MetricRegistry#changed',
	'metrics/registry.js|MetricRegistry#decrement',
	'metrics/registry.js|MetricRegistry#getMetric',
	'metrics/registry.js|MetricRegistry#hasMetric',
	'metrics/registry.js|MetricRegistry#increment',
	'metrics/registry.js|MetricRegistry#init',
	'metrics/registry.js|MetricRegistry#isEnabled',
	'metrics/registry.js|MetricRegistry#list',
	'metrics/registry.js|MetricRegistry#observe',
	'metrics/registry.js|MetricRegistry#pluralizeUnit',
	'metrics/registry.js|MetricRegistry#register',
	'metrics/registry.js|MetricRegistry#reset',
	'metrics/registry.js|MetricRegistry#resetAll',
	'metrics/registry.js|MetricRegistry#set',
	'metrics/registry.js|MetricRegistry#stop',
	'metrics/reporters/base.js|MetricBaseReporter#formatLabelName',
	'metrics/reporters/base.js|MetricBaseReporter#formatMetricName',
	'metrics/reporters/base.js|MetricBaseReporter#init',
	'metrics/reporters/base.js|MetricBaseReporter#matchMetricName',
	'metrics/reporters/console.js|ConsoleReporter#init',
	'metrics/reporters/console.js|ConsoleReporter#labelsToStr',
	'metrics/reporters/console.js|ConsoleReporter#print',
	'metrics/reporters/csv.js|CSVReporter#flush',
	'metrics/reporters/csv.js|CSVReporter#getFilename',
	'metrics/reporters/csv.js|CSVReporter#init',
	'metrics/reporters/csv.js|CSVReporter#labelsToStr',
	'metrics/reporters/csv.js|CSVReporter#writeRow',
	'metrics/reporters/datadog.js|DatadogReporter#escapeLabelValue',
	'metrics/reporters/datadog.js|DatadogReporter#generateDatadogSeries',
	'metrics/reporters/datadog.js|DatadogReporter#init',
	'metrics/reporters/datadog.js|DatadogReporter#labelsToTags',
	'metrics/reporters/datadog.js|DatadogReporter#posixTimestamp',
	'metrics/reporters/event.js|EventReporter#init',
	'metrics/reporters/event.js|EventReporter#sendEvent',
	'metrics/reporters/index.js|Base#formatLabelName',
	'metrics/reporters/index.js|Base#formatMetricName',
	'metrics/reporters/index.js|Base#init',
	'metrics/reporters/index.js|Base#matchMetricName',
	'metrics/reporters/index.js|CSV#flush',
	'metrics/reporters/index.js|CSV#getFilename',
	'metrics/reporters/index.js|CSV#init',
	'metrics/reporters/index.js|CSV#labelsToStr',
	'metrics/reporters/index.js|CSV#writeRow',
	'metrics/reporters/index.js|Console#init',
	'metrics/reporters/index.js|Console#labelsToStr',
	'metrics/reporters/index.js|Console#print',
	'metrics/reporters/index.js|Datadog#escapeLabelValue',
	'metrics/reporters/index.js|Datadog#generateDatadogSeries',
	'metrics/reporters/index.js|Datadog#init',
	'metrics/reporters/index.js|Datadog#labelsToTags',
	'metrics/reporters/index.js|Datadog#posixTimestamp',
	'metrics/reporters/index.js|Event#init',
	'metrics/reporters/index.js|Event#sendEvent',
	'metrics/reporters/index.js|Prometheus#escapeLabelValue',
	'metrics/reporters/index.js|Prometheus#generatePrometheusResponse',
	'metrics/reporters/index.js|Prometheus#labelsToStr',
	'metrics/reporters/index.js|StatsD#escapeLabelValue',
	'metrics/reporters/index.js|StatsD#flush',
	'metrics/reporters/index.js|StatsD#generateStatDLine',
	'metrics/reporters/index.js|StatsD#generateStatsDSeries',
	'metrics/reporters/index.js|StatsD#init',
	'metrics/reporters/index.js|StatsD#labelsToTags',
	'metrics/reporters/index.js|StatsD#send',
	'metrics/reporters/index.js|StatsD#sendChunks',
	'metrics/reporters/index.js|resolve',
	'metrics/reporters/prometheus.js|PrometheusReporter#escapeLabelValue',
	'metrics/reporters/prometheus.js|PrometheusReporter#generatePrometheusResponse',
	'metrics/reporters/prometheus.js|PrometheusReporter#labelsToStr',
	'metrics/reporters/statsd.js|StatsDReporter#escapeLabelValue',
	'metrics/reporters/statsd.js|StatsDReporter#flush',
	'metrics/reporters/statsd.js|StatsDReporter#generateStatDLine',
	'metrics/reporters/statsd.js|StatsDReporter#generateStatsDSeries',
	'metrics/reporters/statsd.js|StatsDReporter#init',
	'metrics/reporters/statsd.js|StatsDReporter#labelsToTags',
	'metrics/reporters/statsd.js|StatsDReporter#send',
	'metrics/reporters/statsd.js|StatsDReporter#sendChunks',
	'metrics/types/base.js|BaseMetric#changed',
	'metrics/types/base.js|BaseMetric#clear',
	'metrics/types/base.js|BaseMetric#clearDirty',
	'metrics/types/base.js|BaseMetric#get',
	'metrics/types/base.js|BaseMetric#hashingLabels',
	'metrics/types/base.js|BaseMetric#setDirty',
	'metrics/types/base.js|BaseMetric#snapshot',
	'metrics/types/base.js|BaseMetric#toObject',
	'metrics/types/counter.js|CounterMetric#decrement',
	'metrics/types/gauge.js|GaugeMetric#decrement',
	'metrics/types/gauge.js|GaugeMetric#generateSnapshot',
	'metrics/types/gauge.js|GaugeMetric#increment',
	'metrics/types/gauge.js|GaugeMetric#reset',
	'metrics/types/gauge.js|GaugeMetric#resetAll',
	'metrics/types/gauge.js|GaugeMetric#set',
	'metrics/types/histogram.js|HistogramMetric#createBucketValues',
	'metrics/types/histogram.js|HistogramMetric#generateItemSnapshot',
	'metrics/types/histogram.js|HistogramMetric#generateSnapshot',
	'metrics/types/histogram.js|HistogramMetric#observe',
	'metrics/types/histogram.js|HistogramMetric#reset',
	'metrics/types/histogram.js|HistogramMetric#resetAll',
	'metrics/types/histogram.js|HistogramMetric#resetItem',
	'metrics/types/histogram.js|HistogramMetric.Bucket#add',
	'metrics/types/histogram.js|HistogramMetric.Bucket#clear',
	'metrics/types/histogram.js|HistogramMetric.TimeWindowQuantiles#add',
	'metrics/types/histogram.js|HistogramMetric.TimeWindowQuantiles#clearDirty',
	'metrics/types/histogram.js|HistogramMetric.TimeWindowQuantiles#rotate',
	'metrics/types/histogram.js|HistogramMetric.TimeWindowQuantiles#setDirty',
	'metrics/types/histogram.js|HistogramMetric.TimeWindowQuantiles#snapshot',
	'metrics/types/histogram.js|HistogramMetric.generateExponentialBuckets',
	'metrics/types/histogram.js|HistogramMetric.generateLinearBuckets',
	'metrics/types/index.js|Base#changed',
	'metrics/types/index.js|Base#clearDirty',
	'metrics/types/index.js|Base#get',
	'metrics/types/index.js|Base#hashingLabels',
	'metrics/types/index.js|Base#setDirty',
	'metrics/types/index.js|Base#snapshot',
	'metrics/types/index.js|Base#toObject',
	'metrics/types/index.js|Counter#decrement',
	'metrics/types/index.js|Gauge#decrement',
	'metrics/types/index.js|Gauge#generateSnapshot',
	'metrics/types/index.js|Gauge#increment',
	'metrics/types/index.js|Gauge#set',
	'metrics/types/index.js|Histogram#createBucketValues',
	'metrics/types/index.js|Histogram#generateItemSnapshot',
	'metrics/types/index.js|Histogram#generateSnapshot',
	'metrics/types/index.js|Info#generateSnapshot',
	'metrics/types/index.js|Info#set',
	'metrics/types/index.js|resolve',
	'metrics/types/info.js|InfoMetric#generateSnapshot',
	'metrics/types/info.js|InfoMetric#reset',
	'metrics/types/info.js|InfoMetric#resetAll',
	'metrics/types/info.js|InfoMetric#set',
	'middleware.js|MiddlewareHandler#add',
	'middleware.js|MiddlewareHandler#count',
	'registry/action-catalog.js|ActionCatalog#get',
	'registry/action-catalog.js|ActionCatalog#isAvailable',
	'registry/action-catalog.js|ActionCatalog#list',
	'registry/action-catalog.js|ActionCatalog#remove',
	'registry/action-catalog.js|ActionCatalog#removeByService',
	'registry/discoverers/base.js|BaseDiscoverer#checkOfflineNodes',
	'registry/discoverers/base.js|BaseDiscoverer#checkRemoteNodes',
	'registry/discoverers/base.js|BaseDiscoverer#disableHeartbeat',
	'registry/discoverers/base.js|BaseDiscoverer#heartbeatReceived',
	'registry/discoverers/base.js|BaseDiscoverer#localNodeDisconnected',
	'registry/discoverers/base.js|BaseDiscoverer#processRemoteNodeInfo',
	'registry/discoverers/base.js|BaseDiscoverer#registerMoleculerMetrics',
	'registry/discoverers/base.js|BaseDiscoverer#remoteNodeDisconnected',
	'registry/discoverers/base.js|BaseDiscoverer#sendHeartbeat',
	'registry/discoverers/base.js|BaseDiscoverer#startHeartbeatTimers',
	'registry/discoverers/base.js|BaseDiscoverer#stopHeartbeatTimers',
	'registry/discoverers/etcd3.js|Etcd3Discoverer#registerMoleculerMetrics',
	'registry/discoverers/index.js|Base#checkOfflineNodes',
	'registry/discoverers/index.js|Base#checkRemoteNodes',
	'registry/discoverers/index.js|Base#disableHeartbeat',
	'registry/discoverers/index.js|Base#heartbeatReceived',
	'registry/discoverers/index.js|Base#localNodeDisconnected',
	'registry/discoverers/index.js|Base#processRemoteNodeInfo',
	'registry/discoverers/index.js|Base#registerMoleculerMetrics',
	'registry/discoverers/index.js|Base#remoteNodeDisconnected',
	'registry/discoverers/index.js|Base#sendHeartbeat',
	'registry/discoverers/index.js|Base#startHeartbeatTimers',
	'registry/discoverers/index.js|Base#stopHeartbeatTimers',
	'registry/discoverers/index.js|Etcd3#registerMoleculerMetrics',
	'registry/discoverers/index.js|Redis#recreateInfoUpdateTimer',
	'registry/discoverers/index.js|Redis#registerMoleculerMetrics',
	'registry/discoverers/index.js|resolve',
	'registry/discoverers/redis.js|RedisDiscoverer#recreateInfoUpdateTimer',
	'registry/discoverers/redis.js|RedisDiscoverer#registerMoleculerMetrics',
	'registry/endpoint-action.js|ActionEndpoint#update',
	'registry/endpoint-event.js|EventEndpoint#update',
	'registry/endpoint-list.js|EndpointList#add',
	'registry/endpoint-list.js|EndpointList#count',
	'registry/endpoint-list.js|EndpointList#getEndpointByNodeID',
	'registry/endpoint-list.js|EndpointList#getFirst',
	'registry/endpoint-list.js|EndpointList#hasAvailable',
	'registry/endpoint-list.js|EndpointList#hasLocal',
	'registry/endpoint-list.js|EndpointList#hasNodeID',
	'registry/endpoint-list.js|EndpointList#next',
	'registry/endpoint-list.js|EndpointList#nextLocal',
	'registry/endpoint-list.js|EndpointList#removeByNodeID',
	'registry/endpoint-list.js|EndpointList#removeByService',
	'registry/endpoint-list.js|EndpointList#select',
	'registry/endpoint-list.js|EndpointList#setLocalEndpoints',
	'registry/endpoint.js|Endpoint#destroy',
	'registry/event-catalog.js|EventCatalog#get',
	'registry/event-catalog.js|EventCatalog#getAllEndpoints',
	'registry/event-catalog.js|EventCatalog#getGroups',
	'registry/event-catalog.js|EventCatalog#list',
	'registry/event-catalog.js|EventCatalog#remove',
	'registry/event-catalog.js|EventCatalog#removeByService',
	'registry/index.js|Registry#checkActionVisibility',
	'registry/index.js|Registry#getActionEndpointByNodeId',
	'registry/index.js|Registry#getActionEndpoints',
	'registry/index.js|Registry#getActionList',
	'registry/index.js|Registry#getEventList',
	'registry/index.js|Registry#getLocalNodeInfo',
	'registry/index.js|Registry#getNodeInfo',
	'registry/index.js|Registry#getNodeList',
	'registry/index.js|Registry#getNodeRawList',
	'registry/index.js|Registry#getServiceList',
	'registry/index.js|Registry#hasService',
	'registry/index.js|Registry#init',
	'registry/index.js|Registry#processNodeInfo',
	'registry/index.js|Registry#regenerateLocalRawInfo',
	'registry/index.js|Registry#registerLocalService',
	'registry/index.js|Registry#registerMoleculerMetrics',
	'registry/index.js|Registry#registerServices',
	'registry/index.js|Registry#stop',
	'registry/index.js|Registry#unregisterAction',
	'registry/index.js|Registry#unregisterEvent',
	'registry/index.js|Registry#unregisterService',
	'registry/index.js|Registry#unregisterServicesByNode',
	'registry/index.js|Registry#updateMetrics',
	'registry/node-catalog.js|NodeCatalog#add',
	'registry/node-catalog.js|NodeCatalog#count',
	'registry/node-catalog.js|NodeCatalog#disconnected',
	'registry/node-catalog.js|NodeCatalog#get',
	'registry/node-catalog.js|NodeCatalog#has',
	'registry/node-catalog.js|NodeCatalog#list',
	'registry/node-catalog.js|NodeCatalog#onlineCount',
	'registry/node.js|Node#disconnected',
	'registry/node.js|Node#heartbeat',
	'registry/node.js|Node#update',
	'registry/registry.js|Registry#checkActionVisibility',
	'registry/registry.js|Registry#getActionEndpointByNodeId',
	'registry/registry.js|Registry#getActionEndpoints',
	'registry/registry.js|Registry#getActionList',
	'registry/registry.js|Registry#getEventList',
	'registry/registry.js|Registry#getLocalNodeInfo',
	'registry/registry.js|Registry#getNodeInfo',
	'registry/registry.js|Registry#getNodeList',
	'registry/registry.js|Registry#getNodeRawList',
	'registry/registry.js|Registry#getServiceList',
	'registry/registry.js|Registry#hasService',
	'registry/registry.js|Registry#init',
	'registry/registry.js|Registry#processNodeInfo',
	'registry/registry.js|Registry#regenerateLocalRawInfo',
	'registry/registry.js|Registry#registerLocalService',
	'registry/registry.js|Registry#registerMoleculerMetrics',
	'registry/registry.js|Registry#registerServices',
	'registry/registry.js|Registry#stop',
	'registry/registry.js|Registry#unregisterAction',
	'registry/registry.js|Registry#unregisterEvent',
	'registry/registry.js|Registry#unregisterService',
	'registry/registry.js|Registry#unregisterServicesByNode',
	'registry/registry.js|Registry#updateMetrics',
	'registry/service-catalog.js|ServiceCatalog#get',
	'registry/service-catalog.js|ServiceCatalog#getLocalNodeServices',
	'registry/service-catalog.js|ServiceCatalog#has',
	'registry/service-catalog.js|ServiceCatalog#list',
	'registry/service-catalog.js|ServiceCatalog#remove',
	'registry/service-catalog.js|ServiceCatalog#removeAllByNodeID',
	'registry/service-item.js|ServiceItem#addAction',
	'registry/service-item.js|ServiceItem#addEvent',
	'registry/service-item.js|ServiceItem#equals',
	'registry/service-item.js|ServiceItem#update',
	'serializers/base.js|Serializer#convertDataFromTransport',
	'serializers/base.js|Serializer#convertDataToTransport',
	'serializers/base.js|Serializer#deserializeCustomFields',
	'serializers/base.js|Serializer#init',
	'serializers/base.js|Serializer#serializeCustomFields',
	'serializers/cbor.js|CborSerializer#deserialize',
	'serializers/cbor.js|CborSerializer#init',
	'serializers/cbor.js|CborSerializer#serialize',
	'serializers/index.js|Base#convertDataFromTransport',
	'serializers/index.js|Base#convertDataToTransport',
	'serializers/index.js|Base#deserializeCustomFields',
	'serializers/index.js|Base#init',
	'serializers/index.js|Base#serializeCustomFields',
	'serializers/index.js|JSON#deserialize',
	'serializers/index.js|JSON#serialize',
	'serializers/index.js|resolve',
	'serializers/json-extended.js|JSONExtSerializer#deserialize',
	'serializers/json-extended.js|JSONExtSerializer#replacer',
	'serializers/json-extended.js|JSONExtSerializer#reviver',
	'serializers/json-extended.js|JSONExtSerializer#serialize',
	'serializers/json.js|JSONSerializer#deserialize',
	'serializers/json.js|JSONSerializer#serialize',
	'serializers/msgpack.js|MsgPackSerializer#deserialize',
	'serializers/msgpack.js|MsgPackSerializer#init',
	'serializers/msgpack.js|MsgPackSerializer#serialize',
	'serializers/notepack.js|NotepackSerializer#deserialize',
	'serializers/notepack.js|NotepackSerializer#init',
	'serializers/notepack.js|NotepackSerializer#serialize',
	'service-broker.js|ServiceBroker#_getLocalActionEndpoint',
	'service-broker.js|ServiceBroker#addLocalService',
	'service-broker.js|ServiceBroker#errorHandler',
	'service-broker.js|ServiceBroker#fatal',
	'service-broker.js|ServiceBroker#findNextActionEndpoint',
	'service-broker.js|ServiceBroker#getConstructorName',
	'service-broker.js|ServiceBroker#getHealthStatus',
	'service-broker.js|ServiceBroker#getLocalNodeInfo',
	'service-broker.js|ServiceBroker#getLocalService',
	'service-broker.js|ServiceBroker#getLogger',
	'service-broker.js|ServiceBroker#isMetricsEnabled',
	'service-broker.js|ServiceBroker#isTracingEnabled',
	'service-broker.js|ServiceBroker#localServiceChanged',
	'service-broker.js|ServiceBroker#normalizeSchemaConstructor',
	'service-broker.js|ServiceBroker#registerInternalServices',
	'service-broker.js|ServiceBroker#registerLocalService',
	'service-broker.js|ServiceBroker#registerMiddlewares',
	'service-broker.js|ServiceBroker#registerMoleculerMetrics',
	'service-broker.js|ServiceBroker#repl',
	'service-broker.js|ServiceBroker#servicesChanged',
	'service.js|Service#_createAction',
	'service.js|Service#_createEvent',
	'service.js|Service#_createMethod',
	'service.js|Service#_getPublicSettings',
	'service.js|Service#_init',
	'service.js|Service#applyMixins',
	'service.js|Service#mergeSchemaDependencies',
	'service.js|Service#mergeSchemaLifecycleHandlers',
	'service.js|Service#mergeSchemaMetadata',
	'service.js|Service#mergeSchemaSettings',
	'service.js|Service#mergeSchemaUniqArray',
	'service.js|Service#mergeSchemaUnknown',
	'service.js|Service#mergeSchemas',
	'service.js|Service#parseServiceSchema',
	'service.js|Service.getVersionedFullName',
	'strategies/cpu-usage.js|CpuUsageStrategy#select',
	'strategies/index.js|Latency#addNode',
	'strategies/index.js|Latency#getHostLatency',
	'strategies/index.js|Latency#processPong',
	'strategies/index.js|Latency#removeHostLatency',
	'strategies/index.js|Latency#removeHostMap',
	'strategies/index.js|Latency#select',
	'strategies/index.js|Latency#updateLatency',
	'strategies/index.js|Shard#getHash',
	'strategies/index.js|Shard#getNodeIDByKey',
	'strategies/index.js|Shard#rebuild',
	'strategies/index.js|resolve',
	'strategies/latency.js|LatencyStrategy#addNode',
	'strategies/latency.js|LatencyStrategy#getHostLatency',
	'strategies/latency.js|LatencyStrategy#processPong',
	'strategies/latency.js|LatencyStrategy#removeHostLatency',
	'strategies/latency.js|LatencyStrategy#removeHostMap',
	'strategies/latency.js|LatencyStrategy#select',
	'strategies/latency.js|LatencyStrategy#updateLatency',
	'strategies/random.js|RandomStrategy#select',
	'strategies/round-robin.js|RoundRobinStrategy#select',
	'strategies/shard.js|ShardStrategy#getHash',
	'strategies/shard.js|ShardStrategy#getNodeIDByKey',
	'strategies/shard.js|ShardStrategy#rebuild',
	'tracing/exporters/base.js|BaseTraceExporter#errorToObject',
	'tracing/exporters/base.js|BaseTraceExporter#flattenTags',
	'tracing/exporters/base.js|BaseTraceExporter#init',
	'tracing/exporters/console.js|ConsoleTraceExporter#drawGauge',
	'tracing/exporters/console.js|ConsoleTraceExporter#getAlignedTexts',
	'tracing/exporters/console.js|ConsoleTraceExporter#getCaption',
	'tracing/exporters/console.js|ConsoleTraceExporter#getSpanIndent',
	'tracing/exporters/console.js|ConsoleTraceExporter#getTraceInfo',
	'tracing/exporters/console.js|ConsoleTraceExporter#init',
	'tracing/exporters/console.js|ConsoleTraceExporter#removeSpanWithChildren',
	'tracing/exporters/console.js|ConsoleTraceExporter#spanStarted',
	'tracing/exporters/datadog.js|DatadogTraceExporter#convertID',
	'tracing/exporters/datadog.js|DatadogTraceExporter#init',
	'tracing/exporters/event.js|EventTraceExporter#flush',
	'tracing/exporters/event.js|EventTraceExporter#generateTracingData',
	'tracing/exporters/event.js|EventTraceExporter#init',
	'tracing/exporters/event.js|EventTraceExporter#spanFinished',
	'tracing/exporters/event.js|EventTraceExporter#spanStarted',
	'tracing/exporters/index.js|Base#errorToObject',
	'tracing/exporters/index.js|Base#flattenTags',
	'tracing/exporters/index.js|Base#init',
	'tracing/exporters/index.js|Console#drawGauge',
	'tracing/exporters/index.js|Console#getAlignedTexts',
	'tracing/exporters/index.js|Console#getCaption',
	'tracing/exporters/index.js|Console#getSpanIndent',
	'tracing/exporters/index.js|Console#getTraceInfo',
	'tracing/exporters/index.js|Console#init',
	'tracing/exporters/index.js|Console#removeSpanWithChildren',
	'tracing/exporters/index.js|Console#spanStarted',
	'tracing/exporters/index.js|Datadog#convertID',
	'tracing/exporters/index.js|Datadog#init',
	'tracing/exporters/index.js|Event#flush',
	'tracing/exporters/index.js|Event#generateTracingData',
	'tracing/exporters/index.js|Event#init',
	'tracing/exporters/index.js|Event#spanFinished',
	'tracing/exporters/index.js|Event#spanStarted',
	'tracing/exporters/index.js|Jaeger#addLogs',
	'tracing/exporters/index.js|Jaeger#addTags',
	'tracing/exporters/index.js|Jaeger#convertSpanID',
	'tracing/exporters/index.js|Jaeger#convertTraceID',
	'tracing/exporters/index.js|Jaeger#getReporter',
	'tracing/exporters/index.js|Jaeger#getSampler',
	'tracing/exporters/index.js|Jaeger#init',
	'tracing/exporters/index.js|NewRelic#convertID',
	'tracing/exporters/index.js|NewRelic#convertTime',
	'tracing/exporters/index.js|NewRelic#flush',
	'tracing/exporters/index.js|NewRelic#init',
	'tracing/exporters/index.js|NewRelic#makePayload',
	'tracing/exporters/index.js|NewRelic#spanFinished',
	'tracing/exporters/index.js|Zipkin#convertID',
	'tracing/exporters/index.js|Zipkin#convertTime',
	'tracing/exporters/index.js|Zipkin#flush',
	'tracing/exporters/index.js|Zipkin#init',
	'tracing/exporters/index.js|Zipkin#makePayload',
	'tracing/exporters/index.js|Zipkin#spanFinished',
	'tracing/exporters/index.js|resolve',
	'tracing/exporters/jaeger.js|JaegerTraceExporter#addLogs',
	'tracing/exporters/jaeger.js|JaegerTraceExporter#addTags',
	'tracing/exporters/jaeger.js|JaegerTraceExporter#convertSpanID',
	'tracing/exporters/jaeger.js|JaegerTraceExporter#convertTraceID',
	'tracing/exporters/jaeger.js|JaegerTraceExporter#getReporter',
	'tracing/exporters/jaeger.js|JaegerTraceExporter#getSampler',
	'tracing/exporters/jaeger.js|JaegerTraceExporter#init',
	'tracing/exporters/newrelic.js|NewRelicTraceExporter#convertID',
	'tracing/exporters/newrelic.js|NewRelicTraceExporter#convertTime',
	'tracing/exporters/newrelic.js|NewRelicTraceExporter#flush',
	'tracing/exporters/newrelic.js|NewRelicTraceExporter#init',
	'tracing/exporters/newrelic.js|NewRelicTraceExporter#makePayload',
	'tracing/exporters/newrelic.js|NewRelicTraceExporter#spanFinished',
	'tracing/exporters/zipkin.js|ZipkinTraceExporter#convertID',
	'tracing/exporters/zipkin.js|ZipkinTraceExporter#convertTime',
	'tracing/exporters/zipkin.js|ZipkinTraceExporter#flush',
	'tracing/exporters/zipkin.js|ZipkinTraceExporter#init',
	'tracing/exporters/zipkin.js|ZipkinTraceExporter#makePayload',
	'tracing/exporters/zipkin.js|ZipkinTraceExporter#spanFinished',
	'tracing/index.js|Span#getTime',
	'tracing/index.js|Span#isActive',
	'tracing/index.js|Tracer#getActiveSpanID',
	'tracing/index.js|Tracer#init',
	'tracing/index.js|Tracer#invokeExporter',
	'tracing/index.js|Tracer#isEnabled',
	'tracing/index.js|Tracer#shouldSample',
	'tracing/index.js|Tracer#startSpan',
	'tracing/rate-limiter.js|RateLimiter#check',
	'tracing/span.js|Span#getTime',
	'tracing/span.js|Span#isActive',
	'tracing/tracer.js|Tracer#getActiveSpanID',
	'tracing/tracer.js|Tracer#init',
	'tracing/tracer.js|Tracer#invokeExporter',
	'tracing/tracer.js|Tracer#isEnabled',
	'tracing/tracer.js|Tracer#shouldSample',
	'tracing/tracer.js|Tracer#startSpan',
	'transit.js|Transit#_createErrFromPayload',
	'transit.js|Transit#_createPayloadErrorField',
	'transit.js|Transit#_handleIncomingRequestStream',
	'transit.js|Transit#_handleIncomingResponseStream',
	'transit.js|Transit#processPong',
	'transit.js|Transit#ready',
	'transit.js|Transit#registerMoleculerMetrics',
	'transit.js|Transit#removePendingRequest',
	'transit.js|Transit#removePendingRequestByNodeID',
	'transit.js|Transit#responseHandler',
	'transporters/base.js|BaseTransporter#getTopicName',
	'transporters/index.js|Base#getTopicName',
	'transporters/index.js|TCP#startTcpServer',
	'transporters/index.js|TCP#startUdpServer',
	'transporters/index.js|resolve',
	'transporters/tcp.js|TcpTransporter#startTcpServer',
	'transporters/tcp.js|TcpTransporter#startUdpServer',
	'transporters/tcp/constants.js|resolvePacketID',
	'transporters/tcp/constants.js|resolvePacketType',
	'transporters/tcp/tcp-writer.js|TcpWriter#addSocket',
	'utils.js|dotSet',
	'utils.js|flatten',
	'utils.js|getConstructorName',
	'utils.js|humanize',
	'utils.js|isDate',
	'utils.js|isFunction',
	'utils.js|isObject',
	'utils.js|isPlainObject',
	'utils.js|isPromise',
	'utils.js|isString',
	'utils.js|match',
	'utils.js|parseByteString',
	'utils.js|removeFromArray',
	'utils.js|safetyObject',
	'utils.js|uniq',
	'validators/base.js|BaseValidator#middleware',
	'validators/fastest.js|FastestValidator#convertSchemaToMoleculer',
	'validators/fastest.js|FastestValidator#validate',
	'validators/index.js|Base#middleware',
	'validators/index.js|Fastest#convertSchemaToMoleculer',
	'validators/index.js|Fastest#validate',
	'validators/index.js|resolve',
]

fn has_impl(mod string, op string) bool {
	return '${mod}|${op}' in impl_list
}

fn dispatch(mod string, op string, args []volfram.Dyn, self volfram.Dyn) !volfram.Dyn {
	match mod {
		'async-storage.js' { return op_asyncstorage(op, args, self) }
		'service-broker.js' { return op_broker(op, args, self) }
		'health.js' { return op_broker(op, args, self) }
		'context.js' { return op_context(op, args, self) }
		'errors.js' { return op_errors(op, args, self) }
		'logger-factory.js' { return op_loggers(op, args, self) }
		'loggers/index.js' { return op_loggers(op, args, self) }
		'loggers/base.js' { return op_loggers(op, args, self) }
		'loggers/formatted.js' { return op_loggers(op, args, self) }
		'loggers/console.js' { return op_loggers(op, args, self) }
		'loggers/file.js' { return op_loggers(op, args, self) }
		'loggers/datadog.js' { return op_loggers(op, args, self) }
		'loggers/debug.js' { return op_loggers(op, args, self) }
		'loggers/bunyan.js' { return op_loggers(op, args, self) }
		'loggers/pino.js' { return op_loggers(op, args, self) }
		'loggers/winston.js' { return op_loggers(op, args, self) }
		'loggers/log4js.js' { return op_loggers(op, args, self) }
		'metrics/commons.js' { return op_metrics(op, args, self) }
		'metrics/index.js' { return op_metrics(op, args, self) }
		'metrics/rates.js' { return op_metrics(op, args, self) }
		'metrics/registry.js' { return op_metrics(op, args, self) }
		'metrics/reporters/base.js' { return op_metrics(op, args, self) }
		'metrics/reporters/console.js' { return op_metrics(op, args, self) }
		'metrics/reporters/csv.js' { return op_metrics(op, args, self) }
		'metrics/reporters/datadog.js' { return op_metrics(op, args, self) }
		'metrics/reporters/event.js' { return op_metrics(op, args, self) }
		'metrics/reporters/index.js' { return op_metrics(op, args, self) }
		'metrics/reporters/prometheus.js' { return op_metrics(op, args, self) }
		'metrics/reporters/statsd.js' { return op_metrics(op, args, self) }
		'metrics/types/base.js' { return op_metrics(op, args, self) }
		'metrics/types/counter.js' { return op_metrics(op, args, self) }
		'metrics/types/gauge.js' { return op_metrics(op, args, self) }
		'metrics/types/histogram.js' { return op_metrics(op, args, self) }
		'metrics/types/index.js' { return op_metrics(op, args, self) }
		'metrics/types/info.js' { return op_metrics(op, args, self) }
		'middleware.js' { return op_middleware(op, args, self) }
		'service.js' { return op_middleware(op, args, self) }
		'registry/registry.js' { return op_registry(op, args, self) }
		'registry/index.js' { return op_registry(op, args, self) }
		'registry/node-catalog.js' { return op_registry(op, args, self) }
		'registry/service-catalog.js' { return op_registry(op, args, self) }
		'registry/action-catalog.js' { return op_registry(op, args, self) }
		'registry/event-catalog.js' { return op_registry(op, args, self) }
		'registry/endpoint-list.js' { return op_registry(op, args, self) }
		'registry/service-item.js' { return op_registry(op, args, self) }
		'registry/endpoint.js' { return op_registry(op, args, self) }
		'registry/node.js' { return op_registry(op, args, self) }
		'registry/endpoint-action.js' { return op_registry(op, args, self) }
		'registry/endpoint-event.js' { return op_registry(op, args, self) }
		'registry/discoverers/index.js' { return op_registry(op, args, self) }
		'registry/discoverers/base.js' { return op_registry(op, args, self) }
		'registry/discoverers/local.js' { return op_registry(op, args, self) }
		'registry/discoverers/redis.js' { return op_registry(op, args, self) }
		'registry/discoverers/etcd3.js' { return op_registry(op, args, self) }
		'serializers/base.js' { return op_serializers(op, args, self) }
		'serializers/index.js' { return op_serializers(op, args, self) }
		'serializers/json.js' { return op_serializers(op, args, self) }
		'serializers/json-extended.js' { return op_serializers(op, args, self) }
		'serializers/cbor.js' { return op_serializers(op, args, self) }
		'serializers/msgpack.js' { return op_serializers(op, args, self) }
		'serializers/notepack.js' { return op_serializers(op, args, self) }
		'validators/base.js' { return op_serializers(op, args, self) }
		'validators/fastest.js' { return op_serializers(op, args, self) }
		'validators/index.js' { return op_serializers(op, args, self) }
		'lock.js' { return op_strategies(op, args, self) }
		'cachers/base.js' { return op_strategies(op, args, self) }
		'cachers/index.js' { return op_strategies(op, args, self) }
		'cachers/memory-lru.js' { return op_strategies(op, args, self) }
		'cachers/memory.js' { return op_strategies(op, args, self) }
		'cachers/redis.js' { return op_strategies(op, args, self) }
		'strategies/base.js' { return op_strategies(op, args, self) }
		'strategies/cpu-usage.js' { return op_strategies(op, args, self) }
		'strategies/index.js' { return op_strategies(op, args, self) }
		'strategies/latency.js' { return op_strategies(op, args, self) }
		'strategies/random.js' { return op_strategies(op, args, self) }
		'strategies/round-robin.js' { return op_strategies(op, args, self) }
		'strategies/shard.js' { return op_strategies(op, args, self) }
		'tracing/index.js' { return op_tracing(op, args, self) }
		'tracing/tracer.js' { return op_tracing(op, args, self) }
		'tracing/span.js' { return op_tracing(op, args, self) }
		'tracing/rate-limiter.js' { return op_tracing(op, args, self) }
		'tracing/exporters/index.js' { return op_tracing(op, args, self) }
		'tracing/exporters/base.js' { return op_tracing(op, args, self) }
		'tracing/exporters/console.js' { return op_tracing(op, args, self) }
		'tracing/exporters/event.js' { return op_tracing(op, args, self) }
		'tracing/exporters/datadog.js' { return op_tracing(op, args, self) }
		'tracing/exporters/jaeger.js' { return op_tracing(op, args, self) }
		'tracing/exporters/zipkin.js' { return op_tracing(op, args, self) }
		'tracing/exporters/newrelic.js' { return op_tracing(op, args, self) }
		'tracing/exporters/datagrid.js' { return op_tracing(op, args, self) }
		'transporters/base.js' { return op_transporters(op, args, self) }
		'transporters/index.js' { return op_transporters(op, args, self) }
		'transit.js' { return op_transporters(op, args, self) }
		'transporters/tcp.js' { return op_transporters(op, args, self) }
		'transporters/tcp/constants.js' { return op_transporters(op, args, self) }
		'transporters/tcp/tcp-writer.js' { return op_transporters(op, args, self) }
		'transporters/tcp/tcp-reader.js' { return op_transporters(op, args, self) }
		'utils.js' { return op_utils(op, args, self) }
		else { return error('нет модуля') }
	}
}

// Предикаты недетерминизма с доступом к аргументам вызова.
fn is_nondeterministic_args(mod string, op string, args []volfram.Dyn) bool {
	match mod {
		'context.js' { return is_nondeterministic_context(mod, op, args) }
		'metrics/commons.js' { return is_nondeterministic_metrics(mod, op, args) }
		'metrics/index.js' { return is_nondeterministic_metrics(mod, op, args) }
		'metrics/rates.js' { return is_nondeterministic_metrics(mod, op, args) }
		'metrics/registry.js' { return is_nondeterministic_metrics(mod, op, args) }
		'metrics/reporters/base.js' { return is_nondeterministic_metrics(mod, op, args) }
		'metrics/reporters/console.js' { return is_nondeterministic_metrics(mod, op, args) }
		'metrics/reporters/csv.js' { return is_nondeterministic_metrics(mod, op, args) }
		'metrics/reporters/datadog.js' { return is_nondeterministic_metrics(mod, op, args) }
		'metrics/reporters/event.js' { return is_nondeterministic_metrics(mod, op, args) }
		'metrics/reporters/index.js' { return is_nondeterministic_metrics(mod, op, args) }
		'metrics/reporters/prometheus.js' { return is_nondeterministic_metrics(mod, op, args) }
		'metrics/reporters/statsd.js' { return is_nondeterministic_metrics(mod, op, args) }
		'metrics/types/base.js' { return is_nondeterministic_metrics(mod, op, args) }
		'metrics/types/counter.js' { return is_nondeterministic_metrics(mod, op, args) }
		'metrics/types/gauge.js' { return is_nondeterministic_metrics(mod, op, args) }
		'metrics/types/histogram.js' { return is_nondeterministic_metrics(mod, op, args) }
		'metrics/types/index.js' { return is_nondeterministic_metrics(mod, op, args) }
		'metrics/types/info.js' { return is_nondeterministic_metrics(mod, op, args) }
		'middleware.js' { return is_nondeterministic_middleware(mod, op, args) }
		'service.js' { return is_nondeterministic_middleware(mod, op, args) }
		'serializers/base.js' { return is_nondeterministic_serializers(mod, op, args) }
		'serializers/index.js' { return is_nondeterministic_serializers(mod, op, args) }
		'serializers/json.js' { return is_nondeterministic_serializers(mod, op, args) }
		'serializers/json-extended.js' { return is_nondeterministic_serializers(mod, op, args) }
		'serializers/cbor.js' { return is_nondeterministic_serializers(mod, op, args) }
		'serializers/msgpack.js' { return is_nondeterministic_serializers(mod, op, args) }
		'serializers/notepack.js' { return is_nondeterministic_serializers(mod, op, args) }
		'validators/base.js' { return is_nondeterministic_serializers(mod, op, args) }
		'validators/fastest.js' { return is_nondeterministic_serializers(mod, op, args) }
		'validators/index.js' { return is_nondeterministic_serializers(mod, op, args) }
		'lock.js' { return is_nondeterministic_strategies(mod, op, args) }
		'cachers/base.js' { return is_nondeterministic_strategies(mod, op, args) }
		'cachers/index.js' { return is_nondeterministic_strategies(mod, op, args) }
		'cachers/memory-lru.js' { return is_nondeterministic_strategies(mod, op, args) }
		'cachers/memory.js' { return is_nondeterministic_strategies(mod, op, args) }
		'cachers/redis.js' { return is_nondeterministic_strategies(mod, op, args) }
		'strategies/base.js' { return is_nondeterministic_strategies(mod, op, args) }
		'strategies/cpu-usage.js' { return is_nondeterministic_strategies(mod, op, args) }
		'strategies/index.js' { return is_nondeterministic_strategies(mod, op, args) }
		'strategies/latency.js' { return is_nondeterministic_strategies(mod, op, args) }
		'strategies/random.js' { return is_nondeterministic_strategies(mod, op, args) }
		'strategies/round-robin.js' { return is_nondeterministic_strategies(mod, op, args) }
		'strategies/shard.js' { return is_nondeterministic_strategies(mod, op, args) }
		'utils.js' { return is_nondeterministic_utils(mod, op, args) }
		else { return false }
	}
}

// Предикаты недетерминизма с доступом к состоянию получателя.
fn is_nondeterministic_state(mod string, op string, self volfram.Dyn) bool {
	match mod {
		'metrics/commons.js' { return is_nondeterministic_state_metrics(mod, op, self) }
		'metrics/index.js' { return is_nondeterministic_state_metrics(mod, op, self) }
		'metrics/rates.js' { return is_nondeterministic_state_metrics(mod, op, self) }
		'metrics/registry.js' { return is_nondeterministic_state_metrics(mod, op, self) }
		'metrics/reporters/base.js' { return is_nondeterministic_state_metrics(mod, op, self) }
		'metrics/reporters/console.js' { return is_nondeterministic_state_metrics(mod, op, self) }
		'metrics/reporters/csv.js' { return is_nondeterministic_state_metrics(mod, op, self) }
		'metrics/reporters/datadog.js' { return is_nondeterministic_state_metrics(mod, op, self) }
		'metrics/reporters/event.js' { return is_nondeterministic_state_metrics(mod, op, self) }
		'metrics/reporters/index.js' { return is_nondeterministic_state_metrics(mod, op, self) }
		'metrics/reporters/prometheus.js' { return is_nondeterministic_state_metrics(mod, op, self) }
		'metrics/reporters/statsd.js' { return is_nondeterministic_state_metrics(mod, op, self) }
		'metrics/types/base.js' { return is_nondeterministic_state_metrics(mod, op, self) }
		'metrics/types/counter.js' { return is_nondeterministic_state_metrics(mod, op, self) }
		'metrics/types/gauge.js' { return is_nondeterministic_state_metrics(mod, op, self) }
		'metrics/types/histogram.js' { return is_nondeterministic_state_metrics(mod, op, self) }
		'metrics/types/index.js' { return is_nondeterministic_state_metrics(mod, op, self) }
		'metrics/types/info.js' { return is_nondeterministic_state_metrics(mod, op, self) }
		'middleware.js' { return is_nondeterministic_state_middleware(mod, op, self) }
		'service.js' { return is_nondeterministic_state_middleware(mod, op, self) }
		'registry/registry.js' { return is_nondeterministic_state_registry(mod, op, self) }
		'registry/index.js' { return is_nondeterministic_state_registry(mod, op, self) }
		'registry/node-catalog.js' { return is_nondeterministic_state_registry(mod, op, self) }
		'registry/service-catalog.js' { return is_nondeterministic_state_registry(mod, op, self) }
		'registry/action-catalog.js' { return is_nondeterministic_state_registry(mod, op, self) }
		'registry/event-catalog.js' { return is_nondeterministic_state_registry(mod, op, self) }
		'registry/endpoint-list.js' { return is_nondeterministic_state_registry(mod, op, self) }
		'registry/service-item.js' { return is_nondeterministic_state_registry(mod, op, self) }
		'registry/endpoint.js' { return is_nondeterministic_state_registry(mod, op, self) }
		'registry/node.js' { return is_nondeterministic_state_registry(mod, op, self) }
		'registry/endpoint-action.js' { return is_nondeterministic_state_registry(mod, op, self) }
		'registry/endpoint-event.js' { return is_nondeterministic_state_registry(mod, op, self) }
		'registry/discoverers/index.js' { return is_nondeterministic_state_registry(mod, op, self) }
		'registry/discoverers/base.js' { return is_nondeterministic_state_registry(mod, op, self) }
		'registry/discoverers/local.js' { return is_nondeterministic_state_registry(mod, op, self) }
		'registry/discoverers/redis.js' { return is_nondeterministic_state_registry(mod, op, self) }
		'registry/discoverers/etcd3.js' { return is_nondeterministic_state_registry(mod, op, self) }
		'lock.js' { return is_nondeterministic_state_strategies(mod, op, self) }
		'cachers/base.js' { return is_nondeterministic_state_strategies(mod, op, self) }
		'cachers/index.js' { return is_nondeterministic_state_strategies(mod, op, self) }
		'cachers/memory-lru.js' { return is_nondeterministic_state_strategies(mod, op, self) }
		'cachers/memory.js' { return is_nondeterministic_state_strategies(mod, op, self) }
		'cachers/redis.js' { return is_nondeterministic_state_strategies(mod, op, self) }
		'strategies/base.js' { return is_nondeterministic_state_strategies(mod, op, self) }
		'strategies/cpu-usage.js' { return is_nondeterministic_state_strategies(mod, op, self) }
		'strategies/index.js' { return is_nondeterministic_state_strategies(mod, op, self) }
		'strategies/latency.js' { return is_nondeterministic_state_strategies(mod, op, self) }
		'strategies/random.js' { return is_nondeterministic_state_strategies(mod, op, self) }
		'strategies/round-robin.js' { return is_nondeterministic_state_strategies(mod, op, self) }
		'strategies/shard.js' { return is_nondeterministic_state_strategies(mod, op, self) }
		'tracing/index.js' { return is_nondeterministic_state_tracing(mod, op, self) }
		'tracing/tracer.js' { return is_nondeterministic_state_tracing(mod, op, self) }
		'tracing/span.js' { return is_nondeterministic_state_tracing(mod, op, self) }
		'tracing/rate-limiter.js' { return is_nondeterministic_state_tracing(mod, op, self) }
		'tracing/exporters/index.js' { return is_nondeterministic_state_tracing(mod, op, self) }
		'tracing/exporters/base.js' { return is_nondeterministic_state_tracing(mod, op, self) }
		'tracing/exporters/console.js' { return is_nondeterministic_state_tracing(mod, op, self) }
		'tracing/exporters/event.js' { return is_nondeterministic_state_tracing(mod, op, self) }
		'tracing/exporters/datadog.js' { return is_nondeterministic_state_tracing(mod, op, self) }
		'tracing/exporters/jaeger.js' { return is_nondeterministic_state_tracing(mod, op, self) }
		'tracing/exporters/zipkin.js' { return is_nondeterministic_state_tracing(mod, op, self) }
		'tracing/exporters/newrelic.js' { return is_nondeterministic_state_tracing(mod, op, self) }
		'tracing/exporters/datagrid.js' { return is_nondeterministic_state_tracing(mod, op, self) }
		else { return false }
	}
}

// Предикаты недетерминизма с доступом к результату эталона.
fn is_nondeterministic_result(mod string, op string, args []volfram.Dyn, want volfram.Dyn) bool {
	match mod {
		'service-broker.js' { return is_nondeterministic_result_broker(mod, op, args, want) }
		'health.js' { return is_nondeterministic_result_broker(mod, op, args, want) }
		'errors.js' { return is_nondeterministic_result_errors(mod, op, args, want) }
		'logger-factory.js' { return is_nondeterministic_result_loggers(mod, op, args, want) }
		'loggers/index.js' { return is_nondeterministic_result_loggers(mod, op, args, want) }
		'loggers/base.js' { return is_nondeterministic_result_loggers(mod, op, args, want) }
		'loggers/formatted.js' { return is_nondeterministic_result_loggers(mod, op, args, want) }
		'loggers/console.js' { return is_nondeterministic_result_loggers(mod, op, args, want) }
		'loggers/file.js' { return is_nondeterministic_result_loggers(mod, op, args, want) }
		'loggers/datadog.js' { return is_nondeterministic_result_loggers(mod, op, args, want) }
		'loggers/debug.js' { return is_nondeterministic_result_loggers(mod, op, args, want) }
		'loggers/bunyan.js' { return is_nondeterministic_result_loggers(mod, op, args, want) }
		'loggers/pino.js' { return is_nondeterministic_result_loggers(mod, op, args, want) }
		'loggers/winston.js' { return is_nondeterministic_result_loggers(mod, op, args, want) }
		'loggers/log4js.js' { return is_nondeterministic_result_loggers(mod, op, args, want) }
		'metrics/commons.js' { return is_nondeterministic_result_metrics(mod, op, args, want) }
		'metrics/index.js' { return is_nondeterministic_result_metrics(mod, op, args, want) }
		'metrics/rates.js' { return is_nondeterministic_result_metrics(mod, op, args, want) }
		'metrics/registry.js' { return is_nondeterministic_result_metrics(mod, op, args, want) }
		'metrics/reporters/base.js' { return is_nondeterministic_result_metrics(mod, op, args, want) }
		'metrics/reporters/console.js' { return is_nondeterministic_result_metrics(mod, op, args, want) }
		'metrics/reporters/csv.js' { return is_nondeterministic_result_metrics(mod, op, args, want) }
		'metrics/reporters/datadog.js' { return is_nondeterministic_result_metrics(mod, op, args, want) }
		'metrics/reporters/event.js' { return is_nondeterministic_result_metrics(mod, op, args, want) }
		'metrics/reporters/index.js' { return is_nondeterministic_result_metrics(mod, op, args, want) }
		'metrics/reporters/prometheus.js' { return is_nondeterministic_result_metrics(mod, op, args, want) }
		'metrics/reporters/statsd.js' { return is_nondeterministic_result_metrics(mod, op, args, want) }
		'metrics/types/base.js' { return is_nondeterministic_result_metrics(mod, op, args, want) }
		'metrics/types/counter.js' { return is_nondeterministic_result_metrics(mod, op, args, want) }
		'metrics/types/gauge.js' { return is_nondeterministic_result_metrics(mod, op, args, want) }
		'metrics/types/histogram.js' { return is_nondeterministic_result_metrics(mod, op, args, want) }
		'metrics/types/index.js' { return is_nondeterministic_result_metrics(mod, op, args, want) }
		'metrics/types/info.js' { return is_nondeterministic_result_metrics(mod, op, args, want) }
		'tracing/index.js' { return is_nondeterministic_result_tracing(mod, op, args, want) }
		'tracing/tracer.js' { return is_nondeterministic_result_tracing(mod, op, args, want) }
		'tracing/span.js' { return is_nondeterministic_result_tracing(mod, op, args, want) }
		'tracing/rate-limiter.js' { return is_nondeterministic_result_tracing(mod, op, args, want) }
		'tracing/exporters/index.js' { return is_nondeterministic_result_tracing(mod, op, args, want) }
		'tracing/exporters/base.js' { return is_nondeterministic_result_tracing(mod, op, args, want) }
		'tracing/exporters/console.js' { return is_nondeterministic_result_tracing(mod, op, args, want) }
		'tracing/exporters/event.js' { return is_nondeterministic_result_tracing(mod, op, args, want) }
		'tracing/exporters/datadog.js' { return is_nondeterministic_result_tracing(mod, op, args, want) }
		'tracing/exporters/jaeger.js' { return is_nondeterministic_result_tracing(mod, op, args, want) }
		'tracing/exporters/zipkin.js' { return is_nondeterministic_result_tracing(mod, op, args, want) }
		'tracing/exporters/newrelic.js' { return is_nondeterministic_result_tracing(mod, op, args, want) }
		'tracing/exporters/datagrid.js' { return is_nondeterministic_result_tracing(mod, op, args, want) }
		'transporters/base.js' { return is_nondeterministic_result_transporters(mod, op, args, want) }
		'transporters/index.js' { return is_nondeterministic_result_transporters(mod, op, args, want) }
		'transit.js' { return is_nondeterministic_result_transporters(mod, op, args, want) }
		'transporters/tcp.js' { return is_nondeterministic_result_transporters(mod, op, args, want) }
		'transporters/tcp/constants.js' { return is_nondeterministic_result_transporters(mod, op, args, want) }
		'transporters/tcp/tcp-writer.js' { return is_nondeterministic_result_transporters(mod, op, args, want) }
		'transporters/tcp/tcp-reader.js' { return is_nondeterministic_result_transporters(mod, op, args, want) }
		else { return false }
	}
}

// Предикаты недетерминизма по НЕсжатому снимку получателя.
fn is_nondeterministic_wire(mod string, op string, self volfram.Dyn) bool {
	match mod {
		'async-storage.js' { return is_nondeterministic_wire_asyncstorage(mod, op, self) }
		'service-broker.js' { return is_nondeterministic_wire_broker(mod, op, self) }
		'health.js' { return is_nondeterministic_wire_broker(mod, op, self) }
		'context.js' { return is_nondeterministic_wire_context(mod, op, self) }
		'logger-factory.js' { return is_nondeterministic_wire_loggers(mod, op, self) }
		'loggers/index.js' { return is_nondeterministic_wire_loggers(mod, op, self) }
		'loggers/base.js' { return is_nondeterministic_wire_loggers(mod, op, self) }
		'loggers/formatted.js' { return is_nondeterministic_wire_loggers(mod, op, self) }
		'loggers/console.js' { return is_nondeterministic_wire_loggers(mod, op, self) }
		'loggers/file.js' { return is_nondeterministic_wire_loggers(mod, op, self) }
		'loggers/datadog.js' { return is_nondeterministic_wire_loggers(mod, op, self) }
		'loggers/debug.js' { return is_nondeterministic_wire_loggers(mod, op, self) }
		'loggers/bunyan.js' { return is_nondeterministic_wire_loggers(mod, op, self) }
		'loggers/pino.js' { return is_nondeterministic_wire_loggers(mod, op, self) }
		'loggers/winston.js' { return is_nondeterministic_wire_loggers(mod, op, self) }
		'loggers/log4js.js' { return is_nondeterministic_wire_loggers(mod, op, self) }
		'metrics/commons.js' { return is_nondeterministic_wire_metrics(mod, op, self) }
		'metrics/index.js' { return is_nondeterministic_wire_metrics(mod, op, self) }
		'metrics/rates.js' { return is_nondeterministic_wire_metrics(mod, op, self) }
		'metrics/registry.js' { return is_nondeterministic_wire_metrics(mod, op, self) }
		'metrics/reporters/base.js' { return is_nondeterministic_wire_metrics(mod, op, self) }
		'metrics/reporters/console.js' { return is_nondeterministic_wire_metrics(mod, op, self) }
		'metrics/reporters/csv.js' { return is_nondeterministic_wire_metrics(mod, op, self) }
		'metrics/reporters/datadog.js' { return is_nondeterministic_wire_metrics(mod, op, self) }
		'metrics/reporters/event.js' { return is_nondeterministic_wire_metrics(mod, op, self) }
		'metrics/reporters/index.js' { return is_nondeterministic_wire_metrics(mod, op, self) }
		'metrics/reporters/prometheus.js' { return is_nondeterministic_wire_metrics(mod, op, self) }
		'metrics/reporters/statsd.js' { return is_nondeterministic_wire_metrics(mod, op, self) }
		'metrics/types/base.js' { return is_nondeterministic_wire_metrics(mod, op, self) }
		'metrics/types/counter.js' { return is_nondeterministic_wire_metrics(mod, op, self) }
		'metrics/types/gauge.js' { return is_nondeterministic_wire_metrics(mod, op, self) }
		'metrics/types/histogram.js' { return is_nondeterministic_wire_metrics(mod, op, self) }
		'metrics/types/index.js' { return is_nondeterministic_wire_metrics(mod, op, self) }
		'metrics/types/info.js' { return is_nondeterministic_wire_metrics(mod, op, self) }
		'serializers/base.js' { return is_nondeterministic_wire_serializers(mod, op, self) }
		'serializers/index.js' { return is_nondeterministic_wire_serializers(mod, op, self) }
		'serializers/json.js' { return is_nondeterministic_wire_serializers(mod, op, self) }
		'serializers/json-extended.js' { return is_nondeterministic_wire_serializers(mod, op, self) }
		'serializers/cbor.js' { return is_nondeterministic_wire_serializers(mod, op, self) }
		'serializers/msgpack.js' { return is_nondeterministic_wire_serializers(mod, op, self) }
		'serializers/notepack.js' { return is_nondeterministic_wire_serializers(mod, op, self) }
		'validators/base.js' { return is_nondeterministic_wire_serializers(mod, op, self) }
		'validators/fastest.js' { return is_nondeterministic_wire_serializers(mod, op, self) }
		'validators/index.js' { return is_nondeterministic_wire_serializers(mod, op, self) }
		'lock.js' { return is_nondeterministic_wire_strategies(mod, op, self) }
		'cachers/base.js' { return is_nondeterministic_wire_strategies(mod, op, self) }
		'cachers/index.js' { return is_nondeterministic_wire_strategies(mod, op, self) }
		'cachers/memory-lru.js' { return is_nondeterministic_wire_strategies(mod, op, self) }
		'cachers/memory.js' { return is_nondeterministic_wire_strategies(mod, op, self) }
		'cachers/redis.js' { return is_nondeterministic_wire_strategies(mod, op, self) }
		'strategies/base.js' { return is_nondeterministic_wire_strategies(mod, op, self) }
		'strategies/cpu-usage.js' { return is_nondeterministic_wire_strategies(mod, op, self) }
		'strategies/index.js' { return is_nondeterministic_wire_strategies(mod, op, self) }
		'strategies/latency.js' { return is_nondeterministic_wire_strategies(mod, op, self) }
		'strategies/random.js' { return is_nondeterministic_wire_strategies(mod, op, self) }
		'strategies/round-robin.js' { return is_nondeterministic_wire_strategies(mod, op, self) }
		'strategies/shard.js' { return is_nondeterministic_wire_strategies(mod, op, self) }
		'tracing/index.js' { return is_nondeterministic_wire_tracing(mod, op, self) }
		'tracing/tracer.js' { return is_nondeterministic_wire_tracing(mod, op, self) }
		'tracing/span.js' { return is_nondeterministic_wire_tracing(mod, op, self) }
		'tracing/rate-limiter.js' { return is_nondeterministic_wire_tracing(mod, op, self) }
		'tracing/exporters/index.js' { return is_nondeterministic_wire_tracing(mod, op, self) }
		'tracing/exporters/base.js' { return is_nondeterministic_wire_tracing(mod, op, self) }
		'tracing/exporters/console.js' { return is_nondeterministic_wire_tracing(mod, op, self) }
		'tracing/exporters/event.js' { return is_nondeterministic_wire_tracing(mod, op, self) }
		'tracing/exporters/datadog.js' { return is_nondeterministic_wire_tracing(mod, op, self) }
		'tracing/exporters/jaeger.js' { return is_nondeterministic_wire_tracing(mod, op, self) }
		'tracing/exporters/zipkin.js' { return is_nondeterministic_wire_tracing(mod, op, self) }
		'tracing/exporters/newrelic.js' { return is_nondeterministic_wire_tracing(mod, op, self) }
		'tracing/exporters/datagrid.js' { return is_nondeterministic_wire_tracing(mod, op, self) }
		'transporters/base.js' { return is_nondeterministic_wire_transporters(mod, op, self) }
		'transporters/index.js' { return is_nondeterministic_wire_transporters(mod, op, self) }
		'transit.js' { return is_nondeterministic_wire_transporters(mod, op, self) }
		'transporters/tcp.js' { return is_nondeterministic_wire_transporters(mod, op, self) }
		'transporters/tcp/constants.js' { return is_nondeterministic_wire_transporters(mod, op, self) }
		'transporters/tcp/tcp-writer.js' { return is_nondeterministic_wire_transporters(mod, op, self) }
		'transporters/tcp/tcp-reader.js' { return is_nondeterministic_wire_transporters(mod, op, self) }
		else { return false }
	}
}

// Предикаты недетерминизма по снимку получателя ПОСЛЕ вызова.
fn is_nondeterministic_after(mod string, op string, after volfram.Dyn) bool {
	match mod {
		'logger-factory.js' { return is_nondeterministic_after_loggers(mod, op, after) }
		'loggers/index.js' { return is_nondeterministic_after_loggers(mod, op, after) }
		'loggers/base.js' { return is_nondeterministic_after_loggers(mod, op, after) }
		'loggers/formatted.js' { return is_nondeterministic_after_loggers(mod, op, after) }
		'loggers/console.js' { return is_nondeterministic_after_loggers(mod, op, after) }
		'loggers/file.js' { return is_nondeterministic_after_loggers(mod, op, after) }
		'loggers/datadog.js' { return is_nondeterministic_after_loggers(mod, op, after) }
		'loggers/debug.js' { return is_nondeterministic_after_loggers(mod, op, after) }
		'loggers/bunyan.js' { return is_nondeterministic_after_loggers(mod, op, after) }
		'loggers/pino.js' { return is_nondeterministic_after_loggers(mod, op, after) }
		'loggers/winston.js' { return is_nondeterministic_after_loggers(mod, op, after) }
		'loggers/log4js.js' { return is_nondeterministic_after_loggers(mod, op, after) }
		else { return false }
	}
}
