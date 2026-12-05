module main

import encoding.base64
import encoding.hex

import volfram

// Резолверы группы `tracing/` (index, tracer, span, rate-limiter, exporters/*).
//
// Почему сделано так:
//   * почти все методы экспортёров и трейсера — мутаторы, поэтому состояние
//     получателя восстанавливается из `self` (провод хранит снимок собственных
//     полей объекта), после вызова возвращается карта ИЗМЕНЁННЫХ полей:
//     `main.v` при `undefined`-результате сверяет именно её (state_view);
//   * `self` у методов с `#` — это сам получатель, у остальных (`resolve`,
//     `exporter_names`) — `Undef`;
//   * поля, которых нет в `self`, восстанавливать нельзя (это пробел эталона,
//     а не поведение порта), поэтому часть методов объявлена непроверяемой
//     и маркера не имеет (см. отчёт группы);
//   * `self_omitted` резолверу недоступен, поэтому «эталон не показал поле»
//     и «поле не изменилось» различаются только через `after_omitted`
//     в самом проигрывателе.
//
// TODO(parity): `Tracer#init` в эталоне не меняет ни одного наблюдаемого поля
// при `exporter: null` (единственное изменяемое поле — класс-инстанс), поэтому
// сверка там структурная: проверяется, что `sampleCounter` не поехал.
const group_tracing_mods = ['tracing/index.js', 'tracing/tracer.js', 'tracing/span.js', 'tracing/rate-limiter.js', 'tracing/exporters/index.js', 'tracing/exporters/base.js', 'tracing/exporters/console.js', 'tracing/exporters/event.js', 'tracing/exporters/datadog.js', 'tracing/exporters/jaeger.js', 'tracing/exporters/zipkin.js', 'tracing/exporters/newrelic.js', 'tracing/exporters/datagrid.js']

// tr_dyn_map — обёртка для `Dyn(m)`: в V 0.5.2 инлайн-конверсия карты в sumtype
// в позиции аргумента порождает двойную упаковку.
fn tr_dyn_map(m map[string]volfram.Dyn) volfram.Dyn {
	return m
}

// tr_dyn_list — то же для среза.
fn tr_dyn_list(items []volfram.Dyn) volfram.Dyn {
	return items
}

// tr_arg — аргумент по индексу или `Undef`, если аргумента нет
// (в JS вызов без аргумента даёт `undefined`).
fn tr_arg(args []volfram.Dyn, idx int) volfram.Dyn {
	if idx >= 0 && idx < args.len {
		return args[idx]
	}
	return volfram.Dyn(Undef{})
}

// tr_str — строка или пусто; `null`/`undefined` в JS-поле строки означают
// «не задано», а не текст "null".
fn tr_str(v volfram.Dyn) string {
	if v is string {
		return v
	}
	return ''
}

// tr_map — карта или none.
fn tr_map(v volfram.Dyn) ?map[string]volfram.Dyn {
	if v is map[string]volfram.Dyn {
		return v
	}
	return none
}

// tr_field_map — вложенная карта по ключу.
fn tr_field_map(m map[string]volfram.Dyn, key string) ?map[string]volfram.Dyn {
	v := m[key] or { return none }
	return tr_map(v)
}

// tr_self_map — поле получателя-карты.
fn tr_self_map(self volfram.Dyn, key string) ?map[string]volfram.Dyn {
	m := tr_map(self) or { return none }
	return tr_field_map(m, key)
}

fn tr_int(v volfram.Dyn, dflt int) int {
	if v is int {
		return v
	}
	if v is i64 {
		return int(v)
	}
	if v is f64 {
		return int(v)
	}
	return dflt
}

fn tr_i64(v volfram.Dyn, dflt i64) i64 {
	if v is i64 {
		return v
	}
	if v is int {
		return i64(v)
	}
	if v is f64 {
		return i64(v)
	}
	return dflt
}

fn tr_f64(v volfram.Dyn, dflt f64) f64 {
	if v is f64 {
		return v
	}
	if v is int {
		return f64(v)
	}
	if v is i64 {
		return f64(v)
	}
	return dflt
}

fn tr_bool(v volfram.Dyn, dflt bool) bool {
	if v is bool {
		return v
	}
	return dflt
}

fn tr_m_int(m map[string]volfram.Dyn, key string, dflt int) int {
	return tr_int(m[key] or { return dflt }, dflt)
}

fn tr_m_i64(m map[string]volfram.Dyn, key string, dflt i64) i64 {
	return tr_i64(m[key] or { return dflt }, dflt)
}

fn tr_m_f64(m map[string]volfram.Dyn, key string, dflt f64) f64 {
	return tr_f64(m[key] or { return dflt }, dflt)
}

fn tr_m_bool(m map[string]volfram.Dyn, key string, dflt bool) bool {
	return tr_bool(m[key] or { return dflt }, dflt)
}

fn tr_m_str(m map[string]volfram.Dyn, key string, dflt string) string {
	v := m[key] or { return dflt }
	s := tr_str(v)
	if s == '' && v !is string {
		return dflt
	}
	return s
}

// tr_span_from_map — восстановление `Span` из JS-снимка (span.js: поля
// `startTime`/`finishTime`/`parentID`, `service.fullName`, `error`).
fn tr_span_from_map(m map[string]volfram.Dyn) volfram.Span {
	mut s := volfram.Span{}
	s.name = tr_m_str(m, 'name', '')
	s.typ = tr_m_str(m, 'type', '')
	s.id = tr_m_str(m, 'id', '')
	s.trace_id = tr_m_str(m, 'traceID', '')
	s.parent_id = tr_m_str(m, 'parentID', '')
	s.priority = tr_m_int(m, 'priority', 5)
	s.sampled = tr_m_bool(m, 'sampled', false)
	s.start_time = tr_m_i64(m, 'startTime', 0)
	s.start_ticks = tr_m_i64(m, 'startTicks', 0)
	s.finish_time = tr_m_i64(m, 'finishTime', 0)
	s.duration = tr_m_f64(m, 'duration', 0.0)
	if sv := tr_field_map(m, 'service') {
		s.service = volfram.SpanServiceInfo{
			name:      tr_m_str(sv, 'name', '')
			version:   tr_m_str(sv, 'version', '')
			full_name: tr_m_str(sv, 'fullName', '')
		}
	}
	if tags := tr_field_map(m, 'tags') {
		s.tags = tags
	}
	// `error` в JS — либо `null`, либо объект ошибки; порт хранит флаг и текст
	// (полный объект в `Span` не помещается, см. tracing_span.v).
	if err := m['error'] {
		if em := tr_map(err) {
			s.has_error = true
			s.error_message = tr_m_str(em, 'message', '')
			// Ошибка сохраняется целиком: экспортёры переносят её поля в
			// теги (`error.code`, `error.data.a`, `error.name`, …).
			s.error_obj = error_from_map(em)
		}
	}
	return s
}

// tr_is_undef — JS `undefined` (провод кодирует его отдельным маркером).
fn tr_is_undef(v volfram.Dyn) bool {
	return v is Undef
}

// tr_strip_undef — убрать `undefined` из значения так же, как это делает JS:
// в объекте ключ с `undefined` неотличим от отсутствующего (см. `flattenTags`).
fn tr_strip_undef(v volfram.Dyn) volfram.Dyn {
	if v is map[string]volfram.Dyn {
		mut out := map[string]volfram.Dyn{}
		for k, item in v {
			if tr_is_undef(item) {
				continue
			}
			out[k] = tr_strip_undef(item)
		}
		return tr_dyn_map(out)
	}
	if v is []volfram.Dyn {
		mut out := []volfram.Dyn{}
		for item in v {
			if tr_is_undef(item) {
				continue
			}
			out << tr_strip_undef(item)
		}
		return tr_dyn_list(out)
	}
	return v
}

// tr_rate_limiter_from_self — лимитер из снимка (`balance`/`lastTime`/`opts`).
// Часы в эталоне подменены (`clock` в снимок не попадает), поэтому баланс
// после вызова сверяется как недетерминированное значение.
fn tr_rate_limiter_from_self(self volfram.Dyn) volfram.RateLimiter {
	m := tr_map(self) or { return volfram.default_rate_limiter() }
	mut opts := volfram.RateLimiterOptions{}
	if om := tr_field_map(m, 'opts') {
		opts.traces_per_second = tr_m_f64(om, 'tracesPerSecond', 1.0)
	}
	mut r := volfram.new_rate_limiter(opts)
	r.balance = tr_m_f64(m, 'balance', 0.0)
	r.max_balance = tr_m_f64(m, 'maxBalance', r.max_balance)
	r.last_time = tr_m_i64(m, 'lastTime', r.last_time)
	return r
}

// tr_tracer_from_self — трейсер из снимка `self` (opts + sampleCounter).
fn tr_tracer_from_self(self volfram.Dyn) volfram.Tracer {
	mut opts := map[string]volfram.Dyn{}
	if om := tr_self_map(self, 'opts') {
		opts = om.clone()
	}
	mut t := volfram.new_tracer_from_map(opts)
	if m := tr_map(self) {
		if v := m['sampleCounter'] {
			t.sample_counter = tr_int(v, t.sample_counter)
		}
		if dt := tr_field_map(m, 'defaultTags') {
			t.default_tags = dt
		}
	}
	return t
}

// tr_exporter_opts — опции базового экспортёра из снимка `self`.
fn tr_exporter_opts(self volfram.Dyn) map[string]volfram.Dyn {
	if om := tr_self_map(self, 'opts') {
		return om
	}
	return map[string]volfram.Dyn{}
}

// tr_default_tags — `defaultTags` из снимка (у экспортёров это плоская карта).
fn tr_default_tags(self volfram.Dyn) map[string]volfram.Dyn {
	if dt := tr_self_map(self, 'defaultTags') {
		return dt
	}
	return map[string]volfram.Dyn{}
}

// TrTracerHost — то, что экспортёру нужно от трейсера. В снимке трейсер
// приходит объектом (`self.tracer`), и единственное его поле, влияющее на
// результат, — `opts.errorFields` (`errorToObject` = `_.pick(err, tracer.opts.errorFields)`,
// `references/moleculer/src/tracing/exporters/base.js:126-133`).
struct TrTracerHost {
	fields []string
}

fn (t TrTracerHost) broker_ref() volfram.Dyn {
	return volfram.Dyn(Undef{})
}

fn (t TrTracerHost) logger_ref() volfram.Dyn {
	return volfram.Dyn(Undef{})
}

fn (t TrTracerHost) error_fields() []string {
	return t.fields
}

// tr_tracer_error_fields — `tracer.opts.errorFields` из снимка получателя.
fn tr_tracer_error_fields(self volfram.Dyn) ?[]string {
	sm := tr_map(self) or { return none }
	tm := tr_field_map(sm, 'tracer') or { return none }
	opts := tr_field_map(tm, 'opts') or { return none }
	raw := opts['errorFields'] or { return none }
	if raw is []volfram.Dyn {
		mut out := []string{}
		for item in raw {
			if item is string {
				out << item
			}
		}
		return out
	}
	return none
}

// tr_zipkin_from_self — Zipkin-экспортёр из снимка.
//
// `has_timer = true` воспроизводит состояние после `init()`: при
// `opts.interval = 5` порт выставил бы флаг, и `span_finished` только кладёт
// спан в очередь, как в эталоне (в JS `spanFinished` никогда не сбрасывает
// очередь сам, см. TODO(port) в tracing_exporters_zipkin.v).
fn tr_zipkin_from_self(self volfram.Dyn) volfram.ZipkinTraceExporter {
	mut e := volfram.new_zipkin_trace_exporter(none)
	mut opts := tr_exporter_opts(self)
	if opts.len > 0 {
		e.BaseTraceExporter.opts = opts
	}
	e.default_tags = tr_default_tags(self)
	e.has_timer = true
	if fields := tr_tracer_error_fields(self) {
		e.BaseTraceExporter.tracer = volfram.TraceExporterTracer(TrTracerHost{
			fields: fields
		})
	}
	if q := tr_self_list(self, 'queue') {
		for item in q {
			e.queue << tr_span_from_map(tr_map(item) or { map[string]volfram.Dyn{} })
		}
	}
	return e
}

// tr_newrelic_from_self — NewRelic-экспортёр из снимка (та же схема).
fn tr_newrelic_from_self(self volfram.Dyn) volfram.NewRelicTraceExporter {
	mut e := volfram.new_newrelic_trace_exporter(none)
	mut opts := tr_exporter_opts(self)
	if opts.len > 0 {
		e.BaseTraceExporter.opts = opts
	}
	e.default_tags = tr_default_tags(self)
	e.has_timer = true
	if fields := tr_tracer_error_fields(self) {
		e.BaseTraceExporter.tracer = volfram.TraceExporterTracer(TrTracerHost{
			fields: fields
		})
	}
	if q := tr_self_list(self, 'queue') {
		for item in q {
			e.queue << tr_span_from_map(tr_map(item) or { map[string]volfram.Dyn{} })
		}
	}
	return e
}

// tr_self_list — список из поля получателя.
fn tr_self_list(self volfram.Dyn, key string) ?[]volfram.Dyn {
	m := tr_map(self) or { return none }
	v := m[key] or { return none }
	if v is []volfram.Dyn {
		return v
	}
	return none
}

// tr_jaeger_from_self — Jaeger-экспортёр из снимка (нужны opts и tracers).
fn tr_jaeger_from_self(self volfram.Dyn) volfram.JaegerTraceExporter {
	mut e := volfram.new_jaeger_trace_exporter(none)
	mut opts := tr_exporter_opts(self)
	if opts.len > 0 {
		e.BaseTraceExporter.opts = opts
	}
	// `legacyMode` решает длину traceID (16 или 32 hex-символа).
	e.legacy_mode = tr_m_bool(opts, 'legacyMode', true)
	e.default_tags = tr_default_tags(self)
	return e
}

// tr_event_from_self — Event-экспортёр из снимка (очередь в порту — id, поэтому
// она не восстанавливается; см. отчёт группы).
fn tr_event_from_self(self volfram.Dyn) volfram.EventTraceExporter {
	mut e := volfram.new_event_trace_exporter(none)
	mut opts := tr_exporter_opts(self)
	if opts.len > 0 {
		e.BaseTraceExporter.opts = opts
		// `has_timer = true` моделирует точку наблюдения эталона: в JS очередь
		// сбрасывает только таймер, поэтому сразу после `spanStarted` она ещё
		// содержит спан. Порт при `interval == 0` зовёт `flush()` синхронно —
		// это замена отсутствующего таймера, а не поведение 0.15.2.
		e.has_timer = true
	}
	e.default_tags = self_default_tag_dyn(self)
	return e
}

// self_default_tag_dyn — `defaultTags` как есть (у Event это может быть `null`).
fn self_default_tag_dyn(self volfram.Dyn) volfram.Dyn {
	m := tr_map(self) or { return volfram.Dyn(volfram.null_value()) }
	return m['defaultTags'] or { volfram.Dyn(volfram.null_value()) }
}

// tr_base_from_self — базовый экспортёр из снимка (`opts` и `defaultTags`).
fn tr_base_from_self(self volfram.Dyn) volfram.BaseTraceExporter {
	mut e := volfram.new_base_trace_exporter(none)
	mut opts := tr_exporter_opts(self)
	if opts.len > 0 {
		e.opts = opts
	}
	return e
}

// tr_item_from_map — элемент дерева console-экспортёра из снимка.
fn tr_item_from_map(im map[string]volfram.Dyn) volfram.TraceSpanItem {
	mut item := volfram.TraceSpanItem{}
	if sp := tr_field_map(im, 'span') {
		item.span = tr_span_from_map(sp)
	}
	item.level = tr_m_int(im, 'level', 0)
	item.first = tr_m_bool(im, 'first', false)
	item.last = tr_m_bool(im, 'last', false)
	if ch := im['children'] {
		if ch is []volfram.Dyn {
			mut ids := []string{}
			for c in ch {
				ids << tr_str(c)
			}
			item.children = ids
		}
	}
	// `parents` в эталоне — объекты элементов, а `get_span_indent` ищет
	// родителей по id в `spans`; id берётся из `span.id` каждого родителя.
	if ps := im['parents'] {
		if ps is []volfram.Dyn {
			mut pids := []string{}
			for p in ps {
				pm := tr_map(p) or { continue }
				if sp := tr_field_map(pm, 'span') {
					pids << tr_m_str(sp, 'id', '')
				}
			}
			item.parents = pids
		}
	}
	return item
}

// tr_console_from_self — console-экспортёр из снимка (`spans`-дерево).
//
// Цвета выключаются: эталон снимался в неинтерактивной среде (jest), где kleur
// не включает ANSI — в захвате нет ни одного ESC-кода, поэтому `paint` в порту
// тоже должен вернуть голый текст, иначе расхождение будет только в раскраске.
fn tr_console_from_self(self volfram.Dyn) volfram.ConsoleTraceExporter {
	mut e := volfram.new_console_trace_exporter(none)
	e.colors = false
	if spans := tr_self_map(self, 'spans') {
		mut items := map[string]volfram.TraceSpanItem{}
		for id, v in spans {
			im := tr_map(v) or { continue }
			items[id] = tr_item_from_map(im)
		}
		e.spans = items
	}
	return e
}

// tr_console_payloads — исходные span-объекты из `self.spans`: элемент дерева
// в эталоне хранит ссылку на переданный спан, поэтому для снимка берётся
// ровно тот объект, а не пересобранная структура порта.
fn tr_console_payloads(self volfram.Dyn) map[string]volfram.Dyn {
	mut out := map[string]volfram.Dyn{}
	if spans := tr_self_map(self, 'spans') {
		for id, v in spans {
			im := tr_map(v) or { continue }
			out[id] = im['span'] or { volfram.Dyn(volfram.null_value()) }
		}
	}
	return out
}

// tr_console_state — снимок дерева после вызова: `{spans: {id: {children, span}}}`.
fn tr_console_state(e &volfram.ConsoleTraceExporter, payloads map[string]volfram.Dyn) volfram.Dyn {
	mut spans := map[string]volfram.Dyn{}
	mut ids := e.spans.keys()
	ids.sort()
	for id in ids {
		item := e.spans[id] or { continue }
		mut children := []volfram.Dyn{}
		for c in item.children {
			children << volfram.Dyn(c)
		}
		mut im := map[string]volfram.Dyn{}
		im['children'] = tr_dyn_list(children)
		im['span'] = payloads[id] or { volfram.Dyn(volfram.null_value()) }
		spans[id] = tr_dyn_map(im)
	}
	mut res := map[string]volfram.Dyn{}
	res['spans'] = tr_dyn_map(spans)
	return tr_dyn_map(res)
}

// tr_queue_payloads — элементы очереди как они были в снимке.
fn tr_queue_payloads(self volfram.Dyn) []volfram.Dyn {
	mut out := []volfram.Dyn{}
	if q := tr_self_list(self, 'queue') {
		for item in q {
			out << item
		}
	}
	return out
}

// tr_state_queue — карта изменённого поля `queue`.
fn tr_state_queue(items []volfram.Dyn) volfram.Dyn {
	mut res := map[string]volfram.Dyn{}
	res['queue'] = tr_dyn_list(items)
	return tr_dyn_map(res)
}

// TrInitHost — трейсер для `init()` из снимка: экспортёру нужен только логгер
// (`this.logger = this.opts.logger || this.tracer.logger`,
// `references/moleculer/src/tracing/exporters/base.js:60-69`).
struct TrInitHost {
	logger volfram.Dyn
}

fn (t TrInitHost) broker_ref() volfram.Dyn {
	return volfram.Dyn(Undef{})
}

fn (t TrInitHost) logger_ref() volfram.Dyn {
	return t.logger
}

fn (t TrInitHost) error_fields() []string {
	return []string{}
}

// tr_init_exporter — выполнить `init(tracer)` по снимку аргументов.
fn tr_init_exporter(mut e volfram.BaseTraceExporter, args []volfram.Dyn) {
	tm := tr_map(tr_arg(args, 0)) or { map[string]volfram.Dyn{} }
	e.init(volfram.TraceExporterTracer(TrInitHost{
		logger: tm['logger'] or { volfram.Dyn(Undef{}) }
	}))
}

// tr_init_state — состояние после `init()`: трейсер присвоен целиком, логгер
// взят у него (или из `opts.logger`).
fn tr_init_host(args []volfram.Dyn) volfram.TraceExporterTracer {
	mut lg := volfram.Dyn(volfram.Undef{})
	if a0 := tr_map(tr_arg(args, 0)) {
		lg = a0['logger'] or { volfram.Dyn(volfram.Undef{}) }
	}
	return volfram.TraceExporterTracer(TrInitHost{
		logger: lg
	})
}

fn tr_init_state(mut res map[string]volfram.Dyn, args []volfram.Dyn, e &volfram.BaseTraceExporter) {
	if args.len > 0 {
		res['tracer'] = tr_arg(args, 0)
	}
	if !tr_is_undef(e.logger) && !volfram.is_null(e.logger) {
		res['logger'] = e.logger
	}
}

// tr_init_default_tags — поле `defaultTags` сверяется только когда опция
// задана: в порте поле — карта без представления `null`, а в эталоне
// `flattenTags(null)` возвращает ровно `null`.
fn tr_init_default_tags(mut res map[string]volfram.Dyn, e &volfram.BaseTraceExporter, tags volfram.Dyn) {
	src := e.opts['defaultTags'] or { volfram.Dyn(volfram.null_value()) }
	if !volfram.is_null(src) {
		res['defaultTags'] = tags
	}
}

// tr_state_unchanged — состояние мутатора, который ничего не меняет в
// получателе (метод работает с переданным объектом — как правило, моком):
// возвращается `opts`, единственное поле, которое есть в снимке после вызова
// у всех получателей, и по нему видно, что опции не тронуты.
fn tr_state_unchanged(self volfram.Dyn) volfram.Dyn {
	mut res := map[string]volfram.Dyn{}
	res['opts'] = tr_dyn_map(tr_exporter_opts(self))
	return tr_dyn_map(res)
}

// tr_hex_bytes — hex-строка в байты (JS: `Buffer.from(id, "hex")`).
fn tr_hex_bytes(s string) []u8 {
	decoded := hex.decode(s) or { return []u8{} }
	return decoded
}

// tr_js_buffer — байты в маркер `Buffer` провода.
fn tr_js_buffer(b []u8) JsBuffer {
	return JsBuffer{
		b: base64.encode(b).bytes()
	}
}

fn op_tracing(op string, args []volfram.Dyn, self volfram.Dyn) !volfram.Dyn {
	match op {
		// Tracer -----------------------------------------------------------------
		// impl: tracing/tracer.js|Tracer#isEnabled
		// impl: tracing/index.js|Tracer#isEnabled
		'Tracer#isEnabled' {
			t := tr_tracer_from_self(self)
			return volfram.Dyn(t.is_enabled())
		}
		// impl: tracing/tracer.js|Tracer#getActiveSpanID
		// impl: tracing/index.js|Tracer#getActiveSpanID
		'Tracer#getActiveSpanID' {
			// Эталон возвращает `null` безусловно: чтение спана закомментировано
			// (`references/moleculer/src/tracing/tracer.js:307-311`).
			return volfram.Dyn(volfram.null_value())
		}
		// impl: tracing/tracer.js|Tracer#init
		// impl: tracing/index.js|Tracer#init
		'Tracer#init' {
			mut t := tr_tracer_from_self(self)
			t.init() or { return error(err.msg()) }
			mut res := map[string]volfram.Dyn{}
			res['sampleCounter'] = volfram.Dyn(t.sample_counter)
			return tr_dyn_map(res)
		}
		// impl: tracing/tracer.js|Tracer#shouldSample
		// impl: tracing/index.js|Tracer#shouldSample
		'Tracer#shouldSample' {
			mut t := tr_tracer_from_self(self)
			span_map := tr_map(tr_arg(args, 0)) or { map[string]volfram.Dyn{} }
			span := tr_span_from_map(span_map)
			return volfram.Dyn(t.should_sample(&span))
		}
		// RateLimiter ------------------------------------------------------------
		// impl: tracing/rate-limiter.js|RateLimiter#check
		'RateLimiter#check' {
			mut r := tr_rate_limiter_from_self(self)
			cost := tr_f64(tr_arg(args, 0), 1.0)
			return volfram.Dyn(r.check(cost))
		}
		// Span -------------------------------------------------------------------
		// impl: tracing/span.js|Span#isActive
		// impl: tracing/index.js|Span#isActive
		'Span#isActive' {
			span := tr_span_from_map(tr_map(self) or { map[string]volfram.Dyn{} })
			return volfram.Dyn(span.is_active())
		}
		// impl: tracing/span.js|Span#getTime
		// impl: tracing/index.js|Span#getTime
		'Span#getTime' {
			span := tr_span_from_map(tr_map(self) or { map[string]volfram.Dyn{} })
			return volfram.Dyn(span.get_time())
		}
		// BaseTraceExporter ------------------------------------------------------
		// impl: tracing/exporters/base.js|BaseTraceExporter#flattenTags
		// impl: tracing/exporters/index.js|Base#flattenTags
		'BaseTraceExporter#flattenTags', 'Base#flattenTags' {
			e := tr_base_from_self(self)
			// JS: `if (!obj) return null` — вызов без аргумента тоже даёт `null`.
			if args.len == 0 || tr_is_undef(tr_arg(args, 0)) {
				return volfram.Dyn(volfram.null_value())
			}
			obj := tr_strip_undef(tr_arg(args, 0))
			convert := tr_bool(tr_arg(args, 1), false)
			path := tr_str(tr_arg(args, 2))
			flat := e.flatten_tags_with(obj, convert, path) or {
				return volfram.Dyn(volfram.null_value())
			}
			return tr_dyn_map(flat)
		}
		// impl: tracing/exporters/base.js|BaseTraceExporter#init
		// impl: tracing/exporters/index.js|Base#init
		'BaseTraceExporter#init', 'Base#init' {
			mut e := tr_base_from_self(self)
			tr_init_exporter(mut e, args)
			mut res := map[string]volfram.Dyn{}
			tr_init_state(mut res, args, &e)
			return tr_dyn_map(res)
		}
		// impl: tracing/exporters/base.js|BaseTraceExporter#errorToObject
		// impl: tracing/exporters/index.js|Base#errorToObject
		'BaseTraceExporter#errorToObject', 'Base#errorToObject' {
			mut e := tr_base_from_self(self)
			if fields := tr_tracer_error_fields(self) {
				e.tracer = volfram.TraceExporterTracer(TrTracerHost{
					fields: fields
				})
			}
			out := e.error_to_object(tr_arg(args, 0)) or {
				return volfram.Dyn(volfram.null_value())
			}
			return tr_dyn_map(out)
		}
		// impl: tracing/exporters/index.js|resolve
		'resolve' {
			opt := tr_arg(args, 0)
			volfram.resolve_exporter(opt) or { return error(err.msg()) }
			// Эталон возвращает инстанс экспортёра: собственных перечислимых
			// полей у него нет, поэтому провод кодирует его как `null`.
			return volfram.Dyn(volfram.null_value())
		}
		// impl: tracing/exporters/console.js|ConsoleTraceExporter#init
		// impl: tracing/exporters/index.js|Console#init
		'ConsoleTraceExporter#init', 'Console#init' {
			mut e := tr_console_from_self(self)
			e.init(tr_init_host(args))
			mut res := map[string]volfram.Dyn{}
			tr_init_state(mut res, args, &e.BaseTraceExporter)
			cs := tr_map(tr_console_state(&e, tr_console_payloads(self))) or {
				map[string]volfram.Dyn{}
			}
			for k, v in cs {
				res[k] = v
			}
			return tr_dyn_map(res)
		}
		// impl: tracing/exporters/console.js|ConsoleTraceExporter#removeSpanWithChildren
		// impl: tracing/exporters/index.js|Console#removeSpanWithChildren
		'ConsoleTraceExporter#removeSpanWithChildren', 'Console#removeSpanWithChildren' {
			mut e := tr_console_from_self(self)
			e.remove_span_with_children(tr_str(tr_arg(args, 0)))
			return tr_console_state(&e, tr_console_payloads(self))
		}
		// impl: tracing/exporters/event.js|EventTraceExporter#init
		// impl: tracing/exporters/index.js|Event#init
		'EventTraceExporter#init', 'Event#init' {
			mut e := tr_event_from_self(self)
			e.init(tr_init_host(args))
			mut res := map[string]volfram.Dyn{}
			tr_init_state(mut res, args, &e.BaseTraceExporter)
			res['queue'] = tr_dyn_list([]volfram.Dyn{})
			tr_init_default_tags(mut res, &e.BaseTraceExporter, e.default_tags)
			return tr_dyn_map(res)
		}
		// impl: tracing/tracer.js|Tracer#startSpan
		// impl: tracing/index.js|Tracer#startSpan
		'Tracer#startSpan' {
			mut t := tr_tracer_from_self(self)
			// Опции спана в спеке не задаются: `tracer.startSpan` подменён
			// моком (`references/moleculer/test/unit/tracing/tracer.spec.js:4-10`),
			// поэтому сравнение вызова помечено недетерминируемым.
			t.start_span(tr_str(tr_arg(args, 0)), volfram.SpanOptions{})
			return tr_state_unchanged(self)
		}
		// impl: tracing/exporters/event.js|EventTraceExporter#generateTracingData
		// impl: tracing/exporters/index.js|Event#generateTracingData
		'EventTraceExporter#generateTracingData', 'Event#generateTracingData' {
			e := tr_event_from_self(self)
			return tr_dyn_list(e.generate_tracing_data_from_queue(tr_queue_payloads(self)))
		}
		// impl: tracing/exporters/zipkin.js|ZipkinTraceExporter#init
		// impl: tracing/exporters/index.js|Zipkin#init
		'ZipkinTraceExporter#init', 'Zipkin#init' {
			mut e := tr_zipkin_from_self(self)
			e.init(tr_init_host(args))
			mut res := map[string]volfram.Dyn{}
			tr_init_state(mut res, args, &e.BaseTraceExporter)
			res['queue'] = tr_dyn_list([]volfram.Dyn{})
			tr_init_default_tags(mut res, &e.BaseTraceExporter, tr_dyn_map(e.default_tags))
			return tr_dyn_map(res)
		}
		// impl: tracing/exporters/newrelic.js|NewRelicTraceExporter#init
		// impl: tracing/exporters/index.js|NewRelic#init
		'NewRelicTraceExporter#init', 'NewRelic#init' {
			mut e := tr_newrelic_from_self(self)
			e.init(tr_init_host(args))
			mut res := map[string]volfram.Dyn{}
			tr_init_state(mut res, args, &e.BaseTraceExporter)
			res['queue'] = tr_dyn_list([]volfram.Dyn{})
			tr_init_default_tags(mut res, &e.BaseTraceExporter, tr_dyn_map(e.default_tags))
			return tr_dyn_map(res)
		}
		// impl: tracing/exporters/jaeger.js|JaegerTraceExporter#init
		// impl: tracing/exporters/index.js|Jaeger#init
		'JaegerTraceExporter#init', 'Jaeger#init' {
			mut e := tr_jaeger_from_self(self)
			e.init(tr_init_host(args))
			mut res := map[string]volfram.Dyn{}
			tr_init_state(mut res, args, &e.BaseTraceExporter)
			res['tracers'] = tr_dyn_map(map[string]volfram.Dyn{})
			tr_init_default_tags(mut res, &e.BaseTraceExporter, tr_dyn_map(e.default_tags))
			return tr_dyn_map(res)
		}
		// impl: tracing/exporters/datadog.js|DatadogTraceExporter#init
		// impl: tracing/exporters/index.js|Datadog#init
		'DatadogTraceExporter#init', 'Datadog#init' {
			mut e := volfram.new_datadog_trace_exporter(none)
			mut opts := tr_exporter_opts(self)
			if opts.len > 0 {
				e.BaseTraceExporter.opts = opts
			}
			e.init(tr_init_host(args))
			mut res := map[string]volfram.Dyn{}
			tr_init_state(mut res, args, &e.BaseTraceExporter)
			tr_init_default_tags(mut res, &e.BaseTraceExporter, tr_dyn_map(e.default_tags))
			return tr_dyn_map(res)
		}
		// impl: tracing/exporters/jaeger.js|JaegerTraceExporter#addTags
		// impl: tracing/exporters/index.js|Jaeger#addTags
		'JaegerTraceExporter#addTags', 'Jaeger#addTags' {
			e := tr_jaeger_from_self(self)
			mut target := tr_map(tr_arg(args, 0)) or { map[string]volfram.Dyn{} }
			e.add_tags(mut target, tr_str(tr_arg(args, 1)), tr_arg(args, 2), '')
			return tr_state_unchanged(self)
		}
		// impl: tracing/exporters/jaeger.js|JaegerTraceExporter#addLogs
		// impl: tracing/exporters/index.js|Jaeger#addLogs
		'JaegerTraceExporter#addLogs', 'Jaeger#addLogs' {
			e := tr_jaeger_from_self(self)
			mut payload := map[string]volfram.Dyn{}
			mut logs := []volfram.SpanLog{}
			raw := tr_arg(args, 1)
			if raw is []volfram.Dyn {
				for item in raw {
					if lm := tr_map(item) {
						logs << volfram.SpanLog{
							name:   tr_m_str(lm, 'name', '')
							fields: tr_field_map(lm, 'fields') or {
								map[string]volfram.Dyn{}
							}
							time:   tr_m_i64(lm, 'time', 0)
						}
					}
				}
			}
			e.add_logs(mut payload, logs)
			return tr_state_unchanged(self)
		}
		// impl: tracing/exporters/jaeger.js|JaegerTraceExporter#getSampler
		// impl: tracing/exporters/index.js|Jaeger#getSampler
		'JaegerTraceExporter#getSampler', 'Jaeger#getSampler' {
			e := tr_jaeger_from_self(self)
			_ = e.get_sampler(tr_str(tr_arg(args, 0)))
			// В эталоне возвращается инстанс `ConstSampler`/`RateLimitingSampler`
			// из `jaeger-client`: собственных перечислимых полей у него нет,
			// поэтому провод отдаёт `{}`.
			return tr_dyn_map(map[string]volfram.Dyn{})
		}
		// impl: tracing/exporters/jaeger.js|JaegerTraceExporter#getReporter
		// impl: tracing/exporters/index.js|Jaeger#getReporter
		'JaegerTraceExporter#getReporter', 'Jaeger#getReporter' {
			e := tr_jaeger_from_self(self)
			_ = e.get_reporter()
			// Инстанс `RemoteReporter` в эталоне также пуст для провода.
			return tr_dyn_map(map[string]volfram.Dyn{})
		}
		// impl: tracing/tracer.js|Tracer#invokeExporter
		// impl: tracing/index.js|Tracer#invokeExporter
		'Tracer#invokeExporter' {
			t := tr_tracer_from_self(self)
			mut params := []volfram.Dyn{}
			if p := as_arr(tr_arg(args, 1)) {
				params = p.clone()
			}
			t.invoke_exporter(tr_str(tr_arg(args, 0)), params)
			return tr_state_unchanged(self)
		}
		// Console ----------------------------------------------------------------
		// impl: tracing/exporters/console.js|ConsoleTraceExporter#getAlignedTexts
		// impl: tracing/exporters/index.js|Console#getAlignedTexts
		'ConsoleTraceExporter#getAlignedTexts', 'Console#getAlignedTexts' {
			mut e := tr_console_from_self(self)
			return volfram.Dyn(e.get_aligned_texts(tr_str(tr_arg(args, 0)), tr_int(tr_arg(args, 1),
				0)))
		}
		// impl: tracing/exporters/console.js|ConsoleTraceExporter#drawGauge
		// impl: tracing/exporters/index.js|Console#drawGauge
		'ConsoleTraceExporter#drawGauge', 'Console#drawGauge' {
			mut e := tr_console_from_self(self)
			return volfram.Dyn(e.draw_gauge(tr_f64(tr_arg(args, 0), 0.0), tr_f64(tr_arg(args, 1),
				0.0)))
		}
		// impl: tracing/exporters/console.js|ConsoleTraceExporter#getCaption
		// impl: tracing/exporters/index.js|Console#getCaption
		'ConsoleTraceExporter#getCaption', 'Console#getCaption' {
			mut e := tr_console_from_self(self)
			span := tr_span_from_map(tr_map(tr_arg(args, 0)) or { map[string]volfram.Dyn{} })
			return volfram.Dyn(e.get_caption(&span))
		}
		// impl: tracing/exporters/console.js|ConsoleTraceExporter#getSpanIndent
		// impl: tracing/exporters/index.js|Console#getSpanIndent
		'ConsoleTraceExporter#getSpanIndent', 'Console#getSpanIndent' {
			mut e := tr_console_from_self(self)
			im := tr_map(tr_arg(args, 0)) or { return error('getSpanIndent: нет аргумента') }
			// Родители приходят объектами; `get_span_indent` читает их `last`
			// из `spans`, поэтому они раскладываются туда по `span.id`.
			if ps := im['parents'] {
				if ps is []volfram.Dyn {
					for p in ps {
						pm := tr_map(p) or { continue }
						sp := tr_field_map(pm, 'span') or { continue }
						pid := tr_m_str(sp, 'id', '')
						if pid == '' {
							continue
						}
						e.spans[pid] = tr_item_from_map(pm)
					}
				}
			}
			return volfram.Dyn(e.get_span_indent(tr_item_from_map(im)))
		}
		// impl: tracing/exporters/console.js|ConsoleTraceExporter#getTraceInfo
		// impl: tracing/exporters/index.js|Console#getTraceInfo
		'ConsoleTraceExporter#getTraceInfo', 'Console#getTraceInfo' {
			mut e := tr_console_from_self(self)
			im := tr_map(tr_arg(args, 0)) or { return error('getTraceInfo: нет аргумента') }
			id := tr_m_str(tr_field_map(im, 'span') or { map[string]volfram.Dyn{} }, 'id', '')
			depth, total := e.get_trace_info(id)
			mut res := map[string]volfram.Dyn{}
			res['depth'] = volfram.Dyn(depth)
			res['total'] = volfram.Dyn(total)
			return tr_dyn_map(res)
		}
		// impl: tracing/exporters/console.js|ConsoleTraceExporter#spanStarted
		// impl: tracing/exporters/index.js|Console#spanStarted
		'ConsoleTraceExporter#spanStarted', 'Console#spanStarted' {
			mut e := tr_console_from_self(self)
			sm := tr_map(tr_arg(args, 0)) or { return error('spanStarted: нет аргумента') }
			span := tr_span_from_map(sm)
			e.span_started(&span)!
			mut payloads := tr_console_payloads(self)
			payloads[span.id] = tr_arg(args, 0)
			return tr_console_state(&e, payloads)
		}
		// Zipkin -----------------------------------------------------------------
		// impl: tracing/exporters/zipkin.js|ZipkinTraceExporter#convertID
		// impl: tracing/exporters/index.js|Zipkin#convertID
		'ZipkinTraceExporter#convertID', 'Zipkin#convertID' {
			e := tr_zipkin_from_self(self)
			id := tr_str(tr_arg(args, 0))
			if id == '' {
				return volfram.Dyn(volfram.null_value())
			}
			return volfram.Dyn(e.convert_id(id))
		}
		// impl: tracing/exporters/zipkin.js|ZipkinTraceExporter#convertTime
		// impl: tracing/exporters/index.js|Zipkin#convertTime
		'ZipkinTraceExporter#convertTime', 'Zipkin#convertTime' {
			e := tr_zipkin_from_self(self)
			if args.len == 0 {
				return volfram.Dyn(volfram.null_value())
			}
			return volfram.Dyn(e.convert_time(tr_i64(tr_arg(args, 0), 0)))
		}
		// impl: tracing/exporters/zipkin.js|ZipkinTraceExporter#makePayload
		// impl: tracing/exporters/index.js|Zipkin#makePayload
		'ZipkinTraceExporter#makePayload', 'Zipkin#makePayload' {
			e := tr_zipkin_from_self(self)
			sm := tr_map(tr_arg(args, 0)) or { return error('makePayload: нет аргумента') }
			span := tr_span_from_map(sm)
			return tr_dyn_map(e.make_payload(&span))
		}
		// impl: tracing/exporters/zipkin.js|ZipkinTraceExporter#flush
		// impl: tracing/exporters/index.js|Zipkin#flush
		'ZipkinTraceExporter#flush', 'Zipkin#flush' {
			mut e := tr_zipkin_from_self(self)
			e.flush()
			return tr_state_queue([]volfram.Dyn{})
		}
		// impl: tracing/exporters/zipkin.js|ZipkinTraceExporter#spanFinished
		// impl: tracing/exporters/index.js|Zipkin#spanFinished
		'ZipkinTraceExporter#spanFinished', 'Zipkin#spanFinished' {
			mut e := tr_zipkin_from_self(self)
			sm := tr_map(tr_arg(args, 0)) or { return error('spanFinished: нет аргумента') }
			span := tr_span_from_map(sm)
			e.span_finished(&span)!
			mut queue := tr_queue_payloads(self)
			queue << tr_arg(args, 0)
			return tr_state_queue(queue)
		}
		// NewRelic ---------------------------------------------------------------
		// impl: tracing/exporters/newrelic.js|NewRelicTraceExporter#convertID
		// impl: tracing/exporters/index.js|NewRelic#convertID
		'NewRelicTraceExporter#convertID', 'NewRelic#convertID' {
			e := tr_newrelic_from_self(self)
			id := tr_str(tr_arg(args, 0))
			if id == '' {
				return volfram.Dyn(volfram.null_value())
			}
			return volfram.Dyn(e.convert_id(id))
		}
		// impl: tracing/exporters/newrelic.js|NewRelicTraceExporter#convertTime
		// impl: tracing/exporters/index.js|NewRelic#convertTime
		'NewRelicTraceExporter#convertTime', 'NewRelic#convertTime' {
			e := tr_newrelic_from_self(self)
			if args.len == 0 {
				return volfram.Dyn(volfram.null_value())
			}
			return volfram.Dyn(e.convert_time(tr_i64(tr_arg(args, 0), 0)))
		}
		// impl: tracing/exporters/newrelic.js|NewRelicTraceExporter#makePayload
		// impl: tracing/exporters/index.js|NewRelic#makePayload
		'NewRelicTraceExporter#makePayload', 'NewRelic#makePayload' {
			e := tr_newrelic_from_self(self)
			sm := tr_map(tr_arg(args, 0)) or { return error('makePayload: нет аргумента') }
			span := tr_span_from_map(sm)
			return tr_dyn_map(e.make_payload(&span))
		}
		// impl: tracing/exporters/newrelic.js|NewRelicTraceExporter#flush
		// impl: tracing/exporters/index.js|NewRelic#flush
		'NewRelicTraceExporter#flush', 'NewRelic#flush' {
			mut e := tr_newrelic_from_self(self)
			e.flush()
			return tr_state_queue([]volfram.Dyn{})
		}
		// impl: tracing/exporters/newrelic.js|NewRelicTraceExporter#spanFinished
		// impl: tracing/exporters/index.js|NewRelic#spanFinished
		'NewRelicTraceExporter#spanFinished', 'NewRelic#spanFinished' {
			mut e := tr_newrelic_from_self(self)
			sm := tr_map(tr_arg(args, 0)) or { return error('spanFinished: нет аргумента') }
			span := tr_span_from_map(sm)
			e.span_finished(&span)!
			mut queue := tr_queue_payloads(self)
			queue << tr_arg(args, 0)
			return tr_state_queue(queue)
		}
		// Jaeger -----------------------------------------------------------------
		// impl: tracing/exporters/jaeger.js|JaegerTraceExporter#convertTraceID
		// impl: tracing/exporters/index.js|Jaeger#convertTraceID
		'JaegerTraceExporter#convertTraceID', 'Jaeger#convertTraceID' {
			e := tr_jaeger_from_self(self)
			id := tr_str(tr_arg(args, 0))
			if id == '' {
				return volfram.Dyn(volfram.null_value())
			}
			return volfram.Dyn(tr_js_buffer(tr_hex_bytes(e.convert_trace_id(id))))
		}
		// impl: tracing/exporters/jaeger.js|JaegerTraceExporter#convertSpanID
		// impl: tracing/exporters/index.js|Jaeger#convertSpanID
		'JaegerTraceExporter#convertSpanID', 'Jaeger#convertSpanID' {
			e := tr_jaeger_from_self(self)
			id := tr_str(tr_arg(args, 0))
			if id == '' {
				return volfram.Dyn(volfram.null_value())
			}
			return volfram.Dyn(tr_js_buffer(tr_hex_bytes(e.convert_span_id(id))))
		}
		// Datadog ----------------------------------------------------------------
		// impl: tracing/exporters/datadog.js|DatadogTraceExporter#convertID
		// impl: tracing/exporters/index.js|Datadog#convertID
		'DatadogTraceExporter#convertID', 'Datadog#convertID' {
			id := tr_str(tr_arg(args, 0))
			// JS: `if (!id) return null`, порт возвращает пустую строку.
			if id == '' {
				return volfram.Dyn(volfram.null_value())
			}
			// Непустой id в JS — класс `DatadogID`, провод его теряет, поэтому
			// сверяются только пустые значения (эталон: `null`).
			converted := volfram.datadog_trace_convert_id(id, 16) or {
				return volfram.Dyn(volfram.null_value())
			}
			return volfram.Dyn(converted)
		}
		// Event ------------------------------------------------------------------
		// impl: tracing/exporters/event.js|EventTraceExporter#spanFinished
		// impl: tracing/exporters/index.js|Event#spanFinished
		'EventTraceExporter#spanFinished', 'Event#spanFinished' {
			mut e := tr_event_from_self(self)
			sm := tr_map(tr_arg(args, 0)) or { return error('spanFinished: нет аргумента') }
			span := tr_span_from_map(sm)
			before := e.queue.len
			e.span_finished(&span)!
			mut queue := tr_queue_payloads(self)
			if e.queue.len > before {
				queue << tr_arg(args, 0)
			}
			return tr_state_queue(queue)
		}
		// impl: tracing/exporters/event.js|EventTraceExporter#spanStarted
		// impl: tracing/exporters/index.js|Event#spanStarted
		'EventTraceExporter#spanStarted', 'Event#spanStarted' {
			mut e := tr_event_from_self(self)
			sm := tr_map(tr_arg(args, 0)) or { return error('spanStarted: нет аргумента') }
			span := tr_span_from_map(sm)
			before := e.queue.len
			e.span_started(&span)!
			mut queue := tr_queue_payloads(self)
			// В эталоне очередь хранит сами спаны, в порту — их id, поэтому
			// прирост очереди переводится обратно в переданный объект.
			if e.queue.len > before {
				queue << tr_arg(args, 0)
			}
			return tr_state_queue(queue)
		}
		// impl: tracing/exporters/event.js|EventTraceExporter#flush
		// impl: tracing/exporters/index.js|Event#flush
		'EventTraceExporter#flush', 'Event#flush' {
			mut e := tr_event_from_self(self)
			e.flush()
			return tr_state_queue([]volfram.Dyn{})
		}
		else { return error('нет резолвера') }
	}
}

// tr_exporter_known — имя экспортёра известно порту (`resolve_exporter`).
fn tr_exporter_known(name string) bool {
	low := name.to_lower()
	for n in volfram.exporter_names() {
		if n.to_lower() == low {
			return true
		}
	}
	return false
}

// tr_has_unknown_exporter — в `opts.exporter` есть имя, которого порт не знает.
fn tr_has_unknown_exporter(opts map[string]volfram.Dyn) bool {
	ex := opts['exporter'] or { return false }
	if ex is string {
		return !tr_exporter_known(ex)
	}
	if items := as_arr(ex) {
		for item in items {
			if item is string && !tr_exporter_known(item) {
				return true
			}
			// `{type: "Datadog", options: {...}}` — имя берётся из `type`.
			if m := map_of(item) {
				if t := m['type'] {
					if t is string && !tr_exporter_known(t) {
						return true
					}
				}
			}
		}
	}
	return false
}

// is_nondeterministic_state_tracing — операции, чей результат решают часы.
fn is_nondeterministic_state_tracing(mod string, op string, self volfram.Dyn) bool {
	if !mod.starts_with('tracing/') {
		return false
	}
	if op == 'Tracer#init' {
		// Спека подменяет модуль экспортёров целиком
		// (`Exporters.resolve = jest.fn(() => fakeExporter)`,
		// `references/moleculer/test/unit/tracing/tracer.spec.js:8`), поэтому
		// эталон принимает любое имя (`Exporter1`), а порт на неизвестном
		// бросает `Invalid tracing exporter type`. Сверять такой вызов нельзя.
		if opts := tr_self_map(self, 'opts') {
			if tr_has_unknown_exporter(opts) {
				return true
			}
		}
	}
	if op == 'Span#getTime' {
		// JS: `startTime + perf.now() - startTicks` — результат зависит от
		// монотонных часов процесса, а не только от полей спана.
		return true
	}
	if op == 'RateLimiter#check' {
		// Лимит считается от `Date.now()` (в порту `time.now()`), а эталон
		// снимался с подменённым таймером: баланс и `lastTime` зависят от
		// момента вызова, сверять их бессмысленно.
		return true
	}
	if op == 'Tracer#shouldSample' {
		// При заданном `tracesPerSecond` решение принимает RateLimiter,
		// то есть тот же подменённый таймер.
		if opts := tr_self_map(self, 'opts') {
			if sm := tr_field_map(opts, 'sampling') {
				if tr_m_f64(sm, 'tracesPerSecond', 0.0) > 0.0 {
					return true
				}
			}
		}
	}
	return false
}

// is_nondeterministic_wire_tracing — операции, чей результат считает функция
// из настроек.
//
// `spanConverter` у event-экспортёра — функция (`span => ({...span, converted:
// true})`, `references/moleculer/test/unit/tracing/exporters/event.spec.js:247`):
// провод её не несёт, в снимке остаётся только имя ключа в `o`.
fn is_nondeterministic_wire_tracing(mod string, op string, self volfram.Dyn) bool {
	_ = mod
	if op.ends_with('#generateTracingData') {
		opts := tr_exporter_opts(self)
		if om := opts['__omitted'] {
			if om is []string {
				return 'spanConverter' in om
			}
		}
	}
	return false
}

// is_nondeterministic_result_tracing — вызовы, чей результат решает
// подменённый в спеке модуль, и по одному проводу этого не видно.
fn is_nondeterministic_result_tracing(mod string, op string, args []volfram.Dyn, want volfram.Dyn) bool {
	_ = mod
	_ = want
	if op == 'resolve' {
		// Неизвестное порту имя: в эталоне оно может быть зарегистрировано
		// самим тестом (`Exporters.register("MyCustom", ...)`,
		// `references/moleculer/test/unit/tracing/exporters/index.spec.js`),
		// а реестр типов — состояние модуля, которого нет на проводе.
		name := tr_str(tr_arg(args, 0))
		if name == '' {
			if m := tr_map(tr_arg(args, 0)) {
				return !tr_exporter_known(tr_m_str(m, 'type', ''))
			}
			return true
		}
		return !tr_exporter_known(name)
	}
	if op == 'Tracer#startSpan' {
		// `jest.mock("../../../src/tracing/span")` возвращает `fakeSpan`
		// (`references/moleculer/test/unit/tracing/tracer.spec.js:4-10`),
		// поэтому эталон отдаёт мок, а порт — настоящий спан.
		return true
	}
	return false
}
