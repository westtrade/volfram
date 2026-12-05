module volfram

import os
import time

// ═══════════════════════════════════════════════════════════════════════════
// Порт `src/service-broker.js` из MoleculerJS v0.15.2 (1906 строк).
//
// ServiceBroker — центральный объект фреймворка: держит опции, жизненный цикл,
// вызовы действий, события, реестр, middleware, транзит и информацию об узле.
// Разбит на те же разделы, что и оригинал:
//
//   1. Конструктор и опции (`defaultOptions`, `defaultsDeep`).
//   2. Жизненный цикл: `start`/`stop`/`createService`/`registerLocalService`/
//      `destroyService`/`servicesChanged`/`_restartService`.
//   3. Вызовы: `call`/`mcall`/`multiCall`/`_call`/`callWithMiddlewares`/
//      `localCall`/`remoteCall`/`_localCall`/`_remoteCall`, `setNextRequestID`,
//      `createContext`, `getCachedResponse`, `_enqueue`.
//   4. События: `emit`/`broadcast`/`emitLocalServices`/`broadcastLocalServices`/
//      `sendToEventGroups`/`_emit`.
//   5. Реестр и транзит: `transitMessage`/`receiveEvent`/`receiveRequest`/
//      `receiveResponse`/`sendPing`/`sendPong`/`sendHeartbeat`/`discoverNode`/
//      `sendNodeInfo`/`onNodeConnected`/`onNodeDisconnected`/`processNodeInfo`.
//   6. Middleware: `use`/`getMiddleware`/`addLocalService`/`createService`.
//   7. `waitForServices`/`waitForServicesReady`/`findNextActionEndpoint`/
//      `getActionEndpoints`.
//   8. Информация: `getLocalService`/`getLocalServiceList`/`getServices`/
//      `getNodeInfo`/`getHealthStatus`/`getLogger`/`getLogLevel`/`setLogLevel`/
//      `fatal`/`info`/`warn`/`error`/`debug`/`trace`.
//
// Отличия от оригинала, неизбежные в V:
//
//   * Промисов нет. `start`/`stop`/`call`/`emit`/`broadcast`/`wait_for_services`
//     синхронны и возвращают `!T`; ожидание таймеров заменено на явный
//     `poll(now_ms i64)` и циклы с `time.sleep` (как в `middlewares_timeout.v`).
//     `Promise.all` → последовательный обход с накоплением ошибки.
//   * `this.broker` в `service.v` заменён адаптером `BrokerServiceAdapter`:
//     интерфейс `ServiceBrokerAPI` требует метод `node_id()`, а в V поле и метод
//     с одним именем невозможны — поэтому поле брокера называется `node_id`,
//     а интерфейс реализует адаптер.
//   * `service.v` передаёт сервис в `add_local_service`: роли JS-`this` (сервис,
//     который сейчас создаётся) соответствует поле `building_service`.
//   * `Registry` (`src/registry/registry.js`) в проекте ещё не портирован,
//     поэтому в этом файле объявлен `BrokerRegistry` с нужным брокеру срезом
//     API (`registerLocalService`, `registerActions`, `registerEvents`,
//     `getActionEndpoints`, `getNodeList`, …).
//     TODO(port): заменить на `Registry` из `registry.v`.
//   * `Transit`/`Transporter`/`Cacher`/`Metrics`/`Tracer`/`Discoverer` —
//     швы-интерфейсы (`TransitAPI`, `TransporterAPI`, `CacherAPI`, `MetricsAPI`,
//     `DiscovererAPI`) с `TODO(port)`; по умолчанию они не подключены.
//   * `process.exit(1)` в `fatal` не вызывается (иначе тест убил бы процесс):
//     сообщение пишется в `fatals` и логгер, а `fatal_called` выставляется в
//     `true`.
//   * `loadServices`/`loadService` (`require` + `glob`) не переносятся: в V нет
//     динамической загрузки модулей.
//   * `repl()`, `getConstructorName`, `normalizeSchemaConstructor`,
//     `Promise`-полифилл и `registerMoleculerMetrics` не переносятся.
//   * `multiCall`/`localCall`/`remoteCall`/`setNextRequestID`/`callWithMiddlewares`/
//     `sendToEventGroups`/`transitMessage` — это API MoleculerJS 0.14, которого
//     в 0.15.2 уже нет; методы сохранены ради совместимости и делегируют
//     актуальным (`mcall`/`call`/…).
//   * Ошибки: JS бросает исключения, V возвращает `IError(...)`. Обработчик
//     `options.errorHandler` в V возвращает `IError`, который брокер
//     пробрасывает дальше (в JS обработчик сам решает, что бросить).
//
// TODO(port): `loadServices`, `loadService`, `repl`, `getConstructorName`,
// `normalizeSchemaConstructor`, `registerMoleculerMetrics`, `callMiddlewareHookSync`
// (синхронные хуки middleware), `_getLocalActionEndpoint` для удалённых узлов,
// `transit`/`transporter`/`cacher`/`metrics`/`tracer` — после портирования
// соответствующих файлов.
// ═══════════════════════════════════════════════════════════════════════════

// ── Версии (JS `ServiceBroker.MOLECULER_VERSION` / `PROTOCOL_VERSION`) ──────

// broker_moleculer_version — версия MoleculerJS, с которой снят порт.
pub const broker_moleculer_version = '0.15.2'

// broker_protocol_version — версия протокола передачи (`PROTOCOL_VERSION`).
pub const broker_protocol_version = '5'

// broker_internal_middlewares — порядок встроенных middleware (`INTERNAL_MIDDLEWARES`).
pub const broker_internal_middlewares = ['ActionHook', 'Validator', 'Bulkhead', 'Cacher',
	'ContextTracker', 'CircuitBreaker', 'Timeout', 'Retry', 'Fallback', 'ErrorHandler',
	'Tracing', 'Metrics', 'Debounce', 'Throttle']

// ── Опции брокера (`defaultOptions`) ───────────────────────────────────────

// RetryPolicyOptions — политика повторов (JS `retryPolicy`).
pub struct RetryPolicyOptions {
pub mut:
	enabled   bool
	retries   int
	delay     i64
	max_delay i64
	factor    f64
	check     ?RetryCheckHook
}

// TrackingOptions — настройки контекст-трекера (JS `tracking`).
pub struct TrackingOptions {
pub mut:
	enabled          bool
	shutdown_timeout i64
}

// RegistryOptions — настройки реестра (JS `registry`).
pub struct RegistryOptions {
pub mut:
	strategy     string
	prefer_local bool
	stop_delay   i64
	discoverer   string
	// strategy_options — дополнительные опции стратегии (JS передаёт их как есть).
	strategy_options map[string]Dyn
}

// CircuitBreakerOptions — настройки предохранителя (JS `circuitBreaker`).
pub struct BrokerCircuitBreakerOptions {
pub mut:
	enabled           bool
	threshold         f64
	window_time       i64
	min_request_count int
	half_open_time    i64
	check             ?CircuitBreakerCheckFn
}

// BulkheadOptions — настройки «переборки» (JS `bulkhead`).
pub struct BrokerBulkheadOptions {
pub mut:
	enabled        bool
	concurrency    int
	max_queue_size int
}

// BrokerTransitOptions — настройки транзита (JS `transit`).
//
// Имя отличается от `TransitOptions`, чтобы не столкнуться с портом `transit.js`.
pub struct BrokerTransitOptions {
pub mut:
	max_queue_size              int
	max_chunk_size              int
	disable_reconnect           bool
	disable_version_check       bool
	service_changed_debounce_time i64
}

// BrokerMetricsOptions — настройки метрик (JS `metrics`).
pub struct BrokerMetricsOptions {
pub mut:
	enabled  bool
	reporter Dyn
}

// BrokerTracingOptions — настройки трейсинга (JS `tracing`).
pub struct BrokerTracingOptions {
pub mut:
	enabled     bool
	exporter    Dyn
	events      bool
	stack_trace bool
}

// BrokerErrorHandlerFn — пользовательский обработчик ошибок вызовов
// (JS `options.errorHandler(err, info)`). Возвращает ошибку, которую брокер
// пробросит дальше.
pub type BrokerErrorHandlerFn = fn (err IError, info map[string]Dyn) IError

// UidGeneratorFn — генератор идентификаторов (JS `options.uidGenerator`).
pub type UidGeneratorFn = fn (broker Dyn) string

// BrokerOptions — объединённые опции брокера (`defaultsDeep(options, defaultOptions)`).
pub struct BrokerOptions {
pub mut:
	namespace          string
	node_id            string
	// instance_id — идентификатор запуска; пустая строка означает «сгенерировать»
	// (в JS `this.instanceID = opts.instanceID || generateToken()`,
	// `references/moleculer/src/service-broker.js:290`).
	instance_id        string
	logger             Dyn
	log_level          string
	transporter        Dyn
	error_regenerator  Dyn
	request_timeout    i64
	retry_policy       RetryPolicyOptions
	context_params_cloning bool
	max_call_level     int
	heartbeat_interval i64
	heartbeat_timeout  i64
	tracking           TrackingOptions
	disable_balancer   bool
	registry           RegistryOptions
	circuit_breaker    BrokerCircuitBreakerOptions
	bulkhead           BrokerBulkheadOptions
	transit            BrokerTransitOptions
	uid_generator      ?UidGeneratorFn
	error_handler      ?BrokerErrorHandlerFn
	cacher             Dyn
	serializer         Dyn
	validator          Dyn
	metrics            BrokerMetricsOptions
	tracing            BrokerTracingOptions
	internal_services  bool
	internal_middlewares bool
	dependency_interval i64
	dependency_timeout  i64
	hot_reload          bool
	middlewares         []Middleware
	metadata            map[string]Dyn
	skip_process_event_registration bool
	// max_safe_object_size — 0 означает «без ограничения» (в JS `null`).
	max_safe_object_size i64
	// created/started/stopped — хуки жизненного цикла из опций.
	created ?LifecycleHook
	started ?LifecycleHook
	stopped ?LifecycleHook
}

// default_retry_policy — `defaultOptions.retryPolicy`.
pub fn default_retry_policy() RetryPolicyOptions {
	return RetryPolicyOptions{
		enabled:   false
		retries:   5
		delay:     100
		max_delay: 1000
		factor:    2.0
		check:     none
	}
}

// default_registry_options — `defaultOptions.registry`.
pub fn default_registry_options() RegistryOptions {
	return RegistryOptions{
		strategy:         'RoundRobin'
		prefer_local:     true
		stop_delay:       100
		discoverer:       'Local'
		strategy_options: map[string]Dyn{}
	}
}

// default_circuit_breaker_options — `defaultOptions.circuitBreaker`.
pub fn default_circuit_breaker_options() BrokerCircuitBreakerOptions {
	return BrokerCircuitBreakerOptions{
		enabled:           false
		threshold:         0.5
		window_time:       60
		min_request_count: 20
		half_open_time:    10000
		check:             none
	}
}

// default_bulkhead_options — `defaultOptions.bulkhead`.
pub fn default_bulkhead_options() BrokerBulkheadOptions {
	return BrokerBulkheadOptions{
		enabled:        false
		concurrency:    10
		max_queue_size: 100
	}
}

// default_broker_transit_options — `defaultOptions.transit`.
pub fn default_broker_transit_options() BrokerTransitOptions {
	return BrokerTransitOptions{
		max_queue_size:                50000
		max_chunk_size:                262144
		disable_reconnect:             false
		disable_version_check:         false
		service_changed_debounce_time: 1000
	}
}

// default_broker_options — полный аналог `defaultOptions` из `service-broker.js`.
pub fn default_broker_options() BrokerOptions {
	return BrokerOptions{
		namespace:         ''
		node_id:           ''
		logger:            Dyn(true)
		log_level:         ''
		transporter:       Dyn(0)
		error_regenerator: Dyn(0)
		request_timeout:   0
		retry_policy:      default_retry_policy()
		context_params_cloning: false
		max_call_level:    0
		heartbeat_interval: 10
		heartbeat_timeout:  30
		tracking: TrackingOptions{
			enabled:          false
			shutdown_timeout: 5000
		}
		disable_balancer:  false
		registry:          default_registry_options()
		circuit_breaker:   default_circuit_breaker_options()
		bulkhead:          default_bulkhead_options()
		transit:           default_broker_transit_options()
		uid_generator:     none
		error_handler:     none
		cacher:            Dyn(0)
		serializer:        Dyn(0)
		validator:         Dyn(true)
		metrics: BrokerMetricsOptions{
			enabled:  false
			reporter: Dyn(0)
		}
		tracing: BrokerTracingOptions{
			enabled:     false
			exporter:    Dyn(0)
			events:      false
			stack_trace: false
		}
		internal_services:    true
		internal_middlewares: true
		dependency_interval:  1000
		dependency_timeout:   0
		hot_reload:           false
		middlewares:          []Middleware{}
		metadata:             map[string]Dyn{}
		skip_process_event_registration: false
		max_safe_object_size: 0
		created:              none
		started:              none
		stopped:              none
	}
}

// ── Чтение опций из `map[string]Dyn` (аналог `_.defaultsDeep`) ─────────────

// opt_lookup — ищет первый существующий ключ (поддерживаются snake_case и camelCase).
fn opt_lookup(m map[string]Dyn, keys []string) ?Dyn {
	for k in keys {
		if k in m {
			return m[k]
		}
	}
	return none
}

// opt_string — строковое значение опции.
fn opt_string(m map[string]Dyn, keys []string) ?string {
	v := opt_lookup(m, keys) or { return none }
	if v is string {
		return v
	}
	return none
}

// opt_bool — булево значение опции.
fn opt_bool(m map[string]Dyn, keys []string) ?bool {
	v := opt_lookup(m, keys) or { return none }
	if v is bool {
		return v
	}
	return none
}

// opt_i64 — целочисленное значение опции.
fn opt_i64(m map[string]Dyn, keys []string) ?i64 {
	v := opt_lookup(m, keys) or { return none }
	if v is int {
		return i64(v)
	}
	if v is i64 {
		return v
	}
	if v is f64 {
		return i64(v)
	}
	return none
}

// opt_f64 — значение с плавающей точкой.
fn opt_f64(m map[string]Dyn, keys []string) ?f64 {
	v := opt_lookup(m, keys) or { return none }
	if v is f64 {
		return v
	}
	if v is int {
		return f64(v)
	}
	if v is i64 {
		return f64(v)
	}
	return none
}

// opt_map — вложенная карта опций.
fn opt_map(m map[string]Dyn, keys []string) ?map[string]Dyn {
	v := opt_lookup(m, keys) or { return none }
	if v is map[string]Dyn {
		return v
	}
	return none
}

// opt_strings — массив строк.
fn opt_strings(m map[string]Dyn, keys []string) ?[]string {
	v := opt_lookup(m, keys) or { return none }
	if v is []string {
		return v
	}
	return none
}

// broker_options_from_map — `defaultsDeep(options, defaultOptions)`:
// значения из `opts` перекрывают значения по умолчанию.
pub fn broker_options_from_map(opts map[string]Dyn) BrokerOptions {
	mut o := default_broker_options()
	if v := opt_string(opts, ['namespace']) {
		o.namespace = v
	}
	if v := opt_string(opts, ['nodeID', 'node_id']) {
		o.node_id = v
	}
	if v := opt_string(opts, ['instanceID', 'instance_id']) {
		o.instance_id = v
	}
	if v := opt_lookup(opts, ['logger']) {
		o.logger = v
	}
	if v := opt_string(opts, ['logLevel', 'log_level']) {
		o.log_level = v
	}
	if v := opt_lookup(opts, ['transporter']) {
		o.transporter = v
	}
	if v := opt_i64(opts, ['requestTimeout', 'request_timeout']) {
		o.request_timeout = v
	}
	if v := opt_i64(opts, ['maxCallLevel', 'max_call_level']) {
		o.max_call_level = int(v)
	}
	if v := opt_i64(opts, ['heartbeatInterval', 'heartbeat_interval']) {
		o.heartbeat_interval = v
	}
	if v := opt_i64(opts, ['heartbeatTimeout', 'heartbeat_timeout']) {
		o.heartbeat_timeout = v
	}
	if v := opt_bool(opts, ['contextParamsCloning', 'context_params_cloning']) {
		o.context_params_cloning = v
	}
	if v := opt_bool(opts, ['disableBalancer', 'disable_balancer']) {
		o.disable_balancer = v
	}
	if v := opt_bool(opts, ['internalServices', 'internal_services']) {
		o.internal_services = v
	}
	if v := opt_bool(opts, ['internalMiddlewares', 'internal_middlewares']) {
		o.internal_middlewares = v
	}
	if v := opt_bool(opts, ['hotReload', 'hot_reload']) {
		o.hot_reload = v
	}
	if v := opt_i64(opts, ['dependencyInterval', 'dependency_interval']) {
		o.dependency_interval = v
	}
	if v := opt_i64(opts, ['dependencyTimeout', 'dependency_timeout']) {
		o.dependency_timeout = v
	}
	if v := opt_i64(opts, ['maxSafeObjectSize', 'max_safe_object_size']) {
		o.max_safe_object_size = v
	}
	if v := opt_bool(opts, ['skipProcessEventRegistration', 'skip_process_event_registration']) {
		o.skip_process_event_registration = v
	}
	if v := opt_map(opts, ['metadata']) {
		o.metadata = v.clone()
	}
	if v := opt_map(opts, ['registry']) {
		if s := opt_string(v, ['strategy']) {
			o.registry.strategy = s
		}
		if s := opt_bool(v, ['preferLocal', 'prefer_local']) {
			o.registry.prefer_local = s
		}
		if s := opt_i64(v, ['stopDelay', 'stop_delay']) {
			o.registry.stop_delay = s
		}
		if s := opt_string(v, ['discoverer']) {
			o.registry.discoverer = s
		}
	}
	if v := opt_map(opts, ['retryPolicy', 'retry_policy']) {
		if s := opt_bool(v, ['enabled']) {
			o.retry_policy.enabled = s
		}
		if s := opt_i64(v, ['retries']) {
			o.retry_policy.retries = int(s)
		}
		if s := opt_i64(v, ['delay']) {
			o.retry_policy.delay = s
		}
		if s := opt_i64(v, ['maxDelay', 'max_delay']) {
			o.retry_policy.max_delay = s
		}
		if s := opt_f64(v, ['factor']) {
			o.retry_policy.factor = s
		}
	}
	if v := opt_map(opts, ['circuitBreaker', 'circuit_breaker']) {
		if s := opt_bool(v, ['enabled']) {
			o.circuit_breaker.enabled = s
		}
		if s := opt_f64(v, ['threshold']) {
			o.circuit_breaker.threshold = s
		}
		if s := opt_i64(v, ['windowTime', 'window_time']) {
			o.circuit_breaker.window_time = s
		}
		if s := opt_i64(v, ['minRequestCount', 'min_request_count']) {
			o.circuit_breaker.min_request_count = int(s)
		}
		if s := opt_i64(v, ['halfOpenTime', 'half_open_time']) {
			o.circuit_breaker.half_open_time = s
		}
	}
	if v := opt_map(opts, ['bulkhead']) {
		if s := opt_bool(v, ['enabled']) {
			o.bulkhead.enabled = s
		}
		if s := opt_i64(v, ['concurrency']) {
			o.bulkhead.concurrency = int(s)
		}
		if s := opt_i64(v, ['maxQueueSize', 'max_queue_size']) {
			o.bulkhead.max_queue_size = int(s)
		}
	}
	if v := opt_map(opts, ['tracking']) {
		if s := opt_bool(v, ['enabled']) {
			o.tracking.enabled = s
		}
		if s := opt_i64(v, ['shutdownTimeout', 'shutdown_timeout']) {
			o.tracking.shutdown_timeout = s
		}
	}
	if v := opt_map(opts, ['transit']) {
		if s := opt_i64(v, ['maxQueueSize', 'max_queue_size']) {
			o.transit.max_queue_size = int(s)
		}
		if s := opt_i64(v, ['maxChunkSize', 'max_chunk_size']) {
			o.transit.max_chunk_size = int(s)
		}
		if s := opt_bool(v, ['disableReconnect', 'disable_reconnect']) {
			o.transit.disable_reconnect = s
		}
		if s := opt_bool(v, ['disableVersionCheck', 'disable_version_check']) {
			o.transit.disable_version_check = s
		}
		if s := opt_i64(v, ['serviceChangedDebounceTime', 'service_changed_debounce_time']) {
			o.transit.service_changed_debounce_time = s
		}
	}
	if v := opt_map(opts, ['metrics']) {
		if s := opt_bool(v, ['enabled']) {
			o.metrics.enabled = s
		}
	}
	if v := opt_map(opts, ['tracing']) {
		if s := opt_bool(v, ['enabled']) {
			o.tracing.enabled = s
		}
		if s := opt_bool(v, ['events']) {
			o.tracing.events = s
		}
		if s := opt_bool(v, ['stackTrace', 'stack_trace']) {
			o.tracing.stack_trace = s
		}
	}
	return o
}

// ── Швы (TODO(port)) ───────────────────────────────────────────────────────

// TransitAPI — шов транзита (порт `src/transit.js`).
//
// TODO(port): заменить на `Transit` из `transit.v`, когда он появится.
pub interface TransitAPI {
	is_connected() bool
	has_built_in_balancer() bool
mut:
	connect() !
	disconnect() !
	ready() !
	poll(now_ms i64)
	send(cmd string, packet map[string]Dyn) !
	request(node_id string, packet map[string]Dyn, timeout i64) !map[string]Dyn
	// send_event — публикация события (`transit.sendEvent(ctx)`).
	// В 0.15.2 `broker.emit`/`broadcast` зовут ЕГО на каждый удалённый
	// эндпоинт (`src/service-broker.js:1494-1526`), а не собирают пакет сами.
	send_event(mut ctx Context) !
	// send_node_info — рассылка INFO (обнаружителю нужно
	// `transit.sendNodeInfo(info, nodeID)`).
	send_node_info(info map[string]Dyn, node_id string) !
	// discover_node — запрос конкретного узла (`transit.discoverNode`).
	discover_node(node_id string) !
	// discover_nodes — запрос всех узлов (`transit.discoverNodes`).
	discover_nodes() !
	// set_discoverer_hooks — подключить обнаружитель реестра (в JS транзит
	// берёт его из `broker.registry.discoverer` в конструкторе).
	set_discoverer_hooks(hooks TransitDiscovererHooks)
}

// TransporterAPI — шов транспорта (порт `src/transporters/base.js`).
//
// TODO(port): заменить на `Transporter` из `transporters_base.v`.
pub interface TransporterAPI {
	name() string
mut:
	connect() !
	disconnect() !
	send(cmd string, packet map[string]Dyn) !
}

// TransporterRegistryHooks — необязательный шов транспорта с реестром.
//
// В JS TCP-транспорт в `init` берёт `this.nodes = this.registry.nodes` —
// ОДИН каталог узлов на транспорт и реестр, поэтому gossip сам регистрирует
// удалённые сервисы. В V каталоги разные, и транспорт, который умеет их
// связать, реализует этот интерфейс. Остальные транспорты его не реализуют —
// для них gossip-обмена узлами и нет.
pub interface TransporterRegistryHooks {
mut:
	wire_registry_hooks(registry &BrokerRegistry)
}

// CacherAPI — шов кэшера (порт `src/cachers/base.js`).
//
// TODO(port): заменить на `Cacher`/`CacherOps` из `cachers_base.v`.
pub interface CacherAPI {
	is_enabled() bool
mut:
	get(key string) !AnyValue
	set(key string, data Dyn, ttl i64) !
	del(keys []string) !
	clean(matches []string) !
	close() !
}

// MetricsAPI — шов метрик (порт `MetricRegistry`).
//
// TODO(port): заменить на `MetricRegistryAPI` из `metrics_commons.v`.
pub interface MetricsAPI {
	is_enabled() bool
mut:
	set(name string, value Dyn, labels map[string]Dyn)
}

// DiscovererAPI — шов механизма обнаружения узлов (порт `src/registry/discoverers`).
//
// TODO(port): заменить на `DiscovererBase`/`LocalDiscoverer`.
pub interface DiscovererAPI {
	has_transit() bool
mut:
	init(registry Dyn)
	stop()
	discover_node(node_id string) !
	discover_all_nodes() !
	send_local_node_info(node_id string) !
	send_heartbeat() !
	heartbeat_received(node_id string, payload map[string]Dyn) !
	beat() !
	local_node_disconnected() !
}

// ── Локальная шина `$`-событий (`localBus`) ────────────────────────────────

// LocalBus — минимальная замена `EventEmitter2` для внутренних `$`-событий
// (`$broker.started`, `$node.connected`, `$services.changed`, …).
//
// В JS это `EventEmitter2` с wildcard; здесь поддержаны точные имена и
// wildcard `*` (все события).
pub struct LocalBus {
pub mut:
	// handlers — имя события → обработчики.
	handlers map[string][]ActionHandler
	// listener_ids — параллельный handlers список токенов для точечной отписки.
	listener_ids map[string][]int
	next_listener_id int
	// max_listeners — предел подписчиков на событие (0 — без предела).
	max_listeners int
	// warnings — предупреждения шины.
	warnings []string
}

// new_local_bus — пустая шина.
pub fn new_local_bus() &LocalBus {
	return &LocalBus{
		handlers:      map[string][]ActionHandler{}
		listener_ids:  map[string][]int{}
		max_listeners: 100
	}
}

// on — подписка на событие.
pub fn (mut lb LocalBus) on(event string, handler ActionHandler) {
	lb.on_id(event, handler)
}

// on_id — подписка с индивидуальным токеном отмены.
pub fn (mut lb LocalBus) on_id(event string, handler ActionHandler) int {
	mut list := lb.handlers[event] or { []ActionHandler{} }
	if lb.max_listeners > 0 && list.len >= lb.max_listeners {
		lb.warnings << 'Max listeners (${lb.max_listeners}) reached for event ${event}'
	}
	list << handler
	lb.handlers[event] = list
	lb.next_listener_id++
	id := lb.next_listener_id
	mut ids := lb.listener_ids[event] or { []int{} }
	ids << id
	lb.listener_ids[event] = ids
	return id
}

// off_id — удалить только указанную подписку.
pub fn (mut lb LocalBus) off_id(event string, id int) {
	mut ids := lb.listener_ids[event] or { return }
	mut list := lb.handlers[event] or { return }
	for i, token in ids {
		if token == id {
			ids.delete(i)
			list.delete(i)
			break
		}
	}
	if list.len == 0 {
		lb.handlers.delete(event)
		lb.listener_ids.delete(event)
	} else {
		lb.handlers[event] = list
		lb.listener_ids[event] = ids
	}
}

// off — снять всех подписчиков события.
pub fn (mut lb LocalBus) off(event string) {
	lb.handlers.delete(event)
	lb.listener_ids.delete(event)
}

// remove_all_listeners — очистить шину.
pub fn (mut lb LocalBus) remove_all_listeners() {
	lb.handlers.clear()
	lb.listener_ids.clear()
}

// count — число подписчиков события.
pub fn (lb &LocalBus) count(event string) int {
	if list := lb.handlers[event] {
		return list.len
	}
	return 0
}

// emit — синхронный вызов подписчиков события.
//
// Ошибка подписчика не прерывает остальных: она складывается в `warnings`
// (в JS `EventEmitter2` пробрасывает исключение наверх — здесь мягче, чтобы
// падение внутреннего обработчика не ломало брокер).
pub fn (mut lb LocalBus) emit(event string, payload Dyn) []AnyValue {
	mut results := []AnyValue{}
	mut handlers := []ActionHandler{}
	if list := lb.handlers[event] {
		handlers << list
	}
	if event != '*' {
		if list := lb.handlers['*'] {
			handlers << list
		}
	}
	for h in handlers {
		mut ctx := new_context(none, none)
		ctx.event_name = event
		ctx.event_type = 'emit'
		ctx.params = payload
		res := h(&ctx) or {
			lb.warnings << 'Error in local bus handler for "${event}": ${err.msg()}'
			continue
		}
		results << res
	}
	return results
}

// ── Входящие сообщения (`_enqueue` / `poll`) ───────────────────────────────

// IncomingMessage — сообщение, поставленное в очередь брокера.
//
// В JS очередь неявная (промисы транспорта); в V она явная: транспорт кладёт
// сообщение через `_enqueue`, а `poll` возвращает всё, что накопилось.
pub struct IncomingMessage {
pub mut:
	// kind — тип сообщения: 'event', 'request', 'response', 'ping', 'pong',
	// 'heartbeat', 'discover', 'disconnect', 'info'.
	kind string
	// sender — идентификатор узла-отправителя.
	sender string
	// ctx — контекст события/запроса (для 'event' и 'request').
	ctx &Context = unsafe { nil }
	// payload — исходное сообщение (сериализованная форма).
	payload map[string]Dyn
	// at — время постановки в очередь (unix ms).
	at i64
}

// ── Опции вызова/события уровня брокера ────────────────────────────────────

// BrokerCallOptions — расширение `CallingOptions` на уровне брокера.
//
// В JS часть опций (`nodeID`, `ctx`, `stream`) читается самим брокером, а не
// контекстом; здесь они вынесены в отдельную структуру, потому что
// `CallingOptions` принадлежит `context.v` и не должна меняться.
pub struct BrokerCallOptions {
pub mut:
	// options — базовые опции контекста (`timeout`, `retries`, `meta`, …).
	options CallingOptions
	// node_id — вызвать конкретный узел (JS `opts.nodeID`).
	node_id string
	// ctx — переиспользовать существующий контекст (JS `opts.ctx`).
	ctx ?&Context
	// settled — `mcall` не падает на первой ошибке (JS `Promise.allSettled`).
	settled bool
}

// BrokerEmitOptions — расширение `EmitOptions` на уровне брокера.
pub struct BrokerEmitOptions {
pub mut:
	// groups — группы событий (JS `opts.groups`).
	groups []string
	// meta — метаданные контекста.
	meta map[string]Dyn
	// headers — заголовки контекста.
	headers map[string]Dyn
	// parent_ctx — родительский контекст.
	parent_ctx ?&Context
	// tracing — флаг трейсинга.
	tracing ?bool
	// throw_error — пробросить ошибку обработчика (JS `opts.throwError`).
	throw_error bool
	// need_ack — запросить подтверждение (JS `opts.needAck`).
	need_ack bool
}

// WaitForServicesStatus — доступность одного имени сервиса.
pub struct WaitForServicesStatus {
pub mut:
	name      string
	available bool
}

// WaitForServicesResult — результат `waitForServices`.
pub struct WaitForServicesResult {
pub mut:
	services []string
	statuses []WaitForServicesStatus
}

// ── waitForServices: группы имён (мультиверсия) ────────────────────────────

// WaitForServicesGroup — одна группа имён: готова, если доступно ЛЮБОЕ имя.
// Одиночное имя — группа из одного элемента; массив версий — группа из
// нескольких (`{name, version: [1, 2]}`).
pub struct WaitForServicesGroup {
pub mut:
	names []string
}

// wait_for_services_names — привести элемент `waitForServices` к группе имён.
//
// Эталон (`references/moleculer/src/service-broker.js:1072-1092`):
// `Array.isArray(service) ? service : [service]`, затем `uniq(compact(map))`,
// где plain-объект с `name` даёт `getVersionedFullName(name, version)`
// (массив версий → массив имён), строка — саму себя, а всё прочее
// (объект без `name`, число, `null`) выбрасывается. `compact` выкидывает
// `undefined`, но НЕ пустые строки — поэтому имя `""` остаётся.
fn wait_for_services_names(v Dyn) []string {
	if v is string {
		return [v]
	}
	if v is map[string]Dyn {
		// Внутри смарткаста `v` уже карта, поэтому `as_map(v)` дал бы
		// `as_map(map)` — ошибку cgen. Ключи читаем напрямую.
		name := as_string(v['name'] or { Dyn('') })
		if name == '' {
			return []string{}
		}
		raw := v['version'] or { Dyn(Undef{}) }
		if raw is []Dyn {
			mut out := []string{}
			for ver in raw {
				out << get_versioned_full_name(name, service_version_key(ver))
			}
			return out
		}
		return [get_versioned_full_name(name, service_version_key(raw))]
	}
	return []string{}
}

// wait_for_services_groups — собрать группы из входного значения.
//
// Принимает одиночный элемент или массив (как эталон), прогоняет через
// `uniq` по всей карте (глобальный порядок первых вхождений, как
// `utils.uniq` = `[...new Set(arr)]`).
fn wait_for_services_groups(service Dyn) []WaitForServicesGroup {
	mut items := []Dyn{}
	if service is []Dyn {
		items = service.clone()
	} else {
		items << service
	}
	mut seen := map[string]bool{}
	mut groups := []WaitForServicesGroup{}
	for item in items {
		names := wait_for_services_names(item)
		if names.len == 0 {
			continue
		}
		mut group := WaitForServicesGroup{}
		for n in names {
			if n in seen {
				continue
			}
			seen[n] = true
			group.names << n
		}
		if group.names.len == 0 {
			continue
		}
		groups << group
	}
	return groups
}

// ── Опции брокера в виде карты (для `$node.options` и метрик) ──────────────

// broker_options_to_map — сериализуемая форма опций (JS `this.options`).
pub fn broker_options_to_map(o BrokerOptions) map[string]Dyn {
	mut m := map[string]Dyn{}
	m['namespace'] = Dyn(o.namespace)
	m['nodeID'] = Dyn(o.node_id)
	m['logLevel'] = Dyn(o.log_level)
	m['requestTimeout'] = Dyn(o.request_timeout)
	m['maxCallLevel'] = Dyn(o.max_call_level)
	m['heartbeatInterval'] = Dyn(o.heartbeat_interval)
	m['heartbeatTimeout'] = Dyn(o.heartbeat_timeout)
	m['contextParamsCloning'] = Dyn(o.context_params_cloning)
	m['disableBalancer'] = Dyn(o.disable_balancer)
	m['internalServices'] = Dyn(o.internal_services)
	m['internalMiddlewares'] = Dyn(o.internal_middlewares)
	m['dependencyInterval'] = Dyn(o.dependency_interval)
	m['dependencyTimeout'] = Dyn(o.dependency_timeout)
	m['hotReload'] = Dyn(o.hot_reload)
	m['maxSafeObjectSize'] = Dyn(o.max_safe_object_size)
	m['tracking'] = Dyn({
		'enabled':          Dyn(o.tracking.enabled)
		'shutdownTimeout':  Dyn(o.tracking.shutdown_timeout)
	})
	m['registry'] = Dyn({
		'strategy':    Dyn(o.registry.strategy)
		'preferLocal': Dyn(o.registry.prefer_local)
		'stopDelay':   Dyn(o.registry.stop_delay)
		'discoverer':  Dyn(o.registry.discoverer)
	})
	m['retryPolicy'] = Dyn({
		'enabled':  Dyn(o.retry_policy.enabled)
		'retries':  Dyn(o.retry_policy.retries)
		'delay':    Dyn(o.retry_policy.delay)
		'maxDelay': Dyn(o.retry_policy.max_delay)
		'factor':   Dyn(o.retry_policy.factor)
	})
	m['circuitBreaker'] = Dyn({
		'enabled':         Dyn(o.circuit_breaker.enabled)
		'threshold':       Dyn(o.circuit_breaker.threshold)
		'windowTime':      Dyn(o.circuit_breaker.window_time)
		'minRequestCount': Dyn(o.circuit_breaker.min_request_count)
		'halfOpenTime':    Dyn(o.circuit_breaker.half_open_time)
	})
	m['bulkhead'] = Dyn({
		'enabled':      Dyn(o.bulkhead.enabled)
		'concurrency':  Dyn(o.bulkhead.concurrency)
		'maxQueueSize': Dyn(o.bulkhead.max_queue_size)
	})
	m['transit'] = Dyn({
		'maxQueueSize':              Dyn(o.transit.max_queue_size)
		'maxChunkSize':              Dyn(o.transit.max_chunk_size)
		'disableReconnect':          Dyn(o.transit.disable_reconnect)
		'disableVersionCheck':       Dyn(o.transit.disable_version_check)
		'serviceChangedDebounceTime': Dyn(o.transit.service_changed_debounce_time)
	})
	m['metrics'] = Dyn({
		'enabled': Dyn(o.metrics.enabled)
	})
	m['tracing'] = Dyn({
		'enabled': Dyn(o.tracing.enabled)
	})
	m['metadata'] = Dyn(o.metadata.clone())
	return m
}

// ── Реестр брокера (порт `src/registry/registry.js`) ───────────────────────

// BrokerRegistry — срез `Registry`, нужный брокеру.
//
// TODO(port): заменить на `Registry` из `registry.v`, когда он появится;
// методы намеренно повторяют имена оригинала.
@[heap]
pub struct BrokerRegistry {
pub mut:
	// broker — владелец.
	broker &ServiceBroker = unsafe { nil }
	// local_node — локальный узел (`nodes.localNode`).
	local_node &Node = unsafe { nil }
	// nodes — все известные узлы (id → узел).
	nodes map[string]&Node
	// services — сервисы по `fullName` (JS `services`).
	services map[string][]&ServiceItem
	// actions — каталог действий.
	actions &ActionCatalog = unsafe { nil }
	// events — каталог событий.
	events &EventCatalog = unsafe { nil }
	// discoverer — механизм обнаружения узлов (по умолчанию не подключён).
	discoverer ?DiscovererAPI
	// discoverer_ref — конкретный обнаружитель (нужен для хуков транзита,
	// которых нет в интерфейсе `DiscovererAPI`).
	discoverer_ref DiscovererRef
	// strategy — стратегия балансировки по умолчанию.
	strategy EndpointStrategy
	// local_node_info_invalidated — информацию об узле нужно перегенерировать
	// (JS: `localNodeInfoInvalidated`; значение `"seq"` означает «изменились
	// сервисы» и требует увеличить `seq` при перегенерации).
	local_node_info_invalidated bool
	// local_node_info_seq — инвалидация из-за изменения сервисов
	// (JS: `localNodeInfoInvalidated == "seq"`).
	local_node_info_seq bool
	// warnings — предупреждения реестра.
	warnings []string
}

// registry_strategy_from_name — имя стратегии из опций → `EndpointStrategy`.
pub fn registry_strategy_from_name(name string) EndpointStrategy {
	lower := name.to_lower()
	if lower == 'random' {
		return .random
	}
	if lower == 'first' || lower == 'firstavailable' {
		return .first
	}
	return .round_robin
}

// new_broker_registry — конструктор реестра (`new Registry(broker)`).
pub fn new_broker_registry(broker &ServiceBroker) &BrokerRegistry {
	mut r := &BrokerRegistry{
		broker:                   broker
		nodes:                    map[string]&Node{}
		services:                 map[string][]&ServiceItem{}
		strategy:                 registry_strategy_from_name(broker.options.registry.strategy)
		local_node_info_invalidated: true
	}
	r.actions = new_action_catalog(Dyn(0), Dyn(broker), r.strategy)
	r.events = new_event_catalog(Dyn(0), Dyn(broker), r.strategy)
	mut local := new_node(broker.node_id)
	local.local = true
	local.available = true
	// `NodeCatalog.createLocalNode()`
	// (`references/moleculer/src/registry/node-catalog.js:56-74`) заполняет
	// локальный узел из брокера: `instanceID`, `metadata`, `client`, `seq = 1`.
	// Без этого `getLocalNodeInfo()` отдавал `seq: 0` и пустой `client`.
	local.instance_id = broker.instance_id
	local.metadata = broker.metadata.clone()
	local.client = health_to_map(broker_health_snapshot())
	local.seq = 1
	r.local_node = local
	r.nodes[broker.node_id] = local
	return r
}

// init — инициализация (`Registry.init`): в JS здесь стартует discoverer.
//
// Обнаружитель создаётся и подключается так же, как в `new Registry(broker)`:
// `Discoverers.resolve(opts.discoverer)` даёт `LocalDiscoverer`, которому
// передаются швы на каталог узлов (`discoverer.init(this)`).
// Транзит-dependent хуки (`sendNodeInfo`, `discoverNode(s)`) ставит
// `ServiceBroker.wire_transit()` — брокер знает про транспорт, реестр нет.
pub fn (mut r BrokerRegistry) init() ! {
	// В JS настройки heartbeat берутся из `broker.options` (обратная
	// совместимость, см. `discoverers/base.js:init`), а не из `registry`.
	dopts := DiscovererOpts{
		heartbeat_interval: int(r.broker.options.heartbeat_interval)
		heartbeat_timeout:  int(r.broker.options.heartbeat_timeout)
	}
	mut local := new_local_discoverer(dopts)
	local.disable_balancer = r.broker.options.disable_balancer
	local.hooks = r.registry_hooks()
	r.discoverer_ref = DiscovererRef{
		kind:  .local
		local: local
	}
	r.discoverer = DiscovererAPI(local)
	mut d := local
	d.init(Dyn(r))
}

// registry_hooks — швы обнаружителя на этот реестр.
//
// Собираются ОДНИМ литералом структуры: поштучное присваивание замыканий в
// V 0.5.2 даёт битый C (`closure__closure_try_destroy`).
fn (r &BrokerRegistry) registry_hooks() DiscovererHooks {
	return DiscovererHooks{
		nodes:             fn [r] () []&Node { return r.node_list() }
		node:              fn [r] (node_id string) ?&Node { return r.get_node(node_id) }
		process_node_info: fn [r] (payload map[string]Dyn) ! { r.process_node_info(payload)! }
		disconnect_node:   fn [r] (node_id string, is_unexpected bool) bool { return r.disconnect_node(node_id, is_unexpected) }
		delete_node:       fn [r] (node_id string) bool { return r.remove_node_by_id(node_id) }
		// TODO(port): `broker.getCpuUsage()` не портирован; в реестре
		// (`registry_registry.v:get_cpu_usage`) по той же причине возвращается 0.
		get_cpu_usage:     fn [r] () f64 { return 0.0 }
	}
}

// node_list — все известные узлы (`registry.nodes.toArray()`).
pub fn (r &BrokerRegistry) node_list() []&Node {
	mut out := []&Node{cap: r.nodes.len}
	for _, n in r.nodes {
		out << n
	}
	return out
}

// disconnect_node — пометить узел недоступным (`nodes.disconnected`).
pub fn (mut r BrokerRegistry) disconnect_node(node_id string, is_unexpected bool) bool {
	mut n := r.nodes[node_id] or { return false }
	n.available = false
	n.offline_since = time.now().unix_milli()
	_ = is_unexpected
	return true
}

// remove_node_by_id — удалить узел (`nodes.delete`).
pub fn (mut r BrokerRegistry) remove_node_by_id(node_id string) bool {
	if node_id !in r.nodes {
		return false
	}
	r.nodes.delete(node_id)
	return true
}

// stop — остановка реестра (`Registry.stop`).
pub fn (mut r BrokerRegistry) stop() {
	if d := r.discoverer {
		mut dd := d
		dd.stop()
	}
}

// has_service — зарегистрирован ли сервис `full_name` на узле `node_id`.
pub fn (r &BrokerRegistry) has_service(full_name string, node_id string) bool {
	if list := r.services[full_name] {
		for s in list {
			if s.node.id == node_id {
				return true
			}
		}
	}
	return false
}

// has_service_any_node — зарегистрирован ли сервис `full_name` на любом узле.
//
// Эталон `Registry.hasService(name)` → `ServiceCatalog.has(fullName, nodeID)`
// (`references/moleculer/src/registry/registry.js:372`,
// `references/moleculer/src/registry/service-catalog.js:72-74`) вызывает
// `svc.equals(fullName, nodeID)` с `nodeID == undefined`, то есть сверяет
// ТОЛЬКО полное имя. `has_service_name` для этого не годится: он дополнительно
// матчит `list[0].name`, поэтому считал бы доступным `posts` при наличии
// только `v2.posts`.
pub fn (r &BrokerRegistry) has_service_any_node(full_name string) bool {
	if list := r.services[full_name] {
		for s in list {
			if s.full_name == full_name {
				return true
			}
		}
	}
	return false
}

// has_service_name — есть ли сервис с таким именем хоть на одном узле.
pub fn (r &BrokerRegistry) has_service_name(name string) bool {
	if _ := r.services[name] {
		return true
	}
	for full, list in r.services {
		if full == name {
			return true
		}
		if list.len > 0 && list[0].name == name {
			return true
		}
	}
	return false
}

// add_service_item — положить `ServiceItem` в карту сервисов.
pub fn (mut r BrokerRegistry) add_service_item(item &ServiceItem) {
	mut list := r.services[item.full_name] or { []&ServiceItem{} }
	list << item
	r.services[item.full_name] = list
}

// register_local_service — `Registry.registerLocalService`.
pub fn (mut r BrokerRegistry) register_local_service(svc &Service) ! {
	if r.has_service(svc.full_name, r.broker.node_id) {
		return
	}
	spec := svc.service_specification
	mut item := &ServiceItem{
		node:      r.local_node
		name:      svc.name
		full_name: svc.full_name
		version:   svc.version
		settings:  spec.settings
		metadata:  svc.metadata
		local:     true
		actions:   map[string]Dyn{}
		events:    map[string]Dyn{}
	}
	for name, act in spec.actions {
		item.actions[name] = Dyn(act.name)
	}
	for name, ev in spec.events {
		item.events[name] = Dyn(ev.group)
	}
	r.add_service_item(item)
	r.register_local_actions(r.local_node, item, spec)
	r.register_local_events(r.local_node, item, spec)
	r.local_node.services << r.service_item_map(item)
	r.local_node_info_invalidated = true
	r.local_node_info_seq = true
	r.broker.info("'${svc.full_name}' service is registered.")
	r.broker.services_changed(true)
}

// register_local_actions — `Registry.registerActions` для локального сервиса.
fn (mut r BrokerRegistry) register_local_actions(node &Node, item &ServiceItem, spec ServiceSpecification) {
	for name, act in spec.actions {
		mut data := map[string]Dyn{}
		data['name'] = Dyn(act.name)
		data['rawName'] = Dyn(act.raw_name)
		data['service'] = Dyn(item)
		data['cache'] = Dyn(act.cache)
		data['nodeID'] = Dyn(node.id)
		r.actions.add(node, item, data)
		r.broker.local_action_handlers[act.name] = act.handler
	}
}

// register_local_events — `Registry.registerEvents` для локального сервиса.
fn (mut r BrokerRegistry) register_local_events(node &Node, item &ServiceItem, spec ServiceSpecification) {
	for name, ev in spec.events {
		mut data := map[string]Dyn{}
		data['name'] = Dyn(name)
		data['group'] = Dyn(ev.group)
		data['service'] = Dyn(item)
		data['nodeID'] = Dyn(node.id)
		list := r.events.add(node, item, data)
		if ep := list.get_first() {
			r.events.set_handler(list, ep, ev.handler)
		}
	}
}

// svc_entries — элементы списка действий/событий из INFO-объекта сервиса.
//
// JS (`references/moleculer/src/registry/service-catalog.js:200-234`
// `getLocalNodeServices`) кладёт `actions`/`events` ОБЪЕКТОМ с именем в ключе
// (`item.actions[action.name] = ...`), а `registerServices` обходит его через
// `_.forIn`. Порт же отправляет массив. Принимаем обе формы: иначе сервисы,
// присланные настоящим Moleculer, регистрировались без действий, и вызов с
// V падал с `Service 'x.y' is not found.`
fn svc_entries(v Dyn) []map[string]Dyn {
	mut out := []map[string]Dyn{}
	if v is []Dyn {
		for item in v {
			if item is map[string]Dyn {
				out << item
			}
		}
		return out
	}
	if v is map[string]Dyn {
		for key, item in v {
			if item is map[string]Dyn {
				// Копируем вручную: `item.clone()` на смарткасте immutable-значения
				// даёт `error: m aliases mutable data from an immutable value`.
				mut m := map[string]Dyn{}
				for k, val in item {
					m[k] = val
				}
				if as_string(m['name'] or { Dyn('') }) == '' {
					m['name'] = Dyn(key)
				}
				out << m
			} else {
				out << map[string]Dyn{
					'name': Dyn(key)
				}
			}
		}
	}
	return out
}

// register_remote_services — регистрация сервисов удалённого узла по payload.
pub fn (mut r BrokerRegistry) register_remote_services(node &Node, services []Dyn) {
	for svc_dyn in services {
		if svc_dyn is map[string]Dyn {
			svc := svc_dyn.clone()
			name := as_string(svc['name'] or { Dyn('') })
			version := as_string(svc['version'] or { Dyn('') })
			full_name := service_full_name_from(name, version)
			mut item := &ServiceItem{
				node:      node
				name:      name
				full_name: full_name
				version:   version
				settings:  as_map(svc['settings'] or { Dyn(0) })
				metadata:  as_map(svc['metadata'] or { Dyn(0) })
				local:     false
				actions:   map[string]Dyn{}
				events:    map[string]Dyn{}
			}
			for am in svc_entries(svc['actions'] or { Dyn(0) }) {
				aname := as_string(am['name'] or { Dyn('') })
				if aname == '' {
					continue
				}
				item.actions[aname] = Dyn(aname)
				mut data := map[string]Dyn{}
				data['name'] = Dyn(aname)
				data['service'] = Dyn(item)
				data['nodeID'] = Dyn(node.id)
				data['cache'] = am['cache'] or { Dyn(false) }
				r.actions.add(node, item, data)
			}
			for em in svc_entries(svc['events'] or { Dyn(0) }) {
				ename := as_string(em['name'] or { Dyn('') })
				if ename == '' {
					continue
				}
				group := as_string(em['group'] or { Dyn('') })
				item.events[ename] = Dyn(group)
				mut data := map[string]Dyn{}
				data['name'] = Dyn(ename)
				data['group'] = Dyn(group)
				data['service'] = Dyn(item)
				data['nodeID'] = Dyn(node.id)
				r.events.add(node, item, data)
			}
			r.add_service_item(item)
			mut n := node
			n.services << r.service_item_map(item)
		}
	}
	r.local_node_info_invalidated = true
}

// get_action_endpoints — список эндпоинтов действия (`getActionEndpoints`).
pub fn (r &BrokerRegistry) get_action_endpoints(action_name string) ?&EndpointList {
	return r.actions.get(action_name)
}

// get_action_endpoint_by_node_id — эндпоинт действия на конкретном узле.
pub fn (r &BrokerRegistry) get_action_endpoint_by_node_id(action_name string, node_id string) ?&Endpoint {
	if list := r.actions.get(action_name) {
		for ep in list.endpoints {
			if ep.id == node_id && ep.is_available() {
				return ep
			}
		}
	}
	return none
}

// unregister_service — `Registry.unregisterService`.
pub fn (mut r BrokerRegistry) unregister_service(full_name string, node_id string) {
	if list := r.services[full_name] {
		mut rest := []&ServiceItem{}
		for s in list {
			if s.node.id == node_id {
				r.actions.remove_by_service(s)
				r.events.remove_by_service(s)
				continue
			}
			rest << s
		}
		if rest.len == 0 {
			r.services.delete(full_name)
		} else {
			r.services[full_name] = rest
		}
	}
	r.local_node_info_invalidated = true
}

// unregister_services_by_node — снять все сервисы узла (`unregisterServicesByNode`).
pub fn (mut r BrokerRegistry) unregister_services_by_node(node_id string) {
	mut names := []string{}
	for full, _ in r.services {
		names << full
	}
	for full in names {
		r.unregister_service(full, node_id)
	}
}

// get_node — узел по id.
pub fn (r &BrokerRegistry) get_node(node_id string) ?&Node {
	if n := r.nodes[node_id] {
		return n
	}
	return none
}

// add_node — зарегистрировать узел.
pub fn (mut r BrokerRegistry) add_node(node &Node) {
	r.nodes[node.id] = node
}

// remove_node — удалить узел и его сервисы.
pub fn (mut r BrokerRegistry) remove_node(node_id string) {
	r.unregister_services_by_node(node_id)
	r.nodes.delete(node_id)
	r.local_node_info_invalidated = true
}

// regenerate_local_raw_info — `Registry.regenerateLocalRawInfo`.
pub fn (mut r BrokerRegistry) regenerate_local_raw_info(inc_seq bool, is_stopping bool) map[string]Dyn {
	if inc_seq {
		r.local_node.seq++
	}
	mut info := map[string]Dyn{}
	info['ipList'] = Dyn(get_ip_list())
	hostname := os.hostname() or { '' }
	info['hostname'] = Dyn(hostname)
	info['instanceID'] = Dyn(r.local_node.instance_id)
	info['client'] = Dyn(r.local_node.client.clone())
	// В эталоне `config` — это поле узла (`Node` создаётся с пустым `config`,
	// `references/moleculer/src/registry/node-catalog.js:56-74`), а не опции
	// брокера: `regenerateLocalRawInfo` делает `_.pick(node, [...])`.
	info['config'] = Dyn(r.local_node.config.clone())
	// Порт появляется только после подключения транспорта: в JS у узла
	// `port: null`, а в порте поле числовое (0 = «не задан»).
	info['port'] = if r.local_node.port == 0 { Dyn(null_value()) } else { Dyn(r.local_node.port) }
	info['seq'] = Dyn(r.local_node.seq)
	info['metadata'] = Dyn(r.local_node.metadata.clone())
	mut services := []Dyn{}
	if !is_stopping && (r.broker.started || inc_seq) {
		for svc in r.broker.services {
			services << Dyn(r.service_info_map(svc))
		}
	}
	info['services'] = Dyn(services)
	r.local_node.raw_info = info
	return info
}

// service_item_map — `ServiceItem` в виде карты (для `node.services`).
fn (r &BrokerRegistry) service_item_map(item &ServiceItem) map[string]Dyn {
	_ = r
	mut m := map[string]Dyn{}
	m['name'] = Dyn(item.name)
	m['fullName'] = Dyn(item.full_name)
	m['version'] = Dyn(item.version)
	m['settings'] = Dyn(item.settings)
	m['metadata'] = Dyn(item.metadata)
	m['local'] = Dyn(item.local)
	m['nodeID'] = Dyn(item.node.id)
	mut actions := []Dyn{}
	for name, _ in item.actions {
		mut a := map[string]Dyn{}
		a['name'] = Dyn(name)
		actions << Dyn(a)
	}
	m['actions'] = Dyn(actions)
	mut events := []Dyn{}
	for name, group in item.events {
		mut e := map[string]Dyn{}
		e['name'] = Dyn(name)
		e['group'] = Dyn(group)
		events << Dyn(e)
	}
	m['events'] = Dyn(events)
	return m
}

// service_info_map — описание локального сервиса для `$node.services`.
fn (r &BrokerRegistry) service_info_map(svc &Service) map[string]Dyn {
	mut m := map[string]Dyn{}
	m['name'] = Dyn(svc.name)
	m['fullName'] = Dyn(svc.full_name)
	m['version'] = Dyn(svc.version)
	m['settings'] = Dyn(svc.service_specification.settings)
	m['metadata'] = Dyn(svc.metadata)
	m['local'] = Dyn(true)
	mut actions := []Dyn{}
	for name, act in svc.service_specification.actions {
		mut a := map[string]Dyn{}
		a['name'] = Dyn(act.name)
		a['rawName'] = Dyn(act.raw_name)
		a['cache'] = Dyn(act.cache)
		a['_name'] = Dyn(name)
		actions << Dyn(a)
	}
	m['actions'] = Dyn(actions)
	mut events := []Dyn{}
	for name, ev in svc.service_specification.events {
		mut e := map[string]Dyn{}
		e['name'] = Dyn(name)
		e['group'] = Dyn(ev.group)
		events << Dyn(e)
	}
	m['events'] = Dyn(events)
	return m
}

// get_local_node_info — `Registry.getLocalNodeInfo`.
pub fn (mut r BrokerRegistry) get_local_node_info() map[string]Dyn {
	if r.local_node_info_invalidated || r.local_node.raw_info.len == 0 {
		// JS: `regenerateLocalRawInfo(this.localNodeInfoInvalidated == "seq")`.
		// Без увеличения `seq` удалённые узлы считают INFO устаревшим
		// (`node.seq < info.seq` ложно) и не регистрируют сервисы.
		r.regenerate_local_raw_info(r.local_node_info_seq, false)
		r.local_node_info_invalidated = false
		r.local_node_info_seq = false
	}
	return r.local_node.raw_info
}

// get_node_info — `Registry.getNodeInfo`.
pub fn (mut r BrokerRegistry) get_node_info(node_id string) ?map[string]Dyn {
	if node_id == r.broker.node_id || node_id == '' {
		return r.get_local_node_info()
	}
	if node := r.get_node(node_id) {
		if node.raw_info.len > 0 {
			return node.raw_info
		}
	}
	return none
}

// process_node_info — `Registry.processNodeInfo`: применить информацию об узле.
pub fn (mut r BrokerRegistry) process_node_info(payload map[string]Dyn) ! {
	sender := as_string(payload['sender'] or { Dyn('') })
	if sender == '' || sender == r.broker.node_id {
		return
	}
	payload_services := as_array(payload['services'] or { Dyn(0) })
	mut is_reconnected := false
	mut node := &Node{}
	if found := r.get_node(sender) {
		node = found
	} else {
		mut n := new_node(sender)
		n.local = false
		n.available = true
		r.add_node(n)
		node = n
		is_reconnected = true
	}
	node.update(payload, is_reconnected)
	r.unregister_services_by_node(sender)
	r.register_remote_services(node, payload_services)
	if is_reconnected {
		r.broker.on_node_connected(node)!
	}
}

// get_node_list — `Registry.getNodeList`.
pub fn (r &BrokerRegistry) get_node_list(params map[string]Dyn) []Dyn {
	only_available := as_bool(params['onlyAvailable'] or { Dyn(false) })
	with_services := as_bool(params['withServices'] or { Dyn(false) })
	mut out := []Dyn{}
	for _, node in r.nodes {
		if only_available && !node.available {
			continue
		}
		mut m := map[string]Dyn{}
		m['id'] = Dyn(node.id)
		m['nodeID'] = Dyn(node.id)
		m['available'] = Dyn(node.available)
		m['local'] = Dyn(node.local)
		m['hostname'] = Dyn(node.hostname)
		m['port'] = Dyn(node.port)
		m['ipList'] = Dyn(node.ip_list)
		m['instanceID'] = Dyn(node.instance_id)
		m['metadata'] = Dyn(node.metadata)
		m['cpu'] = Dyn(node.cpu)
		m['seq'] = Dyn(node.seq)
		if with_services {
			m['services'] = Dyn(node.services)
		}
		out << Dyn(m)
	}
	return out
}

// get_service_list — `Registry.getServiceList`.
pub fn (r &BrokerRegistry) get_service_list(params map[string]Dyn) []Dyn {
	only_local := as_bool(params['onlyLocal'] or { Dyn(false) })
	with_actions := as_bool(params['withActions'] or { Dyn(true) })
	with_events := as_bool(params['withEvents'] or { Dyn(true) })
	mut out := []Dyn{}
	for _, list in r.services {
		for item in list {
			if only_local && !item.local {
				continue
			}
			mut m := map[string]Dyn{}
			m['name'] = Dyn(item.name)
			m['fullName'] = Dyn(item.full_name)
			m['version'] = Dyn(item.version)
			m['settings'] = Dyn(item.settings)
			m['metadata'] = Dyn(item.metadata)
			m['local'] = Dyn(item.local)
			m['nodeID'] = Dyn(item.node.id)
			m['available'] = Dyn(item.node.available)
			if with_actions {
				mut names := []string{}
				for name, _ in item.actions {
					names << name
				}
				m['actions'] = Dyn(names)
			}
			if with_events {
				mut names := []string{}
				for name, _ in item.events {
					names << name
				}
				m['events'] = Dyn(names)
			}
			out << Dyn(m)
		}
	}
	return out
}

// get_action_list — `Registry.getActionList`.
pub fn (r &BrokerRegistry) get_action_list(params map[string]Dyn) []Dyn {
	only_local := as_bool(params['onlyLocal'] or { Dyn(false) })
	mut out := []Dyn{}
	for name in r.actions.names() {
		if list := r.actions.get(name) {
			for ep in list.endpoints {
				if only_local && !ep.local {
					continue
				}
				mut m := map[string]Dyn{}
				m['name'] = Dyn(name)
				m['action'] = Dyn(name)
				m['nodeID'] = Dyn(ep.id)
				m['local'] = Dyn(ep.local)
				m['available'] = Dyn(ep.is_available())
				out << Dyn(m)
			}
		}
	}
	return out
}

// get_event_list — `Registry.getEventList`.
pub fn (r &BrokerRegistry) get_event_list(params map[string]Dyn) []Dyn {
	only_local := as_bool(params['onlyLocal'] or { Dyn(false) })
	mut out := []Dyn{}
	for list in r.events.events {
		for ep in list.endpoints {
			if only_local && !ep.local {
				continue
			}
			mut m := map[string]Dyn{}
			m['name'] = Dyn(list.name)
			m['event'] = Dyn(list.name)
			m['group'] = Dyn(list.group)
			m['nodeID'] = Dyn(ep.id)
			m['local'] = Dyn(ep.local)
			m['available'] = Dyn(ep.is_available())
			out << Dyn(m)
		}
	}
	return out
}

// get_node_raw_list — `Registry.getNodeRawList`.
pub fn (r &BrokerRegistry) get_node_raw_list() []map[string]Dyn {
	mut out := []map[string]Dyn{}
	for _, node in r.nodes {
		out << node.raw_info
	}
	return out
}

// ═══════════════════════════════════════════════════════════════════════════
// ServiceBroker
// ═══════════════════════════════════════════════════════════════════════════

// ServiceBroker — порт класса `ServiceBroker` (`src/service-broker.js`).
//
// Создание:
// ```v
// mut broker := new_service_broker(BrokerOptions{
//     node_id: 'node-1'
//     internal_services: false
// })!
// broker.start()!
// res := broker.call('math.add', Dyn({'a': Dyn(1), 'b': Dyn(2)}), BrokerCallOptions{})!
// broker.stop()!
// ```
@[heap]
pub struct ServiceBroker {
pub mut:
	// options — объединённые опции (`this.options`).
	options BrokerOptions
	// node_id — идентификатор узла (`this.nodeID`).
	//
	// В JS поле `broker.nodeID`, а у сервисов — геттер `broker.nodeID`.
	// В V поле и метод с одним именем невозможны, поэтому интерфейс
	// `ServiceBrokerAPI.node_id()` реализует адаптер `BrokerServiceAdapter`.
	node_id string
	// instance_id — идентификатор запуска (`this.instanceID`).
	instance_id string
	// namespace — пространство имён.
	namespace string
	// metadata — метаданные брокера.
	metadata map[string]Dyn
	// services — локальные сервисы (`this.services`).
	services []&Service
	// started — брокер запущен.
	started bool
	// services_starting — идёт запуск сервисов.
	services_starting bool
	// stopping — брокер останавливается.
	stopping bool
	// registry — реестр (TODO(port): `Registry`).
	registry &BrokerRegistry = unsafe { nil }
	// middlewares — обработчик middleware.
	middlewares &MiddlewareHandler = unsafe { nil }
	// logger_factory — фабрика логгеров.
	logger_factory &LoggerFactory = unsafe { nil }
	// logger — логгер брокера (`this.logger`).
	logger &Logger = unsafe { nil }
	// local_bus — шина `$`-событий.
	local_bus &LocalBus = unsafe { nil }
	// transit — транзит (шов, по умолчанию не подключён).
	transit ?TransitAPI
	// transporter — транспорт (шов).
	transporter ?TransporterAPI
	// cacher — кэшер (шов).
	cacher ?CacherAPI
	// metrics — метрики (шов).
	metrics ?MetricsAPI
	// metric_registry — реестр метрик брокера (JS: `this.metrics`).
	//
	// В JS реестр создаётся в конструкторе (`new MetricRegistry(this,
	// options.metrics)`) и живёт всегда; здесь — лениво, при первой
	// регистрации: у брокера без метрик (`options.metrics.enabled = false`)
	// `register_moleculer_metrics` выходит сразу, и реестр не нужен.
	metric_registry MetricRegistry
	// metrics_ready — реестр создан (`metric_registry` заполнен).
	metrics_ready bool
	// serializer — сериализатор (шов).
	serializer ?Dyn
	// error_regenerator — восстановитель ошибок (шов).
	error_regenerator ?Dyn
	// validator — валидатор (шов).
	validator ?Dyn
	// adapter — адаптер `ServiceBrokerAPI` для сервисов.
	adapter &BrokerServiceAdapter = unsafe { nil }
	// local_action_handlers — обработчики локальных действий по имени
	// (заполняется реестром при регистрации сервиса).
	local_action_handlers map[string]ActionHandler
	// local_event_handlers — обработчики локальных событий по имени.
	local_event_handlers map[string]EventHandler
	// incoming — очередь входящих сообщений (`_enqueue`).
	incoming []IncomingMessage
	// request_id_counter — счётчик идентификаторов запросов (`setNextRequestID`).
	request_id_counter int
	// uid_counter — счётчик для `generateUid` (в JS `utils.generateToken`).
	uid_counter int
	// pending_requests — идентификаторы запросов в полёте (`$req.*`).
	pending_requests []string
	// responses — ответы, пришедшие от удалённых узлов (requestID → результат).
	responses map[string]map[string]Dyn
	// warnings — накопленные предупреждения.
	warnings []string
	// fatals — накопленные фатальные сообщения (замена `process.exit`).
	fatals []string
	// fatal_called — `fatal()` вызывался.
	fatal_called bool
	// building_service — сервис, который сейчас создаётся (`this` внутри
	// `createService`); `service.v` передаёт сам сервис.
	building_service ?&Service
	// build_started — момент начала `start()` (unix ms), для замера длительности.
	build_started i64
}

// new_service_broker — конструктор `ServiceBroker` (`new ServiceBroker(options)`).
pub fn new_service_broker(opts BrokerOptions) !&ServiceBroker {
	mut o := opts
	if o.node_id == '' {
		o.node_id = get_node_id()
	}
	mut b := &ServiceBroker{
		options:               o
		node_id:               o.node_id
		instance_id:           if o.instance_id != '' { o.instance_id } else { generate_token() }
		namespace:             o.namespace
		metadata:              o.metadata.clone()
		services:              []&Service{}
		registry:              unsafe { nil }
		middlewares:           new_middleware_handler()
		logger_factory:        unsafe { nil }
		logger:                unsafe { nil }
		local_bus:             new_local_bus()
		local_action_handlers: map[string]ActionHandler{}
		local_event_handlers:  map[string]EventHandler{}
		incoming:              []IncomingMessage{}
		responses:             map[string]map[string]Dyn{}
	}
	b.adapter = &BrokerServiceAdapter{
		broker: b
	}

	// Логгер (`new LoggerFactory(this)` + `init(options.logger)`).
	f := new_logger_factory(Dyn(b))
	b.logger_factory = &f
	b.logger_factory.init(o.logger)!
	b.logger = b.logger_factory.get_logger({
		'nodeID': Dyn(b.node_id)
		'ns':     Dyn(b.namespace)
		'mod':    Dyn('broker')
	})
	if o.log_level != '' && o.log_level in b.logger_factory.levels() {
		b.logger_factory.default_level = o.log_level
	}

	b.info('Moleculer v${broker_moleculer_version} is starting...')
	b.info('Namespace: ${if b.namespace == '' { '<none>' } else { b.namespace }}')
	b.info('Node ID: ${b.node_id}')

	// Реестр (`new Registry(this)`).
	b.registry = new_broker_registry(b)
	b.registry.init()!

	// Транзит (`Transit(this, transporter, options.transit)`).
	// TODO(port): когда появится `transit.v`, здесь создаётся настоящий Transit.
	if b.options.transporter !is int {
		if b.options.disable_balancer {
			b.warnings << 'The built-in balancer is disabled, but the transporter does not support it. Fallback to the built-in balancer.'
			b.options.disable_balancer = false
		}
	}

	// Middleware (`registerMiddlewares(options.middlewares)`).
	//
	// Эталон регистрирует перехватчик хука `call` ДО добавления middleware
	// (`references/moleculer/src/service-broker.js:266`), поэтому он успевает
	// обернуть `mw.call` каждого пользовательского middleware.
	b.middlewares.set_interceptor('call', intercept_call_middleware_interceptor())
	b.register_middlewares(o.middlewares)!

	// Сервисы по умолчанию (`internalServices`).
	if o.internal_services {
		b.register_internal_services()!
	}

	// Хук `created`.
	if c := o.created {
		c(Dyn(b))!
	}
	return b
}

// ── Логирование (раздел 8) ─────────────────────────────────────────────────

// get_logger — логгер модуля с привязками (`getLogger(mod, props)`).
pub fn (mut b ServiceBroker) get_logger(mod string, props map[string]Dyn) &Logger {
	mut bindings := map[string]Dyn{}
	bindings['nodeID'] = Dyn(b.node_id)
	bindings['ns'] = Dyn(b.namespace)
	bindings['mod'] = Dyn(mod)
	for k, v in props {
		bindings[k] = v
	}
	return b.logger_factory.get_logger(bindings)
}

// get_log_level — текущий уровень логирования (`getLogLevel`).
pub fn (b &ServiceBroker) get_log_level(mod string) string {
	return b.logger_factory.get_log_level(mod) or { b.logger_factory.global_log_level() }
}

// set_log_level — установить уровень логирования (`setLogLevel`).
pub fn (mut b ServiceBroker) set_log_level(level Dyn) bool {
	text := as_string(level)
	if text == '' {
		return false
	}
	if text !in b.logger_factory.levels() {
		return false
	}
	b.logger_factory.default_level = text
	return true
}

// error_handler — глобальный обработчик ошибок (`errorHandler(err, info)`).
//
// `references/moleculer/src/service-broker.js:679-685`: при наличии
// `options.errorHandler` вызывается он, иначе ошибка пробрасывается дальше.
// В порте обработчик возвращает ошибку, которую брокер пробросит (в JS он
// либо бросает, либо возвращает значение).
pub fn (b &ServiceBroker) error_handler(err IError, info map[string]Dyn) IError {
	if handler := b.options.error_handler {
		return handler(err, info)
	}
	return err
}

// repl — консольный REPL (`repl()`).
//
// `references/moleculer/src/service-broker.js:650-676`: пакет `moleculer-repl`
// подключается динамически, и при его отсутствии пишется ошибка в лог, а метод
// возвращает `undefined`. В V пакета нет, поэтому поведение то же: сообщение в
// лог, без запуска сервера.
pub fn (mut b ServiceBroker) repl() {
	msg := "The 'moleculer-repl' package is missing. Please install it with 'npm install moleculer-repl' command."
	b.error(msg)
}

// fatal — фатальная ошибка (`fatal(message, err, needExit)`).
//
// `process.exit(1)` не вызывается: сообщение копится в `fatals`, флаг
// `fatal_called` выставляется в `true`.
pub fn (mut b ServiceBroker) fatal(message string, err IError) {
	b.fatal_called = true
	text := '${message} ${err.msg()}'
	b.fatals << text
	if b.logger != unsafe { nil } {
		b.logger.fatal(text)
	} else {
		eprintln(text)
	}
}

// info — сообщение уровня info.
pub fn (mut b ServiceBroker) info(message string) {
	if b.logger != unsafe { nil } {
		b.logger.info(message)
	}
}

// warn — сообщение уровня warn.
pub fn (mut b ServiceBroker) warn(message string) {
	b.warnings << message
	if b.logger != unsafe { nil } {
		b.logger.warn(message)
	}
}

// error — сообщение уровня error.
pub fn (mut b ServiceBroker) error(message string) {
	if b.logger != unsafe { nil } {
		b.logger.error(message)
	}
}

// debug — сообщение уровня debug.
pub fn (mut b ServiceBroker) debug(message string) {
	if b.logger != unsafe { nil } {
		b.logger.debug(message)
	}
}

// trace — сообщение уровня trace.
pub fn (mut b ServiceBroker) trace(message string) {
	if b.logger != unsafe { nil } {
		b.logger.trace(message)
	}
}

// ── Middleware (раздел 6) ──────────────────────────────────────────────────

// use — добавить middleware (`use(...middlewares)`).
pub fn (mut b ServiceBroker) use(mws []Middleware) ! {
	for mw in mws {
		b.middlewares.add(mw)
	}
	b.info('Registered ${b.middlewares.count()} middleware(s).')
}

// get_middleware — получить middleware по имени (`getMiddleware(name)`).
pub fn (b &ServiceBroker) get_middleware(name string) ?Middleware {
	for mw in b.middlewares.list.items {
		if mw.name == name {
			return mw
		}
	}
	return none
}

// register_middlewares — `registerMiddlewares(userMiddlewares)`.
pub fn (mut b ServiceBroker) register_middlewares(user []Middleware) ! {
	for mw in user {
		b.middlewares.add(mw)
	}
	if b.options.internal_middlewares {
		for name in broker_internal_middlewares {
			b.middlewares.add_named(name) or {
				// Не все встроенные middleware портированы — это не ошибка.
				b.warnings << 'Internal middleware "${name}" is not available: ${err.msg()}'
			}
		}
		if b.options.hot_reload {
			b.middlewares.add_named('HotReload') or {
				b.warnings << 'HotReload middleware is not available: ${err.msg()}'
			}
		}
	}
	b.info('Registered ${b.middlewares.count()} middleware(s).')
}

// ── Связь с транзитом ─────────────────────────────────────────────────────

// get_local_node_info — INFO-объект локального узла (`getLocalNodeInfo`).
pub fn (mut b ServiceBroker) get_local_node_info(force bool) map[string]Dyn {
	if b.registry == unsafe { nil } {
		return map[string]Dyn{}
	}
	if force {
		b.registry.local_node_info_invalidated = true
	}
	return b.registry.get_local_node_info()
}

// wire_transit — связать транзит с обнаружителем реестра.
//
// В JS это делает `discoverer.init(registry)` (см.
// `references/moleculer/src/registry/discoverers/base.js`): он берёт
// `registry.broker`, `broker.transit` и подписывается на `$transporter.*`.
// В V транспорт — шов (`TransitAPI`), поэтому обнаружитель получает те же
// возможности хуками.
//
// Без этой связи `sendLocalNodeInfo` — no-op (`has_transit()` ложен), и
// удалённые узлы никогда не узнают о локальных сервисах: вызовы падают с
// `Service 'x.y' is not found.`
//
// `make_balanced_subscriptions_fn` здесь не ставится: в JS он вызывается только
// при `nodeID == null && disableBalancer`, а при включённом встроенном
// балансировщике подписки делает сам транзит.
pub fn (mut b ServiceBroker) wire_transit() {
	t := b.transit or { return }
	r := b.registry
	if r == unsafe { nil } {
		return
	}
	if r.discoverer_ref.local == unsafe { nil } {
		return
	}
	// Захватывать значение интерфейса в замыкание нельзя: cgen превращает
	// такое поле в указатель и печатает `cannot convert to a pointer type`.
	// Поэтому транзит кладётся в кучный бокс, а замыкания держат его указатель.
	box := &TransitHookBox{
		t: t
	}
	// Замыкания собираются ОДНИМ литералом структуры, а в поля обнаружителя
	// попадают уже готовые значения: присваивание замыкания прямо в
	// `?fn`-поле генерирует битый C —
	// `closure__closure_try_destroy((void*)(__field_closure_N))` (тот же
	// дефект cgen, что описан в `registry_wire_hooks`).
	fns := LocalTransitHooks{
		send_node_info: fn [box] (info map[string]Dyn, node_id string) ! {
			mut bb := box
			mut tt := bb.t
			tt.send_node_info(info, node_id)!
		}
		discover_node: fn [box] (node_id string) ! {
			mut bb := box
			mut tt := bb.t
			tt.discover_node(node_id)!
		}
		discover_nodes: fn [box] () ! {
			mut bb := box
			mut tt := bb.t
			tt.discover_nodes()!
		}
		get_local_node_info: fn [r] () map[string]Dyn {
			mut rr := r
			return rr.get_local_node_info()
		}
	}
	mut ld := r.discoverer_ref.local
	ld.send_node_info_fn = fns.send_node_info
	ld.discover_node_fn = fns.discover_node
	ld.discover_nodes_fn = fns.discover_nodes
	ld.get_local_node_info_fn = fns.get_local_node_info
	// Обратное направление: транзит получает методы обнаружителя. В JS это
	// делает `discoverer.init(registry)` (`this.transit = broker.transit`).
	// Без этого входящие INFO/HEARTBEAT/DISCOVER теряются, и узел видит
	// соседа по gossip, но не знает его сервисов.
	dh := DiscovererToTransitHooks{
		send_local_node_info: fn [ld] (node_id string) ! {
			mut d := ld
			d.send_local_node_info(node_id)!
		}
		discover_all_nodes: fn [ld] () ! {
			mut d := ld
			d.discover_all_nodes()!
		}
		process_remote_node_info: fn [ld] (node_id string, payload map[string]Dyn) ! {
			mut d := ld
			d.process_remote_node_info(node_id, payload)!
		}
		remote_node_disconnected: fn [ld] (node_id string, is_unexpected bool) ! {
			mut d := ld
			d.remote_node_disconnected(node_id, is_unexpected)!
		}
		heartbeat_received: fn [ld] (node_id string, payload map[string]Dyn) ! {
			mut d := ld
			d.heartbeat_received(node_id, payload)!
		}
		local_node_disconnected: fn [ld] () ! {
			mut d := ld
			d.local_node_disconnected()!
		}
	}
	// TCP-транспорт в JS работает с ТЕМ ЖЕ каталогом узлов, что и реестр
	// (`this.nodes = this.registry.nodes` в `TcpTransporter.init`), поэтому
	// gossip сам регистрирует удалённые сервисы. В V каталог отдельный, и
	// швы нужно связать здесь — иначе узел видит соседа, но не его сервисы.
	tp := b.options.transporter
	if tp is TransporterRegistryHooks {
		mut th := tp as TransporterRegistryHooks
		th.wire_registry_hooks(r)
	}
	mut bb := box
	mut tt := bb.t
	tt.set_discoverer_hooks(TransitDiscovererHooks{
		send_local_node_info:     dh.send_local_node_info
		discover_all_nodes:       dh.discover_all_nodes
		process_remote_node_info: dh.process_remote_node_info
		remote_node_disconnected: dh.remote_node_disconnected
		heartbeat_received:       dh.heartbeat_received
		local_node_disconnected:  dh.local_node_disconnected
	})
}

// wire_tcp_hooks — связать каталог узлов TCP-транспорта с реестром.
//
// В JS это делает `TcpTransporter.init`: `this.nodes = this.registry.nodes`.
// Здесь каталог свой, поэтому швы передаются явно. Вынесено отдельной
// функцией: `if tp := opt { if tp is &TcpTransporter { ... } }` в одном
// блоке ломает cgen (`Dyn has no member ok`).

// TransitHookBox — куча-бокс для захвата транзита замыканиями.
@[heap]
struct TransitHookBox {
mut:
	t TransitAPI
}

// DiscovererToTransitHooks — швы транзита, зависящие от обнаружителя.
struct DiscovererToTransitHooks {
mut:
	send_local_node_info     ?fn (node_id string) !
	discover_all_nodes       ?fn () !
	process_remote_node_info ?fn (node_id string, payload map[string]Dyn) !
	remote_node_disconnected ?fn (node_id string, is_unexpected bool) !
	heartbeat_received       ?fn (node_id string, payload map[string]Dyn) !
	local_node_disconnected  ?fn () !
}

// LocalTransitHooks — швы обнаружителя, зависящие от транзита.
struct LocalTransitHooks {
mut:
	send_node_info      ?fn (info map[string]Dyn, node_id string) !
	discover_node       ?fn (node_id string) !
	discover_nodes      ?fn () !
	get_local_node_info ?fn () map[string]Dyn
}

// ── Жизненный цикл (раздел 2) ─────────────────────────────────────────────

// start_all_services — запустить все локальные сервисы (`_start` каждого).
//
// Эталон делает `Promise.all(this.services.map(svc => svc._start()))`; порт
// идёт последовательно и прерывается на первой ошибке.
pub fn (mut b ServiceBroker) start_all_services() ! {
	for svc in b.services {
		svc.start_service()!
	}
}

// start — запуск брокера (`start()`).
//
// В JS это `async start()` с `Promise.all`; здесь сервисы стартуют
// последовательно, первая ошибка прерывает запуск.
pub fn (mut b ServiceBroker) start() ! {
	b.build_started = time.now().unix_milli()
	b.call_middleware_hook('starting', Dyn(0), false)!
	b.wire_transit()
	if t := b.transit {
		mut tt := t
		tt.connect()!
	}
	b.services_starting = true
	// `IError(none) != none` в V 0.5.2 всегда `true` (сравнение идёт по
	// значению интерфейса, а не по `none`), поэтому признак ошибки держим
	// отдельным флагом — иначе `start()` всегда возвращал бы пустую ошибку.
	mut start_err := IError(none)
	mut has_start_err := false
	for svc in b.services {
		if has_start_err {
			continue
		}
		svc.start_service() or {
			start_err = err
			has_start_err = true
		}
	}
	b.services_starting = false
	if has_start_err {
		// Эталон (`references/moleculer/src/service-broker.js:517-522`)
		// логирует и пробрасывает ошибку, сбрасывая `servicesStarting`.
		b.error('Unable to start all services. ${start_err.msg()}')
		return start_err
	}
	b.started = true
	b.broadcast_local('$broker.started', Dyn(0), BrokerEmitOptions{})!
	b.metric_set(moleculer_broker_started, Dyn(1.0))
	if t := b.transit {
		mut tt := t
		tt.ready()!
	}
	b.call_middleware_hook('started', Dyn(0), false)!
	if s := b.options.started {
		s(Dyn(b))!
	}
	elapsed := f64(time.now().unix_milli() - b.build_started)
	b.info('✔ ServiceBroker with ${b.services.len} service(s) started successfully in ${humanize(elapsed)}.')
}

// stop — остановка брокера (`stop()`).
pub fn (mut b ServiceBroker) stop() ! {
	if !b.started {
		return
	}
	b.started = false

	// Дать удалённым узлам узнать об уходе.
	if _ := b.transit {
		b.registry.regenerate_local_raw_info(true, true)
		if d := b.registry.discoverer {
			mut dd := d
			dd.send_local_node_info('')!
		}
	}
	b.stopping = true
	b.call_middleware_hook('stopping', Dyn(0), true)!

	mut failed := false
	for svc in b.services {
		svc.stop_service() or {
			failed = true
			b.error('Unable to stop all services: ${err.msg()}')
		}
	}
	if failed {
		mut data := map[string]Dyn{}
		data['error'] = Dyn('FAILED_STOPPING_SERVICES')
		data['module'] = Dyn('broker')
		data['type'] = Dyn(failed_stopping_services)
		b.broadcast_local('$broker.error', Dyn(data), BrokerEmitOptions{})!
	}

	if t := b.transit {
		mut tt := t
		tt.disconnect()!
	}
	if c := b.cacher {
		mut cc := c
		cc.close()!
	}
	b.registry.stop()
	b.set_local_services_metric()
	b.call_middleware_hook('stopped', Dyn(0), true)!
	if s := b.options.stopped {
		s(Dyn(b))!
	}
	b.stopping = false
	b.info('ServiceBroker is stopped. Good bye.')
	b.broadcast_local('$broker.stopped', Dyn(0), BrokerEmitOptions{})!
	b.logger_factory.stop()
}

// call_middleware_hook — вызвать хук middleware (`callMiddlewareHook`).
pub fn (mut b ServiceBroker) call_middleware_hook(hook string, arg Dyn, reverse bool) ! {
	b.middlewares.call_handlers(hook, arg, reverse)!
}

// register_internal_services — регистрация `$node` (`registerInternalServices`).
pub fn (mut b ServiceBroker) register_internal_services() ! {
	schema := node_schema(b)
	b.create_service(schema)!
}

// add_local_service — добавить сервис в список локальных (`addLocalService`).
//
// `service.v` передаёт сам сервис (`Service._init` в JS добавляет `this`).
pub fn (mut b ServiceBroker) add_local_service(svc &Service) ! {
	// В JS `broker.services` — Set, поэтому повторная регистрация не плодит
	// дубликаты (`Service._init` зовётся один раз, но `createService` может
	// переиспользовать готовый экземпляр).
	if svc !in b.services {
		b.services << svc
	}
}

// register_local_service — зарегистрировать сервис в реестре
// (`registerLocalService(registryItem)`).
pub fn (mut b ServiceBroker) register_local_service(svc &Service) ! {
	// В JS `registerLocalService` безусловно передаёт спецификацию в реестр
	// (`broker.js` → `registry.registerLocalService`): проверки
	// `buildingService` там нет. Порт её ввёл, и сервисы, созданные через
	// `new_service()` (а не `create_service()`), в реестр не попадали —
	// узел объявлял пустой список сервисов в INFO.
	b.registry.register_local_service(svc)!
}

// create_service — создать сервис из схемы (`createService(schema, schemaMods)`).
pub fn (mut b ServiceBroker) create_service(schema ServiceSchema) !&Service {
	svc := new_service(b.adapter, schema)!
	b.building_service = svc
	defer {
		b.building_service = none
	}
	if b.started || b.services_starting {
		b.restart_service(svc)!
	}
	return svc
}

// restart_service — перезапустить сервис (`_restartService`).
pub fn (mut b ServiceBroker) restart_service(svc &Service) ! {
	svc.start_service() or {
		b.error('Unable to start service: ${err.msg()}')
		mut data := map[string]Dyn{}
		data['error'] = Dyn(err.msg())
		data['module'] = Dyn('broker')
		// Эталон кладёт тип ошибки (`references/moleculer/src/service-broker.js:905-909`).
		data['type'] = Dyn(failed_restart_service)
		b.broadcast_local('$broker.error', Dyn(data), BrokerEmitOptions{})!
	}
}

// destroy_service — остановить и удалить сервис (`destroyService`).
//
// Принимает `full_name` (или имя без версии) либо `Dyn` с описанием
// `{name, version}` — в обоих случаях сервис ищется через `getLocalService`
// (эталон `references/moleculer/src/service-broker.js:943-989`). Для готового
// экземпляра `&Service` есть `destroy_service_ref`: указатель нельзя положить
// в `Dyn` (V не регистрирует тип указателя в интерфейсе), поэтому ветка
// вынесена в отдельный метод.
pub fn (mut b ServiceBroker) destroy_service(service Dyn) ! {
	mut service_name := ''
	mut service_version := ''
	mut svc := unsafe { &Service(nil) }
	if service is string {
		service_name = service
		svc = b.get_local_service(service) or { unsafe { nil } }
	} else if service is map[string]Dyn {
		m := as_map(service)
		service_name = as_string(m['name'] or { Dyn('') })
		if v := m['version'] {
			service_version = service_version_key(v)
		}
		svc = b.get_local_service_by_schema(m) or { unsafe { nil } }
	}
	if svc == unsafe { nil } {
		mut data := map[string]Dyn{}
		data['service'] = Dyn(service_name)
		data['version'] = Dyn(service_version)
		return IError(service_not_found_error(data))
	}
	b.destroy_service_ref(svc)!
}

// destroy_service_ref — `destroyService(serviceInstance)` для готового
// экземпляра (эталон `references/moleculer/src/service-broker.js:943-989`).
pub fn (mut b ServiceBroker) destroy_service_ref(svc &Service) ! {
	mut found := -1
	for i, s in b.services {
		if s == svc {
			found = i
			break
		}
	}
	if found < 0 {
		mut data := map[string]Dyn{}
		data['service'] = Dyn(svc.full_name)
		data['name'] = Dyn(svc.name)
		data['version'] = Dyn(svc.version)
		return IError(service_not_found_error(data))
	}
	svc.stop_service() or {
		b.error("Unable to stop '${svc.full_name}' service: ${err.msg()}")
		mut data := map[string]Dyn{}
		data['error'] = Dyn(err.msg())
		data['module'] = Dyn('broker')
		data['type'] = Dyn(failed_destruction_service)
		b.broadcast_local('$broker.error', Dyn(data), BrokerEmitOptions{})!
	}
	mut rest := []&Service{}
	for s in b.services {
		if s.full_name != svc.full_name {
			rest << s
		}
	}
	b.services = rest
	b.registry.unregister_service(svc.full_name, b.node_id)
	b.info("Service '${svc.full_name}' is stopped.")
	b.services_changed(true)!
	b.set_local_services_metric()
}

// services_changed — оповестить об изменении списка сервисов (`servicesChanged`).
pub fn (mut b ServiceBroker) services_changed(local_service bool) ! {
	mut data := map[string]Dyn{}
	data['localService'] = Dyn(local_service)
	b.broadcast_local('$services.changed', Dyn(data), BrokerEmitOptions{})!
	if local_service && b.transit != none {
		b.local_service_changed()!
	}
}

// local_service_changed — отправить обновление локального узла (`localServiceChanged`).
pub fn (mut b ServiceBroker) local_service_changed() ! {
	if b.stopping {
		return
	}
	if d := b.registry.discoverer {
		mut dd := d
		dd.send_local_node_info('')!
	}
}

// get_local_service — найти локальный сервис по имени (`getLocalService`).
pub fn (b &ServiceBroker) get_local_service(service Dyn) ?&Service {
	if service is string {
		for svc in b.services {
			if svc.full_name == service {
				return svc
			}
		}
		return none
	}
	if service is map[string]Dyn {
		return b.get_local_service_by_schema(service)
	}
	return none
}

// service_version_key — версия как строка для сравнения.
//
// Эталон сравнивает `service.version == name.version` нестрого (`==`), поэтому
// число `1` и строка `"1"` равны, а `undefined`/`null` равны только отсутствующей
// версии. В порте версия сервиса хранится строкой, поэтому ключ приводится к
// десятичной записи числа.
fn service_version_key(v Dyn) string {
	if v is Undef || is_null(v) {
		return ''
	}
	if v is string {
		return v
	}
	if v is int {
		return v.str()
	}
	if v is i64 {
		return v.str()
	}
	if v is f64 {
		if v == f64(i64(v)) {
			return i64(v).str()
		}
		return v.str()
	}
	return as_string(v)
}

// get_local_service_by_schema — ветка `getLocalService` для объекта-зависимости.
//
// Отдельная функция нужна из-за смарткаста: внутри `if service is
// map[string]Dyn` переменная уже карта, и `as_map(service)` в cgen даёт
// `as_map(map)` — ошибка компиляции.
//
// Эталон (`references/moleculer/src/service-broker.js:1048-1058`) сравнивает
// `service.name` и `service.version` по отдельности, а не собранное полное имя:
// версия `undefined` и `""` — разные вещи.
fn (b &ServiceBroker) get_local_service_by_schema(m map[string]Dyn) ?&Service {
	name := as_string(m['name'] or { Dyn('') })
	version := if v := m['version'] { service_version_key(v) } else { '' }
	for svc in b.services {
		if svc.name == name && svc.version == version {
			return svc
		}
	}
	return none
}

// get_local_service_list — список локальных сервисов (`getLocalServiceList`).
pub fn (b &ServiceBroker) get_local_service_list() []&Service {
	return b.services
}

// get_services — `getServices()`: сервисы всех узлов (включая удалённые).
pub fn (b &ServiceBroker) get_services() []Dyn {
	return b.registry.get_service_list(map[string]Dyn{})
}

// ── Вызовы (раздел 3) ─────────────────────────────────────────────────────

// CallState — состояние одного вызова, передаваемое через middleware методов.
@[heap]
struct CallState {
mut:
	broker &ServiceBroker = unsafe { nil }
	action string
	params Dyn
	opts   BrokerCallOptions
	// ctx — контекст, который вернул `next`; `intercept_call_middleware`
	// переносит его на результат обёртки (эталон `promise.ctx = result.ctx`).
	ctx &Context = unsafe { nil }
}

// call_state_handler — MethodHandler, вызывающий `_call` (без захвата замыкания).
fn call_state_handler(args []Dyn) !Dyn {
	if args.len == 0 {
		return Dyn(0)
	}
	a0 := args[0]
	if a0 is CallState {
		st := a0
		res := st.broker.call_inner_ctx(st.action, st.params, st.opts) or {
			// Ошибка упаковывается в Dyn как маркер: `!Dyn` не несёт IError.
			return Dyn(CallFailure{
				err: err
			})
		}
		return Dyn(res)
	}
	return Dyn(0)
}

// CallFailure — маркер ошибки, вернувшейся из MethodHandler.
pub struct CallFailure {
pub mut:
	err IError
}

// CallResult — результат вызова вместе с контекстом.
//
// В JS `call()` возвращает промис, на который вешается `p.ctx = ctx`
// (`references/moleculer/src/service-broker.js:1269-1272`), и
// `interceptCallMiddleware` переносит `result.ctx` на промис обёртки
// (`references/moleculer/src/service-broker.js:421-432`). В порте `!Dyn` не
// несёт ни ошибки, ни контекста, поэтому результат упаковывается в структуру:
// `CallFailure` — ошибка, `CallResult` — значение + контекст.
pub struct CallResult {
pub mut:
	value Dyn
	ctx   &Context = unsafe { nil }
}

// CallInterceptBox — состояние `interceptCallMiddleware`.
//
// Эталон держит `let result = null` в замыкании; в V замыкание захватывает
// значения по ссылке только через кучный указатель.
@[heap]
struct CallInterceptBox {
mut:
	has_result bool
	result     Dyn
}

// intercept_call_middleware — порт `ServiceBroker.interceptCallMiddleware`
// (`references/moleculer/src/service-broker.js:421-432`).
//
// Эталон:
// ```js
// interceptCallMiddleware(createMiddleware) {
//     return next => {
//         let result = null;
//         const call = createMiddleware((...args) => (result = next(...args)));
//         return (...args) => {
//             const promise = call(...args);
//             if (result) promise.ctx = result.ctx;
//             return promise;
//         };
//     };
// }
// ```
//
// `createMiddleware` — обёртка метода (`MethodWrapper`), `next` — базовый
// обработчик. Возвращаемая обёртка зовёт `call(args)` и, если `next` был
// вызван, переносит контекст `next` на результат обёртки.
pub fn intercept_call_middleware(create_middleware MethodWrapper) MethodWrapper {
	mut box := &CallInterceptBox{}
	return fn [create_middleware, box] (next MethodHandler) MethodHandler {
		inner := next
		// V копирует захваченный указатель в замыкание как неизменяемый, а
		// `fn [mut x]` в 0.5.2 не пишет обратно в исходную переменную. Поэтому
		// состояние `result` держится в кучном боксе, а замыкание мутирует
		// поля через `unsafe`.
		call := create_middleware(fn [inner, box] (args []Dyn) !Dyn {
			res := inner(args)!
			unsafe {
				box.result = res
				box.has_result = true
			}
			return res
		})
		return fn [call, box] (args []Dyn) !Dyn {
			promise := call(args)!
			mut has := false
			mut result := Dyn(0)
			unsafe {
				has = box.has_result
				result = box.result
				box.has_result = false
			}
			if !has {
				return promise
			}
			if mut result is CallResult {
				return Dyn(CallResult{
					value: promise
					ctx:   result.ctx
				})
			}
			return promise
		}
	}
}

// intercept_call_middleware_interceptor — регистрация перехватчика хука
// `call` (эталон `references/moleculer/src/service-broker.js:266`:
// `this.middlewares.middlewareInterceptors["call"] = this.interceptCallMiddleware`).
pub fn intercept_call_middleware_interceptor() MiddlewareInterceptor {
	return fn (mw Middleware, hook string) Middleware {
		w, ok := mw.method_wrapper(hook)
		if !ok {
			return mw
		}
		mut methods := mw.methods.clone()
		methods[hook] = intercept_call_middleware(w)
		return Middleware{
			name:             mw.name
			local_action:     mw.local_action
			remote_action:    mw.remote_action
			local_event:      mw.local_event
			remote_event:     mw.remote_event
			created:          mw.created
			starting:         mw.starting
			started:          mw.started
			stopping:         mw.stopping
			stopped:          mw.stopped
			service_created:  mw.service_created
			service_starting: mw.service_starting
			service_started:  mw.service_started
			service_stopped:  mw.service_stopped
			service_destroyed: mw.service_destroyed
			create_service:   mw.create_service
			destroy_service:  mw.destroy_service
			hot_reload:       mw.hot_reload
			node_connected:   mw.node_connected
			node_disconnected: mw.node_disconnected
			transporter_send: mw.transporter_send
			transporter_receive: mw.transporter_receive
			transit_send:     mw.transit_send
			transit_receive:  mw.transit_receive
			methods:          methods
		}
	}
}

// call — вызов действия (`call(actionName, params, opts)`).
//
// В JS возвращает `Promise`; здесь — синхронный `!AnyValue`.
pub fn (mut b ServiceBroker) call(action_name string, params Dyn, opts BrokerCallOptions) !AnyValue {
	// Эталон (`references/moleculer/src/service-broker.js:1217`):
	// `if (params === undefined) params = {}; // Backward compatibility`.
	// `null` при этом остаётся `null` и попадает в `ContextFactory.create`
	// как `null` (кейсы 101/103).
	mut call_params := params
	if mut call_params is Undef {
		call_params = Dyn(map[string]Dyn{})
	}
	if b.options.disable_balancer {
		return b.call_without_balancer(action_name, call_params, opts)
	}
	return b.call_with_middlewares(action_name, call_params, opts)
}

// call_with_middlewares — `callWithMiddlewares` (в 0.15.2 — обёртка `call`).
pub fn (mut b ServiceBroker) call_with_middlewares(action_name string, params Dyn, opts BrokerCallOptions) !AnyValue {
	if b.middlewares.hook_count('call') == 0 {
		return b.call_inner(action_name, params, opts)
	}
	st := CallState{
		broker: b
		action: action_name
		params: params
		opts:   opts
	}
	handler := b.middlewares.wrap_method('call', call_state_handler, false)
	mut args := []Dyn{cap: 1}
	args << Dyn(st)
	raw := handler(args)!
	if raw is CallFailure {
		cf := raw as CallFailure
		return cf.err
	}
	if raw is CallResult {
		cr := raw as CallResult
		return any_value(cr.value)
	}
	return any_value(raw)
}

// call_inner_ctx — `call_inner`, возвращающий `CallResult` (значение + контекст).
//
// Нужен `intercept_call_middleware`: эталон вешает `p.ctx = ctx` на промис
// `call()` (`references/moleculer/src/service-broker.js:1269-1272`), а
// перехватчик переносит `result.ctx` на результат обёртки.
fn (mut b ServiceBroker) call_inner_ctx(action_name string, params Dyn, opts BrokerCallOptions) !CallResult {
	if e := opts.ctx {
		mut existing := e
		ep := b.find_next_action_endpoint(action_name, opts.node_id, existing) or {
			res := b.handle_call_error(err, action_name, params, opts)!
			return CallResult{
				value: res.value
				ctx:   existing
			}
		}
		existing.set_endpoint(endpoint_ref(ep))
		unsafe {
			existing.node_id = ep.id
		}
		res := b.dispatch_call(action_name, params, existing, ep, opts)!
		return CallResult{
			value: res.value
			ctx:   existing
		}
	}
	mut call_opts := opts.options
	call_opts.params_cloning = b.options.context_params_cloning
	ep := b.find_next_action_endpoint(action_name, opts.node_id, none) or {
		res := b.handle_call_error(err, action_name, params, opts)!
		return CallResult{
			value: res.value
		}
	}
	mut ctx := context_create(BrokerAPI(b), none, params, call_opts)
	ctx.set_endpoint(endpoint_ref(ep))
	unsafe {
		ctx.node_id = ep.id
	}
	ctx.set_params(params, b.options.context_params_cloning)
	res := b.dispatch_call(action_name, params, &ctx, ep, opts)!
	return CallResult{
		value: res.value
		ctx:   &ctx
	}
}

// call_inner — тело `call()` без middleware.
fn (mut b ServiceBroker) call_inner(action_name string, params Dyn, opts BrokerCallOptions) !AnyValue {
	// Переиспользование контекста (JS `opts.ctx`).
	if e := opts.ctx {
		mut existing := e
		ep := b.find_next_action_endpoint(action_name, opts.node_id, existing) or {
			return b.handle_call_error(err, action_name, params, opts)
		}
		existing.set_endpoint(endpoint_ref(ep))
		unsafe {
			existing.node_id = ep.id
		}
		return b.dispatch_call(action_name, params, existing, ep, opts)
	}

	mut call_opts := opts.options
	call_opts.params_cloning = b.options.context_params_cloning
	ep := b.find_next_action_endpoint(action_name, opts.node_id, none) or {
		return b.handle_call_error(err, action_name, params, opts)
	}
	mut ctx := context_create(BrokerAPI(b), none, params, call_opts)
	ctx.set_endpoint(endpoint_ref(ep))
	unsafe {
		ctx.node_id = ep.id
	}
	ctx.set_params(params, b.options.context_params_cloning)
	return b.dispatch_call(action_name, params, &ctx, ep, opts)
}

// dispatch_call — проверка глубины и выбор локального/удалённого вызова.
fn (mut b ServiceBroker) dispatch_call(action_name string, params Dyn, ctx &Context, ep &Endpoint, opts BrokerCallOptions) !AnyValue {
	if b.options.max_call_level > 0 && ctx.level > b.options.max_call_level {
		mut data := map[string]Dyn{}
		data['requestID'] = Dyn(ctx.id)
		data['action'] = Dyn(action_name)
		data['level'] = Dyn(ctx.level)
		return b.handle_call_error(IError(moleculer_server_error('Max call level reached.',
			500, 'MAX_CALL_LEVEL_REACHED', data)), action_name, params, opts)
	}
	if ep.local {
		b.debug('Call action locally. Action: ${action_name}, RequestID: ${ctx.id}')
		return b.local_call(action_name, params, ctx)
	}
	b.debug('Call action on remote node. Action: ${action_name}, NodeID: ${ep.id}, RequestID: ${ctx.id}')
	return b.remote_call(action_name, params, ctx)
}

// handle_call_error — применяет `options.errorHandler`, если он задан.
fn (b &ServiceBroker) handle_call_error(err IError, action_name string, params Dyn, opts BrokerCallOptions) !AnyValue {
	if h := b.options.error_handler {
		mut info := map[string]Dyn{}
		info['actionName'] = Dyn(action_name)
		info['params'] = params
		info['opts'] = Dyn(0)
		_ = opts
		return h(err, info)
	}
	return err
}

// call_without_balancer — вызов без балансировщика (`callWithoutBalancer`).
pub fn (mut b ServiceBroker) call_without_balancer(action_name string, params Dyn, opts BrokerCallOptions) !AnyValue {
	mut ep := &Endpoint{}
	if e := b.registry.get_action_endpoint_by_node_id(action_name, opts.node_id) {
		ep = e
	} else if list := b.registry.get_action_endpoints(action_name) {
		if first := list.get_first() {
			ep = first
		}
	} else {
		mut data := map[string]Dyn{}
		data['action'] = Dyn(action_name)
		return IError(service_not_found_error(data))
	}

	mut call_opts := opts.options
	call_opts.params_cloning = b.options.context_params_cloning
	mut ctx := context_create(BrokerAPI(b), none, params, call_opts)
	ctx.set_endpoint(endpoint_ref(ep))
	unsafe {
		ctx.node_id = ep.id
	}
	b.debug('Call action on a node. Action: ${action_name}, NodeID: ${ep.id}, RequestID: ${ctx.id}')
	return b.remote_call(action_name, params, &ctx)
}

// local_call — выполнить действие локально (`localCall`).
pub fn (mut b ServiceBroker) local_call(action_name string, params Dyn, ctx &Context) !AnyValue {
	_ = params
	return b.local_call_direct(action_name, ctx)
}

// remote_call — отправить вызов удалённому узлу (`remoteCall`).
pub fn (mut b ServiceBroker) remote_call(action_name string, params Dyn, ctx &Context) !AnyValue {
	return b.remote_call_direct(action_name, params, ctx)
}

// local_call_direct — непосредственный вызов локального обработчика (`_localCall`).
fn (mut b ServiceBroker) local_call_direct(action_name string, ctx &Context) !AnyValue {
	handler := b.local_action_handlers[action_name] or {
		mut data := map[string]Dyn{}
		data['action'] = Dyn(action_name)
		return IError(service_not_found_error(data))
	}
	return handler(ctx)
}

// remote_call_direct — вызов через транзит (`_remoteCall`).
fn (mut b ServiceBroker) remote_call_direct(action_name string, params Dyn, ctx &Context) !AnyValue {
	if t := b.transit {
		mut tt := t
		mut packet := map[string]Dyn{}
		packet['action'] = Dyn(action_name)
		packet['params'] = params
		packet['id'] = Dyn(ctx.id)
		packet['level'] = Dyn(ctx.level)
		packet['nodeID'] = Dyn(ctx.node_id)
		timeout := if b.options.request_timeout > 0 { b.options.request_timeout } else { 0 }
		res := tt.request(ctx.node_id, packet, timeout)!
		return any_value(res['data'] or { Dyn(0) })
	}
	mut data := map[string]Dyn{}
	data['action'] = Dyn(action_name)
	data['nodeID'] = Dyn(ctx.node_id)
	return IError(moleculer_server_error('No transporter. The request cannot be sent.', 500,
		'NO_TRANSPORTER', data))
}

// mcall — мультивызов (`mcall(def)`).
//
// `defs[i].action == ''` → элемент результата `null`-подобный (`Dyn(0)`).
//
// Эталон (`references/moleculer/src/service-broker.js:1405-1438`):
// `const { settled, ...options } = opts` и `this.call(item.action, item.params,
// item.options || options)` — то есть у элемента СВОИ опции целиком заменяют
// общие, а не сливаются с ними. `settled` → `Promise.allSettled`: каждый
// элемент превращается в `{status, value}` / `{status, reason}` и ошибка
// одного вызова не прерывает остальные.
pub fn (mut b ServiceBroker) mcall(defs []CallDefinition, opts CallingOptions) ![]AnyValue {
	return b.mcall_with_settled(defs, opts, false)
}

// mcall_with_settled — состояние allSettled локально для одного вызова.
fn (mut b ServiceBroker) mcall_with_settled(defs []CallDefinition, opts CallingOptions, settled bool) ![]AnyValue {
	mut results := []AnyValue{}
	for def in defs {
		if def.action == '' {
			results << any_value(Dyn(0))
			continue
		}
		mut o := BrokerCallOptions{
			options: def.opts
		}
		o.options.parent_ctx = opts.parent_ctx
		res := b.call(def.action, def.params, o) or {
			if !settled {
				return err
			}
			// `Promise.allSettled` — ошибка одного вызова не прерывает остальные.
			mut item := map[string]Dyn{}
			item['status'] = Dyn('rejected')
			item['reason'] = Dyn(err.msg())
			results << any_value(Dyn(item))
			continue
		}
		if settled {
			mut item := map[string]Dyn{}
			item['status'] = Dyn('fulfilled')
			item['value'] = res.value
			results << any_value(Dyn(item))
			continue
		}
		results << res
	}
	return results
}

// mcall_dyn — эталонный вход `mcall(def, opts)`: массив ИЛИ объект с ключами.
//
// Эталон (`references/moleculer/src/service-broker.js:1405-1438`): массив →
// массив результатов; объект → объект `{имя_ключа: результат}`; всё прочее →
// `MoleculerServerError("Invalid calling definition.", 500, "INVALID_PARAMETERS")`.
// `opts` — карта опций вызова (как в JS) либо готовый `CallingOptions`;
// `settled` вынимается из карты и в опции контекста не попадает.
pub fn (mut b ServiceBroker) mcall_dyn(def Dyn, opts Dyn) !Dyn {
	mut options := CallingOptions{}
	mut settled := false
	if opts is map[string]Dyn {
		settled = as_bool(opts['settled'] or { Dyn(false) })
		options = calling_options_from(opts, CallingOptions{})
	} else if opts is CallingOptions {
		options = opts
	}
	if def is []Dyn {
		mut defs := []CallDefinition{}
		for item in def {
			if item is map[string]Dyn {
				defs << mcall_definition(item, options)
			} else {
				return IError(mcall_invalid_definition_error())
			}
		}
		results := b.mcall_with_settled(defs, options, settled)!
		mut out := []Dyn{cap: results.len}
		for r in results {
			out << r.value
		}
		return Dyn(out)
	}
	if def is map[string]Dyn {
		mut defs := []CallDefinition{}
		mut names := []string{}
		for name, item in def {
			if item is map[string]Dyn {
				defs << mcall_definition(item, options)
				names << name
			} else {
				return IError(mcall_invalid_definition_error())
			}
		}
		results := b.mcall_with_settled(defs, options, settled)!
		mut out := map[string]Dyn{}
		for i, r in results {
			if i < names.len {
				out[names[i]] = r.value
			}
		}
		return Dyn(out)
	}
	return IError(mcall_invalid_definition_error())
}

// mcall_invalid_definition_error — `MoleculerServerError("Invalid calling
// definition.", 500, "INVALID_PARAMETERS")` без `data`.
fn mcall_invalid_definition_error() MoleculerError {
	return moleculer_server_error('Invalid calling definition.', 500, 'INVALID_PARAMETERS',
		map[string]Dyn{})
}

// mcall_definition — элемент `def` → `CallDefinition` (опции элемента заменяют
// общие, как `item.options || options`).
fn mcall_definition(item map[string]Dyn, opts CallingOptions) CallDefinition {
	mut def := CallDefinition{
		action: as_string(item['action'] or { Dyn('') })
		params: item['params'] or { Dyn(Undef{}) }
		opts:   opts
	}
	if raw := item['options'] {
		if raw is map[string]Dyn {
			def.opts = calling_options_from(raw, opts)
		}
	}
	return def
}

// calling_options_from — карта опций вызова → `CallingOptions`.
//
// Известные поля раскладываются по структуре, остальные — в `extra` (в JS
// `ctx.options` — свободный объект, и `toJSON` возвращает его целиком).
// `base` даёт значения, которых в карте нет: эталон для `mcall` берёт
// `item.options || options`, то есть при наличии своих опций общие теряются —
// поэтому `base` передаётся только как «пустой» шаблон.
fn calling_options_from(m map[string]Dyn, base CallingOptions) CallingOptions {
	mut o := CallingOptions{
		parent_ctx:     base.parent_ctx
		params_cloning: base.params_cloning
		extra:          map[string]Dyn{}
	}
	for k, v in m {
		match k {
			'timeout' {
				if !(v is Undef) && !is_null(v) {
					o.timeout = i64(as_int(v))
				}
			}
			'retries' {
				if !(v is Undef) && !is_null(v) {
					o.retries = as_int(v)
				}
			}
			'requestID' {
				if !(v is Undef) && !is_null(v) {
					o.request_id = as_string(v)
				}
			}
			'caller' {
				if !(v is Undef) && !is_null(v) {
					o.caller = as_string(v)
				}
			}
			'tracing' {
				if !(v is Undef) && !is_null(v) {
					o.tracing = as_bool(v)
				}
			}
			'paramsCloning' {
				if !(v is Undef) && !is_null(v) {
					o.params_cloning = as_bool(v)
				}
			}
			'meta' {
				if v is map[string]Dyn {
					o.meta = v.clone()
				}
			}
			'headers' {
				if v is map[string]Dyn {
					o.headers = v.clone()
				}
			}
			'settled' {
				// `settled` — не опция контекста, а флаг `Promise.allSettled`.
			}
			else {
				o.extra[k] = v
			}
		}
	}
	return o
}

// mcall_actions — реализация `BrokerAPI.mcall_actions` (для `ctx.mcall`).
pub fn (mut b ServiceBroker) mcall_actions(defs []CallDefinition, opts CallingOptions) ![]AnyValue {
	return b.mcall(defs, opts)
}

// multi_call — устаревший `multiCall` (0.14); оставлен для совместимости.
pub fn (mut b ServiceBroker) multi_call(defs []CallDefinition, opts CallingOptions) ![]AnyValue {
	return b.mcall(defs, opts)
}

// call_action — реализация `BrokerAPI.call_action` (для `ctx.call`).
pub fn (mut b ServiceBroker) call_action(action_name string, params Dyn, opts CallingOptions) !AnyValue {
	return b.call(action_name, params, BrokerCallOptions{
		options: opts
	})
}

// set_next_request_id — счётчик идентификаторов запросов (`setNextRequestID`).
pub fn (mut b ServiceBroker) set_next_request_id() string {
	b.request_id_counter++
	return '${b.node_id}-${b.request_id_counter}'
}

// create_context — создать контекст (`createContext`).
pub fn (mut b ServiceBroker) create_context(ep Dyn, params Dyn, opts CallingOptions) &Context {
	mut c := context_create(BrokerAPI(b), none, params, opts)
	if ep !is int {
		c.set_endpoint(ep)
	}
	return &c
}

// get_cached_response — получить кэшированный ответ (`getCachedResponse`).
//
// TODO(port): полная логика кэшера (ключи, `cache: true`, meta) — в
// `middlewares_cacher.v`; здесь только чтение по ключу.
pub fn (mut b ServiceBroker) get_cached_response(key string) ?AnyValue {
	if c := b.cacher {
		mut cc := c
		if !cc.is_enabled() {
			return none
		}
		res := cc.get(key) or { return none }
		return res
	}
	return none
}

// enqueue — поставить входящее сообщение в очередь (`_enqueue`).
pub fn (mut b ServiceBroker) enqueue(msg IncomingMessage) {
	b.incoming << msg
}

// enqueue_event — поставить событие в очередь.
pub fn (mut b ServiceBroker) enqueue_event(ctx &Context) {
	unsafe {
		b.enqueue(IncomingMessage{
			kind:   'event'
			sender: ctx.node_id
			ctx:    ctx
			at:     time.now().unix_milli()
		})
	}
}

// poll — обработать накопленные входящие сообщения и middleware-таймеры.
//
// Заменяет таймеры JS: вызывающий сам решает, когда «прокрутить» время.
// Возвращает число обработанных сообщений.
pub fn (mut b ServiceBroker) poll(now_ms i64) !int {
	mut msgs := b.incoming.clone()
	b.incoming = []IncomingMessage{}
	mut count := 0
	for msg in msgs {
		match msg.kind {
			'event' {
				if msg.ctx != unsafe { nil } {
					b.receive_event(msg.ctx)!
				}
			}
			'request' {
				if msg.ctx != unsafe { nil } {
					b.receive_request(msg.ctx)!
				}
			}
			'response' {
				b.receive_response(msg.payload)!
			}
			'ping' {
				b.receive_ping(msg.sender)!
			}
			'pong' {
				b.receive_pong(msg.sender)!
			}
			'heartbeat' {
				b.receive_heartbeat(msg.sender, msg.payload)!
			}
			'discover' {
				b.discover_node(msg.sender)!
			}
			'info' {
				b.process_node_info(msg.payload)!
			}
			else {}
		}
		count++
	}
	if mut t := b.transit {
		t.poll(now_ms)
	}
	return count
}

// ── События (раздел 4) ────────────────────────────────────────────────────

// emit — отправить событие (`emit(eventName, payload, opts)`).
//
// Сбалансированное событие: по одному обработчику на группу. Локальные
// вызываются сразу, удалённые уходят в транзит.
pub fn (mut b ServiceBroker) emit(event_name string, payload Dyn, opts BrokerEmitOptions) !AnyValue {
	mut ctx := context_create(BrokerAPI(b), none, payload, CallingOptions{
		meta:      opts.meta
		headers:   opts.headers
		parent_ctx: opts.parent_ctx or { unsafe { nil } }
		tracing:   opts.tracing
	})
	ctx.event_name = event_name
	ctx.event_type = 'emit'
	ctx.event_groups = opts.groups.clone()
	ctx.need_ack = opts.need_ack

	if event_name.starts_with('$') {
		b.local_bus.emit(event_name, payload)
		return any_value(Dyn(true))
	}

	if !b.options.disable_balancer {
		mut local_err := ?IError(none)
		mut remote := []Dyn{}
		mut groups_for_remote := [][]string{}
		for be in b.registry.events.get_balanced_endpoints(event_name, opts.groups, Dyn(&ctx)) {
			if be.endpoint.local {
				mut ectx := ctx.copy(Dyn(be.endpoint))
				res := b.call_event_handler(event_name, be.group, &ectx) or {
					if local_err == none {
						local_err = err
					}
					continue
				}
				_ = res
			} else {
				// JS копит группы по узлу (`groupedEP`), чтобы не слать
				// по пакету на каждую группу.
				id := be.endpoint.id
				mut idx := -1
				for i, ep in remote {
					if endpoint_id(ep) == id {
						idx = i
						break
					}
				}
				if idx >= 0 {
					groups_for_remote[idx] << be.group
				} else {
					remote << Dyn(be.endpoint)
					groups_for_remote << [be.group]
				}
			}
		}
		if t := b.transit {
			mut tt := t
			for i, ep in remote {
				mut ectx := ctx.copy(ep)
				ectx.event_groups = groups_for_remote[i]
				tt.send_event(mut ectx)!
			}
		}
		if e := local_err {
			if opts.throw_error {
				return e
			}
		}
		return any_value(Dyn(true))
	}

	// disableBalancer: событие уходит только в транспорт.
	mut groups := opts.groups.clone()
	if groups.len == 0 {
		groups = b.get_event_groups(event_name)
	}
	if groups.len == 0 {
		return any_value(Dyn(true))
	}
	ctx.event_groups = groups
	if t := b.transit {
		mut tt := t
		mut ectx := ctx
		tt.send_event(mut ectx)!
	}
	return any_value(Dyn(true))
}

// broadcast — широковещательное событие (`broadcast`).
pub fn (mut b ServiceBroker) broadcast(event_name string, payload Dyn, opts BrokerEmitOptions) !AnyValue {
	mut ctx := context_create(BrokerAPI(b), none, payload, CallingOptions{
		meta:      opts.meta
		headers:   opts.headers
		parent_ctx: opts.parent_ctx or { unsafe { nil } }
	})
	ctx.event_name = event_name
	ctx.event_type = 'broadcast'
	ctx.event_groups = opts.groups.clone()

	if event_name.starts_with('$') {
		b.local_bus.emit(event_name, payload)
		return any_value(Dyn(true))
	}

	if !b.options.disable_balancer {
		mut groups := opts.groups.clone()
		if groups.len == 0 {
			groups = b.get_event_groups(event_name)
		}
		mut remote := []Dyn{}
		for ep in b.registry.events.all_endpoints(event_name, groups) {
			if ep.local {
				continue
			}
			remote << Dyn(ep)
		}
		if t := b.transit {
			mut tt := t
			for ep in remote {
				mut ectx := ctx.copy(ep)
				tt.send_event(mut ectx)!
			}
		}
		b.broadcast_local(event_name, payload, opts)!
		return any_value(Dyn(true))
	}

	mut groups := opts.groups.clone()
	if groups.len == 0 {
		groups = b.get_event_groups(event_name)
	}
	if groups.len == 0 {
		return any_value(Dyn(true))
	}
	// disableBalancer: в JS событие уходит каждому эндпоинту выбранных групп
	// с `eventGroups = groups` (`src/service-broker.js:1588-1604`).
	if t := b.transit {
		mut tt := t
		for ep in b.registry.events.all_endpoints(event_name, groups) {
			if ep.local {
				continue
			}
			mut ectx := ctx.copy(Dyn(ep))
			ectx.event_groups = groups
			tt.send_event(mut ectx)!
		}
	}
	return any_value(Dyn(true))
}

// broadcast_local — событие только локальным обработчикам (`broadcastLocal`).
pub fn (mut b ServiceBroker) broadcast_local(event_name string, payload Dyn, opts BrokerEmitOptions) !AnyValue {
	mut ctx := context_create(BrokerAPI(b), none, payload, CallingOptions{
		meta:      opts.meta
		headers:   opts.headers
		parent_ctx: opts.parent_ctx or { unsafe { nil } }
	})
	ctx.event_name = event_name
	ctx.event_type = 'broadcastLocal'
	ctx.event_groups = opts.groups.clone()

	if event_name.starts_with('$') {
		b.local_bus.emit(event_name, payload)
		return any_value(Dyn(true))
	}
	b.emit_local_services(&ctx) or {
		if opts.throw_error {
			return err
		}
		b.error('Error in event handler: ${err.msg()}')
	}
	return any_value(Dyn(true))
}

// broadcast_local_services — `broadcastLocalServices(ctx)`.
pub fn (mut b ServiceBroker) broadcast_local_services(ctx &Context) !AnyValue {
	b.registry.events.emit_local_services(ctx)!
	return any_value(Dyn(true))
}

// emit_local_services — `emitLocalServices(ctx)`.
pub fn (mut b ServiceBroker) emit_local_services(ctx &Context) !AnyValue {
	b.registry.events.emit_local_services(ctx)!
	return any_value(Dyn(true))
}

// call_event_handler — вызвать локальный обработчик события с учётом группы.
fn (mut b ServiceBroker) call_event_handler(event_name string, group string, ctx &Context) !AnyValue {
	for list in b.registry.events.events {
		if list.name != event_name {
			continue
		}
		if group != '' && list.group != group {
			continue
		}
		for ep in list.endpoints {
			if !ep.local {
				continue
			}
			handler, has_handler := b.registry.events.handler_for(list, ep)
			if !has_handler {
				continue
			}
			return handler(ctx)
		}
	}
	return any_value(Dyn(0))
}

// emit_simple — общая отправка события (`_emit`).
pub fn (mut b ServiceBroker) emit_simple(event_name string, payload Dyn, opts BrokerEmitOptions) !AnyValue {
	return b.emit(event_name, payload, opts)
}

// get_event_groups — группы события (`getEventGroups`).
pub fn (b &ServiceBroker) get_event_groups(event_name string) []string {
	return b.registry.events.groups_for(event_name)
}

// has_event_listener — есть ли обработчики события (`hasEventListener`).
pub fn (b &ServiceBroker) has_event_listener(event_name string) bool {
	return b.registry.events.all_endpoints(event_name, []string{}).len > 0
}

// get_event_listeners — эндпоинты события (`getEventListeners`).
pub fn (b &ServiceBroker) get_event_listeners(event_name string) []&Endpoint {
	return b.registry.events.all_endpoints(event_name, []string{})
}

// emit_event — реализация `BrokerAPI.emit_event` (для `ctx.emit`).
pub fn (mut b ServiceBroker) emit_event(event_name string, data Dyn, opts EmitOptions) !AnyValue {
	return b.emit(event_name, data, BrokerEmitOptions{
		groups:     opts.groups
		meta:       opts.meta
		headers:    opts.headers
		need_ack:   opts.need_ack
	})
}

// broadcast_event — реализация `BrokerAPI.broadcast_event` (для `ctx.broadcast`).
pub fn (mut b ServiceBroker) broadcast_event(event_name string, data Dyn, opts EmitOptions) !AnyValue {
	return b.broadcast(event_name, data, BrokerEmitOptions{
		groups:     opts.groups
		meta:       opts.meta
		headers:    opts.headers
	})
}

// ── Поиск эндпоинтов и ожидание сервисов (раздел 7) ───────────────────────

// find_next_action_endpoint — выбрать эндпоинт для вызова (`findNextActionEndpoint`).
//
// `action` может быть уже эндпоинтом (тогда он возвращается как есть).
pub fn (mut b ServiceBroker) find_next_action_endpoint(action string, node_id string, ctx ?&Context) !&Endpoint {
	if node_id != '' {
		ep := b.registry.get_action_endpoint_by_node_id(action, node_id) or {
			b.warn("Service '${action}' is not found on '${node_id}' node.")
			mut data := map[string]Dyn{}
			data['action'] = Dyn(action)
			data['nodeID'] = Dyn(node_id)
			return IError(service_not_found_error(data))
		}
		return ep
	}
	list := b.registry.get_action_endpoints(action) or {
		b.warn("Service '${action}' is not registered.")
		mut data := map[string]Dyn{}
		data['action'] = Dyn(action)
		return IError(service_not_found_error(data))
	}
	mut c := &Context{}
	if p := ctx {
		c = p
	}
	ep := list.next(Dyn(c)) or {
		b.warn("Service '${action}' is not available.")
		mut data := map[string]Dyn{}
		data['action'] = Dyn(action)
		return IError(service_not_available_error(data))
	}
	return ep
}

// get_action_endpoints — список эндпоинтов действия (`getActionEndpoints`).
pub fn (b &ServiceBroker) get_action_endpoints(action_name string) ?&EndpointList {
	return b.registry.get_action_endpoints(action_name)
}

// get_local_action_endpoint — эндпоинт действия только среди локальных
// (`_getLocalActionEndpoint`).
pub fn (b &ServiceBroker) get_local_action_endpoint(action_name string, ctx ?&Context) !&Endpoint {
	_ = ctx
	list := b.registry.get_action_endpoints(action_name) or {
		b.warn("Service '${action_name}' is not registered locally.")
		mut data := map[string]Dyn{}
		data['action'] = Dyn(action_name)
		data['nodeID'] = Dyn(b.node_id)
		return IError(service_not_found_error(data))
	}
	if !list.has_local() {
		b.warn("Service '${action_name}' is not registered locally.")
		mut data := map[string]Dyn{}
		data['action'] = Dyn(action_name)
		data['nodeID'] = Dyn(b.node_id)
		return IError(service_not_found_error(data))
	}
	ep := list.next_local(Dyn(0)) or {
		b.warn("Service '${action_name}' is not available locally.")
		mut data := map[string]Dyn{}
		data['action'] = Dyn(action_name)
		return IError(service_not_available_error(data))
	}
	return ep
}

// wait_for_services_dyn — ждать готовности сервисов по эталонному входу
// (`waitForServices`: строка, plain-объект `{name, version}` с одиночной или
// множественной версией, массив таких элементов).
pub fn (mut b ServiceBroker) wait_for_services_dyn(service Dyn, timeout i64, interval i64) !WaitForServicesResult {
	groups := wait_for_services_groups(service)
	if groups.len == 0 {
		return WaitForServicesResult{}
	}
	mut labels := []string{}
	for g in groups {
		if g.names.len > 1 {
			labels << g.names.join(' OR ')
		} else {
			labels << g.names[0]
		}
	}
	b.info("Waiting for service(s) '${labels.join(', ')}'...")

	mut step := interval
	if step <= 0 {
		step = b.options.dependency_interval
	}
	if step <= 0 {
		step = 1000
	}

	start := time.now().unix_milli()
	for {
		mut statuses := []WaitForServicesStatus{}
		mut group_ready := []bool{}
		mut all_ready := true
		for g in groups {
			mut any := false
			for n in g.names {
				avail := b.registry.has_service_any_node(n)
				statuses << WaitForServicesStatus{
					name:      n
					available: avail
				}
				if avail {
					any = true
				}
			}
			group_ready << any
			if !any {
				all_ready = false
			}
		}
		mut names := []string{}
		mut available := []string{}
		mut unavailable := []string{}
		for st in statuses {
			names << st.name
			if st.available {
				available << st.name
			} else {
				unavailable << st.name
			}
		}
		if all_ready {
			b.info("Service(s) '${available.join(', ')}' are available.")
			return WaitForServicesResult{
				services: names
				statuses: statuses
			}
		}
		b.debug('${available.len} (${available.join(', ')}) of ${groups.len} services are available. ${unavailable.len} (${unavailable.join(', ')}) are still unavailable. Waiting further...')
		if timeout > 0 && time.now().unix_milli() - start > timeout {
			mut data := map[string]Dyn{}
			data['services'] = Dyn(names)
			mut raw_statuses := []Dyn{}
			for st in statuses {
				mut m := map[string]Dyn{}
				m['name'] = Dyn(st.name)
				m['available'] = Dyn(st.available)
				raw_statuses << Dyn(m)
			}
			data['statuses'] = Dyn(raw_statuses)
			return IError(moleculer_server_error('Services waiting is timed out.', 500,
				'WAITFOR_SERVICES', data))
		}
		time.sleep(step * time.millisecond)
	}
}

// wait_for_services — ждать готовности сервисов (`waitForServices`).
//
// В JS — рекурсивный `setTimeout(check, interval)`; здесь — синхронный цикл с
// `time.sleep`. `timeout == 0` означает «ждать бесконечно» (в JS это
// `options.dependencyTimeout`, по умолчанию 0).
//
// Принимает уже готовые полные имена (как `Service.dependencies`); для
// объектной формы и массивов версий — `wait_for_services_dyn`.
pub fn (mut b ServiceBroker) wait_for_services(names []string, timeout i64, interval i64) !WaitForServicesResult {
	mut wanted := []string{}
	for n in names {
		if n == '' {
			continue
		}
		if !(n in wanted) {
			wanted << n
		}
	}
	if wanted.len == 0 {
		return WaitForServicesResult{}
	}
	return b.wait_for_services_dyn(Dyn(wanted), timeout, interval)
}

// wait_for_services_ready — ждать, пока все сервисы готовы (`waitForServicesReady`).
pub fn (mut b ServiceBroker) wait_for_services_ready(timeout i64) !WaitForServicesResult {
	mut names := []string{}
	for svc in b.services {
		names << svc.full_name
	}
	return b.wait_for_services(names, timeout, b.options.dependency_interval)
}

// ── Реестр и транзит (раздел 5) ───────────────────────────────────────────

// transit_message — обработка входящего сообщения транспорта (`transitMessage`).
pub fn (mut b ServiceBroker) transit_message(cmd string, packet map[string]Dyn) ! {
	sender := as_string(packet['sender'] or { Dyn('') })
	match cmd {
		'event' {
			mut ctx := context_create(BrokerAPI(b), none, packet['payload'] or { Dyn(0) },
				CallingOptions{})
			ctx.event_name = as_string(packet['event'] or { Dyn('') })
			ctx.event_type = if as_bool(packet['broadcast'] or { Dyn(false) }) {
				'broadcast'
			} else {
				'emit'
			}
			ctx.event_groups = as_string_list(packet['groups'] or { Dyn(0) })
			ctx.node_id = sender
			ctx.id = as_string(packet['requestID'] or { Dyn('') })
			ctx.level = as_int(packet['level'] or { Dyn(1) })
			b.receive_event(&ctx)!
		}
		'req' {
			mut ctx := context_create(BrokerAPI(b), none, packet['params'] or { Dyn(0) },
				CallingOptions{})
			ctx.id = as_string(packet['id'] or { Dyn('') })
			ctx.node_id = sender
			ctx.level = as_int(packet['level'] or { Dyn(1) })
			ctx.action = Dyn(as_string(packet['action'] or { Dyn('') }))
			b.receive_request(&ctx)!
		}
		'res' {
			b.receive_response(packet)!
		}
		'ping' {
			b.receive_ping(sender)!
		}
		'pong' {
			b.receive_pong(sender)!
		}
		'heartbeat' {
			b.receive_heartbeat(sender, packet)!
		}
		'discover' {
			b.discover_node(sender)!
		}
		'disconnect' {
			b.on_node_disconnected(sender, false)!
		}
		'info' {
			b.process_node_info(packet)!
		}
		else {
			b.warn('Unknown transit message: ${cmd}')
		}
	}
}

// receive_event — обработать входящее событие (`receiveEvent`).
pub fn (mut b ServiceBroker) receive_event(ctx &Context) ! {
	b.emit_local_services(ctx)!
}

// receive_request — обработать входящий запрос (`receiveRequest`).
//
// Результат складывается в `responses[ctx.id]` — в JS ответ уходит обратно
// через транзит; здесь он доступен вызывающей стороне.
pub fn (mut b ServiceBroker) receive_request(ctx &Context) ! {
	action_name := as_string(ctx.action or { Dyn('') })
	mut res := map[string]Dyn{}
	res['id'] = Dyn(ctx.id)
	res['sender'] = Dyn(b.node_id)
	if action_name == '' {
		res['success'] = Dyn(false)
		res['error'] = Dyn('Unknown action')
		b.responses[ctx.id] = res
		return
	}
	answer := b.local_call_direct(action_name, ctx) or {
		res['success'] = Dyn(false)
		res['error'] = Dyn(err.msg())
		b.responses[ctx.id] = res
		return
	}
	res['success'] = Dyn(true)
	res['data'] = answer.value
	b.responses[ctx.id] = res
}

// receive_response — обработать входящий ответ (`receiveResponse`).
pub fn (mut b ServiceBroker) receive_response(packet map[string]Dyn) ! {
	id := as_string(packet['id'] or { Dyn('') })
	if id == '' {
		return
	}
	b.responses[id] = packet
	mut rest := []string{}
	for r in b.pending_requests {
		if r != id {
			rest << r
		}
	}
	b.pending_requests = rest
}

// send_ping — отправить ping узлу (`sendPing`).
pub fn (mut b ServiceBroker) send_ping(node_id string) ! {
	if t := b.transit {
		mut tt := t
		mut packet := map[string]Dyn{}
		packet['sender'] = Dyn(b.node_id)
		packet['target'] = Dyn(node_id)
		packet['time'] = Dyn(time.now().unix_milli())
		tt.send('ping', packet)!
		return
	}
	// Без транспорта — локальный pong.
	b.local_bus.emit('$node.pong', Dyn(node_id))
}

// send_pong — ответить на ping (`sendPong`).
pub fn (mut b ServiceBroker) send_pong(payload map[string]Dyn) ! {
	target := as_string(payload['sender'] or { Dyn('') })
	time_val := as_i64(payload['time'] or { Dyn(i64(0)) })
	if t := b.transit {
		mut tt := t
		mut packet := map[string]Dyn{}
		packet['sender'] = Dyn(b.node_id)
		packet['target'] = Dyn(target)
		packet['time'] = Dyn(time_val)
		packet['arrived'] = Dyn(time.now().unix_milli())
		tt.send('pong', packet)!
		return
	}
	b.local_bus.emit('$node.pong', Dyn(target))
}

// receive_ping — обработать ping (`receivePing`).
pub fn (mut b ServiceBroker) receive_ping(sender string) ! {
	mut payload := map[string]Dyn{}
	payload['sender'] = Dyn(sender)
	payload['time'] = Dyn(time.now().unix_milli())
	b.send_pong(payload)!
}

// receive_pong — обработать pong (`receivePong`).
pub fn (mut b ServiceBroker) receive_pong(sender string) ! {
	b.local_bus.emit('$node.pong', Dyn(sender))
}

// receive_pong_payload — обработать PONG-пакет (`Transit.processPong`).
//
// Эталон (`references/moleculer/src/transit.js:1445-1457`) считает
// `elapsedTime = now - time`, `timeDiff = round(now - arrived - elapsedTime/2)`
// и вещает `$node.pong` с `{nodeID, elapsedTime, timeDiff, id}`.
pub fn (mut b ServiceBroker) receive_pong_payload(payload map[string]Dyn) ! {
	now := time.now().unix_milli()
	sender := as_string(payload['sender'] or { Dyn('') })
	sent := as_i64(payload['time'] or { Dyn(i64(0)) })
	arrived := as_i64(payload['arrived'] or { Dyn(i64(0)) })
	elapsed := now - sent
	time_diff := i64(f64(now - arrived) - f64(elapsed) / 2.0 + 0.5)
	mut pong := map[string]Dyn{}
	pong['nodeID'] = Dyn(sender)
	pong['elapsedTime'] = Dyn(elapsed)
	pong['timeDiff'] = Dyn(time_diff)
	if id := payload['id'] {
		pong['id'] = id
	}
	b.local_bus.emit('$node.pong', Dyn(pong))
}

// PingState — накопленные ответы на ping (`ping(nodeID, timeout)`).
//
// В JS `ping` возвращает промис, который ждёт `$node.pong` или таймаут. В V
// ожидания нет, поэтому вызов разделён: `ping_start` подписывается на шину и
// отправляет PING, `ping_result` забирает накопленное (недошедшие узлы —
// `null`, как при таймауте).
@[heap]
pub struct PingState {
pub mut:
	node_ids []string
	pongs    map[string]Dyn
	pending  []string
	single      bool
	listener_id int
}

// PingBox — кучный бокс, чтобы замыкание шины мутировало состояние.
@[heap]
struct PingBox {
mut:
	state &PingState
}

// ping_start — отправить PING узлам и начать сбор ответов.
pub fn (mut b ServiceBroker) ping_start(node_ids []string) !&PingState {
	mut ids := []string{}
	for id in node_ids {
		if id != '' && !(id in ids) {
			ids << id
		}
	}
	mut single := true
	if ids.len == 0 {
		// Все доступные узлы, кроме локального.
		single = false
		mut params := map[string]Dyn{}
		params['onlyAvailable'] = Dyn(true)
		for node in b.registry.get_node_list(params) {
			m := as_map(node)
			node_id := as_string(m['id'] or { Dyn('') })
			if node_id != b.node_id && node_id != '' && !(node_id in ids) {
				ids << node_id
			}
		}
	} else if ids.len > 1 {
		single = false
	}

	mut state := &PingState{
		node_ids: ids
		single:   single
	}
	for id in ids {
		state.pongs[id] = null_value()
		state.pending << id
	}
	if ids.len == 0 {
		return state
	}
	if t := b.transit {
		if !t.is_connected() {
			return state
		}
	} else {
		return state
	}

	box := &PingBox{
		state: state
	}
	state.listener_id = b.local_bus.on_id('$node.pong', fn [box] (ctx &Context) !AnyValue {
		mut bb := box
		pong := ctx.params
		if pong is map[string]Dyn {
			// Карту нельзя ни присвоить из смарткаста (`cannot copy map`),
			// ни прогнать через `as_map` внутри него (cgen зовёт
			// `as_map(map)` — «incompatible type for argument 1»), поэтому
			// ключ читается напрямую, а в `pongs` кладётся исходный `Dyn`.
			id := as_string(pong['nodeID'] or { Dyn('') })
			if id in bb.state.pending {
				mut st := bb.state
				st.pongs[id] = ctx.params
				mut rest := []string{}
				for p in bb.state.pending {
					if p != id {
						rest << p
					}
				}
				st.pending = rest
			}
		}
		return any_value(Dyn(true))
	})
	for id in ids {
		mut packet := map[string]Dyn{}
		packet['sender'] = Dyn(b.node_id)
		packet['target'] = Dyn(id)
		packet['time'] = Dyn(time.now().unix_milli())
		packet['id'] = Dyn(b.generate_uid())
		if t := b.transit {
			mut tt := t
			tt.send('ping', packet) or {
				b.local_bus.off_id('$node.pong', state.listener_id)
				return err
			}
		}
	}
	return state
}

// ping_result — забрать накопленные ответы и снять подписку.
pub fn (mut b ServiceBroker) ping_result(state &PingState) map[string]Dyn {
	b.local_bus.off_id('$node.pong', state.listener_id)
	mut res := map[string]Dyn{}
	for id in state.node_ids {
		res[id] = state.pongs[id] or { null_value() }
	}
	return res
}

// ping_one_result — ответ для одиночного узла (`null` при таймауте).
pub fn (mut b ServiceBroker) ping_one_result(state &PingState) Dyn {
	res := b.ping_result(state)
	if state.node_ids.len == 0 {
		return null_value()
	}
	return res[state.node_ids[0]] or { null_value() }
}

// send_heartbeat — отправить heartbeat (`sendHeartbeat`).
pub fn (mut b ServiceBroker) send_heartbeat() ! {
	if d := b.registry.discoverer {
		mut dd := d
		dd.send_heartbeat()!
		return
	}
	if t := b.transit {
		mut tt := t
		mut packet := map[string]Dyn{}
		packet['sender'] = Dyn(b.node_id)
		packet['time'] = Dyn(time.now().unix_milli())
		packet['cpu'] = Dyn(0)
		tt.send('heartbeat', packet)!
	}
}

// receive_heartbeat — обработать heartbeat (`receiveHeartbeat`).
pub fn (mut b ServiceBroker) receive_heartbeat(sender string, payload map[string]Dyn) ! {
	if d := b.registry.discoverer {
		mut dd := d
		dd.heartbeat_received(sender, payload)!
		return
	}
	if node := b.registry.get_node(sender) {
		mut n := node
		n.last_heartbeat_time = int(time.now().unix_milli())
		n.available = true
	}
}

// discover_node — запросить информацию об узле (`discoverNode`).
pub fn (mut b ServiceBroker) discover_node(node_id string) ! {
	if d := b.registry.discoverer {
		mut dd := d
		dd.discover_node(node_id)!
		return
	}
	if t := b.transit {
		mut tt := t
		mut packet := map[string]Dyn{}
		packet['sender'] = Dyn(b.node_id)
		packet['target'] = Dyn(node_id)
		tt.send('discover', packet)!
	}
}

// discover_all_nodes — запросить все узлы (`discoverAllNodes`).
pub fn (mut b ServiceBroker) discover_all_nodes() ! {
	if d := b.registry.discoverer {
		mut dd := d
		dd.discover_all_nodes()!
	}
}

// send_node_info — отправить информацию об узле (`sendNodeInfo`).
pub fn (mut b ServiceBroker) send_node_info() ! {
	if d := b.registry.discoverer {
		mut dd := d
		dd.send_local_node_info('')!
		return
	}
	if t := b.transit {
		mut tt := t
		tt.send('info', b.registry.get_local_node_info())!
	}
}

// on_node_connected — узел подключился (`onNodeConnected`).
pub fn (mut b ServiceBroker) on_node_connected(node &Node) ! {
	b.info("Node '${node.id}' connected.")
	b.local_bus.emit('$node.connected', Dyn(node.id))
	b.middlewares.call_handlers('node_connected', Dyn(node.id), false)!
}

// on_node_disconnected — узел отключился (`onNodeDisconnected`).
pub fn (mut b ServiceBroker) on_node_disconnected(node_id string, unexpected bool) ! {
	b.info("Node '${node_id}' disconnected.")
	mut data := map[string]Dyn{}
	data['nodeID'] = Dyn(node_id)
	data['unexpected'] = Dyn(unexpected)
	b.local_bus.emit('$node.disconnected', Dyn(data))
	b.middlewares.call_handlers('node_disconnected', Dyn(data), false)!
	b.registry.unregister_services_by_node(node_id)
}

// process_node_info — применить информацию об узле (`processNodeInfo`).
pub fn (mut b ServiceBroker) process_node_info(payload map[string]Dyn) ! {
	b.registry.process_node_info(payload)!
}

// ── Информация (раздел 8) ─────────────────────────────────────────────────

// get_node_info — информация об узле (`getNodeInfo`).
pub fn (mut b ServiceBroker) get_node_info(node_id string) ?map[string]Dyn {
	return b.registry.get_node_info(node_id)
}

// get_health_status — состояние узла (`getHealthStatus`).
pub fn (b &ServiceBroker) get_health_status() NodeHealthStatus {
	_ = b
	return get_health_status()
}

// get_cpu_usage — текущая загрузка CPU (`getCpuUsage`).
pub fn (b &ServiceBroker) cpu_usage() f64 {
	_ = b
	usage := get_cpu_usage_default() or { return 0.0 }
	return usage.avg
}

// generate_uid — сгенерировать идентификатор (`generateUid`).
pub fn (mut b ServiceBroker) generate_uid() string {
	if g := b.options.uid_generator {
		return g(Dyn(b))
	}
	b.uid_counter++
	return generate_token()
}

// node_id_str — реализация `BrokerAPI.node_id_str`.
pub fn (b &ServiceBroker) node_id_str() string {
	return b.node_id
}

// max_call_level — реализация `BrokerAPI.max_call_level`.
pub fn (b &ServiceBroker) max_call_level() int {
	return b.options.max_call_level
}

// dependency_timeout — реализация `ServiceBrokerAPI.dependency_timeout`.
pub fn (b &ServiceBroker) dependency_timeout() i64 {
	return b.options.dependency_timeout
}

// dependency_interval — реализация `ServiceBrokerAPI.dependency_interval`.
pub fn (b &ServiceBroker) dependency_interval() i64 {
	return b.options.dependency_interval
}

// is_metrics_enabled — включены ли метрики (`isMetricsEnabled`).
pub fn (b &ServiceBroker) is_metrics_enabled() bool {
	if m := b.metrics {
		return m.is_enabled()
	}
	return b.options.metrics.enabled
}

// metric_set — записать метрику брокера через доступный шов.
//
// Эталон пишет через `this.metrics.set(name, value)`; в порту метрики могут
// быть подключены либо фейком `MetricsAPI`, либо ленивым `MetricRegistry`.
fn (mut b ServiceBroker) metric_set(name string, value Dyn) {
	if m := b.metrics {
		mut mm := m
		mm.set(name, value, map[string]Dyn{})
		return
	}
	if !b.options.metrics.enabled {
		return
	}
	if !b.metrics_ready {
		b.register_moleculer_metrics()
	}
	b.metric_registry.set(name, value, map[string]Dyn{}, 0) or {}
}

// set_local_services_metric — обновить `moleculer.broker.local.services.total`.
//
// Эталон (`references/moleculer/src/service-broker.js:983-986`) вызывает это
// после `destroyService`, `createService` и `stop`.
pub fn (mut b ServiceBroker) set_local_services_metric() {
	b.metric_set(moleculer_broker_local_services_total, Dyn(f64(b.services.len)))
}

// is_tracing_enabled — включён ли трейсинг (`isTracingEnabled`).
pub fn (b &ServiceBroker) is_tracing_enabled() bool {
	return b.options.tracing.enabled
}

// register_moleculer_metrics — `registerMoleculerMetrics()`.
//
// Регистрирует метрики узла и брокера: три info (`moleculer.node.type` =
// `"nodejs"`, версии Moleculer и протокола) и четыре gauge (namespace,
// started, число локальных сервисов и middleware) — все с нулём, кроме
// namespace (эталон `references/moleculer/src/service-broker.js:436-495`).
//
// Реестр создаётся при первом вызове: в JS он живёт с конструктора, но у
// брокера без метрик этот метод выходит сразу, и держать реестр незачем.
pub fn (mut b ServiceBroker) register_moleculer_metrics() {
	if !b.is_metrics_enabled() {
		return
	}
	if !b.metrics_ready {
		b.metric_registry = new_metric_registry(b.node_id, MetricRegistryOptions{
			enabled: b.options.metrics.enabled
		})
		b.metrics_ready = true
	}
	mut info := b.metric_registry.register_info(MetricBaseOptions{
		name:        moleculer_node_type
		description: 'Moleculer implementation type'
	}) or {
		return
	}
	info.set_any(Dyn('nodejs'), map[string]Dyn{}, 0)
	mut ver := b.metric_registry.register_info(MetricBaseOptions{
		name:        moleculer_node_versions_moleculer
		description: 'Moleculer version number'
	}) or {
		return
	}
	ver.set_any(Dyn(broker_moleculer_version), map[string]Dyn{}, 0)
	mut proto := b.metric_registry.register_info(MetricBaseOptions{
		name:        moleculer_node_versions_protocol
		description: 'Moleculer protocol version'
	}) or {
		return
	}
	proto.set_any(Dyn(broker_protocol_version), map[string]Dyn{}, 0)
	mut ns := b.metric_registry.register_info(MetricBaseOptions{
		name:        moleculer_broker_namespace
		description: 'Moleculer namespace'
	}) or {
		return
	}
	ns.set_any(Dyn(b.namespace), map[string]Dyn{}, 0)
	for def in [
		MetricBaseOptions{
			name:        moleculer_broker_started
			description: 'ServiceBroker started'
		},
		MetricBaseOptions{
			name:        moleculer_broker_local_services_total
			description: 'Number of local services'
		},
		MetricBaseOptions{
			name:        moleculer_broker_middlewares_total
			description: 'Number of local middlewares'
		},
	] {
		mut g := b.metric_registry.register_gauge(def) or { continue }
		g.set_any(Dyn(0.0), map[string]Dyn{}, 0)
	}
}

// ── Вспомогательные функции брокера ───────────────────────────────────────

// endpoint_ref — эндпоинт в виде Dyn-карты (контекст хранит его как Dyn).
fn endpoint_ref(ep &Endpoint) Dyn {
	mut m := map[string]Dyn{}
	m['id'] = Dyn(ep.id)
	m['local'] = Dyn(ep.local)
	m['nodeID'] = Dyn(ep.node.id)
	return Dyn(m)
}

// broker_health_snapshot — снимок здоровья узла (свободная функция, чтобы не
// путалась с методом `get_health_status`).
pub fn broker_health_snapshot() NodeHealthStatus {
	return get_health_status()
}

// as_i64 — приведение Dyn к i64.
fn as_i64(v Dyn) i64 {
	if v is i64 {
		return v
	}
	if v is int {
		return i64(v)
	}
	if v is f64 {
		return i64(v)
	}
	return 0
}

// ── Адаптер `ServiceBrokerAPI` ─────────────────────────────────────────────

// BrokerServiceAdapter — реализация `ServiceBrokerAPI` для сервисов.
//
// В JS сервис держит ссылку на брокер и обращается к нему напрямую; в V
// интерфейс `ServiceBrokerAPI` требует метод `node_id()`, поэтому поле
// `node_id` брокера закрыто адаптером.
@[heap]
pub struct BrokerServiceAdapter {
pub mut:
	broker &ServiceBroker = unsafe { nil }
}

// node_id — идентификатор узла.
pub fn (a &BrokerServiceAdapter) node_id() string {
	return a.broker.node_id
}

// get_logger — логгер сервиса.
pub fn (a &BrokerServiceAdapter) get_logger(name string, bindings map[string]Dyn) Dyn {
	mut bb := map[string]Dyn{}
	for k, v in bindings {
		bb[k] = v
	}
	bb['svc'] = Dyn(name)
	return Dyn(a.broker.get_logger(name, bb))
}

// dependency_timeout — таймаут ожидания зависимостей.
pub fn (a &BrokerServiceAdapter) dependency_timeout() i64 {
	return a.broker.options.dependency_timeout
}

// dependency_interval — интервал опроса зависимостей.
pub fn (a &BrokerServiceAdapter) dependency_interval() i64 {
	return a.broker.options.dependency_interval
}

// call_middleware_hook_sync — синхронный хук middleware для сервиса.
//
// TODO(port): в JS здесь `middlewares.callSyncHandlers(hook, ...)`; в V
// синхронных хуков сервисов пока нет.
pub fn (a &BrokerServiceAdapter) call_middleware_hook_sync(hook string, svc Dyn, schema Dyn) {
	_ = hook
	_ = svc
	_ = schema
}

// call_middleware_hook — хук middleware для сервиса.
pub fn (mut a BrokerServiceAdapter) call_middleware_hook(hook string, svc Dyn, reverse bool) ! {
	a.broker.middlewares.call_service_handlers(hook, svc, reverse)!
}

// add_local_service — добавить сервис в список локальных.
pub fn (mut a BrokerServiceAdapter) add_local_service(svc &Service) ! {
	mut b := a.broker
	b.add_local_service(svc)!
}

// register_local_service — зарегистрировать сервис в реестре.
pub fn (mut a BrokerServiceAdapter) register_local_service(svc &Service) ! {
	mut b := a.broker
	b.register_local_service(svc)!
}

// wait_for_services — ожидание сервисов.
pub fn (mut a BrokerServiceAdapter) wait_for_services(names []string, timeout i64, interval i64, logger Dyn) ! {
	_ = logger
	mut b := a.broker
	b.wait_for_services(names, timeout, interval)!
}

// wrap_local_action — обернуть обработчик действия middleware-ами.
pub fn (a &BrokerServiceAdapter) wrap_local_action(handler ActionHandler, action Dyn) ActionHandler {
	mut h := a.broker.middlewares
	return h.wrap_handler('local_action', handler, action)
}

// wrap_local_method — обернуть метод сервиса.
pub fn (a &BrokerServiceAdapter) wrap_local_method(handler ServiceMethod, method Dyn) ServiceMethod {
	_ = method
	return handler
}

// create_private_action_endpoint — эндпоинт приватного действия.
pub fn (a &BrokerServiceAdapter) create_private_action_endpoint(action Dyn) Dyn {
	return action
}

// create_context — создать контекст (реализация для `ServiceBrokerAPI`).
pub fn (a &BrokerServiceAdapter) create_context(ep Dyn, params Dyn, opts CallingOptions) &Context {
	mut c := context_create(BrokerAPI(a.broker), none, params, opts)
	if ep !is int {
		c.set_endpoint(ep)
	}
	return &c
}

// ── Реализация `InternalsBackend` (`$node` сервис) ────────────────────────

// get_node_list — `$node.list`.
pub fn (mut b ServiceBroker) get_node_list(params map[string]Dyn) AnyValue {
	return any_value(Dyn(b.registry.get_node_list(params)))
}

// get_service_list — `$node.services`.
pub fn (mut b ServiceBroker) get_service_list(params map[string]Dyn) AnyValue {
	return any_value(Dyn(b.registry.get_service_list(params)))
}

// get_action_list — `$node.actions`.
pub fn (mut b ServiceBroker) get_action_list(params map[string]Dyn) AnyValue {
	return any_value(Dyn(b.registry.get_action_list(params)))
}

// get_event_list — `$node.events`.
pub fn (mut b ServiceBroker) get_event_list(params map[string]Dyn) AnyValue {
	return any_value(Dyn(b.registry.get_event_list(params)))
}

// get_health — `$node.health`.
pub fn (b &ServiceBroker) get_health() AnyValue {
	return any_value(Dyn(health_to_map(broker_health_snapshot())))
}

// get_broker_options — `$node.options`.
pub fn (b &ServiceBroker) get_broker_options() AnyValue {
	return any_value(Dyn(broker_options_to_map(b.options)))
}

// list_metrics — `$node.metrics`.
pub fn (b &ServiceBroker) list_metrics(params map[string]Dyn) AnyValue {
	_ = params
	return any_value(Dyn([]Dyn{}))
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &RegistryOptions) str() string {
	return 'RegistryOptions'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &BrokerMetricsOptions) str() string {
	return 'BrokerMetricsOptions'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &BrokerTracingOptions) str() string {
	return 'BrokerTracingOptions'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &BrokerOptions) str() string {
	return 'BrokerOptions'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &IncomingMessage) str() string {
	return 'IncomingMessage'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &BrokerEmitOptions) str() string {
	return 'BrokerEmitOptions'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &ServiceBroker) str() string {
	return 'ServiceBroker'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &CallState) str() string {
	return 'CallState'
}
