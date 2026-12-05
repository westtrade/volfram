module volfram

// Порт `src/context.js` из MoleculerJS.
//
// Context — «конверт» вызова: кто вызывает, что вызывает, с какими параметрами и
// метаданными, на какой глубине, с каким таймаутом.
//
// Ключевое отличие от JS: контекст не порождает промисов и не «ждёт» —
// `call`/`mcall`/`emit` синхронны и возвращают `!Dyn`.
//
// TODO(волна 6): `start_span`/`finish_span` подключатся, когда будут портированы
// `tracing/span.js` и трейсер брокера.

import time

// BrokerAPI — минимальный контракт брокера, нужный контексту.
// `Broker` (volfram/broker.v) реализует его методами с этими именами.
pub interface BrokerAPI {
	node_id_str() string
	generate_uid() string
	max_call_level() int
	call_action(action string, params Dyn, opts CallingOptions) !AnyValue
	mcall_actions(defs []CallDefinition, opts CallingOptions) ![]AnyValue
	emit_event(event string, data Dyn, opts EmitOptions) !AnyValue
	broadcast_event(event string, data Dyn, opts EmitOptions) !AnyValue
}

// CallingOptions — опции вызова действия (порт CallingOptions из service-broker.js).
pub struct CallingOptions {
pub mut:
	timeout        ?i64
	retries        ?int
	parent_ctx     &Context = unsafe { nil }
	request_id     ?string
	meta           map[string]Dyn
	headers        map[string]Dyn
	caller         ?string
	parent_span    ?Dyn
	params_cloning bool
	tracing        ?bool
	// Служебные поля, которые брокер заполняет по ходу вызова.
	retry_count int
	fallback_res Dyn
	// Поля, которые пришли от вызывающей стороны, но не описаны выше
	// (`groups` у emit, `fallbackResponse`, пользовательские ключи).
	// В JS `ctx.options` — тот же объект, что передал вызывающий, и
	// `toJSON` возвращает его целиком, поэтому сохраняем остаток как есть.
	extra map[string]Dyn
}

// CallDefinition — описание одного вызова для mcall.
pub struct CallDefinition {
pub mut:
	action string
	params Dyn
	opts   CallingOptions
}

// EmitOptions — опции emit/broadcast.
pub struct EmitOptions {
pub mut:
	groups     []string
	broadcast  bool
	meta       map[string]Dyn
	headers    map[string]Dyn
	parent_ctx &Context = unsafe { nil }
	tracing    ?bool
	need_ack   bool
	ack_id     string
	// Внутренние поля рассылки.
	local   bool
	node_id string
	sender  string
}

// ContextInfo — JSON-представление контекста (порт `toJSON`).
pub struct ContextInfo {
pub mut:
	id         string
	request_id string
	parent_id  string
	caller     string
	node_id    string
	level      int
	action     ?string
	event      ?string
	meta       map[string]Dyn
	params     ?Dyn
}

// Context — контекст вызова действия или события.
pub struct Context {
pub mut:
	broker           ?BrokerAPI
	node_id          string
	id               string
	// Endpoint/Service/Action/Event — типы реестра; до его порта слабо типизированы,
	// чтобы модуль собирался независимо (см. блок адаптеров внизу файла).
	endpoint         ?Dyn
	service          ?Dyn
	action           ?Dyn
	event            ?Dyn
	event_name       string
	event_type       string
	event_groups     []string
	options          CallingOptions
	parent_id        string
	caller           string
	level            int = 1
	params           Dyn
	meta             map[string]Dyn
	headers          map[string]Dyn
	response_headers map[string]Dyn
	locals           map[string]Dyn
	stream           ?Dyn
	request_id       string
	tracing          ?Dyn
	span             ?Dyn
	need_ack         bool
	ack_id           string
	start_hr_time    i64
	cached_result    bool
}

// merge_meta — сливает метаданные в контекст (порт `mergeMeta`).
pub fn merge_meta(mut ctx Context, new_meta map[string]Dyn) {
	for k, v in new_meta {
		ctx.meta[k] = v
	}
}

// new_context — конструктор Context (порт `new Context(broker, endpoint)`).
pub fn new_context(broker ?BrokerAPI, endpoint ?Dyn) Context {
	mut ctx := Context{
		broker:  broker
		params:  Dyn(0)
		meta:    map[string]Dyn{}
		headers: map[string]Dyn{}
		response_headers: map[string]Dyn{}
		locals:  map[string]Dyn{}
	}
	if b := broker {
		ctx.node_id = b.node_id_str()
		ctx.id = b.generate_uid()
	}
	ctx.set_endpoint(endpoint)
	ctx.request_id = ctx.id
	return ctx
}

// context_create — статическая фабрика (порт `Context.create`).
pub fn context_create(broker ?BrokerAPI, endpoint ?Dyn, params ?Dyn, opts CallingOptions) Context {
	mut ctx := new_context(broker, endpoint)

	cloning := opts.params_cloning
	if p := params {
		ctx.set_params(p, cloning)
	}

	ctx.options = opts

	// RequestID
	if rid := opts.request_id {
		ctx.request_id = rid
	} else {
		p := opts.parent_ctx
		if p != unsafe { nil } && p.request_id != '' {
			ctx.request_id = p.request_id
		}
	}

	// Meta: сначала мета родителя, затем собственные значения.
	p := opts.parent_ctx
	if p != unsafe { nil } {
		for k, v in p.meta {
			ctx.meta[k] = v
		}
		for k, v in opts.meta {
			ctx.meta[k] = v
		}
	} else if opts.meta.len > 0 {
		ctx.meta = opts.meta.clone()
	}

	// Headers
	if opts.headers.len > 0 {
		ctx.headers = opts.headers.clone()
	}

	// ParentID, Level, Caller, Tracing
	if p != unsafe { nil } {
		ctx.tracing = p.tracing
		ctx.level = p.level + 1
		if sp := p.span {
			ctx.parent_id = span_id(sp)
		} else {
			ctx.parent_id = p.id
		}
		if sv := p.service {
			ctx.caller = service_full_name(sv)
		}
	}

	if c := opts.caller {
		ctx.caller = c
	}

	// Родительский span (передача контекста между процессами)
	if ps := opts.parent_span {
		ctx.parent_id = span_id(ps)
		ctx.request_id = span_trace_id(ps)
		ctx.tracing = span_sampled(ps)
	}

	return ctx
}

// copy — копия контекста без нового ID (порт `copy`).
pub fn (ctx &Context) copy(ep ?Dyn) Context {
	mut new_ctx := Context{
		broker:  ctx.broker
		node_id: ctx.node_id
		meta:    map[string]Dyn{}
		headers: map[string]Dyn{}
		response_headers: map[string]Dyn{}
		locals:  map[string]Dyn{}
	}
	if b := ctx.broker {
		new_ctx.id = b.generate_uid()
	}
	ep_to_use := ep or { ctx.endpoint }
	new_ctx.set_endpoint(ep_to_use)

	new_ctx.options = ctx.options
	new_ctx.parent_id = ctx.parent_id
	new_ctx.caller = ctx.caller
	new_ctx.level = ctx.level
	new_ctx.params = ctx.params
	new_ctx.meta = ctx.meta.clone()
	new_ctx.headers = ctx.headers.clone()
	new_ctx.response_headers = ctx.response_headers.clone()
	new_ctx.locals = ctx.locals.clone()
	new_ctx.request_id = ctx.request_id
	new_ctx.tracing = ctx.tracing
	new_ctx.span = ctx.span
	new_ctx.need_ack = ctx.need_ack
	new_ctx.ack_id = ctx.ack_id
	new_ctx.event_name = ctx.event_name
	new_ctx.event_type = ctx.event_type
	new_ctx.event_groups = ctx.event_groups.clone()
	new_ctx.stream = ctx.stream
	new_ctx.cached_result = ctx.cached_result
	return new_ctx
}

// is_action_endpoint — эндпоинт относится к действию (`ep?.action != null`).
pub fn (ctx &Context) is_action_endpoint(ep Dyn) bool {
	return endpoint_is_action(ep)
}

// is_event_endpoint — эндпоинт относится к событию (`ep?.event != null`).
pub fn (ctx &Context) is_event_endpoint(ep Dyn) bool {
	return endpoint_is_event(ep)
}

// to_json — печатное представление контекста (порт `toJSON`).
//
// Набор полей повторяет `pick(this, [...])` из JS. Отличия JS, которые
// приходится воспроизводить явно:
//   - `pick` выбрасывает `undefined`, но оставляет `null`, поэтому
//     отсутствующие `service`/`action`/`event`/`eventGroups` не выводятся,
//     а `caller`, `parentID`, `needAck`, `ackID` выводятся как null;
//   - в V нет отдельного «не задано» у строки и bool, поэтому пустая
//     строка и `false` трактуются как null — в JS эти поля выставляются
//     либо реальным значением, либо null.
pub fn (ctx &Context) to_json() map[string]Dyn {
	mut m := map[string]Dyn{}
	m['id'] = Dyn(ctx.id)
	m['nodeID'] = Dyn(ctx.node_id)
	if a := ctx.action {
		if n := action_name(a) {
			if n != '' {
				mut act := map[string]Dyn{}
				act['name'] = Dyn(n)
				m['action'] = Dyn(act)
			}
		}
	}
	if e := ctx.event {
		if n := event_name_of(e) {
			if n != '' {
				mut ev := map[string]Dyn{}
				ev['name'] = Dyn(n)
				m['event'] = Dyn(ev)
			}
		}
	}
	if sv := ctx.service {
		name := service_name_of(sv)
		version := service_version_of(sv)
		full := service_full_name(sv)
		// `undefined`-сервис в V приходит как `Undef{}` или пустая запись.
		if name != '' || version != '' || full != '' {
			mut svc := map[string]Dyn{}
			svc['name'] = Dyn(name)
			svc['version'] = Dyn(version)
			svc['fullName'] = Dyn(full)
			m['service'] = Dyn(svc)
		}
	}
	m['options'] = Dyn(ctx.options_to_map())
	if ctx.parent_id != '' {
		m['parentID'] = Dyn(ctx.parent_id)
	} else {
		m['parentID'] = null_value()
	}
	if ctx.caller != '' {
		m['caller'] = Dyn(ctx.caller)
	} else {
		m['caller'] = null_value()
	}
	m['level'] = Dyn(ctx.level)
	m['params'] = ctx.params
	m['meta'] = Dyn(ctx.meta)
	m['headers'] = Dyn(ctx.headers)
	m['responseHeaders'] = Dyn(ctx.response_headers)
	m['requestID'] = Dyn(ctx.request_id)
	if t := ctx.tracing {
		m['tracing'] = t
	} else {
		m['tracing'] = null_value()
	}
	if sp := ctx.span {
		m['span'] = sp
	} else {
		m['span'] = null_value()
	}
	if ctx.need_ack {
		m['needAck'] = Dyn(true)
	} else {
		m['needAck'] = null_value()
	}
	if ctx.ack_id != '' {
		m['ackID'] = Dyn(ctx.ack_id)
	} else {
		m['ackID'] = null_value()
	}
	m['eventName'] = Dyn(ctx.event_name)
	m['eventType'] = Dyn(ctx.event_type)
	// В JS `eventGroups` бывает null (конструктор) или undefined (emit без
	// групп); в обоих случаях `pick` не даёт массива, поэтому пустой список
	// не выводится.
	if ctx.event_groups.len > 0 {
		m['eventGroups'] = Dyn(ctx.event_groups)
	}
	m['cachedResult'] = Dyn(ctx.cached_result)
	return m
}

// options_to_map — поля опций вызова, которые реально заданы.
fn (ctx &Context) options_to_map() map[string]Dyn {
	mut m := map[string]Dyn{}
	if t := ctx.options.timeout {
		m['timeout'] = Dyn(t)
	}
	if r := ctx.options.retries {
		m['retries'] = Dyn(r)
	}
	if r := ctx.options.request_id {
		m['requestID'] = Dyn(r)
	}
	if c := ctx.options.caller {
		m['caller'] = Dyn(c)
	}
	if t := ctx.options.tracing {
		m['tracing'] = Dyn(t)
	}
	if ctx.options.meta.len > 0 {
		m['meta'] = Dyn(ctx.options.meta)
	}
	if ctx.options.headers.len > 0 {
		m['headers'] = Dyn(ctx.options.headers)
	}
	// Остаток опций (в JS это поля того же объекта, что передал вызывающий).
	for k, v in ctx.options.extra {
		if k !in m {
			m[k] = v
		}
	}
	return m
}

// set_endpoint — привязывает контекст к эндпоинту действия или события.
pub fn (mut ctx Context) set_endpoint(endpoint ?Dyn) {
	ep := endpoint or {
		ctx.endpoint = none
		return
	}
	ctx.endpoint = ep
	// В JS `this.nodeID = ep.id` выполняется ВСЕГДА: у эндпоинта без id
	// это `undefined`, то есть прежнее значение стирается. Пустая строка —
	// ближайший эквивалент в V.
	ctx.node_id = endpoint_id(ep)
	if endpoint_is_action(ep) {
		ctx.action = endpoint_action(ep)
		ctx.service = action_service(ctx.action)
		ctx.event = none
	} else if endpoint_is_event(ep) {
		ctx.event = endpoint_event(ep)
		ctx.service = event_service(ctx.event)
		ctx.action = none
	}
}

// set_params — устанавливает параметры, при необходимости клонируя их.
pub fn (mut ctx Context) set_params(new_params Dyn, cloning bool) {
	if cloning {
		if new_params is map[string]Dyn {
			ctx.params = new_params.clone()
			return
		}
	}
	ctx.params = new_params
}

// call — вызов другого действия с созданием дочернего контекста.
pub fn (mut ctx Context) call(action_name string, params Dyn, opts CallingOptions) !AnyValue {
	mut call_opts := opts
	call_opts.parent_ctx = ctx

	b := ctx.broker or { return error('Context has no broker') }

	if t := ctx.options.timeout {
		if t > 0 && ctx.start_hr_time > 0 {
			// Распределённый таймаут: вычитаем уже потраченное время.
			elapsed_ms := time.now().unix_milli() - ctx.start_hr_time
			dist_timeout := t - elapsed_ms
			if dist_timeout <= 0 {
				return IError(request_skipped_error({
					'action': Dyn(action_name)
					'nodeID': Dyn(b.node_id_str())
				}))
			}
			if o := call_opts.timeout {
				if dist_timeout < o {
					call_opts.timeout = dist_timeout
				}
			} else {
				call_opts.timeout = dist_timeout
			}
		}
	}

	// Защита от бесконечной рекурсии вызовов.
	max_level := b.max_call_level()
	if max_level > 0 && ctx.level >= max_level {
		return IError(max_call_level_error({
			'nodeID': Dyn(b.node_id_str())
			'level':  Dyn(ctx.level)
		}))
	}

	return b.call_action(action_name, params, call_opts)
}

// mcall — вызов нескольких действий.
pub fn (mut ctx Context) mcall(defs []CallDefinition, opts CallingOptions) ![]AnyValue {
	mut call_opts := opts
	call_opts.parent_ctx = ctx

	b := ctx.broker or { return error('Context has no broker') }

	if t := ctx.options.timeout {
		if t > 0 && ctx.start_hr_time > 0 {
			elapsed_ms := time.now().unix_milli() - ctx.start_hr_time
			dist_timeout := t - elapsed_ms
			if dist_timeout <= 0 {
				mut names := []string{cap: defs.len}
				for d in defs {
					names << d.action
				}
				return IError(request_skipped_error({
					'action': Dyn(names.join(', '))
					'nodeID': Dyn(b.node_id_str())
				}))
			}
			if o := call_opts.timeout {
				if dist_timeout < o {
					call_opts.timeout = dist_timeout
				}
			} else {
				call_opts.timeout = dist_timeout
			}
		}
	}

	max_level := b.max_call_level()
	if max_level > 0 && ctx.level >= max_level {
		return IError(max_call_level_error({
			'nodeID': Dyn(b.node_id_str())
			'level':  Dyn(ctx.level)
		}))
	}

	return b.mcall_actions(defs, call_opts)
}

// emit — отправка события (сбалансированная доставка по группам).
pub fn (mut ctx Context) emit(event_name string, data Dyn, opts EmitOptions) !AnyValue {
	mut o := opts
	o.parent_ctx = ctx
	b := ctx.broker or { return error('Context has no broker') }
	return b.emit_event(event_name, data, o)
}

// broadcast — рассылка события всем подписчикам.
pub fn (mut ctx Context) broadcast(event_name string, data Dyn, opts EmitOptions) !AnyValue {
	mut o := opts
	o.parent_ctx = ctx
	o.broadcast = true
	b := ctx.broker or { return error('Context has no broker') }
	return b.broadcast_event(event_name, data, o)
}

// start_span — открывает трейс-спан (подключится с портом tracing).
pub fn (mut ctx Context) start_span(name string, opts Dyn) ?Dyn {
	_ = name
	_ = opts
	// TODO(волна 6): broker.tracer.start_span(...)
	return none
}

// finish_span — закрывает трейс-спан.
pub fn (mut ctx Context) finish_span(span Dyn, elapsed f64) {
	_ = span
	_ = elapsed
	// TODO(волна 6): broker.tracer.finish_span(...)
}

// to_info — JSON-представление контекста (порт `toJSON`).
pub fn (ctx &Context) to_info() ContextInfo {
	mut info := ContextInfo{
		id:         ctx.id
		request_id: ctx.request_id
		parent_id:  ctx.parent_id
		caller:     ctx.caller
		node_id:    ctx.node_id
		level:      ctx.level
		meta:       ctx.meta.clone()
		params:     ctx.params
	}
	if a := ctx.action {
		info.action = action_name(a)
	}
	if e := ctx.event {
		info.event = event_name_of(e)
	}
	return info
}

// ── Адаптеры к типам реестра ────────────────────────────────────────────────
//
// Пока реестр не портирован (волна 1), работаем через Dyn и возвращаем
// безопасные значения по умолчанию. После появления Endpoint/Action/EventItem/
// ServiceItem тела заменяются прямыми обращениями к полям.

fn endpoint_id(ep Dyn) string {
	if ep is ActionEndpoint {
		return ep.id
	}
	if ep is EventEndpoint {
		return ep.id
	}
	// Каталоги эндпоинтов хранят БАЗОВЫЙ указатель (`[]&Endpoint`), и упаковка
	// `Dyn(ep)` теряет конкретный тип: бокс `&EventEndpoint` → `&Endpoint`
	// запоминает статический тип. Без этой ветки `ctx.copy(ep)` оставлял
	// `node_id` пустым, и событие уходило без адресата.
	if ep is Endpoint {
		return ep.id
	}
	if ep is map[string]Dyn {
		return str_of(ep['id'])
	}
	return ''
}

// endpoint_is_action — эндпоинт действия (`ep.action != null` в JS).
fn endpoint_is_action(ep Dyn) bool {
	if ep is ActionEndpoint {
		return true
	}
	if ep is EventEndpoint {
		return false
	}
	if ep is map[string]Dyn {
		if 'action' in ep {
			return ep['action'] !is NullValue
		}
	}
	return false
}

// endpoint_is_event — эндпоинт события (`ep.event != null` в JS).
fn endpoint_is_event(ep Dyn) bool {
	if ep is EventEndpoint {
		return true
	}
	if ep is ActionEndpoint {
		return false
	}
	if ep is map[string]Dyn {
		if 'event' in ep {
			return ep['event'] !is NullValue
		}
	}
	return false
}

fn endpoint_action(ep Dyn) ?Dyn {
	if ep is ActionEndpoint {
		return Dyn(ep.action)
	}
	if ep is map[string]Dyn {
		if 'action' in ep && ep['action'] !is NullValue {
			return ep['action']
		}
	}
	return none
}

fn endpoint_event(ep Dyn) ?Dyn {
	if ep is EventEndpoint {
		return Dyn(ep.event)
	}
	if ep is map[string]Dyn {
		if 'event' in ep && ep['event'] !is NullValue {
			return ep['event']
		}
	}
	return none
}

// action_service — служба, которой принадлежит действие (`action.service`).
fn action_service(action ?Dyn) ?Dyn {
	if a := action {
		if a is ActionEndpoint {
			if a.service != unsafe { nil } {
				return Dyn(a.service)
			}
		}
		if a is map[string]Dyn {
			if 'service' in a && a['service'] !is NullValue {
				return a['service']
			}
		}
	}
	return none
}

// action_name — имя действия (`action.name`).
fn action_name(action Dyn) ?string {
	if action is ActionEndpoint {
		return str_of(action.action['name'])
	}
	if action is string {
		return action as string
	}
	if action is map[string]Dyn {
		if 'name' in action && action['name'] is string {
			return action['name']
		}
	}
	return none
}

// event_service — служба, которой принадлежит событие (`event.service`).
fn event_service(event ?Dyn) ?Dyn {
	if e := event {
		if e is EventEndpoint {
			if e.service != unsafe { nil } {
				return Dyn(e.service)
			}
		}
		if e is map[string]Dyn {
			if 'service' in e && e['service'] !is NullValue {
				return e['service']
			}
		}
	}
	return none
}

// event_name_of — имя события (`event.name`).
fn event_name_of(event Dyn) ?string {
	if event is EventEndpoint {
		return str_of(event.event['name'])
	}
	if event is string {
		return event as string
	}
	if event is map[string]Dyn {
		if 'name' in event && event['name'] is string {
			return event['name']
		}
	}
	return none
}

// service_full_name — `fullName` службы либо её короткое имя.
fn service_full_name(service Dyn) string {
	if service is ServiceItem {
		if service.full_name != '' {
			return service.full_name
		}
		return service.name
	}
	if service is map[string]Dyn {
		if 'fullName' in service && service['fullName'] is string && service['fullName'] != '' {
			return service['fullName']
		}
		return str_of(service['name'])
	}
	return ''
}

// service_version — версия службы (в JS `service.version`).
fn service_version_of(service Dyn) string {
	if service is ServiceItem {
		return service.version
	}
	if service is map[string]Dyn {
		return str_of(service['version'])
	}
	return ''
}

// service_name — короткое имя службы (в JS `service.name`).
fn service_name_of(service Dyn) string {
	if service is ServiceItem {
		return service.name
	}
	if service is map[string]Dyn {
		return str_of(service['name'])
	}
	return ''
}

fn span_id(span Dyn) string {
	if span is map[string]Dyn {
		return str_of(span['id'])
	}
	if span is string {
		return span
	}
	return ''
}

fn span_trace_id(span Dyn) string {
	if span is map[string]Dyn {
		return str_of(span['traceID'])
	}
	return ''
}

fn span_sampled(span Dyn) bool {
	if span is map[string]Dyn {
		return bool_field(span, 'sampled')
	}
	return false
}

// str_of — строка из Dyn: строку возвращаем как есть, число печатаем.
fn str_of(v Dyn) string {
	if v is string {
		return v
	}
	if v is int {
		return v.str()
	}
	if v is f64 {
		return v.str()
	}
	if v is bool {
		return v.str()
	}
	return ''
}

// bool_field — логическое поле карты.
fn bool_field(m map[string]Dyn, key string) bool {
	if key in m && m[key] is bool {
		return m[key]
	}
	return false
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &CallingOptions) str() string {
	return 'CallingOptions'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &CallDefinition) str() string {
	return 'CallDefinition'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &EmitOptions) str() string {
	return 'EmitOptions'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &ContextInfo) str() string {
	return 'ContextInfo'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &Context) str() string {
	return 'Context'
}
