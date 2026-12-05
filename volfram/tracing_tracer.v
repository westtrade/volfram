module volfram

// Порт `src/tracing/tracer.js` из MoleculerJS v0.15.2.
//
// `Tracer` — ядро подсистемы трейсинга: хранит опции (`enabled`, `exporter`,
// `sampling`, `actions`, `events`, `errorFields`, `stackTrace`, `defaultTags`,
// `tags`), инициализирует экспортёры (`init`), решает, сэмплировать ли спан
// (`shouldSample`), создаёт и завершает спаны (`startSpan`, `spanStarted`,
// `spanFinished`) и раздаёт их экспортёрам.
//
// Роли из JS, разложенные по порту:
//   * `this.broker` → поле `broker Dyn` (трейсеру брокер нужен только чтобы
//     отдать его экспортёрам через `broker_ref()`);
//   * `this.logger` → буферы `warnings/infos/debugs`;
//   * `Exporters.resolve()` из `exporters/index.js` → `tracer_make_exporter`;
//   * `RateLimiter` → `RateLimiter` из `tracing_rate_limiter.v`;
//   * `Span`/`SpanOptions`/`SpanHost` → `tracing_span.v`.
//
// Отличия от оригинала:
//   * `init()` возвращает `!`: в JS `resolve()` бросает `BrokerOptionsError`
//     на неизвестном экспортёре, здесь это `IError(MoleculerError)` с типом
//     `INVALID_TRACE_EXPORTER` (текст сообщения дословный);
//   * `stop()` останавливает ВСЕ экспортёры и очищает список: промисов в V
//     нет, поэтому ошибки собираются, а возвращается первая (в JS
//     `Promise.all` отклоняется первой); повторный `stop()` — no-op;
//   * `getCurrentSpan`/`setCurrentSpan`/`removeCurrentSpan` — расширение
//     порта: в `tracer.js` v0.15.2 они закомментированы (скоуп на
//     `AsyncStorage` отключён), но без них `getCurrentTraceID()` и
//     `getActiveSpanID()` всегда `null`, и middleware не может связать спаны
//     одного запроса. Здесь это стек `[]&Span`: `set` кладёт спан на вершину,
//     `remove` ищет по id с конца (вложенные спаны с одинаковым id не ломают
//     порядок);
//   * `getCurrentTraceID()`/`getActiveSpanID()` возвращают `''` вместо `null`:
//     в V у строки нет null, а `SpanOptions.trace_id == ''` и означает
//     «сгенерировать новый»;
//   * `startSpan` дополнительно наследует `traceID`/`parentID`/`sampled`
//     у текущего спана, если в опциях они пусты: это замена `opts.parentSpan`
//     (в `SpanOptions` порта нет объекта спана);
//   * `isActionEnabled`/`isEventEnabled` — расширение порта (в `tracer.js`
//     их нет): `actions`/`events` — bool, плюс маски (`action_masks`/
//     `event_masks`) через `match()`, чтобы поддержать `**`-маски из конфига
//     брокера;
//   * `rateLimit` (опция из брифа) — legacy-алиас `sampling.tracesPerSecond`;
//   * `opts.tags.action/event` в JS могут быть функцией: в V функцию в `Dyn`
//     не положить, поэтому функция вынесена в `action_tags_fn`/`event_tags_fn`,
//     а объект — в `action_tags`/`event_tags` (как в `TracingOptions`);
//   * `defaultTags`-функция — `default_tags_fn` (в JS `opts.defaultTags` тоже
//     может быть функцией);
//   * `logger_ref()` возвращает `null_value()`: в порту логгер — буферы
//     трейсера, объекта логгера у него нет;
//   * `generateUid()` — `generate_token()` из `utils.v` (в JS —
//     `broker.generateUid()`, который зовёт тот же `utils.generateToken`);
//   * `Tracer` реализует `TracerAPI` из `middlewares_tracing.v` (главный шов
//     интеграции с middleware) и `TraceExporterTracer` из
//     `tracing_exporters_base.v`;
//   * `setInterval` в `tracer.js` нет (таймеры живут в экспортёрах), поэтому
//     явный `poll`/`flush` вынесен в `tracing_index.v` (`Tracing.poll`).
//
// TODO(port): `logger_ref()` — отдавать настоящий логгер из
// `logger_factory.v`, когда `ServiceBroker` начнёт передавать его трейсеру;
// `register()` для пользовательских экспортёров по имени (см.
// `tracing_exporters_index.v`).

// tracer_max_debug_messages — предел буфера `debugs` (в JS логгер сам решает,
// что писать; здесь буфер не должен расти бесконечно).
const tracer_max_debug_messages = 1000

// tracer_default_error_fields — `errorFields` по умолчанию из `defaultsDeep`.
pub const tracer_default_error_fields = ['name', 'message', 'code', 'type', 'data']

// TracerDefaultTagsFn — `opts.defaultTags` как функция: `defaultTags(tracer)`.
pub type TracerDefaultTagsFn = fn (tracer &Tracer) map[string]Dyn

// SamplingOptions — `opts.sampling` из JS.
//
// `traces_per_second == 0` — лимитера нет (в JS `null`),
// `min_priority < 0` — порог не задан (в JS `null`).
pub struct SamplingOptions {
pub mut:
	rate              f64 = 1.0
	traces_per_second f64
	min_priority      int = -1
}

// TracerOptions — опции трейсера (`defaultsDeep` из конструктора JS).
pub struct TracerOptions {
pub mut:
	enabled      bool = true
	exporter     ?Dyn // строка, map {type, options}, []Dyn или готовый экспортёр
	sampling     SamplingOptions
	actions      bool = true
	action_masks []string // расширение порта: маски действий ('math.*', '**')
	events       bool
	event_masks  []string // расширение порта: маски событий
	error_fields []string
	stack_trace  bool
	default_tags map[string]Dyn
	// default_tags_fn — `opts.defaultTags` в виде функции (JS: isFunction).
	default_tags_fn ?TracerDefaultTagsFn
	// tags.action / tags.event в JS: объект либо функция.
	action_tags    map[string]Dyn
	event_tags     map[string]Dyn
	action_tags_fn ?TracingTagFn
	event_tags_fn  ?TracingTagFn
	// rate_limit — legacy-алиас `sampling.tracesPerSecond` (из брифа).
	rate_limit f64
}

// TraceExporter — общий интерфейс экспортёра трейсов.
//
// В JS экспортёр — наследник `Exporters.Base`; в V наследования нет, поэтому
// интерфейс описывает ровно те методы, которые вызывает трейсер.
pub interface TraceExporter {
mut:
	init(tracer TraceExporterTracer)
	stop() !
	span_started(span &Span) !
	span_finished(span &Span) !
	send_span(span &Span) !
}

// TracerSpanCell — heap-ячейка для `&Span`: адрес локальной переменной в V
// не переживает возврат из функции, а `TracerAPI.start_span` обязан вернуть
// указатель на живой спан.
@[heap]
struct TracerSpanCell {
mut:
	span Span
}

// Tracer — порт класса `Tracer`.
@[heap]
pub struct Tracer {
pub mut:
	// broker — брокер, которому принадлежит трейсер (в JS `this.broker`).
	broker Dyn
	opts   TracerOptions
	// default_tags — вычисленные `opts.defaultTags` (после `init`).
	default_tags map[string]Dyn
	// exporters — инициализированные экспортёры в порядке конфига.
	exporters []TraceExporter
	// rate_limiter — лимитер `sampling.tracesPerSecond` (в JS `rateLimiter`).
	rate_limiter RateLimiter
	// has_rate_limiter — в JS проверяется `if (this.rateLimiter)`.
	has_rate_limiter bool
	// sample_counter — счётчик дробного `sampling.rate`.
	sample_counter int
	// span_stack — контекст запроса (замена отключённого AsyncStorage-скоупа).
	span_stack  []&Span
	initialized bool
	stopped     bool
	// warnings/infos/debugs — замена `this.logger` (pino в JS).
	warnings []string
	infos    []string
	debugs   []string
}

// new_tracer — конструктор `new Tracer(broker, opts)`.
//
// `broker` привязывается отдельно (в JS приходит первым аргументом), потому
// что опции трейсера в порту строятся до брокера.
pub fn new_tracer(opts TracerOptions) Tracer {
	mut o := opts
	if o.error_fields.len == 0 {
		mut fields := []string{}
		for f in tracer_default_error_fields {
			fields << f
		}
		o.error_fields = fields
	}
	// JS: if (stackTrace && errorFields.indexOf("stack") === -1) push("stack").
	if o.stack_trace && !o.error_fields.contains('stack') {
		o.error_fields << 'stack'
	}

	mut t := Tracer{
		broker:       null_value()
		opts:         o
		default_tags: map[string]Dyn{}
		exporters:    []TraceExporter{}
		span_stack:   []&Span{}
		warnings:     []string{}
		infos:        []string{}
		debugs:       []string{}
	}

	// JS: tracesPerSecond != null && tracesPerSecond > 0 → rateLimiter.
	tps := if o.rate_limit > 0 { o.rate_limit } else { o.sampling.traces_per_second }
	if tps > 0 {
		t.rate_limiter = new_rate_limiter(RateLimiterOptions{
			traces_per_second: tps
		})
		t.has_rate_limiter = true
	}

	// JS: logger.info("Tracing: Enabled") в конструкторе.
	if o.enabled {
		t.infos << 'Tracing: Enabled'
	}
	return t
}

// new_tracer_from_bool — `new Tracer(broker, true|false)`.
pub fn new_tracer_from_bool(enabled bool) Tracer {
	return new_tracer(TracerOptions{
		enabled: enabled
	})
}

// new_tracer_from_map — `new Tracer(broker, broker.options.tracing)`.
pub fn new_tracer_from_map(opts map[string]Dyn) Tracer {
	return new_tracer(tracer_opts_from_map(opts))
}

// tracer_opts_from_map — разбор `opts.tracing` брокера в `TracerOptions`.
//
// Недостающие ключи берутся из умолчаний JS (`defaultsDeep`): `enabled: true`,
// `exporter: null`, `sampling: {rate: 1.0, tracesPerSecond: null,
// minPriority: null}`, `actions: true`, `events: false`,
// `errorFields: ["name","message","code","type","data"]`, `stackTrace: false`,
// `defaultTags: null`, `tags: {action: null, event: null}`.
pub fn tracer_opts_from_map(opts map[string]Dyn) TracerOptions {
	mut m := opts.clone()
	defaults_deep(mut m, map[string]Dyn{
		'enabled':     Dyn(true)
		'exporter':    null_value()
		'actions':     Dyn(true)
		'events':      Dyn(false)
		'stackTrace':  Dyn(false)
		'defaultTags': null_value()
	})

	mut o := TracerOptions{
		enabled:     as_bool(m['enabled'] or { Dyn(true) })
		stack_trace: as_bool(m['stackTrace'] or { Dyn(false) })
	}

	// actions/events: bool из JS либо []string-маски (расширение порта).
	if v := m['actions'] {
		if v is []Dyn {
			// Поле читается заново: после `is` V сужает тип `v` до `[]Dyn`,
			// и вызов `as_string_list(Dyn)` даёт несовместимый тип в C.
			o.action_masks = as_string_list(m['actions'] or { Dyn('') })
			o.actions = true
		} else {
			o.actions = as_bool(v)
		}
	}
	if v := m['events'] {
		if v is []Dyn {
			o.event_masks = as_string_list(m['events'] or { Dyn('') })
			o.events = true
		} else {
			o.events = as_bool(v)
		}
	}

	if v := m['exporter'] {
		if !is_null(v) {
			o.exporter = v
		}
	}
	if v := m['errorFields'] {
		o.error_fields = as_string_list(m['errorFields'] or { Dyn('') })
	}
	if v := m['defaultTags'] {
		if v is map[string]Dyn {
			o.default_tags = v
		}
	}
	if v := m['sampling'] {
		if v is map[string]Dyn {
			if r := v['rate'] {
				o.sampling.rate = as_f64(r)
			}
			if r := v['tracesPerSecond'] {
				if !is_null(r) {
					o.sampling.traces_per_second = as_f64(r)
				}
			}
			if r := v['minPriority'] {
				if !is_null(r) {
					o.sampling.min_priority = as_int(r)
				}
			}
		}
	}
	if v := m['tags'] {
		if v is map[string]Dyn {
			if a := v['action'] {
				if a is map[string]Dyn {
					o.action_tags = a
				}
			}
			if e := v['event'] {
				if e is map[string]Dyn {
					o.event_tags = e
				}
			}
		}
	}
	if v := m['rateLimit'] {
		if !is_null(v) {
			o.rate_limit = as_f64(v)
		}
	}
	// JS: `errorFields` входит в `defaultsDeep` конструктора — умолчание
	// проставляется здесь, чтобы `tracer_opts_from_map` уже отдавал готовые
	// опции (как `this.opts` в JS).
	if o.error_fields.len == 0 {
		mut fields := []string{}
		for f in tracer_default_error_fields {
			fields << f
		}
		o.error_fields = fields
	}
	return o
}

// ---------------------------------------------------------------------------
// Жизненный цикл
// ---------------------------------------------------------------------------

// init — инициализация (`init()` из JS): вычисляет `defaultTags` и создаёт
// экспортёры из `opts.exporter`. Если трейсинг выключен — ничего не делает.
pub fn (mut t Tracer) init() ! {
	if !t.opts.enabled {
		return
	}

	// JS: defaultTags = isFunction(opts.defaultTags) ? defaultTags(this) : opts.defaultTags.
	if f := t.opts.default_tags_fn {
		t.default_tags = f(t)
	} else if t.opts.default_tags.len > 0 {
		t.default_tags = t.opts.default_tags.clone()
	}

	if e := t.opts.exporter {
		if !is_null(e) {
			// JS: _.compact(Array.isArray(exporter) ? exporter : [exporter]).
			list := tracer_exporter_list(e)
			for item in list {
				mut ex := tracer_make_exporter(item) or { return err }
				ex.init(TraceExporterTracer(t))
				t.exporters << ex
			}
			names := t.exporter_name_list()
			if names.len > 0 {
				plural := if names.len > 1 { 's' } else { '' }
				t.infos << 'Tracing exporter${plural}: ${names.join(', ')}'
			}
		}
	}

	t.initialized = true
}

// stop — остановить все экспортёры (`stop()` из JS, где это `Promise.all`).
//
// В отличие от JS, список после остановки очищается: повторный `stop()` —
// no-op, а не повторная остановка тех же экспортёров.
pub fn (mut t Tracer) stop() ! {
	mut errs := []IError{}
	for mut e in t.exporters {
		e.stop() or { errs << err }
	}
	t.exporters = []TraceExporter{}
	t.stopped = true
	if errs.len > 0 {
		return errs[0]
	}
}

// is_enabled — `isEnabled()` из JS.
pub fn (t &Tracer) is_enabled() bool {
	return t.opts.enabled
}

// ---------------------------------------------------------------------------
// Сэмплирование
// ---------------------------------------------------------------------------

// should_sample — порт `shouldSample(span)`.
//
// Порядок проверок как в JS: `minPriority` → лимитер `tracesPerSecond` →
// `rate == 0` → `rate == 1` → дробный счётчик.
pub fn (mut t Tracer) should_sample(span &Span) bool {
	if t.opts.sampling.min_priority >= 0 && span.priority < t.opts.sampling.min_priority {
		return false
	}
	if t.has_rate_limiter {
		return t.rate_limiter.allow()
	}
	rate := t.opts.sampling.rate
	if rate == 0.0 {
		return false
	}
	if rate == 1.0 {
		return true
	}
	// JS: if (++sampleCounter * rate >= 1.0) { sampleCounter = 0; return true; }
	t.sample_counter++
	if f64(t.sample_counter) * rate >= 1.0 {
		t.sample_counter = 0
		return true
	}
	return false
}

// ---------------------------------------------------------------------------
// Спаны
// ---------------------------------------------------------------------------

// start_span — порт `startSpan(name, opts)`.
//
// В JS опции собираются как `Object.assign({type: "custom",
// defaultTags: this.defaultTags}, parentOpts, opts)`. Здесь роль
// `opts.parentSpan` играет наследование от текущего спана.
pub fn (mut t Tracer) start_span(name string, opts SpanOptions) &Span {
	mut o := opts
	if o.trace_id == '' && o.parent_id == '' {
		if parent := t.get_current_span() {
			o.trace_id = parent.trace_id
			o.parent_id = parent.id
			if !o.has_sampled {
				o.sampled = parent.sampled
				o.has_sampled = true
			}
		}
	}
	if o.default_tags.len == 0 && t.default_tags.len > 0 {
		o.default_tags = t.default_tags.clone()
	}
	if o.typ == '' {
		o.typ = 'custom'
	}

	mut cell := &TracerSpanCell{
		span: new_span_with_host(name, o, t.span_host())
	}
	cell.span.start_now()
	return &cell.span
}

// finish_span — завершить спан (`span.finish()`), если он ещё активен.
//
// Повторный вызов — no-op: в JS `finish()` тоже не защищён, но двойной финиш
// ломает дерево спанов в консольном экспортёре.
pub fn (mut t Tracer) finish_span(span &Span) {
	if span.is_active() {
		span.finish_now()
	}
}

// span_started — хук `SpanHost.spanStarted` (JS: `spanStarted(span)`).
pub fn (mut t Tracer) span_started(span &Span) {
	t.set_current_span(span)
	t.log_debug("[${span.id}] Span '${span.name}' is started.")
	// JS: if (span.sampled) this.invokeExporter("spanStarted", [span]).
	if span.sampled {
		t.invoke_exporter_started(span)
	}
}

// span_finished — хук `SpanHost.spanFinished` (JS: `spanFinished(span)`).
pub fn (mut t Tracer) span_finished(span &Span) {
	t.remove_current_span(span)
	if span.sampled {
		t.invoke_exporter_finished(span)
	}
}

// invoke_exporter — раздать произвольный метод экспортёрам (`invokeExporter`).
//
// Эталон проверяет `this.exporter` (единственное число), хотя конструктор
// заполняет `this.exporters`, поэтому метод всегда ничего не делает — порт
// повторяет это поведение (раздача хуков живёт в `invoke_exporter_started`/
// `invoke_exporter_finished`). Ссылка:
// `references/moleculer/src/tracing/tracer.js:240-244`.
pub fn (t &Tracer) invoke_exporter(method string, args []Dyn) {
	_ = t
	_ = method
	_ = args
}

// invoke_exporter_started — раздать `spanStarted` всем экспортёрам.
fn (mut t Tracer) invoke_exporter_started(span &Span) {
	for mut e in t.exporters {
		e.span_started(span) or { t.handle_exporter_error('span_started', err) }
	}
}

// handle_exporter_error — записать ошибку экспортёра в `warnings`.
//
// `is_not_implemented_error` отбрасывается: так `BaseTraceExporter` сообщает
// о непереопределённых хуках, а это не ошибка конфигурации.
fn (mut t Tracer) handle_exporter_error(method string, err IError) {
	if is_not_implemented_error(err) {
		return
	}
	t.warnings << 'Exporter error in ${method}: ${err.msg()}'
}

// invoke_exporter_finished — раздать `spanFinished` всем экспортёрам.
fn (mut t Tracer) invoke_exporter_finished(span &Span) {
	for mut e in t.exporters {
		e.span_finished(span) or { t.handle_exporter_error('span_finished', err) }
	}
}

// ---------------------------------------------------------------------------
// Контекст запроса (в JS — отключённый AsyncStorage-скоуп)
// ---------------------------------------------------------------------------

// set_current_span — сделать спан текущим (`setCurrentSpan`).
pub fn (mut t Tracer) set_current_span(span &Span) {
	t.span_stack << span
}

// get_current_span — текущий (самый вложенный) спан (`getCurrentSpan`).
pub fn (t &Tracer) get_current_span() ?&Span {
	if t.span_stack.len == 0 {
		return none
	}
	return t.span_stack[t.span_stack.len - 1]
}

// remove_current_span — убрать спан из контекста (`removeCurrentSpan`).
pub fn (mut t Tracer) remove_current_span(span &Span) {
	mut idx := -1
	for i := t.span_stack.len - 1; i >= 0; i-- {
		if t.span_stack[i].id == span.id {
			idx = i
			break
		}
	}
	if idx >= 0 {
		t.span_stack.delete(idx)
	}
}

// get_current_trace_id — `traceID` текущего запроса (`getCurrentTraceID`).
//
// В JS метод возвращает `null` (скоуп отключён); здесь — `''`, чтобы
// middleware мог подставить значение в `ctx.request_id` без проверок.
pub fn (t &Tracer) get_current_trace_id() string {
	if span := t.get_current_span() {
		return span.trace_id
	}
	return ''
}

// get_active_span_id — id текущего спана (`getActiveSpanID`).
pub fn (t &Tracer) get_active_span_id() string {
	if span := t.get_current_span() {
		return span.id
	}
	return ''
}

// active_spans_count — глубина стека контекста (диагностика/тесты).
pub fn (t &Tracer) active_spans_count() int {
	return t.span_stack.len
}

// ---------------------------------------------------------------------------
// Фильтры действий/событий (расширение порта)
// ---------------------------------------------------------------------------

// is_action_enabled — нужно ли трассировать действие `name`.
//
// `actions == false` — выключено всё; пустые маски — включено всё; иначе
// имя должно подойти хотя бы под одну маску (`match`, поддерживает `*`/`**`).
pub fn (t &Tracer) is_action_enabled(name string) bool {
	return tracer_filter_allows(t.opts.actions, t.opts.action_masks, name)
}

// is_event_enabled — нужно ли трассировать событие `name`.
pub fn (t &Tracer) is_event_enabled(name string) bool {
	return tracer_filter_allows(t.opts.events, t.opts.event_masks, name)
}

// tracer_filter_allows — общая логика фильтра по маскам.
fn tracer_filter_allows(enabled bool, masks []string, name string) bool {
	if !enabled {
		return false
	}
	if masks.len == 0 {
		return true
	}
	for mask in masks {
		// `if match(...)` не парсится: `match` — ключевое слово V.
		ok := match(name, mask)
		if ok {
			return true
		}
	}
	return false
}

// ---------------------------------------------------------------------------
// Швы: SpanHost, TracerAPI, TraceExporterTracer
// ---------------------------------------------------------------------------

// span_host — хуки, которые `Span` зовёт при старте/финише
// (в JS спан держит ссылку на трейсер и зовёт его методы напрямую).
pub fn (t &Tracer) span_host() SpanHost {
	mut tp := t
	return SpanHost{
		generate_id:   fn [tp] () string {
			return tp.generate_uid()
		}
		should_sample: fn [mut tp] (span &Span) bool {
			return tp.should_sample(span)
		}
		span_started:  fn [mut tp] (span &Span) {
			tp.span_started(span)
		}
		span_finished: fn [mut tp] (span &Span) {
			tp.span_finished(span)
		}
		start_span:    fn [mut tp] (name string, opts SpanOptions) &Span {
			return tp.start_span(name, opts)
		}
		logger:        fn [mut tp] (level string, message string, fields map[string]Dyn) {
			if level == 'debug' {
				tp.log_debug(message)
			}
			_ = fields
		}
	}
}

// middleware_options — опции tracing-middleware, связанные с этим трейсером.
//
// Главный шов интеграции: `middlewares_tracing.v` создаёт спаны через
// `TracerAPI`, и трейсер закрывает его (start_span/finish_span + текущий
// контекст).
pub fn (t &Tracer) middleware_options(node_id string) TracingOptions {
	mut o := TracingOptions{
		enabled: t.opts.enabled
		actions: t.opts.actions
		events:  t.opts.events
		node_id: node_id
	}
	o.tracer = TracerAPI(t)
	o.span_host = t.span_host()
	if t.opts.action_tags.len > 0 {
		o.action_tags = t.opts.action_tags
	}
	if t.opts.event_tags.len > 0 {
		o.event_tags = t.opts.event_tags
	}
	o.action_tags_fn = t.opts.action_tags_fn
	o.event_tags_fn = t.opts.event_tags_fn
	return o
}

// broker_ref — `tracer.broker` для базового экспортёра.
pub fn (t &Tracer) broker_ref() Dyn {
	return t.broker
}

// logger_ref — `tracer.logger` для базового экспортёра.
//
// В порту логгера-объекта нет: всё, что трейсер пишет, оседает в
// `warnings/infos/debugs`, поэтому экспортёру отдаётся `null_value()`.
pub fn (t &Tracer) logger_ref() Dyn {
	return null_value()
}

// error_fields — `tracer.opts.errorFields` (нужно `errorToObject`).
pub fn (t &Tracer) error_fields() []string {
	return t.opts.error_fields
}

// generate_uid — `broker.generateUid()` (в JS — `utils.generateToken()`).
pub fn (t &Tracer) generate_uid() string {
	return generate_token()
}

// ---------------------------------------------------------------------------
// Экспортёры
// ---------------------------------------------------------------------------

// exporter_name_list — имена инициализированных экспортёров.
pub fn (t &Tracer) exporter_name_list() []string {
	mut out := []string{}
	for e in t.exporters {
		out << tracer_exporter_type_name(e)
	}
	return out
}

// exporters_count — число инициализированных экспортёров.
pub fn (t &Tracer) exporters_count() int {
	return t.exporters.len
}

// tracer_exporter_list — `_.compact(Array.isArray(x) ? x : [x])`.
fn tracer_exporter_list(v Dyn) []Dyn {
	mut out := []Dyn{}
	if v is []Dyn {
		for item in v {
			if !trace_is_falsy(item) && !is_null(item) {
				out << item
			}
		}
		return out
	}
	if !trace_is_falsy(v) && !is_null(v) {
		out << v
	}
	return out
}

// tracer_make_exporter — `Exporters.resolve(opt)` + приведение к интерфейсу.
//
// Готовый экспортёр (в `Dyn` лежит `TraceExporter`) возвращается как есть;
// строка или `{type, options}` уходят в `resolve_exporter`.
fn tracer_make_exporter(item Dyn) !TraceExporter {
	if item is TraceExporter {
		return item as TraceExporter
	}
	resolved := resolve_exporter(item) or { return err }
	if resolved.value is TraceExporter {
		return resolved.value as TraceExporter
	}
	return IError(moleculer_error("Invalid tracing exporter type '${index_value_name(item)}'.",
		500, 'INVALID_TRACE_EXPORTER', {
		'type': Dyn(index_value_name(item))
	}))
}

// tracer_exporter_type_name — `broker.getConstructorName(exporter)`.
fn tracer_exporter_type_name(e TraceExporter) string {
	if e is ConsoleTraceExporter {
		return 'Console'
	}
	if e is DatadogTraceExporter {
		return 'Datadog'
	}
	if e is DatadogSimpleTraceExporter {
		return 'DatadogSimple'
	}
	if e is EventTraceExporter {
		return 'Event'
	}
	if e is JaegerTraceExporter {
		return 'Jaeger'
	}
	if e is ZipkinTraceExporter {
		return 'Zipkin'
	}
	if e is NewRelicTraceExporter {
		return 'NewRelic'
	}
	if e is BaseTraceExporter {
		return 'Base'
	}
	return 'Unknown'
}

// ---------------------------------------------------------------------------
// Логи (замена `this.logger`)
// ---------------------------------------------------------------------------

// log_info — замена `logger.info` (буфер `infos`).
pub fn (mut t Tracer) log_info(message string) {
	t.infos << message
}

// log_warn — замена `logger.warn` (буфер `warnings`).
pub fn (mut t Tracer) log_warn(message string) {
	t.warnings << message
}

// log_debug — замена `logger.debug` (буфер `debugs`, ограничен по длине).
pub fn (mut t Tracer) log_debug(message string) {
	t.debugs << message
	if t.debugs.len > tracer_max_debug_messages {
		t.debugs.delete(0)
	}
}

// str — краткое описание трейсера.
pub fn (t &Tracer) str() string {
	return 'Tracer{enabled: ${t.opts.enabled}, exporters: ${t.exporters.len}, spans: ${t.span_stack.len}}'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &TracerOptions) str() string {
	return 'TracerOptions'
}
