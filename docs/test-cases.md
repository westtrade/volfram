# Каталог тестовых кейсов MoleculerJS

Сгенерировано `scripts/gen_test_catalog.py`; вручную не править.

Кейсов: **2325** в **136** спеках (`unit` + `integration`).

| кейсов | спек |
| ---: | --- |
| 2 | `integration/async-storage.spec.js` |
| 10 | `integration/broker-internal.spec.js` |
| 7 | `integration/broker-transit.spec.js` |
| 14 | `integration/broker.spec.js` |
| 4 | `integration/circuit-breaker.spec.js` |
| 31 | `integration/event-balancer.spec.js` |
| 22 | `integration/middlewares.spec.js` |
| 10 | `integration/registry.spec.js` |
| 3 | `integration/retry.spec.js` |
| 4 | `integration/service-deps.spec.js` |
| 30 | `integration/service-mixins.spec.js` |
| 11 | `integration/service.lifecycle.spec.js` |
| 12 | `integration/stream.spec.js` |
| 2 | `integration/tracing.spec.js` |
| 3 | `integration/validator.spec.js` |
| 14 | `unit/async-storage.spec.js` |
| 28 | `unit/cachers/base.spec.js` |
| 15 | `unit/cachers/index.spec.js` |
| 5 | `unit/cachers/lock.spec.js` |
| 31 | `unit/cachers/memory-lru.spec.js` |
| 34 | `unit/cachers/memory.spec.js` |
| 47 | `unit/cachers/redis.spec.js` |
| 47 | `unit/context.spec.js` |
| 2 | `unit/cpu-usage.spec.js` |
| 51 | `unit/errors.spec.js` |
| 1 | `unit/health.spec.js` |
| 8 | `unit/internals.spec.js` |
| 3 | `unit/lock.spec.js` |
| 16 | `unit/logger-factory.spec.js` |
| 8 | `unit/loggers/base.spec.js` |
| 8 | `unit/loggers/bunyan.spec.js` |
| 6 | `unit/loggers/console.spec.js` |
| 16 | `unit/loggers/datadog.spec.js` |
| 7 | `unit/loggers/debug.spec.js` |
| 14 | `unit/loggers/file.spec.js` |
| 19 | `unit/loggers/formatted.spec.js` |
| 21 | `unit/loggers/index.spec.js` |
| 9 | `unit/loggers/log4js.spec.js` |
| 8 | `unit/loggers/pino.spec.js` |
| 9 | `unit/loggers/winston.spec.js` |
| 8 | `unit/metrics/rates.spec.js` |
| 51 | `unit/metrics/registry.spec.js` |
| 12 | `unit/metrics/reporters/base.spec.js` |
| 7 | `unit/metrics/reporters/console.spec.js` |
| 12 | `unit/metrics/reporters/csv.spec.js` |
| 9 | `unit/metrics/reporters/datadog.spec.js` |
| 8 | `unit/metrics/reporters/event.spec.js` |
| 16 | `unit/metrics/reporters/index.spec.js` |
| 10 | `unit/metrics/reporters/prometheus.spec.js` |
| 14 | `unit/metrics/reporters/statsd.spec.js` |
| 12 | `unit/metrics/types/base.spec.js` |
| 9 | `unit/metrics/types/counter.spec.js` |
| 10 | `unit/metrics/types/gauge.spec.js` |
| 35 | `unit/metrics/types/histogram.spec.js` |
| 5 | `unit/metrics/types/index.spec.js` |
| 7 | `unit/metrics/types/info.spec.js` |
| 15 | `unit/middleware.spec.js` |
| 12 | `unit/middlewares/action-hook.spec.js` |
| 15 | `unit/middlewares/bulkhead.spec.js` |
| 12 | `unit/middlewares/circuit-breaker.spec.js` |
| 11 | `unit/middlewares/context-tracker.spec.js` |
| 4 | `unit/middlewares/debounce.spec.js` |
| 14 | `unit/middlewares/debugging/action-logger.spec.js` |
| 10 | `unit/middlewares/debugging/transit-logger.spec.js` |
| 7 | `unit/middlewares/error-handler.spec.js` |
| 7 | `unit/middlewares/fallback.spec.js` |
| 25 | `unit/middlewares/metrics.spec.js` |
| 9 | `unit/middlewares/retry.spec.js` |
| 4 | `unit/middlewares/throttle.spec.js` |
| 8 | `unit/middlewares/timeout.spec.js` |
| 38 | `unit/middlewares/tracing.spec.js` |
| 11 | `unit/middlewares/transmit/compression.spec.js` |
| 3 | `unit/middlewares/transmit/encryption.spec.js` |
| 3 | `unit/packets.spec.js` |
| 9 | `unit/registry/action-catalog.spec.js` |
| 35 | `unit/registry/discoverers/base.spec.js` |
| 26 | `unit/registry/discoverers/etcd3.spec.js` |
| 17 | `unit/registry/discoverers/index.spec.js` |
| 7 | `unit/registry/discoverers/local.spec.js` |
| 34 | `unit/registry/discoverers/redis.spec.js` |
| 2 | `unit/registry/endpoint-action.spec.js` |
| 2 | `unit/registry/endpoint-event.spec.js` |
| 33 | `unit/registry/endpoint-list.spec.js` |
| 3 | `unit/registry/endpoint.spec.js` |
| 23 | `unit/registry/event-catalog.spec.js` |
| 13 | `unit/registry/node-catalog.spec.js` |
| 8 | `unit/registry/node.spec.js` |
| 41 | `unit/registry/registry.spec.js` |
| 11 | `unit/registry/service-catalog.spec.js` |
| 8 | `unit/registry/service-item.spec.js` |
| 26 | `unit/serializers/base.spec.js` |
| 10 | `unit/serializers/cbor.spec.js` |
| 7 | `unit/serializers/index.spec.js` |
| 12 | `unit/serializers/json-extended.spec.js` |
| 2 | `unit/serializers/json.spec.js` |
| 6 | `unit/serializers/msgpack.spec.js` |
| 6 | `unit/serializers/notepack.spec.js` |
| 155 | `unit/service-broker.spec.js` |
| 79 | `unit/service.spec.js` |
| 2 | `unit/strategies/base.spec.js` |
| 4 | `unit/strategies/cpu-usage.spec.js` |
| 8 | `unit/strategies/index.spec.js` |
| 20 | `unit/strategies/latency.spec.js` |
| 1 | `unit/strategies/random.spec.js` |
| 1 | `unit/strategies/round-robin.spec.js` |
| 21 | `unit/strategies/shard.spec.js` |
| 11 | `unit/tracing/exporters/base.spec.js` |
| 12 | `unit/tracing/exporters/console.spec.js` |
| 22 | `unit/tracing/exporters/datadog.spec.js` |
| 22 | `unit/tracing/exporters/event.spec.js` |
| 14 | `unit/tracing/exporters/index.spec.js` |
| 29 | `unit/tracing/exporters/jaeger.spec.js` |
| 15 | `unit/tracing/exporters/newrelic.spec.js` |
| 15 | `unit/tracing/exporters/zipkin.spec.js` |
| 7 | `unit/tracing/rate-limiter.spec.js` |
| 16 | `unit/tracing/span.spec.js` |
| 24 | `unit/tracing/tracer.spec.js` |
| 113 | `unit/transit.spec.js` |
| 23 | `unit/transporters/amqp.spec.js` |
| 21 | `unit/transporters/amqp10.spec.js` |
| 37 | `unit/transporters/base.spec.js` |
| 5 | `unit/transporters/fake.spec.js` |
| 26 | `unit/transporters/index.spec.js` |
| 22 | `unit/transporters/kafka.spec.js` |
| 17 | `unit/transporters/mqtt.spec.js` |
| 19 | `unit/transporters/nats.spec.js` |
| 12 | `unit/transporters/redis.spec.js` |
| 54 | `unit/transporters/tcp.spec.js` |
| 8 | `unit/transporters/tcp/parser.spec.js` |
| 10 | `unit/transporters/tcp/tcp-reader.spec.js` |
| 18 | `unit/transporters/tcp/tcp-writer.spec.js` |
| 19 | `unit/transporters/tcp/udp-broadcaster.spec.js` |
| 41 | `unit/utils.spec.js` |
| 19 | `unit/validators/base.spec.js` |
| 9 | `unit/validators/fastest.spec.js` |
| 8 | `unit/validators/index.spec.js` |

## Кейсы


### `unit/async-storage.spec.js`

- `unit/async-storage.spec.js#01-should-set-broker-hook-executionasyncid-store` Test 'AsyncStorage' class › Test constructor › should set broker & hook & executionAsyncId & store,
- `unit/async-storage.spec.js#02-should-call-hook-enable-function` Test 'AsyncStorage' class › Test 'enable' function › should call hook enable function
- `unit/async-storage.spec.js#03-should-call-hook-disable-function` Test 'AsyncStorage' class › Test 'disable' function › should call hook disable function
- `unit/async-storage.spec.js#04-should-call-hook-disable-and-store-clear-function` Test 'AsyncStorage' class › Test 'stop' function › should call hook disable and store clear function
- `unit/async-storage.spec.js#05-should-call-and-return-executionasyncid-function` Test 'AsyncStorage' class › Test 'getAsyncId' method › should call and return executionAsyncId function
- `unit/async-storage.spec.js#06-should-get-executionasyncid-and-set-store` Test 'AsyncStorage' class › Test 'setSessionData' method › should get executionAsyncId and set store
- `unit/async-storage.spec.js#07-should-get-executionasyncid-and-get-item-from-store-item-has` Test 'AsyncStorage' class › Test 'getSessionData' method › should get executionAsyncId and get item from store (item has data)
- `unit/async-storage.spec.js#08-should-get-executionasyncid-and-get-item-from-store-item-has` Test 'AsyncStorage' class › Test 'getSessionData' method › should get executionAsyncId and get item from store (item has no data)
- `unit/async-storage.spec.js#09-should-getsessiondata-return-what-setsessiondata-set-before` Test 'AsyncStorage' class › Test 'getSessionData' method › should getSessionData return what setSessionData set before
- `unit/async-storage.spec.js#10-should-return-if-type-is-timerwrap` Test 'AsyncStorage' class › Test '_init' function › should return if type is 'TIMERWRAP'
- `unit/async-storage.spec.js#11-should-does-nothing-if-store-does-not-contain-item-by-triger` Test 'AsyncStorage' class › Test '_init' function › should does nothing if store does not contain item by trigerAsyncId
- `unit/async-storage.spec.js#12-should-set-item-in-store-triggerasyncid-asyncid` Test 'AsyncStorage' class › Test '_init' function › should set item in store (triggerAsyncId -> asyncId)
- `unit/async-storage.spec.js#13-should-does-nothing-if-store-does-not-contain-item-by-triger` Test 'AsyncStorage' class › Test '_destroy' function › should does nothing if store does not contain item by trigerAsyncId
- `unit/async-storage.spec.js#14-should-delete-item-from-store-by-asyncid` Test 'AsyncStorage' class › Test '_destroy' function › should delete item from store by asyncId

### `unit/context.spec.js`

- `unit/context.spec.js#01-test-with-empty-opts` Test Context › test with empty opts
- `unit/context.spec.js#02-test-with-constructor-params` Test Context › test with constructor params
- `unit/context.spec.js#03-test-without-opts` Test Context.create › test without opts
- `unit/context.spec.js#04-test-with-opts` Test Context.create › test with opts
- `unit/context.spec.js#05-test-with-opts-event` Test Context.create › test with opts & event
- `unit/context.spec.js#06-test-with-parentspan` Test Context.create › test with parentSpan
- `unit/context.spec.js#07-should-copy-all-properties-without-endpoint` Test copy › should copy all properties without endpoint
- `unit/context.spec.js#08-should-copy-all-properties-with-new-endpoint` Test copy › should copy all properties with new endpoint
- `unit/context.spec.js#09-should-set-internal-variables-from-action-endpoint` Test setEndpoint › should set internal variables from action endpoint
- `unit/context.spec.js#10-should-set-internal-variables-from-event-endpoint` Test setEndpoint › should set internal variables from event endpoint
- `unit/context.spec.js#11-should-override-the-params` Test setParams › should override the params
- `unit/context.spec.js#12-should-clone-the-params-object` Test setParams › should clone the params (object)
- `unit/context.spec.js#13-should-clone-the-params-array` Test setParams › should clone the params (array)
- `unit/context.spec.js#14-should-clone-the-params-null` Test setParams › should clone the params (null)
- `unit/context.spec.js#15-should-clone-the-params-undefined` Test setParams › should clone the params (undefined)
- `unit/context.spec.js#16-should-clone-the-params-number` Test setParams › should clone the params (number)
- `unit/context.spec.js#17-should-clone-the-params-string` Test setParams › should clone the params (string)
- `unit/context.spec.js#18-should-call-broker-call-method-with-itself` Test call method › should call broker.call method with itself
- `unit/context.spec.js#19-should-call-broker-call-method-with-options` Test call method › should call broker.call method with options
- `unit/context.spec.js#20-should-decrement-the-timeout-with-elapsed-time` Test call method › should decrement the timeout with elapsed time
- `unit/context.spec.js#21-should-throw-requestskippederror` Test call method › should throw RequestSkippedError
- `unit/context.spec.js#22-should-throw-error-if-reached-the-maxcalllevel` Test call method › should throw Error if reached the 'maxCallLevel'
- `unit/context.spec.js#23-should-merge-meta-from-sub-context-if-resolved` Test call with meta merge › should merge meta from sub-context if resolved
- `unit/context.spec.js#24-should-merge-meta-from-sub-context-if-rejected` Test call with meta merge › should merge meta from sub-context if rejected
- `unit/context.spec.js#25-should-call-broker-mcall-method-with-itself` Test mcall method › should call broker.mcall method with itself
- `unit/context.spec.js#26-should-call-broker-call-method-with-options` Test mcall method › should call broker.call method with options
- `unit/context.spec.js#27-should-call-broker-call-method-with-object` Test mcall method › should call broker.call method with object
- `unit/context.spec.js#28-should-decrement-the-timeout-with-elapsed-time` Test mcall method › should decrement the timeout with elapsed time
- `unit/context.spec.js#29-should-throw-requestskippederror-with-array` Test mcall method › should throw RequestSkippedError with array
- `unit/context.spec.js#30-should-throw-requestskippederror-with-object` Test mcall method › should throw RequestSkippedError with object
- `unit/context.spec.js#31-should-throw-error-if-reached-the-maxcalllevel` Test mcall method › should throw Error if reached the 'maxCallLevel'
- `unit/context.spec.js#32-should-merge-meta-from-sub-context-if-resolved` Test mcall with meta merge › should merge meta from sub-context if resolved
- `unit/context.spec.js#33-should-merge-meta-from-sub-context-if-rejected` Test mcall with meta merge › should merge meta from sub-context if rejected
- `unit/context.spec.js#34-should-call-broker-emit-method-with-object-param` Test emit method › should call broker.emit method with object param
- `unit/context.spec.js#35-should-call-broker-emit-method-without-payload-groups` Test emit method › should call broker.emit method without payload & groups
- `unit/context.spec.js#36-should-call-broker-emit-method-with-opts` Test emit method › should call broker.emit method with opts
- `unit/context.spec.js#37-should-call-broker-broadcast-method-with-object-param` Test broadcast method › should call broker.broadcast method with object param
- `unit/context.spec.js#38-should-call-broker-broadcast-method-with-string-param` Test broadcast method › should call broker.broadcast method with string param
- `unit/context.spec.js#39-should-call-broker-broadcast-method-without-payload-groups` Test broadcast method › should call broker.broadcast method without payload & groups
- `unit/context.spec.js#40-should-call-broker-broadcast-method-without-payload-groups` Test broadcast method › should call broker.broadcast method without payload & groups
- `unit/context.spec.js#41-should-call-tracer-startspan` Test startSpan, finishSpan method › should call tracer.startSpan
- `unit/context.spec.js#42-should-call-startspan-of-current-span` Test startSpan, finishSpan method › should call startSpan of current span
- `unit/context.spec.js#43-should-call-finish-of-current-span` Test startSpan, finishSpan method › should call finish of current span
- `unit/context.spec.js#44-should-not-call-finish-of-current-spanif-is-not-active` Test startSpan, finishSpan method › should not call finish of current spanif is not active
- `unit/context.spec.js#45-should-call-finish-of-current-spanif-is-not-active` Test startSpan, finishSpan method › should call finish of current spanif is not active
- `unit/context.spec.js#46-should-generate-pojo` Test toJSON method › should generate POJO
- `unit/context.spec.js#47-should-generate-pojo-with-id` Test toJSON method › should generate POJO with id

### `unit/cpu-usage.spec.js`

- `unit/cpu-usage.spec.js#01-should-report-cpu-usage` getCpuUsage › should report cpu usage
- `unit/cpu-usage.spec.js#02-should-return-rejected-promise-on-missing-cpu-data` getCpuUsage › should return rejected promise on missing cpu data

### `unit/errors.spec.js`

- `unit/errors.spec.js#01-test-moleculererror` Test Errors › test MoleculerError
- `unit/errors.spec.js#02-test-moleculerretryableerror` Test Errors › test MoleculerRetryableError
- `unit/errors.spec.js#03-test-brokerdisconnectederror` Test Errors › test BrokerDisconnectedError
- `unit/errors.spec.js#04-test-moleculerservererror` Test Errors › test MoleculerServerError
- `unit/errors.spec.js#05-test-moleculerclienterror` Test Errors › test MoleculerClientError
- `unit/errors.spec.js#06-test-servicenotfounderror` Test Errors › test ServiceNotFoundError
- `unit/errors.spec.js#07-test-servicenotfounderror-with-nodeid` Test Errors › test ServiceNotFoundError with nodeID
- `unit/errors.spec.js#08-test-servicenotavailableerror` Test Errors › test ServiceNotAvailableError
- `unit/errors.spec.js#09-test-servicenotavailableerror-with-nodeid` Test Errors › test ServiceNotAvailableError with NodeID
- `unit/errors.spec.js#10-test-requesttimeouterror` Test Errors › test RequestTimeoutError
- `unit/errors.spec.js#11-test-requestskippederror` Test Errors › test RequestSkippedError
- `unit/errors.spec.js#12-test-requestrejectederror` Test Errors › test RequestRejectedError
- `unit/errors.spec.js#13-test-queueisfullerror` Test Errors › test QueueIsFullError
- `unit/errors.spec.js#14-test-validationerror` Test Errors › test ValidationError
- `unit/errors.spec.js#15-test-maxcalllevelerror` Test Errors › test MaxCallLevelError
- `unit/errors.spec.js#16-test-serviceschemaerror` Test Errors › test ServiceSchemaError
- `unit/errors.spec.js#17-test-brokeroptionserror` Test Errors › test BrokerOptionsError
- `unit/errors.spec.js#18-test-gracefulstoptimeouterror` Test Errors › test GracefulStopTimeoutError
- `unit/errors.spec.js#19-test-protocolversionmismatcherror` Test Errors › test ProtocolVersionMismatchError
- `unit/errors.spec.js#20-test-invalidpacketdataerror` Test Errors › test InvalidPacketDataError
- `unit/errors.spec.js#21-should-recreate-moleculererror` Test Errors.recreateError › should recreate MoleculerError
- `unit/errors.spec.js#22-should-recreate-moleculerretryableerror` Test Errors.recreateError › should recreate MoleculerRetryableError
- `unit/errors.spec.js#23-should-recreate-moleculerservererror` Test Errors.recreateError › should recreate MoleculerServerError
- `unit/errors.spec.js#24-should-recreate-moleculerclienterror` Test Errors.recreateError › should recreate MoleculerClientError
- `unit/errors.spec.js#25-should-recreate-validationerror` Test Errors.recreateError › should recreate ValidationError
- `unit/errors.spec.js#26-should-recreate-servicenotfounderror` Test Errors.recreateError › should recreate ServiceNotFoundError
- `unit/errors.spec.js#27-should-recreate-servicenotavailableerror` Test Errors.recreateError › should recreate ServiceNotAvailableError
- `unit/errors.spec.js#28-should-recreate-requesttimeouterror` Test Errors.recreateError › should recreate RequestTimeoutError
- `unit/errors.spec.js#29-should-recreate-requestskippederror` Test Errors.recreateError › should recreate RequestSkippedError
- `unit/errors.spec.js#30-should-recreate-requestrejectederror` Test Errors.recreateError › should recreate RequestRejectedError
- `unit/errors.spec.js#31-should-recreate-queueisfullerror` Test Errors.recreateError › should recreate QueueIsFullError
- `unit/errors.spec.js#32-should-recreate-maxcalllevelerror` Test Errors.recreateError › should recreate MaxCallLevelError
- `unit/errors.spec.js#33-should-recreate-gracefulstoptimeouterror` Test Errors.recreateError › should recreate GracefulStopTimeoutError
- `unit/errors.spec.js#34-should-recreate-protocolversionmismatcherror` Test Errors.recreateError › should recreate ProtocolVersionMismatchError
- `unit/errors.spec.js#35-should-recreate-invalidpacketdataerror` Test Errors.recreateError › should recreate InvalidPacketDataError
- `unit/errors.spec.js#36-should-recreate-serviceschemaerror` Test Errors.recreateError › should recreate ServiceSchemaError
- `unit/errors.spec.js#37-should-recreate-brokeroptionserror` Test Errors.recreateError › should recreate BrokerOptionsError
- `unit/errors.spec.js#38-should-return-null-if-not-known-error` Test Errors.recreateError › should return null if not known error
- `unit/errors.spec.js#39-should-create-an-instance` Test Errors.Regenerator › Initialization › should create an instance
- `unit/errors.spec.js#40-should-initialize-an-instance` Test Errors.Regenerator › Initialization › should initialize an instance
- `unit/errors.spec.js#41-should-call-restorecustomerror-hook` Test Errors.Regenerator › Restore error › should call restoreCustomError hook
- `unit/errors.spec.js#42-should-restore-a-built-in-error` Test Errors.Regenerator › Restore error › should restore a built-in error
- `unit/errors.spec.js#43-should-pick-nodeid-from-payload-sender-when-nodeid-is-absent` Test Errors.Regenerator › Restore error › should pick nodeID from payload.sender when nodeID is absent in a plain error
- `unit/errors.spec.js#44-should-restore-an-unknown-error` Test Errors.Regenerator › Restore error › should restore an unknown error
- `unit/errors.spec.js#45-should-create-a-custom-error` Test Errors.Regenerator › Restore custom error › should create a custom error
- `unit/errors.spec.js#46-should-prefer-a-custom-error-over-a-built-in-one` Test Errors.Regenerator › Restore custom error › should prefer a custom error over a built-in one
- `unit/errors.spec.js#47-should-extract-from-a-built-in-error` Test Errors.Regenerator › Extract plain error › should extract from a built-in error
- `unit/errors.spec.js#48-should-select-nodeid-from-a-broker-when-input-error-doesn-t-` Test Errors.Regenerator › Extract plain error › should select nodeID from a broker when input error doesn't have nodeID
- `unit/errors.spec.js#49-should-resolve-to-a-custom-regenerator-when-option-is-an-ins` Test Errors.resolveRegenerator › should resolve to a custom regenerator when option is an instance of Errors.Regenerator
- `unit/errors.spec.js#50-should-resolve-to-errors-regenerator-when-option-isn-t-an-in` Test Errors.resolveRegenerator › should resolve to Errors.Regenerator when option isn't an instance of Errors.Regenerator
- `unit/errors.spec.js#51-should-resolve-to-errors-regenerator-when-option-is-p` [each] Test Errors.resolveRegenerator › should resolve to Errors.Regenerator when option is '%p'

### `unit/health.spec.js`

- `unit/health.spec.js#01-should-return-health-status` Test health status methods › should return health status

### `unit/internals.spec.js`

- `unit/internals.spec.js#01-should-call-getnodelist` Test health status methods › should call getNodeList
- `unit/internals.spec.js#02-should-call-getservicelist` Test health status methods › should call getServiceList
- `unit/internals.spec.js#03-should-call-getactionlist` Test health status methods › should call getActionList
- `unit/internals.spec.js#04-should-call-geteventlist` Test health status methods › should call getEventList
- `unit/internals.spec.js#05-should-call-gethealthstatus` Test health status methods › should call getHealthStatus
- `unit/internals.spec.js#06-should-return-broker-options` Test health status methods › should return broker.options
- `unit/internals.spec.js#07-should-call-metricsregistry-list` Test health status methods › should call MetricsRegistry.list
- `unit/internals.spec.js#08-should-throw-error-if-metrics-is-disabled` Test health status methods › should throw error if metrics is disabled

### `unit/lock.spec.js`

- `unit/lock.spec.js#01-should-lock` Test lock › should lock
- `unit/lock.spec.js#02-2-locks` Test lock › 2 locks
- `unit/lock.spec.js#03-should-lock-the-concurrency-call` Test lock › should lock the concurrency call

### `unit/logger-factory.spec.js`

- `unit/logger-factory.spec.js#01-test-constructor` Test LoggerFactory › test constructor
- `unit/logger-factory.spec.js#02-should-not-add-appenders` Test LoggerFactory › Test init method › should not add appenders
- `unit/logger-factory.spec.js#03-should-add-default-console-appender` Test LoggerFactory › Test init method › should add default console appender
- `unit/logger-factory.spec.js#04-should-add-default-console-appender` Test LoggerFactory › Test init method › should add default console appender
- `unit/logger-factory.spec.js#05-should-add-an-appender-by-object` Test LoggerFactory › Test init method › should add an appender by object
- `unit/logger-factory.spec.js#06-should-add-an-appender-by-string` Test LoggerFactory › Test init method › should add an appender by string
- `unit/logger-factory.spec.js#07-should-add-multiple-appenders` Test LoggerFactory › Test init method › should add multiple appenders
- `unit/logger-factory.spec.js#08-should-add-multiple-appenders-by-strings` Test LoggerFactory › Test init method › should add multiple appenders by strings
- `unit/logger-factory.spec.js#09-should-add-custom-appender` Test LoggerFactory › Test init method › should add custom Appender
- `unit/logger-factory.spec.js#10-should-add-multiple-appenders` Test LoggerFactory › Test stop method › should add multiple appenders
- `unit/logger-factory.spec.js#11-should-return-a-logger-object` Test LoggerFactory › Test getLogger method › should return a logger object
- `unit/logger-factory.spec.js#12-should-return-the-cached-logger` Test LoggerFactory › Test getLogger method › should return the cached logger
- `unit/logger-factory.spec.js#13-should-not-return-the-cached-logger` Test LoggerFactory › Test getLogger method › should not return the cached logger
- `unit/logger-factory.spec.js#14-should-call-log-handlers-middlewares` Test LoggerFactory › Test getLogger method › should call log handlers middlewares
- `unit/logger-factory.spec.js#15-should-call-log-handlers-middlewares-without-appenders` Test LoggerFactory › Test getLogger method › should call log handlers middlewares without appenders
- `unit/logger-factory.spec.js#16-should-create-a-key-from-bindings` Test LoggerFactory › Test getBindingsKey method › should create a key from bindings

### `unit/middleware.spec.js`

- `unit/middleware.spec.js#01-test-constructor` Test MiddlewareHandler › test constructor
- `unit/middleware.spec.js#02-should-not-add-item` Test MiddlewareHandler › Test add method › should not add item
- `unit/middleware.spec.js#03-should-add-a-middleware` Test MiddlewareHandler › Test add method › should add a middleware
- `unit/middleware.spec.js#04-should-call-function-and-add-middleware` Test MiddlewareHandler › Test add method › should call function and add middleware
- `unit/middleware.spec.js#05-should-add-a-built-in-middleware-by-name` Test MiddlewareHandler › Test add method › should add a built-in middleware by name
- `unit/middleware.spec.js#06-should-throw-error-if-built-in-middleware-is-not-found` Test MiddlewareHandler › Test add method › should throw error if built-in middleware is not found
- `unit/middleware.spec.js#07-should-throw-error-if-middleware-type-is-not-valid` Test MiddlewareHandler › Test add method › should throw error if middleware type is not valid
- `unit/middleware.spec.js#08-should-wrap-local-action` Test MiddlewareHandler › Test wrapper › should wrap local action
- `unit/middleware.spec.js#09-should-wrap-remote-action` Test MiddlewareHandler › Test wrapper › should wrap remote action
- `unit/middleware.spec.js#10-should-wrap-local-event` Test MiddlewareHandler › Test wrapper › should wrap local event
- `unit/middleware.spec.js#11-should-call-sync-handlers` Test MiddlewareHandler › Test calling handlers › should call sync handlers
- `unit/middleware.spec.js#12-should-call-reverted-sync-handlers` Test MiddlewareHandler › Test calling handlers › should call reverted sync handlers
- `unit/middleware.spec.js#13-should-call-async-handlers` Test MiddlewareHandler › Test calling handlers › should call async handlers
- `unit/middleware.spec.js#14-should-call-reverted-async-handlers` Test MiddlewareHandler › Test calling handlers › should call reverted async handlers
- `unit/middleware.spec.js#15-should-wrap-a-method` Test MiddlewareHandler › Test wrapMethod › should wrap a method

### `unit/packets.spec.js`

- `unit/packets.spec.js#01-create-packet-without-type` Test base Packet › create Packet without type
- `unit/packets.spec.js#02-create-packet-with-type-target` Test base Packet › create Packet with type & target
- `unit/packets.spec.js#03-create-packet-with-type-target-payload` Test base Packet › create Packet with type & target & payload

### `unit/service-broker.spec.js`

- `unit/service-broker.spec.js#01-should-set-default-options` Test ServiceBroker constructor › should set default options
- `unit/service-broker.spec.js#02-should-merge-options` Test ServiceBroker constructor › should merge options
- `unit/service-broker.spec.js#03-should-create-transit-if-transporter-into-options` Test ServiceBroker constructor › should create transit if transporter into options
- `unit/service-broker.spec.js#04-should-create-cacher-and-call-init` Test ServiceBroker constructor › should create cacher and call init
- `unit/service-broker.spec.js#05-should-create-errorregenerator-and-call-init` Test ServiceBroker constructor › should create errorRegenerator and call init
- `unit/service-broker.spec.js#06-should-set-serializer-and-call-init` Test ServiceBroker constructor › should set serializer and call init
- `unit/service-broker.spec.js#07-should-set-validator` Test ServiceBroker constructor › should set validator
- `unit/service-broker.spec.js#08-should-not-set-validator` Test ServiceBroker constructor › should not set validator
- `unit/service-broker.spec.js#09-should-disable-balancer-if-transporter-has-no-built-in-balan` Test ServiceBroker constructor › should disable balancer if transporter has no built-in balancer
- `unit/service-broker.spec.js#10-should-not-disable-balancer-if-transporter-has-no-built-in-b` Test ServiceBroker constructor › should not disable balancer if transporter has no built-in balancer
- `unit/service-broker.spec.js#11-should-call-lifecycle-handlers` Test ServiceBroker constructor › should call lifecycle handlers
- `unit/service-broker.spec.js#12-should-load-internal-middlewares` Test ServiceBroker constructor › should load internal middlewares
- `unit/service-broker.spec.js#13-should-not-load-internal-middlewares` Test ServiceBroker constructor › should not load internal middlewares
- `unit/service-broker.spec.js#14-should-load-user-middlewares` Test ServiceBroker constructor › should load user middlewares
- `unit/service-broker.spec.js#15-should-register-internal-middlewares` Test ServiceBroker constructor › should register internal middlewares
- `unit/service-broker.spec.js#16-should-register-moleculer-metrics` Test ServiceBroker constructor › should register moleculer metrics
- `unit/service-broker.spec.js#17-should-preserve-the-context-of-the-call` Test broker.interceptCallMiddleware › should preserve the context of the call
- `unit/service-broker.spec.js#18-should-call-started-of-services-created-whilst-starting-an-i` Test broker.start › without transporter › should call started of services, created whilst starting an initial service
- `unit/service-broker.spec.js#19-should-call-started-of-services` Test broker.start › without transporter › should call started of services
- `unit/service-broker.spec.js#20-should-call-started-of-services-created-whilst-starting-an-i` Test broker.start › with transporter › should call started of services, created whilst starting an initial service
- `unit/service-broker.spec.js#21-should-call-started-of-services` Test broker.start › with transporter › should call started of services
- `unit/service-broker.spec.js#22-should-reject` Test broker.start › if started throw error › should reject
- `unit/service-broker.spec.js#23-should-not-call-others` Test broker.start › if started throw error › should not call others
- `unit/service-broker.spec.js#24-should-call-stopped-of-services` Test broker.stop › without transporter › should call stopped of services
- `unit/service-broker.spec.js#25-should-call-stopped-of-services` Test broker.stop › if stopped return with Promise › should call stopped of services
- `unit/service-broker.spec.js#26-should-call-stopped-of-services` Test broker.stop › if stopped throw error › should call stopped of services
- `unit/service-broker.spec.js#27-should-broadcast-an-error-when-stop` Test broker.stop › Test throw error during service stop › should broadcast an error when stop
- `unit/service-broker.spec.js#28-should-switch-to-repl-mode` Test broker.repl › should switch to repl mode
- `unit/service-broker.spec.js#29-should-switch-to-repl-mode-with-custom-commands` Test broker.repl › should switch to repl mode with custom commands
- `unit/service-broker.spec.js#30-should-switch-to-repl-mode-with-delimiter` Test broker.repl › should switch to repl mode with delimiter
- `unit/service-broker.spec.js#31-should-throw-further-error-if-not-errorhandler` Test broker.errorHandler › should throw further error if not errorHandler
- `unit/service-broker.spec.js#32-should-call-errorhandler-and-not-throw-further` Test broker.errorHandler › should call errorHandler and not throw further
- `unit/service-broker.spec.js#33-should-call-errorhandler-and-throw-further` Test broker.errorHandler › should call errorHandler and throw further
- `unit/service-broker.spec.js#34-should-call-middleware-wrapmethod` Test wrapMethod, callMiddlewareHook & callMiddlewareHookSync methods › should call middleware.wrapMethod
- `unit/service-broker.spec.js#35-should-call-middleware-callhandlers` Test wrapMethod, callMiddlewareHook & callMiddlewareHookSync methods › should call middleware.callHandlers
- `unit/service-broker.spec.js#36-should-call-middleware-callsynchandlers` Test wrapMethod, callMiddlewareHook & callMiddlewareHookSync methods › should call middleware.callSyncHandlers
- `unit/service-broker.spec.js#37-should-call-metrics-isenabled` Test isMetricsEnabled › should call metrics.isEnabled
- `unit/service-broker.spec.js#38-should-call-tracer-isenabled` Test isTracingEnabled › should call tracer.isEnabled
- `unit/service-broker.spec.js#39-should-call-loggerfactory-with-module-name` Test broker.getLogger › should call loggerFactory with module name
- `unit/service-broker.spec.js#40-should-call-loggerfactory-with-props` Test broker.getLogger › should call loggerFactory with props
- `unit/service-broker.spec.js#41-should-log-the-message-to-console-logger` Test broker.fatal › should log the message to console & logger
- `unit/service-broker.spec.js#42-should-log-the-message-error-and-doesn-t-call-exit` Test broker.fatal › should log the message & error and doesn't call exit
- `unit/service-broker.spec.js#43-should-load-5-services` Test loadServices › should load 5 services
- `unit/service-broker.spec.js#44-should-load-1-services` Test loadServices › should load 1 services
- `unit/service-broker.spec.js#45-should-load-0-services` Test loadServices › should load 0 services
- `unit/service-broker.spec.js#46-should-load-selected-services` Test loadServices › should load selected services
- `unit/service-broker.spec.js#47-should-load-service-from-schema` Test broker.loadService › should load service from schema
- `unit/service-broker.spec.js#48-should-call-function-which-returns-service-instance` Test broker.loadService › should call function which returns Service instance
- `unit/service-broker.spec.js#49-should-call-function-which-returns-schema` Test broker.loadService › should call function which returns schema
- `unit/service-broker.spec.js#50-should-load-es6-class` Test broker.loadService › should load ES6 class
- `unit/service-broker.spec.js#51-should-broadcast-error-when-loading-service` Test broker.loadService › should broadcast error when loading service
- `unit/service-broker.spec.js#52-should-load-service-from-schema` Test broker.loadService after broker started › should load service from schema
- `unit/service-broker.spec.js#53-should-call-function-which-returns-service-instance` Test broker.loadService after broker started › should call function which returns Service instance
- `unit/service-broker.spec.js#54-should-call-function-which-returns-schema` Test broker.loadService after broker started › should call function which returns schema
- `unit/service-broker.spec.js#55-should-load-es6-class` Test broker.loadService after broker started › should load ES6 class
- `unit/service-broker.spec.js#56-should-load-math-service` Test broker.createService › should load math service
- `unit/service-broker.spec.js#57-should-can-t-call-mergeschema-if-not-give-schema-mods-param` Test broker.createService › should can't call mergeSchema if not give schema mods param
- `unit/service-broker.spec.js#58-should-load-es6-class-service` Test broker.createService › should load es6 class service
- `unit/service-broker.spec.js#59-should-broadcast-an-error-when-restarting` Test broker.__restartService › should broadcast an error when restarting
- `unit/service-broker.spec.js#60-should-add-service-to-local-services-list` Test broker.addLocalService › should add service to local services list
- `unit/service-broker.spec.js#61-should-call-registry-registerlocalservice` Test broker.registerLocalService › should call registry.registerLocalService
- `unit/service-broker.spec.js#62-should-destroy-service` Test broker.destroyService › For not versioned services › should destroy service
- `unit/service-broker.spec.js#63-should-find-service-by-name` Test broker.destroyService › For not versioned services › should find service by name
- `unit/service-broker.spec.js#64-should-broadcast-error-while-destroying-service` Test broker.destroyService › For not versioned services › should broadcast error while destroying service
- `unit/service-broker.spec.js#65-should-destroy-service-by-providing-service-instance` Test broker.destroyService › For versioned services › should destroy service by providing service instance
- `unit/service-broker.spec.js#66-should-destroy-service-by-providing-full-service-name` Test broker.destroyService › For versioned services › should destroy service by providing full service name
- `unit/service-broker.spec.js#67-should-not-find-service-by-string-name` Test broker.destroyService › For versioned services › should NOT find service by string name
- `unit/service-broker.spec.js#68-should-not-find-service-by-object-with-name` Test broker.destroyService › For versioned services › should NOT find service by object with name
- `unit/service-broker.spec.js#69-should-not-find-service-by-object-with-name` Test broker.destroyService › For versioned services › should NOT find service by object with name
- `unit/service-broker.spec.js#70-should-call-broadcastlocal-without-transit-sendnodeinfo-beca` Test broker.servicesChanged › should call broadcastLocal without transit.sendNodeInfo because remote changes
- `unit/service-broker.spec.js#71-should-call-broadcastlocal-transit-sendnodeinfo` Test broker.servicesChanged › should call broadcastLocal & transit.sendNodeInfo
- `unit/service-broker.spec.js#72-should-not-call-transit-sendnodeinfo-if-broker-is-stopping` Test broker.servicesChanged › should not call transit.sendNodeInfo if broker is stopping
- `unit/service-broker.spec.js#73-should-register-internal-action` Test broker.registerInternalServices › should register internal action
- `unit/service-broker.spec.js#74-should-register-internal-action-with-mixins` Test broker.registerInternalServices › should register internal action with mixins
- `unit/service-broker.spec.js#75-should-find-the-service-by-name` Test broker.getLocalService › without version › should find the service by name
- `unit/service-broker.spec.js#76-should-not-find-the-service-by-name` Test broker.getLocalService › with version › should not find the service by name
- `unit/service-broker.spec.js#77-should-find-the-service-by-full-name` Test broker.getLocalService › with version › should find the service by full name
- `unit/service-broker.spec.js#78-should-find-the-service-by-obj` Test broker.getLocalService › with version › should find the service by obj
- `unit/service-broker.spec.js#79-should-wait-service` Test broker.waitForServices › should wait service
- `unit/service-broker.spec.js#80-should-wait-for-service-when-service-is-passed-as-an-array-o` Test broker.waitForServices › should wait for service when service is passed as an array of string
- `unit/service-broker.spec.js#81-should-wait-for-service-when-service-is-passed-as-an-array-o` Test broker.waitForServices › should wait for service when service is passed as an array of object
- `unit/service-broker.spec.js#82-should-wait-for-service-when-service-is-passed-as-an-object` Test broker.waitForServices › should wait for service when service is passed as an object
- `unit/service-broker.spec.js#83-should-wait-for-service-when-service-is-passed-as-an-array-o` Test broker.waitForServices › should wait for service when service is passed as an array of object with version
- `unit/service-broker.spec.js#84-should-wait-for-service-when-service-is-passed-as-an-array-o` Test broker.waitForServices › should wait for service when service is passed as an array of object with version and unrelated property
- `unit/service-broker.spec.js#85-should-wait-for-service-when-service-is-passed-as-a-versione` Test broker.waitForServices › should wait for service when service is passed as a versioned string
- `unit/service-broker.spec.js#86-should-wait-for-service-when-service-is-passed-as-an-array-o` Test broker.waitForServices › should wait for service when service is passed as an array of versioned strings
- `unit/service-broker.spec.js#87-should-wait-for-a-single-service-when-passed-multi-version-s` Test broker.waitForServices › should wait for a single service when passed multi-version service
- `unit/service-broker.spec.js#88-should-skip-duplicated-services` Test broker.waitForServices › should skip duplicated services
- `unit/service-broker.spec.js#89-should-not-wait-for-service-when-service-is-passed-as-an-arr` Test broker.waitForServices › should not wait for service when service is passed as an array of object without name
- `unit/service-broker.spec.js#90-should-not-wait-for-service-when-passed-an-empty-array` Test broker.waitForServices › should not wait for service when passed an empty array
- `unit/service-broker.spec.js#91-should-reject-if-timed-out` Test broker.waitForServices › should reject if timed out
- `unit/service-broker.spec.js#92-should-call-waitforservices-with-dependencyinterval-from-set` Test waitForServices using dependencyInterval & dependencyTimeout from options › should call waitForServices with dependencyInterval from settings
- `unit/service-broker.spec.js#93-should-throw-after-dependencytimeout-is-exceeded-if-dependen` Test waitForServices using dependencyInterval & dependencyTimeout from options › should throw after dependencyTimeout is exceeded if dependencies still unavailable
- `unit/service-broker.spec.js#94-should-start-fast-despite-multiple-levels-of-dependencies` Test waitForServices using dependencyInterval & dependencyTimeout from options › should start fast despite multiple levels of dependencies
- `unit/service-broker.spec.js#95-should-return-actionname-if-it-is-not-string` Test broker.findNextActionEndpoint › should return actionName if it is not String
- `unit/service-broker.spec.js#96-should-reject-if-no-action` Test broker.findNextActionEndpoint › should reject if no action
- `unit/service-broker.spec.js#97-should-reject-if-no-handler` Test broker.findNextActionEndpoint › should reject if no handler
- `unit/service-broker.spec.js#98-should-reject-if-no-action-on-node` Test broker.findNextActionEndpoint › should reject if no action on node
- `unit/service-broker.spec.js#99-should-find-the-endpoint-with-nodeid` Test broker.findNextActionEndpoint › should find the endpoint with nodeID
- `unit/service-broker.spec.js#100-should-find-the-endpoint` Test broker.findNextActionEndpoint › should find the endpoint
- `unit/service-broker.spec.js#101-should-default-params-on-context-to-empty-object-if-undefine` Test broker.call › should default params on context to empty object if undefined
- `unit/service-broker.spec.js#102-should-set-params-on-context-to-passed-in-value` Test broker.call › should set params on context to passed in value
- `unit/service-broker.spec.js#103-should-set-params-on-context-to-null-if-passed-in-value-is-n` Test broker.call › should set params on context to null if passed in value is null
- `unit/service-broker.spec.js#104-should-create-new-context-call-handler` Test broker.call › should create new Context & call handler
- `unit/service-broker.spec.js#105-should-create-new-context-call-handler-if-remote-endpoint` Test broker.call › should create new Context & call handler if remote endpoint
- `unit/service-broker.spec.js#106-should-call-action-handler-with-a-reused-context` Test broker.call › should call action handler with a reused Context
- `unit/service-broker.spec.js#107-should-call-remotehandler-if-actionname-is-an-endpoint` Test broker.callWithoutBalancer › should call remoteHandler if actionName is an endpoint
- `unit/service-broker.spec.js#108-should-reject-if-no-action` Test broker.callWithoutBalancer › should reject if no action
- `unit/service-broker.spec.js#109-should-reject-if-no-endpoint` Test broker.callWithoutBalancer › should reject if no endpoint
- `unit/service-broker.spec.js#110-should-call-remotecall-with-new-context-without-params` Test broker.callWithoutBalancer › should call _remoteCall with new Context without params
- `unit/service-broker.spec.js#111-should-call-remotecall-with-new-context-with-params` Test broker.callWithoutBalancer › should call _remoteCall with new Context with params
- `unit/service-broker.spec.js#112-should-call-remotecall-with-specified-nodeid` Test broker.callWithoutBalancer › should call _remoteCall with specified nodeID
- `unit/service-broker.spec.js#113-should-reject-if-no-endpoint-on-specified-node` Test broker.callWithoutBalancer › should reject if no endpoint on specified node
- `unit/service-broker.spec.js#114-should-call-remotecall-with-new-context-with-requestid-meta` Test broker.callWithoutBalancer › should call _remoteCall with new Context with requestID & meta
- `unit/service-broker.spec.js#115-should-call-remotecall-with-a-sub-context` Test broker.callWithoutBalancer › should call _remoteCall with a sub Context
- `unit/service-broker.spec.js#116-should-call-remotecall-with-a-reused-context` Test broker.callWithoutBalancer › should call _remoteCall with a reused Context
- `unit/service-broker.spec.js#117-should-call-getactionendpoints` Test broker._getLocalActionEndpoint › should call getActionEndpoints
- `unit/service-broker.spec.js#118-should-throw-servicenotfounderror-if-there-is-no-endpoint-li` Test broker._getLocalActionEndpoint › should throw ServiceNotFoundError if there is no endpoint list
- `unit/service-broker.spec.js#119-should-throw-servicenotfounderror-if-there-is-no-local-endpo` Test broker._getLocalActionEndpoint › should throw ServiceNotFoundError if there is no local endpoint
- `unit/service-broker.spec.js#120-should-throw-servicenotavailableerror-if-there-is-no-next-en` Test broker._getLocalActionEndpoint › should throw ServiceNotAvailableError if there is no next endpoint
- `unit/service-broker.spec.js#121-should-call-both-action-return-an-array` Test broker.mcall › should call both action & return an array
- `unit/service-broker.spec.js#122-should-call-both-action-return-an-object` Test broker.mcall › should call both action & return an object
- `unit/service-broker.spec.js#123-should-throw-error` Test broker.mcall › should throw error
- `unit/service-broker.spec.js#124-should-call-both-action-return-an-array-with-settled` Test broker.mcall › should call both action & return an array with settled
- `unit/service-broker.spec.js#125-should-call-the-local-handler` Test broker.emit › should call the local handler
- `unit/service-broker.spec.js#126-should-call-the-localbus-emit-if-it-starts-with` Test broker.emit › should call the localBus.emit if it starts with '$'
- `unit/service-broker.spec.js#127-should-call-getbalancedendpoints-with-object-payload` Test broker.emit › should call getBalancedEndpoints with object payload
- `unit/service-broker.spec.js#128-should-call-getbalancedendpoints-with-a-group` Test broker.emit › should call getBalancedEndpoints with a group
- `unit/service-broker.spec.js#129-should-call-getbalancedendpoints-with-multiple-groups` Test broker.emit › should call getBalancedEndpoints with multiple groups
- `unit/service-broker.spec.js#130-should-call-getbalancedendpoints-with-opts` Test broker.emit › should call getBalancedEndpoints with opts
- `unit/service-broker.spec.js#131-should-call-sendevent-with-ctx` Test broker.emit with transporter › should call sendEvent with ctx
- `unit/service-broker.spec.js#132-should-call-sendevent-if-no-registry-balancing` Test broker.emit with transporter › should call sendEvent if no registry balancing
- `unit/service-broker.spec.js#133-should-call-sendevent-if-no-registry-balancing-with-groups` Test broker.emit with transporter › should call sendEvent if no registry balancing with groups
- `unit/service-broker.spec.js#134-should-call-sendevent-if-it-is-an-internal-event` Test broker.emit with transporter › should call sendEvent if it is an internal event
- `unit/service-broker.spec.js#135-should-call-sendevent-broadcastlocal-without-payload` Test broker broadcast › should call sendEvent & broadcastLocal without payload
- `unit/service-broker.spec.js#136-should-call-sendevent-broadcastlocal-with-object-payload` Test broker broadcast › should call sendEvent & broadcastLocal with object payload
- `unit/service-broker.spec.js#137-should-call-sendevent-broadcastlocal-with-groups` Test broker broadcast › should call sendEvent & broadcastLocal with groups
- `unit/service-broker.spec.js#138-should-call-sendevent-if-internal-event` Test broker broadcast › should call sendEvent if internal event
- `unit/service-broker.spec.js#139-should-call-sendevent-without-nodeid-if-no-registry-balancin` Test broker broadcast › should call sendEvent without nodeID if no registry balancing
- `unit/service-broker.spec.js#140-should-call-emitlocalservices-without-payload` Test broker broadcastLocal › should call emitLocalServices without payload
- `unit/service-broker.spec.js#141-should-call-emitlocalservices-with-object-payload` Test broker broadcastLocal › should call emitLocalServices with object payload
- `unit/service-broker.spec.js#142-should-call-emitlocalservices-with-object-payload` Test broker broadcastLocal › should call emitLocalServices with object payload
- `unit/service-broker.spec.js#143-should-ping-one-node` Test broker ping › should ping one node
- `unit/service-broker.spec.js#144-should-ping-one-node-with-timeout` Test broker ping › should ping one node with timeout
- `unit/service-broker.spec.js#145-should-ping-multiple-node` Test broker ping › should ping multiple node
- `unit/service-broker.spec.js#146-should-ping-multiple-node-with-timeout` Test broker ping › should ping multiple node with timeout
- `unit/service-broker.spec.js#147-should-ping-all-available-nodes-except-local` Test broker ping › should ping all available nodes (except local)
- `unit/service-broker.spec.js#148-should-call-h-gethealthstatus` Test broker getHealthStatus › should call H.getHealthStatus
- `unit/service-broker.spec.js#149-should-call-the-original-generatetoken` Test broker generateUid › should call the original generateToken
- `unit/service-broker.spec.js#150-should-call-the-original-generatetoken` Test broker generateUid › should call the original generateToken
- `unit/service-broker.spec.js#151-should-call-registry-getlocalnodeinfo` Test registry links › should call registry.getLocalNodeInfo
- `unit/service-broker.spec.js#152-should-call-registry-getgroups` Test registry links › should call registry.getGroups
- `unit/service-broker.spec.js#153-should-call-registry-getallendpoints` Test registry links › should call registry.getAllEndpoints
- `unit/service-broker.spec.js#154-should-call-registry-getallendpoints` Test registry links › should call registry.getAllEndpoints
- `unit/service-broker.spec.js#155-should-call-registry-events-emitlocalservices` Test registry links › should call registry.events.emitLocalServices

### `unit/service.spec.js`

- `unit/service.spec.js#01-should-throw-error-if-missing-servicebroker-instance` Test Service class › Test constructor › should throw error if missing serviceBroker instance
- `unit/service.spec.js#02-should-set-broker-to-local-variable` Test Service class › Test constructor › should set broker to local variable
- `unit/service.spec.js#03-should-call-the-parseserviceschema` Test Service class › Test constructor › should call the parseServiceSchema
- `unit/service.spec.js#04-should-throw-error-if-missing-schema` Test Service class › Test parseServiceSchema › should throw error if missing schema
- `unit/service.spec.js#05-should-throw-error-if-name-is-empty` Test Service class › Test parseServiceSchema › should throw error if name is empty
- `unit/service.spec.js#06-should-set-common-local-variables` Test Service class › Test parseServiceSchema › should set common local variables
- `unit/service.spec.js#07-should-set-common-local-variables-with-version` Test Service class › Test parseServiceSchema › should set common local variables with version
- `unit/service.spec.js#08-should-set-common-local-variables-with-version-noversionpref` Test Service class › Test parseServiceSchema › should set common local variables with version & noVersionPrefix
- `unit/service.spec.js#09-should-throw-error-if-method-name-is-now-allowed` Test Service class › Test parseServiceSchema › should throw error if method name is now allowed
- `unit/service.spec.js#10-should-set-methods-and-bind-the-service-instance` Test Service class › Test parseServiceSchema › should set methods and bind the service instance
- `unit/service.spec.js#11-should-register-actions` Test Service class › Test parseServiceSchema › should register actions
- `unit/service.spec.js#12-should-call-the-handler-via-this-actions-xy` Test Service class › Test parseServiceSchema › should call the handler via this.actions.xy
- `unit/service.spec.js#13-should-register-events` Test Service class › Test parseServiceSchema › should register events
- `unit/service.spec.js#14-should-call-the-handler-via-this-events-xy` Test Service class › Test parseServiceSchema › should call the handler via this.events.xy
- `unit/service.spec.js#15-should-call-service-single-merged-hook` Test Service class › Test parseServiceSchema › should call service single 'merged' hook
- `unit/service.spec.js#16-should-call-service-multi-merged-hook` Test Service class › Test parseServiceSchema › should call service multi 'merged' hook
- `unit/service.spec.js#17-should-skip-the-properties-by-securesettings` Test Service class › Test _getPublicSettings › should skip the properties by $secureSettings
- `unit/service.spec.js#18-should-keep-all-properties-without-securesettings` Test Service class › Test _getPublicSettings › should keep all properties without $secureSettings
- `unit/service.spec.js#19-should-call-broker-methods` Test Service class › Test _init › should call broker methods
- `unit/service.spec.js#20-should-call-service-single-created-hook` Test Service class › Test _init › should call service single 'created' hook
- `unit/service.spec.js#21-should-call-service-multi-created-hook` Test Service class › Test _init › should call service multi 'created' hook
- `unit/service.spec.js#22-should-call-broker-methods` Test Service class › Test _start › should call broker methods
- `unit/service.spec.js#23-should-call-waitforservices-if-dependencies-are-defined` Test Service class › Test _start › should call waitForServices if dependencies are defined
- `unit/service.spec.js#24-should-call-waitforservices-if-dependencies-are-defined-depe` Test Service class › Test _start › should call waitForServices if dependencies are defined & $dependencyTimeout
- `unit/service.spec.js#25-should-call-waitforservices-if-dependencies-are-defined-depe` Test Service class › Test _start › should call waitForServices if dependencies are defined & $dependencyInterval
- `unit/service.spec.js#26-should-call-single-started-lifecycle-event-handler` Test Service class › Test _start › should call single started lifecycle event handler
- `unit/service.spec.js#27-should-call-multiple-started-lifecycle-event-handler` Test Service class › Test _start › should call multiple started lifecycle event handler
- `unit/service.spec.js#28-should-call-broker-methods` Test Service class › Test _stop › should call broker methods
- `unit/service.spec.js#29-should-call-single-stopped-lifecycle-event-handler` Test Service class › Test _stop › should call single stopped lifecycle event handler
- `unit/service.spec.js#30-should-call-multiple-stopped-lifecycle-event-handler` Test Service class › Test _stop › should call multiple stopped lifecycle event handler
- `unit/service.spec.js#31-should-throw-error-if-method-schema-is-invalid` Test Service class › Test _createMethod › should throw error if method schema is invalid
- `unit/service.spec.js#32-should-throw-error-if-action-handler-is-not-defined` Test Service class › Test _createMethod › should throw error if action handler is not defined
- `unit/service.spec.js#33-should-create-action-definition-from-a-shorthand-handler` Test Service class › Test _createMethod › should create action definition from a shorthand handler
- `unit/service.spec.js#34-should-create-action-definition-from-a-schema` Test Service class › Test _createMethod › should create action definition from a schema
- `unit/service.spec.js#35-should-throw-error-if-action-schema-is-invalid` Test Service class › Test _createAction › should throw error if action schema is invalid
- `unit/service.spec.js#36-should-throw-error-if-action-handler-is-not-defined` Test Service class › Test _createAction › should throw error if action handler is not defined
- `unit/service.spec.js#37-should-create-action-definition-from-a-shorthand-handler` Test Service class › Test _createAction › should create action definition from a shorthand handler
- `unit/service.spec.js#38-should-create-action-definition-with-cache` Test Service class › Test _createAction › should create action definition with cache
- `unit/service.spec.js#39-should-create-action-definition-without-prefixes` Test Service class › Test _createAction › should create action definition without prefixes
- `unit/service.spec.js#40-should-set-cache-true-if-cache-is-defined-in-service-setting` Test Service class › Test _createAction › should set cache: true if $cache is defined in service settings
- `unit/service.spec.js#41-should-set-cache-true-if-cache-is-defined-in-service-setting` Test Service class › Test _createAction › should set cache: true if $cache is defined in service settings
- `unit/service.spec.js#42-should-not-overwrite-cache-value-if-defined-in-action-schema` Test Service class › Test _createAction › should not overwrite cache value if defined in action schema
- `unit/service.spec.js#43-should-not-overwrite-cache-value-if-defined-in-action-schema` Test Service class › Test _createAction › should not overwrite cache value if defined in action schema
- `unit/service.spec.js#44-should-throw-error-if-event-schema-is-invalid` Test Service class › Test _createEvent › should throw error if event schema is invalid
- `unit/service.spec.js#45-should-throw-error-if-event-handler-is-not-defined` Test Service class › Test _createEvent › should throw error if event handler is not defined
- `unit/service.spec.js#46-should-create-event-definition-from-a-shorthand-handler` Test Service class › Test _createEvent › should create event definition from a shorthand handler
- `unit/service.spec.js#47-should-create-event-definition-from-event-schema` Test Service class › Test _createEvent › should create event definition from event schema
- `unit/service.spec.js#48-should-create-event-definition-with-multiple-handlers` Test Service class › Test _createEvent › should create event definition with multiple handlers
- `unit/service.spec.js#49-should-call-handlers` Test Service class › Test _createEvent › should call handlers
- `unit/service.spec.js#50-should-call-handler-with-multiple-times` Test Service class › Test _createEvent › should call handler with multiple times
- `unit/service.spec.js#51-should-call-the-event-handler` Test Service class › Test emitLocalEventHandler › should call the event handler
- `unit/service.spec.js#52-should-call-the-event-handler-with-opts` Test Service class › Test emitLocalEventHandler › should call the event handler with opts
- `unit/service.spec.js#53-should-throw-error-if-event-is-not-exist` Test Service class › Test emitLocalEventHandler › should throw error if event is not exist
- `unit/service.spec.js#54-should-call-broker-waitforservices` Test Service class › Test waitForServices › should call broker.waitForServices
- `unit/service.spec.js#55-should-return-the-schema-if-no-mixins-defined` Test Service class › Test applyMixins › should return the schema if no mixins defined
- `unit/service.spec.js#56-should-call-mergeschema-once` Test Service class › Test applyMixins › should call mergeSchema once
- `unit/service.spec.js#57-should-call-mergeschema-twice` Test Service class › Test applyMixins › should call mergeSchema twice
- `unit/service.spec.js#58-should-call-mergeschema-for-multi-level-mixins` Test Service class › Test applyMixins › should call mergeSchema for multi-level mixins
- `unit/service.spec.js#59-should-not-throw-if-input-null-undefined` Test Service class › Test mergeSchemas › should not throw if input null/undefined
- `unit/service.spec.js#60-should-call-merge-methods` Test Service class › Test mergeSchemas › should call merge methods
- `unit/service.spec.js#61-should-call-custom-merge-method` Test Service class › Test mergeSchemas › should call custom merge method
- `unit/service.spec.js#62-should-not-overwrite-the-name-version` Test Service class › Test mergeSchemas › should not overwrite the name & version
- `unit/service.spec.js#63-should-overwrite-the-name-version` Test Service class › Test mergeSchemas › should overwrite the name & version
- `unit/service.spec.js#64-should-merge-values` Test Service class › Test mergeSchemaSettings › should merge values
- `unit/service.spec.js#65-should-merge-values-with-securesettings` Test Service class › Test mergeSchemaSettings › should merge values with $secureSettings
- `unit/service.spec.js#66-should-merge-values-with-securesettings-no-target-settings` Test Service class › Test mergeSchemaSettings › should merge values with $secureSettings (no target settings)
- `unit/service.spec.js#67-should-merge-values-with-securesettings-no-src-settings` Test Service class › Test mergeSchemaSettings › should merge values with $secureSettings (no src settings)
- `unit/service.spec.js#68-should-merge-values` Test Service class › Test mergeSchemaMetadata › should merge values
- `unit/service.spec.js#69-should-merge-values` Test Service class › Test mergeSchemaUniqArray › should merge values
- `unit/service.spec.js#70-should-merge-objects` Test Service class › Test mergeSchemaUniqArray › should merge objects
- `unit/service.spec.js#71-should-merge-values` Test Service class › Test mergeSchemaDependencies › should merge values
- `unit/service.spec.js#72-should-merge-values` Test Service class › Test mergeSchemaHooks › should merge values
- `unit/service.spec.js#73-should-merge-actions` Test Service class › Test mergeSchemaActions › should merge actions
- `unit/service.spec.js#74-should-merge-actions-with-hooks` Test Service class › Test mergeSchemaActions › should merge actions with hooks
- `unit/service.spec.js#75-should-merge-values` Test Service class › Test mergeSchemaMethods › should merge values
- `unit/service.spec.js#76-should-merge-actions` Test Service class › Test mergeSchemaEvents › should merge actions
- `unit/service.spec.js#77-should-merge-values` Test Service class › Test mergeSchemaLifecycleHandlers › should merge values
- `unit/service.spec.js#78-should-merge-values` Test Service class › Test mergeSchemaUnknown › should merge values
- `unit/service.spec.js#79-should-create-version-service-names` Test Service class › Test static getVersionedFullName › should create version service names

### `unit/transit.spec.js`

- `unit/transit.spec.js#01-create-instance` Test Transporter constructor › create instance
- `unit/transit.spec.js#02-create-instance-with-options` Test Transporter constructor › create instance with options
- `unit/transit.spec.js#03-should-call-transporter-init` Test Transporter constructor › should call transporter.init
- `unit/transit.spec.js#04-should-call-transporter-connect` Test Transit.connect › should call transporter connect
- `unit/transit.spec.js#05-should-call-makesubscriptions-discovernodes` Test Transit.afterConnect › should call makeSubscriptions & discoverNodes
- `unit/transit.spec.js#06-should-call-sendnodeinfo-discovernodes-if-was-reconnected` Test Transit.afterConnect › should call sendNodeInfo & discoverNodes if was reconnected
- `unit/transit.spec.js#07-should-call-transporter-disconnect-localnodedisconnected` Test Transit.disconnect › should call transporter disconnect & localNodeDisconnected
- `unit/transit.spec.js#08-should-call-publish-with-correct-params` Test Transit.sendDisconnectPacket › should call publish with correct params
- `unit/transit.spec.js#09-should-call-makesubscriptions-of-transporter-with-all-topics` Test Transit.makeSubscriptions › should call makeSubscriptions of transporter with all topics
- `unit/transit.spec.js#10-should-broadcast-error-if-msg-not-valid` Test Transit.messageHandler › should broadcast Error if msg not valid
- `unit/transit.spec.js#11-should-broadcast-error-if-no-version` Test Transit.messageHandler › should broadcast Error if no version
- `unit/transit.spec.js#12-should-broadcast-error-if-version-mismatch` Test Transit.messageHandler › should broadcast Error if version mismatch
- `unit/transit.spec.js#13-should-not-throw-error-if-version-mismatch-disableversionche` Test Transit.messageHandler › should not throw Error if version mismatch & disableVersionCheck is true
- `unit/transit.spec.js#14-should-call-broker-fatal-if-nodeid-is-same-but-instanceid-is` Test Transit.messageHandler › should call broker.fatal if nodeID is same but instanceID is different
- `unit/transit.spec.js#15-should-skip-own-packets` Test Transit.messageHandler › should skip own packets
- `unit/transit.spec.js#16-should-call-requesthandler-if-topic-is-req` Test Transit.messageHandler › should call requestHandler if topic is 'REQ'
- `unit/transit.spec.js#17-should-call-requesthandler-if-topic-is-req-sender-is-itself` Test Transit.messageHandler › should call requestHandler if topic is 'REQ' && sender is itself
- `unit/transit.spec.js#18-should-call-responsehandler-if-topic-is-res` Test Transit.messageHandler › should call responseHandler if topic is 'RES'
- `unit/transit.spec.js#19-should-call-responsehandler-if-topic-is-res-sender-is-itself` Test Transit.messageHandler › should call responseHandler if topic is 'RES' && sender is itself
- `unit/transit.spec.js#20-should-call-eventhandler-if-topic-is-event` Test Transit.messageHandler › should call eventHandler if topic is 'EVENT'
- `unit/transit.spec.js#21-should-call-eventhandler-if-topic-is-event-sender-is-itself` Test Transit.messageHandler › should call eventHandler if topic is 'EVENT' && sender is itself
- `unit/transit.spec.js#22-should-call-sendnodeinfo-if-topic-is-discover` Test Transit.messageHandler › should call sendNodeInfo if topic is 'DISCOVER'
- `unit/transit.spec.js#23-should-call-broker-registry-nodes-processnodeinfo-if-topic-i` Test Transit.messageHandler › should call broker.registry.nodes.processNodeInfo if topic is 'INFO'
- `unit/transit.spec.js#24-should-call-broker-registry-disconnected-if-topic-is-disconn` Test Transit.messageHandler › should call broker.registry.disconnected if topic is 'DISCONNECT'
- `unit/transit.spec.js#25-should-call-broker-registry-nodeheartbeat-if-topic-is-heartb` Test Transit.messageHandler › should call broker.registry.nodeHeartbeat if topic is 'HEARTBEAT'
- `unit/transit.spec.js#26-should-call-broker-registry-nodes-heartbeat-if-topic-is-ping` Test Transit.messageHandler › should call broker.registry.nodes.heartbeat if topic is 'PING'
- `unit/transit.spec.js#27-should-call-broker-registry-nodes-heartbeat-if-topic-is-pong` Test Transit.messageHandler › should call broker.registry.nodes.heartbeat if topic is 'PONG'
- `unit/transit.spec.js#28-should-skip-processing-if-sender-is-itself` Test Transit.messageHandler › should skip processing if sender is itself
- `unit/transit.spec.js#29-should-create-packet` Test Transit.eventHandler › should create packet
- `unit/transit.spec.js#30-should-not-create-packet-if-broker-is-stopping` Test Transit.eventHandler › should NOT create packet if broker is stopping
- `unit/transit.spec.js#31-should-not-call-sendresponse-if-stream-chunk-is-received` Test Transit.requestHandler › should not call sendResponse if stream chunk is received
- `unit/transit.spec.js#32-should-call-sendresponse-with-data` Test Transit.requestHandler › should call sendResponse with data
- `unit/transit.spec.js#33-should-call-sendresponse-with-correct-tracing-property` Test Transit.requestHandler › should call sendResponse with correct tracing property
- `unit/transit.spec.js#34-should-call-sendresponse-with-error` Test Transit.requestHandler › should call sendResponse with error
- `unit/transit.spec.js#35-should-not-send-back-response-if-broker-is-stopping` Test Transit.requestHandler › should not send back response if broker is stopping
- `unit/transit.spec.js#36-should-return-false` Test Transit._handleIncomingRequestStream › Test with non-stream data › should return false
- `unit/transit.spec.js#37-should-return-false` Test Transit._handleIncomingRequestStream › Test with non-stream data › should return false
- `unit/transit.spec.js#38-should-return-false` Test Transit._handleIncomingRequestStream › Test with non-stream data › should return false
- `unit/transit.spec.js#39-should-create-new-stream` Test Transit._handleIncomingRequestStream › Test with sequential chunks › should create new stream
- `unit/transit.spec.js#40-should-add-chunks` Test Transit._handleIncomingRequestStream › Test with sequential chunks › should add chunks
- `unit/transit.spec.js#41-should-close-the-stream` Test Transit._handleIncomingRequestStream › Test with sequential chunks › should close the stream
- `unit/transit.spec.js#42-should-create-new-stream` Test Transit._handleIncomingRequestStream › Test with sequential chunks & error › should create new stream
- `unit/transit.spec.js#43-should-add-chunks` Test Transit._handleIncomingRequestStream › Test with sequential chunks & error › should add chunks
- `unit/transit.spec.js#44-should-got-error` Test Transit._handleIncomingRequestStream › Test with sequential chunks & error › should got error
- `unit/transit.spec.js#45-should-create-new-stream` Test Transit._handleIncomingRequestStream › Test with random order inside chunks › should create new stream
- `unit/transit.spec.js#46-should-reorder-chunks` Test Transit._handleIncomingRequestStream › Test with random order inside chunks › should reorder chunks
- `unit/transit.spec.js#47-should-create-new-stream` Test Transit._handleIncomingRequestStream › Test with reverse order inside chunks › should create new stream
- `unit/transit.spec.js#48-should-reorder-chunks` Test Transit._handleIncomingRequestStream › Test with reverse order inside chunks › should reorder chunks
- `unit/transit.spec.js#49-should-create-new-stream` Test Transit._handleIncomingRequestStream › Test with wrong first & last chunks orders › should create new stream
- `unit/transit.spec.js#50-should-reorder-chunks` Test Transit._handleIncomingRequestStream › Test with wrong first & last chunks orders › should reorder chunks
- `unit/transit.spec.js#51-should-call-errorregenerator-restore-method` Test Transit._createErrFromPayload › should call errorRegenerator.restore method
- `unit/transit.spec.js#52-should-not-call-resolve-or-reject-if-pending-req-is-not-exis` Test Transit.responseHandler › should not call resolve or reject if pending req is not exists
- `unit/transit.spec.js#53-should-call-resolve-with-data` Test Transit.responseHandler › should call resolve with data
- `unit/transit.spec.js#54-should-call-reject-with-error` Test Transit.responseHandler › should call reject with error
- `unit/transit.spec.js#55-should-call-reject-with-custom-error` Test Transit.responseHandler › should call reject with custom error
- `unit/transit.spec.js#56-should-not-call-resolve-if-stream-chunk-is-received` Test Transit.responseHandler › should not call resolve if stream chunk is received
- `unit/transit.spec.js#57-should-return-false` Test Transit._handleIncomingResponseStream › Test with non-stream data › should return false
- `unit/transit.spec.js#58-should-return-false` Test Transit._handleIncomingResponseStream › Test with non-stream data › should return false
- `unit/transit.spec.js#59-should-return-false` Test Transit._handleIncomingResponseStream › Test with non-stream data › should return false
- `unit/transit.spec.js#60-should-create-new-stream` Test Transit._handleIncomingResponseStream › Test with sequential chunks › should create new stream
- `unit/transit.spec.js#61-should-add-chunks` Test Transit._handleIncomingResponseStream › Test with sequential chunks › should add chunks
- `unit/transit.spec.js#62-should-close-the-stream` Test Transit._handleIncomingResponseStream › Test with sequential chunks › should close the stream
- `unit/transit.spec.js#63-should-create-new-stream` Test Transit._handleIncomingResponseStream › Test with sequential chunks & error › should create new stream
- `unit/transit.spec.js#64-should-add-chunks` Test Transit._handleIncomingResponseStream › Test with sequential chunks & error › should add chunks
- `unit/transit.spec.js#65-should-got-error` Test Transit._handleIncomingResponseStream › Test with sequential chunks & error › should got error
- `unit/transit.spec.js#66-should-create-new-stream` Test Transit._handleIncomingResponseStream › Test with random order inside chunks › should create new stream
- `unit/transit.spec.js#67-should-reorder-chunks` Test Transit._handleIncomingResponseStream › Test with random order inside chunks › should reorder chunks
- `unit/transit.spec.js#68-should-create-new-stream` Test Transit._handleIncomingResponseStream › Test with reverse order inside chunks › should create new stream
- `unit/transit.spec.js#69-should-reorder-chunks` Test Transit._handleIncomingResponseStream › Test with reverse order inside chunks › should reorder chunks
- `unit/transit.spec.js#70-should-create-new-stream` Test Transit._handleIncomingResponseStream › Test with wrong first & last chunks orders › should create new stream
- `unit/transit.spec.js#71-should-reorder-chunks` Test Transit._handleIncomingResponseStream › Test with wrong first & last chunks orders › should reorder chunks
- `unit/transit.spec.js#72-should-create-packet` Test Transit.request › should create packet
- `unit/transit.spec.js#73-should-throw-error-if-queue-is-full` Test Transit.request › should throw error if queue is full
- `unit/transit.spec.js#74-should-create-packet` Test Transit._sendRequest › without Stream › should create packet
- `unit/transit.spec.js#75-should-broadcast-an-error` Test Transit._sendRequest › without Stream › should broadcast an error
- `unit/transit.spec.js#76-should-send-stream-chunks` Test Transit._sendRequest › with Stream › should send stream chunks
- `unit/transit.spec.js#77-should-send-splitted-stream-chunks` Test Transit._sendRequest › with Stream › should send splitted stream chunks
- `unit/transit.spec.js#78-should-send-splitted-stream-chunks-from-finished-stream` Test Transit._sendRequest › with Stream › should send splitted stream chunks from finished stream
- `unit/transit.spec.js#79-should-send-stream-error` Test Transit._sendRequest › with Stream › should send stream error
- `unit/transit.spec.js#80-should-send-stream-objects` Test Transit._sendRequest › with Stream › should send stream objects
- `unit/transit.spec.js#81-should-call-publish-with-groups-nodeid` Test Transit.sendEvent › should call publish with groups & nodeID
- `unit/transit.spec.js#82-should-call-publish-with-groups-without-nodeid` Test Transit.sendEvent › should call publish with groups & without nodeID
- `unit/transit.spec.js#83-should-broadcast-an-error` Test Transit.sendEvent › should broadcast an error
- `unit/transit.spec.js#84-should-remove-pending-request-from-maps` Test Transit.removePendingRequest › should remove pending request from maps
- `unit/transit.spec.js#85-should-add-to-pendingrequest-list` Test Transit.removePendingRequestByNodeID › should add to pendingRequest list
- `unit/transit.spec.js#86-should-not-remove-if-call-with-other-nodeid` Test Transit.removePendingRequestByNodeID › should not remove if call with other nodeID
- `unit/transit.spec.js#87-should-reject-pending-orders-by-nodeid` Test Transit.removePendingRequestByNodeID › should reject pending orders by nodeID
- `unit/transit.spec.js#88-should-reject-pending-orders-by-nodeid-2` Test Transit.removePendingRequestByNodeID › should reject pending orders by nodeID #2
- `unit/transit.spec.js#89-should-call-errorregenerator-extractplainerror-method` Test Transit._createPayloadErrorField › should call errorRegenerator.extractPlainError method
- `unit/transit.spec.js#90-should-call-publish-with-the-data` Test Transit.sendResponse › without Stream › should call publish with the data
- `unit/transit.spec.js#91-should-call-publish-with-the-error` Test Transit.sendResponse › without Stream › should call publish with the error
- `unit/transit.spec.js#92-should-broadcast-an-error` Test Transit.sendResponse › without Stream › should broadcast an error
- `unit/transit.spec.js#93-should-send-stream-chunks` Test Transit.sendResponse › with Stream › should send stream chunks
- `unit/transit.spec.js#94-should-send-stream-chunks` Test Transit.sendResponse › with Stream › should send stream chunks
- `unit/transit.spec.js#95-should-send-splitted-stream-chunks` Test Transit.sendResponse › with Stream › should send splitted stream chunks
- `unit/transit.spec.js#96-should-call-publish-with-correct-params` Test Transit.discoverNodes › should call publish with correct params
- `unit/transit.spec.js#97-should-broadcast-an-error` Test Transit.discoverNodes › should broadcast an error
- `unit/transit.spec.js#98-should-call-publish-with-correct-params` Test Transit.discoverNode › should call publish with correct params
- `unit/transit.spec.js#99-should-broadcast-an-error` Test Transit.discoverNode › should broadcast an error
- `unit/transit.spec.js#100-should-not-call-publish-while-not-connected` Test Transit.sendNodeInfo › should not call publish while not connected
- `unit/transit.spec.js#101-should-not-call-publish-while-not-ready` Test Transit.sendNodeInfo › should not call publish while not ready
- `unit/transit.spec.js#102-should-call-publish-with-correct-params-if-has-nodeid` Test Transit.sendNodeInfo › should call publish with correct params if has nodeID
- `unit/transit.spec.js#103-should-call-publish-with-correct-params-if-has-no-nodeid-dis` Test Transit.sendNodeInfo › should call publish with correct params if has no nodeID & disableBalancer: false
- `unit/transit.spec.js#104-should-broadcast-an-error` Test Transit.sendNodeInfo › should broadcast an error
- `unit/transit.spec.js#105-should-call-publish-with-correct-params` Test Transit.sendPing › should call publish with correct params
- `unit/transit.spec.js#106-should-broadcast-an-error` Test Transit.sendPing › should broadcast an error
- `unit/transit.spec.js#107-should-call-publish-with-correct-params` Test Transit.sendPong › should call publish with correct params
- `unit/transit.spec.js#108-should-broadcast-an-error` Test Transit.sendPong › should broadcast an error
- `unit/transit.spec.js#109-should-call-broadcastlocal-with-ping-result` Test Transit.processPong › should call broadcastLocal with ping result
- `unit/transit.spec.js#110-should-call-publish-with-correct-params` Test Transit.sendHeartbeat › should call publish with correct params
- `unit/transit.spec.js#111-should-broadcast-an-error` Test Transit.sendHeartbeat › should broadcast an error
- `unit/transit.spec.js#112-should-call-transporter-prepublish` Test Transit.publish › should call transporter.prepublish
- `unit/transit.spec.js#113-should-call-transporter-prepublish-after-subscribing` Test Transit.publish › should call transporter.prepublish after subscribing

### `unit/utils.spec.js`

- `unit/utils.spec.js#01-should-return-true-for-objects-and-arrays-and-false-for-anyt` Test utils.isObject › should return true for Objects and Arrays and false for anything else
- `unit/utils.spec.js#02-should-return-true-for-pojos-false-for-anything-else` Test utils.isPlainObject › should return true for POJOs false for anything else
- `unit/utils.spec.js#03-should-return-true-for-strings-and-false-for-anything-else` Test utils.isString › should return true for strings and false for anything else
- `unit/utils.spec.js#04-should-return-true-for-function-types` Test utils.isFunction › should return true for function types
- `unit/utils.spec.js#05-should-return-true-for-date-types` Test utils.isDate › should return true for date types
- `unit/utils.spec.js#06-should-flat-the-array` Test utils.flatten › should flat the array
- `unit/utils.spec.js#07-should-humanize-elapsed-milliseconds` Test utils.humanize › should humanize elapsed milliseconds
- `unit/utils.spec.js#08-should-generate-unique-token` Test utils.generateToken › should generate unique token
- `unit/utils.spec.js#09-should-remove-item-from-array` Test utils.removeFromArray › should remove item from array
- `unit/utils.spec.js#10-should-check-the-param` Test utils.isPromise › should check the param
- `unit/utils.spec.js#11-should-give-the-computer-hostname` Test utils.getNodeID › should give the computer hostname
- `unit/utils.spec.js#12-should-give-only-ipv4-external-interfaces` Test utils.getIpList › should give only IPv4 external interfaces
- `unit/utils.spec.js#13-should-give-all-ipv4-internal-interfaces` Test utils.getIpList › should give all IPv4 internal interfaces
- `unit/utils.spec.js#14-should-return-a-same-object` Test utils.safetyObject › should return a same object
- `unit/utils.spec.js#15-should-skip-converting-into-json-large-objects` Test utils.safetyObject › should skip converting into JSON large objects
- `unit/utils.spec.js#16-should-return-a-same-object-without-circular-refs-function` Test utils.safetyObject › should return a same object without circular refs & Function
- `unit/utils.spec.js#17-should-set-variable` Test utils.dotSet › should set variable
- `unit/utils.spec.js#18-should-set-nested-variable` Test utils.dotSet › should set nested variable
- `unit/utils.spec.js#19-should-not-change-other-variables` Test utils.dotSet › should not change other variables
- `unit/utils.spec.js#20-should-set-nested-value-if-the-current-value-is-null` Test utils.dotSet › should set nested value if the current value is null
- `unit/utils.spec.js#21-should-replace-values` Test utils.dotSet › should replace values
- `unit/utils.spec.js#22-should-throw-when-not-on-leaf` Test utils.dotSet › should throw when not on leaf
- `unit/utils.spec.js#23-should-parse-byte-string-to-number-of-bytes` Test utils.parseByteString › should parse byte string to number of bytes
- `unit/utils.spec.js#24-should-missing-polyfilled-methods` Test utils.polyfillPromise › should missing polyfilled methods
- `unit/utils.spec.js#25-should-exists-polyfilled-methods` Test utils.polyfillPromise › should exists polyfilled methods
- `unit/utils.spec.js#26-should-wrap-a-static-value-with-promise` Test utils.polyfillPromise › Test Promise.method › should wrap a static value with Promise
- `unit/utils.spec.js#27-should-wrap-a-resolved-with-value` Test utils.polyfillPromise › Test Promise.method › should wrap a resolved with value
- `unit/utils.spec.js#28-should-wrap-an-error-with-promise` Test utils.polyfillPromise › Test Promise.method › should wrap an Error with Promise
- `unit/utils.spec.js#29-should-wrap-a-rejected-error` Test utils.polyfillPromise › Test Promise.method › should wrap a rejected Error
- `unit/utils.spec.js#30-should-wait-the-given-time` Test utils.polyfillPromise › Test Promise.method › should wait the given time
- `unit/utils.spec.js#31-should-be-resolved` Test utils.polyfillPromise › Test Promise.timeout › should be resolved
- `unit/utils.spec.js#32-should-be-resolved` Test utils.polyfillPromise › Test Promise.timeout › should be resolved
- `unit/utils.spec.js#33-should-be-timed-out` Test utils.polyfillPromise › Test Promise.timeout › should be timed out
- `unit/utils.spec.js#34-should-be-timed-out` Test utils.polyfillPromise › Test Promise.timeout › should be timed out
- `unit/utils.spec.js#35-should-be-resolved` Test utils.polyfillPromise › Test Promise.mapSeries › should be resolved
- `unit/utils.spec.js#36-should-be-resolved-the-empty-array` Test utils.polyfillPromise › Test Promise.mapSeries › should be resolved the empty array
- `unit/utils.spec.js#37-should-be-rejected` Test utils.polyfillPromise › Test Promise.mapSeries › should be rejected
- `unit/utils.spec.js#38-should-be-rejected` Test utils.polyfillPromise › Test Promise.mapSeries › should be rejected
- `unit/utils.spec.js#39-should-be-resolve` Test utils.polyfillPromise › Test Promise.mapSeries › Test Promise.promiseAllControl › should be resolve
- `unit/utils.spec.js#40-should-be-rejected` Test utils.polyfillPromise › Test Promise.mapSeries › Test Promise.promiseAllControl › should be rejected
- `unit/utils.spec.js#41-should-return-duplicate-free-version-of-an-array` Test utils.uniq › should return duplicate-free version of an array

### `unit/tracing/rate-limiter.spec.js`

- `unit/tracing/rate-limiter.spec.js#01-should-create-with-default-options` Test Tracing Rate Limiter › Test Constructor › should create with default options
- `unit/tracing/rate-limiter.spec.js#02-should-create-with-custom-options` Test Tracing Rate Limiter › Test Constructor › should create with custom options
- `unit/tracing/rate-limiter.spec.js#03-should-create-with-custom-options` Test Tracing Rate Limiter › Test Constructor › should create with custom options
- `unit/tracing/rate-limiter.spec.js#04-should-return-once-per-seconds` Test Tracing Rate Limiter › Test check method › should return once per seconds
- `unit/tracing/rate-limiter.spec.js#05-should-return-once-per-5-seconds` Test Tracing Rate Limiter › Test check method › should return once per 5 seconds
- `unit/tracing/rate-limiter.spec.js#06-should-return-3-times-per-seconds` Test Tracing Rate Limiter › Test check method › should return 3 times per seconds
- `unit/tracing/rate-limiter.spec.js#07-should-return-2-times-per-seconds` Test Tracing Rate Limiter › Test check method › should return 2 times per seconds

### `unit/tracing/span.spec.js`

- `unit/tracing/span.spec.js#01-should-create-with-default-options` Test Tracing Span › Test Constructor › should create with default options
- `unit/tracing/span.spec.js#02-should-use-options` Test Tracing Span › Test Constructor › should use options
- `unit/tracing/span.spec.js#03-should-use-options-and-service-as-string` Test Tracing Span › Test Constructor › should use options and service as string
- `unit/tracing/span.spec.js#04-should-set-current-time-as-starttime` Test Tracing Span › Test span starting › should set current time as startTime
- `unit/tracing/span.spec.js#05-should-set-the-given-time-as-starttime` Test Tracing Span › Test span starting › should set the given time as startTime
- `unit/tracing/span.spec.js#06-should-store-tags` Test Tracing Span › Test span addTags › should store tags
- `unit/tracing/span.spec.js#07-should-append-new-tags` Test Tracing Span › Test span addTags › should append new tags
- `unit/tracing/span.spec.js#08-should-store-log-item-without-time` Test Tracing Span › Test log method › should store log item without time
- `unit/tracing/span.spec.js#09-should-store-log-with-time` Test Tracing Span › Test log method › should store log with time
- `unit/tracing/span.spec.js#10-should-return-true` Test Tracing Span › Test isActive method › should return true
- `unit/tracing/span.spec.js#11-should-return-false` Test Tracing Span › Test isActive method › should return false
- `unit/tracing/span.spec.js#12-should-set-error-property` Test Tracing Span › Test setError method › should set error property
- `unit/tracing/span.spec.js#13-should-set-current-time-as-finishtime` Test Tracing Span › Test span finishing › should set current time as finishTime
- `unit/tracing/span.spec.js#14-should-set-the-given-time-as-finishtime` Test Tracing Span › Test span finishing › should set the given time as finishTime
- `unit/tracing/span.spec.js#15-should-call-tracer-startspan-without-opts` Test Tracing Span › Test span create sub-span › should call tracer startSpan without opts
- `unit/tracing/span.spec.js#16-should-call-tracer-startspan-with-opts` Test Tracing Span › Test span create sub-span › should call tracer startSpan with opts

### `unit/tracing/tracer.spec.js`

- `unit/tracing/tracer.spec.js#01-should-create-with-default-options` Test Tracer › Test Constructor › should create with default options
- `unit/tracing/tracer.spec.js#02-should-use-options` Test Tracer › Test Constructor › should use options
- `unit/tracing/tracer.spec.js#03-should-enable-if-options-is-true` Test Tracer › Test Constructor › should enable if options is TRUE
- `unit/tracing/tracer.spec.js#04-should-disable-if-options-is-false` Test Tracer › Test Constructor › should disable if options is FALSE
- `unit/tracing/tracer.spec.js#05-should-not-initialize-exporter-if-disabled` Test Tracer › Test init › should not initialize exporter if disabled
- `unit/tracing/tracer.spec.js#06-should-initialize-one-exporter` Test Tracer › Test init › should initialize one exporter
- `unit/tracing/tracer.spec.js#07-should-initialize-exporters` Test Tracer › Test init › should initialize exporters
- `unit/tracing/tracer.spec.js#08-should-stop-exporter` Test Tracer › Test stop method › should stop exporter
- `unit/tracing/tracer.spec.js#09-should-stop-exporters` Test Tracer › Test stop method › should stop exporters
- `unit/tracing/tracer.spec.js#10-should-return-false-if-disabled` Test Tracer › Test isEnabled › should return false if disabled
- `unit/tracing/tracer.spec.js#11-should-return-true-if-disabled` Test Tracer › Test isEnabled › should return true if disabled
- `unit/tracing/tracer.spec.js#12-should-check-the-span-priority` Test Tracer › Test shouldSample › should check the span priority
- `unit/tracing/tracer.spec.js#13-should-check-the-rate-limiter-sampling` Test Tracer › Test shouldSample › should check the rate limiter sampling
- `unit/tracing/tracer.spec.js#14-should-check-the-sampling-rate-1-0` Test Tracer › Test shouldSample › should check the sampling rate (1.0)
- `unit/tracing/tracer.spec.js#15-should-check-the-sampling-rate-0-5` Test Tracer › Test shouldSample › should check the sampling rate (0.5)
- `unit/tracing/tracer.spec.js#16-should-check-the-sampling-rate-0` Test Tracer › Test shouldSample › should check the sampling rate (0)
- `unit/tracing/tracer.spec.js#17-should-create-a-new-span` Test Tracer › Test startSpan › should create a new span
- `unit/tracing/tracer.spec.js#18-should-create-a-new-span-with-parent` Test Tracer › Test startSpan › should create a new span with parent
- `unit/tracing/tracer.spec.js#19-should-do-nothing-if-no-exporter` Test Tracer › Test invokeExporter › should do nothing if no exporter
- `unit/tracing/tracer.spec.js#20-should-call-a-method-in-exporters` Test Tracer › Test invokeExporter › should call a method in exporters
- `unit/tracing/tracer.spec.js#21-should-call-setcurrentspan-invokeexporter` Test Tracer › Test spanStarted › should call setCurrentSpan & invokeExporter
- `unit/tracing/tracer.spec.js#22-should-not-invokeexporter-if-not-sampled` Test Tracer › Test spanStarted › should not invokeExporter if not sampled
- `unit/tracing/tracer.spec.js#23-should-call-removecurrentspan-invokeexporter` Test Tracer › Test spanFinished › should call removeCurrentSpan & invokeExporter
- `unit/tracing/tracer.spec.js#24-should-not-invokeexporter-if-not-sampled` Test Tracer › Test spanFinished › should not invokeExporter if not sampled

### `unit/tracing/exporters/base.spec.js`

- `unit/tracing/exporters/base.spec.js#01-should-create-with-default-options` Test Base Reporter class › Test Constructor › should create with default options
- `unit/tracing/exporters/base.spec.js#02-should-create-with-custom-options` Test Base Reporter class › Test Constructor › should create with custom options
- `unit/tracing/exporters/base.spec.js#03-should-set-tracer-logger` Test Base Reporter class › Test init method › should set tracer & logger
- `unit/tracing/exporters/base.spec.js#04-should-not-flattening-a-null` Test Base Reporter class › Test flattenTags method › should not flattening a null
- `unit/tracing/exporters/base.spec.js#05-should-flattening-an-object` Test Base Reporter class › Test flattenTags method › should flattening an object
- `unit/tracing/exporters/base.spec.js#06-should-flattening-convert-to-string-an-object` Test Base Reporter class › Test flattenTags method › should flattening & convert to string an object
- `unit/tracing/exporters/base.spec.js#07-should-flattening-an-object-with-path` Test Base Reporter class › Test flattenTags method › should flattening an object with path
- `unit/tracing/exporters/base.spec.js#08-should-flattening-an-object-skipping-the-cyclic-properties` Test Base Reporter class › Test flattenTags method with cyclic tags › should flattening an object skipping the cyclic properties
- `unit/tracing/exporters/base.spec.js#09-should-not-convert-a-null` Test Base Reporter class › Test errorToObject method › should not convert a null
- `unit/tracing/exporters/base.spec.js#10-should-convert-error` Test Base Reporter class › Test errorToObject method › should convert error
- `unit/tracing/exporters/base.spec.js#11-should-convert-error-with-other-fields` Test Base Reporter class › Test errorToObject method › should convert error with other fields

### `unit/tracing/exporters/console.spec.js`

- `unit/tracing/exporters/console.spec.js#01-should-create-with-default-options` Test Console tracing exporter class › Test Constructor › should create with default options
- `unit/tracing/exporters/console.spec.js#02-should-create-with-custom-options` Test Console tracing exporter class › Test Constructor › should create with custom options
- `unit/tracing/exporters/console.spec.js#03-should-create-timer` Test Console tracing exporter class › Test init method › should create timer
- `unit/tracing/exporters/console.spec.js#04-should-flatten-default-tags` Test Console tracing exporter class › Test stop method › should flatten default tags
- `unit/tracing/exporters/console.spec.js#05-should-push-spans-to-the-store` Test Console tracing exporter class › Test spanStarted method › should push spans to the store
- `unit/tracing/exporters/console.spec.js#06-should-set-child-for-parent` Test Console tracing exporter class › Test spanStarted method › should set child for parent
- `unit/tracing/exporters/console.spec.js#07-should-call-printrequest-if-no-parent-span` Test Console tracing exporter class › Test spanFinished method › should call printRequest if no parent span
- `unit/tracing/exporters/console.spec.js#08-should-not-call-printrequest-if-has-parent-span` Test Console tracing exporter class › Test spanFinished method › should not call printRequest if has parent span
- `unit/tracing/exporters/console.spec.js#09-should-clear-printed-spans` Test Console tracing exporter class › Test removeSpanWithChildren method › should clear printed spans
- `unit/tracing/exporters/console.spec.js#10-should-print-full-trace` Test Console tracing exporter class › Test spans printing › should print full trace
- `unit/tracing/exporters/console.spec.js#11-should-print-full-trace-with-error` Test Console tracing exporter class › Test spans printing › should print full trace with error
- `unit/tracing/exporters/console.spec.js#12-should-print-to-the-default-logger` Test Console tracing exporter class › Test spans printing › should print to the default logger

### `unit/tracing/exporters/datadog.spec.js`

- `unit/tracing/exporters/datadog.spec.js#01-should-create-with-default-options` Test Datadog tracing exporter class › Test Constructor › should create with default options
- `unit/tracing/exporters/datadog.spec.js#02-should-create-with-custom-options` Test Datadog tracing exporter class › Test Constructor › should create with custom options
- `unit/tracing/exporters/datadog.spec.js#03-should-call-ddtrace-init` Test Datadog tracing exporter class › Test init method › should call ddTrace.init
- `unit/tracing/exporters/datadog.spec.js#04-should-not-call-ddtrace-init-if-tracer-defined-in-options` Test Datadog tracing exporter class › Test init method › should not call ddTrace.init if tracer defined in options
- `unit/tracing/exporters/datadog.spec.js#05-should-wrap-the-getcurrenttraceid-getactivespanid-methods-of` Test Datadog tracing exporter class › Test init method › should wrap the getCurrentTraceID & getActiveSpanID methods of tracer
- `unit/tracing/exporters/datadog.spec.js#06-should-flatten-default-tags` Test Datadog tracing exporter class › Test init method › should flatten default tags
- `unit/tracing/exporters/datadog.spec.js#07-should-call-defaulttags-function` Test Datadog tracing exporter class › Test init method › should call defaultTags function
- `unit/tracing/exporters/datadog.spec.js#08-should-convert-normal-span-to-datadog-span-without-parentid` Test Datadog tracing exporter class › Test spanStarted method › should convert normal span to Datadog span without parentID
- `unit/tracing/exporters/datadog.spec.js#09-should-convert-normal-span-to-datadog-span-with-parentid-env` Test Datadog tracing exporter class › Test spanStarted method › should convert normal span to Datadog span with parentID, env & logs
- `unit/tracing/exporters/datadog.spec.js#10-should-finish` Test Datadog tracing exporter class › Test spanFinished method › should finish
- `unit/tracing/exporters/datadog.spec.js#11-should-finish-with-error` Test Datadog tracing exporter class › Test spanFinished method › should finish with error
- `unit/tracing/exporters/datadog.spec.js#12-should-call-span-log-method` Test Datadog tracing exporter class › Test addLogs method › should call span.log method
- `unit/tracing/exporters/datadog.spec.js#13-should-call-span-settag-method-with-a-numeric-value` Test Datadog tracing exporter class › Test addTags method › should call span.setTag method with a numeric value
- `unit/tracing/exporters/datadog.spec.js#14-should-call-span-settag-method-with-a-string-value` Test Datadog tracing exporter class › Test addTags method › should call span.setTag method with a string value
- `unit/tracing/exporters/datadog.spec.js#15-should-call-span-settag-method-with-null` Test Datadog tracing exporter class › Test addTags method › should call span.setTag method with null
- `unit/tracing/exporters/datadog.spec.js#16-should-not-call-span-settag-method-with-null` Test Datadog tracing exporter class › Test addTags method › should not call span.setTag method with null
- `unit/tracing/exporters/datadog.spec.js#17-should-call-span-settag-method-with-object` Test Datadog tracing exporter class › Test addTags method › should call span.setTag method with object
- `unit/tracing/exporters/datadog.spec.js#18-should-truncate-id` Test Datadog tracing exporter class › Test convertID method › should truncate ID
- `unit/tracing/exporters/datadog.spec.js#19-should-retun-with-the-original-traceid` Test Datadog tracing exporter class › Test wrapped getCurrentTraceID method › should retun with the original traceID
- `unit/tracing/exporters/datadog.spec.js#20-should-retun-with-the-original-traceid` Test Datadog tracing exporter class › Test wrapped getCurrentTraceID method › should retun with the original traceID
- `unit/tracing/exporters/datadog.spec.js#21-should-retun-with-the-original-spanid` Test Datadog tracing exporter class › Test wrapped getActiveSpanID method › should retun with the original spanID
- `unit/tracing/exporters/datadog.spec.js#22-should-retun-with-the-original-spanid` Test Datadog tracing exporter class › Test wrapped getActiveSpanID method › should retun with the original spanID

### `unit/tracing/exporters/event.spec.js`

- `unit/tracing/exporters/event.spec.js#01-should-create-with-default-options` Test Event tracing exporter class › Test Constructor › should create with default options
- `unit/tracing/exporters/event.spec.js#02-should-create-with-custom-options` Test Event tracing exporter class › Test Constructor › should create with custom options
- `unit/tracing/exporters/event.spec.js#03-should-create-timer` Test Event tracing exporter class › Test init method › should create timer
- `unit/tracing/exporters/event.spec.js#04-should-not-create-timer` Test Event tracing exporter class › Test init method › should not create timer
- `unit/tracing/exporters/event.spec.js#05-should-flatten-default-tags` Test Event tracing exporter class › Test init method › should flatten default tags
- `unit/tracing/exporters/event.spec.js#06-should-call-defaulttags-function` Test Event tracing exporter class › Test init method › should call defaultTags function
- `unit/tracing/exporters/event.spec.js#07-should-flatten-default-tags` Test Event tracing exporter class › Test stop method › should flatten default tags
- `unit/tracing/exporters/event.spec.js#08-should-push-spans-to-the-queue` Test Event tracing exporter class › Test spanFinished method › should push spans to the queue
- `unit/tracing/exporters/event.spec.js#09-should-not-push-spans-to-the-queue` Test Event tracing exporter class › Test spanFinished method › should not push spans to the queue
- `unit/tracing/exporters/event.spec.js#10-should-not-generate-data-if-queue-is-empty` Test Event tracing exporter class › Test flush method › should not generate data if queue is empty
- `unit/tracing/exporters/event.spec.js#11-should-generate-emit-event` Test Event tracing exporter class › Test flush method › should generate & emit event
- `unit/tracing/exporters/event.spec.js#12-should-generate-broadcast-event-with-groups` Test Event tracing exporter class › Test flush method › should generate & broadcast event with groups
- `unit/tracing/exporters/event.spec.js#13-should-return-with-a-new-array` Test Event tracing exporter class › Test generateTracingData method › should return with a new array
- `unit/tracing/exporters/event.spec.js#14-should-call-spanconverter` Test Event tracing exporter class › Test generateTracingData method › should call spanConverter
- `unit/tracing/exporters/event.spec.js#15-should-push-into-queue-only-spanfinished` Test Event tracing exporter class › Test spanStarted & spanFinished method › should push into queue only spanFinished
- `unit/tracing/exporters/event.spec.js#16-should-push-into-queue-only-spanstarted` Test Event tracing exporter class › Test spanStarted & spanFinished method › should push into queue only spanStarted
- `unit/tracing/exporters/event.spec.js#17-should-not-push-any-span` Test Event tracing exporter class › Test spanStarted & spanFinished method › should not push any span
- `unit/tracing/exporters/event.spec.js#18-should-push-all-spans-call-flush` Test Event tracing exporter class › Test spanStarted & spanFinished method › should push all spans & call flush
- `unit/tracing/exporters/event.spec.js#19-should-skip-tracing-events` Test Event tracing exporter class › Test spanStarted & spanFinished method › should skip tracing events
- `unit/tracing/exporters/event.spec.js#20-should-return-with-a-new-array` Test Event tracing exporter class › Test generateTracingData method › should return with a new array
- `unit/tracing/exporters/event.spec.js#21-should-convert-errors` Test Event tracing exporter class › Test generateTracingData method › should convert Errors
- `unit/tracing/exporters/event.spec.js#22-should-call-spanconverter` Test Event tracing exporter class › Test generateTracingData method › should call spanConverter

### `unit/tracing/exporters/index.spec.js`

- `unit/tracing/exporters/index.spec.js#01-should-throw-error` Test TracingExporters resolver › should throw error
- `unit/tracing/exporters/index.spec.js#02-should-resolve-console-tracing-exporter-from-string` Test TracingExporters resolver › should resolve console tracing exporter from string
- `unit/tracing/exporters/index.spec.js#03-should-resolve-console-tracing-exporter-from-obj` Test TracingExporters resolver › should resolve console tracing exporter from obj
- `unit/tracing/exporters/index.spec.js#04-should-resolve-datadog-tracing-exporter-from-string` Test TracingExporters resolver › should resolve Datadog tracing exporter from string
- `unit/tracing/exporters/index.spec.js#05-should-resolve-datadog-tracing-exporter-from-obj` Test TracingExporters resolver › should resolve Datadog tracing exporter from obj
- `unit/tracing/exporters/index.spec.js#06-should-resolve-event-tracing-exporter-from-string` Test TracingExporters resolver › should resolve event tracing exporter from string
- `unit/tracing/exporters/index.spec.js#07-should-resolve-event-tracing-exporter-from-obj` Test TracingExporters resolver › should resolve event tracing exporter from obj
- `unit/tracing/exporters/index.spec.js#08-should-resolve-jaeger-tracing-exporter-from-string` Test TracingExporters resolver › should resolve Jaeger tracing exporter from string
- `unit/tracing/exporters/index.spec.js#09-should-resolve-jaeger-tracing-exporter-from-obj` Test TracingExporters resolver › should resolve Jaeger tracing exporter from obj
- `unit/tracing/exporters/index.spec.js#10-should-resolve-zipkin-tracing-exporter-from-string` Test TracingExporters resolver › should resolve Zipkin tracing exporter from string
- `unit/tracing/exporters/index.spec.js#11-should-resolve-zipkin-tracing-exporter-from-obj` Test TracingExporters resolver › should resolve Zipkin tracing exporter from obj
- `unit/tracing/exporters/index.spec.js#12-should-throw-error-if-type-if-not-correct` Test TracingExporters register › should throw error if type if not correct
- `unit/tracing/exporters/index.spec.js#13-should-register-new-type` Test TracingExporters register › should register new type
- `unit/tracing/exporters/index.spec.js#14-should-find-the-new-type` Test TracingExporters register › should find the new type

### `unit/tracing/exporters/jaeger.spec.js`

- `unit/tracing/exporters/jaeger.spec.js#01-should-create-with-default-options` Test Jaeger tracing exporter class › Test Constructor › should create with default options
- `unit/tracing/exporters/jaeger.spec.js#02-should-create-with-custom-options` Test Jaeger tracing exporter class › Test Constructor › should create with custom options
- `unit/tracing/exporters/jaeger.spec.js#03-should-flatten-default-tags` Test Jaeger tracing exporter class › Test init method › should flatten default tags
- `unit/tracing/exporters/jaeger.spec.js#04-should-call-defaulttags-function` Test Jaeger tracing exporter class › Test init method › should call defaultTags function
- `unit/tracing/exporters/jaeger.spec.js#05-should-flatten-default-tags` Test Jaeger tracing exporter class › Test stop method › should flatten default tags
- `unit/tracing/exporters/jaeger.spec.js#06-should-create-an-udp-sender` Test Jaeger tracing exporter class › Test getReporter method › should create an UDP sender
- `unit/tracing/exporters/jaeger.spec.js#07-should-create-an-http-sender` Test Jaeger tracing exporter class › Test getReporter method › should create an HTTP sender
- `unit/tracing/exporters/jaeger.spec.js#08-should-create-a-constsampler` Test Jaeger tracing exporter class › Test getSampler method › should create a ConstSampler
- `unit/tracing/exporters/jaeger.spec.js#09-should-create-a-constsampler-with-custom-decision` Test Jaeger tracing exporter class › Test getSampler method › should create a ConstSampler with custom decision
- `unit/tracing/exporters/jaeger.spec.js#10-should-create-a-ratelimitingsampler` Test Jaeger tracing exporter class › Test getSampler method › should create a RateLimitingSampler
- `unit/tracing/exporters/jaeger.spec.js#11-should-create-a-probabilisticsampler` Test Jaeger tracing exporter class › Test getSampler method › should create a ProbabilisticSampler
- `unit/tracing/exporters/jaeger.spec.js#12-should-create-a-guaranteedthroughputsampler` Test Jaeger tracing exporter class › Test getSampler method › should create a GuaranteedThroughputSampler
- `unit/tracing/exporters/jaeger.spec.js#13-should-create-a-remotecontrolledsampler` Test Jaeger tracing exporter class › Test getSampler method › should create a RemoteControlledSampler
- `unit/tracing/exporters/jaeger.spec.js#14-should-return-custom-function` Test Jaeger tracing exporter class › Test getSampler method › should return custom function
- `unit/tracing/exporters/jaeger.spec.js#15-should-create-a-new-tracer` Test Jaeger tracing exporter class › Test getTracer method › should create a new tracer
- `unit/tracing/exporters/jaeger.spec.js#16-should-return-an-existing-tracer` Test Jaeger tracing exporter class › Test getTracer method › should return an existing tracer
- `unit/tracing/exporters/jaeger.spec.js#17-should-push-spans-to-the-queue` Test Jaeger tracing exporter class › Test spanFinished method › should push spans to the queue
- `unit/tracing/exporters/jaeger.spec.js#18-should-call-span-log-method` Test Jaeger tracing exporter class › Test addLogs method › should call span.log method
- `unit/tracing/exporters/jaeger.spec.js#19-should-call-span-settag-method-with-a-numeric-value` Test Jaeger tracing exporter class › Test addTags method › should call span.setTag method with a numeric value
- `unit/tracing/exporters/jaeger.spec.js#20-should-call-span-settag-method-with-a-string-value` Test Jaeger tracing exporter class › Test addTags method › should call span.setTag method with a string value
- `unit/tracing/exporters/jaeger.spec.js#21-should-call-span-settag-method-with-null` Test Jaeger tracing exporter class › Test addTags method › should call span.setTag method with null
- `unit/tracing/exporters/jaeger.spec.js#22-should-not-call-span-settag-method-with-undefined` Test Jaeger tracing exporter class › Test addTags method › should not call span.setTag method with undefined
- `unit/tracing/exporters/jaeger.spec.js#23-should-call-span-settag-method-with-object` Test Jaeger tracing exporter class › Test addTags method › should call span.setTag method with object
- `unit/tracing/exporters/jaeger.spec.js#24-should-truncate-trace-id-to-64-bit-in-legacy-mode` Test Jaeger tracing exporter class › Test convert ids › should truncate trace ID to 64 bit in legacy mode
- `unit/tracing/exporters/jaeger.spec.js#25-should-truncate-trace-id-to-128bit-in-non-legacy-mode` Test Jaeger tracing exporter class › Test convert ids › should truncate trace ID to 128bit in non legacy mode
- `unit/tracing/exporters/jaeger.spec.js#26-should-truncate-span-id-to-64-bit` Test Jaeger tracing exporter class › Test convert ids › should truncate span ID to 64 bit
- `unit/tracing/exporters/jaeger.spec.js#27-should-convert-normal-span-to-jaeger-payload-without-parenti` Test Jaeger tracing exporter class › Test generateJaegerSpan › should convert normal span to Jaeger payload without parentID
- `unit/tracing/exporters/jaeger.spec.js#28-should-convert-normal-span-to-jaeger-payload-with-parentid-l` Test Jaeger tracing exporter class › Test generateJaegerSpan › should convert normal span to Jaeger payload with parentID & logs
- `unit/tracing/exporters/jaeger.spec.js#29-should-convert-normal-span-to-jaeger-payload-with-error` Test Jaeger tracing exporter class › Test generateJaegerSpan › should convert normal span to Jaeger payload with error

### `unit/tracing/exporters/newrelic.spec.js`

- `unit/tracing/exporters/newrelic.spec.js#01-should-create-with-default-options` Test NewRelic tracing exporter class › Test Constructor › should create with default options
- `unit/tracing/exporters/newrelic.spec.js#02-should-create-with-custom-options` Test NewRelic tracing exporter class › Test Constructor › should create with custom options
- `unit/tracing/exporters/newrelic.spec.js#03-should-create-timer` Test NewRelic tracing exporter class › Test init method › should create timer
- `unit/tracing/exporters/newrelic.spec.js#04-should-not-create-timer` Test NewRelic tracing exporter class › Test init method › should not create timer
- `unit/tracing/exporters/newrelic.spec.js#05-should-flatten-default-tags` Test NewRelic tracing exporter class › Test init method › should flatten default tags
- `unit/tracing/exporters/newrelic.spec.js#06-should-call-defaulttags-function` Test NewRelic tracing exporter class › Test init method › should call defaultTags function
- `unit/tracing/exporters/newrelic.spec.js#07-should-flatten-default-tags` Test NewRelic tracing exporter class › Test stop method › should flatten default tags
- `unit/tracing/exporters/newrelic.spec.js#08-should-push-spans-to-the-queue` Test NewRelic tracing exporter class › Test spanFinished method › should push spans to the queue
- `unit/tracing/exporters/newrelic.spec.js#09-should-not-generate-data-if-queue-is-empty` Test NewRelic tracing exporter class › Test flush method › should not generate data if queue is empty
- `unit/tracing/exporters/newrelic.spec.js#10-should-generate-send-data-if-queue-is-not-empty` Test NewRelic tracing exporter class › Test flush method › should generate & send data if queue is not empty
- `unit/tracing/exporters/newrelic.spec.js#11-should-call-makepayload` Test NewRelic tracing exporter class › Test generateTracingData method › should call makePayload
- `unit/tracing/exporters/newrelic.spec.js#12-should-truncate-id` Test NewRelic tracing exporter class › Test convertID & convertTime methods › should truncate ID
- `unit/tracing/exporters/newrelic.spec.js#13-should-convert-time` Test NewRelic tracing exporter class › Test convertID & convertTime methods › should convert time
- `unit/tracing/exporters/newrelic.spec.js#14-should-convert-normal-span-to-newrelic-payload` Test NewRelic tracing exporter class › Test makePayload › should convert normal span to newrelic payload
- `unit/tracing/exporters/newrelic.spec.js#15-should-convert-errored-span-to-newrelic-payload` Test NewRelic tracing exporter class › Test makePayload › should convert errored span to newrelic payload

### `unit/tracing/exporters/zipkin.spec.js`

- `unit/tracing/exporters/zipkin.spec.js#01-should-create-with-default-options` Test Zipkin tracing exporter class › Test Constructor › should create with default options
- `unit/tracing/exporters/zipkin.spec.js#02-should-create-with-custom-options` Test Zipkin tracing exporter class › Test Constructor › should create with custom options
- `unit/tracing/exporters/zipkin.spec.js#03-should-create-timer` Test Zipkin tracing exporter class › Test init method › should create timer
- `unit/tracing/exporters/zipkin.spec.js#04-should-not-create-timer` Test Zipkin tracing exporter class › Test init method › should not create timer
- `unit/tracing/exporters/zipkin.spec.js#05-should-flatten-default-tags` Test Zipkin tracing exporter class › Test init method › should flatten default tags
- `unit/tracing/exporters/zipkin.spec.js#06-should-call-defaulttags-function` Test Zipkin tracing exporter class › Test init method › should call defaultTags function
- `unit/tracing/exporters/zipkin.spec.js#07-should-flatten-default-tags` Test Zipkin tracing exporter class › Test stop method › should flatten default tags
- `unit/tracing/exporters/zipkin.spec.js#08-should-push-spans-to-the-queue` Test Zipkin tracing exporter class › Test spanFinished method › should push spans to the queue
- `unit/tracing/exporters/zipkin.spec.js#09-should-not-generate-data-if-queue-is-empty` Test Zipkin tracing exporter class › Test flush method › should not generate data if queue is empty
- `unit/tracing/exporters/zipkin.spec.js#10-should-generate-send-data-if-queue-is-not-empty` Test Zipkin tracing exporter class › Test flush method › should generate & send data if queue is not empty
- `unit/tracing/exporters/zipkin.spec.js#11-should-call-makepayload` Test Zipkin tracing exporter class › Test generateTracingData method › should call makePayload
- `unit/tracing/exporters/zipkin.spec.js#12-should-truncate-id` Test Zipkin tracing exporter class › Test convertID & convertTime methods › should truncate ID
- `unit/tracing/exporters/zipkin.spec.js#13-should-convert-time` Test Zipkin tracing exporter class › Test convertID & convertTime methods › should convert time
- `unit/tracing/exporters/zipkin.spec.js#14-should-convert-normal-span-to-zipkin-payload` Test Zipkin tracing exporter class › Test makePayload › should convert normal span to zipkin payload
- `unit/tracing/exporters/zipkin.spec.js#15-should-convert-errored-span-to-zipkin-payload` Test Zipkin tracing exporter class › Test makePayload › should convert errored span to zipkin payload

### `unit/validators/base.spec.js`

- `unit/validators/base.spec.js#01-test-constructor-without-opts` Test BaseValidator constructor › test constructor without opts
- `unit/validators/base.spec.js#02-test-constructor-with-opts` Test BaseValidator constructor › test constructor with opts
- `unit/validators/base.spec.js#03-should-set-broker` Test BaseValidator 'init' method › should set broker
- `unit/validators/base.spec.js#04-should-return-a-middleware-object` Test BaseValidator 'middleware' method › Test middleware localAction › should return a middleware object
- `unit/validators/base.spec.js#05-should-wrap-the-handler` Test BaseValidator 'middleware' method › Test middleware localAction › should wrap the handler
- `unit/validators/base.spec.js#06-should-call-validator-throw-error-not-call-handler` Test BaseValidator 'middleware' method › Test middleware localAction › should call validator & throw error & not call handler
- `unit/validators/base.spec.js#07-should-not-wrap-handler-because-the-params-is-not-exist` Test BaseValidator 'middleware' method › Test middleware localAction › should not wrap handler because the params is NOT exist
- `unit/validators/base.spec.js#08-should-wrap-the-handler` Test BaseValidator 'middleware' method › Test middleware localAction with async › should wrap the handler
- `unit/validators/base.spec.js#09-should-call-validator-throw-error-not-call-handler` Test BaseValidator 'middleware' method › Test middleware localAction with async › should call validator & throw error & not call handler
- `unit/validators/base.spec.js#10-should-wrap-the-handler` Test BaseValidator 'middleware' method › Test middleware localAction with custom paramName › should wrap the handler
- `unit/validators/base.spec.js#11-should-not-wrap-handler-because-the-params-is-not-exist` Test BaseValidator 'middleware' method › Test middleware localAction with custom paramName › should not wrap handler because the params is NOT exist
- `unit/validators/base.spec.js#12-should-return-a-middleware-object` Test BaseValidator 'middleware' method › Test middleware localEvent › should return a middleware object
- `unit/validators/base.spec.js#13-should-call-validator-handler` Test BaseValidator 'middleware' method › Test middleware localEvent › should call validator & handler
- `unit/validators/base.spec.js#14-should-call-validator-throw-error-not-call-handler` Test BaseValidator 'middleware' method › Test middleware localEvent › should call validator & throw error & not call handler
- `unit/validators/base.spec.js#15-should-call-handler-because-the-params-is-not-exist` Test BaseValidator 'middleware' method › Test middleware localEvent › should call handler because the params is NOT exist
- `unit/validators/base.spec.js#16-should-call-validator-handler` Test BaseValidator 'middleware' method › Test middleware localEvent › should call validator & handler
- `unit/validators/base.spec.js#17-should-call-validator-throw-error-not-call-handler` Test BaseValidator 'middleware' method › Test middleware localEvent › should call validator & throw error & not call handler
- `unit/validators/base.spec.js#18-should-call-validator-handler` Test BaseValidator 'middleware' method › Test middleware localEvent with custom paramName › should call validator & handler
- `unit/validators/base.spec.js#19-should-call-handler-because-the-params-is-not-exist` Test BaseValidator 'middleware' method › Test middleware localEvent with custom paramName › should call handler because the params is NOT exist

### `unit/validators/fastest.spec.js`

- `unit/validators/fastest.spec.js#01-test-constructor-without-opts` Test FastestValidator constructor › test constructor without opts
- `unit/validators/fastest.spec.js#02-test-constructor-with-opts` Test FastestValidator constructor › test constructor with opts
- `unit/validators/fastest.spec.js#03-should-set-broker` Test FastestValidator 'init' method › should set broker
- `unit/validators/fastest.spec.js#04-should-call-parent-compile` Test Validator.compile › should call parent compile
- `unit/validators/fastest.spec.js#05-should-call-parent-validate` Test Validator.validate › should call parent validate
- `unit/validators/fastest.spec.js#06-should-throw-validationerror-if-object-is-not-valid` Test Validator.validate › should throw ValidationError if object is NOT valid
- `unit/validators/fastest.spec.js#07-should-return-one-to-one` Test Validator.convertSchemaToMoleculer › should return one-to-one
- `unit/validators/fastest.spec.js#08-should-validate-with-meta` Test Validator with context › should validate with meta
- `unit/validators/fastest.spec.js#09-should-throw-validationerror-without-meta` Test Validator with context › should throw ValidationError without meta

### `unit/validators/index.spec.js`

- `unit/validators/index.spec.js#01-should-resolve-default-fastest-discoverer` Test Validators resolver › should resolve default Fastest discoverer
- `unit/validators/index.spec.js#02-should-resolve-fastest-reporter-from-string` Test Validators resolver › should resolve Fastest reporter from string
- `unit/validators/index.spec.js#03-should-resolve-fastest-discoverer-from-obj` Test Validators resolver › should resolve Fastest discoverer from obj
- `unit/validators/index.spec.js#04-should-resolve-fastest-discoverer-from-instance` Test Validators resolver › should resolve Fastest discoverer from instance
- `unit/validators/index.spec.js#05-should-throw-error-if-not-found-by-name` Test Validators resolver › should throw error if not found by name
- `unit/validators/index.spec.js#06-should-throw-error-if-type-if-not-correct` Test Validators register › should throw error if type if not correct
- `unit/validators/index.spec.js#07-should-register-new-type` Test Validators register › should register new type
- `unit/validators/index.spec.js#08-should-find-the-new-type` Test Validators register › should find the new type

### `unit/serializers/base.spec.js`

- `unit/serializers/base.spec.js#01-check-constructor` Test BaseSerializer › check constructor
- `unit/serializers/base.spec.js#02-check-init` Test BaseSerializer › check init
- `unit/serializers/base.spec.js#03-check-with-packet-info` Test serializer.serializeCustomFields › check with PACKET_INFO
- `unit/serializers/base.spec.js#04-check-with-packet-event` Test serializer.serializeCustomFields › check with PACKET_EVENT
- `unit/serializers/base.spec.js#05-check-with-packet-event-with-null` Test serializer.serializeCustomFields › check with PACKET_EVENT with null
- `unit/serializers/base.spec.js#06-check-with-packet-event-with-buffer` Test serializer.serializeCustomFields › check with PACKET_EVENT with Buffer
- `unit/serializers/base.spec.js#07-check-with-packet-request-with-null` Test serializer.serializeCustomFields › check with PACKET_REQUEST with null
- `unit/serializers/base.spec.js#08-check-with-packet-request-with-params` Test serializer.serializeCustomFields › check with PACKET_REQUEST with params
- `unit/serializers/base.spec.js#09-check-with-packet-request-with-buffer` Test serializer.serializeCustomFields › check with PACKET_REQUEST with Buffer
- `unit/serializers/base.spec.js#10-check-with-packet-request-with-stream` Test serializer.serializeCustomFields › check with PACKET_REQUEST with stream
- `unit/serializers/base.spec.js#11-check-with-packet-response-with-null` Test serializer.serializeCustomFields › check with PACKET_RESPONSE with null
- `unit/serializers/base.spec.js#12-check-with-packet-response` Test serializer.serializeCustomFields › check with PACKET_RESPONSE
- `unit/serializers/base.spec.js#13-check-with-packet-response-with-buffer` Test serializer.serializeCustomFields › check with PACKET_RESPONSE with Buffer
- `unit/serializers/base.spec.js#14-check-with-packet-response-with-stream` Test serializer.serializeCustomFields › check with PACKET_RESPONSE with stream
- `unit/serializers/base.spec.js#15-check-with-packet-info` Test serializer.deserializeCustomFields › check with PACKET_INFO
- `unit/serializers/base.spec.js#16-check-with-packet-event-with-null` Test serializer.deserializeCustomFields › check with PACKET_EVENT with null
- `unit/serializers/base.spec.js#17-check-with-packet-event-with-data` Test serializer.deserializeCustomFields › check with PACKET_EVENT with data
- `unit/serializers/base.spec.js#18-check-with-packet-event-with-buffer` Test serializer.deserializeCustomFields › check with PACKET_EVENT with Buffer
- `unit/serializers/base.spec.js#19-check-with-packet-request-with-null` Test serializer.deserializeCustomFields › check with PACKET_REQUEST with null
- `unit/serializers/base.spec.js#20-check-with-packet-request-with-json` Test serializer.deserializeCustomFields › check with PACKET_REQUEST with JSON
- `unit/serializers/base.spec.js#21-check-with-packet-request-with-buffer` Test serializer.deserializeCustomFields › check with PACKET_REQUEST with Buffer
- `unit/serializers/base.spec.js#22-check-with-packet-request-with-stream` Test serializer.deserializeCustomFields › check with PACKET_REQUEST with stream
- `unit/serializers/base.spec.js#23-check-with-packet-response-with-null` Test serializer.deserializeCustomFields › check with PACKET_RESPONSE with null
- `unit/serializers/base.spec.js#24-check-with-packet-response-with-json` Test serializer.deserializeCustomFields › check with PACKET_RESPONSE with JSON
- `unit/serializers/base.spec.js#25-check-with-packet-response-with-buffer` Test serializer.deserializeCustomFields › check with PACKET_RESPONSE with Buffer
- `unit/serializers/base.spec.js#26-check-with-packet-response-with-stream` Test serializer.deserializeCustomFields › check with PACKET_RESPONSE with stream

### `unit/serializers/cbor.spec.js`

- `unit/serializers/cbor.spec.js#01-should-create-an-empty-options` Test CborSerializer constructor › should create an empty options
- `unit/serializers/cbor.spec.js#02-should-serialize-the-event-packet-with-utc` Test CborSerializer › should serialize the event packet (with UTC)
- `unit/serializers/cbor.spec.js#03-should-serialize-the-event-packet-date-time-ends-with-000z-w` Test CborSerializer › should serialize the event packet (date time ends with 000Z with UTC)
- `unit/serializers/cbor.spec.js#04-should-serialize-the-event-packet-date-time-ends-with-001z-w` Test CborSerializer › should serialize the event packet (date time ends with 001Z with UTC)
- `unit/serializers/cbor.spec.js#05-should-serialize-the-event-packet-date-time-ends-with-000z-w` Test CborSerializer › should serialize the event packet (date time ends with 000Z without UTC)
- `unit/serializers/cbor.spec.js#06-should-serialize-the-event-packet-date-time-ends-with-001z-w` Test CborSerializer › should serialize the event packet (date time ends with 001Z without UTC)
- `unit/serializers/cbor.spec.js#07-should-serialize-the-event-packet-with-flaky-date-time-strin` Test CborSerializer › should serialize the event packet with flaky date time string
- `unit/serializers/cbor.spec.js#08-should-deserialize-maps-to-objects-by-default` Test CborSerializer › should deserialize maps to objects by default
- `unit/serializers/cbor.spec.js#09-should-allow-maps-to-be-serialized-with-mapsasobjects-option` Test CborSerializer › should allow maps to be serialized with mapsAsObjects option false
- `unit/serializers/cbor.spec.js#10-should-allow-maps-to-be-serialized-with-usetag259formaps-opt` Test CborSerializer › should allow maps to be serialized with useTag259ForMaps option true

### `unit/serializers/index.spec.js`

- `unit/serializers/index.spec.js#01-should-resolve-null-from-undefined` Test Serializers resolver › should resolve null from undefined
- `unit/serializers/index.spec.js#02-should-resolve-jsonserializer-from-obj-without-type` Test Serializers resolver › should resolve JSONSerializer from obj without type
- `unit/serializers/index.spec.js#03-should-resolve-jsonserializer-from-obj` Test Serializers resolver › should resolve JSONSerializer from obj
- `unit/serializers/index.spec.js#04-should-throw-error-if-type-if-not-correct` Test Serializers resolver › should throw error if type if not correct
- `unit/serializers/index.spec.js#05-should-throw-error-if-type-if-not-correct` Test Serializers register › should throw error if type if not correct
- `unit/serializers/index.spec.js#06-should-register-new-type` Test Serializers register › should register new type
- `unit/serializers/index.spec.js#07-should-find-the-new-type` Test Serializers register › should find the new type

### `unit/serializers/json-extended.spec.js`

- `unit/serializers/json-extended.spec.js#01-should-create-an-empty-options` Test JSONExtSerializer constructor › should create an empty options
- `unit/serializers/json-extended.spec.js#02-should-create-with-options` Test JSONExtSerializer constructor › should create with options
- `unit/serializers/json-extended.spec.js#03-should-serialize-bigint-data` Test JSONExtSerializer › should serialize bigint data
- `unit/serializers/json-extended.spec.js#04-should-serialize-date-data` Test JSONExtSerializer › should serialize Date data
- `unit/serializers/json-extended.spec.js#05-should-serialize-map-data` Test JSONExtSerializer › should serialize Map data
- `unit/serializers/json-extended.spec.js#06-should-serialize-set-data` Test JSONExtSerializer › should serialize Set data
- `unit/serializers/json-extended.spec.js#07-should-serialize-buffer-data` Test JSONExtSerializer › should serialize Buffer data
- `unit/serializers/json-extended.spec.js#08-should-serialize-regexp-data` Test JSONExtSerializer › should serialize RegExp data
- `unit/serializers/json-extended.spec.js#09-should-serialize-custom-class` Test JSONExtSerializer › should serialize custom class
- `unit/serializers/json-extended.spec.js#10-should-not-corrupt-strings-starting-with-prefix` Test JSONExtSerializer › should not corrupt strings starting with [[ prefix
- `unit/serializers/json-extended.spec.js#11-should-not-corrupt-strings-starting-with-custom-type-prefix` Test JSONExtSerializer › should not corrupt strings starting with custom type prefix
- `unit/serializers/json-extended.spec.js#12-should-serialize-the-event-packet` Test JSONExtSerializer › should serialize the event packet

### `unit/serializers/json.spec.js`

- `unit/serializers/json.spec.js#01-should-create-an-empty-options` Test JSONSerializer constructor › should create an empty options
- `unit/serializers/json.spec.js#02-should-serialize-the-event-packet` Test JSONSerializer › should serialize the event packet

### `unit/serializers/msgpack.spec.js`

- `unit/serializers/msgpack.spec.js#01-should-create-an-empty-options` Test MsgPackSerializer constructor › should create an empty options
- `unit/serializers/msgpack.spec.js#02-should-serialize-the-event-packet-with-utc-string` Test MsgPackSerializer › should serialize the event packet (with UTC String)
- `unit/serializers/msgpack.spec.js#03-should-serialize-the-event-packet-date-time-ends-000z-using-` Test MsgPackSerializer › should serialize the event packet (date time ends 000Z using UTC)
- `unit/serializers/msgpack.spec.js#04-should-serialize-the-event-packet-date-time-ends-with-001z-a` Test MsgPackSerializer › should serialize the event packet (date time ends with 001Z and using UTC)
- `unit/serializers/msgpack.spec.js#05-should-serialize-the-event-packet-date-time-ends-with-000z-w` Test MsgPackSerializer › should serialize the event packet (date time ends with 000Z without UTC)
- `unit/serializers/msgpack.spec.js#06-should-serialize-the-event-packet-date-time-ends-with-001z-w` Test MsgPackSerializer › should serialize the event packet (date time ends with 001Z without UTC)

### `unit/serializers/notepack.spec.js`

- `unit/serializers/notepack.spec.js#01-should-create-an-empty-options` Test NotePackSerializer constructor › should create an empty options
- `unit/serializers/notepack.spec.js#02-should-serialize-the-event-packet-with-utc-date-string` Test NotePackSerializer › should serialize the event packet with UTC date string
- `unit/serializers/notepack.spec.js#03-should-serialize-the-event-packet-date-ends-with-000z-using-` Test NotePackSerializer › should serialize the event packet (date ends with 000z using UTC)
- `unit/serializers/notepack.spec.js#04-should-serialize-the-event-packet-date-ends-with-001z-using-` Test NotePackSerializer › should serialize the event packet (date ends with 001z using UTC)
- `unit/serializers/notepack.spec.js#05-should-serialize-the-event-packet-date-ends-with-000z-withou` Test NotePackSerializer › should serialize the event packet (date ends with 000z without UTC)
- `unit/serializers/notepack.spec.js#06-should-serialize-the-event-packet-date-ends-with-001z-withou` Test NotePackSerializer › should serialize the event packet (date ends with 001z without UTC)

### `unit/registry/action-catalog.spec.js`

- `unit/registry/action-catalog.spec.js#01-test-constructor` Test ActionCatalog constructor › test constructor
- `unit/registry/action-catalog.spec.js#02-should-create-an-endpointlist-and-add-to-actions` Test ActionCatalog methods › should create an EndpointList and add to 'actions'
- `unit/registry/action-catalog.spec.js#03-should-not-create-a-new-endpointlist-just-add-new-node` Test ActionCatalog methods › should not create a new EndpointList just add new node
- `unit/registry/action-catalog.spec.js#04-should-return-the-list` Test ActionCatalog methods › should return the list
- `unit/registry/action-catalog.spec.js#05-should-call-list-removebynodeid` Test ActionCatalog methods › should call list.removeByNodeID
- `unit/registry/action-catalog.spec.js#06-should-call-list-removebyservice` Test ActionCatalog methods › should call list.removeByService
- `unit/registry/action-catalog.spec.js#07-should-return-with-action-list` Test ActionCatalog methods › should return with action list
- `unit/registry/action-catalog.spec.js#08-should-create-an-endpointlist-and-add-to-actions` Test ActionCatalog add method › should create an EndpointList and add to 'actions'
- `unit/registry/action-catalog.spec.js#09-should-create-an-endpointlist-with-custom-strategy` Test ActionCatalog add method › should create an EndpointList with custom strategy

### `unit/registry/endpoint-action.spec.js`

- `unit/registry/endpoint-action.spec.js#01-should-set-properties` Test ActionEndpoint › should set properties
- `unit/registry/endpoint-action.spec.js#02-shoud-update-action` Test ActionEndpoint › shoud update action

### `unit/registry/endpoint-event.spec.js`

- `unit/registry/endpoint-event.spec.js#01-should-set-properties` Test EventEndpoint › should set properties
- `unit/registry/endpoint-event.spec.js#02-shoud-update-event` Test EventEndpoint › shoud update event

### `unit/registry/endpoint-list.spec.js`

- `unit/registry/endpoint-list.spec.js#01-should-create-a-new-list` Test EndpointList constructor › should create a new list
- `unit/registry/endpoint-list.spec.js#02-should-set-internal-flag` Test EndpointList constructor › should set internal flag
- `unit/registry/endpoint-list.spec.js#03-should-add-a-new-endpoint` Test EndpointList.add › should add a new Endpoint
- `unit/registry/endpoint-list.spec.js#04-should-add-a-new-local-endpoint` Test EndpointList.add › should add a new local Endpoint
- `unit/registry/endpoint-list.spec.js#05-should-update-action-on-existing-endpoint` Test EndpointList.add › should update action on existing endpoint
- `unit/registry/endpoint-list.spec.js#06-should-return-null-if-empty` Test EndpointList.getFirst › should return null if empty
- `unit/registry/endpoint-list.spec.js#07-should-return-the-first-endpoint` Test EndpointList.getFirst › should return the first endpoint
- `unit/registry/endpoint-list.spec.js#08-should-call-strategy-select` Test EndpointList.select › should call strategy select
- `unit/registry/endpoint-list.spec.js#09-should-throw-exception-if-select-return-with-null` Test EndpointList.select › should throw exception if select return with null
- `unit/registry/endpoint-list.spec.js#10-should-return-null-if-no-endpoints` Test EndpointList.next › should return null if no endpoints
- `unit/registry/endpoint-list.spec.js#11-should-return-only-one-ep` Test EndpointList.next › should return only one ep
- `unit/registry/endpoint-list.spec.js#12-should-return-null-if-only-one-is-not-available` Test EndpointList.next › should return null if only one is not available
- `unit/registry/endpoint-list.spec.js#13-should-return-local-item-is-preferlocal-is-true-local-item-i` Test EndpointList.next › should return local item is preferLocal is true && local item is available
- `unit/registry/endpoint-list.spec.js#14-should-call-select-if-no-local-ep` Test EndpointList.next › should call select if no local ep
- `unit/registry/endpoint-list.spec.js#15-should-call-select-if-no-local-ep` Test EndpointList.next › should call select if no local ep
- `unit/registry/endpoint-list.spec.js#16-should-find-the-first-available-ep` Test EndpointList.next › should find the first available ep
- `unit/registry/endpoint-list.spec.js#17-should-return-null-if-no-available-ep` Test EndpointList.next › should return null, if no available ep
- `unit/registry/endpoint-list.spec.js#18-should-return-null-if-internal-localendpoint-is-not-availabl` Test EndpointList.next › should return null if internal & localEndpoint is not available
- `unit/registry/endpoint-list.spec.js#19-should-return-always-localendpoint-if-internal` Test EndpointList.next › should return always localEndpoint if internal
- `unit/registry/endpoint-list.spec.js#20-should-return-null-if-no-endpoints` Test EndpointList.nextLocal › should return null if no endpoints
- `unit/registry/endpoint-list.spec.js#21-should-return-only-one-ep` Test EndpointList.nextLocal › should return only one ep
- `unit/registry/endpoint-list.spec.js#22-should-return-null-if-only-one-is-not-available` Test EndpointList.nextLocal › should return null if only one is not available
- `unit/registry/endpoint-list.spec.js#23-should-call-select-if-there-are-more-ep` Test EndpointList.nextLocal › should call select if there are more ep
- `unit/registry/endpoint-list.spec.js#24-should-find-the-first-available-ep` Test EndpointList.nextLocal › should find the first available ep
- `unit/registry/endpoint-list.spec.js#25-should-return-null-if-no-available-ep` Test EndpointList.nextLocal › should return null, if no available ep
- `unit/registry/endpoint-list.spec.js#26-should-return-the-correct-value` Test EndpointList.hasAvailable › should return the correct value
- `unit/registry/endpoint-list.spec.js#27-should-return-the-correct-value` Test EndpointList.hasLocal › should return the correct value
- `unit/registry/endpoint-list.spec.js#28-should-return-the-correct-ep` Test EndpointList.getEndpointByNodeID › should return the correct ep
- `unit/registry/endpoint-list.spec.js#29-should-return-null` Test EndpointList.getEndpointByNodeID › should return null
- `unit/registry/endpoint-list.spec.js#30-should-return-the-correct-ep` Test EndpointList.hasNodeID › should return the correct ep
- `unit/registry/endpoint-list.spec.js#31-should-remove-endpoints-for-service-1` Test EndpointList.removeByService › should remove endpoints for service-1
- `unit/registry/endpoint-list.spec.js#32-should-remove-endpoints-for-service-1` Test EndpointList.removeByNodeID › should remove endpoints for service-1
- `unit/registry/endpoint-list.spec.js#33-should-remove-endpoints-for-service-1` Test EndpointList.setLocalEndpoints › should remove endpoints for service-1

### `unit/registry/endpoint.spec.js`

- `unit/registry/endpoint.spec.js#01-should-set-properties` Test Endpoint › should set properties
- `unit/registry/endpoint.spec.js#02-shoud-unavailable` Test Endpoint › shoud unAvailable
- `unit/registry/endpoint.spec.js#03-should-create-local-ep` Test Endpoint › should create local ep

### `unit/registry/event-catalog.spec.js`

- `unit/registry/event-catalog.spec.js#01-test-without-cb` Test EventCatalog constructor › test without CB
- `unit/registry/event-catalog.spec.js#02-should-create-an-endpointlist-and-add-to-events` Test EventCatalog methods › should create an EndpointList and add to 'events'
- `unit/registry/event-catalog.spec.js#03-should-not-create-a-new-endpointlist-just-add-new-node` Test EventCatalog methods › should not create a new EndpointList just add new node
- `unit/registry/event-catalog.spec.js#04-should-return-the-list` Test EventCatalog methods › should return the list
- `unit/registry/event-catalog.spec.js#05-should-call-list-removebynodeid` Test EventCatalog methods › should call list.removeByNodeID
- `unit/registry/event-catalog.spec.js#06-should-call-list-removebyservice` Test EventCatalog methods › should call list.removeByService
- `unit/registry/event-catalog.spec.js#07-should-return-with-event-list` Test EventCatalog methods › should return with event list
- `unit/registry/event-catalog.spec.js#08-should-return-balanced-endpoint-list-for-user-created` Test EventCatalog.getBalancedEndpoints & getAllEndpoints › should return balanced endpoint list for 'user.created'
- `unit/registry/event-catalog.spec.js#09-should-return-balanced-endpoint-list-for-user-updated` Test EventCatalog.getBalancedEndpoints & getAllEndpoints › should return balanced endpoint list for 'user.updated'
- `unit/registry/event-catalog.spec.js#10-should-return-balanced-endpoint-list-for-user-created-on-gro` Test EventCatalog.getBalancedEndpoints & getAllEndpoints › should return balanced endpoint list for 'user.created' on group 'payment'
- `unit/registry/event-catalog.spec.js#11-should-return-all-endpoint` Test EventCatalog.getBalancedEndpoints & getAllEndpoints › should return all endpoint
- `unit/registry/event-catalog.spec.js#12-should-return-all-endpoint-with-groups` Test EventCatalog.getBalancedEndpoints & getAllEndpoints › should return all endpoint with groups
- `unit/registry/event-catalog.spec.js#13-should-return-all-endpoint-with-matches` Test EventCatalog.getBalancedEndpoints & getAllEndpoints › should return all endpoint with matches
- `unit/registry/event-catalog.spec.js#14-should-return-empty-list-with-matches` Test EventCatalog.getBalancedEndpoints & getAllEndpoints › should return empty list with matches
- `unit/registry/event-catalog.spec.js#15-should-collect-groups-for-event-user-created` Test getGroups › should collect groups for event 'user.created'
- `unit/registry/event-catalog.spec.js#16-should-broadcast-local-handlers-without-groups` Test EventCatalog.emitLocalServices › should broadcast local handlers without groups
- `unit/registry/event-catalog.spec.js#17-should-broadcast-local-handlers-with-groups` Test EventCatalog.emitLocalServices › should broadcast local handlers with groups
- `unit/registry/event-catalog.spec.js#18-should-balance-local-handlers-without-groups` Test EventCatalog.emitLocalServices › should balance local handlers without groups
- `unit/registry/event-catalog.spec.js#19-should-balance-local-handlers-with-groups` Test EventCatalog.emitLocalServices › should balance local handlers with groups
- `unit/registry/event-catalog.spec.js#20-should-add-catch-handler-to-result` Test EventCatalog.callEventHandler › should add catch handler to result
- `unit/registry/event-catalog.spec.js#21-should-catch-error` Test EventCatalog.callEventHandler › should catch error
- `unit/registry/event-catalog.spec.js#22-should-create-an-endpointlist-and-add-to-events` Test EventCatalog add method › should create an EndpointList and add to 'events'
- `unit/registry/event-catalog.spec.js#23-should-create-an-endpointlist-with-custom-strategy` Test EventCatalog add method › should create an EndpointList with custom strategy

### `unit/registry/node-catalog.spec.js`

- `unit/registry/node-catalog.spec.js#01-test-properties` Test NodeCatalog constructor › test properties
- `unit/registry/node-catalog.spec.js#02-should-load-local-values` Test NodeCatalog localNode › should load local values
- `unit/registry/node-catalog.spec.js#03-should-add-new-nodes` Test NodeCatalog.add & has & get › should add new nodes
- `unit/registry/node-catalog.spec.js#04-should-add-new-nodes` Test NodeCatalog.processNodeInfo › should add new nodes
- `unit/registry/node-catalog.spec.js#05-should-update-exist-node` Test NodeCatalog.processNodeInfo › should update exist node
- `unit/registry/node-catalog.spec.js#06-should-not-update-node-services` Test NodeCatalog.processNodeInfo › should not update node services
- `unit/registry/node-catalog.spec.js#07-should-update-exist-node-and-send-reconnected-event` Test NodeCatalog.processNodeInfo › should update exist node and send reconnected event
- `unit/registry/node-catalog.spec.js#08-should-call-disconnected-unregister-services` Test NodeCatalog.disconnected › should call disconnected & unregister services
- `unit/registry/node-catalog.spec.js#09-should-call-disconnected-unregister-services-unexpected` Test NodeCatalog.disconnected › should call disconnected & unregister services (unexpected)
- `unit/registry/node-catalog.spec.js#10-should-return-with-node-list` Test NodeCatalog.list › should return with node list
- `unit/registry/node-catalog.spec.js#11-should-return-node-list-with-services` Test NodeCatalog.list › should return node list with services
- `unit/registry/node-catalog.spec.js#12-should-return-node-list-with-services` Test NodeCatalog.list › should return node list with services
- `unit/registry/node-catalog.spec.js#13-should-return-with-node-list-array` Test NodeCatalog.toArray › should return with node list array

### `unit/registry/node.spec.js`

- `unit/registry/node.spec.js#01-should-create-a-new-node` Test Node › should create a new Node
- `unit/registry/node.spec.js#02-should-update-props` Test Node › Test update › should update props
- `unit/registry/node.spec.js#03-should-update-seq-if-later` Test Node › Test update › should update 'seq' if later
- `unit/registry/node.spec.js#04-should-not-update-seq-if-earlier` Test Node › Test update › should not update 'seq' if earlier
- `unit/registry/node.spec.js#05-should-update-seq-if-reconnected` Test Node › Test update › should update 'seq' if reconnected
- `unit/registry/node.spec.js#06-should-update-local-info` Test Node › should update local info
- `unit/registry/node.spec.js#07-should-update-heartbeat-props` Test Node › should update heartbeat props
- `unit/registry/node.spec.js#08-should-set-unavailable` Test Node › should set unavailable

### `unit/registry/registry.spec.js`

- `unit/registry/registry.spec.js#01-test-properties` Test Registry constructor › test properties
- `unit/registry/registry.spec.js#02-test-different-strategy` Test Registry constructor › test different strategy
- `unit/registry/registry.spec.js#03-test-different-discoverer` Test Registry constructor › test different discoverer
- `unit/registry/registry.spec.js#04-should-register-metrics` Test Registry constructor › should register metrics
- `unit/registry/registry.spec.js#05-should-call-discoverer-init` Test Registry.init › should call discoverer.init
- `unit/registry/registry.spec.js#06-should-call-discoverer-stop` Test Registry.stop › should call discoverer.stop
- `unit/registry/registry.spec.js#07-should-call-register-methods` Test Registry.registerLocalService › should call register methods
- `unit/registry/registry.spec.js#08-should-not-call-register-methods-but-increment-seq` Test Registry.registerLocalService › should not call register methods, but increment seq
- `unit/registry/registry.spec.js#09-should-call-services-add` Test Registry.registerServices › should call services.add
- `unit/registry/registry.spec.js#10-should-update-service-actions-events` Test Registry.registerServices › should update service, actions & events
- `unit/registry/registry.spec.js#11-should-remove-old-service` Test Registry.registerServices › should remove old service
- `unit/registry/registry.spec.js#12-should-call-services-remove-method` Test Registry.unregisterService & unregisterServicesByNode › should call services remove method
- `unit/registry/registry.spec.js#13-should-call-services-remove-method-with-local-nodeid` Test Registry.unregisterService & unregisterServicesByNode › should call services remove method with local nodeID
- `unit/registry/registry.spec.js#14-should-call-services-removeallbynodeid-method` Test Registry.unregisterService & unregisterServicesByNode › should call services removeAllByNodeID method
- `unit/registry/registry.spec.js#15-should-call-actions-add-service-addaction-methods` Test Registry.registerActions › should call actions add & service addAction methods
- `unit/registry/registry.spec.js#16-should-not-call-actions-add-service-addaction-methods-if-has` Test Registry.registerActions › should not call actions add & service addAction methods if has visibility
- `unit/registry/registry.spec.js#17-check-if-not-set-visibility` Test Registry.checkActionVisibility › check if not set visibility
- `unit/registry/registry.spec.js#18-check-if-set-visibility-to-published` Test Registry.checkActionVisibility › check if set visibility to 'published'
- `unit/registry/registry.spec.js#19-check-if-set-visibility-to-public` Test Registry.checkActionVisibility › check if set visibility to 'public'
- `unit/registry/registry.spec.js#20-check-if-set-visibility-to-protected` Test Registry.checkActionVisibility › check if set visibility to 'protected'
- `unit/registry/registry.spec.js#21-check-if-set-visibility-to-private` Test Registry.checkActionVisibility › check if set visibility to 'private'
- `unit/registry/registry.spec.js#22-should-call-actions-remove-method` Test Registry.unregisterAction › should call actions remove method
- `unit/registry/registry.spec.js#23-should-call-events-add-service-addevent-methods` Test Registry.registerEvents › should call events add & service addEvent methods
- `unit/registry/registry.spec.js#24-should-call-events-remove-method` Test Registry.unregisterEvent › should call events remove method
- `unit/registry/registry.spec.js#25-should-not-call-registry-getlocalnodeservices-if-broker-is-n` Test Registry.regenerateLocalRawInfo › should not call registry getLocalNodeServices if broker is not started
- `unit/registry/registry.spec.js#26-should-increment-seq-even-if-broker-has-not-started-yet` Test Registry.regenerateLocalRawInfo › should increment seq even if broker has NOT started yet
- `unit/registry/registry.spec.js#27-should-call-registry-getlocalnodeservices-and-return-with-lo` Test Registry.regenerateLocalRawInfo › should call registry getLocalNodeServices and return with local rawInfo
- `unit/registry/registry.spec.js#28-should-call-registry-regeneratelocalrawinfo-if-no-rawinfo` Test Registry.getLocalNodeInfo › should call registry.regenerateLocalRawInfo if no rawInfo
- `unit/registry/registry.spec.js#29-should-not-call-registry-regeneratelocalrawinfo-if-has-rawin` Test Registry.getLocalNodeInfo › should not call registry.regenerateLocalRawInfo if has rawInfo
- `unit/registry/registry.spec.js#30-should-call-registry-regeneratelocalrawinfo-if-has-rawinfo-f` Test Registry.getLocalNodeInfo › should call registry.regenerateLocalRawInfo if has rawInfo && force
- `unit/registry/registry.spec.js#31-should-call-registry-nodes-get-method-and-return-with-rawinf` Test Registry.getNodeInfo › should call registry.nodes.get method and return with rawInfo
- `unit/registry/registry.spec.js#32-should-call-registry-nodes-get-method-and-getlocalnodeinfo` Test Registry.getNodeInfo › should call registry.nodes.get method and getLocalNodeInfo
- `unit/registry/registry.spec.js#33-should-call-registry-nodes-get-method-and-getlocalnodeinfo` Test Registry.getNodeInfo › should call registry.nodes.get method and getLocalNodeInfo
- `unit/registry/registry.spec.js#34-should-call-registry-nodes-processnodeinfo-method` Test Registry.processNodeInfo › should call registry.nodes.processNodeInfo method
- `unit/registry/registry.spec.js#35-should-call-registry-nodes-list-method` Test Registry.getNodeList › should call registry.nodes.list method
- `unit/registry/registry.spec.js#36-should-call-registry-services-list-method` Test Registry.getServiceList › should call registry.services.list method
- `unit/registry/registry.spec.js#37-should-call-registry-actions-list-method` Test Registry.getActionList › should call registry.actions.list method
- `unit/registry/registry.spec.js#38-should-call-registry-events-list-method` Test Registry.getEventList › should call registry.events.list method
- `unit/registry/registry.spec.js#39-should-call-registry-events-list-method` Test Registry.getNodeRawList › should call registry.events.list method
- `unit/registry/registry.spec.js#40-should-call-registry-services-has-method` Test Registry.hasService › should call registry.services.has method
- `unit/registry/registry.spec.js#41-should-call-registry-services-has-method-with-nodeid` Test Registry.hasService › should call registry.services.has method with nodeID

### `unit/registry/service-catalog.spec.js`

- `unit/registry/service-catalog.spec.js#01-test-without-cb` Test ServiceCatalog constructor › test without CB
- `unit/registry/service-catalog.spec.js#02-should-create-a-serviceitem-and-add-to-events` Test ServiceCatalog methods › should create a ServiceItem and add to 'events'
- `unit/registry/service-catalog.spec.js#03-should-be-find-the-service` Test ServiceCatalog methods › should be find the service
- `unit/registry/service-catalog.spec.js#04-should-be-find-the-service` Test ServiceCatalog methods › should be find the service
- `unit/registry/service-catalog.spec.js#05-should-remove-action-event-endpoints-by-nodeid` Test ServiceCatalog methods › should remove action & event endpoints by nodeID
- `unit/registry/service-catalog.spec.js#06-should-remove-actions-events-by-service` Test ServiceCatalog methods › should remove actions & events by service
- `unit/registry/service-catalog.spec.js#07-should-return-with-service-list` Test ServiceCatalog methods › should return with service list
- `unit/registry/service-catalog.spec.js#08-should-merge-actions-events-when-grouping-multiple-nodes-for` Test ServiceCatalog methods › should merge actions/events when grouping multiple nodes for the same service
- `unit/registry/service-catalog.spec.js#09-should-not-merge-protected-actions-or-internal-events-when-g` Test ServiceCatalog methods › should not merge protected actions or internal events when grouping
- `unit/registry/service-catalog.spec.js#10-should-not-overwrite-first-node-action-with-second-node-vers` Test ServiceCatalog methods › should not overwrite first-node action with second-node version when grouping
- `unit/registry/service-catalog.spec.js#11-should-return-with-service-list-for-info` Test ServiceCatalog methods › should return with service list for info

### `unit/registry/service-item.spec.js`

- `unit/registry/service-item.spec.js#01-should-create-new-serviceitem` Test ServiceItem without version › should create new ServiceItem
- `unit/registry/service-item.spec.js#02-should-check-equals-services` Test ServiceItem without version › should check equals services
- `unit/registry/service-item.spec.js#03-should-update-props` Test ServiceItem without version › should update props
- `unit/registry/service-item.spec.js#04-should-add-actions` Test ServiceItem without version › should add actions
- `unit/registry/service-item.spec.js#05-should-add-events` Test ServiceItem without version › should add events
- `unit/registry/service-item.spec.js#06-should-create-new-serviceitem` Test ServiceItem with version › should create new ServiceItem
- `unit/registry/service-item.spec.js#07-should-check-equals-services` Test ServiceItem with version › should check equals services
- `unit/registry/service-item.spec.js#08-should-update-props` Test ServiceItem with version › should update props

### `unit/registry/discoverers/base.spec.js`

- `unit/registry/discoverers/base.spec.js#01-test-constructor-without-opts` Test BaseDiscoverer constructor › test constructor without opts
- `unit/registry/discoverers/base.spec.js#02-test-constructor-with-opts` Test BaseDiscoverer constructor › test constructor with opts
- `unit/registry/discoverers/base.spec.js#03-init-without-opts-transit` Test BaseDiscoverer 'init' method › init without opts & transit
- `unit/registry/discoverers/base.spec.js#04-init-with-opts-transit` Test BaseDiscoverer 'init' method › init with opts & transit
- `unit/registry/discoverers/base.spec.js#05-should-stop-timers` Test BaseDiscoverer 'stop' method › should stop timers
- `unit/registry/discoverers/base.spec.js#06-should-do-nothing-if-no-init` Test BaseDiscoverer 'stop' method › should do nothing if no init
- `unit/registry/discoverers/base.spec.js#07-should-create-timers` Test BaseDiscoverer 'startHeartbeatTimers' method › should create timers
- `unit/registry/discoverers/base.spec.js#08-should-stop-timers` Test BaseDiscoverer 'stopHeartbeatTimers' method › should stop timers
- `unit/registry/discoverers/base.spec.js#09-should-stop-timers` Test BaseDiscoverer 'disableHeartbeat' method › should stop timers
- `unit/registry/discoverers/base.spec.js#10-should-update-local-node-call-sendheartbeat` Test BaseDiscoverer 'beat' method › should update local node & call sendHeartbeat
- `unit/registry/discoverers/base.spec.js#11-should-set-lastheartbeattime` Test BaseDiscoverer 'checkRemoteNodes' method › should set lastHeartbeatTime
- `unit/registry/discoverers/base.spec.js#12-should-call-disconnected-if-available` Test BaseDiscoverer 'checkRemoteNodes' method › should call disconnected if available
- `unit/registry/discoverers/base.spec.js#13-should-not-call-disconnected-if-time-between` Test BaseDiscoverer 'checkRemoteNodes' method › should not call disconnected if time between
- `unit/registry/discoverers/base.spec.js#14-should-not-call-disconnected-if-not-available` Test BaseDiscoverer 'checkRemoteNodes' method › should not call disconnected if not available
- `unit/registry/discoverers/base.spec.js#15-should-not-call-disconnected-if-local` Test BaseDiscoverer 'checkRemoteNodes' method › should not call disconnected if local
- `unit/registry/discoverers/base.spec.js#16-should-not-call-disconnected-if-disabled` Test BaseDiscoverer 'checkRemoteNodes' method › should not call disconnected if disabled
- `unit/registry/discoverers/base.spec.js#17-should-set-lastheartbeattime` Test BaseDiscoverer 'checkOfflineNodes' method › should set lastHeartbeatTime
- `unit/registry/discoverers/base.spec.js#18-should-call-delete-if-not-available` Test BaseDiscoverer 'checkOfflineNodes' method › should call delete if not available
- `unit/registry/discoverers/base.spec.js#19-should-not-call-delete-if-time-between` Test BaseDiscoverer 'checkOfflineNodes' method › should not call delete if time between
- `unit/registry/discoverers/base.spec.js#20-should-not-call-delete-if-available` Test BaseDiscoverer 'checkOfflineNodes' method › should not call delete if available
- `unit/registry/discoverers/base.spec.js#21-should-not-call-delete-if-local` Test BaseDiscoverer 'checkOfflineNodes' method › should not call delete if local
- `unit/registry/discoverers/base.spec.js#22-should-not-call-delete-if-disabled` Test BaseDiscoverer 'checkOfflineNodes' method › should not call delete if disabled
- `unit/registry/discoverers/base.spec.js#23-should-call-discovernode-if-unknown` Test BaseDiscoverer 'heartbeatReceived' method › should call discoverNode if unknown
- `unit/registry/discoverers/base.spec.js#24-should-call-discovernode-if-node-is-not-available` Test BaseDiscoverer 'heartbeatReceived' method › should call discoverNode if node is not available
- `unit/registry/discoverers/base.spec.js#25-should-call-discovernode-if-seq-is-different` Test BaseDiscoverer 'heartbeatReceived' method › should call discoverNode if seq is different
- `unit/registry/discoverers/base.spec.js#26-should-call-discovernode-if-instanceid-different` Test BaseDiscoverer 'heartbeatReceived' method › should call discoverNode if instanceID different
- `unit/registry/discoverers/base.spec.js#27-should-call-heartbeat-if-instanceid-seq-same` Test BaseDiscoverer 'heartbeatReceived' method › should call heartbeat if instanceID & seq same
- `unit/registry/discoverers/base.spec.js#28-should-call-heartbeat-if-no-instanceid-in-payload` Test BaseDiscoverer 'heartbeatReceived' method › should call heartbeat if no instanceID in payload
- `unit/registry/discoverers/base.spec.js#29-should-call-heartbeat-if-not-seq-in-payload` Test BaseDiscoverer 'heartbeatReceived' method › should call heartbeat if not seq in payload
- `unit/registry/discoverers/base.spec.js#30-should-call-registry-processnodeinfo` Test BaseDiscoverer 'processRemoteNodeInfo' method › should call registry processNodeInfo
- `unit/registry/discoverers/base.spec.js#31-should-do-nothing-if-no-transporter` Test BaseDiscoverer 'sendHeartbeat' method › should do nothing if no transporter
- `unit/registry/discoverers/base.spec.js#32-should-call-transit-sendheartbeat-if-has-transporter` Test BaseDiscoverer 'sendHeartbeat' method › should call transit.sendHeartbeat if has transporter
- `unit/registry/discoverers/base.spec.js#33-should-do-nothing-if-no-transporter` Test BaseDiscoverer 'localNodeDisconnected' method › should do nothing if no transporter
- `unit/registry/discoverers/base.spec.js#34-should-call-transit-senddisconnectpacket-if-has-transporter` Test BaseDiscoverer 'localNodeDisconnected' method › should call transit.sendDisconnectPacket if has transporter
- `unit/registry/discoverers/base.spec.js#35-should-call-sendlocalnodeinfo` Test BaseDiscoverer 'remoteNodeDisconnected' method › should call sendLocalNodeInfo

### `unit/registry/discoverers/etcd3.spec.js`

- `unit/registry/discoverers/etcd3.spec.js#01-test-constructor-without-opts` Test Etcd3Discoverer constructor › test constructor without opts
- `unit/registry/discoverers/etcd3.spec.js#02-test-constructor-with-opts` Test Etcd3Discoverer constructor › test constructor with opts
- `unit/registry/discoverers/etcd3.spec.js#03-init-without-opts` Test Etcd3Discoverer 'init' method › init without opts
- `unit/registry/discoverers/etcd3.spec.js#04-init-with-opts` Test Etcd3Discoverer 'init' method › init with opts
- `unit/registry/discoverers/etcd3.spec.js#05-should-call-client-quit` Test Etcd3Discoverer 'stop' method › should call client quit
- `unit/registry/discoverers/etcd3.spec.js#06-should-do-nothing-if-no-client` Test Etcd3Discoverer 'stop' method › should do nothing if no client
- `unit/registry/discoverers/etcd3.spec.js#07-should-register-metrics` Test Etcd3Discoverer 'registerMoleculerMetrics' method › should register metrics
- `unit/registry/discoverers/etcd3.spec.js#08-should-create-leasebeat-set-hb-key-on-etcd3-call-collectnode` Test Etcd3Discoverer 'sendHeartbeat' method › should create leaseBeat & set HB key on etcd3 & call collectNodes
- `unit/registry/discoverers/etcd3.spec.js#09-should-set-hb-key-without-del-if-seq-is-same` Test Etcd3Discoverer 'sendHeartbeat' method › should set HB key without del if seq is same
- `unit/registry/discoverers/etcd3.spec.js#10-should-recreate-lease-if-seq-is-same` Test Etcd3Discoverer 'sendHeartbeat' method › should recreate lease if seq is same
- `unit/registry/discoverers/etcd3.spec.js#11-should-broadcast-an-error` Test Etcd3Discoverer 'sendHeartbeat' method › should broadcast an error
- `unit/registry/discoverers/etcd3.spec.js#12-should-handle-empty-list` Test Etcd3Discoverer 'collectOnlineNodes' method › should handle empty list
- `unit/registry/discoverers/etcd3.spec.js#13-should-disconnect-previous-nodes` Test Etcd3Discoverer 'collectOnlineNodes' method › should disconnect previous nodes
- `unit/registry/discoverers/etcd3.spec.js#14-should-add-new-nodes-full-check` Test Etcd3Discoverer 'collectOnlineNodes' method › should add new nodes (full check)
- `unit/registry/discoverers/etcd3.spec.js#15-should-add-new-nodes-fast-check` Test Etcd3Discoverer 'collectOnlineNodes' method › should add new nodes (fast check)
- `unit/registry/discoverers/etcd3.spec.js#16-should-call-processremotenodeinfo-if-data-received` Test Etcd3Discoverer 'discoverNode' method › should call processRemoteNodeInfo if data received
- `unit/registry/discoverers/etcd3.spec.js#17-should-handle-if-data-is-invalid` Test Etcd3Discoverer 'discoverNode' method › should handle if data is invalid
- `unit/registry/discoverers/etcd3.spec.js#18-should-handle-if-no-data` Test Etcd3Discoverer 'discoverNode' method › should handle if no data
- `unit/registry/discoverers/etcd3.spec.js#19-should-call-collectonlinenodes` Test Etcd3Discoverer 'discoverAllNodes' method › should call collectOnlineNodes
- `unit/registry/discoverers/etcd3.spec.js#20-should-send-info-call-recreateinfoupdatetimer-beat` Test Etcd3Discoverer 'sendLocalNodeInfo' method › should send INFO & call recreateInfoUpdateTimer & beat
- `unit/registry/discoverers/etcd3.spec.js#21-should-send-info-call-recreateinfoupdatetimer-not-beat` Test Etcd3Discoverer 'sendLocalNodeInfo' method › should send INFO & call recreateInfoUpdateTimer & NOT beat
- `unit/registry/discoverers/etcd3.spec.js#22-should-recreate-lease-if-seq-is-same` Test Etcd3Discoverer 'sendLocalNodeInfo' method › should recreate lease if seq is same
- `unit/registry/discoverers/etcd3.spec.js#23-should-recreate-lease-if-seq-is-same-call-makebalancedsubscr` Test Etcd3Discoverer 'sendLocalNodeInfo' method › should recreate lease if seq is same & call makeBalancedSubscriptions
- `unit/registry/discoverers/etcd3.spec.js#24-should-handle-error` Test Etcd3Discoverer 'sendLocalNodeInfo' method › should handle error
- `unit/registry/discoverers/etcd3.spec.js#25-should-broadcast-an-error` Test Etcd3Discoverer 'sendLocalNodeInfo' method › should broadcast an error
- `unit/registry/discoverers/etcd3.spec.js#26-should-call-localnodedisconnected-del-scanclean` Test Etcd3Discoverer 'localNodeDisconnected' method › should call localNodeDisconnected & del & scanClean

### `unit/registry/discoverers/index.spec.js`

- `unit/registry/discoverers/index.spec.js#01-should-resolve-default-local-discoverer` Test Discoverers resolver › should resolve default Local discoverer
- `unit/registry/discoverers/index.spec.js#02-should-resolve-local-reporter-from-string` Test Discoverers resolver › should resolve Local reporter from string
- `unit/registry/discoverers/index.spec.js#03-should-resolve-local-discoverer-from-obj` Test Discoverers resolver › should resolve Local discoverer from obj
- `unit/registry/discoverers/index.spec.js#04-should-resolve-local-discoverer-from-instance` Test Discoverers resolver › should resolve Local discoverer from instance
- `unit/registry/discoverers/index.spec.js#05-should-resolve-etcd3-reporter-from-string` Test Discoverers resolver › should resolve Etcd3 reporter from string
- `unit/registry/discoverers/index.spec.js#06-should-resolve-etcd3-reporter-from-connection-string` Test Discoverers resolver › should resolve Etcd3 reporter from connection string
- `unit/registry/discoverers/index.spec.js#07-should-resolve-etcd3-discoverer-from-obj` Test Discoverers resolver › should resolve Etcd3 discoverer from obj
- `unit/registry/discoverers/index.spec.js#08-should-resolve-etcd3-discoverer-from-instance` Test Discoverers resolver › should resolve Etcd3 discoverer from instance
- `unit/registry/discoverers/index.spec.js#09-should-resolve-redis-reporter-from-string` Test Discoverers resolver › should resolve Redis reporter from string
- `unit/registry/discoverers/index.spec.js#10-should-resolve-redis-reporter-from-connection-string` Test Discoverers resolver › should resolve Redis reporter from connection string
- `unit/registry/discoverers/index.spec.js#11-should-resolve-redis-reporter-from-ssl-connection-string` Test Discoverers resolver › should resolve Redis reporter from SSL connection string
- `unit/registry/discoverers/index.spec.js#12-should-resolve-redis-discoverer-from-obj` Test Discoverers resolver › should resolve Redis discoverer from obj
- `unit/registry/discoverers/index.spec.js#13-should-resolve-redis-discoverer-from-instance` Test Discoverers resolver › should resolve Redis discoverer from instance
- `unit/registry/discoverers/index.spec.js#14-should-throw-error-if-not-found-by-name` Test Discoverers resolver › should throw error if not found by name
- `unit/registry/discoverers/index.spec.js#15-should-throw-error-if-type-if-not-correct` Test Discoverer register › should throw error if type if not correct
- `unit/registry/discoverers/index.spec.js#16-should-register-new-type` Test Discoverer register › should register new type
- `unit/registry/discoverers/index.spec.js#17-should-find-the-new-type` Test Discoverer register › should find the new type

### `unit/registry/discoverers/local.spec.js`

- `unit/registry/discoverers/local.spec.js#01-should-do-nothing-if-no-transporter` Test LocalDiscoverer 'discoverNode' method › should do nothing if no transporter
- `unit/registry/discoverers/local.spec.js#02-should-call-transit-discovernode-if-has-transporter` Test LocalDiscoverer 'discoverNode' method › should call transit.discoverNode if has transporter
- `unit/registry/discoverers/local.spec.js#03-should-do-nothing-if-no-transporter` Test LocalDiscoverer 'discoverAllNodes' method › should do nothing if no transporter
- `unit/registry/discoverers/local.spec.js#04-should-call-transit-discovernode-if-has-transporter` Test LocalDiscoverer 'discoverAllNodes' method › should call transit.discoverNode if has transporter
- `unit/registry/discoverers/local.spec.js#05-should-do-nothing-if-no-transporter` Test LocalDiscoverer 'sendLocalNodeInfo' method › should do nothing if no transporter
- `unit/registry/discoverers/local.spec.js#06-should-call-transit-sendnodeinfo-if-has-transporter` Test LocalDiscoverer 'sendLocalNodeInfo' method › should call transit.sendNodeInfo if has transporter
- `unit/registry/discoverers/local.spec.js#07-should-call-makebalancedsubscriptions-if-has-transporter-bal` Test LocalDiscoverer 'sendLocalNodeInfo' method › should call makeBalancedSubscriptions if has transporter & balancer disabled

### `unit/registry/discoverers/redis.spec.js`

- `unit/registry/discoverers/redis.spec.js#01-test-constructor-without-opts` Test RedisDiscoverer constructor › test constructor without opts
- `unit/registry/discoverers/redis.spec.js#02-test-constructor-with-opts` Test RedisDiscoverer constructor › test constructor with opts
- `unit/registry/discoverers/redis.spec.js#03-init-without-opts` Test RedisDiscoverer 'init' method › init without opts
- `unit/registry/discoverers/redis.spec.js#04-init-with-opts` Test RedisDiscoverer 'init' method › init with opts
- `unit/registry/discoverers/redis.spec.js#05-init-redis-cluster-client` Test RedisDiscoverer 'init' method › init Redis cluster client
- `unit/registry/discoverers/redis.spec.js#06-should-register-callbacks` Test RedisDiscoverer 'init' method › check Redis client events › should register callbacks
- `unit/registry/discoverers/redis.spec.js#07-should-broadcast-an-error` Test RedisDiscoverer 'init' method › check Redis client events › should broadcast an error
- `unit/registry/discoverers/redis.spec.js#08-should-not-call-sendlocalnodeinfo` Test RedisDiscoverer 'init' method › check Redis client events › should not call sendLocalNodeInfo
- `unit/registry/discoverers/redis.spec.js#09-should-call-sendlocalnodeinfo` Test RedisDiscoverer 'init' method › check Redis client events › should call sendLocalNodeInfo
- `unit/registry/discoverers/redis.spec.js#10-should-set-reconnecting-property` Test RedisDiscoverer 'init' method › check Redis client events › should set reconnecting property
- `unit/registry/discoverers/redis.spec.js#11-should-call-client-quit` Test RedisDiscoverer 'stop' method › should call client quit
- `unit/registry/discoverers/redis.spec.js#12-should-do-nothing-if-no-client` Test RedisDiscoverer 'stop' method › should do nothing if no client
- `unit/registry/discoverers/redis.spec.js#13-should-register-metrics` Test RedisDiscoverer 'registerMoleculerMetrics' method › should register metrics
- `unit/registry/discoverers/redis.spec.js#14-should-recreate-timer-call-client-expire` Test RedisDiscoverer 'recreateInfoUpdateTimer' method › should recreate timer & call client.expire
- `unit/registry/discoverers/redis.spec.js#15-should-set-hb-key-on-redis-call-collectnodes` Test RedisDiscoverer 'sendHeartbeat' method › should set HB key on Redis & call collectNodes
- `unit/registry/discoverers/redis.spec.js#16-should-set-hb-key-without-del-if-seq-is-same` Test RedisDiscoverer 'sendHeartbeat' method › should set HB key without del if seq is same
- `unit/registry/discoverers/redis.spec.js#17-should-broadcast-an-error` Test RedisDiscoverer 'sendHeartbeat' method › should broadcast an error
- `unit/registry/discoverers/redis.spec.js#18-should-handle-empty-list` Test RedisDiscoverer 'collectOnlineNodes' method › should handle empty list
- `unit/registry/discoverers/redis.spec.js#19-should-disconnect-previous-nodes` Test RedisDiscoverer 'collectOnlineNodes' method › should disconnect previous nodes
- `unit/registry/discoverers/redis.spec.js#20-should-add-new-nodes-full-check` Test RedisDiscoverer 'collectOnlineNodes' method › should add new nodes (full check)
- `unit/registry/discoverers/redis.spec.js#21-should-add-new-nodes-fast-check` Test RedisDiscoverer 'collectOnlineNodes' method › should add new nodes (fast check)
- `unit/registry/discoverers/redis.spec.js#22-should-stop-on-error` Test RedisDiscoverer 'collectOnlineNodes' method › should stop on error
- `unit/registry/discoverers/redis.spec.js#23-should-call-processremotenodeinfo-if-data-received` Test RedisDiscoverer 'discoverNode' method › should call processRemoteNodeInfo if data received
- `unit/registry/discoverers/redis.spec.js#24-should-handle-if-data-is-invalid` Test RedisDiscoverer 'discoverNode' method › should handle if data is invalid
- `unit/registry/discoverers/redis.spec.js#25-should-handle-if-no-data` Test RedisDiscoverer 'discoverNode' method › should handle if no data
- `unit/registry/discoverers/redis.spec.js#26-should-call-collectonlinenodes` Test RedisDiscoverer 'discoverAllNodes' method › should call collectOnlineNodes
- `unit/registry/discoverers/redis.spec.js#27-should-send-info-call-recreateinfoupdatetimer-beat` Test RedisDiscoverer 'sendLocalNodeInfo' method › should send INFO & call recreateInfoUpdateTimer & beat
- `unit/registry/discoverers/redis.spec.js#28-should-send-info-call-recreateinfoupdatetimer-not-beat` Test RedisDiscoverer 'sendLocalNodeInfo' method › should send INFO & call recreateInfoUpdateTimer & NOT beat
- `unit/registry/discoverers/redis.spec.js#29-should-send-info-call-recreateinfoupdatetimer-beat-call-make` Test RedisDiscoverer 'sendLocalNodeInfo' method › should send INFO & call recreateInfoUpdateTimer & beat & call makeBalancedSubscriptions
- `unit/registry/discoverers/redis.spec.js#30-should-handle-error` Test RedisDiscoverer 'sendLocalNodeInfo' method › should handle error
- `unit/registry/discoverers/redis.spec.js#31-should-broadcast-an-error` Test RedisDiscoverer 'sendLocalNodeInfo' method › should broadcast an error
- `unit/registry/discoverers/redis.spec.js#32-should-call-localnodedisconnected-del-scanclean` Test RedisDiscoverer 'localNodeDisconnected' method › should call localNodeDisconnected & del & scanClean
- `unit/registry/discoverers/redis.spec.js#33-should-collect-keys-call-del-with-keys` Test RedisDiscoverer 'scanClean' method › should collect keys & call del with keys
- `unit/registry/discoverers/redis.spec.js#34-should-reject-if-error-occured` Test RedisDiscoverer 'scanClean' method › should reject if error occured

### `unit/middlewares/action-hook.spec.js`

- `unit/middlewares/action-hook.spec.js#01-should-register-hooks` Test ActionHookMiddleware › should register hooks
- `unit/middlewares/action-hook.spec.js#02-should-not-wrap-handler-if-no-hooks` Test ActionHookMiddleware › should not wrap handler if no hooks
- `unit/middlewares/action-hook.spec.js#03-should-call-simple-before-after-hooks` Test ActionHookMiddleware › should call simple before & after hooks
- `unit/middlewares/action-hook.spec.js#04-should-call-simple-error-hooks` Test ActionHookMiddleware › should call simple error hooks
- `unit/middlewares/action-hook.spec.js#05-should-call-multiple-before-after-hooks` Test ActionHookMiddleware › should call multiple before & after hooks
- `unit/middlewares/action-hook.spec.js#06-should-call-multiple-error-hooks` Test ActionHookMiddleware › should call multiple error hooks
- `unit/middlewares/action-hook.spec.js#07-should-call-service-method-hooks-if-the-hook-is-a-string` Test ActionHookMiddleware › should call service method hooks if the hook is a 'string'
- `unit/middlewares/action-hook.spec.js#08-should-call-simple-before-after-hooks` Test ActionHookMiddleware with wildcards › should call simple before & after hooks
- `unit/middlewares/action-hook.spec.js#09-should-call-simple-error-hooks` Test ActionHookMiddleware with wildcards › should call simple error hooks
- `unit/middlewares/action-hook.spec.js#10-should-call-multiple-before-after-hooks` Test ActionHookMiddleware with wildcards › should call multiple before & after hooks
- `unit/middlewares/action-hook.spec.js#11-should-call-multiple-error-hooks` Test ActionHookMiddleware with wildcards › should call multiple error hooks
- `unit/middlewares/action-hook.spec.js#12-should-call-service-method-hooks-if-the-hook-is-a-string` Test ActionHookMiddleware with wildcards › should call service method hooks if the hook is a 'string'

### `unit/middlewares/bulkhead.spec.js`

- `unit/middlewares/bulkhead.spec.js#01-should-register-hooks` Test BulkheadMiddleware › should register hooks
- `unit/middlewares/bulkhead.spec.js#02-should-not-wrap-handler-if-bulkhead-is-disabled` Test BulkheadMiddleware › should not wrap handler if bulkhead is disabled
- `unit/middlewares/bulkhead.spec.js#03-should-register-metrics` Test BulkheadMiddleware › should register metrics
- `unit/middlewares/bulkhead.spec.js#04-should-wrap-handler-if-bulkhead-is-disabled-but-in-action-is` Test BulkheadMiddleware › Test localAction › should wrap handler if bulkhead is disabled but in action is enabled
- `unit/middlewares/bulkhead.spec.js#05-should-wrap-handler-if-bulkhead-is-enabled` Test BulkheadMiddleware › Test localAction › should wrap handler if bulkhead is enabled
- `unit/middlewares/bulkhead.spec.js#06-should-not-wrap-handler-if-bulkhead-is-enabled-but-in-action` Test BulkheadMiddleware › Test localAction › should not wrap handler if bulkhead is enabled but in action is disabled
- `unit/middlewares/bulkhead.spec.js#07-should-call-3-times-immediately-7-times-after-some-delay-que` Test BulkheadMiddleware › Test localAction › should call 3 times immediately & 7 times after some delay (queueing)
- `unit/middlewares/bulkhead.spec.js#08-should-call-3-times-immediately-5-times-after-some-delay-que` Test BulkheadMiddleware › Test localAction › should call 3 times immediately & 5 times after some delay (queueing) and throw error because 2 are out of queue size
- `unit/middlewares/bulkhead.spec.js#09-should-call-3-times-immediately-7-times-after-some-delay-que` Test BulkheadMiddleware › Test localAction › should call 3 times immediately & 7 times after some delay (queueing) and some request rejected
- `unit/middlewares/bulkhead.spec.js#10-should-wrap-handler-if-bulkhead-is-disabled-but-in-event-is-` Test BulkheadMiddleware › Test localEvent › should wrap handler if bulkhead is disabled but in event is enabled
- `unit/middlewares/bulkhead.spec.js#11-should-wrap-handler-if-bulkhead-is-enabled` Test BulkheadMiddleware › Test localEvent › should wrap handler if bulkhead is enabled
- `unit/middlewares/bulkhead.spec.js#12-should-not-wrap-handler-if-bulkhead-is-enabled-but-in-event-` Test BulkheadMiddleware › Test localEvent › should not wrap handler if bulkhead is enabled but in event is disabled
- `unit/middlewares/bulkhead.spec.js#13-should-call-3-times-immediately-7-times-after-some-delay-que` Test BulkheadMiddleware › Test localEvent › should call 3 times immediately & 7 times after some delay (queueing)
- `unit/middlewares/bulkhead.spec.js#14-should-call-3-times-immediately-5-times-after-some-delay-que` Test BulkheadMiddleware › Test localEvent › should call 3 times immediately & 5 times after some delay (queueing) and throw error because 2 are out of queue size
- `unit/middlewares/bulkhead.spec.js#15-should-call-3-times-immediately-7-times-after-some-delay-que` Test BulkheadMiddleware › Test localEvent › should call 3 times immediately & 7 times after some delay (queueing) and some request rejected

### `unit/middlewares/circuit-breaker.spec.js`

- `unit/middlewares/circuit-breaker.spec.js#01-should-register-hooks` Test CircuitBreakerMiddleware › should register hooks
- `unit/middlewares/circuit-breaker.spec.js#02-should-not-wrap-handler-if-circuitbreaker-is-disabled` Test CircuitBreakerMiddleware › should not wrap handler if circuitBreaker is disabled
- `unit/middlewares/circuit-breaker.spec.js#03-should-wrap-handler-if-circuitbreaker-is-enabled` Test CircuitBreakerMiddleware › should wrap handler if circuitBreaker is enabled
- `unit/middlewares/circuit-breaker.spec.js#04-should-register-metrics` Test CircuitBreakerMiddleware › should register metrics
- `unit/middlewares/circuit-breaker.spec.js#05-should-not-open-cb` Test CircuitBreakerMiddleware logic › should not open CB
- `unit/middlewares/circuit-breaker.spec.js#06-should-open-cb` Test CircuitBreakerMiddleware logic › should open CB
- `unit/middlewares/circuit-breaker.spec.js#07-should-half-open` Test CircuitBreakerMiddleware logic › should half-open
- `unit/middlewares/circuit-breaker.spec.js#08-should-reopen-cb` Test CircuitBreakerMiddleware logic › should reopen CB
- `unit/middlewares/circuit-breaker.spec.js#09-should-half-open-again` Test CircuitBreakerMiddleware logic › should half-open again
- `unit/middlewares/circuit-breaker.spec.js#10-should-close-cb` Test CircuitBreakerMiddleware logic › should close CB
- `unit/middlewares/circuit-breaker.spec.js#11-should-reset-stat-after-windowtime` Test CircuitBreakerMiddleware logic › should reset stat after windowTime
- `unit/middlewares/circuit-breaker.spec.js#12-should-reset-stat-after-windowtime` Test CircuitBreakerMiddleware logic › should reset stat after windowTime

### `unit/middlewares/context-tracker.spec.js`

- `unit/middlewares/context-tracker.spec.js#01-should-register-hooks` Test ContextTrackerMiddleware › should register hooks
- `unit/middlewares/context-tracker.spec.js#02-should-not-wrap-handler-if-tracking-is-disabled` Test ContextTrackerMiddleware › should not wrap handler if tracking is disabled
- `unit/middlewares/context-tracker.spec.js#03-should-wrap-handler-if-tracking-is-enabled` Test ContextTrackerMiddleware › should wrap handler if tracking is enabled
- `unit/middlewares/context-tracker.spec.js#04-should-not-track-if-tracking-is-false-in-calling-options` Test ContextTrackerMiddleware › should not track if tracking is false in calling options
- `unit/middlewares/context-tracker.spec.js#05-should-tracking` Test ContextTrackerMiddleware › should tracking
- `unit/middlewares/context-tracker.spec.js#06-should-remove-from-list-if-handler-is-rejected` Test ContextTrackerMiddleware › should remove from list if handler is rejected
- `unit/middlewares/context-tracker.spec.js#07-should-called-stopped` Test Service stopping with delayed shutdown › should called stopped
- `unit/middlewares/context-tracker.spec.js#08-should-called-stopped` Test Service stopping with delayed shutdown & event › should called stopped
- `unit/middlewares/context-tracker.spec.js#09-should-called-stopped` Test Service throw GraceFulTimeoutError › should called stopped
- `unit/middlewares/context-tracker.spec.js#10-should-called-stopped` Test Service throw GraceFulTimeoutError › should called stopped
- `unit/middlewares/context-tracker.spec.js#11-should-called-stopped` Test Service throw GraceFulTimeoutError › should called stopped

### `unit/middlewares/debounce.spec.js`

- `unit/middlewares/debounce.spec.js#01-should-register-hooks` Test DebounceMiddleware › should register hooks
- `unit/middlewares/debounce.spec.js#02-should-not-wrap-handler-if-debounce-is-not-set` Test DebounceMiddleware › Test localEvent › should not wrap handler if debounce is not set
- `unit/middlewares/debounce.spec.js#03-should-wrap-handler-if-debounce-is-defined` Test DebounceMiddleware › Test localEvent › should wrap handler if debounce is defined
- `unit/middlewares/debounce.spec.js#04-should-invoke-when-event-not-received-in-5-seconds` Test DebounceMiddleware › Test localEvent › should invoke when event not received in 5 seconds

### `unit/middlewares/error-handler.spec.js`

- `unit/middlewares/error-handler.spec.js#01-should-register-hooks` Test ErrorHandlerMiddleware › should register hooks
- `unit/middlewares/error-handler.spec.js#02-should-wrap-handler` Test ErrorHandlerMiddleware › should wrap handler
- `unit/middlewares/error-handler.spec.js#03-should-call-broker-errorhandler` Test ErrorHandlerMiddleware › Test with actions › should call broker errorHandler
- `unit/middlewares/error-handler.spec.js#04-should-convert-if-not-error` Test ErrorHandlerMiddleware › Test with actions › should convert if not Error
- `unit/middlewares/error-handler.spec.js#05-should-remove-pending-request-if-remote-call` Test ErrorHandlerMiddleware › Test with actions › should remove pending request if remote call
- `unit/middlewares/error-handler.spec.js#06-should-call-broker-errorhandler` Test ErrorHandlerMiddleware › Test with events › should call broker errorHandler
- `unit/middlewares/error-handler.spec.js#07-should-convert-if-not-error` Test ErrorHandlerMiddleware › Test with events › should convert if not Error

### `unit/middlewares/fallback.spec.js`

- `unit/middlewares/fallback.spec.js#01-should-register-hooks` Test FallbackMiddleware › should register hooks
- `unit/middlewares/fallback.spec.js#02-should-wrap-handler` Test FallbackMiddleware › should wrap handler
- `unit/middlewares/fallback.spec.js#03-should-register-metrics` Test FallbackMiddleware › should register metrics
- `unit/middlewares/fallback.spec.js#04-should-call-fallback-function-and-return` Test FallbackMiddleware › should call fallback Function and return
- `unit/middlewares/fallback.spec.js#05-should-call-fallback-function-and-return` Test FallbackMiddleware › should call fallback Function and return
- `unit/middlewares/fallback.spec.js#06-should-return-fallbackresponse-native-type` Test FallbackMiddleware › should return fallbackResponse (native type)
- `unit/middlewares/fallback.spec.js#07-should-return-fallbackresponse-function` Test FallbackMiddleware › should return fallbackResponse (function)

### `unit/middlewares/metrics.spec.js`

- `unit/middlewares/metrics.spec.js#01-should-register-hooks` Test MetricsMiddleware › should register hooks
- `unit/middlewares/metrics.spec.js#02-should-register-metrics-cb-event-handlers` Test MetricsMiddleware › should register metrics & CB event handlers
- `unit/middlewares/metrics.spec.js#03-should-not-wrap-handler-if-metrics-is-disabled` Test MetricsMiddleware › should not wrap handler if metrics is disabled
- `unit/middlewares/metrics.spec.js#04-should-wrap-handler-if-metrics-is-enabled` Test MetricsMiddleware › should wrap handler if metrics is enabled
- `unit/middlewares/metrics.spec.js#05-should-update-local-request-metrics-events-if-handler-is-res` Test MetricsMiddleware › Test localAction & remoteAction › should update local request metrics events if handler is resolved
- `unit/middlewares/metrics.spec.js#06-should-update-remote-request-metrics-events-if-handler-is-re` Test MetricsMiddleware › Test localAction & remoteAction › should update remote request metrics events if handler is resolved
- `unit/middlewares/metrics.spec.js#07-should-update-local-request-metrics-events-if-handler-is-rej` Test MetricsMiddleware › Test localAction & remoteAction › should update local request metrics events if handler is rejected
- `unit/middlewares/metrics.spec.js#08-should-update-remote-request-metrics-events-if-handler-is-re` Test MetricsMiddleware › Test localAction & remoteAction › should update remote request metrics events if handler is rejected
- `unit/middlewares/metrics.spec.js#09-should-update-event-handler-metrics-events` Test MetricsMiddleware › Test localEvent › should update event handler metrics events
- `unit/middlewares/metrics.spec.js#10-should-update-event-handler-metrics-events-if-handler-is-rej` Test MetricsMiddleware › Test localEvent › should update event handler metrics events if handler is rejected
- `unit/middlewares/metrics.spec.js#11-should-not-wrap-handler-if-metrics-is-disabled` Test MetricsMiddleware › Test localEvent › should not wrap handler if metrics is disabled
- `unit/middlewares/metrics.spec.js#12-should-update-event-handler-metrics-events` Test MetricsMiddleware › Test emit › should update event handler metrics events
- `unit/middlewares/metrics.spec.js#13-should-not-wrap-handler-if-metrics-is-disabled` Test MetricsMiddleware › Test emit › should not wrap handler if metrics is disabled
- `unit/middlewares/metrics.spec.js#14-should-update-event-handler-metrics-events` Test MetricsMiddleware › Test broadcast › should update event handler metrics events
- `unit/middlewares/metrics.spec.js#15-should-not-wrap-handler-if-metrics-is-disabled` Test MetricsMiddleware › Test broadcast › should not wrap handler if metrics is disabled
- `unit/middlewares/metrics.spec.js#16-should-update-event-handler-metrics-events` Test MetricsMiddleware › Test broadcastLocal › should update event handler metrics events
- `unit/middlewares/metrics.spec.js#17-should-not-wrap-handler-if-metrics-is-disabled` Test MetricsMiddleware › Test broadcastLocal › should not wrap handler if metrics is disabled
- `unit/middlewares/metrics.spec.js#18-should-update-metrics-values` Test MetricsMiddleware › Test transitPublish › should update metrics values
- `unit/middlewares/metrics.spec.js#19-should-not-wrap-handler-if-metrics-is-disabled` Test MetricsMiddleware › Test transitPublish › should not wrap handler if metrics is disabled
- `unit/middlewares/metrics.spec.js#20-should-update-metrics-values` Test MetricsMiddleware › Test transitMessageHandler › should update metrics values
- `unit/middlewares/metrics.spec.js#21-should-not-wrap-handler-if-metrics-is-disabled` Test MetricsMiddleware › Test transitMessageHandler › should not wrap handler if metrics is disabled
- `unit/middlewares/metrics.spec.js#22-should-update-metrics-values` Test MetricsMiddleware › Test transporterSend › should update metrics values
- `unit/middlewares/metrics.spec.js#23-should-not-wrap-handler-if-metrics-is-disabled` Test MetricsMiddleware › Test transporterSend › should not wrap handler if metrics is disabled
- `unit/middlewares/metrics.spec.js#24-should-update-metrics-values` Test MetricsMiddleware › Test transporterReceive › should update metrics values
- `unit/middlewares/metrics.spec.js#25-should-not-wrap-handler-if-metrics-is-disabled` Test MetricsMiddleware › Test transporterReceive › should not wrap handler if metrics is disabled

### `unit/middlewares/retry.spec.js`

- `unit/middlewares/retry.spec.js#01-should-register-hooks` Test RetryMiddleware › should register hooks
- `unit/middlewares/retry.spec.js#02-should-not-wrap-handler-if-retrypolicy-is-disabled` Test RetryMiddleware › should not wrap handler if retryPolicy is disabled
- `unit/middlewares/retry.spec.js#03-should-wrap-handler-if-retrypolicy-is-enabled` Test RetryMiddleware › should wrap handler if retryPolicy is enabled
- `unit/middlewares/retry.spec.js#04-should-register-metrics` Test RetryMiddleware › should register metrics
- `unit/middlewares/retry.spec.js#05-should-retry` Test RetryMiddleware › should retry
- `unit/middlewares/retry.spec.js#06-should-retry-private-action` Test RetryMiddleware › should retry private action
- `unit/middlewares/retry.spec.js#07-should-not-retry-if-attempts-reach-the-limit` Test RetryMiddleware › should not retry if attempts reach the limit
- `unit/middlewares/retry.spec.js#08-should-not-retry-if-check-returns-false` Test RetryMiddleware › should not retry if check returns false
- `unit/middlewares/retry.spec.js#09-should-not-retry-if-the-call-is-a-remote-received-call-from-` Test RetryMiddleware › should not retry if the call is a remote received call from other node

### `unit/middlewares/throttle.spec.js`

- `unit/middlewares/throttle.spec.js#01-should-register-hooks` Test ThrottleMiddleware › should register hooks
- `unit/middlewares/throttle.spec.js#02-should-not-wrap-handler-if-throttle-is-not-set` Test ThrottleMiddleware › Test localEvent › should not wrap handler if throttle is not set
- `unit/middlewares/throttle.spec.js#03-should-wrap-handler-if-throttle-is-defined` Test ThrottleMiddleware › Test localEvent › should wrap handler if throttle is defined
- `unit/middlewares/throttle.spec.js#04-should-invoke-when-event-not-received-in-5-seconds` Test ThrottleMiddleware › Test localEvent › should invoke when event not received in 5 seconds

### `unit/middlewares/timeout.spec.js`

- `unit/middlewares/timeout.spec.js#01-should-register-hooks` Test TimeoutMiddleware › should register hooks
- `unit/middlewares/timeout.spec.js#02-should-wrap-handler` Test TimeoutMiddleware › should wrap handler
- `unit/middlewares/timeout.spec.js#03-should-register-metrics` Test TimeoutMiddleware › should register metrics
- `unit/middlewares/timeout.spec.js#04-should-not-be-timeout-if-requesttimeout-is-0` Test TimeoutMiddleware › should not be timeout if requestTimeout is 0
- `unit/middlewares/timeout.spec.js#05-should-handle-timeout-from-global-setting` Test TimeoutMiddleware › should handle timeout from global setting
- `unit/middlewares/timeout.spec.js#06-should-handle-timeout-from-action-setting` Test TimeoutMiddleware › should handle timeout from action setting
- `unit/middlewares/timeout.spec.js#07-should-handle-timeout-from-context-setting` Test TimeoutMiddleware › should handle timeout from Context setting
- `unit/middlewares/timeout.spec.js#08-should-don-t-touch-other-errors` Test TimeoutMiddleware › should don't touch other errors

### `unit/middlewares/tracing.spec.js`

- `unit/middlewares/tracing.spec.js#01-should-not-register-hooks-if-tracing-is-disabled` Test TracingMiddleware localAction › Test localAction wrapping › should not register hooks if tracing is disabled
- `unit/middlewares/tracing.spec.js#02-should-wrap-handler-if-tracing-is-enabled` Test TracingMiddleware localAction › Test localAction wrapping › should wrap handler if tracing is enabled
- `unit/middlewares/tracing.spec.js#03-should-not-wrap-handler-if-tracing-is-disabled-in-action-def` Test TracingMiddleware localAction › Test localAction wrapping › should not wrap handler if tracing is disabled in action definition
- `unit/middlewares/tracing.spec.js#04-should-not-wrap-handler-if-tracing-is-disabled-in-action-def` Test TracingMiddleware localAction › Test localAction wrapping › should not wrap handler if tracing is disabled in action definition
- `unit/middlewares/tracing.spec.js#05-should-wrap-handler-if-tracing-is-enabled-in-action-definiti` Test TracingMiddleware localAction › Test localAction wrapping › should wrap handler if tracing is enabled in action definition
- `unit/middlewares/tracing.spec.js#06-should-wrap-handler-if-tracing-is-enabled-in-action-definiti` Test TracingMiddleware localAction › Test localAction wrapping › should wrap handler if tracing is enabled in action definition
- `unit/middlewares/tracing.spec.js#07-should-create-a-span` Test TracingMiddleware localAction › Test localAction handler › should create a span
- `unit/middlewares/tracing.spec.js#08-should-create-a-span-with-context-tags-without-service` Test TracingMiddleware localAction › Test localAction handler › should create a span with context tags & without service
- `unit/middlewares/tracing.spec.js#09-should-create-a-span-with-cloned-params-meta` Test TracingMiddleware localAction › Test localAction handler › should create a span with cloned params & meta
- `unit/middlewares/tracing.spec.js#10-should-create-a-span-without-params-meta-response` Test TracingMiddleware localAction › Test localAction handler › should create a span without params, meta & response
- `unit/middlewares/tracing.spec.js#11-should-create-a-span-without-params-meta-response` Test TracingMiddleware localAction › Test localAction handler › should create a span without params, meta & response
- `unit/middlewares/tracing.spec.js#12-should-create-a-span-with-custom-tags-function-error` Test TracingMiddleware localAction › Test localAction handler › should create a span with custom tags function & error
- `unit/middlewares/tracing.spec.js#13-should-create-a-span-with-non-object-params-response` Test TracingMiddleware localAction › Test localAction handler › should create a span with non-object params & response
- `unit/middlewares/tracing.spec.js#14-should-create-a-span-with-cyclic-object-params` Test TracingMiddleware localAction › Test localAction handler › should create a span with cyclic-object params
- `unit/middlewares/tracing.spec.js#15-should-create-a-span-with-local-custom-tags-function-even-if` Test TracingMiddleware localAction › Test localAction handler › global action tags › should create a span with local custom tags function even if global custom tags are specified
- `unit/middlewares/tracing.spec.js#16-should-create-a-span-with-global-custom-tags-function-if-no-` Test TracingMiddleware localAction › Test localAction handler › global action tags › should create a span with global custom tags function if no local action tags are specified
- `unit/middlewares/tracing.spec.js#17-should-default-to-params-tags-if-no-local-or-global-action-t` Test TracingMiddleware localAction › Test localAction handler › global action tags › should default to params tags if no local or global action tags are specified
- `unit/middlewares/tracing.spec.js#18-should-merge-global-action-tags-with-the-default-params-tag` Test TracingMiddleware localAction › Test localAction handler › global action tags › should merge global action tags with the default params tag
- `unit/middlewares/tracing.spec.js#19-should-override-global-action-tags-with-local-tags` Test TracingMiddleware localAction › Test localAction handler › global action tags › should override global action tags with local tags
- `unit/middlewares/tracing.spec.js#20-should-not-register-hooks-if-tracing-is-disabled` Test TracingMiddleware localEvent › Test localEvent wrapping › should not register hooks if tracing is disabled
- `unit/middlewares/tracing.spec.js#21-should-wrap-handler-if-tracing-is-enabled` Test TracingMiddleware localEvent › Test localEvent wrapping › should wrap handler if tracing is enabled
- `unit/middlewares/tracing.spec.js#22-should-not-wrap-handler-if-tracing-is-disabled-in-event-defi` Test TracingMiddleware localEvent › Test localEvent wrapping › should not wrap handler if tracing is disabled in event definition
- `unit/middlewares/tracing.spec.js#23-should-not-wrap-handler-if-tracing-is-disabled-in-event-defi` Test TracingMiddleware localEvent › Test localEvent wrapping › should not wrap handler if tracing is disabled in event definition
- `unit/middlewares/tracing.spec.js#24-should-wrap-handler-if-tracing-is-enabled-in-event-definitio` Test TracingMiddleware localEvent › Test localEvent wrapping › should wrap handler if tracing is enabled in event definition
- `unit/middlewares/tracing.spec.js#25-should-wrap-handler-if-tracing-is-enabled-in-event-definitio` Test TracingMiddleware localEvent › Test localEvent wrapping › should wrap handler if tracing is enabled in event definition
- `unit/middlewares/tracing.spec.js#26-should-create-a-span` Test TracingMiddleware localEvent › Test localEvent handler › should create a span
- `unit/middlewares/tracing.spec.js#27-should-create-a-span-with-context-tags-without-service` Test TracingMiddleware localEvent › Test localEvent handler › should create a span with context tags & without service
- `unit/middlewares/tracing.spec.js#28-should-create-a-span-with-cloned-params-meta` Test TracingMiddleware localEvent › Test localEvent handler › should create a span with cloned params & meta
- `unit/middlewares/tracing.spec.js#29-should-create-a-span-without-params-meta` Test TracingMiddleware localEvent › Test localEvent handler › should create a span without params, meta
- `unit/middlewares/tracing.spec.js#30-should-create-a-span-without-params-meta-response` Test TracingMiddleware localEvent › Test localEvent handler › should create a span without params, meta & response
- `unit/middlewares/tracing.spec.js#31-should-create-a-span-with-custom-tags-function-error` Test TracingMiddleware localEvent › Test localEvent handler › should create a span with custom tags function & error
- `unit/middlewares/tracing.spec.js#32-should-create-a-span-with-non-object-params` Test TracingMiddleware localEvent › Test localEvent handler › should create a span with non-object params
- `unit/middlewares/tracing.spec.js#33-should-create-a-span-with-cyclic-object-params` Test TracingMiddleware localEvent › Test localEvent handler › should create a span with cyclic-object params
- `unit/middlewares/tracing.spec.js#34-should-create-a-span-with-local-custom-tags-function-even-if` Test TracingMiddleware localEvent › Test localEvent handler › global event tags › should create a span with local custom tags function even if global custom event tags are specified
- `unit/middlewares/tracing.spec.js#35-should-create-a-span-with-global-custom-tags-function-if-no-` Test TracingMiddleware localEvent › Test localEvent handler › global event tags › should create a span with global custom tags function if no local event tags are specified
- `unit/middlewares/tracing.spec.js#36-should-default-to-params-tags-if-no-local-or-global-event-ta` Test TracingMiddleware localEvent › Test localEvent handler › global event tags › should default to params tags if no local or global event tags are specified
- `unit/middlewares/tracing.spec.js#37-should-merge-global-event-tags-with-the-default-params-tag` Test TracingMiddleware localEvent › Test localEvent handler › global event tags › should merge global event tags with the default params tag
- `unit/middlewares/tracing.spec.js#38-should-override-global-event-tags-with-local-tags` Test TracingMiddleware localEvent › Test localEvent handler › global event tags › should override global event tags with local tags

### `unit/middlewares/transmit/compression.spec.js`

- `unit/middlewares/transmit/compression.spec.js#01-should-register-hooks` Test CompressionMiddleware › Without threshold › should register hooks
- `unit/middlewares/transmit/compression.spec.js#02-should-compress-with-deflate` Test CompressionMiddleware › Without threshold › should compress with 'deflate'
- `unit/middlewares/transmit/compression.spec.js#03-should-decompress-with-deflate` Test CompressionMiddleware › Without threshold › should decompress with 'deflate'
- `unit/middlewares/transmit/compression.spec.js#04-should-compress-with-deflateraw` Test CompressionMiddleware › Without threshold › should compress with 'deflateRaw'
- `unit/middlewares/transmit/compression.spec.js#05-should-decompress-with-deflateraw` Test CompressionMiddleware › Without threshold › should decompress with 'deflateRaw'
- `unit/middlewares/transmit/compression.spec.js#06-should-compress-with-gzip` Test CompressionMiddleware › Without threshold › should compress with 'gzip'
- `unit/middlewares/transmit/compression.spec.js#07-should-decompress-with-gzip` Test CompressionMiddleware › Without threshold › should decompress with 'gzip'
- `unit/middlewares/transmit/compression.spec.js#08-should-not-compress-short-packets` Test CompressionMiddleware › With threshold › should not compress short packets
- `unit/middlewares/transmit/compression.spec.js#09-should-compress-large-packets` Test CompressionMiddleware › With threshold › should compress large packets
- `unit/middlewares/transmit/compression.spec.js#10-should-decompress-if-compressed-regardless-the-threshold` Test CompressionMiddleware › With threshold › should decompress if compressed regardless the threshold
- `unit/middlewares/transmit/compression.spec.js#11-should-not-decompress-if-not-compressed-regardless-the-thres` Test CompressionMiddleware › With threshold › should not decompress if not compressed regardless the threshold

### `unit/middlewares/transmit/encryption.spec.js`

- `unit/middlewares/transmit/encryption.spec.js#01-should-register-hooks` Test EncryptionMiddleware › should register hooks
- `unit/middlewares/transmit/encryption.spec.js#02-should-encrypt-the-data` Test EncryptionMiddleware › should encrypt the data
- `unit/middlewares/transmit/encryption.spec.js#03-should-decrypt-data` Test EncryptionMiddleware › should decrypt data

### `unit/middlewares/debugging/action-logger.spec.js`

- `unit/middlewares/debugging/action-logger.spec.js#01-should-register-hooks` Test ActionLogger › should register hooks
- `unit/middlewares/debugging/action-logger.spec.js#02-should-log-action-call-only` Test ActionLogger › Test logging to logger › should log action call only
- `unit/middlewares/debugging/action-logger.spec.js#03-should-log-action-call-with-params` Test ActionLogger › Test logging to logger › should log action call with params
- `unit/middlewares/debugging/action-logger.spec.js#04-should-log-action-call-with-params-meta` Test ActionLogger › Test logging to logger › should log action call with params & meta
- `unit/middlewares/debugging/action-logger.spec.js#05-should-log-action-call-with-response` Test ActionLogger › Test logging to logger › should log action call with response
- `unit/middlewares/debugging/action-logger.spec.js#06-should-log-failed-action-call` Test ActionLogger › Test logging to logger › should log failed action call
- `unit/middlewares/debugging/action-logger.spec.js#07-should-not-log-if-not-match-whitelist` Test ActionLogger › Test logging to logger › should not log if not match whitelist
- `unit/middlewares/debugging/action-logger.spec.js#08-should-log-nothing` Test ActionLogger › Test logging to files › should log nothing
- `unit/middlewares/debugging/action-logger.spec.js#09-should-log-request` Test ActionLogger › Test logging to files › should log request
- `unit/middlewares/debugging/action-logger.spec.js#10-should-log-request-with-params-null` Test ActionLogger › Test logging to files › should log request with params 'null'
- `unit/middlewares/debugging/action-logger.spec.js#11-should-log-request-with-circular-params` Test ActionLogger › Test logging to files › should log request with circular params
- `unit/middlewares/debugging/action-logger.spec.js#12-should-log-request-without-params` Test ActionLogger › Test logging to files › should log request without params
- `unit/middlewares/debugging/action-logger.spec.js#13-should-log-response` Test ActionLogger › Test logging to files › should log response
- `unit/middlewares/debugging/action-logger.spec.js#14-should-log-meta-error` Test ActionLogger › Test logging to files › should log meta & error

### `unit/middlewares/debugging/transit-logger.spec.js`

- `unit/middlewares/debugging/transit-logger.spec.js#01-should-register-hooks` Test ActionLogger › should register hooks
- `unit/middlewares/debugging/transit-logger.spec.js#02-should-log-published-packet` Test ActionLogger › Test logging published packets › should log published packet
- `unit/middlewares/debugging/transit-logger.spec.js#03-should-log-published-packet-with-payload` Test ActionLogger › Test logging published packets › should log published packet with payload
- `unit/middlewares/debugging/transit-logger.spec.js#04-should-not-log-if-not-match-whitelist` Test ActionLogger › Test logging published packets › should not log if not match whitelist
- `unit/middlewares/debugging/transit-logger.spec.js#05-should-log-published-packet-to-file` Test ActionLogger › Test logging published packets › should log published packet to file
- `unit/middlewares/debugging/transit-logger.spec.js#06-should-log-published-packet-to-file-with-circular-payload` Test ActionLogger › Test logging published packets › should log published packet to file with circular payload
- `unit/middlewares/debugging/transit-logger.spec.js#07-should-log-received-packet` Test ActionLogger › Test logging received packets › should log received packet
- `unit/middlewares/debugging/transit-logger.spec.js#08-should-log-received-packet-with-payload` Test ActionLogger › Test logging received packets › should log received packet with payload
- `unit/middlewares/debugging/transit-logger.spec.js#09-should-not-log-if-not-match-whitelist` Test ActionLogger › Test logging received packets › should not log if not match whitelist
- `unit/middlewares/debugging/transit-logger.spec.js#10-should-log-received-packet-to-file` Test ActionLogger › Test logging received packets › should log received packet to file

### `unit/transporters/amqp.spec.js`

- `unit/transporters/amqp.spec.js#01-check-constructor-with-string-param` Test AmqpTransporter constructor › check constructor with string param
- `unit/transporters/amqp.spec.js#02-check-constructor-with-options` Test AmqpTransporter constructor › check constructor with options
- `unit/transporters/amqp.spec.js#03-check-connect` Test AmqpTransporter connect & disconnect › check connect
- `unit/transporters/amqp.spec.js#04-check-connect-should-broadcast-a-connection-error` Test AmqpTransporter connect & disconnect › check connect - should broadcast a connection error
- `unit/transporters/amqp.spec.js#05-check-connect-should-broadcast-a-channel-error` Test AmqpTransporter connect & disconnect › check connect - should broadcast a channel error
- `unit/transporters/amqp.spec.js#06-check-onconnected-after-connect` Test AmqpTransporter connect & disconnect › check onConnected after connect
- `unit/transporters/amqp.spec.js#07-check-onconnected-after-connect-start-stop-start` Test AmqpTransporter connect & disconnect › check onConnected after connect (start -> stop -> start)
- `unit/transporters/amqp.spec.js#08-check-onconnected-after-reconnect` Test AmqpTransporter connect & disconnect › check onConnected after reconnect
- `unit/transporters/amqp.spec.js#09-check-disconnect` Test AmqpTransporter connect & disconnect › check disconnect
- `unit/transporters/amqp.spec.js#10-should-not-call-channel-ack` Test AmqpTransporter subscribe › should not call channel.ack
- `unit/transporters/amqp.spec.js#11-should-call-channel-ack-sync` Test AmqpTransporter subscribe › should call channel.ack (sync)
- `unit/transporters/amqp.spec.js#12-check-res-subscription` Test AmqpTransporter subscribe › check RES subscription
- `unit/transporters/amqp.spec.js#13-check-info-nodeid-subscription` Test AmqpTransporter subscribe › check INFO.nodeID subscription
- `unit/transporters/amqp.spec.js#14-check-req-nodeid-subscription` Test AmqpTransporter subscribe › check REQ.nodeID subscription
- `unit/transporters/amqp.spec.js#15-check-event-subscription` Test AmqpTransporter subscribe › check EVENT subscription
- `unit/transporters/amqp.spec.js#16-check-heartbeat-subscription` Test AmqpTransporter subscribe › check HEARTBEAT subscription
- `unit/transporters/amqp.spec.js#17-check-type-subscription` Test AmqpTransporter subscribe › check ${type} subscription
- `unit/transporters/amqp.spec.js#18-check-subscribebalancedrequest` Test AmqpTransporter subscribe › check subscribeBalancedRequest
- `unit/transporters/amqp.spec.js#19-check-subscribebalancedevent` Test AmqpTransporter subscribe › check subscribeBalancedEvent
- `unit/transporters/amqp.spec.js#20-check-publish-with-target` Test AmqpTransporter publish › check publish with target
- `unit/transporters/amqp.spec.js#21-check-publish-without-target` Test AmqpTransporter publish › check publish without target
- `unit/transporters/amqp.spec.js#22-check-publishbalancedevent` Test AmqpTransporter publish › check publishBalancedEvent
- `unit/transporters/amqp.spec.js#23-check-publishbalancedrequest` Test AmqpTransporter publish › check publishBalancedRequest

### `unit/transporters/amqp10.spec.js`

- `unit/transporters/amqp10.spec.js#01-check-constructor-with-string-param` Test AmqpTransporter constructor › check constructor with string param
- `unit/transporters/amqp10.spec.js#02-check-constructor-with-options` Test AmqpTransporter constructor › check constructor with options
- `unit/transporters/amqp10.spec.js#03-check-connect` Test AmqpTransporter connect & disconnect › check connect
- `unit/transporters/amqp10.spec.js#04-check-failed-connect` Test AmqpTransporter connect & disconnect › check failed connect
- `unit/transporters/amqp10.spec.js#05-check-onconnected-after-connect` Test AmqpTransporter connect & disconnect › check onConnected after connect
- `unit/transporters/amqp10.spec.js#06-check-disconnect` Test AmqpTransporter connect & disconnect › check disconnect
- `unit/transporters/amqp10.spec.js#07-should-not-call-delivery-accept` Test AmqpTransporter message handler › should not call delivery.accept
- `unit/transporters/amqp10.spec.js#08-should-call-delivery-accept-sync` Test AmqpTransporter message handler › should call delivery.accept sync
- `unit/transporters/amqp10.spec.js#09-should-call-delivery-accept-async` Test AmqpTransporter message handler › should call delivery.accept async
- `unit/transporters/amqp10.spec.js#10-should-call-delivery-reject` Test AmqpTransporter message handler › should call delivery.reject
- `unit/transporters/amqp10.spec.js#11-check-res-subscription` Test AmqpTransporter subscribe › check RES subscription
- `unit/transporters/amqp10.spec.js#12-check-info-nodeid-subscription` Test AmqpTransporter subscribe › check INFO.nodeID subscription
- `unit/transporters/amqp10.spec.js#13-check-req-nodeid-subscription` Test AmqpTransporter subscribe › check REQ.nodeID subscription
- `unit/transporters/amqp10.spec.js#14-check-event-subscription` Test AmqpTransporter subscribe › check EVENT subscription
- `unit/transporters/amqp10.spec.js#15-check-type-subscription` Test AmqpTransporter subscribe › check ${type} subscription
- `unit/transporters/amqp10.spec.js#16-check-subscribebalancedrequest` Test AmqpTransporter subscribe › check subscribeBalancedRequest
- `unit/transporters/amqp10.spec.js#17-check-subscribebalancedevent` Test AmqpTransporter subscribe › check subscribeBalancedEvent
- `unit/transporters/amqp10.spec.js#18-check-publish-with-target` Test AmqpTransporter publish › check publish with target
- `unit/transporters/amqp10.spec.js#19-check-publish-without-target` Test AmqpTransporter publish › check publish without target
- `unit/transporters/amqp10.spec.js#20-check-publishbalancedevent` Test AmqpTransporter publish › check publishBalancedEvent
- `unit/transporters/amqp10.spec.js#21-check-publishbalancedrequest` Test AmqpTransporter publish › check publishBalancedRequest

### `unit/transporters/base.spec.js`

- `unit/transporters/base.spec.js#01-check-constructor` Test BaseTransporter › check constructor
- `unit/transporters/base.spec.js#02-check-constructor-with-options` Test BaseTransporter › check constructor with options
- `unit/transporters/base.spec.js#03-check-init` Test BaseTransporter › check init
- `unit/transporters/base.spec.js#04-check-onconnected` Test BaseTransporter › check onConnected
- `unit/transporters/base.spec.js#05-check-incomingmessage` Test BaseTransporter › check incomingMessage
- `unit/transporters/base.spec.js#06-check-gettopicname` Test BaseTransporter › check getTopicName
- `unit/transporters/base.spec.js#07-should-call-subscribe-with-all-topics` Test BaseTransporter › should call subscribe with all topics
- `unit/transporters/base.spec.js#08-check-makebalancedsubscriptions-if-hasbuiltinbalancer-false` Test BaseTransporter › check makeBalancedSubscriptions if hasBuiltInBalancer = FALSE
- `unit/transporters/base.spec.js#09-check-makebalancedsubscriptions-if-hasbuiltinbalancer-true` Test BaseTransporter › check makeBalancedSubscriptions if hasBuiltInBalancer = TRUE
- `unit/transporters/base.spec.js#10-check-with-packet-event-with-target-without-groups` Test BaseTransporter › Test prepublish › Connected state › check with PACKET_EVENT with target without groups
- `unit/transporters/base.spec.js#11-check-with-packet-event-with-target-with-groups` Test BaseTransporter › Test prepublish › Connected state › check with PACKET_EVENT with target with groups
- `unit/transporters/base.spec.js#12-check-with-packet-event-without-target` Test BaseTransporter › Test prepublish › Connected state › check with PACKET_EVENT without target
- `unit/transporters/base.spec.js#13-check-with-packet-event-with-target-with-groups` Test BaseTransporter › Test prepublish › Connected state › check with PACKET_EVENT with target with groups
- `unit/transporters/base.spec.js#14-check-with-packet-req-without-target` Test BaseTransporter › Test prepublish › Connected state › check with PACKET_REQ without target
- `unit/transporters/base.spec.js#15-check-with-packet-req-with-target` Test BaseTransporter › Test prepublish › Connected state › check with PACKET_REQ with target
- `unit/transporters/base.spec.js#16-check-with-packet-ping` Test BaseTransporter › Test prepublish › Connected state › check with PACKET_PING
- `unit/transporters/base.spec.js#17-check-with-packet-response` Test BaseTransporter › Test prepublish › Connected state › check with PACKET_RESPONSE
- `unit/transporters/base.spec.js#18-check-with-packet-discover` Test BaseTransporter › Test prepublish › Connected state › check with PACKET_DISCOVER
- `unit/transporters/base.spec.js#19-check-with-packet-info` Test BaseTransporter › Test prepublish › Connected state › check with PACKET_INFO
- `unit/transporters/base.spec.js#20-check-with-packet-disconnect` Test BaseTransporter › Test prepublish › Connected state › check with PACKET_DISCONNECT
- `unit/transporters/base.spec.js#21-check-with-packet-heartbeat` Test BaseTransporter › Test prepublish › Connected state › check with PACKET_HEARTBEAT
- `unit/transporters/base.spec.js#22-check-with-packet-pong` Test BaseTransporter › Test prepublish › Connected state › check with PACKET_PONG
- `unit/transporters/base.spec.js#23-check-with-packet-event-with-target-without-groups` Test BaseTransporter › Test prepublish › Disconnected state › check with PACKET_EVENT with target without groups
- `unit/transporters/base.spec.js#24-check-with-packet-event-with-target-with-groups` Test BaseTransporter › Test prepublish › Disconnected state › check with PACKET_EVENT with target with groups
- `unit/transporters/base.spec.js#25-check-with-packet-event-without-target` Test BaseTransporter › Test prepublish › Disconnected state › check with PACKET_EVENT without target
- `unit/transporters/base.spec.js#26-check-with-packet-event-with-target-with-groups` Test BaseTransporter › Test prepublish › Disconnected state › check with PACKET_EVENT with target with groups
- `unit/transporters/base.spec.js#27-check-with-packet-req-without-target` Test BaseTransporter › Test prepublish › Disconnected state › check with PACKET_REQ without target
- `unit/transporters/base.spec.js#28-check-with-packet-req-with-target` Test BaseTransporter › Test prepublish › Disconnected state › check with PACKET_REQ with target
- `unit/transporters/base.spec.js#29-check-with-packet-ping` Test BaseTransporter › Test prepublish › Disconnected state › check with PACKET_PING
- `unit/transporters/base.spec.js#30-check-with-packet-response` Test BaseTransporter › Test prepublish › Disconnected state › check with PACKET_RESPONSE
- `unit/transporters/base.spec.js#31-check-with-packet-discover` Test BaseTransporter › Test prepublish › Disconnected state › check with PACKET_DISCOVER
- `unit/transporters/base.spec.js#32-check-with-packet-info` Test BaseTransporter › Test prepublish › Disconnected state › check with PACKET_INFO
- `unit/transporters/base.spec.js#33-check-with-packet-disconnect` Test BaseTransporter › Test prepublish › Disconnected state › check with PACKET_DISCONNECT
- `unit/transporters/base.spec.js#34-check-with-packet-heartbeat` Test BaseTransporter › Test prepublish › Disconnected state › check with PACKET_HEARTBEAT
- `unit/transporters/base.spec.js#35-check-with-packet-pong` Test BaseTransporter › Test prepublish › Disconnected state › check with PACKET_PONG
- `unit/transporters/base.spec.js#36-should-set-ver-sender-in-payload` Test BaseTransporter › Test serialize › should set ver & sender in payload
- `unit/transporters/base.spec.js#37-should-call-deserialize` Test BaseTransporter › Test deserialize › should call deserialize

### `unit/transporters/fake.spec.js`

- `unit/transporters/fake.spec.js#01-check-constructor` Test FakeTransporter › check constructor
- `unit/transporters/fake.spec.js#02-check-connect` Test FakeTransporter › check connect
- `unit/transporters/fake.spec.js#03-check-disconnect` Test FakeTransporter › check disconnect
- `unit/transporters/fake.spec.js#04-check-subscribe` Test FakeTransporter › check subscribe
- `unit/transporters/fake.spec.js#05-check-publish` Test FakeTransporter › check publish

### `unit/transporters/index.spec.js`

- `unit/transporters/index.spec.js#01-should-resolve-null-from-undefined` Test Transporter resolver › should resolve null from undefined
- `unit/transporters/index.spec.js#02-should-resolve-natstransporter-from-connection-string` Test Transporter resolver › Resolve NATS transporter › should resolve NATSTransporter from connection string
- `unit/transporters/index.spec.js#03-should-resolve-natstransporter-from-string` Test Transporter resolver › Resolve NATS transporter › should resolve NATSTransporter from string
- `unit/transporters/index.spec.js#04-should-resolve-natstransporter-from-obj-without-type` Test Transporter resolver › Resolve NATS transporter › should resolve NATSTransporter from obj without type
- `unit/transporters/index.spec.js#05-should-resolve-mqtttransporter-from-connection-string` Test Transporter resolver › Resolve MQTT transporter › should resolve MQTTTransporter from connection string
- `unit/transporters/index.spec.js#06-should-resolve-mqtttransporter-from-ssl-connection-string` Test Transporter resolver › Resolve MQTT transporter › should resolve MQTTTransporter from SSL connection string
- `unit/transporters/index.spec.js#07-should-resolve-mqtttransporter-from-string` Test Transporter resolver › Resolve MQTT transporter › should resolve MQTTTransporter from string
- `unit/transporters/index.spec.js#08-should-resolve-mqttransporter-from-obj` Test Transporter resolver › Resolve MQTT transporter › should resolve MQTTransporter from obj
- `unit/transporters/index.spec.js#09-should-resolve-redistransporter-from-connection-string` Test Transporter resolver › Resolve Redis transporter › should resolve RedisTransporter from connection string
- `unit/transporters/index.spec.js#10-should-resolve-redistransporter-from-ssl-connection-string` Test Transporter resolver › Resolve Redis transporter › should resolve RedisTransporter from SSL connection string
- `unit/transporters/index.spec.js#11-should-resolve-redistransporter-from-string` Test Transporter resolver › Resolve Redis transporter › should resolve RedisTransporter from string
- `unit/transporters/index.spec.js#12-should-resolve-redistransporter-from-obj-with-redis-type` Test Transporter resolver › Resolve Redis transporter › should resolve RedisTransporter from obj with Redis type
- `unit/transporters/index.spec.js#13-should-resolve-amqptransporter-from-class-name` Test Transporter resolver › Resolve AMQP transporter › should resolve AMQPTransporter from class name
- `unit/transporters/index.spec.js#14-should-resolve-amqptransporter-from-connection-string` Test Transporter resolver › Resolve AMQP transporter › should resolve AMQPTransporter from connection string
- `unit/transporters/index.spec.js#15-should-resolve-amqptransporter-from-sslconnection-string` Test Transporter resolver › Resolve AMQP transporter › should resolve AMQPTransporter from SSLconnection string
- `unit/transporters/index.spec.js#16-should-resolve-amqptransporter-from-obj` Test Transporter resolver › Resolve AMQP transporter › should resolve AMQPTransporter from obj
- `unit/transporters/index.spec.js#17-should-resolve-kafkatransporter-from-connection-string` Test Transporter resolver › Resolve Kafka transporter › should resolve KafkaTransporter from connection string
- `unit/transporters/index.spec.js#18-should-resolve-kafkatransporter-from-connection-string` Test Transporter resolver › Resolve Kafka transporter › should resolve KafkaTransporter from connection string
- `unit/transporters/index.spec.js#19-should-resolve-kafkatransporter-from-obj` Test Transporter resolver › Resolve Kafka transporter › should resolve KafkaTransporter from obj
- `unit/transporters/index.spec.js#20-should-resolve-tcptransporter-from-connection-string` Test Transporter resolver › Resolve TCP transporter › should resolve TcpTransporter from connection string
- `unit/transporters/index.spec.js#21-should-resolve-tcptransporter-from-string` Test Transporter resolver › Resolve TCP transporter › should resolve TcpTransporter from string
- `unit/transporters/index.spec.js#22-should-resolve-tcptransporter-from-obj-without-type` Test Transporter resolver › Resolve TCP transporter › should resolve TcpTransporter from obj without type
- `unit/transporters/index.spec.js#23-should-throw-error-if-type-if-not-correct` Test Transporter resolver › Resolve TCP transporter › should throw error if type if not correct
- `unit/transporters/index.spec.js#24-should-throw-error-if-type-if-not-correct` Test Transporters register › should throw error if type if not correct
- `unit/transporters/index.spec.js#25-should-register-new-type` Test Transporters register › should register new type
- `unit/transporters/index.spec.js#26-should-find-the-new-type` Test Transporters register › should find the new type

### `unit/transporters/kafka.spec.js`

- `unit/transporters/kafka.spec.js#01-check-constructor` Test KafkaTransporter constructor › check constructor
- `unit/transporters/kafka.spec.js#02-check-constructor-with-string-param` Test KafkaTransporter constructor › check constructor with string param
- `unit/transporters/kafka.spec.js#03-check-constructor-with-options` Test KafkaTransporter constructor › check constructor with options
- `unit/transporters/kafka.spec.js#04-check-constructor-with-string-bootstrapbrokers-option` Test KafkaTransporter constructor › check constructor with string bootstrapBrokers option
- `unit/transporters/kafka.spec.js#05-check-connect` Test KafkaTransporter connect & disconnect › check connect
- `unit/transporters/kafka.spec.js#06-check-connect-should-broadcast-error` Test KafkaTransporter connect & disconnect › check connect - should broadcast error
- `unit/transporters/kafka.spec.js#07-check-onconnected-after-connect` Test KafkaTransporter connect & disconnect › check onConnected after connect
- `unit/transporters/kafka.spec.js#08-check-disconnect` Test KafkaTransporter connect & disconnect › check disconnect
- `unit/transporters/kafka.spec.js#09-check-makesubscriptions` Test KafkaTransporter makeSubscriptions › check makeSubscriptions
- `unit/transporters/kafka.spec.js#10-check-makesubscriptions-should-skip-existing-topics` Test KafkaTransporter makeSubscriptions › check makeSubscriptions - should skip existing topics
- `unit/transporters/kafka.spec.js#11-check-makesubscriptions-should-skip-creation-when-all-topics` Test KafkaTransporter makeSubscriptions › check makeSubscriptions - should skip creation when all topics exist
- `unit/transporters/kafka.spec.js#12-check-makesubscriptions-should-ignore-topic-already-exists-e` Test KafkaTransporter makeSubscriptions › check makeSubscriptions - should ignore TOPIC_ALREADY_EXISTS errors
- `unit/transporters/kafka.spec.js#13-check-makesubscriptions-should-ignore-nested-topic-already-e` Test KafkaTransporter makeSubscriptions › check makeSubscriptions - should ignore nested TOPIC_ALREADY_EXISTS errors (2.x error shape)
- `unit/transporters/kafka.spec.js#14-check-makesubscriptions-should-throw-if-not-all-errors-are-t` Test KafkaTransporter makeSubscriptions › check makeSubscriptions - should throw if not all errors are TOPIC_ALREADY_EXISTS
- `unit/transporters/kafka.spec.js#15-check-makesubscriptions-should-broadcast-an-error` Test KafkaTransporter makeSubscriptions › check makeSubscriptions - should broadcast an error
- `unit/transporters/kafka.spec.js#16-check-makesubscriptions-should-broadcast-a-consumer-error` Test KafkaTransporter makeSubscriptions › check makeSubscriptions - should broadcast a consumer error
- `unit/transporters/kafka.spec.js#17-should-resolve-when-all-topics-have-partition-leaders` Test KafkaTransporter waitForTopicsReady › should resolve when all topics have partition leaders
- `unit/transporters/kafka.spec.js#18-should-poll-until-the-topic-metadata-becomes-available` Test KafkaTransporter waitForTopicsReady › should poll until the topic metadata becomes available
- `unit/transporters/kafka.spec.js#19-should-poll-while-the-metadata-request-is-rejected` Test KafkaTransporter waitForTopicsReady › should poll while the metadata request is rejected
- `unit/transporters/kafka.spec.js#20-should-give-up-after-the-timeout` Test KafkaTransporter waitForTopicsReady › should give up after the timeout
- `unit/transporters/kafka.spec.js#21-check-publish` Test KafkaTransporter subscribe & publish › check publish
- `unit/transporters/kafka.spec.js#22-check-publish-should-broadcast-a-publisher-error` Test KafkaTransporter subscribe & publish › check publish - should broadcast a publisher error

### `unit/transporters/mqtt.spec.js`

- `unit/transporters/mqtt.spec.js#01-check-constructor` Test MqttTransporter constructor › check constructor
- `unit/transporters/mqtt.spec.js#02-check-constructor-with-string-param` Test MqttTransporter constructor › check constructor with string param
- `unit/transporters/mqtt.spec.js#03-check-constructor-with-options` Test MqttTransporter constructor › check constructor with options
- `unit/transporters/mqtt.spec.js#04-check-connect` Test MqttTransporter connect & disconnect › check connect
- `unit/transporters/mqtt.spec.js#05-check-connect-should-broadcast-error` Test MqttTransporter connect & disconnect › check connect - should broadcast error
- `unit/transporters/mqtt.spec.js#06-check-onconnected-after-connect` Test MqttTransporter connect & disconnect › check onConnected after connect
- `unit/transporters/mqtt.spec.js#07-check-disconnect` Test MqttTransporter connect & disconnect › check disconnect
- `unit/transporters/mqtt.spec.js#08-check-subscribe` Test MqttTransporter subscribe & publish › check subscribe
- `unit/transporters/mqtt.spec.js#09-check-incoming-message-handler` Test MqttTransporter subscribe & publish › check incoming message handler
- `unit/transporters/mqtt.spec.js#10-check-publish` Test MqttTransporter subscribe & publish › check publish
- `unit/transporters/mqtt.spec.js#11-check-subscribe` Test MqttTransporter subscribe & publish with different QoS › check subscribe
- `unit/transporters/mqtt.spec.js#12-check-publish` Test MqttTransporter subscribe & publish with different QoS › check publish
- `unit/transporters/mqtt.spec.js#13-check-subscribe-fail` Test MqttTransporter subscribe & publish with different QoS › check subscribe fail
- `unit/transporters/mqtt.spec.js#14-check-publish-fail` Test MqttTransporter subscribe & publish with different QoS › check publish fail
- `unit/transporters/mqtt.spec.js#15-check-subscribe` Test MqttTransporter subscribe & publish with different topicSeparator › check subscribe
- `unit/transporters/mqtt.spec.js#16-check-incoming-message-handler` Test MqttTransporter subscribe & publish with different topicSeparator › check incoming message handler
- `unit/transporters/mqtt.spec.js#17-check-publish` Test MqttTransporter subscribe & publish with different topicSeparator › check publish

### `unit/transporters/nats.spec.js`

- `unit/transporters/nats.spec.js#01-check-constructor` Tests Nats › Test NatsTransporter constructor › check constructor
- `unit/transporters/nats.spec.js#02-check-constructor-with-string-param` Tests Nats › Test NatsTransporter constructor › check constructor with string param
- `unit/transporters/nats.spec.js#03-check-constructor-with-string-param-of-multiple-servers` Tests Nats › Test NatsTransporter constructor › check constructor with string param of multiple servers
- `unit/transporters/nats.spec.js#04-check-constructor-with-options` Tests Nats › Test NatsTransporter constructor › check constructor with options
- `unit/transporters/nats.spec.js#05-check-constructor-with-disabled-preservebuffers-maxreconnect` Tests Nats › Test NatsTransporter constructor › check constructor with disabled preserveBuffers & maxReconnectAttempts
- `unit/transporters/nats.spec.js#06-check-connect-options-servers` Tests Nats › Test NatsTransporter connect & disconnect & reconnect › check connect options servers
- `unit/transporters/nats.spec.js#07-check-connect` Tests Nats › Test NatsTransporter connect & disconnect & reconnect › check connect
- `unit/transporters/nats.spec.js#08-check-onconnected-after-connect` Tests Nats › Test NatsTransporter connect & disconnect & reconnect › check onConnected after connect
- `unit/transporters/nats.spec.js#09-check-disconnect` Tests Nats › Test NatsTransporter connect & disconnect & reconnect › check disconnect
- `unit/transporters/nats.spec.js#10-check-subscribe` Tests Nats › Test NatsTransporter subscribe & publish › check subscribe
- `unit/transporters/nats.spec.js#11-check-subscribebalancedrequest` Tests Nats › Test NatsTransporter subscribe & publish › check subscribeBalancedRequest
- `unit/transporters/nats.spec.js#12-check-subscription-unsubscription` Tests Nats › Test NatsTransporter subscribe & publish › Test subscribeBalancedEvent › check subscription & unsubscription
- `unit/transporters/nats.spec.js#13-check-with-wildchar-topic` Tests Nats › Test NatsTransporter subscribe & publish › Test subscribeBalancedEvent › check with '*' wildchar topic
- `unit/transporters/nats.spec.js#14-check-with-wildchar-topic` Tests Nats › Test NatsTransporter subscribe & publish › Test subscribeBalancedEvent › check with '**' wildchar topic
- `unit/transporters/nats.spec.js#15-check-with-wildchar-as-not-last-topic` Tests Nats › Test NatsTransporter subscribe & publish › Test subscribeBalancedEvent › check with '**' wildchar (as not last) topic
- `unit/transporters/nats.spec.js#16-check-publish-with-target` Tests Nats › Test NatsTransporter subscribe & publish › check publish with target
- `unit/transporters/nats.spec.js#17-check-publish-without-target` Tests Nats › Test NatsTransporter subscribe & publish › check publish without target
- `unit/transporters/nats.spec.js#18-check-publishbalancedevent` Tests Nats › Test NatsTransporter subscribe & publish › check publishBalancedEvent
- `unit/transporters/nats.spec.js#19-check-publishbalancedrequest` Tests Nats › Test NatsTransporter subscribe & publish › check publishBalancedRequest

### `unit/transporters/redis.spec.js`

- `unit/transporters/redis.spec.js#01-check-constructor` Test RedisTransporter constructor › check constructor
- `unit/transporters/redis.spec.js#02-check-constructor-with-string-param` Test RedisTransporter constructor › check constructor with string param
- `unit/transporters/redis.spec.js#03-check-constructor-with-options` Test RedisTransporter constructor › check constructor with options
- `unit/transporters/redis.spec.js#04-check-constructor-with-cluster-options` Test RedisTransporter constructor › check constructor with cluster options
- `unit/transporters/redis.spec.js#05-should-throw-error-because-there-is-no-cluster-nodes-specifi` Test RedisTransporter connect & disconnect cluster without nodes › should throw error because there is no cluster nodes specified
- `unit/transporters/redis.spec.js#06-check-connect` Test RedisTransporter subscribe & publish cluster mode › check connect
- `unit/transporters/redis.spec.js#07-check-connect-should-broadcast-error` Test RedisTransporter subscribe & publish cluster mode › check connect - should broadcast error
- `unit/transporters/redis.spec.js#08-check-onconnected-after-connect` Test RedisTransporter subscribe & publish cluster mode › check onConnected after connect
- `unit/transporters/redis.spec.js#09-check-disconnect` Test RedisTransporter subscribe & publish cluster mode › check disconnect
- `unit/transporters/redis.spec.js#10-check-subscribe` Test RedisTransporter subscribe & publish cluster mode › check subscribe
- `unit/transporters/redis.spec.js#11-check-incoming-message-handler` Test RedisTransporter subscribe & publish cluster mode › check incoming message handler
- `unit/transporters/redis.spec.js#12-check-publish` Test RedisTransporter subscribe & publish cluster mode › check publish

### `unit/transporters/tcp.spec.js`

- `unit/transporters/tcp.spec.js#01-check-constructor` Test TcpTransporter constructor › check constructor
- `unit/transporters/tcp.spec.js#02-check-constructor-with-options` Test TcpTransporter constructor › check constructor with options
- `unit/transporters/tcp.spec.js#03-check-init` Test TcpTransporter init › check init
- `unit/transporters/tcp.spec.js#04-check-connect` Test TcpTransporter connect & disconnect & reconnect › check connect
- `unit/transporters/tcp.spec.js#05-check-connect-with-loadurls` Test TcpTransporter connect & disconnect & reconnect › check connect with loadUrls
- `unit/transporters/tcp.spec.js#06-check-disconnect` Test TcpTransporter connect & disconnect & reconnect › check disconnect
- `unit/transporters/tcp.spec.js#07-should-return-nodes-localnode` Test TcpTransporter getLocalNodeInfo & getNodeInfo › should return nodes.localNode
- `unit/transporters/tcp.spec.js#08-should-return-with-selected-node` Test TcpTransporter getLocalNodeInfo & getNodeInfo › should return with selected node
- `unit/transporters/tcp.spec.js#09-should-send-packet-with-target` Test TcpTransporter subscribe & publish › should send packet with target
- `unit/transporters/tcp.spec.js#10-should-call-disconnect-if-can-t-send-packet` Test TcpTransporter subscribe & publish › should call disconnect if can't send packet
- `unit/transporters/tcp.spec.js#11-should-not-send-without-target` Test TcpTransporter subscribe & publish › should not send without target
- `unit/transporters/tcp.spec.js#12-should-not-send-declined-packets` Test TcpTransporter subscribe & publish › should not send declined packets
- `unit/transporters/tcp.spec.js#13-should-create-an-offline-node` Test TcpTransporter nodes functions › should create an offline node
- `unit/transporters/tcp.spec.js#14-check-getnodeaddress-method` Test TcpTransporter nodes functions › check getNodeAddress method
- `unit/transporters/tcp.spec.js#15-check-starttcpserver` Test TcpTransporter startTcpServer › check startTcpServer
- `unit/transporters/tcp.spec.js#16-check-writer-error-handler` Test TcpTransporter startTcpServer › check writer error handler
- `unit/transporters/tcp.spec.js#17-check-writer-end-handler` Test TcpTransporter startTcpServer › check writer end handler
- `unit/transporters/tcp.spec.js#18-check-startudpserver` Test TcpTransporter startUdpServer › check startUdpServer
- `unit/transporters/tcp.spec.js#19-check-udp-server-message-handler-if-new-node` Test TcpTransporter startUdpServer › check UDP server message handler if new node
- `unit/transporters/tcp.spec.js#20-check-udp-server-message-handler-if-offline-node` Test TcpTransporter startUdpServer › check UDP server message handler if offline node
- `unit/transporters/tcp.spec.js#21-check-udp-server-message-handler-if-available-node` Test TcpTransporter startUdpServer › check UDP server message handler if available node
- `unit/transporters/tcp.spec.js#22-check-starttimers` Test TcpTransporter startUdpServer › check startTimers
- `unit/transporters/tcp.spec.js#23-check-timer-callback` Test TcpTransporter startUdpServer › check timer callback
- `unit/transporters/tcp.spec.js#24-check-stoptimers` Test TcpTransporter startUdpServer › check stopTimers
- `unit/transporters/tcp.spec.js#25-check-with-null` Test TcpTransporter loadUrls › check with null
- `unit/transporters/tcp.spec.js#26-check-with-empty-string` Test TcpTransporter loadUrls › check with empty string
- `unit/transporters/tcp.spec.js#27-check-with-empty-array` Test TcpTransporter loadUrls › check with empty array
- `unit/transporters/tcp.spec.js#28-check-with-string` Test TcpTransporter loadUrls › check with string
- `unit/transporters/tcp.spec.js#29-check-with-connection-string` Test TcpTransporter loadUrls › check with connection string
- `unit/transporters/tcp.spec.js#30-check-with-array` Test TcpTransporter loadUrls › check with array
- `unit/transporters/tcp.spec.js#31-check-with-object` Test TcpTransporter loadUrls › check with object
- `unit/transporters/tcp.spec.js#32-should-parse-txt-file` Test TcpTransporter loadUrls › check with file path › should parse txt file
- `unit/transporters/tcp.spec.js#33-should-parse-json-file` Test TcpTransporter loadUrls › check with file path › should parse json file
- `unit/transporters/tcp.spec.js#34-should-call-processgossiphello` Test TcpTransporter onIncomingMessage › should call processGossipHello
- `unit/transporters/tcp.spec.js#35-should-call-processgossiprequest` Test TcpTransporter onIncomingMessage › should call processGossipRequest
- `unit/transporters/tcp.spec.js#36-should-call-processgossipresponse` Test TcpTransporter onIncomingMessage › should call processGossipResponse
- `unit/transporters/tcp.spec.js#37-should-call-incomingmessage` Test TcpTransporter onIncomingMessage › should call incomingMessage
- `unit/transporters/tcp.spec.js#38-should-call-processgossiphello` Test Gossip methods › Test onIncomingMessage › should call processGossipHello
- `unit/transporters/tcp.spec.js#39-should-call-processgossiprequest` Test Gossip methods › Test onIncomingMessage › should call processGossipRequest
- `unit/transporters/tcp.spec.js#40-should-call-processgossipresponse` Test Gossip methods › Test onIncomingMessage › should call processGossipResponse
- `unit/transporters/tcp.spec.js#41-should-call-incomingmessage` Test Gossip methods › Test onIncomingMessage › should call incomingMessage
- `unit/transporters/tcp.spec.js#42-should-throw-error-if-nodeid-is-unknown` Test Gossip methods › Test sendHello › should throw error if nodeID is unknown
- `unit/transporters/tcp.spec.js#43-should-publish-a-hello-packet` Test Gossip methods › Test sendHello › should publish a HELLO packet
- `unit/transporters/tcp.spec.js#44-should-create-as-offline-node` Test Gossip methods › Test processGossipHello › should create as offline node
- `unit/transporters/tcp.spec.js#45-should-not-create-as-offline-node-if-already-exists` Test Gossip methods › Test processGossipHello › should not create as offline node if already exists
- `unit/transporters/tcp.spec.js#46-should-not-publish-if-no-endpoint` Test Gossip methods › Test sendGossipToRandomEndpoint › should not publish if no endpoint
- `unit/transporters/tcp.spec.js#47-should-select-a-random-endpoint-and-publish` Test Gossip methods › Test sendGossipToRandomEndpoint › should select a random endpoint and publish
- `unit/transporters/tcp.spec.js#48-should-send-nothing-if-no-other-nodes` Test Gossip methods › Test sendGossipRequest › should send nothing, if no other nodes
- `unit/transporters/tcp.spec.js#49-should-send-info-to-online-node` Test Gossip methods › Test sendGossipRequest › should send info to online node
- `unit/transporters/tcp.spec.js#50-should-send-info-to-offline-node` Test Gossip methods › Test sendGossipRequest › should send info to offline node
- `unit/transporters/tcp.spec.js#51-should-send-info-to-online-offline-nodes` Test Gossip methods › Test sendGossipRequest › should send info to online & offline nodes
- `unit/transporters/tcp.spec.js#52-should-update-local-info-and-send-new-node-info` Test Gossip methods › Test processGossipRequest › should update local info and send new node info
- `unit/transporters/tcp.spec.js#53-should-update-local-info-and-send-new-node-info-and-inc-our-` Test Gossip methods › Test processGossipRequest › should update local info and send new node info and inc our seq
- `unit/transporters/tcp.spec.js#54-should-update-local-info-and-send-new-node-info` Test Gossip methods › Test processGossipResponse › should update local info and send new node info

### `unit/transporters/tcp/parser.spec.js`

- `unit/transporters/tcp/parser.spec.js#01-check-constructor` Test Parser constructor › check constructor
- `unit/transporters/tcp/parser.spec.js#02-should-store-chunk-in-buffer-if-length-is-smaller-than-6-byt` Test Parser write › should store chunk in buffer if length is smaller than 6 bytes
- `unit/transporters/tcp/parser.spec.js#03-should-concat-previous-chunk-and-throw-crc-error` Test Parser write › should concat previous chunk and throw CRC error
- `unit/transporters/tcp/parser.spec.js#04-should-throw-error-if-packet-is-too-large` Test Parser write › should throw error if packet is too large
- `unit/transporters/tcp/parser.spec.js#05-should-throw-error-on-a-negative-length-field-without-hangin` Test Parser write › should throw error on a negative length field without hanging
- `unit/transporters/tcp/parser.spec.js#06-should-throw-error-on-a-length-field-smaller-than-the-header` Test Parser write › should throw error on a length field smaller than the header
- `unit/transporters/tcp/parser.spec.js#07-should-emit-data-with-valid-chunk` Test Parser write › should emit data with valid chunk
- `unit/transporters/tcp/parser.spec.js#08-should-multiple-emit-data-with-valid-chunks-store-rest-chunk` Test Parser write › should multiple emit data with valid chunks & store rest chunk

### `unit/transporters/tcp/tcp-reader.spec.js`

- `unit/transporters/tcp/tcp-reader.spec.js#01-check-constructor` Test TcpReader constructor › check constructor
- `unit/transporters/tcp/tcp-reader.spec.js#02-should-create-server-listen` Test TcpReader.listen › should create server & listen
- `unit/transporters/tcp/tcp-reader.spec.js#03-should-reject-on-server-error` Test TcpReader.listen › should reject on server error
- `unit/transporters/tcp/tcp-reader.spec.js#04-should-create-parser-and-set-event-handlers` Test TcpReader.onTcpClientConnected › should create parser and set event handlers
- `unit/transporters/tcp/tcp-reader.spec.js#05-should-call-onincomingmessage-when-parser-has-data` Test TcpReader.onTcpClientConnected › should call onIncomingMessage when parser has data
- `unit/transporters/tcp/tcp-reader.spec.js#06-should-call-closesocket-on-parser-error` Test TcpReader.onTcpClientConnected › should call closeSocket on parser error
- `unit/transporters/tcp/tcp-reader.spec.js#07-should-call-closesocket-on-socket-error` Test TcpReader.onTcpClientConnected › should call closeSocket on socket error
- `unit/transporters/tcp/tcp-reader.spec.js#08-should-call-closesocket-on-socket-close` Test TcpReader.onTcpClientConnected › should call closeSocket on socket close
- `unit/transporters/tcp/tcp-reader.spec.js#09-should-close-socket-remove-from-sockets-list` Test TcpReader.close › should close socket & remove from sockets list
- `unit/transporters/tcp/tcp-reader.spec.js#10-should-close-server-all-sockets` Test TcpReader.close › should close server & all sockets

### `unit/transporters/tcp/tcp-writer.spec.js`

- `unit/transporters/tcp/tcp-writer.spec.js#01-check-constructor` Test TcpWriter constructor › check constructor
- `unit/transporters/tcp/tcp-writer.spec.js#02-should-call-connect-if-no-socket` Test TcpWriter.send › should call connect if no socket
- `unit/transporters/tcp/tcp-writer.spec.js#03-should-reject-error-and-call-removesocket-if-write-throw-err` Test TcpWriter.send › should reject error and call removeSocket if write throw error
- `unit/transporters/tcp/tcp-writer.spec.js#04-should-not-call-connect-call-write` Test TcpWriter.send › should not call connect & call write
- `unit/transporters/tcp/tcp-writer.spec.js#05-should-reject-error-if-no-node-info` Test TcpWriter.connect › should reject error if no node info
- `unit/transporters/tcp/tcp-writer.spec.js#06-should-connect-send-sendhello` Test TcpWriter.connect › should connect & send sendHello
- `unit/transporters/tcp/tcp-writer.spec.js#07-should-call-manageconnections` Test TcpWriter.connect › should call manageConnections
- `unit/transporters/tcp/tcp-writer.spec.js#08-should-reject-if-sendhello-rejected` Test TcpWriter.connect › should reject if sendHello rejected
- `unit/transporters/tcp/tcp-writer.spec.js#09-should-reject-if-connect-throw-exception` Test TcpWriter.connect › should reject if connect throw exception
- `unit/transporters/tcp/tcp-writer.spec.js#10-should-not-call-removesocket` Test TcpWriter.manageConnections › should not call removeSocket
- `unit/transporters/tcp/tcp-writer.spec.js#11-should-call-removesocket` Test TcpWriter.manageConnections › should call removeSocket
- `unit/transporters/tcp/tcp-writer.spec.js#12-should-add-socket` Test TcpWriter.addSocket & removeSocket › should add socket
- `unit/transporters/tcp/tcp-writer.spec.js#13-should-not-add-socket` Test TcpWriter.addSocket & removeSocket › should not add socket
- `unit/transporters/tcp/tcp-writer.spec.js#14-should-overwrite-socket` Test TcpWriter.addSocket & removeSocket › should overwrite socket
- `unit/transporters/tcp/tcp-writer.spec.js#15-should-overwrite-socket-with-force` Test TcpWriter.addSocket & removeSocket › should overwrite socket with force
- `unit/transporters/tcp/tcp-writer.spec.js#16-should-remove-socket` Test TcpWriter.addSocket & removeSocket › should remove socket
- `unit/transporters/tcp/tcp-writer.spec.js#17-should-destroy-remove-socket` Test TcpWriter.addSocket & removeSocket › should destroy & remove socket
- `unit/transporters/tcp/tcp-writer.spec.js#18-should-remove-all-socket` Test TcpWriter.close › should remove all socket

### `unit/transporters/tcp/udp-broadcaster.spec.js`

- `unit/transporters/tcp/udp-broadcaster.spec.js#01-check-constructor` Test UdpServer constructor › check constructor
- `unit/transporters/tcp/udp-broadcaster.spec.js#02-should-bind-udp-with-broadcast` Test UdpServer.startServer › should bind UDP with broadcast
- `unit/transporters/tcp/udp-broadcaster.spec.js#03-should-bind-udp-with-multicast` Test UdpServer.startServer › should bind UDP with multicast
- `unit/transporters/tcp/udp-broadcaster.spec.js#04-should-not-reject-bind-when-server-throws-error` Test UdpServer.startServer › should not reject bind when server throws error
- `unit/transporters/tcp/udp-broadcaster.spec.js#05-should-not-call-startserver` Test UdpServer.bind › should not call startServer
- `unit/transporters/tcp/udp-broadcaster.spec.js#06-should-call-startserver-for-broadcast` Test UdpServer.bind › should call startServer for broadcast
- `unit/transporters/tcp/udp-broadcaster.spec.js#07-should-call-startserver-for-multicast-once` Test UdpServer.bind › should call startServer for multicast once
- `unit/transporters/tcp/udp-broadcaster.spec.js#08-should-call-startserver-for-multicast-twice` Test UdpServer.bind › should call startServer for multicast twice
- `unit/transporters/tcp/udp-broadcaster.spec.js#09-should-call-startserver-for-multicast-broadcast` Test UdpServer.bind › should call startServer for multicast & broadcast
- `unit/transporters/tcp/udp-broadcaster.spec.js#10-should-not-discovering` Test UdpServer.bind › should not discovering
- `unit/transporters/tcp/udp-broadcaster.spec.js#11-should-send-broadcast-message` Test UdpServer.discover › should send broadcast message
- `unit/transporters/tcp/udp-broadcaster.spec.js#12-should-emit-message-if-namespace-is-same` Test UdpServer.onMessage › should emit message if namespace is same
- `unit/transporters/tcp/udp-broadcaster.spec.js#13-should-not-emit-message-if-namespace-mismatch` Test UdpServer.onMessage › should not emit message if namespace mismatch
- `unit/transporters/tcp/udp-broadcaster.spec.js#14-should-not-emit-message-if-message-is-malformed-2-parts` Test UdpServer.onMessage › should not emit message if message is malformed (2 parts)
- `unit/transporters/tcp/udp-broadcaster.spec.js#15-should-not-emit-message-if-message-is-malformed-4-parts` Test UdpServer.onMessage › should not emit message if message is malformed (4 parts)
- `unit/transporters/tcp/udp-broadcaster.spec.js#16-should-create-timer` Test UdpServer.startDiscovering & stopDiscovering › should create timer
- `unit/transporters/tcp/udp-broadcaster.spec.js#17-should-close-udp-server` Test UdpServer.close › should close udp server
- `unit/transporters/tcp/udp-broadcaster.spec.js#18-check-constructor` Test UdpServer getBroadcastAddresses › check constructor
- `unit/transporters/tcp/udp-broadcaster.spec.js#19-check-constructor` Test UdpServer getInterfaceAddresses › check constructor

### `unit/cachers/base.spec.js`

- `unit/cachers/base.spec.js#01-check-constructor` Test BaseCacher › check constructor
- `unit/cachers/base.spec.js#02-check-constructor-with-empty-opts` Test BaseCacher › check constructor with empty opts
- `unit/cachers/base.spec.js#03-check-constructor-with-options` Test BaseCacher › check constructor with options
- `unit/cachers/base.spec.js#04-check-init` Test BaseCacher › check init
- `unit/cachers/base.spec.js#05-check-registermoleculermetrics` Test BaseCacher › check registerMoleculerMetrics
- `unit/cachers/base.spec.js#06-check-init-with-namespace` Test BaseCacher › check init with namespace
- `unit/cachers/base.spec.js#07-check-init-with-prefix` Test BaseCacher › check init with prefix
- `unit/cachers/base.spec.js#08-check-getcachekey-with-keys` Test BaseCacher › check getCacheKey with keys
- `unit/cachers/base.spec.js#09-check-getcachekey-with-hashing` Test BaseCacher › check getCacheKey with hashing
- `unit/cachers/base.spec.js#10-check-getcachekey-with-custom-keygen` Test BaseCacher › check getCacheKey with custom keygen
- `unit/cachers/base.spec.js#11-should-give-back-the-cached-data-and-not-called-the-handler` Test middleware › should give back the cached data and not called the handler
- `unit/cachers/base.spec.js#12-should-not-give-back-cached-data-and-should-call-the-handler` Test middleware › should not give back cached data and should call the handler and call the 'cache.set' action with promise
- `unit/cachers/base.spec.js#13-should-call-the-cache-set-action-with-custom-ttl` Test middleware › should call the 'cache.set' action with custom TTL
- `unit/cachers/base.spec.js#14-should-not-call-cacher-get-set-if-cache-false` Test middleware › should not call cacher.get & set if cache = false
- `unit/cachers/base.spec.js#15-should-not-call-cacher-get-set-if-cache-enabled-false` Test middleware › should not call cacher.get & set if cache = { enabled: false }
- `unit/cachers/base.spec.js#16-should-call-custom-enabled-function` Test middleware › should call custom enabled function
- `unit/cachers/base.spec.js#17-should-not-use-cache-if-ctx-meta-cache-false` Test middleware › should not use cache if ctx.meta.$cache === false
- `unit/cachers/base.spec.js#18-should-call-the-handler-if-the-connection-to-cacher-is-lost` Test middleware › should call the handler if the connection to cacher is lost
- `unit/cachers/base.spec.js#19-should-give-back-the-cached-data-and-not-called-the-handler` Test middleware with lock enabled › should give back the cached data and not called the handler
- `unit/cachers/base.spec.js#20-should-not-give-back-cached-data-and-should-call-the-handler` Test middleware with lock enabled › should not give back cached data and should call the handler and call the 'cache.set' action with promise
- `unit/cachers/base.spec.js#21-should-disable-cache-lock-by-defalut` Test middleware with lock enabled › should disable cache lock by defalut
- `unit/cachers/base.spec.js#22-should-not-call-cacher-lock-if-cache-lock-false` Test middleware with lock enabled › should not call cacher.lock if cache.lock = false
- `unit/cachers/base.spec.js#23-should-not-call-cacher-lock-if-cache-lock-enabled-false` Test middleware with lock enabled › should not call cacher.lock if cache.lock = { enabled: false }
- `unit/cachers/base.spec.js#24-should-call-the-handler-only-once-when-concurrency-call-a-ca` Test middleware with lock enabled › should call the handler only once when concurrency call a cacher with lock
- `unit/cachers/base.spec.js#25-should-realse-the-lock-when-an-error-throw` Test middleware with lock enabled › should realse the lock when an error throw
- `unit/cachers/base.spec.js#26-should-refresh-a-stale-key-of-cache` Test middleware with lock enabled › should refresh a stale key of cache
- `unit/cachers/base.spec.js#27-should-not-call-the-handler-if-the-cache-is-refreshed` Test middleware with lock enabled › should not call the handler if the cache is refreshed
- `unit/cachers/base.spec.js#28-should-realse-the-lock-when-refreshing-a-key-and-an-error-th` Test middleware with lock enabled › should realse the lock when refreshing a key and an error throw

### `unit/cachers/index.spec.js`

- `unit/cachers/index.spec.js#01-should-resolve-memorycacher-from-true` Test Cacher resolver with valid instances › should resolve MemoryCacher from true
- `unit/cachers/index.spec.js#02-should-resolve-memorycacher-from-string` Test Cacher resolver with valid instances › should resolve MemoryCacher from string
- `unit/cachers/index.spec.js#03-should-resolve-memorylrucacher-from-string` Test Cacher resolver with valid instances › should resolve MemoryLRUCacher from string
- `unit/cachers/index.spec.js#04-should-resolve-rediscacher-from-string` Test Cacher resolver with valid instances › should resolve RedisCacher from string
- `unit/cachers/index.spec.js#05-should-resolve-memorycacher-from-obj-without-type` Test Cacher resolver with valid instances › should resolve MemoryCacher from obj without type
- `unit/cachers/index.spec.js#06-should-resolve-memorycacher-from-obj` Test Cacher resolver with valid instances › should resolve MemoryCacher from obj
- `unit/cachers/index.spec.js#07-should-resolve-memorylrucacher-from-obj` Test Cacher resolver with valid instances › should resolve MemoryLRUCacher from obj
- `unit/cachers/index.spec.js#08-should-resolve-rediscacher-from-obj-with-redis-type` Test Cacher resolver with valid instances › should resolve RedisCacher from obj with Redis type
- `unit/cachers/index.spec.js#09-should-resolve-rediscacher-from-obj-with-redis-type` Test Cacher resolver with valid instances › should resolve RedisCacher from obj with Redis type
- `unit/cachers/index.spec.js#10-should-resolve-rediscacher-from-connection-string` Test Cacher resolver with valid instances › should resolve RedisCacher from connection string
- `unit/cachers/index.spec.js#11-should-resolve-null-from-undefined` Test Cacher resolver with invalid instances › should resolve null from undefined
- `unit/cachers/index.spec.js#12-should-throw-error-if-type-if-not-correct` Test Cacher resolver with invalid instances › should throw error if type if not correct
- `unit/cachers/index.spec.js#13-should-throw-error-if-type-if-not-correct` Test Cacher register › should throw error if type if not correct
- `unit/cachers/index.spec.js#14-should-register-new-type` Test Cacher register › should register new type
- `unit/cachers/index.spec.js#15-should-find-the-new-type` Test Cacher register › should find the new type

### `unit/cachers/lock.spec.js`

- `unit/cachers/lock.spec.js#01-should-reject-the-promise-when-failed-to-unlock` Test lock method › should reject the promise when failed to unlock
- `unit/cachers/lock.spec.js#02-should-lock-the-concurrency-call` Test lock method › should lock the concurrency call
- `unit/cachers/lock.spec.js#03-should-able-to-lock` Test tryLock method › should able to lock
- `unit/cachers/lock.spec.js#04-should-throw-an-error-when-already-locked` Test tryLock method › should throw an error when already locked.
- `unit/cachers/lock.spec.js#05-should-reject-the-promise-when-failed-to-unlock` Test tryLock method › should reject the promise when failed to unlock

### `unit/cachers/memory-lru.spec.js`

- `unit/cachers/memory-lru.spec.js#01-should-create-an-empty-options` Test MemoryLRUCacher constructor › should create an empty options
- `unit/cachers/memory-lru.spec.js#02-should-create-a-timer-if-set-ttl-option` Test MemoryLRUCacher constructor › should create a timer if set ttl option
- `unit/cachers/memory-lru.spec.js#03-check-init` Test MemoryLRUCacher init › check init
- `unit/cachers/memory-lru.spec.js#04-should-call-cache-clean-after-transporter-connected` Test MemoryLRUCacher init › should call cache clean after transporter connected
- `unit/cachers/memory-lru.spec.js#05-should-save-the-data-with-key` Test MemoryLRUCacher set & get › should save the data with key
- `unit/cachers/memory-lru.spec.js#06-should-give-back-the-data-by-key` Test MemoryLRUCacher set & get › should give back the data by key
- `unit/cachers/memory-lru.spec.js#07-should-give-undefined-if-key-not-exist` Test MemoryLRUCacher set & get › should give undefined if key not exist
- `unit/cachers/memory-lru.spec.js#08-should-save-the-data-with-key` Test MemoryLRUCacher set & get with missingResponse › should save the data with key
- `unit/cachers/memory-lru.spec.js#09-should-give-back-the-data-by-key` Test MemoryLRUCacher set & get with missingResponse › should give back the data by key
- `unit/cachers/memory-lru.spec.js#10-should-give-undefined-if-key-not-exist` Test MemoryLRUCacher set & get with missingResponse › should give undefined if key not exist
- `unit/cachers/memory-lru.spec.js#11-should-give-back-the-data-by-key` Test MemoryLRUCacher set & get with default cloning enabled › should give back the data by key
- `unit/cachers/memory-lru.spec.js#12-should-give-back-the-data-by-key` Test MemoryLRUCacher set & get with default cloning disabled › should give back the data by key
- `unit/cachers/memory-lru.spec.js#13-should-give-back-the-data-by-key` Test MemoryLRUCacher set & get with custom cloning › should give back the data by key
- `unit/cachers/memory-lru.spec.js#14-should-save-the-data-with-key` Test MemoryLRUCacher delete › should save the data with key
- `unit/cachers/memory-lru.spec.js#15-should-delete-the-key` Test MemoryLRUCacher delete › should delete the key
- `unit/cachers/memory-lru.spec.js#16-should-give-undefined` Test MemoryLRUCacher delete › should give undefined
- `unit/cachers/memory-lru.spec.js#17-should-delete-multiple-keys` Test MemoryLRUCacher delete › should delete multiple keys
- `unit/cachers/memory-lru.spec.js#18-should-save-the-data-with-key` Test MemoryLRUCacher clean › should save the data with key
- `unit/cachers/memory-lru.spec.js#19-should-give-item-in-cache-for-keys` Test MemoryLRUCacher clean › should give item in cache for keys
- `unit/cachers/memory-lru.spec.js#20-should-clean-test-keys` Test MemoryLRUCacher clean › should clean test* keys
- `unit/cachers/memory-lru.spec.js#21-should-give-undefined-for-key1` Test MemoryLRUCacher clean › should give undefined for key1
- `unit/cachers/memory-lru.spec.js#22-should-give-back-data-2-for-key2` Test MemoryLRUCacher clean › should give back data 2 for key2
- `unit/cachers/memory-lru.spec.js#23-should-clean-all-keys` Test MemoryLRUCacher clean › should clean all keys
- `unit/cachers/memory-lru.spec.js#24-should-give-undefined-for-key2-too` Test MemoryLRUCacher clean › should give undefined for key2 too
- `unit/cachers/memory-lru.spec.js#25-should-clean-by-multiple-patterns` Test MemoryLRUCacher clean › should clean by multiple patterns
- `unit/cachers/memory-lru.spec.js#26-should-save-the-data-with-key` Test MemoryLRUCacher expired method › should save the data with key
- `unit/cachers/memory-lru.spec.js#27-should-give-undefined-for-key1` Test MemoryLRUCacher expired method › should give undefined for key1
- `unit/cachers/memory-lru.spec.js#28-should-give-back-data-2-for-key2` Test MemoryLRUCacher expired method › should give back data 2 for key2
- `unit/cachers/memory-lru.spec.js#29-should-give-back-data-2-for-key2` Test MemoryLRUCacher expired method › should give back data 2 for key2
- `unit/cachers/memory-lru.spec.js#30-should-return-data-and-ttl` Test MemoryCacher getWithTTL method › should return data and ttl
- `unit/cachers/memory-lru.spec.js#31-should-return-data-and-ttl` Test MemoryCacher getCacheKeys method › should return data and ttl

### `unit/cachers/memory.spec.js`

- `unit/cachers/memory.spec.js#01-should-create-an-empty-options` Test MemoryCacher constructor › should create an empty options
- `unit/cachers/memory.spec.js#02-should-create-a-timer-if-set-ttl-option` Test MemoryCacher constructor › should create a timer if set ttl option
- `unit/cachers/memory.spec.js#03-check-init` Test MemoryCacher init › check init
- `unit/cachers/memory.spec.js#04-should-call-cache-clean-after-transporter-connected` Test MemoryCacher init › should call cache clean after transporter connected
- `unit/cachers/memory.spec.js#05-should-save-the-data-with-key` Test MemoryCacher set & get › should save the data with key
- `unit/cachers/memory.spec.js#06-should-give-back-the-data-by-key` Test MemoryCacher set & get › should give back the data by key
- `unit/cachers/memory.spec.js#07-should-give-undefined-if-key-not-exist` Test MemoryCacher set & get › should give undefined if key not exist
- `unit/cachers/memory.spec.js#08-should-save-the-data-with-key` Test MemoryCacher set & get with missingResponse › should save the data with key
- `unit/cachers/memory.spec.js#09-should-give-back-the-data-by-key` Test MemoryCacher set & get with missingResponse › should give back the data by key
- `unit/cachers/memory.spec.js#10-should-give-missingresponse-value-if-key-not-exist` Test MemoryCacher set & get with missingResponse › should give 'missingResponse' value if key not exist
- `unit/cachers/memory.spec.js#11-should-save-the-data-with-key-and-a-ttl-value` Test MemoryCacher get() with expire › should save the data with key and a TTL value
- `unit/cachers/memory.spec.js#12-should-give-back-the-data-after-14-secs` Test MemoryCacher get() with expire › should give back the data after 14 secs
- `unit/cachers/memory.spec.js#13-should-remove-the-entry-after-15-secs` Test MemoryCacher get() with expire › should remove the entry after 15 secs
- `unit/cachers/memory.spec.js#14-should-give-back-the-data-by-key` Test MemoryCacher set & get with default cloning enabled › should give back the data by key
- `unit/cachers/memory.spec.js#15-should-give-back-the-data-by-key` Test MemoryCacher set & get with default cloning disabled › should give back the data by key
- `unit/cachers/memory.spec.js#16-should-give-back-the-data-by-key` Test MemoryCacher set & get with custom cloning › should give back the data by key
- `unit/cachers/memory.spec.js#17-should-save-the-data-with-key` Test MemoryCacher delete › should save the data with key
- `unit/cachers/memory.spec.js#18-should-delete-the-key` Test MemoryCacher delete › should delete the key
- `unit/cachers/memory.spec.js#19-should-give-undefined` Test MemoryCacher delete › should give undefined
- `unit/cachers/memory.spec.js#20-should-delete-multiple-keys` Test MemoryCacher delete › should delete multiple keys
- `unit/cachers/memory.spec.js#21-should-save-the-data-with-key` Test MemoryCacher clean › should save the data with key
- `unit/cachers/memory.spec.js#22-should-give-item-in-cache-for-keys` Test MemoryCacher clean › should give item in cache for keys
- `unit/cachers/memory.spec.js#23-should-clean-test-keys` Test MemoryCacher clean › should clean test* keys
- `unit/cachers/memory.spec.js#24-should-give-undefined-for-key1` Test MemoryCacher clean › should give undefined for key1
- `unit/cachers/memory.spec.js#25-should-give-back-data-2-for-key2` Test MemoryCacher clean › should give back data 2 for key2
- `unit/cachers/memory.spec.js#26-should-clean-all-keys` Test MemoryCacher clean › should clean all keys
- `unit/cachers/memory.spec.js#27-should-give-undefined-for-key2-too` Test MemoryCacher clean › should give undefined for key2 too
- `unit/cachers/memory.spec.js#28-should-clean-by-multiple-patterns` Test MemoryCacher clean › should clean by multiple patterns
- `unit/cachers/memory.spec.js#29-should-save-the-data-with-key` Test MemoryCacher expired method › should save the data with key
- `unit/cachers/memory.spec.js#30-should-set-expire-to-item` Test MemoryCacher expired method › should set expire to item
- `unit/cachers/memory.spec.js#31-should-give-undefined-for-key1` Test MemoryCacher expired method › should give undefined for key1
- `unit/cachers/memory.spec.js#32-should-give-back-data-2-for-key2` Test MemoryCacher expired method › should give back data 2 for key2
- `unit/cachers/memory.spec.js#33-should-return-data-and-ttl` Test MemoryCacher getWithTTL method › should return data and ttl
- `unit/cachers/memory.spec.js#34-should-return-data-and-ttl` Test MemoryCacher getCacheKeys method › should return data and ttl

### `unit/cachers/redis.spec.js`

- `unit/cachers/redis.spec.js#01-should-create-an-empty-options` Test RedisCacher constructor › should create an empty options
- `unit/cachers/redis.spec.js#02-should-create-a-timer-if-set-ttl-option` Test RedisCacher constructor › should create a timer if set ttl option
- `unit/cachers/redis.spec.js#03-should-add-option-for-pinginterval` Test RedisCacher constructor › should add option for pingInterval
- `unit/cachers/redis.spec.js#04-should-create-with-redis-opts-from-string` Test RedisCacher constructor › should create with redis opts from string
- `unit/cachers/redis.spec.js#05-should-create-redis-client-with-default-options` Test RedisCacher init › should create Redis client with default options
- `unit/cachers/redis.spec.js#06-should-create-redis-client-with-default-options` Test RedisCacher init › should create Redis client with default options
- `unit/cachers/redis.spec.js#07-should-broadcast-client-error` Test RedisCacher init › should broadcast client error
- `unit/cachers/redis.spec.js#08-should-create-with-redis-opts` Test RedisCacher cluster › should create with redis opts
- `unit/cachers/redis.spec.js#09-should-init-redis-cluster` Test RedisCacher cluster › should init redis cluster
- `unit/cachers/redis.spec.js#10-should-fail-to-init-redis-cluster-without-nodes` Test RedisCacher cluster › should fail to init redis cluster without nodes
- `unit/cachers/redis.spec.js#11-should-construct-serializer-based-on-options` Test RedisCacher cluster › should construct serializer based on options
- `unit/cachers/redis.spec.js#12-should-ping-based-on-numeric-interval` Test RedisCacher cluster › should ping based on numeric interval
- `unit/cachers/redis.spec.js#13-should-ping-based-on-numeric-string-interval` Test RedisCacher cluster › should ping based on numeric string interval
- `unit/cachers/redis.spec.js#14-should-not-ping-with-malformed-pinginterval` Test RedisCacher cluster › should not ping with malformed pingInterval
- `unit/cachers/redis.spec.js#15-should-call-client-set-with-key-data` Test RedisCacher set & get without prefix › should call client.set with key & data
- `unit/cachers/redis.spec.js#16-should-call-client-getbuffer-with-key-return-with-data1` Test RedisCacher set & get without prefix › should call client.getBuffer with key & return with data1
- `unit/cachers/redis.spec.js#17-should-give-undefined-if-response-cannot-be-deserialized` Test RedisCacher set & get without prefix › should give undefined if response cannot be deserialized
- `unit/cachers/redis.spec.js#18-should-call-client-del-with-key` Test RedisCacher set & get without prefix › should call client.del with key
- `unit/cachers/redis.spec.js#19-should-delete-an-array-of-keys` Test RedisCacher set & get without prefix › should delete an array of keys
- `unit/cachers/redis.spec.js#20-should-call-client-scanstream-del` Test RedisCacher set & get without prefix › should call client.scanStream & del
- `unit/cachers/redis.spec.js#21-should-not-call-del-if-data-returns-an-empty-array` Test RedisCacher set & get without prefix › should not call del if data returns an empty array
- `unit/cachers/redis.spec.js#22-should-call-client-set-with-key-data` Test RedisCacher set & get with namespace & ttl › should call client.set with key & data
- `unit/cachers/redis.spec.js#23-should-give-back-the-data-by-key` Test RedisCacher set & get with namespace & ttl › should give back the data by key
- `unit/cachers/redis.spec.js#24-should-call-client-del-with-key` Test RedisCacher set & get with namespace & ttl › should call client.del with key
- `unit/cachers/redis.spec.js#25-should-call-client-del-with-multiple-keys` Test RedisCacher set & get with namespace & ttl › should call client.del with multiple keys
- `unit/cachers/redis.spec.js#26-should-throw-error` Test RedisCacher set & get with namespace & ttl › should throw error
- `unit/cachers/redis.spec.js#27-should-call-client-scanstream` Test RedisCacher set & get with namespace & ttl › should call client.scanStream
- `unit/cachers/redis.spec.js#28-should-call-client-scanstream-with-service-key` Test RedisCacher set & get with namespace & ttl › should call client.scanStream with service key
- `unit/cachers/redis.spec.js#29-should-call-client-scanstream-if-provided-as-array-service-k` Test RedisCacher set & get with namespace & ttl › should call client.scanStream if provided as array service key in array
- `unit/cachers/redis.spec.js#30-should-call-client-scanstream-for-each-array-element` Test RedisCacher set & get with namespace & ttl › should call client.scanStream for each array element
- `unit/cachers/redis.spec.js#31-should-not-call-second-pattern-if-failed-on-first` Test RedisCacher set & get with namespace & ttl › should not call second pattern if failed on first
- `unit/cachers/redis.spec.js#32-should-call-the-getbuffer-and-ttl-using-pipeline` Test RedisCacher getWithTTL method › should call the getBuffer and ttl using pipeline
- `unit/cachers/redis.spec.js#33-should-throw-an-error-when-getbuffer-method-return-error` Test RedisCacher getWithTTL method › should throw an error when getBuffer method return error
- `unit/cachers/redis.spec.js#34-should-throw-an-error-when-ttl-method-return-error` Test RedisCacher getWithTTL method › should throw an error when ttl method return error
- `unit/cachers/redis.spec.js#35-should-return-undefined-if-data-cannot-be-deserialized` Test RedisCacher getWithTTL method › should return undefined if data cannot be deserialized
- `unit/cachers/redis.spec.js#36-should-call-redlock-lock-when-calling-cacher-lock` redlock enabled › Test RedisCacher lock method › should call redlock.lock when calling cacher.lock
- `unit/cachers/redis.spec.js#37-should-call-redlock-unlock-when-calling-unlock-callback` redlock enabled › Test RedisCacher lock method › should call redlock.unlock when calling unlock callback
- `unit/cachers/redis.spec.js#38-should-call-redlock-lock-when-calling-cacher-trylock` redlock enabled › Test RedisCacher lock method › should call redlock.lock when calling cacher.tryLock
- `unit/cachers/redis.spec.js#39-should-call-redlock-unlock-when-calling-unlock-callback` redlock enabled › Test RedisCacher lock method › should call redlock.unlock when calling unlock callback
- `unit/cachers/redis.spec.js#40-should-failed-to-acquire-a-lock-when-redlock-client-throw-an` redlock enabled › Test RedisCacher lock method › should failed to acquire a lock when redlock client throw an error
- `unit/cachers/redis.spec.js#41-should-create-redlock-clients` redlock enabled › Test RedisCacher with opts.lock › should create redlock clients
- `unit/cachers/redis.spec.js#42-should-not-add-a-redlock-instance` redlock disabled › should not add a redlock instance
- `unit/cachers/redis.spec.js#43-should-resolve-but-emit-error-on-lock-call` redlock disabled › should resolve but emit error on lock call
- `unit/cachers/redis.spec.js#44-should-resolve-but-emit-error-on-trylock-call` redlock disabled › should resolve but emit error on tryLock call
- `unit/cachers/redis.spec.js#45-should-call-client-quit` Test RedisCacher close › should call client.quit
- `unit/cachers/redis.spec.js#46-should-clear-interval` Test RedisCacher close › should clear interval
- `unit/cachers/redis.spec.js#47-should-return-data-and-ttl` Test MemoryCacher getCacheKeys method › should return data and ttl

### `unit/strategies/base.spec.js`

- `unit/strategies/base.spec.js#01-should-load-local-variables` Test BaseStrategy › should load local variables
- `unit/strategies/base.spec.js#02-should-load-with-options` Test BaseStrategy › should load with options

### `unit/strategies/cpu-usage.spec.js`

- `unit/strategies/cpu-usage.spec.js#01-test-with-empty-opts` Test CpuUsageStrategy › test with empty opts
- `unit/strategies/cpu-usage.spec.js#02-test-with-options` Test CpuUsageStrategy › test with options
- `unit/strategies/cpu-usage.spec.js#03-test-without-cpu-values` Test CpuUsageStrategy › test without cpu values
- `unit/strategies/cpu-usage.spec.js#04-test-with-many-nodes-random-selection` Test CpuUsageStrategy › test with many nodes (random selection)

### `unit/strategies/index.spec.js`

- `unit/strategies/index.spec.js#01-should-resolve-null-from-undefined` Test Strategies resolver › should resolve null from undefined
- `unit/strategies/index.spec.js#02-should-resolve-roundrobinstrategy-from-obj-without-type` Test Strategies resolver › should resolve RoundRobinStrategy from obj without type
- `unit/strategies/index.spec.js#03-should-resolve-roundrobinstrategy-from-obj` Test Strategies resolver › should resolve RoundRobinStrategy from obj
- `unit/strategies/index.spec.js#04-should-resolve-randomstrategy-from-string-with-random-and-ra` Test Strategies resolver › should resolve RandomStrategy from string with 'random' and 'Random' type
- `unit/strategies/index.spec.js#05-should-throw-error-if-type-if-not-correct` Test Strategies resolver › should throw error if type if not correct
- `unit/strategies/index.spec.js#06-should-throw-error-if-type-if-not-correct` Test Strategies register › should throw error if type if not correct
- `unit/strategies/index.spec.js#07-should-register-new-type` Test Strategies register › should register new type
- `unit/strategies/index.spec.js#08-should-find-the-new-type` Test Strategies register › should find the new type

### `unit/strategies/latency.spec.js`

- `unit/strategies/latency.spec.js#01-should-be-the-master` Test LatencyStrategy constructor › should be the master
- `unit/strategies/latency.spec.js#02-should-be-the-slave` Test LatencyStrategy constructor › should be the slave
- `unit/strategies/latency.spec.js#03-test-without-options-transporter` Test LatencyStrategy constructor › test without options & transporter
- `unit/strategies/latency.spec.js#04-test-with-options` Test LatencyStrategy constructor › test with options
- `unit/strategies/latency.spec.js#05-should-call-sendping-in-transit` Test LatencyStrategy.discovery method › should call sendPing in transit
- `unit/strategies/latency.spec.js#06-should-call-sendping-in-transit` Test LatencyStrategy.pingHosts method › should call sendPing in transit
- `unit/strategies/latency.spec.js#07-should-calc-avg-latency-and-send-to-slaves` Test LatencyStrategy.processPong method › should calc avg latency and send to slaves
- `unit/strategies/latency.spec.js#08-should-create-new-info-item` Test LatencyStrategy.getHostLatency method › should create new info item
- `unit/strategies/latency.spec.js#09-should-return-info-by-nodeid` Test LatencyStrategy.getHostLatency method › should return info by nodeID
- `unit/strategies/latency.spec.js#10-should-append-nodeid` Test LatencyStrategy.getHostLatency method › should append nodeID
- `unit/strategies/latency.spec.js#11-should-not-append-nodeid` Test LatencyStrategy.getHostLatency method › should not append nodeID
- `unit/strategies/latency.spec.js#12-should-not-remove-nodeid` Test LatencyStrategy.removeHostMap method › should not remove nodeID
- `unit/strategies/latency.spec.js#13-should-remove-node-1` Test LatencyStrategy.removeHostMap method › should remove 'node-1'
- `unit/strategies/latency.spec.js#14-should-remove-node-2-emit-event` Test LatencyStrategy.removeHostMap method › should remove 'node-2' & emit event
- `unit/strategies/latency.spec.js#15-should-set-latency-data` Test LatencyStrategy.updateLatency & removeHostLatency method › should set latency data
- `unit/strategies/latency.spec.js#16-should-remove-latency-data` Test LatencyStrategy.updateLatency & removeHostLatency method › should remove latency data
- `unit/strategies/latency.spec.js#17-test-without-latency-data-random` Test LatencyStrategy.select method › test without latency data (random)
- `unit/strategies/latency.spec.js#18-test-with-latency-data-where-node-has-a-low-latency` Test LatencyStrategy.select method › test with latency data (where node has a low latency)
- `unit/strategies/latency.spec.js#19-test-with-latency-data-where-all-nodes-have-some-latency` Test LatencyStrategy.select method › test with latency data (where all nodes have some latency)
- `unit/strategies/latency.spec.js#20-test-with-latency-data-where-all-we-have-lots-of-nodes` Test LatencyStrategy.select method › test with latency data (where all we have lots of nodes)

### `unit/strategies/random.spec.js`

- `unit/strategies/random.spec.js#01-test-with-empty-opts` Test RandomStrategy › test with empty opts

### `unit/strategies/round-robin.spec.js`

- `unit/strategies/round-robin.spec.js#01-get-endpoint-in-order` Test RoundRobinStrategy › get endpoint in order

### `unit/strategies/shard.spec.js`

- `unit/strategies/shard.spec.js#01-test-with-empty-opts` Test ShardStrategy › Test constructor › test with empty opts
- `unit/strategies/shard.spec.js#02-test-with-options` Test ShardStrategy › Test constructor › test with options
- `unit/strategies/shard.spec.js#03-should-set-needrebuild-true-if-node-event-received` Test ShardStrategy › Test constructor › should set needRebuild = true if '$node.**' event received
- `unit/strategies/shard.spec.js#04-should-get-null-if-shardkey-is-not-defined` Test ShardStrategy › Test getKeyFromContext › should get null if shardKey is not defined
- `unit/strategies/shard.spec.js#05-should-get-param-value` Test ShardStrategy › Test getKeyFromContext › should get param value
- `unit/strategies/shard.spec.js#06-should-get-meta-value` Test ShardStrategy › Test getKeyFromContext › should get meta value
- `unit/strategies/shard.spec.js#07-should-call-custom-shardkey-function` Test ShardStrategy › Test getKeyFromContext › should call custom shardKey function
- `unit/strategies/shard.spec.js#08-should-calc-hash` Test ShardStrategy › Test getHash › should calc hash
- `unit/strategies/shard.spec.js#09-should-calc-hash` Test ShardStrategy › Test getHash › should calc hash
- `unit/strategies/shard.spec.js#10-should-calc-hash-moleculer-java-compatibility-check` Test ShardStrategy › Test getHash › should calc hash (moleculer-java compatibility check)
- `unit/strategies/shard.spec.js#11-should-build-rings` Test ShardStrategy › Test rebuild › should build rings
- `unit/strategies/shard.spec.js#12-should-build-rings-with-random-list` Test ShardStrategy › Test rebuild › should build rings with random list
- `unit/strategies/shard.spec.js#13-should-build-rings-with-custom-options` Test ShardStrategy › Test rebuild › should build rings with custom options
- `unit/strategies/shard.spec.js#14-should-return-a-random-item-if-key-is-null` Test ShardStrategy › Test select › should return a random item if key is null
- `unit/strategies/shard.spec.js#15-should-return-a-random-item-if-nodeid-not-found` Test ShardStrategy › Test select › should return a random item if nodeID not found
- `unit/strategies/shard.spec.js#16-should-return-a-specified-item` Test ShardStrategy › Test select › should return a specified item
- `unit/strategies/shard.spec.js#17-should-find-in-rings-and-save-to-cache` Test ShardStrategy › Test getNodeIDByKey › should find in rings and save to cache
- `unit/strategies/shard.spec.js#18-should-give-the-last-element` Test ShardStrategy › Test getNodeIDByKey › should give the last element
- `unit/strategies/shard.spec.js#19-should-find-in-cache` Test ShardStrategy › Test getNodeIDByKey › should find in cache
- `unit/strategies/shard.spec.js#20-should-clear-cache-when-rebuild-called` Test ShardStrategy › Test getNodeIDByKey › should clear cache when rebuild called
- `unit/strategies/shard.spec.js#21-should-find-the-correct-nodeid-by-key` Test ShardStrategy › Test getNodeIDByKey by keys (moleculer-java compatibility check) › should find the correct nodeID by key

### `unit/loggers/base.spec.js`

- `unit/loggers/base.spec.js#01-should-create-with-default-options` Test Bunyan logger class › Test Constructor › should create with default options
- `unit/loggers/base.spec.js#02-should-create-with-custom-options` Test Bunyan logger class › Test Constructor › should create with custom options
- `unit/loggers/base.spec.js#03-should-create-a-default-logger` Test Bunyan logger class › Test init method › should create a default logger
- `unit/loggers/base.spec.js#04-should-create-a-default-logger` Test Bunyan logger class › Test stop method › should create a default logger
- `unit/loggers/base.spec.js#05-should-find-the-correct-log-level-if-loglevel-is-string` Test Bunyan logger class › Test getLogLevel method › should find the correct log level if logLevel is string
- `unit/loggers/base.spec.js#06-should-find-the-correct-log-level-if-loglevel-is-object` Test Bunyan logger class › Test getLogLevel method › should find the correct log level if logLevel is object
- `unit/loggers/base.spec.js#07-should-return-null` Test Bunyan logger class › Test getLogHandler abstract method › should return null
- `unit/loggers/base.spec.js#08-should-contain-log-levels` Test Bunyan logger class › Test LEVELS static property › should contain log levels

### `unit/loggers/bunyan.spec.js`

- `unit/loggers/bunyan.spec.js#01-should-create-with-default-options` Test Bunyan logger class › Test Constructor › should create with default options
- `unit/loggers/bunyan.spec.js#02-should-create-with-custom-options` Test Bunyan logger class › Test Constructor › should create with custom options
- `unit/loggers/bunyan.spec.js#03-should-create-a-default-logger` Test Bunyan logger class › Test init method › should create a default logger
- `unit/loggers/bunyan.spec.js#04-should-create-a-default-logger-with-custom-options` Test Bunyan logger class › Test init method › should create a default logger with custom options
- `unit/loggers/bunyan.spec.js#05-should-create-a-child-logger` Test Bunyan logger class › Test getLogHandler method › should create a child logger
- `unit/loggers/bunyan.spec.js#06-should-call-the-createlogger-function` Test Bunyan logger class › Test getLogHandler method › should call the createLogger function
- `unit/loggers/bunyan.spec.js#07-should-not-create-child-logger-if-level-is-null` Test Bunyan logger class › Test getLogHandler method › should not create child logger if level is null
- `unit/loggers/bunyan.spec.js#08-should-not-create-child-logger-if-bindings-is-null` Test Bunyan logger class › Test getLogHandler method › should not create child logger if bindings is null

### `unit/loggers/console.spec.js`

- `unit/loggers/console.spec.js#01-should-create-with-default-options` Test Console logger class › Test Constructor › should create with default options
- `unit/loggers/console.spec.js#02-should-create-with-custom-options` Test Console logger class › Test Constructor › should create with custom options
- `unit/loggers/console.spec.js#03-should-create-a-child-logger` Test Console logger class › Test getLogHandler method › should create a child logger
- `unit/loggers/console.spec.js#04-should-not-call-console-if-level-is-lower` Test Console logger class › Test getLogHandler method › should not call console if level is lower
- `unit/loggers/console.spec.js#05-should-not-create-child-logger-if-level-is-null` Test Console logger class › Test getLogHandler method › should not create child logger if level is null
- `unit/loggers/console.spec.js#06-should-not-create-child-logger-if-bindings-is-null` Test Console logger class › Test getLogHandler method › should not create child logger if bindings is null

### `unit/loggers/datadog.spec.js`

- `unit/loggers/datadog.spec.js#01-should-create-with-default-options` Test Datadog logger class › Test Constructor › should create with default options
- `unit/loggers/datadog.spec.js#02-should-create-with-custom-options` Test Datadog logger class › Test Constructor › should create with custom options
- `unit/loggers/datadog.spec.js#03-should-throw-error-if-apikey-is-not-defined` Test Datadog logger class › Test Constructor › should throw error if apiKey is not defined
- `unit/loggers/datadog.spec.js#04-should-init-the-logger` Test Datadog logger class › Test init method › should init the logger
- `unit/loggers/datadog.spec.js#05-should-init-the-logger-with-custom-options` Test Datadog logger class › Test init method › should init the logger with custom options
- `unit/loggers/datadog.spec.js#06-should-use-custom-objectprinter` Test Datadog logger class › Test init method › should use custom objectPrinter
- `unit/loggers/datadog.spec.js#07-should-create-a-default-logger` Test Datadog logger class › Test stop method › should create a default logger
- `unit/loggers/datadog.spec.js#08-should-return-tags-from-row` Test Datadog logger class › Test getTags method › should return tags from row
- `unit/loggers/datadog.spec.js#09-should-create-a-child-logger` Test Datadog logger class › Test getLogHandler method › should create a child logger
- `unit/loggers/datadog.spec.js#10-should-not-call-console-if-level-is-lower` Test Datadog logger class › Test getLogHandler method › should not call console if level is lower
- `unit/loggers/datadog.spec.js#11-should-not-create-child-logger-if-level-is-null` Test Datadog logger class › Test getLogHandler method › should not create child logger if level is null
- `unit/loggers/datadog.spec.js#12-should-not-create-child-logger-if-bindings-is-null` Test Datadog logger class › Test getLogHandler method › should not create child logger if bindings is null
- `unit/loggers/datadog.spec.js#13-should-call-flush-if-not-interval` Test Datadog logger class › Test getLogHandler method › should call flush if not interval
- `unit/loggers/datadog.spec.js#14-should-do-nothing-if-queue-is-empty` Test Datadog logger class › Test flush method › should do nothing if queue is empty
- `unit/loggers/datadog.spec.js#15-should-render-rows-and-call-appendfile` Test Datadog logger class › Test flush method › should render rows and call appendFile
- `unit/loggers/datadog.spec.js#16-should-call-flush-after-interval` Test Datadog logger class › Test flush method › should call flush after interval

### `unit/loggers/debug.spec.js`

- `unit/loggers/debug.spec.js#01-should-create-with-default-options` Test Debug logger class › Test Constructor › should create with default options
- `unit/loggers/debug.spec.js#02-should-create-with-custom-options` Test Debug logger class › Test Constructor › should create with custom options
- `unit/loggers/debug.spec.js#03-should-create-a-default-logger` Test Debug logger class › Test init method › should create a default logger
- `unit/loggers/debug.spec.js#04-should-create-a-child-logger` Test Debug logger class › Test getLogHandler method › should create a child logger
- `unit/loggers/debug.spec.js#05-should-call-the-createlogger-function` Test Debug logger class › Test getLogHandler method › should call the createLogger function
- `unit/loggers/debug.spec.js#06-should-not-create-child-logger-if-level-is-null` Test Debug logger class › Test getLogHandler method › should not create child logger if level is null
- `unit/loggers/debug.spec.js#07-should-not-create-child-logger-if-bindings-is-null` Test Debug logger class › Test getLogHandler method › should not create child logger if bindings is null

### `unit/loggers/file.spec.js`

- `unit/loggers/file.spec.js#01-should-create-with-default-options` Test File logger class › Test Constructor › should create with default options
- `unit/loggers/file.spec.js#02-should-create-with-custom-options` Test File logger class › Test Constructor › should create with custom options
- `unit/loggers/file.spec.js#03-should-init-the-logger` Test File logger class › Test init method › should init the logger
- `unit/loggers/file.spec.js#04-should-init-the-logger-with-custom-options` Test File logger class › Test init method › should init the logger with custom options
- `unit/loggers/file.spec.js#05-should-create-a-default-logger` Test File logger class › Test stop method › should create a default logger
- `unit/loggers/file.spec.js#06-should-return-interpolated-filename` Test File logger class › Test getFilename method › should return interpolated filename
- `unit/loggers/file.spec.js#07-should-create-a-child-logger` Test File logger class › Test getLogHandler method › should create a child logger
- `unit/loggers/file.spec.js#08-should-not-call-console-if-level-is-lower` Test File logger class › Test getLogHandler method › should not call console if level is lower
- `unit/loggers/file.spec.js#09-should-not-create-child-logger-if-level-is-null` Test File logger class › Test getLogHandler method › should not create child logger if level is null
- `unit/loggers/file.spec.js#10-should-not-create-child-logger-if-bindings-is-null` Test File logger class › Test getLogHandler method › should not create child logger if bindings is null
- `unit/loggers/file.spec.js#11-should-call-flush-if-not-interval` Test File logger class › Test getLogHandler method › should call flush if not interval
- `unit/loggers/file.spec.js#12-should-do-nothing-if-queue-is-empty` Test File logger class › Test flush method › should do nothing if queue is empty
- `unit/loggers/file.spec.js#13-should-render-rows-and-call-appendfile` Test File logger class › Test flush method › should render rows and call appendFile
- `unit/loggers/file.spec.js#14-should-call-flush-after-interval` Test File logger class › Test flush method › should call flush after interval

### `unit/loggers/formatted.spec.js`

- `unit/loggers/formatted.spec.js#01-should-create-with-default-options` Test Formatted logger class › Test Constructor › should create with default options
- `unit/loggers/formatted.spec.js#02-should-create-with-custom-options` Test Formatted logger class › Test Constructor › should create with custom options
- `unit/loggers/formatted.spec.js#03-should-init-the-logger` Test Formatted logger class › Test init method › should init the logger
- `unit/loggers/formatted.spec.js#04-should-init-the-logger-with-custom-options` Test Formatted logger class › Test init method › should init the logger with custom options
- `unit/loggers/formatted.spec.js#05-should-return-interpolated-string` Test Formatted logger class › Test render method › should return interpolated string
- `unit/loggers/formatted.spec.js#06-should-return-a-default-color-for-module-name` Test Formatted logger class › Test getNextColor method › should return a default color for module name
- `unit/loggers/formatted.spec.js#07-should-return-the-default-grey-color-for-module-name-if-disa` Test Formatted logger class › Test getNextColor method › should return the default grey color for module name if disabled
- `unit/loggers/formatted.spec.js#08-should-return-a-custom-color-for-module-name` Test Formatted logger class › Test getNextColor method › should return a custom color for module name
- `unit/loggers/formatted.spec.js#09-should-create-default-full-formatter` Test Formatted logger class › Test getFormatter method › Test getFormatter method without padding › should create default full formatter
- `unit/loggers/formatted.spec.js#10-should-create-simple-formatter` Test Formatted logger class › Test getFormatter method › Test getFormatter method without padding › should create simple formatter
- `unit/loggers/formatted.spec.js#11-should-create-short-formatter` Test Formatted logger class › Test getFormatter method › Test getFormatter method without padding › should create short formatter
- `unit/loggers/formatted.spec.js#12-should-create-json-formatter` Test Formatted logger class › Test getFormatter method › Test getFormatter method without padding › should create json formatter
- `unit/loggers/formatted.spec.js#13-should-create-jsonext-formatter` Test Formatted logger class › Test getFormatter method › Test getFormatter method without padding › should create jsonext formatter
- `unit/loggers/formatted.spec.js#14-should-create-a-custom-template-formatter` Test Formatted logger class › Test getFormatter method › Test getFormatter method without padding › should create a custom template formatter
- `unit/loggers/formatted.spec.js#15-should-use-custom-formatter` Test Formatted logger class › Test getFormatter method › Test getFormatter method without padding › should use custom formatter
- `unit/loggers/formatted.spec.js#16-should-create-default-formatter` Test Formatted logger class › Test getFormatter method › Test getFormatter method with autoPadding › should create default formatter
- `unit/loggers/formatted.spec.js#17-should-create-short-formatter` Test Formatted logger class › Test getFormatter method › Test getFormatter method with autoPadding › should create short formatter
- `unit/loggers/formatted.spec.js#18-should-use-the-default-objectprinter` Test Formatted logger class › Test getFormatter method › Test getFormatter objectPrinter › should use the default objectPrinter
- `unit/loggers/formatted.spec.js#19-should-use-a-custom-objectprinter` Test Formatted logger class › Test getFormatter method › Test getFormatter objectPrinter › should use a custom objectPrinter

### `unit/loggers/index.spec.js`

- `unit/loggers/index.spec.js#01-should-throw-error` Test Loggers resolver › should throw error
- `unit/loggers/index.spec.js#02-should-resolve-bunyan-logger-from-string` Test Loggers resolver › should resolve Bunyan logger from string
- `unit/loggers/index.spec.js#03-should-resolve-bunyan-logger-from-obj` Test Loggers resolver › should resolve Bunyan logger from obj
- `unit/loggers/index.spec.js#04-should-resolve-console-logger-from-string` Test Loggers resolver › should resolve console logger from string
- `unit/loggers/index.spec.js#05-should-resolve-console-logger-from-obj` Test Loggers resolver › should resolve console logger from obj
- `unit/loggers/index.spec.js#06-should-resolve-datadog-logger-from-string` Test Loggers resolver › should resolve Datadog logger from string
- `unit/loggers/index.spec.js#07-should-resolve-datadog-logger-from-obj` Test Loggers resolver › should resolve Datadog logger from obj
- `unit/loggers/index.spec.js#08-should-resolve-debug-logger-from-string` Test Loggers resolver › should resolve Debug logger from string
- `unit/loggers/index.spec.js#09-should-resolve-debug-logger-from-obj` Test Loggers resolver › should resolve Debug logger from obj
- `unit/loggers/index.spec.js#10-should-resolve-file-logger-from-string` Test Loggers resolver › should resolve File logger from string
- `unit/loggers/index.spec.js#11-should-resolve-file-logger-from-obj` Test Loggers resolver › should resolve File logger from obj
- `unit/loggers/index.spec.js#12-should-resolve-log4js-logger-from-string` Test Loggers resolver › should resolve Log4js logger from string
- `unit/loggers/index.spec.js#13-should-resolve-log4js-logger-from-obj` Test Loggers resolver › should resolve Log4js logger from obj
- `unit/loggers/index.spec.js#14-should-resolve-pino-logger-from-string` Test Loggers resolver › should resolve Pino logger from string
- `unit/loggers/index.spec.js#15-should-resolve-pino-logger-from-obj` Test Loggers resolver › should resolve Pino logger from obj
- `unit/loggers/index.spec.js#16-should-resolve-winston-logger-from-string` Test Loggers resolver › should resolve Winston logger from string
- `unit/loggers/index.spec.js#17-should-resolve-winston-logger-from-obj` Test Loggers resolver › should resolve Winston logger from obj
- `unit/loggers/index.spec.js#18-should-resolve-custom-logger` Test Loggers resolver › should resolve custom logger
- `unit/loggers/index.spec.js#19-should-throw-error-if-type-if-not-correct` Test Logger register › should throw error if type if not correct
- `unit/loggers/index.spec.js#20-should-register-new-type` Test Logger register › should register new type
- `unit/loggers/index.spec.js#21-should-find-the-new-type` Test Logger register › should find the new type

### `unit/loggers/log4js.spec.js`

- `unit/loggers/log4js.spec.js#01-should-create-with-default-options` Test Log4js logger class › Test Constructor › should create with default options
- `unit/loggers/log4js.spec.js#02-should-create-with-custom-options` Test Log4js logger class › Test Constructor › should create with custom options
- `unit/loggers/log4js.spec.js#03-should-create-a-default-logger-without-config` Test Log4js logger class › Test init method › should create a default logger without config
- `unit/loggers/log4js.spec.js#04-should-create-a-default-logger-with-config` Test Log4js logger class › Test init method › should create a default logger with config
- `unit/loggers/log4js.spec.js#05-should-create-a-default-logger` Test Log4js logger class › Test stop method › should create a default logger
- `unit/loggers/log4js.spec.js#06-should-create-a-child-logger` Test Log4js logger class › Test getLogHandler method › should create a child logger
- `unit/loggers/log4js.spec.js#07-should-call-the-createlogger-function` Test Log4js logger class › Test getLogHandler method › should call the createLogger function
- `unit/loggers/log4js.spec.js#08-should-not-create-child-logger-if-level-is-null` Test Log4js logger class › Test getLogHandler method › should not create child logger if level is null
- `unit/loggers/log4js.spec.js#09-should-not-create-child-logger-if-bindings-is-null` Test Log4js logger class › Test getLogHandler method › should not create child logger if bindings is null

### `unit/loggers/pino.spec.js`

- `unit/loggers/pino.spec.js#01-should-create-with-default-options` Test Pino logger class › Test Constructor › should create with default options
- `unit/loggers/pino.spec.js#02-should-create-with-custom-options` Test Pino logger class › Test Constructor › should create with custom options
- `unit/loggers/pino.spec.js#03-should-create-a-default-logger` Test Pino logger class › Test init method › should create a default logger
- `unit/loggers/pino.spec.js#04-should-create-a-default-logger-with-custom-options` Test Pino logger class › Test init method › should create a default logger with custom options
- `unit/loggers/pino.spec.js#05-should-create-a-child-logger` Test Pino logger class › Test getLogHandler method › should create a child logger
- `unit/loggers/pino.spec.js#06-should-call-the-createlogger-function` Test Pino logger class › Test getLogHandler method › should call the createLogger function
- `unit/loggers/pino.spec.js#07-should-not-create-child-logger-if-level-is-null` Test Pino logger class › Test getLogHandler method › should not create child logger if level is null
- `unit/loggers/pino.spec.js#08-should-not-create-child-logger-if-bindings-is-null` Test Pino logger class › Test getLogHandler method › should not create child logger if bindings is null

### `unit/loggers/winston.spec.js`

- `unit/loggers/winston.spec.js#01-should-create-with-default-options` Test Winston logger class › Test Constructor › should create with default options
- `unit/loggers/winston.spec.js#02-should-create-with-custom-options` Test Winston logger class › Test Constructor › should create with custom options
- `unit/loggers/winston.spec.js#03-should-create-a-default-logger` Test Winston logger class › Test init method › should create a default logger
- `unit/loggers/winston.spec.js#04-should-create-a-default-logger-with-custom-options` Test Winston logger class › Test init method › should create a default logger with custom options
- `unit/loggers/winston.spec.js#05-should-create-a-child-logger` Test Winston logger class › Test getLogHandler method › should create a child logger
- `unit/loggers/winston.spec.js#06-should-not-call-logger-if-level-is-lower` Test Winston logger class › Test getLogHandler method › should not call logger if level is lower
- `unit/loggers/winston.spec.js#07-should-call-the-createlogger-function` Test Winston logger class › Test getLogHandler method › should call the createLogger function
- `unit/loggers/winston.spec.js#08-should-not-create-child-logger-if-level-is-null` Test Winston logger class › Test getLogHandler method › should not create child logger if level is null
- `unit/loggers/winston.spec.js#09-should-not-create-child-logger-if-bindings-is-null` Test Winston logger class › Test getLogHandler method › should not create child logger if bindings is null

### `unit/metrics/rates.spec.js`

- `unit/metrics/rates.spec.js#01-should-create-metricrate` Test MetricRate class › should create MetricRate
- `unit/metrics/rates.spec.js#02-should-set-value` Test MetricRate class › should set value
- `unit/metrics/rates.spec.js#03-should-call-tick-method` Test MetricRate class › should call tick method
- `unit/metrics/rates.spec.js#04-should-reset-values` Test MetricRate class › should reset values
- `unit/metrics/rates.spec.js#05-should-first-calculate-rate` Test rate calculation › should first calculate rate
- `unit/metrics/rates.spec.js#06-should-calculate-rate-again-2` Test rate calculation › should calculate rate again #2
- `unit/metrics/rates.spec.js#07-should-calculate-rate-again-without-value-update` Test rate calculation › should calculate rate again without value update
- `unit/metrics/rates.spec.js#08-should-rate-goes-zero` Test rate calculation › should rate goes zero

### `unit/metrics/registry.spec.js`

- `unit/metrics/registry.spec.js#01-should-create-with-default-options` Test Metric Registry › Test Constructor › should create with default options
- `unit/metrics/registry.spec.js#02-should-create-with-custom-options` Test Metric Registry › Test Constructor › should create with custom options
- `unit/metrics/registry.spec.js#03-should-not-create-timers-reporter` Test Metric Registry › Test init method › should not create timers & reporter
- `unit/metrics/registry.spec.js#04-should-create-timers-reporter` Test Metric Registry › Test init method › should create timers & reporter
- `unit/metrics/registry.spec.js#05-should-create-multiple-reporters` Test Metric Registry › Test init method › should create multiple reporters
- `unit/metrics/registry.spec.js#06-should-stop-reporters` Test Metric Registry › Test stop method › should stop reporters
- `unit/metrics/registry.spec.js#07-should-throw-errors-if-parameter-is-not-valid` Test Metric Registry › Test register method › should throw errors if parameter is not valid
- `unit/metrics/registry.spec.js#08-should-return-metric-item` Test Metric Registry › Test register method › should return metric item
- `unit/metrics/registry.spec.js#09-should-return-null-if-metrics-disabled` Test Metric Registry › Test register method › should return null if metrics disabled
- `unit/metrics/registry.spec.js#10-should-find-the-stored-metrics-if-metrics-enabled` Test Metric Registry › Test hasMetric method › should find the stored metrics if metrics enabled
- `unit/metrics/registry.spec.js#11-should-not-find-if-metrics-disabled` Test Metric Registry › Test hasMetric method › should not find if metrics disabled
- `unit/metrics/registry.spec.js#12-should-return-the-stored-metrics-if-metrics-enabled` Test Metric Registry › Test getMetric method › should return the stored metrics if metrics enabled
- `unit/metrics/registry.spec.js#13-should-return-null-if-metrics-disabled` Test Metric Registry › Test getMetric method › should return null if metrics disabled
- `unit/metrics/registry.spec.js#14-should-call-increment-method-without-params` Test Metric Registry › Test increment method › should call increment method without params
- `unit/metrics/registry.spec.js#15-should-call-increment-method-with-params` Test Metric Registry › Test increment method › should call increment method with params
- `unit/metrics/registry.spec.js#16-should-throw-error-if-increment-method-is-not-exist` Test Metric Registry › Test increment method › should throw error if increment method is not exist
- `unit/metrics/registry.spec.js#17-should-not-call-increment-method-if-metric-disabled` Test Metric Registry › Test increment method › should not call increment method if metric disabled
- `unit/metrics/registry.spec.js#18-should-call-decrement-method-without-params` Test Metric Registry › Test decrement method › should call decrement method without params
- `unit/metrics/registry.spec.js#19-should-call-decrement-method-with-params` Test Metric Registry › Test decrement method › should call decrement method with params
- `unit/metrics/registry.spec.js#20-should-throw-error-if-metric-has-no-decrement-method` Test Metric Registry › Test decrement method › should throw error if metric has no decrement method
- `unit/metrics/registry.spec.js#21-should-throw-error-if-decrement-method-is-not-exist` Test Metric Registry › Test decrement method › should throw error if decrement method is not exist
- `unit/metrics/registry.spec.js#22-should-not-call-decrement-method-if-metric-disabled` Test Metric Registry › Test decrement method › should not call decrement method if metric disabled
- `unit/metrics/registry.spec.js#23-should-call-set-method-without-params` Test Metric Registry › Test set method › should call set method without params
- `unit/metrics/registry.spec.js#24-should-call-set-method-with-params` Test Metric Registry › Test set method › should call set method with params
- `unit/metrics/registry.spec.js#25-should-throw-error-if-set-method-is-not-exist` Test Metric Registry › Test set method › should throw error if set method is not exist
- `unit/metrics/registry.spec.js#26-should-not-call-set-method-if-metric-disabled` Test Metric Registry › Test set method › should not call set method if metric disabled
- `unit/metrics/registry.spec.js#27-should-call-observe-method-without-params` Test Metric Registry › Test observe method › should call observe method without params
- `unit/metrics/registry.spec.js#28-should-call-observe-method-with-params` Test Metric Registry › Test observe method › should call observe method with params
- `unit/metrics/registry.spec.js#29-should-throw-error-if-observe-method-is-not-exist` Test Metric Registry › Test observe method › should throw error if observe method is not exist
- `unit/metrics/registry.spec.js#30-should-not-call-observe-method-if-metric-disabled` Test Metric Registry › Test observe method › should not call observe method if metric disabled
- `unit/metrics/registry.spec.js#31-should-call-reset-method-without-params` Test Metric Registry › Test reset method › should call reset method without params
- `unit/metrics/registry.spec.js#32-should-call-reset-method-with-params` Test Metric Registry › Test reset method › should call reset method with params
- `unit/metrics/registry.spec.js#33-should-not-call-reset-method-if-metric-disabled` Test Metric Registry › Test reset method › should not call reset method if metric disabled
- `unit/metrics/registry.spec.js#34-should-call-resetall-method-without-params` Test Metric Registry › Test resetAll method › should call resetAll method without params
- `unit/metrics/registry.spec.js#35-should-call-resetall-method-with-params` Test Metric Registry › Test resetAll method › should call resetAll method with params
- `unit/metrics/registry.spec.js#36-should-not-call-resetall-method-if-metric-disabled` Test Metric Registry › Test resetAll method › should not call resetAll method if metric disabled
- `unit/metrics/registry.spec.js#37-should-call-gauge-set-method` Test Metric Registry › Test timer method › should call gauge.set method
- `unit/metrics/registry.spec.js#38-should-call-gauge-set-method-with-params` Test Metric Registry › Test timer method › should call gauge.set method with params
- `unit/metrics/registry.spec.js#39-should-call-histogram-observe-method` Test Metric Registry › Test timer method › should call histogram.observe method
- `unit/metrics/registry.spec.js#40-should-call-histogram-observe-method-with-params` Test Metric Registry › Test timer method › should call histogram.observe method with params
- `unit/metrics/registry.spec.js#41-should-not-call-gauge-set-method-if-metric-disabled` Test Metric Registry › Test timer method › should not call gauge.set method if metric disabled
- `unit/metrics/registry.spec.js#42-should-call-metricchanged-method-of-reporters` Test Metric Registry › Test changed method › should call metricChanged method of reporters
- `unit/metrics/registry.spec.js#43-should-list-all-metrics` Test Metric Registry › Test list method › should list all metrics
- `unit/metrics/registry.spec.js#44-should-filtering-type` Test Metric Registry › Test list method › should filtering type
- `unit/metrics/registry.spec.js#45-should-filtering-types` Test Metric Registry › Test list method › should filtering types
- `unit/metrics/registry.spec.js#46-should-filtering-includes` Test Metric Registry › Test list method › should filtering includes
- `unit/metrics/registry.spec.js#47-should-filtering-multi-includes` Test Metric Registry › Test list method › should filtering multi includes
- `unit/metrics/registry.spec.js#48-should-filtering-excludes` Test Metric Registry › Test list method › should filtering excludes
- `unit/metrics/registry.spec.js#49-should-filtering-multi-excludes` Test Metric Registry › Test list method › should filtering multi excludes
- `unit/metrics/registry.spec.js#50-should-filtering-all` Test Metric Registry › Test list method › should filtering all
- `unit/metrics/registry.spec.js#51-should-pluralize-units` Test Metric Registry › Test pluralizeUnit method › should pluralize units

### `unit/metrics/reporters/base.spec.js`

- `unit/metrics/reporters/base.spec.js#01-should-create-with-default-options` Test Base Reporter class › Test Constructor › should create with default options
- `unit/metrics/reporters/base.spec.js#02-should-create-with-custom-options` Test Base Reporter class › Test Constructor › should create with custom options
- `unit/metrics/reporters/base.spec.js#03-init-should-set-internal-variables` Test Base Reporter class › Test init & stop methods › init - should set internal variables
- `unit/metrics/reporters/base.spec.js#04-stop-should-return-a-promise` Test Base Reporter class › Test init & stop methods › stop - should return a promise
- `unit/metrics/reporters/base.spec.js#05-should-match-included-metrics` Test Base Reporter class › Test matchMetricName method › should match included metrics
- `unit/metrics/reporters/base.spec.js#06-should-not-match-excluded-metrics` Test Base Reporter class › Test matchMetricName method › should not match excluded metrics
- `unit/metrics/reporters/base.spec.js#07-should-match-included-excluded-metrics` Test Base Reporter class › Test matchMetricName method › should match included & excluded metrics
- `unit/metrics/reporters/base.spec.js#08-should-not-format-metric-name` Test Base Reporter class › Test formatMetricName method › should not format metric name
- `unit/metrics/reporters/base.spec.js#09-should-format-metric-name-with-prefix-suffix` Test Base Reporter class › Test formatMetricName method › should format metric name with prefix & suffix
- `unit/metrics/reporters/base.spec.js#10-should-format-metric-name-with-custom-formatter` Test Base Reporter class › Test formatMetricName method › should format metric name with custom formatter
- `unit/metrics/reporters/base.spec.js#11-should-not-format-label-name` Test Base Reporter class › Test formatLabelName method › should not format label name
- `unit/metrics/reporters/base.spec.js#12-should-format-label-name-with-custom-formatter` Test Base Reporter class › Test formatLabelName method › should format label name with custom formatter

### `unit/metrics/reporters/console.spec.js`

- `unit/metrics/reporters/console.spec.js#01-should-create-with-default-options` Test ConsoleReporter class › Test Constructor › should create with default options
- `unit/metrics/reporters/console.spec.js#02-should-create-with-custom-options` Test ConsoleReporter class › Test Constructor › should create with custom options
- `unit/metrics/reporters/console.spec.js#03-should-start-timer` Test ConsoleReporter class › Test init method › should start timer
- `unit/metrics/reporters/console.spec.js#04-should-not-start-timer` Test ConsoleReporter class › Test init method › should not start timer
- `unit/metrics/reporters/console.spec.js#05-should-print-lines-to-the-logger` Test ConsoleReporter class › Test print method › should print lines to the logger
- `unit/metrics/reporters/console.spec.js#06-should-not-print-lines-to-the-logger` Test ConsoleReporter class › Test print method with onlyChanges › should not print lines to the logger
- `unit/metrics/reporters/console.spec.js#07-should-print-changes-only` Test ConsoleReporter class › Test print method with onlyChanges › should print changes only

### `unit/metrics/reporters/csv.spec.js`

- `unit/metrics/reporters/csv.spec.js#01-should-create-with-default-options` Test CSVReporter class › Test Constructor › should create with default options
- `unit/metrics/reporters/csv.spec.js#02-should-create-with-custom-options` Test CSVReporter class › Test Constructor › should create with custom options
- `unit/metrics/reporters/csv.spec.js#03-should-start-timer-create-directory` Test CSVReporter class › Test init method › should start timer & create directory
- `unit/metrics/reporters/csv.spec.js#04-should-not-start-timer-but-create-directory` Test CSVReporter class › Test init method › should not start timer but create directory
- `unit/metrics/reporters/csv.spec.js#05-should-convert-labels-to-filename-compatible-string` Test CSVReporter class › Test labelsToStr method › should convert labels to filename compatible string
- `unit/metrics/reporters/csv.spec.js#06-should-create-metric-based-filename` Test CSVReporter class › Test getFilename method › should create metric-based filename
- `unit/metrics/reporters/csv.spec.js#07-should-create-label-based-filename` Test CSVReporter class › Test getFilename method › should create label-based filename
- `unit/metrics/reporters/csv.spec.js#08-should-create-metric-based-filename` Test CSVReporter class › Test getFilename method › should create metric-based filename
- `unit/metrics/reporters/csv.spec.js#09-should-create-a-new-file-with-header-data` Test CSVReporter class › Test writeRow method › should create a new file with header & data
- `unit/metrics/reporters/csv.spec.js#10-should-append-data` Test CSVReporter class › Test writeRow method › should append data
- `unit/metrics/reporters/csv.spec.js#11-should-call-broker-emit-with-changes` Test CSVReporter class › Test flush method › should call broker emit with changes
- `unit/metrics/reporters/csv.spec.js#12-should-write-changes-only` Test CSVReporter class › Test flush method › should write changes only

### `unit/metrics/reporters/datadog.spec.js`

- `unit/metrics/reporters/datadog.spec.js#01-should-create-with-default-options` Test Datadog Reporter class › Test Constructor › should create with default options
- `unit/metrics/reporters/datadog.spec.js#02-should-create-with-custom-options` Test Datadog Reporter class › Test Constructor › should create with custom options
- `unit/metrics/reporters/datadog.spec.js#03-should-throw-error-if-apikey-is-not-defined` Test Datadog Reporter class › Test Constructor › should throw error if apiKey is not defined
- `unit/metrics/reporters/datadog.spec.js#04-should-start-timer` Test Datadog Reporter class › Test init method › should start timer
- `unit/metrics/reporters/datadog.spec.js#05-should-generate-defaultlabels` Test Datadog Reporter class › Test init method › should generate defaultLabels
- `unit/metrics/reporters/datadog.spec.js#06-should-set-static-defaultlabels` Test Datadog Reporter class › Test init method › should set static defaultLabels
- `unit/metrics/reporters/datadog.spec.js#07-should-call-generatedatadogseries-method-but-not-fetch` Test Datadog Reporter class › Test flush method › should call generateDatadogSeries method but not fetch
- `unit/metrics/reporters/datadog.spec.js#08-should-call-generatedatadogseries-method-fetch` Test Datadog Reporter class › Test flush method › should call generateDatadogSeries method & fetch
- `unit/metrics/reporters/datadog.spec.js#09-should-call-generatedatadogseries-method-but-not-fetch` Test Datadog Reporter class › Test generateDatadogSeries method › should call generateDatadogSeries method but not fetch

### `unit/metrics/reporters/event.spec.js`

- `unit/metrics/reporters/event.spec.js#01-should-create-with-default-options` Test EventReporter class › Test Constructor › should create with default options
- `unit/metrics/reporters/event.spec.js#02-should-create-with-custom-options` Test EventReporter class › Test Constructor › should create with custom options
- `unit/metrics/reporters/event.spec.js#03-should-start-timer` Test EventReporter class › Test init method › should start timer
- `unit/metrics/reporters/event.spec.js#04-should-not-start-timer` Test EventReporter class › Test init method › should not start timer
- `unit/metrics/reporters/event.spec.js#05-should-call-broker-emit-with-changes` Test EventReporter class › Test sendEvent method › should call broker emit with changes
- `unit/metrics/reporters/event.spec.js#06-should-call-broker-broadcast` Test EventReporter class › Test sendEvent method with onlyChanges › should call broker.broadcast
- `unit/metrics/reporters/event.spec.js#07-should-send-changes-only` Test EventReporter class › Test sendEvent method with onlyChanges › should send changes only
- `unit/metrics/reporters/event.spec.js#08-should-send-changes-with-groups` Test EventReporter class › Test sendEvent method with onlyChanges › should send changes with groups

### `unit/metrics/reporters/index.spec.js`

- `unit/metrics/reporters/index.spec.js#01-should-throw-error` Test MetricReporters resolver › should throw error
- `unit/metrics/reporters/index.spec.js#02-should-resolve-console-metric-reporter-from-string` Test MetricReporters resolver › should resolve console metric reporter from string
- `unit/metrics/reporters/index.spec.js#03-should-resolve-console-metric-reporter-from-obj` Test MetricReporters resolver › should resolve console metric reporter from obj
- `unit/metrics/reporters/index.spec.js#04-should-resolve-csv-metric-reporter-from-string` Test MetricReporters resolver › should resolve CSV metric reporter from string
- `unit/metrics/reporters/index.spec.js#05-should-resolve-csv-metric-reporter-from-obj` Test MetricReporters resolver › should resolve CSV metric reporter from obj
- `unit/metrics/reporters/index.spec.js#06-should-resolve-event-metric-reporter-from-string` Test MetricReporters resolver › should resolve event metric reporter from string
- `unit/metrics/reporters/index.spec.js#07-should-resolve-event-metric-reporter-from-obj` Test MetricReporters resolver › should resolve event metric reporter from obj
- `unit/metrics/reporters/index.spec.js#08-should-resolve-prometheus-metric-reporter-from-string` Test MetricReporters resolver › should resolve Prometheus metric reporter from string
- `unit/metrics/reporters/index.spec.js#09-should-resolve-prometheus-metric-reporter-from-obj` Test MetricReporters resolver › should resolve Prometheus metric reporter from obj
- `unit/metrics/reporters/index.spec.js#10-should-resolve-datadog-metric-reporter-from-string` Test MetricReporters resolver › should resolve Datadog metric reporter from string
- `unit/metrics/reporters/index.spec.js#11-should-resolve-datadog-metric-reporter-from-obj` Test MetricReporters resolver › should resolve Datadog metric reporter from obj
- `unit/metrics/reporters/index.spec.js#12-should-resolve-statsd-metric-reporter-from-string` Test MetricReporters resolver › should resolve StatsD metric reporter from string
- `unit/metrics/reporters/index.spec.js#13-should-resolve-statsd-metric-reporter-from-obj` Test MetricReporters resolver › should resolve StatsD metric reporter from obj
- `unit/metrics/reporters/index.spec.js#14-should-throw-error-if-type-if-not-correct` Test Reporter register › should throw error if type if not correct
- `unit/metrics/reporters/index.spec.js#15-should-register-new-type` Test Reporter register › should register new type
- `unit/metrics/reporters/index.spec.js#16-should-find-the-new-type` Test Reporter register › should find the new type

### `unit/metrics/reporters/prometheus.spec.js`

- `unit/metrics/reporters/prometheus.spec.js#01-should-create-with-default-options` Test Prometheus Reporter class › Test Constructor › should create with default options
- `unit/metrics/reporters/prometheus.spec.js#02-should-create-with-custom-options` Test Prometheus Reporter class › Test Constructor › should create with custom options
- `unit/metrics/reporters/prometheus.spec.js#03-should-create-http-server` Test Prometheus Reporter class › Test init method › should create HTTP server
- `unit/metrics/reporters/prometheus.spec.js#04-should-generate-defaultlabels` Test Prometheus Reporter class › Test init method › should generate defaultLabels
- `unit/metrics/reporters/prometheus.spec.js#05-should-set-static-defaultlabels` Test Prometheus Reporter class › Test init method › should set static defaultLabels
- `unit/metrics/reporters/prometheus.spec.js#06-should-stop-http-server` Test Prometheus Reporter class › Test stop method › should stop HTTP server
- `unit/metrics/reporters/prometheus.spec.js#07-should-return-404-if-path-is-not-match` Test Prometheus Reporter class › Test HTTP handler method › should return 404 if path is not match
- `unit/metrics/reporters/prometheus.spec.js#08-should-call-generateprometheusresponse-method-and-send-respo` Test Prometheus Reporter class › Test HTTP handler method › should call generatePrometheusResponse method and send response
- `unit/metrics/reporters/prometheus.spec.js#09-should-call-generateprometheusresponse-method-and-send-respo` Test Prometheus Reporter class › Test HTTP handler method › should call generatePrometheusResponse method and send response
- `unit/metrics/reporters/prometheus.spec.js#10-should-call-generateprometheusresponse-method-but-not-fetch` Test Prometheus Reporter class › Test generatePrometheusResponse method › should call generatePrometheusResponse method but not fetch

### `unit/metrics/reporters/statsd.spec.js`

- `unit/metrics/reporters/statsd.spec.js#01-should-create-with-default-options` Test StatsDReporter class › Test Constructor › should create with default options
- `unit/metrics/reporters/statsd.spec.js#02-should-create-with-custom-options` Test StatsDReporter class › Test Constructor › should create with custom options
- `unit/metrics/reporters/statsd.spec.js#03-should-start-timer-create-directory` Test StatsDReporter class › Test init method › should start timer & create directory
- `unit/metrics/reporters/statsd.spec.js#04-should-convert-labels-to-filename-compatible-string` Test StatsDReporter class › Test labelsToTags method › should convert labels to filename compatible string
- `unit/metrics/reporters/statsd.spec.js#05-should-call-generatestatsdseries` Test StatsDReporter class › Test flush method › should call generateStatsDSeries
- `unit/metrics/reporters/statsd.spec.js#06-should-call-generatestatsdseries-sendchunks` Test StatsDReporter class › Test flush method › should call generateStatsDSeries & sendChunks
- `unit/metrics/reporters/statsd.spec.js#07-should-call-send-with-chunks` Test StatsDReporter class › Test sendChunks method with maxPayloadSize › should call send with chunks
- `unit/metrics/reporters/statsd.spec.js#08-should-call-send-with-the-rest` Test StatsDReporter class › Test sendChunks method with maxPayloadSize › should call send with the rest
- `unit/metrics/reporters/statsd.spec.js#09-should-not-call-send` Test StatsDReporter class › Test sendChunks method with maxPayloadSize › should not call send
- `unit/metrics/reporters/statsd.spec.js#10-should-call-send-with-all-chunks` Test StatsDReporter class › Test sendChunks method without maxPayloadSize › should call send with all chunks
- `unit/metrics/reporters/statsd.spec.js#11-should-not-call-send` Test StatsDReporter class › Test sendChunks method without maxPayloadSize › should not call send
- `unit/metrics/reporters/statsd.spec.js#12-should-send-data-via-udp4` Test StatsDReporter class › Test send method › should send data via udp4
- `unit/metrics/reporters/statsd.spec.js#13-should-call-generatestatdline` Test StatsDReporter class › Test generateStatsDSeries & generateStatDLine method › should call generateStatDLine
- `unit/metrics/reporters/statsd.spec.js#14-should-call-generatestatdline` Test StatsDReporter class › Test metricChanged method › should call generateStatDLine

### `unit/metrics/types/base.spec.js`

- `unit/metrics/types/base.spec.js#01-should-create-with-base-options` Test Base Metric class › Test Constructor › should create with base options
- `unit/metrics/types/base.spec.js#02-should-create-with-all-options` Test Base Metric class › Test Constructor › should create with all options
- `unit/metrics/types/base.spec.js#03-should-clear-dirty-flag` Test Base Metric class › Test setDirty & clearDirty › should clear dirty flag
- `unit/metrics/types/base.spec.js#04-should-create-empty-hash-because-labels-are-not-defined` Test Base Metric class › Test hashingLabels › should create empty hash because labels are not defined
- `unit/metrics/types/base.spec.js#05-should-create-limited-hash-because-labels-are-not-defined` Test Base Metric class › Test hashingLabels › should create limited hash because labels are not defined
- `unit/metrics/types/base.spec.js#06-should-create-full-hash-because-labels-are-not-defined` Test Base Metric class › Test hashingLabels › should create full hash because labels are not defined
- `unit/metrics/types/base.spec.js#07-should-return-the-correct-values` Test Base Metric class › Test get & clear method › should return the correct values
- `unit/metrics/types/base.spec.js#08-should-clear-all-values` Test Base Metric class › Test get & clear method › should clear all values
- `unit/metrics/types/base.spec.js#09-should-call-generatesnapshot` Test Base Metric class › Test snapshot method › should call generateSnapshot
- `unit/metrics/types/base.spec.js#10-should-not-call-generatesnapshot` Test Base Metric class › Test snapshot method › should not call generateSnapshot
- `unit/metrics/types/base.spec.js#11-should-call-setdirty-registry-changed` Test Base Metric class › Test changed method › should call setDirty & registry.changed
- `unit/metrics/types/base.spec.js#12-should-call-snapshot-generate-pojo` Test Base Metric class › Test toObject method › should call snapshot & generate POJO

### `unit/metrics/types/counter.spec.js`

- `unit/metrics/types/counter.spec.js#01-should-create-with-base-options` Test Base Metric class › Test Constructor › should create with base options
- `unit/metrics/types/counter.spec.js#02-should-call-set-method` Test Base Metric class › Test increment method › should call set method
- `unit/metrics/types/counter.spec.js#03-should-throw-error` Test Base Metric class › Test decrement method › should throw error
- `unit/metrics/types/counter.spec.js#04-should-store-a-value` Test Base Metric class › Test set, reset & resetAll method › should store a value
- `unit/metrics/types/counter.spec.js#05-should-store-a-labeled-value` Test Base Metric class › Test set, reset & resetAll method › should store a labeled value
- `unit/metrics/types/counter.spec.js#06-should-update-the-labeled-value` Test Base Metric class › Test set, reset & resetAll method › should update the labeled value
- `unit/metrics/types/counter.spec.js#07-should-reset-the-labeled-value` Test Base Metric class › Test set, reset & resetAll method › should reset the labeled value
- `unit/metrics/types/counter.spec.js#08-should-reset-all-values` Test Base Metric class › Test set, reset & resetAll method › should reset all values
- `unit/metrics/types/counter.spec.js#09-should-generate-a-snapshot` Test Base Metric class › Test generateSnapshot method › should generate a snapshot

### `unit/metrics/types/gauge.spec.js`

- `unit/metrics/types/gauge.spec.js#01-should-create-with-base-options` Test Base Metric class › Test Constructor › should create with base options
- `unit/metrics/types/gauge.spec.js#02-should-create-with-custom-options` Test Base Metric class › Test Constructor › should create with custom options
- `unit/metrics/types/gauge.spec.js#03-should-call-set-method` Test Base Metric class › Test increment method › should call set method
- `unit/metrics/types/gauge.spec.js#04-should-call-set-method` Test Base Metric class › Test decrement method › should call set method
- `unit/metrics/types/gauge.spec.js#05-should-store-a-value` Test Base Metric class › Test set, reset & resetAll method › should store a value
- `unit/metrics/types/gauge.spec.js#06-should-store-a-labeled-value` Test Base Metric class › Test set, reset & resetAll method › should store a labeled value
- `unit/metrics/types/gauge.spec.js#07-should-update-the-labeled-value` Test Base Metric class › Test set, reset & resetAll method › should update the labeled value
- `unit/metrics/types/gauge.spec.js#08-should-reset-the-labeled-value` Test Base Metric class › Test set, reset & resetAll method › should reset the labeled value
- `unit/metrics/types/gauge.spec.js#09-should-reset-all-values` Test Base Metric class › Test set, reset & resetAll method › should reset all values
- `unit/metrics/types/gauge.spec.js#10-should-generate-a-snapshot` Test Base Metric class › Test generateSnapshot method › should generate a snapshot

### `unit/metrics/types/histogram.spec.js`

- `unit/metrics/types/histogram.spec.js#01-should-create-with-default-options` Test Base Metric class › Test Constructor › should create with default options
- `unit/metrics/types/histogram.spec.js#02-should-create-with-default-buckets` Test Base Metric class › Test Constructor › Test with buckets › should create with default buckets
- `unit/metrics/types/histogram.spec.js#03-should-create-with-custom-buckets` Test Base Metric class › Test Constructor › Test with buckets › should create with custom buckets
- `unit/metrics/types/histogram.spec.js#04-should-create-with-linearbuckets` Test Base Metric class › Test Constructor › Test with buckets › should create with linearBuckets
- `unit/metrics/types/histogram.spec.js#05-should-create-with-exponentialbuckets` Test Base Metric class › Test Constructor › Test with buckets › should create with exponentialBuckets
- `unit/metrics/types/histogram.spec.js#06-should-create-with-default-quantiles` Test Base Metric class › Test Constructor › Test with quantiles › should create with default quantiles
- `unit/metrics/types/histogram.spec.js#07-should-create-with-custom-quantiles` Test Base Metric class › Test Constructor › Test with quantiles › should create with custom quantiles
- `unit/metrics/types/histogram.spec.js#08-should-create-with-rates` Test Base Metric class › Test Constructor › should create with rates
- `unit/metrics/types/histogram.spec.js#09-should-store-values` Test Base Metric class › Test observe method › Test without buckets & quantiles › should store values
- `unit/metrics/types/histogram.spec.js#10-should-sum-values` Test Base Metric class › Test observe method › Test without buckets & quantiles › should sum values
- `unit/metrics/types/histogram.spec.js#11-should-store-values` Test Base Metric class › Test observe method › Test with buckets › should store values
- `unit/metrics/types/histogram.spec.js#12-should-sum-values` Test Base Metric class › Test observe method › Test with buckets › should sum values
- `unit/metrics/types/histogram.spec.js#13-should-store-values` Test Base Metric class › Test observe method › Test with quantiles › should store values
- `unit/metrics/types/histogram.spec.js#14-should-sum-values` Test Base Metric class › Test observe method › Test with quantiles › should sum values
- `unit/metrics/types/histogram.spec.js#15-should-store-values` Test Base Metric class › Test observe method › Test with rate › should store values
- `unit/metrics/types/histogram.spec.js#16-should-sum-values` Test Base Metric class › Test observe method › Test with rate › should sum values
- `unit/metrics/types/histogram.spec.js#17-should-generate-bucket-object` Test Base Metric class › Test createBucketValues method › should generate bucket object
- `unit/metrics/types/histogram.spec.js#18-should-generate-snapshot` Test Base Metric class › Test generateSnapshot & generateItemSnapshot methods › should generate snapshot
- `unit/metrics/types/histogram.spec.js#19-should-initialize-a-value-item` Test Base Metric class › Test resetItem method › should initialize a value item
- `unit/metrics/types/histogram.spec.js#20-should-store-initial-values` Test Base Metric class › Test reset & resetAll method › should store initial values
- `unit/metrics/types/histogram.spec.js#21-should-reset-the-labeled-value` Test Base Metric class › Test reset & resetAll method › should reset the labeled value
- `unit/metrics/types/histogram.spec.js#22-should-reset-all-values` Test Base Metric class › Test reset & resetAll method › should reset all values
- `unit/metrics/types/histogram.spec.js#23-should-linear-generate-bucket` Test Base Metric class › Test generateLinearBuckets & generateExponentialBuckets method › should linear generate bucket
- `unit/metrics/types/histogram.spec.js#24-should-exponential-generate-bucket` Test Base Metric class › Test generateLinearBuckets & generateExponentialBuckets method › should exponential generate bucket
- `unit/metrics/types/histogram.spec.js#25-should-create-variables` Test Bucket class › should create variables
- `unit/metrics/types/histogram.spec.js#26-should-store-samples` Test Bucket class › should store samples
- `unit/metrics/types/histogram.spec.js#27-should-clear-samples` Test Bucket class › should clear samples
- `unit/metrics/types/histogram.spec.js#28-should-create-variables` Test TimeWindowQuantiles class › should create variables
- `unit/metrics/types/histogram.spec.js#29-should-set-dirty-flag` Test TimeWindowQuantiles class › should set dirty flag
- `unit/metrics/types/histogram.spec.js#30-should-add-value-to-the-current-bucket` Test TimeWindowQuantiles class › should add value to the current bucket
- `unit/metrics/types/histogram.spec.js#31-should-call-rotate-after-10-secs` Test TimeWindowQuantiles class › should call rotate after 10 secs
- `unit/metrics/types/histogram.spec.js#32-should-increase-bucket-index` Test TimeWindowQuantiles class › should increase bucket index
- `unit/metrics/types/histogram.spec.js#33-should-reset-bucket-index-samples` Test TimeWindowQuantiles class › should reset bucket index & samples
- `unit/metrics/types/histogram.spec.js#34-should-generate-snapshot` Test TimeWindowQuantiles class › should generate snapshot
- `unit/metrics/types/histogram.spec.js#35-should-not-generate-snapshot` Test TimeWindowQuantiles class › should not generate snapshot

### `unit/metrics/types/index.spec.js`

- `unit/metrics/types/index.spec.js#01-should-throw-error` Test MetricTypes resolver › should throw error
- `unit/metrics/types/index.spec.js#02-should-resolve-metric-types-by-string` Test MetricTypes resolver › should resolve metric types by string
- `unit/metrics/types/index.spec.js#03-should-throw-error-if-type-if-not-correct` Test MetricTypes register › should throw error if type if not correct
- `unit/metrics/types/index.spec.js#04-should-register-new-type` Test MetricTypes register › should register new type
- `unit/metrics/types/index.spec.js#05-should-find-the-new-type` Test MetricTypes register › should find the new type

### `unit/metrics/types/info.spec.js`

- `unit/metrics/types/info.spec.js#01-should-create-with-base-options` Test Base Metric class › Test Constructor › should create with base options
- `unit/metrics/types/info.spec.js#02-should-store-a-value` Test Base Metric class › Test set, reset & resetAll method › should store a value
- `unit/metrics/types/info.spec.js#03-should-store-a-labeled-value` Test Base Metric class › Test set, reset & resetAll method › should store a labeled value
- `unit/metrics/types/info.spec.js#04-should-update-the-labeled-value` Test Base Metric class › Test set, reset & resetAll method › should update the labeled value
- `unit/metrics/types/info.spec.js#05-should-reset-the-labeled-value` Test Base Metric class › Test set, reset & resetAll method › should reset the labeled value
- `unit/metrics/types/info.spec.js#06-should-reset-all-values` Test Base Metric class › Test set, reset & resetAll method › should reset all values
- `unit/metrics/types/info.spec.js#07-should-generate-a-snapshot` Test Base Metric class › Test generateSnapshot method › should generate a snapshot

### `integration/async-storage.spec.js`

- `integration/async-storage.spec.js#01-should-set-broker-create-store` Test Async Storage class › should set broker & create store
- `integration/async-storage.spec.js#02-should-store-context-for-async-thread` Test Async Storage class › should store context for async thread

### `integration/broker-internal.spec.js`

- `integration/broker-internal.spec.js#01-should-register-node-internal-actions` Test internal services › should register $node internal actions
- `integration/broker-internal.spec.js#02-should-return-node-list` Test internal services › should return node list
- `integration/broker-internal.spec.js#03-should-return-service-list` Test internal services › should return service list
- `integration/broker-internal.spec.js#04-should-return-service-list-skipinternal-withactions` Test internal services › should return service list (skipInternal, withActions)
- `integration/broker-internal.spec.js#05-should-return-action-list` Test internal services › should return action list
- `integration/broker-internal.spec.js#06-should-return-action-list-skipinternal-withendpoints` Test internal services › should return action list (skipInternal, withEndpoints)
- `integration/broker-internal.spec.js#07-should-return-event-list` Test internal services › should return event list
- `integration/broker-internal.spec.js#08-should-return-event-list-withendpoints` Test internal services › should return event list (withEndpoints)
- `integration/broker-internal.spec.js#09-should-return-health-of-node` Test internal services › should return health of node
- `integration/broker-internal.spec.js#10-should-return-metrics` Test internal services › should return metrics

### `integration/broker-transit.spec.js`

- `integration/broker-transit.spec.js#01-should-call-echo-reply-on-b2` Test RPC › should call echo.reply on b2
- `integration/broker-transit.spec.js#02-should-call-double-rpc-b1-b2-b1-b2-b1-emit-an-event-to-b1` Test RPC › should call double RPC (b1 -> b2 -> b1 -> b2 -> b1) & emit an event to b1
- `integration/broker-transit.spec.js#03-should-emit-receive-an-event-via-transporter` Test RPC › should emit & receive an event via transporter
- `integration/broker-transit.spec.js#04-should-return-with-requesttimeout` Test RPC › should return with RequestTimeout
- `integration/broker-transit.spec.js#05-should-return-with-fallbackresponse` Test RPC › should return with fallbackResponse
- `integration/broker-transit.spec.js#06-should-have-event-listener-for-emitter-some-thing` Test RPC › should have event listener for emitter.some.thing
- `integration/broker-transit.spec.js#07-should-not-have-event-listener-for-other-some-thing` Test RPC › should not have event listener for other.some.thing

### `integration/broker.spec.js`

- `integration/broker.spec.js#01-should-create-service-from-schema` Test load services › should create service from schema
- `integration/broker.spec.js#02-should-load-all-services` Test load services › should load all services
- `integration/broker.spec.js#03-should-create-service-from-es6-instance-without-schema-mods` Test load services › should create service from ES6 instance without schema mods
- `integration/broker.spec.js#04-should-create-service-from-es6-instance-with-schema-mods` Test load services › should create service from ES6 instance with schema mods
- `integration/broker.spec.js#05-should-return-context-call-the-action-handler` Test local call › should return context & call the action handler
- `integration/broker.spec.js#06-should-set-params-to-context` Test local call › should set params to context
- `integration/broker.spec.js#07-should-create-a-sub-context-of-parent-context` Test local call › should create a sub context of parent context
- `integration/broker.spec.js#08-should-merge-meta-from-sub-context-to-parent-context` Test local call › should merge meta from sub context to parent context
- `integration/broker.spec.js#09-should-call-the-v1-handler` Test versioned action registration › should call the v1 handler
- `integration/broker.spec.js#10-should-call-the-v2-handler` Test versioned action registration › should call the v2 handler
- `integration/broker.spec.js#11-should-call-action-handler-because-the-cache-is-empty` Test cachers › should call action handler because the cache is empty
- `integration/broker.spec.js#12-should-not-call-action-handler-because-the-cache-is-loaded` Test cachers › should NOT call action handler because the cache is loaded
- `integration/broker.spec.js#13-clear-the-cache-with-save-action` Test cachers › clear the cache with `save` action
- `integration/broker.spec.js#14-should-not-call-action-handler-because-the-cache-is-loaded` Test cachers › should NOT call action handler because the cache is loaded

### `integration/circuit-breaker.spec.js`

- `integration/circuit-breaker.spec.js#01-should-call-happy-x5-without-problem` Test circuit breaker › should call 'happy' x5 without problem
- `integration/circuit-breaker.spec.js#02-should-call-angry-and-throw-moleculererror` Test circuit breaker › should call 'angry' and throw MoleculerError
- `integration/circuit-breaker.spec.js#03-should-switched-to-half-open-and-again-open` Test circuit breaker › should switched to half-open and again open
- `integration/circuit-breaker.spec.js#04-should-switched-to-half-open-and-close` Test circuit breaker › should switched to half-open and close

### `integration/event-balancer.spec.js`

- `integration/event-balancer.spec.js#01-send-a-user-created-event-with-balancing-1` Test event balancing › send a 'user.created' event with balancing #1
- `integration/event-balancer.spec.js#02-send-a-user-created-event-with-balancing-2` Test event balancing › send a 'user.created' event with balancing #2
- `integration/event-balancer.spec.js#03-send-a-user-created-event-with-balancing-3` Test event balancing › send a 'user.created' event with balancing #3
- `integration/event-balancer.spec.js#04-send-a-user-created-event-with-balancing-4` Test event balancing › send a 'user.created' event with balancing #4
- `integration/event-balancer.spec.js#05-send-a-user-updated-event-with-balancing-1` Test event balancing › send a 'user.updated' event with balancing #1
- `integration/event-balancer.spec.js#06-send-a-user-updated-event-with-balancing-2` Test event balancing › send a 'user.updated' event with balancing #2
- `integration/event-balancer.spec.js#07-send-a-user-created-event-to-filtered-groups-1` Test event balancing › send a 'user.created' event to filtered groups #1
- `integration/event-balancer.spec.js#08-send-a-user-created-event-to-filtered-groups-2` Test event balancing › send a 'user.created' event to filtered groups #2
- `integration/event-balancer.spec.js#09-broadcast-a-user-created-event-to-all-nodes-services` Test event balancing › broadcast a 'user.created' event to all nodes & services
- `integration/event-balancer.spec.js#10-broadcast-a-user-created-event-to-filtered-group` Test event balancing › broadcast a 'user.created' event to filtered group
- `integration/event-balancer.spec.js#11-broadcast-a-user-created-event-to-filtered-groups` Test event balancing › broadcast a 'user.created' event to filtered groups
- `integration/event-balancer.spec.js#12-broadcastlocal-a-user-created-event-to-local-services` Test event balancing › broadcastLocal a 'user.created' event to local services
- `integration/event-balancer.spec.js#13-broadcastlocal-an-other-thing-event-to-local-services` Test event balancing › broadcastLocal an 'other.thing' event to local services
- `integration/event-balancer.spec.js#14-broadcast-an-other-thing-event-to-all-services` Test event balancing › broadcast an 'other.thing' event to all services
- `integration/event-balancer.spec.js#15-emit-an-other-thing-event-with-preferlocal` Test event balancing › emit an 'other.thing' event with preferLocal
- `integration/event-balancer.spec.js#16-emit-an-other-thing-event-with-preferlocal-2nd` Test event balancing › emit an 'other.thing' event with preferLocal 2nd
- `integration/event-balancer.spec.js#17-emit-an-other-thing-without-preferlocal` Test event balancing › emit an 'other.thing' without preferLocal
- `integration/event-balancer.spec.js#18-broadcast-a-internal-user-event-event-on-master` Test event balancing › broadcast a '$internal.user.event' event on master
- `integration/event-balancer.spec.js#19-broadcast-a-internal-user-event-event-on-node1` Test event balancing › broadcast a '$internal.user.event' event on node1
- `integration/event-balancer.spec.js#20-broadcastlocal-a-internal-user-event-event-on-node1` Test event balancing › broadcastLocal a '$internal.user.event' event on node1
- `integration/event-balancer.spec.js#21-emit-a-internal-user-event-event-on-node1` Test event balancing › emit a '$internal.user.event' event on node1
- `integration/event-balancer.spec.js#22-send-a-user-created-event-with-balancing-1` Test multiple handler in the same group balancing › send a 'user.created' event with balancing #1
- `integration/event-balancer.spec.js#23-send-a-user-created-event-with-balancing-2` Test multiple handler in the same group balancing › send a 'user.created' event with balancing #2
- `integration/event-balancer.spec.js#24-send-a-user-created-event-with-balancing-to-filtered-group` Test multiple handler in the same group balancing › send a 'user.created' event with balancing to filtered group
- `integration/event-balancer.spec.js#25-send-a-user-created-event-with-balancing-1` Test multiple handler in the same group balancing › send a 'user.created' event with balancing #1
- `integration/event-balancer.spec.js#26-send-a-user-created-event-with-balancing-2` Test multiple handler in the same group balancing › send a 'user.created' event with balancing #2
- `integration/event-balancer.spec.js#27-send-a-user-created-event-with-balancing-to-filtered-group-1` Test multiple handler in the same group balancing › send a 'user.created' event with balancing to filtered group #1
- `integration/event-balancer.spec.js#28-send-a-user-created-event-with-balancing-to-filtered-group-2` Test multiple handler in the same group balancing › send a 'user.created' event with balancing to filtered group #2
- `integration/event-balancer.spec.js#29-broadcast-a-user-created-event-to-all-nodes-services` Test multiple handler in the same group balancing › broadcast a 'user.created' event to all nodes & services
- `integration/event-balancer.spec.js#30-broadcast-a-user-created-event-to-filtered-group` Test multiple handler in the same group balancing › broadcast a 'user.created' event to filtered group
- `integration/event-balancer.spec.js#31-broadcast-a-user-created-event-to-filtered-groups` Test multiple handler in the same group balancing › broadcast a 'user.created' event to filtered groups

### `integration/middlewares.spec.js`

- `integration/middlewares.spec.js#01-the-context-is-passed-through-the-call-middlware` Test middleware system › Test hook middleware interceptors. › The context is passed through the call middlware.
- `integration/middlewares.spec.js#02-should-register-plugins` Test middleware system › Test with sync & async middlewares › should register plugins
- `integration/middlewares.spec.js#03-should-call-all-middlewares-functions-master` Test middleware system › Test with sync & async middlewares › should call all middlewares functions & master
- `integration/middlewares.spec.js#04-should-register-plugins` Test middleware system › Test with SYNC break › should register plugins
- `integration/middlewares.spec.js#05-should-call-only-mw1-mw2-middlewares-functions` Test middleware system › Test with SYNC break › should call only mw1 & mw2 middlewares functions
- `integration/middlewares.spec.js#06-should-register-plugins` Test middleware system › Test middleware system with ASYNC break › should register plugins
- `integration/middlewares.spec.js#07-should-call-only-mw1-mw2-middlewares-functions` Test middleware system › Test middleware system with ASYNC break › should call only mw1 & mw2 middlewares functions
- `integration/middlewares.spec.js#08-should-call-only-mw1-mw2-middlewares-functions` Test middleware system › Test with Error › should call only mw1 & mw2 middlewares functions
- `integration/middlewares.spec.js#09-should-call-created` Test middleware v2 system › should call 'created'
- `integration/middlewares.spec.js#10-should-call-servicecreating-servicecreated` Test middleware v2 system › should call 'serviceCreating' & 'serviceCreated'
- `integration/middlewares.spec.js#11-should-call-starting-started-servicestarting-servicestarted` Test middleware v2 system › should call 'starting', 'started', 'serviceStarting' & serviceStarted'
- `integration/middlewares.spec.js#12-should-call-call-localaction` Test middleware v2 system › should call 'call' & 'localAction'
- `integration/middlewares.spec.js#13-should-call-mcall-localaction` Test middleware v2 system › should call 'mcall' & 'localAction'
- `integration/middlewares.spec.js#14-should-call-emit-localevent` Test middleware v2 system › should call 'emit' & 'localEvent'
- `integration/middlewares.spec.js#15-should-call-broadcast-localevent` Test middleware v2 system › should call 'broadcast' & 'localEvent'
- `integration/middlewares.spec.js#16-should-call-broadcastlocal-localevent` Test middleware v2 system › should call 'broadcastLocal' & 'localEvent'
- `integration/middlewares.spec.js#17-should-call-method-localmethod` Test middleware v2 system › should call method & 'localMethod'
- `integration/middlewares.spec.js#18-should-call-destroyservice-servicestopping-servicestopped` Test middleware v2 system › should call 'destroyService', 'serviceStopping', 'serviceStopped'
- `integration/middlewares.spec.js#19-should-call-stopping-stopped` Test middleware v2 system › should call 'stopping', 'stopped'
- `integration/middlewares.spec.js#20-create-broker-with-transporter` Test middleware v2 system › --- create broker with transporter
- `integration/middlewares.spec.js#21-should-call-remoteaction` Test middleware v2 system › should call 'remoteAction'
- `integration/middlewares.spec.js#22-should-call-transitpublish-transportersend-transporterreceiv` Test middleware v2 system › should call 'transitPublish', 'transporterSend', 'transporterReceive', 'transporterSend'

### `integration/registry.spec.js`

- `integration/registry.spec.js#01-should-list-local-node-service` Test service registry › should list local $node service
- `integration/registry.spec.js#02-start-node1-with-userservice` Test service registry › start node1 with userService
- `integration/registry.spec.js#03-start-node2-with-userservice-payment-service` Test service registry › start node2 with userService & payment service
- `integration/registry.spec.js#04-stop-node2` Test service registry › stop node2
- `integration/registry.spec.js#05-node2-recreate-with-posts-paymentmod` Test service registry › node2 recreate with posts, paymentMod
- `integration/registry.spec.js#06-load-mail-on-the-fly-to-node1` Test service registry › load mail on-the-fly to node1
- `integration/registry.spec.js#07-destroy-mail-on-the-fly-to-node1` Test service registry › destroy mail on-the-fly to node1
- `integration/registry.spec.js#08-should-call-remotely` Test action visibilities › should call remotely
- `integration/registry.spec.js#09-should-call-locally` Test action visibilities › should call locally
- `integration/registry.spec.js#10-should-call-directly-inside-action` Test action visibilities › should call directly inside action

### `integration/retry.spec.js`

- `integration/retry.spec.js#01-should-retry-local-calls-3-times` Test Retry middleware › Test with local actions › should retry local calls 3 times
- `integration/retry.spec.js#02-should-retry-local-calls-3-times` Test Retry middleware › Test with remote actions › should retry local calls 3 times
- `integration/retry.spec.js#03-should-retry-local-calls-3-times` Test Retry middleware › Test with remote actions and no preferLocal › should retry local calls 3 times

### `integration/service-deps.spec.js`

- `integration/service-deps.spec.js#01-should-not-call-main-started` Test Service dependencies › should not call main started
- `integration/service-deps.spec.js#02-should-call-main-started-if-broker2-starts` Test Service dependencies › should call main started if broker2.starts
- `integration/service-deps.spec.js#03-fulfils-dependency-with-v-d` [each] Test Service dependencies › mutually exclusive dependencies › fulfils dependency with v%d
- `integration/service-deps.spec.js#04-does-not-fulfil-dependency-with-other-version` Test Service dependencies › mutually exclusive dependencies › does not fulfil dependency with other version

### `integration/service-mixins.spec.js`

- `integration/service-mixins.spec.js#01-should-call-every-merged-handler` Test Service mixins › should call every merged handler
- `integration/service-mixins.spec.js#02-should-call-every-created-handler` Test Service mixins › should call every created handler
- `integration/service-mixins.spec.js#03-should-call-every-start-handler` Test Service mixins › should call every start handler
- `integration/service-mixins.spec.js#04-should-merge-settings` Test Service mixins › should merge settings
- `integration/service-mixins.spec.js#05-should-merge-dependencies` Test Service mixins › should merge dependencies
- `integration/service-mixins.spec.js#06-should-merge-metadata` Test Service mixins › should merge metadata
- `integration/service-mixins.spec.js#07-should-call-beta-action` Test Service mixins › should call 'beta' action
- `integration/service-mixins.spec.js#08-should-call-delta-action` Test Service mixins › should call 'delta' action
- `integration/service-mixins.spec.js#09-should-call-gamma-action` Test Service mixins › should call 'gamma' action
- `integration/service-mixins.spec.js#10-should-call-alpha-action` Test Service mixins › should call 'alpha' action
- `integration/service-mixins.spec.js#11-should-call-tango-action` Test Service mixins › should call 'tango' action
- `integration/service-mixins.spec.js#12-should-call-charlie-action` Test Service mixins › should call 'charlie' action
- `integration/service-mixins.spec.js#13-should-call-echo-action` Test Service mixins › should call 'echo' action
- `integration/service-mixins.spec.js#14-should-call-zulu-action` Test Service mixins › should call 'zulu' action
- `integration/service-mixins.spec.js#15-should-call-sierra-action` Test Service mixins › should call 'sierra' action
- `integration/service-mixins.spec.js#16-should-call-victor-action` Test Service mixins › should call 'victor' action
- `integration/service-mixins.spec.js#17-should-not-call-foxtrot-action` Test Service mixins › should not call 'foxtrot' action
- `integration/service-mixins.spec.js#18-should-call-jupiter-method` Test Service mixins › should call 'jupiter' method
- `integration/service-mixins.spec.js#19-should-call-uranus-method` Test Service mixins › should call 'uranus' method
- `integration/service-mixins.spec.js#20-should-call-saturn-method` Test Service mixins › should call 'saturn' method
- `integration/service-mixins.spec.js#21-should-call-mars-method` Test Service mixins › should call 'mars' method
- `integration/service-mixins.spec.js#22-should-call-venus-method` Test Service mixins › should call 'venus' method
- `integration/service-mixins.spec.js#23-should-call-oxygen-event-handlers` Test Service mixins › should call 'oxygen' event handlers
- `integration/service-mixins.spec.js#24-should-call-carbon-event-handlers` Test Service mixins › should call 'carbon' event handlers
- `integration/service-mixins.spec.js#25-should-call-hydrogen-event-handlers` Test Service mixins › should call 'hydrogen' event handlers
- `integration/service-mixins.spec.js#26-should-call-nitrogen-event-handlers-without-group` Test Service mixins › should call 'nitrogen' event handlers without group
- `integration/service-mixins.spec.js#27-should-call-nitrogen-event-handlers-with-group` Test Service mixins › should call 'nitrogen' event handlers with group
- `integration/service-mixins.spec.js#28-should-call-nitrogen-event-handlers-with-wrong-group` Test Service mixins › should call 'nitrogen' event handlers with wrong group
- `integration/service-mixins.spec.js#29-calling-broker-stop` Test Service mixins › calling broker.stop
- `integration/service-mixins.spec.js#30-should-called-stop-handler` Test Service mixins › should called stop handler

### `integration/service.lifecycle.spec.js`

- `integration/service.lifecycle.spec.js#01-should-call-merged-handler` Test Service handlers › should call merged handler
- `integration/service.lifecycle.spec.js#02-should-call-created-handler` Test Service handlers › should call created handler
- `integration/service.lifecycle.spec.js#03-should-call-start-handler` Test Service handlers › should call start handler
- `integration/service.lifecycle.spec.js#04-should-call-event-handler` Test Service handlers › should call event handler
- `integration/service.lifecycle.spec.js#05-should-call-stop-handler` Test Service handlers › should call stop handler
- `integration/service.lifecycle.spec.js#06-load-service-dynamically` Test Service handlers after broker.start › load service dynamically
- `integration/service.lifecycle.spec.js#07-should-call-merged-created-started-handler` Test Service handlers after broker.start › should call merged, created & started handler
- `integration/service.lifecycle.spec.js#08-should-call-event-handler` Test Service handlers after broker.start › should call event handler
- `integration/service.lifecycle.spec.js#09-should-call-stop-handler` Test Service handlers after broker.start › should call stop handler
- `integration/service.lifecycle.spec.js#10-should-call-action` Test Service requesting during stopping › should call action
- `integration/service.lifecycle.spec.js#11-should-not-call-action-after-stopping` Test Service requesting during stopping › should not call action after stopping

### `integration/stream.spec.js`

- `integration/stream.spec.js#01-should-receive-stream-on-b2` Test to send stream › should receive stream on b2
- `integration/stream.spec.js#02-should-receive-stream-handle-error` Test to send stream › should receive stream & handle error
- `integration/stream.spec.js#03-should-receive-stream` Test to receive a stream as response › should receive stream
- `integration/stream.spec.js#04-should-receive-stream-handle-error` Test to receive a stream as response › should receive stream & handle error
- `integration/stream.spec.js#05-should-send-receive-stream` Test duplex streaming › should send & receive stream
- `integration/stream.spec.js#06-should-receive-stream-handle-error` Test duplex streaming › should receive stream & handle error
- `integration/stream.spec.js#07-should-receive-stream-in-objectmode-on-b2` Test to send stream in objectMode as ctx.param › should receive stream in objectMode on b2
- `integration/stream.spec.js#08-should-receive-stream-in-objectmode-handle-error` Test to send stream in objectMode as ctx.param › should receive stream in objectMode & handle error
- `integration/stream.spec.js#09-should-receive-stream-in-objectmode` Test to receive a stream in objectMode as response › should receive stream in objectMode
- `integration/stream.spec.js#10-should-receive-stream-in-objectmode-handle-error` Test to receive a stream in objectMode as response › should receive stream in objectMode & handle error
- `integration/stream.spec.js#11-should-send-receive-stream-in-objectmode` Test duplex streaming, result in objectMode › should send & receive stream in objectMode
- `integration/stream.spec.js#12-should-receive-stream-in-objectmode-handle-error` Test duplex streaming, result in objectMode › should receive stream in objectMode & handle error

### `integration/tracing.spec.js`

- `integration/tracing.spec.js#01-should-generate-action-spans` Test Tracing feature with actions › should generate action spans
- `integration/tracing.spec.js#02-should-generate-event-spans` Test Tracing feature with actions › should generate event spans

### `integration/validator.spec.js`

- `integration/validator.spec.js#01-shouldn-t-wrap-validation-if-action-can-t-contain-params-set` Test broker validator with actions › shouldn't wrap validation, if action can't contain params settings
- `integration/validator.spec.js#02-should-call-handler-if-params-are-correct` Test broker validator with actions › should call handler, if params are correct
- `integration/validator.spec.js#03-should-throw-validationerror-if-params-is-not-correct` Test broker validator with actions › should throw ValidationError, if params is not correct
