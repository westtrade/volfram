// Порт references/moleculer/src/tracing/exporters/jaeger.js
// Отличия:
//  - нет пакета `jaeger-client`: нет Tracer/Span/RemoteReporter/сэмплеров и
//    сетевой отправки (HTTP/UDP). Порт строит Jaeger-подобную структуру спана
//    (name, traceID, spanID, parentSpanID, startTime, duration, tags, logs) и
//    складывает её в `spans`; реальная отправка — TODO(port);
//  - `Buffer`-идентификаторы заменены hex-строками (convert_span_id /
//    convert_trace_id), т.к. в V нет Buffer; формат — та же hex-строка,
//    из которой JS делал Buffer;
//  - `getTracer()` кэширует конфигурацию трейсера (JaegerTracerConfig) вместо
//    объекта Jaeger.Tracer;
//  - `defaultTags`-функция не вызывается (Dyn нельзя вызвать) — берётся значение.
module vanadium

import strings

// JaegerReporterConfig — описание репортера (порт getReporter).
pub struct JaegerReporterConfig {
pub mut:
	kind     string // 'http' | 'udp'
	endpoint string
	host     string
	port     int
}

// JaegerSamplerConfig — сэмплер (порт getSampler).
pub struct JaegerSamplerConfig {
pub mut:
	typ                   string
	options               map[string]Dyn
	decision              int
	max_traces_per_second f64
	init_balance          f64
	lower_bound           f64
	sampling_rate         f64
}

// JaegerTracerConfig — кэш трейсера по имени сервиса (порт getTracer).
pub struct JaegerTracerConfig {
pub mut:
	service_name   string
	sampler        JaegerSamplerConfig
	reporter       JaegerReporterConfig
	logger         Dyn
	tracer_options map[string]Dyn
}

// JaegerTraceExporter — экспортер Jaeger (jaeger.js).
@[heap]
pub struct JaegerTraceExporter {
pub mut:
	BaseTraceExporter
	tracers      map[string]JaegerTracerConfig
	spans        []Dyn
	default_tags map[string]Dyn
	messages     []string
	legacy_mode  bool
}

// new_jaeger_trace_exporter — конструктор (jaeger.js: constructor).
pub fn new_jaeger_trace_exporter(opts ?map[string]Dyn) JaegerTraceExporter {
	mut base := new_base_trace_exporter(opts)
	mut o := base.opts
	defaults_deep(mut o, map[string]Dyn{
		'endpoint': Dyn('')
		'host':     Dyn('127.0.0.1')
		'port':     Dyn(6832)
		'sampler':  Dyn(map[string]Dyn{
			'type':    Dyn('Const')
			'options': Dyn(map[string]Dyn{})
		})
		'tracerOptions': Dyn(map[string]Dyn{})
		'defaultTags':   null_value()
		'legacyMode':    Dyn(true)
	})
	// endpoint в JS по умолчанию null; в V строковое поле — пустая строка.
	if 'endpoint' in o && is_null(o['endpoint'] or { null_value() }) {
		o['endpoint'] = Dyn('')
	}
	base.opts = o
	return JaegerTraceExporter{
		BaseTraceExporter: base
		tracers:           map[string]JaegerTracerConfig{}
		spans:             []Dyn{}
		default_tags:      map[string]Dyn{}
		messages:          []string{}
		legacy_mode:       true
	}
}

// init — инициализация (jaeger.js: init).
pub fn (mut e JaegerTraceExporter) init(tracer TraceExporterTracer) {
	e.BaseTraceExporter.init(tracer)
	e.messages << "TODO(port): The 'jaeger-client' package is missing! Please install it with 'npm install jaeger-client --save' command! Offline span building mode is used."
	e.legacy_mode = as_bool(e.BaseTraceExporter.opts['legacyMode'] or { Dyn(true) })
	dt := e.BaseTraceExporter.opts['defaultTags'] or { null_value() }
	if !is_null(dt) {
		if flat := e.BaseTraceExporter.flatten_tags(dt) {
			e.default_tags = flat
		}
	}
}

// stop — закрывает трейсеры (jaeger.js: stop).
pub fn (mut e JaegerTraceExporter) stop() ! {
	e.tracers = map[string]JaegerTracerConfig{}
}

// span_started — в JS Jaeger не переопределяет spanStarted (no-op).
pub fn (mut e JaegerTraceExporter) span_started(span &Span) ! {}

// span_finished — строит Jaeger-спан (jaeger.js: spanFinished).
pub fn (mut e JaegerTraceExporter) span_finished(span &Span) ! {
	e.generate_jaeger_span(span)
}

// send_span — алиас span_finished.
pub fn (mut e JaegerTraceExporter) send_span(span &Span) ! {
	e.span_finished(span)!
}

// get_reporter — репортер по опциям (jaeger.js: getReporter).
pub fn (e &JaegerTraceExporter) get_reporter() JaegerReporterConfig {
	endpoint := as_string(e.BaseTraceExporter.opts['endpoint'] or { Dyn('') })
	if endpoint != '' {
		// TODO(port): new HTTPSender({ endpoint, logger }) + Jaeger.RemoteReporter.
		return JaegerReporterConfig{
			kind:     'http'
			endpoint: endpoint
		}
	}
	// TODO(port): new UDPSender({ host, port, logger }) + Jaeger.RemoteReporter.
	return JaegerReporterConfig{
		kind: 'udp'
		host: as_string(e.BaseTraceExporter.opts['host'] or { Dyn('127.0.0.1') })
		port: as_int(e.BaseTraceExporter.opts['port'] or { Dyn(6832) })
	}
}

// get_sampler — сэмплер по опциям (jaeger.js: getSampler).
pub fn (e &JaegerTraceExporter) get_sampler(service_name string) JaegerSamplerConfig {
	_ = service_name
	sampler := e.BaseTraceExporter.opts['sampler'] or { null_value() }
	sm := as_map(sampler)
	mut typ := 'Const'
	mut options := map[string]Dyn{}
	if sm.len > 0 {
		typ = as_string(sm['type'] or { Dyn('Const') })
		options = as_map(sm['options'] or { Dyn(map[string]Dyn{}) })
	}
	mut cfg := JaegerSamplerConfig{
		typ:     typ
		options: options
		decision: 1
	}
	match typ {
		'RateLimiting' {
			cfg.max_traces_per_second = as_f64(options['maxTracesPerSecond'] or { Dyn(0.0) })
			cfg.init_balance = as_f64(options['initBalance'] or { Dyn(0.0) })
		}
		'Probabilistic' {
			cfg.sampling_rate = as_f64(options['samplingRate'] or { Dyn(0.0) })
		}
		'GuaranteedThroughput' {
			cfg.lower_bound = as_f64(options['lowerBound'] or { Dyn(0.0) })
			cfg.sampling_rate = as_f64(options['samplingRate'] or { Dyn(0.0) })
		}
		'RemoteControlled' {
			// options передаются как есть
		}
		else {
			// ConstSampler(options.decision != null ? options.decision : 1)
			d := options['decision'] or { null_value() }
			if !is_null(d) {
				cfg.decision = as_int(d)
			}
		}
	}
	return cfg
}

// get_tracer — кэшированный трейсер по имени сервиса (jaeger.js: getTracer).
pub fn (mut e JaegerTraceExporter) get_tracer(service_name string) JaegerTracerConfig {
	if service_name in e.tracers {
		return e.tracers[service_name] or { JaegerTracerConfig{} }
	}
	cfg := JaegerTracerConfig{
		service_name: service_name
		sampler:      e.get_sampler(service_name)
		reporter:     e.get_reporter()
		logger:       e.BaseTraceExporter.logger
		tracer_options: as_map(e.BaseTraceExporter.opts['tracerOptions'] or { Dyn(map[string]Dyn{}) })
	}
	// TODO(port): new Jaeger.Tracer(serviceName, reporter, sampler, opts).
	e.tracers[service_name] = cfg
	return cfg
}

// generate_jaeger_span — Jaeger-подобная структура спана (jaeger.js: generateJaegerSpan).
pub fn (mut e JaegerTraceExporter) generate_jaeger_span(span &Span) map[string]Dyn {
	service_name := if span.service.full_name != '' { span.service.full_name } else { 'no-service' }
	e.get_tracer(service_name)

	mut m := map[string]Dyn{}
	m['name'] = Dyn(span.name)
	m['serviceName'] = Dyn(service_name)
	m['spanKind'] = Dyn('server')
	m['traceID'] = Dyn(e.convert_trace_id(span.trace_id))
	m['spanID'] = Dyn(e.convert_span_id(span.id))
	m['parentSpanID'] = Dyn(if span.parent_id != '' { e.convert_span_id(span.parent_id) } else { '' })
	m['startTime'] = Dyn(span.start_time)
	m['duration'] = Dyn(span.duration)

	// tags = flattenTags(defaultsDeep({'span.type': span.type}, span.tags, defaultTags))
	mut merged := map[string]Dyn{}
	merged['span.type'] = Dyn(span.typ)
	for k, v in span.tags {
		if k !in merged {
			merged[k] = v
		}
	}
	for k, v in e.default_tags {
		if k !in merged {
			merged[k] = v
		}
	}
	mut tags := e.BaseTraceExporter.flatten_tags(Dyn(merged)) or { map[string]Dyn{} }
	tags['service'] = Dyn(service_name)
	tags['span.kind'] = Dyn('server')
	if span.has_error {
		tags['error'] = Dyn(true)
		if err_obj := e.jaeger_error_object(span) {
			e.add_tags(mut tags, 'error', Dyn(err_obj), '')
		}
	}
	m['tags'] = Dyn(tags)

	mut logs := []Dyn{}
	for l in span.logs {
		logs << Dyn(map[string]Dyn{
			'event':     Dyn(l.name)
			'payload':   Dyn(l.fields)
			'timestamp': Dyn(l.time)
		})
	}
	m['logs'] = Dyn(logs)

	e.spans << Dyn(m)
	return m
}

// add_logs — логи спана (jaeger.js: addLogs), в порту логи кладутся в payload.
pub fn (e &JaegerTraceExporter) add_logs(mut payload map[string]Dyn, logs []SpanLog) {
	mut out := []Dyn{}
	for l in logs {
		out << Dyn(map[string]Dyn{
			'event':     Dyn(l.name)
			'payload':   Dyn(l.fields)
			'timestamp': Dyn(l.time)
		})
	}
	payload['logs'] = Dyn(out)
}

// add_tags — рекурсивное добавление тегов с префиксом (jaeger.js: addTags).
pub fn (e &JaegerTraceExporter) add_tags(mut target map[string]Dyn, key string, value Dyn, prefix string) {
	name := if prefix != '' { '${prefix}.${key}' } else { key }
	kind := jaeger_value_kind(value)
	if kind == 1 {
		m := as_map(value)
		for k, v in m {
			e.add_tags(mut target, k, v, name)
		}
		return
	}
	if kind == 2 {
		arr := as_array(value)
		for i, v in arr {
			e.add_tags(mut target, '${i}', v, name)
		}
		return
	}
	target[name] = value
}

// convert_span_id — hex-строка идентификатора спана (jaeger.js: convertSpanID).
pub fn (e &JaegerTraceExporter) convert_span_id(id string) string {
	if id == '' {
		return ''
	}
	return jaeger_hex_string(id.replace('-', ''), 16)
}

// convert_trace_id — hex-строка trace id, 64 или 128 бит (jaeger.js: convertTraceID).
pub fn (e &JaegerTraceExporter) convert_trace_id(id string) string {
	if id == '' {
		return ''
	}
	max_chars := if e.legacy_mode { 16 } else { 32 }
	return jaeger_hex_string(id.replace('-', ''), max_chars)
}

// jaeger_hex_string — первые max_chars hex-символов (порт Buffer.from(str,'hex')).
fn jaeger_hex_string(s string, max_chars int) string {
	limit := if s.len < max_chars { s.len } else { max_chars }
	mut sb := strings.Builder{}
	for i in 0 .. limit {
		c := s[i]
		is_digit := c >= 48 && c <= 57
		is_lower := c >= 97 && c <= 102
		is_upper := c >= 65 && c <= 70
		if !is_digit && !is_lower && !is_upper {
			break
		}
		if is_upper {
			sb.write_u8(c + 32)
		} else {
			sb.write_u8(c)
		}
	}
	return sb.str()
}

// jaeger_value_kind — тип Dyn-значения без smartcast (1 — объект, 2 — массив).
fn jaeger_value_kind(v Dyn) int {
	if v is map[string]Dyn {
		return 1
	}
	if v is []Dyn {
		return 2
	}
	return 0
}

// jaeger_error_object — errorToObject спана.
fn (e &JaegerTraceExporter) jaeger_error_object(span &Span) ?map[string]Dyn {
	if !span.has_error || span.error_is_flag {
		return none
	}
	err := moleculer_error(span.error_message, 500, 'ERROR', map[string]Dyn{})
	return e.BaseTraceExporter.error_to_object(Dyn(err))
}

// jaeger_payload_json — JSON последнего спана (для проверки/отладки).
pub fn (e &JaegerTraceExporter) jaeger_payload_json() string {
	if e.spans.len == 0 {
		return '[]'
	}
	return json_encode_any(Dyn(e.spans))
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &JaegerSamplerConfig) str() string {
	return 'JaegerSamplerConfig'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &JaegerTracerConfig) str() string {
	return 'JaegerTracerConfig'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &JaegerTraceExporter) str() string {
	return 'JaegerTraceExporter'
}
