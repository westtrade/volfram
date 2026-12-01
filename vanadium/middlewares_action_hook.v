module vanadium

// Порт `references/moleculer/src/middlewares/action-hook.js` (217 строк).
//
// JS-фабрика `actionHookMiddleware(broker)` возвращает middleware `ActionHook`
// с единственным хуком `localAction`. Обёртка собирает три группы хуков:
//
//   * `before` — перед обработчиком действия;
//   * `after`  — после успешного обработчика, может заменить ответ;
//   * `error`  — при ошибке, может вернуть значение (восстановление) или
//                пробросить/заменить ошибку.
//
// Хуки берутся из двух мест (как в JS):
//   1. `action.service.schema.hooks` — хуки уровня сервиса; ключ карты —
//      шаблон имени действия, `"*"` — все действия, альтернативы через `|`
//      (`"find|list"`), шаблоны — синтаксис `utils.match` (`*`, `**`, `?`);
//   2. `action.hooks` — хуки самого действия (без шаблонов).
//
// Порядок вызова точно как в JS:
//   before: сервис `"*"` → подходящие шаблоны сервиса → хуки действия;
//   after:  хуки действия → подходящие шаблоны сервиса → сервис `"*"`;
//   error:  хуки действия → подходящие шаблоны сервиса → сервис `"*"`.
//
// Отличия от JS (осознанные, из-за отсутствия промисов и динамических методов):
//   * хук — типизированная функция V, а не `Function`/массив/имя метода сервиса.
//     Строковые хуки (`"beforeHookMethod"` — вызов метода сервиса по имени)
//     невозможны без рефлексии: см. `TODO(port)` ниже. Массив функций в JS
//     заменён на несколько вызовов `add_before/add_after/add_error` — порядок
//     регистрации сохраняется (V-карты неупорядочены, поэтому хуки хранятся
//     срезами записей `pattern + hooks`, а не картой);
//   * `before`-хук возвращает `?Dyn`: `none` — продолжить вызов, значение —
//     прервать действие и вернуть его (расширение порта: в JS возврат
//     before-хука игнорируется, а `Promise`-цепочка всё равно вызывает handler).
//     После такого «короткого замыкания» after-хуки выполняются как обычно;
//   * `after`/`error`-хуки возвращают `!AnyValue`: успешное значение заменяет
//     результат (after) или восстанавливает вызов (error), `IError` —
//     пробрасывает/заменяет ошибку. `!Dyn` использовать нельзя: в V 0.5.2
//     `IError` в `!Dyn` теряется (см. `result.v`);
//   * `broker.logger.debug(...)` заменён необязательным `MwLogger`; при его
//     отсутствии не логируется ничего;
//   * контекст хука — `&Context` (порт `context.js` уже есть), поэтому
//     `ctx.params`/`ctx.meta` доступны напрямую; `ctx.service` — `?Dyn`.
//
// TODO(port): строковые хуки (`hooks.before: "methodName"` → метод сервиса).
// Нужен реестр методов вида `map[string]ActionBeforeHook`, который передаётся
// в `ActionHooks`; в JS это `service[hookName]`, в V динамического доступа к
// методам структуры нет.
// TODO(port): `action.rawName`/`action.service` приходят из `service.js`
// (ещё не портирован). Сейчас описание действия — `Dyn`: либо
// `ActionHookTarget`, либо карта с ключами `name`/`rawName`/`hooks`/`service`.
// TODO(port): когда появится `ServiceBroker`, навесить middleware через
// `broker.use()` и брать логгер из `broker.getLogger('action-hook')`.

// ActionBeforeHook — хук перед действием. `none` — продолжить, значение —
// прервать вызов действия и использовать значение как результат.
pub type ActionBeforeHook = fn (ctx &Context) ?Dyn

// ActionAfterHook — хук после успешного действия: получает результат,
// возвращает новый результат (или ошибку).
pub type ActionAfterHook = fn (ctx &Context, res Dyn) !AnyValue

// ActionErrorHook — хук ошибки: получает ошибку, может вернуть результат
// (восстановить вызов) или `IError` (пробросить/заменить ошибку).
pub type ActionErrorHook = fn (ctx &Context, err IError) !AnyValue

// ActionBeforeEntry — шаблон имени действия и его before-хуки.
pub struct ActionBeforeEntry {
pub mut:
	pattern string
	hooks   []ActionBeforeHook
}

// ActionAfterEntry — шаблон имени действия и его after-хуки.
pub struct ActionAfterEntry {
pub mut:
	pattern string
	hooks   []ActionAfterHook
}

// ActionErrorEntry — шаблон имени действия и его error-хуки.
pub struct ActionErrorEntry {
pub mut:
	pattern string
	hooks   []ActionErrorHook
}

// ActionHooks — набор хуков одного уровня (сервиса или действия).
//
// Хуки хранятся упорядоченными срезами, а не картами: в JS `Object.keys`
// сохраняет порядок добавления, а V-карта — нет, и порядок вызова хуков
// входит в контракт (см. spec `action-hook.spec.js`).
pub struct ActionHooks {
pub mut:
	before []ActionBeforeEntry
	after  []ActionAfterEntry
	error  []ActionErrorEntry
}

// add_before — добавить before-хук под шаблон `pattern` (JS: `hooks.before[key]`).
pub fn (mut h ActionHooks) add_before(pattern string, hook ActionBeforeHook) {
	mut entries := []ActionBeforeEntry{}
	mut added := false
	for e in h.before {
		if !added && e.pattern == pattern {
			mut ne := e
			ne.hooks << hook
			entries << ne
			added = true
		} else {
			entries << e
		}
	}
	if !added {
		mut hooks := []ActionBeforeHook{}
		hooks << hook
		entries << ActionBeforeEntry{
			pattern: pattern
			hooks:   hooks
		}
	}
	h.before = entries
}

// add_after — добавить after-хук под шаблон `pattern`.
pub fn (mut h ActionHooks) add_after(pattern string, hook ActionAfterHook) {
	mut entries := []ActionAfterEntry{}
	mut added := false
	for e in h.after {
		if !added && e.pattern == pattern {
			mut ne := e
			ne.hooks << hook
			entries << ne
			added = true
		} else {
			entries << e
		}
	}
	if !added {
		mut hooks := []ActionAfterHook{}
		hooks << hook
		entries << ActionAfterEntry{
			pattern: pattern
			hooks:   hooks
		}
	}
	h.after = entries
}

// add_error — добавить error-хук под шаблон `pattern`.
pub fn (mut h ActionHooks) add_error(pattern string, hook ActionErrorHook) {
	mut entries := []ActionErrorEntry{}
	mut added := false
	for e in h.error {
		if !added && e.pattern == pattern {
			mut ne := e
			ne.hooks << hook
			entries << ne
			added = true
		} else {
			entries << e
		}
	}
	if !added {
		mut hooks := []ActionErrorHook{}
		hooks << hook
		entries << ActionErrorEntry{
			pattern: pattern
			hooks:   hooks
		}
	}
	h.error = entries
}

// is_empty — у набора нет ни одного хука.
pub fn (h &ActionHooks) is_empty() bool {
	return h.before.len == 0 && h.after.len == 0 && h.error.len == 0
}

// hook_pattern_matches — подходит ли шаблон к имени действия.
//
// JS: `if (hookName === "*") return false; patterns.some(pattern => match(name, pattern))`.
// `"*"` обрабатывается отдельно (глобальный хук), поэтому здесь он не совпадает.
pub fn hook_pattern_matches(name string, pattern string) bool {
	if pattern == '*' {
		return false
	}
	for p in pattern.split('|') {
		ok := match(name, p)
		if ok {
			return true
		}
	}
	return false
}

// before_hooks — before-хуки для действия `name` в порядке вызова:
// сначала сервисный `"*"`, затем подходящие шаблоны в порядке регистрации.
pub fn (h &ActionHooks) before_hooks(name string) []ActionBeforeHook {
	mut out := []ActionBeforeHook{}
	for e in h.before {
		if e.pattern == '*' {
			out << e.hooks
		}
	}
	for e in h.before {
		if hook_pattern_matches(name, e.pattern) {
			out << e.hooks
		}
	}
	return out
}

// after_hooks — after-хуки для действия `name`: подходящие шаблоны в порядке
// регистрации, затем сервисный `"*"` (в JS `"*"` вызывается последним).
pub fn (h &ActionHooks) after_hooks(name string) []ActionAfterHook {
	mut out := []ActionAfterHook{}
	for e in h.after {
		if hook_pattern_matches(name, e.pattern) {
			out << e.hooks
		}
	}
	for e in h.after {
		if e.pattern == '*' {
			out << e.hooks
		}
	}
	return out
}

// error_hooks — error-хуки для действия `name`: шаблоны, затем `"*"`.
pub fn (h &ActionHooks) error_hooks(name string) []ActionErrorHook {
	mut out := []ActionErrorHook{}
	for e in h.error {
		if hook_pattern_matches(name, e.pattern) {
			out << e.hooks
		}
	}
	for e in h.error {
		if e.pattern == '*' {
			out << e.hooks
		}
	}
	return out
}

// all_before — все before-хуки без фильтра по имени (для `action.hooks`).
pub fn (h &ActionHooks) all_before() []ActionBeforeHook {
	mut out := []ActionBeforeHook{}
	for e in h.before {
		out << e.hooks
	}
	return out
}

// all_after — все after-хуки без фильтра по имени (для `action.hooks`).
pub fn (h &ActionHooks) all_after() []ActionAfterHook {
	mut out := []ActionAfterHook{}
	for e in h.after {
		out << e.hooks
	}
	return out
}

// all_error — все error-хуки без фильтра по имени (для `action.hooks`).
pub fn (h &ActionHooks) all_error() []ActionErrorHook {
	mut out := []ActionErrorHook{}
	for e in h.error {
		out << e.hooks
	}
	return out
}

// matched_before_patterns — имена сработавших шаблонов (для отладочного лога,
// как `broker.logger.debug` в JS).
pub fn (h &ActionHooks) matched_before_patterns(name string) []string {
	mut out := []string{}
	for e in h.before {
		if e.pattern == '*' || hook_pattern_matches(name, e.pattern) {
			out << e.pattern
		}
	}
	return out
}

// matched_after_patterns — то же для after-хуков.
pub fn (h &ActionHooks) matched_after_patterns(name string) []string {
	mut out := []string{}
	for e in h.after {
		if e.pattern == '*' || hook_pattern_matches(name, e.pattern) {
			out << e.pattern
		}
	}
	return out
}

// matched_error_patterns — то же для error-хуков.
pub fn (h &ActionHooks) matched_error_patterns(name string) []string {
	mut out := []string{}
	for e in h.error {
		if e.pattern == '*' || hook_pattern_matches(name, e.pattern) {
			out << e.pattern
		}
	}
	return out
}

// ActionHookTarget — описание действия для middleware: имя (JS `rawName`,
// иначе `name`), хуки сервиса и хуки действия.
pub struct ActionHookTarget {
pub mut:
	name          string
	service_hooks ActionHooks
	action_hooks  ActionHooks
}

// is_empty — у действия нет ни одного хука (JS возвращает исходный handler).
pub fn (t &ActionHookTarget) is_empty() bool {
	return t.service_hooks.is_empty() && t.action_hooks.is_empty()
}

// resolve_action_hook_target — вытащить имя и хуки из описания действия.
//
// Принимает `ActionHookTarget` либо карту в форме JS-описания:
// `{ name, rawName, hooks, service: { schema: { hooks } } }`.
pub fn resolve_action_hook_target(action Dyn) ActionHookTarget {
	if action is ActionHookTarget {
		return action
	}
	mut t := ActionHookTarget{}
	if action is string {
		t.name = action
		return t
	}
	if action is map[string]Dyn {
		raw := action['rawName'] or { Dyn(0) }
		name := action['name'] or { Dyn(0) }
		// JS: `const name = action.rawName || action.name`.
		t.name = if as_string(raw) != '' { as_string(raw) } else { as_string(name) }

		hooks_v := action['hooks'] or { Dyn(0) }
		if hooks_v is ActionHooks {
			t.action_hooks = hooks_v
		}

		svc_v := action['service'] or { Dyn(0) }
		if svc_v is map[string]Dyn {
			schema_v := svc_v['schema'] or { Dyn(0) }
			if schema_v is map[string]Dyn {
				sh_v := schema_v['hooks'] or { Dyn(0) }
				if sh_v is ActionHooks {
					t.service_hooks = sh_v
				}
			}
		}
	}
	return t
}

// action_hook_noop_logger — логгер по умолчанию: ничего не пишет.
pub fn action_hook_noop_logger(level string, message string) {
	_ = level
	_ = message
}

// action_hook_middleware — фабрика middleware (JS: `actionHookMiddleware(broker)`).
// Брокер не нужен: в JS он используется только для `Promise` и логгера.
pub fn action_hook_middleware() Middleware {
	return action_hook_middleware_with_logger(action_hook_noop_logger)
}

// action_hook_middleware_with_logger — фабрика с логгером
// (JS: `broker.logger.debug(...)` при найденных хуках).
pub fn action_hook_middleware_with_logger(logger MwLogger) Middleware {
	return Middleware{
		name:         'ActionHook'
		local_action: fn [logger] (handler ActionHandler, action Dyn) ActionHandler {
			target := resolve_action_hook_target(action)
			if target.is_empty() {
				return handler
			}
			return fn [handler, target, logger] (ctx &Context) !AnyValue {
				return run_action_hooks(ctx, handler, target, logger)!
			}
		}
	}
}

// run_action_hooks — цепочка before → handler → after с переходом в error-хуки
// при любой ошибке (аналог `p.then(...).catch(...)` в JS).
fn run_action_hooks(ctx &Context, handler ActionHandler, target ActionHookTarget, logger MwLogger) !AnyValue {
	mut before := target.service_hooks.before_hooks(target.name)
	before << target.action_hooks.all_before()
	mut after := target.action_hooks.all_after()
	after << target.service_hooks.after_hooks(target.name)

	// JS: `broker.logger.debug("Service Level 'Before' Hooks of ...")`.
	if before.len > 0 || after.len > 0 {
		logger('debug', "ActionHook: '${target.name}' before=${before.len} after=${after.len}")
	}

	mut stopped := false
	mut early := Dyn(0)
	for h in before {
		if v := h(ctx) {
			stopped = true
			early = v
			break
		}
	}

	mut cur := early
	if !stopped {
		res := handler(ctx) or { return run_error_hooks(ctx, target, err, logger)! }
		cur = res.value
	}

	for h in after {
		r := h(ctx, cur) or { return run_error_hooks(ctx, target, err, logger)! }
		cur = r.value
	}
	return any_value(cur)
}

// run_error_hooks — error-хуки: действие → подходящие шаблоны сервиса → `"*"`.
// Успешный возврат хука восстанавливает вызов, `IError` заменяет ошибку.
fn run_error_hooks(ctx &Context, target ActionHookTarget, initial_err IError, logger MwLogger) !AnyValue {
	mut current := initial_err
	hooks := target.action_hooks.all_error()
	service_hooks := target.service_hooks.error_hooks(target.name)
	if hooks.len > 0 || service_hooks.len > 0 {
		logger('debug', "ActionHook: '${target.name}' error hooks=${hooks.len + service_hooks.len}")
	}
	for h in hooks {
		if r := h(ctx, current) {
			return r
		} else {
			current = err
		}
	}
	for h in service_hooks {
		if r := h(ctx, current) {
			return r
		} else {
			current = err
		}
	}
	return IError(current)
}
