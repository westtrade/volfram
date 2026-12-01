module volfram

// Тесты порта `src/runner.js`.

import os

// RunnerTestBroker — брокер-заглушка для раннера.
@[heap]
struct RunnerTestBroker {
mut:
	options        map[string]Dyn
	loaded         []string
	started        bool
	stopped        bool
	created        int
	warnings       []string
	fail_on_start  bool
	fail_on_load   bool
	services_loaded int
}

fn (mut b RunnerTestBroker) create_service(definition Dyn) !Dyn {
	_ = definition
	b.created++
	return Dyn(b.created)
}

fn (mut b RunnerTestBroker) load_service(path string) ! {
	if b.fail_on_load {
		return error('load failed')
	}
	b.loaded << path
}

fn (mut b RunnerTestBroker) load_services(folder string, mask string) ! {
	b.services_loaded++
	for f in runner_glob(folder, mask) {
		b.loaded << f
	}
}

fn (mut b RunnerTestBroker) start() ! {
	if b.fail_on_start {
		return error('start failed')
	}
	b.started = true
}

fn (mut b RunnerTestBroker) stop() ! {
	b.stopped = true
	b.started = false
}

fn (mut b RunnerTestBroker) logger_warn(msg string) {
	b.warnings << msg
}

// RunnerTestFactory — фабрика брокера.
@[heap]
struct RunnerTestFactory {
mut:
	broker &RunnerTestBroker
	seen   []map[string]Dyn
}

fn (mut f RunnerTestFactory) create(options map[string]Dyn, out &RunnerBroker) ! {
	f.seen << options.clone()
	unsafe {
		*out = RunnerBroker(f.broker)
	}
}

fn runner_test_env(extra map[string]string) map[string]string {
	mut env := map[string]string{}
	env['HOME'] = '/tmp'
	for k, v in extra {
		env[k] = v
	}
	return env
}

fn runner_test_dir(name string) string {
	dir := os.join_path(os.temp_dir(), 'volfram-runner-${name}-${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir) or {}
	return dir
}

fn test_runner_process_flags_long_and_short() {
	mut r := new_moleculer_runner()
	flags, sub := r.process_flags(['-c', 'my.config.js', '--hot', 'services'])
	assert flags.config == 'my.config.js'
	assert flags.hot
	assert sub == ['services']
}

fn test_runner_process_flags_equals_form() {
	mut r := new_moleculer_runner()
	flags, sub := r.process_flags(['--config=cfg.json', '--mask=**/*.service.ts'])
	assert flags.config == 'cfg.json'
	assert flags.mask == '**/*.service.ts'
	assert sub.len == 0
}

fn test_runner_process_flags_instances() {
	mut r := new_moleculer_runner()
	flags, _ := r.process_flags(['-i', '4'])
	assert flags.instances == 4
	assert flags.has_instances
}

fn test_runner_process_flags_boolean_cluster() {
	mut r := new_moleculer_runner()
	flags, _ := r.process_flags(['-Hs'])
	assert flags.hot
	assert flags.silent
}

fn test_runner_process_flags_double_dash() {
	mut r := new_moleculer_runner()
	_, sub := r.process_flags(['--', '-not-a-flag', 'x'])
	assert sub == ['-not-a-flag', 'x']
}

fn test_runner_normalize_env_value() {
	assert as_bool(normalize_env_value('true'))
	assert !as_bool(normalize_env_value('false'))
	assert as_int(normalize_env_value('42')) == 42
	assert as_f64(normalize_env_value('1.5')) == 1.5
	assert as_string(normalize_env_value('hello')) == 'hello'
	assert as_string(normalize_env_value('v1.2.3')) == 'v1.2.3'
}

fn test_runner_env_to_path() {
	assert runner_env_to_path('DB__HOST') == 'db.host'
	assert runner_env_to_path('CIRCUIT_BREAKER__ENABLED') == 'circuitBreaker.enabled'
	assert runner_env_to_path('NAMESPACE') == 'namespace'
}

fn test_runner_load_env_file() {
	dir := runner_test_dir('env')
	os.write_file(os.join_path(dir, '.env'), "# comment\nFOO=bar\nQUOTED=\"x y\"\nEMPTY=\n") or {
		panic(err)
	}
	mut r := new_moleculer_runner_with(dir, runner_test_env(map[string]string{}), &RunnerTestFactory{ broker: &RunnerTestBroker{} })
	r.flags.env = true
	n := r.load_env_file()
	assert n == 3
	assert r.env['FOO'] == 'bar'
	assert r.env['QUOTED'] == 'x y'
	os.rmdir_all(dir) or {}
}

fn test_runner_load_env_file_missing_is_ok() {
	dir := runner_test_dir('envmissing')
	mut r := new_moleculer_runner_with(dir, runner_test_env(map[string]string{}), &RunnerTestFactory{ broker: &RunnerTestBroker{} })
	r.flags.env = true
	assert r.load_env_file() == 0
	os.rmdir_all(dir) or {}
}

fn test_runner_load_config_json() {
	dir := runner_test_dir('cfg')
	os.write_file(os.join_path(dir, 'moleculer.config.json'),
		'{"namespace":"prod","logLevel":"debug","circuitBreaker":{"enabled":true}}') or {
		panic(err)
	}
	r := new_moleculer_runner_with(dir, runner_test_env(map[string]string{}), &RunnerTestFactory{ broker: &RunnerTestBroker{} })
	cfg := r.load_config_file() or { panic(err) }
	assert as_string(cfg['namespace']) == 'prod'
	assert as_string(cfg['logLevel']) == 'debug'
	assert as_bool(as_map(cfg['circuitBreaker'])['enabled'])
	os.rmdir_all(dir) or {}
}

fn test_runner_load_config_missing_returns_empty() {
	dir := runner_test_dir('cfgempty')
	r := new_moleculer_runner_with(dir, runner_test_env(map[string]string{}), &RunnerTestFactory{ broker: &RunnerTestBroker{} })
	cfg := r.load_config_file() or { panic(err) }
	assert cfg.len == 0
	os.rmdir_all(dir) or {}
}

fn test_runner_load_config_not_found_error() {
	dir := runner_test_dir('cfgmissing')
	mut r := new_moleculer_runner_with(dir, runner_test_env(map[string]string{}), &RunnerTestFactory{ broker: &RunnerTestBroker{} })
	r.flags.config = 'nope.json'
	if _ := r.load_config_file() {
		assert false, 'ожидалась ошибка Config file not found'
	} else {
		assert err.msg().contains('Config file not found')
	}
	os.rmdir_all(dir) or {}
}

fn test_runner_load_config_env_priority() {
	dir := runner_test_dir('cfgenv')
	os.write_file(os.join_path(dir, 'fromenv.json'), '{"logLevel":"warn"}') or { panic(err) }
	os.write_file(os.join_path(dir, 'fromflag.json'), '{"logLevel":"trace"}') or { panic(err) }
	mut r := new_moleculer_runner_with(dir, runner_test_env({
		'MOLECULER_CONFIG': os.join_path(dir, 'fromenv.json')
	}), &RunnerTestFactory{
		broker: &RunnerTestBroker{}
	})
	r.flags.config = os.join_path(dir, 'fromflag.json')
	cfg := r.load_config_file() or { panic(err) }
	assert as_string(cfg['logLevel']) == 'warn'
	os.rmdir_all(dir) or {}
}

fn test_runner_load_config_js_unsupported() {
	dir := runner_test_dir('cfgjs')
	os.write_file(os.join_path(dir, 'moleculer.config.js'), 'module.exports = {}') or { panic(err) }
	r := new_moleculer_runner_with(dir, runner_test_env(map[string]string{}), &RunnerTestFactory{ broker: &RunnerTestBroker{} })
	if _ := r.load_config_file() {
		assert false, 'ожидалась ошибка Not supported file extension'
	} else {
		assert err.msg().contains('Not supported file extension: .js')
	}
	os.rmdir_all(dir) or {}
}

fn test_runner_defaults_deep() {
	mut target := map[string]Dyn{}
	target['logLevel'] = Dyn('debug')
	mut defaults := map[string]Dyn{}
	defaults['logLevel'] = Dyn('info')
	defaults['namespace'] = Dyn('')
	mut sub_default := map[string]Dyn{}
	sub_default['enabled'] = Dyn(false)
	sub_default['threshold'] = Dyn(0.5)
	defaults['circuitBreaker'] = Dyn(sub_default)
	mut sub_target := map[string]Dyn{}
	sub_target['enabled'] = Dyn(true)
	target['circuitBreaker'] = Dyn(sub_target)

	out := runner_defaults_deep(target, defaults)
	assert as_string(out['logLevel']) == 'debug'
	assert as_string(out['namespace']) == ''
	cb := as_map(out['circuitBreaker'])
	assert as_bool(cb['enabled'])
	assert as_f64(cb['threshold']) == 0.5
}

fn test_runner_overwrite_from_env() {
	mut r := new_moleculer_runner_with('/tmp', runner_test_env({
		'LOGLEVEL':    'trace'
		'NAMESPACE':   'test'
		'MOL_DB__HOST': 'db.local'
	}), &RunnerTestFactory{
		broker: &RunnerTestBroker{}
	})
	mut cfg := map[string]Dyn{}
	cfg['logLevel'] = Dyn('info')
	cfg['namespace'] = Dyn('')
	out := r.overwrite_from_env(cfg, '')
	assert as_string(out['logLevel']) == 'trace'
	assert as_string(out['namespace']) == 'test'
	assert as_string(as_map(out['db'])['host']) == 'db.local'
}

fn test_runner_env_prefix_moleculer() {
	// Полное имя фреймворка тоже принимается: конфигурации, написанные для
	// MoleculerJS, работают без правок.
	mut r := new_moleculer_runner_with('/tmp', runner_test_env({
		'MOLECULER_DB__HOST':           'db.full'
		'MOLECULER_CIRCUIT_BREAKER__ENABLED': 'false'
	}), &RunnerTestFactory{
		broker: &RunnerTestBroker{}
	})
	mut cfg := map[string]Dyn{}
	out := r.overwrite_from_env(cfg, '')
	assert as_string(as_map(out['db'])['host']) == 'db.full'
	assert !as_bool(as_map(out['circuitBreaker'])['enabled'])
}

fn test_runner_env_short_prefix_wins() {
	// `MOL_` — родной префикс MoleculerJS и приоритетнее длинного варианта.
	mut r := new_moleculer_runner_with('/tmp', runner_test_env({
		'MOLECULER_NAMESPACE': 'long'
		'MOL_NAMESPACE':       'short'
	}), &RunnerTestFactory{
		broker: &RunnerTestBroker{}
	})
	out := r.overwrite_from_env(map[string]Dyn{}, '')
	assert as_string(out['namespace']) == 'short'
}

fn test_runner_merge_options_applies_flags() {
	mut broker := &RunnerTestBroker{}
	mut factory := &RunnerTestFactory{
		broker: broker
	}
	mut r := new_moleculer_runner_with('/tmp', runner_test_env(map[string]string{}), factory)
	r.flags.silent = true
	r.flags.hot = true
	mut from_file := map[string]Dyn{}
	from_file['logLevel'] = Dyn('debug')
	out := r.merge_options(from_file)
	assert as_string(out['logLevel']) == 'debug'
	assert !as_bool(out['logger'])
	assert as_bool(out['hotReload'])
}

fn test_runner_glob_finds_service_files() {
	dir := runner_test_dir('glob')
	os.mkdir_all(os.join_path(dir, 'sub')) or {}
	os.write_file(os.join_path(dir, 'a.service.js'), '') or { panic(err) }
	os.write_file(os.join_path(dir, 'b.js'), '') or { panic(err) }
	os.write_file(os.join_path(dir, 'sub', 'c.service.js'), '') or { panic(err) }
	files := runner_glob(dir, '**/*.service.js')
	assert files.len == 2
	mut names := []string{}
	for f in files {
		names << os.file_name(f)
	}
	assert 'a.service.js' in names
	assert 'c.service.js' in names
	os.rmdir_all(dir) or {}
}

fn test_runner_match_mask() {
	assert runner_match_mask('a.service.js', '**/*.service.js')
	assert runner_match_mask('sub/a.service.js', '**/*.service.js')
	assert !runner_match_mask('sub/a.js', '**/*.service.js')
	assert runner_match_mask('a.js', '*.js')
	assert !runner_match_mask('sub/a.js', '*.js')
}

fn test_runner_load_services_from_cli_paths() {
	dir := runner_test_dir('loadsvc')
	os.write_file(os.join_path(dir, 'posts.service.js'), '') or { panic(err) }
	mut broker := &RunnerTestBroker{}
	mut factory := &RunnerTestFactory{
		broker: broker
	}
	mut r := new_moleculer_runner_with(dir, runner_test_env(map[string]string{}), factory)
	factory.create(map[string]Dyn{}, &r.broker) or { panic(err) }
	r.service_paths = ['posts.service.js']
	loaded := r.load_services()
	assert loaded.len == 1
	assert broker.loaded.len == 1
	os.rmdir_all(dir) or {}
}

fn test_runner_load_services_shorthand_name() {
	dir := runner_test_dir('shorthand')
	os.write_file(os.join_path(dir, 'users.service.js'), '') or { panic(err) }
	mut broker := &RunnerTestBroker{}
	mut factory := &RunnerTestFactory{
		broker: broker
	}
	mut r := new_moleculer_runner_with(dir, runner_test_env(map[string]string{}), factory)
	factory.create(map[string]Dyn{}, &r.broker) or { panic(err) }
	r.service_paths = ['users']
	loaded := r.load_services()
	assert loaded.len == 1
	assert loaded[0].ends_with('users.service.js')
	os.rmdir_all(dir) or {}
}

fn test_runner_load_services_servicedir_env() {
	dir := runner_test_dir('servicedir')
	os.mkdir_all(os.join_path(dir, 'services')) or {}
	os.write_file(os.join_path(dir, 'services', 'x.service.js'), '') or { panic(err) }
	mut broker := &RunnerTestBroker{}
	mut factory := &RunnerTestFactory{
		broker: broker
	}
	mut env := runner_test_env(map[string]string{})
	env['SERVICEDIR'] = os.join_path(dir, 'services')
	mut r := new_moleculer_runner_with(dir, env, factory)
	factory.create(map[string]Dyn{}, &r.broker) or { panic(err) }
	r.load_services()
	assert broker.services_loaded == 1
	assert broker.loaded.len == 1
	os.rmdir_all(dir) or {}
}

fn test_runner_load_services_skipping_pattern() {
	dir := runner_test_dir('skip')
	os.write_file(os.join_path(dir, 'a.service.js'), '') or { panic(err) }
	os.write_file(os.join_path(dir, 'b.service.js'), '') or { panic(err) }
	mut broker := &RunnerTestBroker{}
	mut factory := &RunnerTestFactory{
		broker: broker
	}
	mut r := new_moleculer_runner_with(dir, runner_test_env(map[string]string{}), factory)
	factory.create(map[string]Dyn{}, &r.broker) or { panic(err) }
	r.service_paths = ['*.service.js', '!b.service.js']
	loaded := r.load_services()
	assert loaded.len == 1
	assert os.file_name(loaded[0]) == 'a.service.js'
	os.rmdir_all(dir) or {}
}

fn test_runner_start_broker_and_restart() {
	dir := runner_test_dir('start')
	os.write_file(os.join_path(dir, 'moleculer.config.json'), '{"logLevel":"warn"}') or { panic(err) }
	mut broker := &RunnerTestBroker{}
	mut factory := &RunnerTestFactory{
		broker: broker
	}
	mut r := new_moleculer_runner_with(dir, runner_test_env(map[string]string{}), factory)
	r.run() or { panic(err) }
	assert broker.started
	assert factory.seen.len >= 1
	assert as_string(r.config['logLevel']) == 'warn'
	r.restart_broker() or { panic(err) }
	assert broker.stopped
	assert broker.started
	os.rmdir_all(dir) or {}
}

fn test_runner_start_propagates_broker_error() {
	dir := runner_test_dir('starterr')
	mut broker := &RunnerTestBroker{
		fail_on_start: true
	}
	mut factory := &RunnerTestFactory{
		broker: broker
	}
	mut r := new_moleculer_runner_with(dir, runner_test_env(map[string]string{}), factory)
	mut caught := ''
	r.run() or { caught = err.msg() }
	assert caught == 'start failed'
	os.rmdir_all(dir) or {}
}

fn test_runner_start_workers_unsupported() {
	mut r := new_moleculer_runner()
	if _ := r.start_workers(2) {
		assert false, 'ожидалась ошибка про cluster'
	} else {
		assert err.msg().contains('cluster')
	}
}

fn test_runner_stop_signals() {
	signals := stop_signals()
	assert signals.len == 12
	assert 'SIGINT' in signals
	assert 'SIGTERM' in signals
}

fn test_runner_load_npm_module_unsupported() {
	mut r := new_moleculer_runner()
	if _ := r.load_npm_module('my-service') {
		assert false, 'ожидалась ошибка про npm'
	} else {
		assert err.msg().contains('npm')
	}
}

// str — обязателен: без него V генерирует __v3_autostr для структуры,
// а для Dyn-поля раскрывает ВСЕ реализации Dyn (взрыв памяти компилятора).
fn (x &RunnerTestBroker) str() string {
	return 'RunnerTestBroker'
}

