module volfram

// Порт `references/moleculer/src/transporters/kafka.js` (MoleculerJS).
//
// Kafka-транспорт. В оригинале работу с брокером держит пакет
// `@platformatic/kafka`; в V его нет, поэтому портирован публичный контракт:
// - разбор и нормализация опций (`clientId`, `bootstrapBrokers`, `producer`,
//   `consumer`, `admin`, `publish`, `publishMessage`);
// - `makeSubscriptions` (имена топиков + проверка готовности топиков);
// - `waitForTopicsReady`, `cmdFromTopic`;
// - `subscribe`/`subscribeBalancedRequest`/`subscribeBalancedEvent` — no-op,
//   как в JS (там это `Promise.resolve()`).
//
// Отличия от оригинала:
// - `connect`/`send` возвращают `NOT_IMPLEMENTED` «Kafka driver is not
//   connected» (в JS работают через `@platformatic/kafka`). Имитации API
//   `Producer`/`Consumer`/`Admin` нет.
// - `makeSubscriptions` в JS создаёт недостающие топики и ждёт готовности
//   партиций; здесь возвращается та же честная ошибка драйвера, но имена
//   топиков вычисляются (`topic_names`) и покрыты тестами.
// - `defaultsDeep` заменён явным слиянием: вложенные объекты `producer`,
//   `consumer`, `admin`, `publish` по умолчанию пусты, поэтому слияние
//   плоское; `publishMessage` получает `partition: 0`, если ключа нет.
// - `bootstrapBrokers` нормализуется в `[]string` (в JS — строка или массив).
// - Колбэки потока `data`/`error` и счётчики `$transporter.error` не
//   переносятся: для них нужен настоящий Consumer.

//
// TODO(port):
// - подключение через `@platformatic/kafka`: `Producer`, `Consumer`,
//   `Admin`, `consumer.consume({ topics, autocommit: true })`.
// - `makeSubscriptions`: `admin.listTopics()`, `admin.createTopics()`,
//   терпимость к `TOPIC_ALREADY_EXISTS`, затем `waitForTopicsReady`.
// - поток `data` → `receive(topic.split(".")[1], message.value)`.
// - `send`: `producer.send({ messages: [{ topic, value, ...publishMessage }],
//   ...publish })`; ошибки — `$transporter.error` FAILED_PUBLISHER_ERROR.

// KafkaTransporterOptions — нормализованные опции (JS: `this.opts`).
pub struct KafkaTransporterOptions {
pub mut:
	client_id         string = 'moleculer-kafka'
	bootstrap_brokers []string
	producer          map[string]Dyn
	consumer          map[string]Dyn
	admin             map[string]Dyn
	publish           map[string]Dyn
	publish_message   map[string]Dyn
}

// kafka_strip_protocol — JS: `opts.replace("kafka://", "")`.
pub fn kafka_strip_protocol(addr string) string {
	if addr.starts_with('kafka://') {
		return addr[8..]
	}
	return addr
}

// kafka_parse_brokers — JS: строка → `[строка]`, массив → массив.
fn kafka_parse_brokers(value Dyn) []string {
	mut out := []string{}
	if value is string {
		out << kafka_strip_protocol(value)
		return out
	}
	if value is []Dyn {
		for item in value {
			if item is string {
				out << item
			}
		}
		return out
	}
	if value is []string {
		return value.clone()
	}
	return out
}

// kafka_merge_map — плоское слияние: значения `provided` поверх `defaults`.
fn kafka_merge_map(provided map[string]Dyn, defaults map[string]Dyn) map[string]Dyn {
	mut out := map[string]Dyn{}
	for k, v in defaults {
		out[k] = v
	}
	for k, v in provided {
		out[k] = v
	}
	return out
}

// kafka_options_from_map — разобрать опции-карту (JS `_.defaultsDeep`).
fn kafka_options_from_map(m map[string]Dyn) KafkaTransporterOptions {
	mut o := KafkaTransporterOptions{
		producer:        map[string]Dyn{}
		consumer:        map[string]Dyn{}
		admin:           map[string]Dyn{}
		publish:         map[string]Dyn{}
		publish_message: map[string]Dyn{
			'partition': Dyn(0)
		}
	}
	if v := m['clientId'] {
		o.client_id = as_string(v)
	}
	if v := m['bootstrapBrokers'] {
		o.bootstrap_brokers = kafka_parse_brokers(v)
	}
	o.producer = kafka_merge_map(as_map(m['producer'] or { Dyn(map[string]Dyn{}) }), o.producer)
	o.consumer = kafka_merge_map(as_map(m['consumer'] or { Dyn(map[string]Dyn{}) }), o.consumer)
	o.admin = kafka_merge_map(as_map(m['admin'] or { Dyn(map[string]Dyn{}) }), o.admin)
	o.publish = kafka_merge_map(as_map(m['publish'] or { Dyn(map[string]Dyn{}) }), o.publish)
	o.publish_message = kafka_merge_map(as_map(m['publishMessage'] or { Dyn(map[string]Dyn{}) }),
		o.publish_message)
	return o
}

// kafka_parse_options — JS: строковые opts — это один bootstrap-брокер.
fn kafka_parse_options(opts ?Dyn) KafkaTransporterOptions {
	mut o := KafkaTransporterOptions{
		producer:        map[string]Dyn{}
		consumer:        map[string]Dyn{}
		admin:           map[string]Dyn{}
		publish:         map[string]Dyn{}
		publish_message: map[string]Dyn{
			'partition': Dyn(0)
		}
	}
	if x := opts {
		if x is string {
			o.bootstrap_brokers = [kafka_strip_protocol(x)]
		} else if x is map[string]Dyn {
			o = kafka_options_from_map(x)
		}
	}
	return o
}

// kafka_driver_not_connected — честная ошибка отсутствующего драйвера
// (JS: `broker.fatal("The '@platformatic/kafka' package is missing...")`).
pub fn kafka_driver_not_connected(method string) MoleculerError {
	return moleculer_error('Kafka driver is not connected: the "@platformatic/kafka" package is unavailable in V (method: ${method})',
		500, 'NOT_IMPLEMENTED', map[string]Dyn{
		'method': Dyn(method)
	})
}

// KafkaDriver — реализация абстрактных методов транспорта.
struct KafkaDriver {
mut:
	t &TransporterKafka
}

fn (mut d KafkaDriver) connect(error_handler ?TransporterErrorHandler) ! {
	_ = error_handler
	return IError(kafka_driver_not_connected('connect'))
}

fn (mut d KafkaDriver) disconnect() ! {
	d.t.connected = false
}

// subscribe — в JS `return this.Promise.resolve();` (no-op).
fn (mut d KafkaDriver) subscribe(cmd string, node_id string) ! {
	_ = cmd
	_ = node_id
}

// subscribe_balanced_request — в JS no-op.
fn (mut d KafkaDriver) subscribe_balanced_request(action string) ! {
	_ = action
}

// subscribe_balanced_event — в JS no-op.
fn (mut d KafkaDriver) subscribe_balanced_event(event string, group string) ! {
	_ = event
	_ = group
}

fn (mut d KafkaDriver) send(topic string, data []u8, meta Dyn) ! {
	_ = topic
	_ = data
	_ = meta
	return IError(kafka_driver_not_connected('send'))
}

fn (mut d KafkaDriver) publish(packet Packet) ! {
	d.t.publish(packet)!
}

// TransporterKafka — Kafka-транспорт (порт `class KafkaTransporter`).
@[heap]
pub struct TransporterKafka {
	TransporterBase
pub mut:
	// options — нормализованные опции (JS: `this.opts`).
	options KafkaTransporterOptions
}

// new_transporter_kafka — конструктор (JS: `new KafkaTransporter(opts)`).
//
// В отличие от AMQP, `hasBuiltInBalancer` не включается (как в JS).
pub fn new_transporter_kafka(opts ?Dyn) &TransporterKafka {
	mut t := &TransporterKafka{
		TransporterBase: *new_transporter_base(opts)
		options:         kafka_parse_options(opts)
	}
	t.TransporterBase.driver = &KafkaDriver{
		t: t
	}
	return t
}

// topic_names — имена топиков для подписки (JS:
// `topics.map(t => this.getTopicName(t.cmd, t.nodeID))`).
pub fn (t &TransporterKafka) topic_names(topics []TransporterTopic) []string {
	mut names := []string{}
	for topic in topics {
		names << t.get_topic_name(topic.cmd, topic.node_id)
	}
	return names
}

// cmd_from_topic — JS: `topic.split(".")[1]` (пусто, если частей меньше двух).
pub fn (t &TransporterKafka) cmd_from_topic(topic string) string {
	_ = t
	parts := topic.split('.')
	if parts.len < 2 {
		return ''
	}
	return parts[1]
}

// wait_for_topics_ready — JS `waitForTopicsReady(topicNames, timeout)`:
// опрос `admin.metadata` до готовности партиций. Нужен настоящий Admin.
pub fn (t &TransporterKafka) wait_for_topics_ready(topic_names []string, timeout_ms int) ! {
	_ = topic_names
	_ = timeout_ms
	return IError(kafka_driver_not_connected('wait_for_topics_ready'))
}

// make_subscriptions — переопределение базового метода (JS: создание
// недостающих топиков, ожидание готовности, затем подписка Consumer'ом).
pub fn (mut t TransporterKafka) make_subscriptions(topics []TransporterTopic) ! {
	names := t.topic_names(topics)
	t.log_debug('Kafka subscriptions: ${names}')
	return IError(kafka_driver_not_connected('make_subscriptions'))
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &KafkaTransporterOptions) str() string {
	return 'KafkaTransporterOptions'
}
