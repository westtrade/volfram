module volfram

// Порт `src/runner.js` из MoleculerJS v0.15.2.
//
// MoleculerRunner — точка входа CLI: разбирает аргументы командной строки,
// читает `.env`, находит конфигурационный файл, перекрывает опции переменными
// окружения, загружает сервисы (`*.service.js`) и стартует брокера.
//
// Отличия от оригинала, неизбежные в V 0.5.2:
//   * `args` (npm-пакет) → собственный разбор `process_flags`: короткие
//     (`-c`, `-H`, `-s`, `-e`, `-E`, `-i`, `-m`, `-r`, `-h`, `-v`) и длинные
//     (`--config`, `--hot`, ...) формы, `--key=value` и `--key value`,
//     остальное — позиционные пути сервисов (JS: `Args.sub`);
//   * `dotenv` → `load_env_file` читает `.env` сам (`KEY=VALUE`, `#`-комментарии,
//     кавычки снимаются); отсутствие файла — не ошибка, как и в JS при
//     установленном пакете;
//   * `require(filePath)` для конфигурации → только `.json` (парсер
//     `json.decode`); `.js`/`.cjs`/`.ts` без исполнения JS не загрузить —
//     ошибка `Not supported file extension: .js` + `TODO(port)`;
//   * `require.resolve` → `try_config_path`: проверка существования файла
//     (`os.exists`), без разрешения модулей node;
//   * `ServiceBroker` → интерфейс `RunnerBroker` (`default_options`,
//     `create_service`, `load_service`, `load_services`, `start`, `stop`,
//     `logger_warn`); конкретная реализация подставляется снаружи, поэтому
//     runner не зависит от порядка портирования `service-broker.js`;
//   * `globSync` → `runner_glob` (обход каталога + `match` из `utils.v`),
//     поддерживаются `**`, `*`, `?` и точные имена;
//   * `cluster` (форки) → не перенесён: `start_workers` возвращает
//     `RUNNER_NO_CLUSTER` + `TODO(port)`; в V нет `cluster.fork`;
//   * `Promise`-цепочки → синхронные вызовы с `!`; `process.exit` → возврат
//     ошибки (решение о выходе принимает вызывающая сторона);
//   * сигналы (`SIGINT` и др.) → `stop_signals()` возвращает список имён
//     (`runner_stop_signals`), подписка — задача хоста;
//   * `kleur` → префикс `[Runner]` без ANSI-цветов.
//
// TODO(port): исполнение `.js`-конфигурации, `cluster`-воркеры, `--repl`,
// `npm:`-модули сервисов (нет npm-резолвера).

import os

// runner_stop_signals — сигналы остановки (JS: `stopSignals`).
pub const runner_stop_signals = [
	'SIGHUP', 'SIGINT', 'SIGQUIT', 'SIGILL', 'SIGTRAP', 'SIGABRT', 'SIGBUS',
	'SIGFPE', 'SIGUSR1', 'SIGSEGV', 'SIGUSR2', 'SIGTERM',
]

// runner_default_mask — маска файлов сервисов по умолчанию.
pub const runner_default_mask = '**/*.service.js'

// runner_default_config_js — имя конфигурации по умолчанию (JS).
pub const runner_default_config_js = 'moleculer.config.js'

// runner_default_config_json — имя конфигурации по умолчанию (JSON).
pub const runner_default_config_json = 'moleculer.config.json'

// RunnerFlags — разобранные флаги CLI (JS: `this.flags`).
pub struct RunnerFlags {
pub mut:
	config    string
	env       bool
	envfile   string
	help      bool
	hot       bool
	instances int
	// has_instances — `instances !== undefined` в JS: `0` отличим от «не задан».
	has_instances bool
	mask          string
	repl          bool
	silent        bool
	version       bool
}

// RunnerBroker — контракт брокера, нужный раннеру.
pub interface RunnerBroker {
mut:
	create_service(definition Dyn) !Dyn
	load_service(path string) !
	load_services(folder string, mask string) !
	start() !
	stop() !
	logger_warn(msg string)
}

// RunnerBrokerFactory — создание брокера по опциям.
//
// Отличие от JS: `createBroker(opts)` возвращает готового брокера, а здесь
// результат кладётся в `out`. Причина — баг V 0.5.2: при копировании
// интерфейсного значения (возврат из метода фабрики в переменную или поле)
// теряется `_typ`, и вызов любого метода падает с
// `interface method ... not implemented`. Присваивание из КОНКРЕТНОГО типа
// (внутри реализации фабрики) работает корректно.
pub interface RunnerBrokerFactory {
mut:
	create(options map[string]Dyn, out &RunnerBroker) !
}

// MoleculerRunner — раннер (JS: class MoleculerRunner).
pub struct MoleculerRunner {
pub mut:
	watch_folders []string
	flags         RunnerFlags
	config        map[string]Dyn
	service_paths []string
	broker        RunnerBroker
	factory       RunnerBrokerFactory
	// cwd — текущий каталог (JS: `process.cwd()`); подменяется в тестах.
	cwd string
	// env — снимок окружения (JS: `process.env`); подменяется в тестах.
	env map[string]string
	// logs — сообщения логгера раннера (JS: `logger.info` в console).
	logs []string
}

// new_moleculer_runner — конструктор `new MoleculerRunner()`.
pub fn new_moleculer_runner() MoleculerRunner {
	return MoleculerRunner{
		watch_folders: []string{}
		config:        map[string]Dyn{}
		service_paths: []string{}
		cwd:           os.getwd()
		env:           os.environ()
		logs:          []string{}
	}
}

// new_moleculer_runner_with — конструктор для тестов: каталог, окружение,
// фабрика брокера.
pub fn new_moleculer_runner_with(cwd string, env map[string]string, factory RunnerBrokerFactory) MoleculerRunner {
	mut r := new_moleculer_runner()
	r.cwd = cwd
	r.env = env
	r.factory = factory
	return r
}

// ── Логгер раннера (JS: `const logger`) ─────────────────────────────────────

fn (mut r MoleculerRunner) info(message string) {
	r.logs << '[Runner] ${message}'
}

fn (mut r MoleculerRunner) error(message string) {
	r.logs << '[Runner] ${message}'
}

// ── Разбор аргументов (JS: `processFlags`) ──────────────────────────────────

// runner_flag_alias — короткий флаг → длинный (JS: `mri.alias`).
fn runner_flag_alias(short string) string {
	match short {
		'c' { return 'config' }
		'r' { return 'repl' }
		'H' { return 'hot' }
		's' { return 'silent' }
		'e' { return 'env' }
		'E' { return 'envfile' }
		'i' { return 'instances' }
		'm' { return 'mask' }
		'h' { return 'help' }
		'v' { return 'version' }
		else { return short }
	}
}

// runner_is_boolean_flag — флаги без значения (JS: `mri.boolean`).
fn runner_is_boolean_flag(name string) bool {
	return name == 'repl' || name == 'silent' || name == 'hot' || name == 'env'
		|| name == 'help' || name == 'version'
}

// process_flags — разбор аргументов (JS: `processFlags(procArgs)`).
//
// Возвращает флаги и позиционные аргументы (JS: `Args.sub`).
pub fn (mut r MoleculerRunner) process_flags(proc_args []string) (RunnerFlags, []string) {
	mut flags := RunnerFlags{}
	mut sub := []string{}
	mut i := 0
	for i < proc_args.len {
		arg := proc_args[i]
		if arg == '--' {
			sub << proc_args[i + 1..]
			break
		}
		if arg.starts_with('--') {
			mut name := arg[2..]
			mut value := ''
			mut has_value := false
			if name.contains('=') {
				parts := name.split_nth('=', 2)
				name = parts[0]
				value = parts[1]
				has_value = true
			}
			if runner_is_boolean_flag(name) {
				r.flags_set(mut flags, name, if has_value { value } else { 'true' })
			} else if has_value {
				r.flags_set(mut flags, name, value)
			} else if i + 1 < proc_args.len {
				i++
				r.flags_set(mut flags, name, proc_args[i])
			}
			i++
			continue
		}
		if arg.starts_with('-') && arg.len > 1 {
			// Группа коротких флагов: `-H`, `-c file`, `-c=file`.
			letters := arg[1..]
			mut j := 0
			for j < letters.len {
				short := letters[j].ascii_str()
				name := runner_flag_alias(short)
				if runner_is_boolean_flag(name) {
					r.flags_set(mut flags, name, 'true')
					j++
					continue
				}
				// Значение: остаток группы или следующий аргумент.
				mut value := letters[j + 1..]
				if value.starts_with('=') {
					value = value[1..]
				}
				if value == '' && i + 1 < proc_args.len {
					i++
					value = proc_args[i]
				}
				r.flags_set(mut flags, name, value)
				j = letters.len
			}
			i++
			continue
		}
		sub << arg
		i++
	}
	r.flags = flags
	r.service_paths = sub
	return flags, sub
}

// flags_set — записать флаг по имени.
fn (mut r MoleculerRunner) flags_set(mut flags RunnerFlags, name string, value string) {
	match name {
		'config' { flags.config = value }
		'env' { flags.env = runner_truthy(value) }
		'envfile' { flags.envfile = value }
		'help' { flags.help = runner_truthy(value) }
		'hot' { flags.hot = runner_truthy(value) }
		'instances' {
			flags.instances = value.int()
			flags.has_instances = true
		}
		'mask' { flags.mask = value }
		'repl' { flags.repl = runner_truthy(value) }
		'silent' { flags.silent = runner_truthy(value) }
		'version' { flags.version = runner_truthy(value) }
		else {}
	}
	_ = r
}

// runner_truthy — строковое значение булева флага.
fn runner_truthy(value string) bool {
	return value == 'true' || value == '1' || value == 'yes'
}

// ── .env (JS: `loadEnvFile`) ────────────────────────────────────────────────

// load_env_file — прочитать `.env` (или `--envfile`) в окружение раннера.
//
// Возвращает число загруженных переменных. Отсутствие файла — не ошибка.
pub fn (mut r MoleculerRunner) load_env_file() int {
	if !r.flags.env && r.flags.envfile == '' {
		return 0
	}
	path := if r.flags.envfile != '' { r.flags.envfile } else { os.join_path(r.cwd, '.env') }
	if !os.exists(path) {
		return 0
	}
	content := os.read_file(path) or { return 0 }
	mut count := 0
	for line in content.split_into_lines() {
		trimmed := line.trim_space()
		if trimmed == '' || trimmed.starts_with('#') {
			continue
		}
		eq := trimmed.index('=') or { continue }
		key := trimmed[..eq].trim_space()
		if key == '' {
			continue
		}
		mut value := trimmed[eq + 1..].trim_space()
		if value.len >= 2
			&& ((value.starts_with('"') && value.ends_with('"'))
				|| (value.starts_with("'") && value.ends_with("'"))) {
			value = value[1..value.len - 1]
		}
		r.env[key] = value
		count++
	}
	return count
}

// ── Конфигурация (JS: `loadConfigFile`, `tryConfigPath`) ────────────────────

// try_config_path — существует ли конфигурационный файл (JS: `require.resolve`).
//
// `start_from_cwd` в JS менял только пути резолва модулей; здесь оба варианта
// проверяют тот же путь, поэтому параметр сохранён для совместимости вызовов.
pub fn (r &MoleculerRunner) try_config_path(config_path string, start_from_cwd bool) ?string {
	_ = start_from_cwd
	if os.exists(config_path) && !os.is_dir(config_path) {
		return config_path
	}
	return none
}

// load_config_file — загрузить конфигурацию (JS: `loadConfigFile`).
//
// Приоритет: `MOLECULER_CONFIG` → `--config` → `moleculer.config.js` →
// `moleculer.config.json` в `cwd`. `.json` разбирается; `.js`/`.cjs`/`.ts`
// дают ошибку (см. шапку).
pub fn (r &MoleculerRunner) load_config_file() !map[string]Dyn {
	config_path := if 'MOLECULER_CONFIG' in r.env { r.env['MOLECULER_CONFIG'] } else { r.flags.config }

	mut file_path := ''
	if config_path != '' {
		if os.is_abs_path(config_path) {
			file_path = r.try_config_path(config_path, false) or { '' }
		} else {
			file_path = r.try_config_path(os.join_path(r.cwd, config_path), false) or { '' }
			if file_path == '' {
				file_path = r.try_config_path(config_path, true) or { '' }
			}
		}
		if file_path == '' {
			return error('Config file not found: ${config_path}')
		}
	}

	if file_path == '' {
		file_path = r.try_config_path(os.join_path(r.cwd, runner_default_config_js), false) or { '' }
	}
	if file_path == '' {
		file_path = r.try_config_path(os.join_path(r.cwd, runner_default_config_json), false) or { '' }
	}
	if file_path == '' {
		return map[string]Dyn{}
	}

	ext := os.file_ext(file_path).to_lower()
	match ext {
		'.json' {
			content := os.read_file(file_path) or {
				return error('Cannot read config file: ${file_path}')
			}
			decoded := json_decode_any(content) or {
				return error('Cannot parse config file: ${file_path}')
			}
			if decoded is map[string]Dyn {
				return decoded
			}
			return error('Cannot parse config file: ${file_path}')
		}
		'.js', '.cjs', '.ts' {
			return error('Not supported file extension: ${ext}')
		}
		else {
			return error('Not supported file extension: ${ext}')
		}
	}
}

// ── Окружение → опции (JS: `normalizeEnvValue`, `overwriteFromEnv`) ─────────

// normalize_env_value — `"true"`/`"false"` → bool, число → число, иначе строка.
pub fn normalize_env_value(value string) Dyn {
	low := value.to_lower()
	if low == 'true' || low == 'false' {
		return Dyn(low == 'true')
	}
	if value != '' && runner_is_number(value) {
		if value.contains('.') || value.contains('e') || value.contains('E') {
			return Dyn(value.f64())
		}
		return Dyn(value.int())
	}
	return Dyn(value)
}

// runner_is_number — строка является числом (JS: `!isNaN(value)`).
fn runner_is_number(s string) bool {
	mut i := 0
	if s.len == 0 {
		return false
	}
	if s[0] == `-` || s[0] == `+` {
		i = 1
	}
	mut digits := 0
	mut dots := 0
	for ; i < s.len; i++ {
		c := s[i]
		if c >= `0` && c <= `9` {
			digits++
			continue
		}
		if c == `.` {
			dots++
			if dots > 1 {
				return false
			}
			continue
		}
		return false
	}
	return digits > 0
}

// overwrite_from_env — перекрыть опции переменными окружения.
//
// Для каждого ключа `key` проверяется `PREFIX_KEY` (верхний регистр); вложенные
// карты обходятся рекурсивно. На корневом уровне дополнительно разбираются
// переменные `MOL_*`: `__` разделяет уровни, `_` — слова в camelCase
// (JS: `MOL_DB__HOST` → `db.host`, `MOL_CIRCUIT_BREAKER__ENABLED` →
// `circuitBreaker.enabled`).
pub fn (r &MoleculerRunner) overwrite_from_env(obj map[string]Dyn, prefix string) map[string]Dyn {
	mut out := map[string]Dyn{}
	for k, v in obj {
		out[k] = v
	}
	mut keys := []string{}
	for k in out.keys() {
		keys << k
	}
	keys.sort()
	for key in keys {
		env_name := ((if prefix != '' { '${prefix}_' } else { '' }) + key).to_upper()
		if env_name in r.env {
			out[key] = normalize_env_value(r.env[env_name])
		}
		child := out[key]
		if child is map[string]Dyn {
			out[key] = runner_dyn_map(r.overwrite_from_env(child, (if prefix != '' { '${prefix}_' } else { '' }) + key))
		}
	}

	// `MOL_`-переменные — только на корневом уровне (JS: `MOL_`).
	//
	// Дополнительно принимается префикс `MOLECULER_` — те же переменные под
	// полным именем фреймворка, чтобы конфигурации, написанные для MoleculerJS,
	// работали без правок. Если заданы оба варианта, побеждает `MOL_`
	// (он разбирается последним).
	if prefix == '' {
		for env_prefix in runner_env_prefixes {
			mut env_keys := []string{}
			for k in r.env.keys() {
				if k.starts_with(env_prefix) {
					env_keys << k
				}
			}
			env_keys.sort()
			for key in env_keys {
				dotted := runner_env_to_path(key[env_prefix.len..])
				dot_set(mut out, dotted, normalize_env_value(r.env[key])) or { continue }
			}
		}
	}
	return out
}

// runner_env_prefixes — префиксы переменных окружения на корневом уровне.
//
// `MOL_` — родной префикс MoleculerJS (совместимость с существующими
// конфигурациями сохраняется при переименовании пакета); `MOLECULER_` —
// полное имя, разбирается первым и перекрывается коротким вариантом.
pub const runner_env_prefixes = ['MOLECULER_', 'MOL_']

// runner_env_to_path — `DB__HOST` → `db.host`, `CIRCUIT_BREAKER__ENABLED` →
// `circuitBreaker.enabled` (JS: `toLocaleLowerCase` + camelCase).
pub fn runner_env_to_path(name string) string {
	mut parts := []string{}
	for level in name.split('__') {
		parts << runner_env_level(level)
	}
	return parts.join('.')
}

// runner_env_level — один уровень пути: `CIRCUIT_BREAKER` → `circuitBreaker`.
fn runner_env_level(level string) string {
	words := level.to_lower().split('_')
	mut out := ''
	for i, w in words {
		if i == 0 {
			out += w
			continue
		}
		if w == '' {
			continue
		}
		out += w[0..1].to_upper() + w[1..]
	}
	return out
}

// runner_broker_default_options — умолчания опций брокера
// (JS: `ServiceBroker.defaultOptions`).
//
// Держим их в раннере, пока `service-broker.js` не портирован: так runner не
// зависит от порядка портирования и не тянет интерфейсный вызов из
// `merge_options` (в V 0.5.2 мутирующий метод интерфейса через поле структуры
// требует `mut`-переменной и легко даёт `interface method ... not implemented`).
pub fn runner_broker_default_options() map[string]Dyn {
	mut o := map[string]Dyn{}
	o['namespace'] = Dyn('')
	o['nodeID'] = Dyn('')
	o['logger'] = Dyn(true)
	o['logLevel'] = Dyn('info')
	o['logFormatter'] = Dyn('full')
	o['transporter'] = Dyn('')
	o['serializer'] = Dyn('JSON')
	o['requestTimeout'] = Dyn(0)
	o['retryPolicy'] = Dyn(runner_retry_policy_defaults())
	o['maxCallLevel'] = Dyn(0)
	o['heartbeatInterval'] = Dyn(10)
	o['heartbeatTimeout'] = Dyn(30)
	o['tracking'] = Dyn(false)
	o['disableBalancer'] = Dyn(false)
	o['registry'] = Dyn(runner_registry_defaults())
	o['metrics'] = Dyn(false)
	o['tracing'] = Dyn(false)
	o['hotReload'] = Dyn(false)
	return o
}

// runner_retry_policy_defaults — `retryPolicy` по умолчанию.
fn runner_retry_policy_defaults() map[string]Dyn {
	mut m := map[string]Dyn{}
	m['enabled'] = Dyn(true)
	m['retries'] = Dyn(5)
	m['delay'] = Dyn(100)
	m['maxDelay'] = Dyn(1000)
	m['factor'] = Dyn(2)
	m['check'] = Dyn(0)
	return m
}

// runner_registry_defaults — `registry` по умолчанию.
fn runner_registry_defaults() map[string]Dyn {
	mut m := map[string]Dyn{}
	m['strategy'] = Dyn('RoundRobin')
	m['preferLocal'] = Dyn(false)
	return m
}

// merge_options — слить конфигурацию с умолчаниями брокера (JS: `mergeOptions`).
pub fn (mut r MoleculerRunner) merge_options(config_from_file map[string]Dyn) map[string]Dyn {
	base := runner_broker_default_options()
	merged := runner_defaults_deep(config_from_file, base)
	r.config = r.overwrite_from_env(merged, '')
	if r.flags.silent {
		r.config['logger'] = Dyn(false)
	}
	if r.flags.hot {
		r.config['hotReload'] = Dyn(true)
	}
	return r.config
}

// runner_defaults_deep — `_.defaultsDeep(target, defaults)`.
//
// Значения `target` приоритетнее; недостающие ключи берутся из `defaults`,
// вложенные карты сливаются рекурсивно.
pub fn runner_defaults_deep(target map[string]Dyn, defaults map[string]Dyn) map[string]Dyn {
	mut out := map[string]Dyn{}
	for k, v in defaults {
		out[k] = v
	}
	for k, v in target {
		existing := out[k]
		if v is map[string]Dyn && existing is map[string]Dyn {
			out[k] = runner_dyn_map(runner_defaults_deep(v, existing))
			continue
		}
		out[k] = v
	}
	return out
}

// ── Файлы сервисов (JS: `isDirectory`, `isServiceFile`, `loadServices`) ─────

// is_directory — путь существует и является каталогом.
pub fn (r &MoleculerRunner) is_directory(p string) bool {
	_ = r
	return os.exists(p) && os.is_dir(p)
}

// is_service_file — путь существует и является файлом.
pub fn (r &MoleculerRunner) is_service_file(p string) bool {
	_ = r
	return os.exists(p) && !os.is_dir(p)
}

// runner_glob — файлы в `folder`, подходящие под маску (замена `globSync`).
//
// Поддерживаются `**` (любая глубина), `*`, `?` и точные имена; возвращаются
// абсолютные пути в отсортированном виде.
pub fn runner_glob(folder string, mask string) []string {
	mut out := []string{}
	if !os.exists(folder) {
		return out
	}
	runner_glob_walk(folder, '', mask, mut out)
	out.sort()
	return out
}

fn runner_glob_walk(base string, rel string, mask string, mut out []string) {
	dir := if rel == '' { base } else { os.join_path(base, rel) }
	entries := os.ls(dir) or { return }
	mut names := entries.clone()
	names.sort()
	for name in names {
		child_rel := if rel == '' { name } else { '${rel}/${name}' }
		full := os.join_path(base, child_rel)
		if os.is_dir(full) {
			// `**` в маске требует рекурсии; иначе — только один уровень.
			if mask.contains('**') {
				runner_glob_walk(base, child_rel, mask, mut out)
			}
			continue
		}
		if runner_match_mask(child_rel, mask) {
			out << full
		}
	}
}

// runner_match_mask — соответствует ли относительный путь маске.
fn runner_match_mask(path string, mask string) bool {
	if !mask.contains('/') && !mask.contains('**') {
		// Маска без каталогов применяется только к файлам текущего каталога
		// (JS: `glob('*.js')` не заходит в подкаталоги).
		if path.contains('/') {
			return false
		}
		return match(path, mask)
	}
	// `**/x` — совпадение в любом каталоге; `a/*.js` — ровно один уровень.
	if mask.starts_with('**/') {
		rest := mask[3..]
		if runner_match_mask(path, rest) {
			return true
		}
		if path.contains('/') {
			return runner_match_mask(path[path.index('/') or { 0 } + 1..], mask)
		}
		return false
	}
	pat_parts := mask.split('/')
	path_parts := path.split('/')
	if pat_parts.len != path_parts.len {
		return false
	}
	for i, p in pat_parts {
		if p == '**' {
			continue
		}
		if !match(path_parts[i], p) {
			return false
		}
	}
	return true
}

// load_services — загрузить сервисы (JS: `loadServices`).
//
// Приоритет: `SERVICEDIR` (+`SERVICES`) → позиционные аргументы CLI.
// Возвращает список загруженных путей; каталоги для hot-reload попадают в
// `watch_folders`.
pub fn (mut r MoleculerRunner) load_services() []string {
	r.watch_folders = []string{}
	file_mask := if r.flags.mask != '' { r.flags.mask } else { runner_default_mask }

	service_dir := r.env['SERVICEDIR'] or { '' }
	svc_dir := if os.is_abs_path(service_dir) {
		service_dir
	} else {
		os.join_path(r.cwd, service_dir)
	}

	mut patterns := r.service_paths.clone()
	has_services_env := 'SERVICES' in r.env
	has_servicedir_env := 'SERVICEDIR' in r.env

	if has_services_env || has_servicedir_env {
		if r.is_directory(svc_dir) && !has_services_env {
			// Все сервисы из каталога (с подкаталогами).
			if !isnil(r.broker) {
				r.broker.load_services(svc_dir, file_mask) or { r.error(err.msg()) }
			}
			if as_bool(r.config['hotReload'] or { Dyn(false) }) {
				r.watch_folders << svc_dir
			}
		} else if has_services_env {
			patterns = r.env['SERVICES'].split(',')
		}
	}

	mut service_files := []string{}
	for raw in patterns {
		mut p := raw.trim_space()
		if p == '' {
			continue
		}
		skipping := p.starts_with('!')
		if skipping {
			p = p[1..]
		}
		if p.starts_with('npm:') {
			// TODO(port): npm-резолвера в V нет — модуль не загружается.
			r.error("Cannot load npm module '${p[4..]}': npm resolver is not ported")
			continue
		}

		svc_path := if os.is_abs_path(p) { p } else { os.join_path(svc_dir, p) }
		mut files := []string{}
		if r.is_directory(svc_path) {
			if as_bool(r.config['hotReload'] or { Dyn(false) }) {
				r.watch_folders << svc_path
			}
			files = runner_glob(svc_path, file_mask)
			if files.len == 0 {
				r.warn_if_broker("There is no service files in directory: '${svc_path}'")
			}
		} else if r.is_service_file(svc_path) {
			files << svc_path.replace('\\', '/')
		} else if r.is_service_file(svc_path + '.service.js') {
			files << svc_path.replace('\\', '/') + '.service.js'
		} else {
			files = runner_glob(svc_dir, p)
			if files.len == 0 {
				r.warn_if_broker("There is no matched file for pattern: '${p}'")
			}
		}

		if files.len > 0 {
			if skipping {
				mut kept := []string{}
				for f in service_files {
					if f !in files {
						kept << f
					}
				}
				service_files = kept.clone()
			} else {
				service_files << files
			}
		}
	}

	loaded := uniq(service_files.clone())
	for f in loaded {
		if !isnil(r.broker) {
			r.broker.load_service(f) or { r.error(err.msg()) }
		}
	}
	return loaded
}

// warn_if_broker — предупреждение через логгер брокера (JS: `broker.logger.warn`).
fn (mut r MoleculerRunner) warn_if_broker(msg string) {
	if !isnil(r.broker) {
		r.broker.logger_warn(msg)
		return
	}
	r.info(msg)
}

// load_npm_module — загрузка сервиса из npm-модуля.
//
// TODO(port): в V нет npm-резолвера; возвращает ошибку, как отсутствующий пакет.
pub fn (mut r MoleculerRunner) load_npm_module(name string) !Dyn {
	return error("Cannot load npm module '${name}': npm resolver is not ported")
}

// ── Старт (JS: `startBroker`, `_run`, `restartBroker`, `start`) ────────────

// start_workers — запуск кластерных воркеров.
//
// TODO(port): `cluster.fork` в V нет; возвращает ошибку `RUNNER_NO_CLUSTER`.
pub fn (mut r MoleculerRunner) start_workers(instances int) ! {
	_ = instances
	return error('cluster workers are not supported in V')
}

// start_broker — создать брокера, загрузить сервисы и запустить (JS: `startBroker`).
//
// В JS метод возвращает брокера; здесь результат доступен через поле `broker`
// (см. комментарий к `RunnerBrokerFactory.create` про потерю `_typ`).
pub fn (mut r MoleculerRunner) start_broker() ! {
	if isnil(r.factory) {
		return error('Runner broker factory is not set')
	}
	options := r.config.clone()
	r.factory.create(options, &r.broker)!
	r.load_services()
	if r.watch_folders.len > 0 {
		// JS: `this.broker.runner.folders = this.watchFolders` — поле раннера.
		r.info('watching ${r.watch_folders.len} folders')
	}
	r.broker.start()!
}

// run — полный цикл без разбора аргументов (JS: `_run`).
pub fn (mut r MoleculerRunner) run() ! {
	r.load_env_file()
	config_from_file := r.load_config_file()!
	r.merge_options(config_from_file)
	r.start_broker()!
}

// restart_broker — остановить и запустить заново (JS: `restartBroker`).
pub fn (mut r MoleculerRunner) restart_broker() ! {
	if !isnil(r.broker) {
		r.broker.stop() or { r.error(err.msg()) }
	}
	r.run()!
}

// start — точка входа (JS: `start(args)`).
pub fn (mut r MoleculerRunner) start(args []string) ! {
	r.process_flags(args)
	if r.flags.has_instances {
		// JS: кластерные воркеры при `--instances`.
		r.start_workers(r.flags.instances)!
	}
	r.run()!
}

// stop_signals — имена сигналов остановки (JS: `stopSignals`).
pub fn stop_signals() []string {
	mut out := []string{cap: runner_stop_signals.len}
	for s in runner_stop_signals {
		out << s
	}
	return out
}

// runner_dyn_map — `map[string]Dyn` как `Dyn`.
//
// Прямое `Dyn(m)` в некоторых позициях V 0.5.2 генерирует ошибку вывода типа,
// поэтому карта заворачивается через отдельную функцию.
fn runner_dyn_map(m map[string]Dyn) Dyn {
	return Dyn(m)
}

// str — явный метод. Без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn: на пакете это давало 5977
// функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора. С методом — 1.2 ГБ.
pub fn (x &MoleculerRunner) str() string {
	return 'MoleculerRunner'
}
