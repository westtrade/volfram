module vanadium

// Общие типы хуков middleware.
//
// В MoleculerJS middleware — это объект с хуками (`localAction`, `remoteAction`,
// `localEvent`, `transporterSend`, `transporterReceive`, `created`, ...). Каждый
// хук получает `next` и описание сущности (action/event), а возвращает
// обёрнутый обработчик. В V функций-замыканий нет, поэтому:
//
//   * хук — это интерфейс с одним методом `wrap_*`, который получает `next` и
//     возвращает обёрнутый обработчик. Интерфейс (а не тип-функция) выбран
//     намеренно: в V 0.5.2 тип-функция с параметром-функцией (`type Hook =
//     fn (next Handler) Handler`) генерирует битый C — проверено, поэтому
//     хранить такие хуки в полях структуры нельзя;
//   * состояние обёртки живёт в `@[heap]`-структуре, а возвращается её method
//     value (`&H{}.handle`), что в V 0.5.2 работает;
//   * `Context` ещё не перенесён (следующая волна), поэтому контекст в хуках —
//     `Dyn`. Когда появится `Context`, `LocalActionHandler` станет
//     `fn (ctx &Context) !` — сигнатуры хуков при этом не изменятся.
//
// TODO(port): заменить `Dyn` на `&Context` в `LocalActionHandler`, `Dyn` на
// `Action`/`Event` в описаниях хуков, `EventOptions` — на реальное определение
// события из `service.v`, `CreatedHook` — на `fn (broker &ServiceBroker)`.
// TODO(port): добавить хуки `transitPublish`, `transitMessageHandler`,
// `registerLocalService`, `createService`, `destroyService`, `starting`,
// `stopped`, `newLogEntry` — они появятся вместе с `ServiceBroker`/`Transit`.

// MwClock — источник текущего времени в миллисекундах (подменяется в тестах).
pub type MwClock = fn () i64

// MwLogger — sink логов middleware (`(level, message)`).
pub type MwLogger = fn (level string, message string)

// LocalActionHandler — обработчик локального действия (JS: `(ctx) => Promise`).
pub type LocalActionHandler = fn (ctx Dyn) !

// LocalEventHandler — обработчик локального события.
// JS: `(payload, sender, event) => Promise`.
pub type LocalEventHandler = fn (payload Dyn, sender string, event_name string) !

// LocalMethodHandler — обработчик локального метода (JS: `(...args) => any`).
pub type LocalMethodHandler = fn (args []Dyn) !Dyn

// CreatedHook — вызывается после создания брокера (JS: `created(broker)`).
pub type CreatedHook = fn (broker Dyn)

// TransporterSendFn — отправка пакета транспортом
// (JS: `(topic, data, meta) => any`).
pub type TransporterSendFn = fn (topic string, data []u8, meta Dyn) ![]u8

// TransporterReceiveFn — приём пакета транспортом
// (JS: `(cmd, data, s) => any`).
pub type TransporterReceiveFn = fn (cmd string, data []u8, info Dyn) ![]u8

// LocalActionHook — обёртка обработчика локального действия
// (JS: `localAction(next, action)`).
pub interface LocalActionHook {
	wrap_action(next LocalActionHandler, action Dyn) LocalActionHandler
}

// RemoteActionHook — обёртка обработчика удалённого действия
// (JS: `remoteAction(next, action)`). Отдельный интерфейс, потому что одна и та
// же структура может реализовать оба хука одним методом `wrap_action`.
pub interface RemoteActionHook {
	wrap_action(next LocalActionHandler, action Dyn) LocalActionHandler
}

// LocalEventHook — обёртка обработчика локального события
// (JS: `localEvent(next, event)`).
pub interface LocalEventHook {
	wrap_event(next LocalEventHandler, event EventOptions) LocalEventHandler
}

// LocalMethodHook — обёртка обработчика локального метода
// (JS: `localMethod(next, method)`).
pub interface LocalMethodHook {
	wrap_method(next LocalMethodHandler, method Dyn) LocalMethodHandler
}

// TransporterSendHook — обёртка отправки (JS: `transporterSend(next)`).
pub interface TransporterSendHook {
	wrap_send(next TransporterSendFn) TransporterSendFn
}

// TransporterReceiveHook — обёртка приёма (JS: `transporterReceive(next)`).
pub interface TransporterReceiveHook {
	wrap_receive(next TransporterReceiveFn) TransporterReceiveFn
}

// EventOptions — параметры события, которые читают middleware debounce/throttle.
// В JS хуку приходит весь объект события; здесь — только нужные поля.
pub struct EventOptions {
pub mut:
	debounce i64 // мс; > 0 включает debounce
	throttle i64 // мс; > 0 включает throttle
}

// MiddlewareHooks — единый тип middleware: имя + набор хуков.
// Пустое (`none`) поле = хук не навешен.
pub struct MiddlewareHooks {
pub mut:
	name                string
	created             ?CreatedHook
	local_action        ?LocalActionHook
	remote_action       ?RemoteActionHook
	local_event         ?LocalEventHook
	local_method        ?LocalMethodHook
	transporter_send    ?TransporterSendHook
	transporter_receive ?TransporterReceiveHook
}

// is_empty — у middleware нет ни одного хука (аналог `null` из JS, когда
// фабрика возвращает `null`, например `cacher.js` без кешера).
pub fn (h MiddlewareHooks) is_empty() bool {
	return h.created == none && h.local_action == none && h.remote_action == none
		&& h.local_event == none && h.local_method == none && h.transporter_send == none
		&& h.transporter_receive == none
}

// hook_names — список навешенных хуков (для логов и тестов).
pub fn (h MiddlewareHooks) hook_names() []string {
	mut names := []string{}
	if h.created != none {
		names << 'created'
	}
	if h.local_action != none {
		names << 'local_action'
	}
	if h.remote_action != none {
		names << 'remote_action'
	}
	if h.local_event != none {
		names << 'local_event'
	}
	if h.local_method != none {
		names << 'local_method'
	}
	if h.transporter_send != none {
		names << 'transporter_send'
	}
	if h.transporter_receive != none {
		names << 'transporter_receive'
	}
	return names
}

// str — имя middleware и его хуки.
pub fn (h MiddlewareHooks) str() string {
	return 'MiddlewareHooks<name=${h.name}, hooks=${h.hook_names().join(',')}>'
}
