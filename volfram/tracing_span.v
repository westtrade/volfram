module volfram

// Порт `src/tracing/span.js` (234 строки).
//
// `Span` — один интервал распределённого трейса: id/traceID/parentID, время
// старта и финиша, теги, логи, ошибка. В JS конструктор получает `tracer` и
// дёргает его методы (`broker.generateUid()`, `shouldSample()`, `spanStarted()`,
// `spanFinished()`, `startSpan()`). `Tracer` ещё не перенесён (он уровнем выше),
// поэтому вместо него — `SpanHost`: набор необязательных функций-хуков. Пока
// хуки не заполнены, Span работает автономно (id — UUID v4, сэмплирование —
// «всё включено», уведомления и логи — no-op). Когда появится `Tracer`, он
// заполнит `SpanHost` своими методами; сигнатура `Span` при этом не меняется.
//
// Отличия от JS:
//   - поля в snake_case (`trace_id`, `parent_id`, `start_time`, `finish_time`,
//     `error_message`), JS-имена сохранены в `to_json()`;
//   - `type` → `typ` (`type` — ключевое слово V), `service` → `service_info`
//     (JS `service` может быть строкой или объектом — здесь два поля:
//     `opts.service` для строки и `opts.service_info` для объекта);
//   - `error: Error | boolean | null` → `has_error` + `error_message` +
//     `error_is_flag` (JS-ветка `setError(null) → error = true`);
//   - `perf_hooks.performance.now()` → `time.sys_mono_now()` (монотонные нс);
//     `Date.now()` → `time.now().unix_milli()`;
//   - добавлены `set_tag`/`set_tags`/`to_json`/`flags` — их требует порт
//     (в span.js их нет, но на них рассчитывают экспортёры и тесты);
//   - `start(time)`, `finish(time)`, `log(name, fields, time)` в JS имеют
//     необязательные аргументы; в V аргументов по умолчанию нет, поэтому
//     парные методы: `start(at)` / `start_now()`, `finish(at)` / `finish_now()`,
//     `log(name, fields)` / `log_at(name, fields, at)`.

import time
import rand

// SpanIDGenerator — генератор id спана (JS: `tracer.broker.generateUid()`).
pub type SpanIDGenerator = fn () string

// SpanSampler — решение о сэмплировании (JS: `tracer.shouldSample(span)`).
pub type SpanSampler = fn (span &Span) bool

// SpanNotifier — уведомление о старте/финише (JS: `tracer.spanStarted/spanFinished`).
pub type SpanNotifier = fn (span &Span)

// SpanStarter — создание дочернего спана (JS: `tracer.startSpan(name, opts)`).
pub type SpanStarter = fn (name string, opts SpanOptions) &Span

// SpanLogger — sink отладочных сообщений (JS: `tracer.logger.debug`).
pub type SpanLogger = fn (level string, message string, fields map[string]Dyn)

// SpanServiceInfo — сервис, которому принадлежит спан (JS: SpanServiceInfo).
pub struct SpanServiceInfo {
pub mut:
	name      string
	version   string
	full_name string // JS: fullName
}

// to_json — JS-форма объекта сервиса.
pub fn (s SpanServiceInfo) to_json() map[string]Dyn {
	// Без кастов ...: при наличии в программе `encoding.binary` (его тянет
	// `crypto.aes`) V 0.5.2 разрешает каст `x` в чужой `binary.Dyn` и ломает
	// C. Неявное приведение к интерфейсу работает всегда.
	return map[string]Dyn{
		'name':     s.name
		'version':  s.version
		'fullName': s.full_name
	}
}

// SpanLog — одна запись в логе спана (JS: SpanLogEntry).
pub struct SpanLog {
pub mut:
	name   string
	fields map[string]Dyn
	time   i64 // абсолютное время, мс
	elapsed i64 // мс от старта спана
}

// to_json — JS-форма записи лога.
pub fn (l SpanLog) to_json() map[string]Dyn {
	return map[string]Dyn{
		'name':    l.name
		'fields':  l.fields
		'time':    l.time
		'elapsed': l.elapsed
	}
}

// SpanOptions — опции спана (JS: SpanOptions).
// `priority < 0` означает «не задан» (в JS это `null` → значение по умолчанию 5).
// `has_sampled` различает «не задано» и явный `false`.
pub struct SpanOptions {
pub mut:
	typ          string // JS: type, по умолчанию 'custom'
	id           string
	trace_id     string
	parent_id    string
	service      string // JS: service, если это строка
	service_info SpanServiceInfo // JS: service, если это объект
	priority     int = -1
	sampled      bool
	has_sampled  bool
	tags         map[string]Dyn
	default_tags map[string]Dyn // JS: defaultTags
}

// SpanHost — подставка вместо `Tracer` до его появления в порту.
// Все поля необязательные: пустой `SpanHost` = автономный спан.
pub struct SpanHost {
pub mut:
	generate_id    ?SpanIDGenerator
	should_sample  ?SpanSampler
	span_started   ?SpanNotifier
	span_finished  ?SpanNotifier
	start_span     ?SpanStarter
	logger         ?SpanLogger
}

// Span — интервал трейса.
pub struct Span {
pub mut:
	host    SpanHost
	opts    SpanOptions
	meta    map[string]Dyn
	name    string
	typ     string // JS: type
	id      string
	trace_id string // JS: traceID
	parent_id string // JS: parentID
	service SpanServiceInfo
	priority int
	sampled  bool
	// flags — W3C trace-flags: бит 0 = sampled (нужен экспортёрам, в JS
	// выставляется ими, здесь заполняется при создании спана).
	flags       u8
	start_time  i64 // мс, wall clock
	start_ticks i64 // монотонные нс на момент старта (JS: startTicks)
	finish_time i64 // мс, 0 = спан ещё активен (JS: null)
	duration    f64 // мс
	has_error   bool // JS: error != null
	error_is_flag bool // JS: error === true (setError(null))
	error_message string // JS: error.message
	// error_obj — сама ошибка, когда `setError` получил объект: экспортёры
	// разбирают её поля (`error.code`, `error.data.a`, …) через
	// `flattenTags` (`references/moleculer/src/tracing/exporters/zipkin.js:196-203`).
	error_obj ?MoleculerError
	logs        []SpanLog
	tags        map[string]Dyn
}

// new_span — конструктор без tracer'а: `new Span(tracer, name, opts)` из JS
// с пустым `SpanHost`.
pub fn new_span(name string, opts SpanOptions) Span {
	return new_span_with_host(name, opts, SpanHost{})
}

// new_span_with_host — конструктор с явными хуками (их заполнит `Tracer`).
pub fn new_span_with_host(name string, opts SpanOptions, host SpanHost) Span {
	mut s := Span{
		host:      host
		opts:      opts
		meta:      map[string]Dyn{}
		name:      name
		typ:       if opts.typ == '' { 'custom' } else { opts.typ }
		tags:      map[string]Dyn{}
		logs:      []SpanLog{}
		priority:  if opts.priority < 0 { 5 } else { opts.priority }
		service:   opts.service_info
		start_time: 0
		finish_time: 0
	}

	// JS: opts.service — строка либо {name, version, fullName}.
	if opts.service != '' {
		s.service = SpanServiceInfo{
			name:      opts.service
			full_name: opts.service
		}
	}

	// JS: id = opts.id || tracer.broker.generateUid(); traceID = opts.traceID || id.
	s.id = if opts.id != '' { opts.id } else { s.generate_id() }
	s.trace_id = if opts.trace_id != '' { opts.trace_id } else { s.id }
	s.parent_id = opts.parent_id

	// JS: priority != null ? priority : 5 — учтено выше.
	// JS: sampled != null ? sampled : tracer.shouldSample(this).
	s.sampled = if opts.has_sampled { opts.sampled } else { s.should_sample() }
	s.flags = if s.sampled { u8(1) } else { u8(0) }

	if opts.default_tags.len > 0 {
		s.add_tags(opts.default_tags)
	}
	if opts.tags.len > 0 {
		s.add_tags(opts.tags)
	}

	return s
}

// generate_id — id спана: хук хоста либо UUID v4
// (JS: broker.generateUid() → utils.generateToken()).
fn (s &Span) generate_id() string {
	if gen := s.host.generate_id {
		return gen()
	}
	return rand.uuid_v4()
}

// should_sample — решение о сэмплировании: хук хоста либо «сэмплировать всё»
// (JS: tracer.shouldSample(span), где rate по умолчанию 1).
fn (s &Span) should_sample() bool {
	if sampler := s.host.should_sample {
		return sampler(s)
	}
	return true
}

// debug — отладочное сообщение в логгер хоста (JS: this.logger.debug).
fn (s &Span) debug(message string, fields map[string]Dyn) {
	if logger := s.host.logger {
		logger('debug', message, fields)
	}
}

// start — начать спан. `at` — время старта в мс, 0 = «взять текущее»
// (JS: start(time) с необязательным аргументом).
pub fn (mut s Span) start(at i64) &Span {
	s.debug("[${s.id}] Span '${s.name}' is started.", map[string]Dyn{})
	s.start_time = if at != 0 { at } else { time.now().unix_milli() }
	s.start_ticks = time.sys_mono_now()

	if notify := s.host.span_started {
		notify(s)
	}

	return s
}

// start_now — `start()` без аргумента.
pub fn (mut s Span) start_now() &Span {
	return s.start(0)
}

// get_time — текущее время в координатах спана, мс:
// JS `startTime + perf.now() - startTicks`.
pub fn (s &Span) get_time() i64 {
	if s.start_ticks == 0 {
		return s.start_time
	}
	return s.start_time + (time.sys_mono_now() - s.start_ticks) / 1_000_000
}

// add_tags — слить теги с уже накопленными (JS: Object.assign).
pub fn (mut s Span) add_tags(tags map[string]Dyn) &Span {
	for key, value in tags {
		s.tags[key] = value
	}
	return s
}

// set_tag — один тег (расширение порта: в span.js такого метода нет,
// но он есть в OpenTracing-совместимых спанах и нужен экспортёрам).
pub fn (mut s Span) set_tag(key string, value Dyn) &Span {
	s.tags[key] = value
	return s
}

// set_tags — синоним `add_tags` (имя из требований порта).
pub fn (mut s Span) set_tags(tags map[string]Dyn) &Span {
	return s.add_tags(tags)
}

// log — записать событие спана; время берётся текущее.
pub fn (mut s Span) log(name string, fields map[string]Dyn) &Span {
	return s.log_at(name, fields, s.get_time())
}

// log_at — записать событие с явным временем (JS: log(name, fields, time)).
pub fn (mut s Span) log_at(name string, fields map[string]Dyn, at i64) &Span {
	s.logs << SpanLog{
		name:    name
		fields:  if fields.len > 0 { fields } else { map[string]Dyn{} }
		time:    at
		elapsed: at - s.start_time
	}
	s.debug("[${s.id}] Span '${s.name}' has a new log event: ${name}.", map[string]Dyn{})
	return s
}

// set_error — пометить спан ошибочным. Пустое сообщение повторяет JS-ветку
// `setError(null)` → `error = true`.
pub fn (mut s Span) set_error(message string) &Span {
	s.has_error = true
	if message == '' {
		s.error_is_flag = true
	} else {
		s.error_message = message
	}
	return s
}

// set_error_obj — пометить спан ошибочным объектом ошибки (JS:
// `setError(err)`, где `err` — `Error`). В отличие от `set_error`, ошибка
// сохраняется целиком: экспортёры переносят её поля в теги.
pub fn (mut s Span) set_error_obj(err MoleculerError) &Span {
	s.has_error = true
	s.error_is_flag = false
	s.error_message = err.message
	s.error_obj = err
	return s
}

// finish — завершить спан. `at` — время финиша в мс, 0 = «текущее»
// (JS: finish(time) с необязательным аргументом).
pub fn (mut s Span) finish(at i64) &Span {
	s.finish_time = if at != 0 { at } else { s.get_time() }
	s.duration = f64(s.finish_time - s.start_time)

	s.debug("[${s.id}] Span '${s.name}' is finished. Duration: ${s.duration} ms", s.tags)

	if notify := s.host.span_finished {
		notify(s)
	}

	return s
}

// finish_now — `finish()` без аргумента.
pub fn (mut s Span) finish_now() &Span {
	return s.finish(0)
}

// is_active — спан ещё не завершён (JS: finishTime == null).
pub fn (s &Span) is_active() bool {
	return s.finish_time == 0
}

// start_span — дочерний спан с тем же traceID и parentID = id текущего.
pub fn (s &Span) start_span(name string, opts SpanOptions) &Span {
	mut child := opts
	child.trace_id = s.trace_id
	child.parent_id = s.id
	if !child.has_sampled {
		child.sampled = s.sampled
		child.has_sampled = true
	}
	if child.service == '' && child.service_info.name == '' {
		child.service_info = s.service
	}

	if starter := s.host.start_span {
		return starter(name, child)
	}

	mut sp := new_span_with_host(name, child, s.host)
	return sp.start_now()
}

// to_json — JS-форма спана (ключи как в `span.js`/экспортёрах).
// `error`: false — ошибки нет, true — `setError(null)`, строка — текст ошибки.
pub fn (s &Span) to_json() map[string]Dyn {
	mut logs := []Dyn{}
	for l in s.logs {
		logs << l.to_json()
	}

	// Поле `error` строится хелпером: в V нельзя объявить `mut x Dyn = ...`,
	// а каст к `Dyn` ломается, если в программе есть `encoding.binary`
	// (его тянет `crypto.aes`).
	error_value := span_error_field(s.has_error, s.error_is_flag, s.error_message)

	return map[string]Dyn{
		'name':       s.name
		'type':       s.typ
		'id':         s.id
		'traceID':    s.trace_id
		'parentID':   s.parent_id
		'service':    s.service.to_json()
		'priority':   s.priority
		'sampled':    s.sampled
		'flags':      int(s.flags)
		'startTime':  s.start_time
		'finishTime': s.finish_time
		'duration':   s.duration
		'error':      error_value
		'logs':       logs
		'tags':       s.tags
	}
}

// span_error_field — JS-поле `error`: false — ошибки нет, true — `setError(null)`,
// строка — текст ошибки.
fn span_error_field(has_error bool, is_flag bool, message string) Dyn {
	if !has_error {
		return false
	}
	if is_flag {
		return true
	}
	return message
}

// str — краткое представление для логов.
pub fn (s &Span) str() string {
	return "Span<name='${s.name}', id='${s.id}', traceID='${s.trace_id}', sampled=${s.sampled}>"
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &SpanLog) str() string {
	return 'SpanLog'
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &SpanOptions) str() string {
	return 'SpanOptions'
}
