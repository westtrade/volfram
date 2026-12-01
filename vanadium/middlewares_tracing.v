module vanadium

// Порт `references/moleculer/src/middlewares/tracing.js` (Moleculer v0.14.35).
//
// Отличия от JS:
//   - Middleware строится из `TracingOptions`, а не из `broker` (`broker.tracer`,
//     `broker.isTracingEnabled()` остались за кадром; тест подаёт опции напрямую).
//   - `Tracer` из Moleculer в этом порте ещё не реализован: объявлен интерфейс
//     `TracerAPI` (+ `// TODO(port)`), а если трейсер не задан — спаны создаются
//     напрямую через `tracing_span.v` и `SpanHost` (`tracing_start/tracing_finish`).
//   - `ctx.startSpan/finishSpan` из JS не используются (в `context.v` они заглушки):
//     спаны кладутся в `ctx.span` (id) и `ctx.tracing` (sampled), как в JS.
//   - `_.pick` реализован через `tracing_pick`; `safetyObject` — общий
//     `safety_object` из `utils.v`.
//   - `ctx.meta` в этом порте всегда `map[string]Dyn`, поэтому `meta`-тег
//     добавляется без проверки типа.
//   - `ctx.eventName`/`ctx.eventType` берутся из контекста; если имя пустое —
//     из определения события.
//   - `tracer.opts.tags.action/event` могут быть функцией или map'ой — как в JS.

// TODO(port): полноценный `Tracer` (startSpan/getCurrentTraceID/getActiveSpanID,
// sampling, exporters). Пока интерфейс описывает минимум, нужный middleware.
pub interface TracerAPI {
	get_current_trace_id() string
	get_active_span_id() string
	start_span(name string, opts SpanOptions) &Span
	finish_span(span &Span)
}

pub type TracingTagFn = fn (ctx &Context, res ?Dyn) ?map[string]Dyn
pub type TracingSpanNameFn = fn (ctx &Context) string

// Результат `defaultsDeep({}, action.tracing, {enabled: true})` в JS.
pub struct TracingSettings {
pub mut:
	enabled      bool = true
	tags_fn      ?TracingTagFn
	tags_map     map[string]Dyn
	has_tags_map bool
	safety_tags  bool
	span_name    string
	span_name_fn ?TracingSpanNameFn
}

pub struct TracingOptions {
pub mut:
	enabled        bool = true
	actions        bool = true
	events         bool = true
	node_id        string
	tracer         ?TracerAPI
	span_host      SpanHost
	action_tags    map[string]Dyn
	event_tags     map[string]Dyn
	action_tags_fn ?TracingTagFn
	event_tags_fn  ?TracingTagFn
}

pub fn tracing_middleware(opts TracingOptions) Middleware {
	mut mw := Middleware{
		name: 'Tracing'
	}
	if !opts.enabled {
		return mw
	}
	if opts.actions {
		mw.local_action = fn [opts] (handler ActionHandler, action Dyn) ActionHandler {
			settings := tracing_settings_from(action)
			if !settings.enabled {
				return handler
			}
			return fn [opts, settings, handler] (ctx &Context) !AnyValue {
				mut mc := unsafe { &Context(ctx) }
				return tracing_wrap_action(opts, settings, handler, mut mc)
			}
		}
	}
	if opts.events {
		mw.local_event = fn [opts] (handler ActionHandler, event Dyn) EventHandler {
			settings := tracing_settings_from(event)
			if !settings.enabled {
				return handler
			}
			return fn [opts, settings, handler] (ctx &Context) !AnyValue {
				mut mc := unsafe { &Context(ctx) }
				return tracing_wrap_event(opts, settings, handler, mut mc)
			}
		}
	}
	return mw
}

// ---------------------------------------------------------------------------
// Action
// ---------------------------------------------------------------------------

fn tracing_wrap_action(opts TracingOptions, settings TracingSettings, handler ActionHandler, mut ctx &Context) !AnyValue {
	if ctx.request_id == '' {
		ctx.request_id = tracing_current_trace_id(opts)
	}
	if ctx.parent_id == '' {
		ctx.parent_id = tracing_active_span_id(opts)
	}

	mut tags := tracing_action_base_tags(opts, ctx)
	tracing_apply_tag_rules(mut tags, settings, opts.action_tags_fn, opts.action_tags,
		ctx, none)
	if settings.safety_tags {
		tags = tracing_safety(tags)
	}

	span_name := tracing_span_name(settings, "action '${tracing_ctx_action_name(ctx)}'", ctx)
	mut span_opts := SpanOptions{
		id:           ctx.id
		typ:          'action'
		trace_id:     ctx.request_id
		parent_id:    ctx.parent_id
		service_info: tracing_service_info(ctx.service)
		tags:         tags
	}
	if t := ctx.tracing {
		span_opts.sampled = as_bool(t)
		span_opts.has_sampled = true
	}
	span := tracing_start(opts, span_name, span_opts)
	ctx.tracing = Dyn(span.sampled)
	ctx.span = Dyn(span.id)

	res := handler(ctx) or {
		span.set_error(err.msg())
		tracing_finish(opts, span)
		return IError(err)
	}

	mut resp_tags := map[string]Dyn{}
	resp_tags['fromCache'] = Dyn(ctx.cached_result)
	tracing_apply_response_rules(mut resp_tags, settings, opts.action_tags_fn,
		opts.action_tags, ctx, res.value)
	span.add_tags(resp_tags)
	tracing_finish(opts, span)
	return res
}

fn tracing_action_base_tags(opts TracingOptions, ctx &Context) map[string]Dyn {
	mut tags := map[string]Dyn{}
	tags['callingLevel'] = Dyn(ctx.level)
	name, raw := tracing_action_info(ctx.action)
	if name != '' || raw != '' {
		mut action_info := map[string]Dyn{}
		if name != '' {
			action_info['name'] = Dyn(name)
		}
		if raw != '' {
			action_info['rawName'] = Dyn(raw)
		}
		tags['action'] = Dyn(action_info)
	}
	tags['remoteCall'] = Dyn(ctx.node_id != opts.node_id)
	tags['callerNodeID'] = Dyn(ctx.node_id)
	tags['nodeID'] = Dyn(opts.node_id)
	mut options := map[string]Dyn{}
	options['timeout'] = Dyn(tracing_timeout(ctx.options.timeout))
	options['retries'] = Dyn(tracing_retries(ctx.options.retries))
	tags['options'] = Dyn(options)
	tags['requestID'] = Dyn(ctx.request_id)
	return tags
}

// ---------------------------------------------------------------------------
// Event
// ---------------------------------------------------------------------------

fn tracing_wrap_event(opts TracingOptions, settings TracingSettings, handler ActionHandler, mut ctx &Context) !AnyValue {
	if ctx.request_id == '' {
		ctx.request_id = tracing_current_trace_id(opts)
	}
	if ctx.parent_id == '' {
		ctx.parent_id = tracing_active_span_id(opts)
	}

	mut tags := tracing_event_base_tags(opts, ctx)
	tracing_apply_tag_rules(mut tags, settings, opts.event_tags_fn, opts.event_tags,
		ctx, none)
	if settings.safety_tags {
		tags = tracing_safety(tags)
	}

	service_name := tracing_service_full_name(ctx.service)
	span_name := tracing_span_name(settings, "event '${tracing_ctx_event_name(ctx)}' in '${service_name}'", ctx)
	mut span_opts := SpanOptions{
		id:           ctx.id
		typ:          'event'
		trace_id:     ctx.request_id
		parent_id:    ctx.parent_id
		service_info: tracing_service_info(ctx.service)
		tags:         tags
	}
	if t := ctx.tracing {
		span_opts.sampled = as_bool(t)
		span_opts.has_sampled = true
	}
	span := tracing_start(opts, span_name, span_opts)
	ctx.tracing = Dyn(span.sampled)
	ctx.span = Dyn(span.id)

	res := handler(ctx) or {
		span.set_error(err.msg())
		tracing_finish(opts, span)
		return IError(err)
	}

	mut resp_tags := map[string]Dyn{}
	tracing_apply_response_rules(mut resp_tags, settings, opts.event_tags_fn,
		opts.event_tags, ctx, res.value)
	span.add_tags(resp_tags)
	tracing_finish(opts, span)
	return res
}

fn tracing_event_base_tags(opts TracingOptions, ctx &Context) map[string]Dyn {
	mut tags := map[string]Dyn{}
	mut name, group := tracing_event_info(ctx.event)
	if name == '' {
		name = ctx.event_name
	}
	mut event_info := map[string]Dyn{}
	event_info['name'] = Dyn(name)
	event_info['group'] = Dyn(group)
	tags['event'] = Dyn(event_info)
	tags['eventName'] = Dyn(name)
	event_type := if ctx.event_type != '' { ctx.event_type } else { 'emit' }
	tags['eventType'] = Dyn(event_type)
	tags['callerNodeID'] = Dyn(ctx.node_id)
	tags['callingLevel'] = Dyn(ctx.level)
	tags['remoteCall'] = Dyn(ctx.node_id != opts.node_id)
	tags['nodeID'] = Dyn(opts.node_id)
	tags['requestID'] = Dyn(ctx.request_id)
	return tags
}

// ---------------------------------------------------------------------------
// Tags
// ---------------------------------------------------------------------------

fn tracing_apply_tag_rules(mut tags map[string]Dyn, settings TracingSettings, global_fn ?TracingTagFn, global_map map[string]Dyn, ctx &Context, res ?Dyn) {
	if f := tracing_resolve_tag_fn(settings, global_fn) {
		if r := f(ctx, res) {
			for k, v in r {
				tags[k] = v
			}
		}
		return
	}
	tag_map := tracing_resolve_tag_map(settings, global_map)
	tracing_apply_tag_map(mut tags, tag_map, ctx)
}

fn tracing_apply_response_rules(mut tags map[string]Dyn, settings TracingSettings, global_fn ?TracingTagFn, global_map map[string]Dyn, ctx &Context, res Dyn) {
	if f := tracing_resolve_tag_fn(settings, global_fn) {
		if r := f(ctx, res) {
			for k, v in r {
				tags[k] = v
			}
		}
		return
	}
	tag_map := tracing_resolve_tag_map(settings, global_map)
	if 'response' !in tag_map {
		return
	}
	spec := tag_map['response'] or { Dyn(0) }
	if spec is bool {
		if spec as bool {
			if res is map[string]Dyn {
				m := res.clone()
				tags['response'] = Dyn(m)
			} else {
				tags['response'] = res
			}
		}
		return
	}
	if spec is []Dyn {
		arr := spec
		if res is map[string]Dyn {
			m := res.clone()
			tags['response'] = Dyn(tracing_pick(m, arr))
		}
	}
}

// `_.pick` из lodash: берёт только перечисленные ключи.
fn tracing_pick(src map[string]Dyn, keys []Dyn) map[string]Dyn {
	mut out := map[string]Dyn{}
	for k in keys {
		key := as_string(k)
		if key in src {
			out[key] = src[key] or { Dyn(0) }
		}
	}
	return out
}

fn tracing_apply_tag_map(mut tags map[string]Dyn, tag_map map[string]Dyn, ctx &Context) {
	if 'params' in tag_map {
		spec := tag_map['params'] or { Dyn(0) }
		if spec is bool {
			if spec as bool {
				params := ctx.params
				if params is map[string]Dyn {
					m := params.clone()
					tags['params'] = Dyn(m)
				} else {
					tags['params'] = params
				}
			}
		} else if spec is []Dyn {
			arr := spec
			params := ctx.params
			if params is map[string]Dyn {
				m := params.clone()
				tags['params'] = Dyn(tracing_pick(m, arr))
			}
		}
	}
	if 'meta' in tag_map {
		spec := tag_map['meta'] or { Dyn(0) }
		if spec is bool {
			if spec as bool {
				tags['meta'] = Dyn(ctx.meta.clone())
			}
		}
	}
}

fn tracing_resolve_tag_fn(settings TracingSettings, global_fn ?TracingTagFn) ?TracingTagFn {
	if f := settings.tags_fn {
		return f
	}
	if !settings.has_tags_map {
		if f := global_fn {
			return f
		}
	}
	return none
}

fn tracing_resolve_tag_map(settings TracingSettings, global_map map[string]Dyn) map[string]Dyn {
	mut m := map[string]Dyn{}
	m['params'] = Dyn(true)
	for k, v in global_map {
		m[k] = v
	}
	if settings.has_tags_map {
		for k, v in settings.tags_map {
			m[k] = v
		}
	}
	return m
}

fn tracing_safety(tags map[string]Dyn) map[string]Dyn {
	safe := safety_object(Dyn(tags))
	if safe is map[string]Dyn {
		return safe.clone()
	}
	return tags
}

// ---------------------------------------------------------------------------
// Spans
// ---------------------------------------------------------------------------

// SpanCell держит спан в куче: `&Span` на локальную переменную в V не переживает
// возврат из функции, поэтому спан кладётся в @[heap]-ячейку.
@[heap]
struct SpanCell {
mut:
	span Span
}

fn tracing_start(opts TracingOptions, name string, span_opts SpanOptions) &Span {
	if t := opts.tracer {
		return t.start_span(name, span_opts)
	}
	mut cell := &SpanCell{
		span: new_span_with_host(name, span_opts, opts.span_host)
	}
	cell.span.start_now()
	return &cell.span
}

fn tracing_finish(opts TracingOptions, span &Span) {
	if t := opts.tracer {
		t.finish_span(span)
		return
	}
	span.finish_now()
}

fn tracing_current_trace_id(opts TracingOptions) string {
	if t := opts.tracer {
		return t.get_current_trace_id()
	}
	return ''
}

fn tracing_active_span_id(opts TracingOptions) string {
	if t := opts.tracer {
		return t.get_active_span_id()
	}
	return ''
}

fn tracing_span_name(settings TracingSettings, default_name string, ctx &Context) string {
	if f := settings.span_name_fn {
		return f(ctx)
	}
	if settings.span_name != '' {
		return settings.span_name
	}
	return default_name
}

// ---------------------------------------------------------------------------
// Service info
// ---------------------------------------------------------------------------

fn tracing_service_info(service ?Dyn) SpanServiceInfo {
	if s := service {
		return tracing_service_info_of(s)
	}
	return SpanServiceInfo{}
}

fn tracing_service_full_name(service ?Dyn) string {
	if s := service {
		info := tracing_service_info_of(s)
		return info.full_name
	}
	return ''
}

fn tracing_service_info_of(service Dyn) SpanServiceInfo {
	mut info := SpanServiceInfo{}
	if service is map[string]Dyn {
		m := service.clone()
		info.name = as_string(m['name'] or { Dyn('') })
		info.version = as_string(m['version'] or { Dyn('') })
		info.full_name = as_string(m['fullName'] or { Dyn('') })
		if info.full_name == '' {
			info.full_name = as_string(m['full_name'] or { Dyn('') })
		}
	} else if service is string {
		info.name = service as string
		info.full_name = info.name
	}
	return info
}

// ---------------------------------------------------------------------------
// Settings
// ---------------------------------------------------------------------------

fn tracing_settings_from(def Dyn) TracingSettings {
	if def is TracingSettings {
		s := def as TracingSettings
		return s
	}
	mut raw := Dyn(0)
	if def is ServiceAction {
		a := def as ServiceAction
		if 'tracing' in a.extra {
			raw = a.extra['tracing'] or { Dyn(0) }
		}
	} else if def is ServiceEvent {
		e := def as ServiceEvent
		if 'tracing' in e.extra {
			raw = e.extra['tracing'] or { Dyn(0) }
		}
	} else if def is map[string]Dyn {
		m := def.clone()
		if 'tracing' in m {
			raw = m['tracing'] or { Dyn(0) }
		} else if 'enabled' in m || 'tags' in m || 'spanName' in m || 'safetyTags' in m {
			raw = Dyn(def.clone())
		}
	}
	return tracing_settings_from_value(raw)
}

fn tracing_settings_from_value(raw Dyn) TracingSettings {
	mut s := TracingSettings{}
	if raw is bool {
		s.enabled = raw as bool
		return s
	}
	if raw is TracingSettings {
		v := raw as TracingSettings
		return v
	}
	if raw is map[string]Dyn {
		m := raw.clone()
		if 'enabled' in m {
			s.enabled = as_bool(m['enabled'] or { Dyn(true) })
		}
		if 'safetyTags' in m {
			s.safety_tags = as_bool(m['safetyTags'] or { Dyn(false) })
		}
		if 'spanName' in m {
			s.span_name = as_string(m['spanName'] or { Dyn('') })
		}
		if 'tags' in m {
			tv := m['tags'] or { Dyn(0) }
			if tv is map[string]Dyn {
				tags := tv.clone()
				s.tags_map = tags
				s.has_tags_map = true
			}
		}
	}
	return s
}

// ---------------------------------------------------------------------------
// Def info
// ---------------------------------------------------------------------------

fn tracing_action_info(action ?Dyn) (string, string) {
	if a := action {
		return tracing_action_info_of(a)
	}
	return '', ''
}

fn tracing_action_info_of(action Dyn) (string, string) {
	if action is ServiceAction {
		a := action as ServiceAction
		mut raw := a.raw_name
		if raw == '' {
			raw = a.name
		}
		return a.name, raw
	}
	if action is map[string]Dyn {
		m := action.clone()
		name := as_string(m['name'] or { Dyn('') })
		mut raw := as_string(m['rawName'] or { Dyn('') })
		if raw == '' {
			raw = name
		}
		return name, raw
	}
	if action is string {
		s := action as string
		return s, s
	}
	return '', ''
}

fn tracing_event_info(event ?Dyn) (string, string) {
	if e := event {
		return tracing_event_info_of(e)
	}
	return '', ''
}

fn tracing_event_info_of(event Dyn) (string, string) {
	if event is ServiceEvent {
		e := event as ServiceEvent
		return e.name, e.group
	}
	if event is map[string]Dyn {
		m := event.clone()
		return as_string(m['name'] or { Dyn('') }), as_string(m['group'] or { Dyn('') })
	}
	if event is string {
		return event as string, ''
	}
	return '', ''
}

fn tracing_ctx_action_name(ctx &Context) string {
	name, _ := tracing_action_info(ctx.action)
	return name
}

fn tracing_ctx_event_name(ctx &Context) string {
	name, _ := tracing_event_info(ctx.event)
	if name == '' {
		return ctx.event_name
	}
	return name
}

fn tracing_timeout(timeout ?i64) i64 {
	if t := timeout {
		return t
	}
	return 0
}

fn tracing_retries(retries ?int) int {
	if r := retries {
		return r
	}
	return 0
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &TracingSettings) str() string {
	return 'TracingSettings'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &TracingOptions) str() string {
	return 'TracingOptions'
}
