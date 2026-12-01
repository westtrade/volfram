module vanadium

// Тесты порта `src/loggers/file.js`.

import os
import time

fn file_test_dir() string {
	return os.join_path(os.temp_dir(), 'vanadium-file-logger-${os.getpid()}')
}

fn file_logger_for(folder string, interval int) FileLogger {
	return new_file_logger(FileLoggerOpts{
		level:    Dyn('info')
		folder:   folder
		filename: 'moleculer-{date}.log'
		interval: interval
	})
}

fn test_file_logger_defaults() {
	l := new_file_logger(none)
	assert l.file_opts.folder == './logs'
	assert l.file_opts.filename == 'moleculer-{date}.log'
	assert l.file_opts.eol == '\n'
	assert l.file_opts.interval == 1000
	assert !l.file_opts.colors
	assert !l.state.has_timer
	assert l.pending() == 0
}

fn test_file_logger_date_format() {
	d := file_logger_date(time.Time{
		year: 2024
		month: 3
		day: 7
		hour: 12
		minute: 30
	})
	assert d == '2024-03-07'
}

fn test_file_logger_strip_ansi() {
	assert file_logger_strip_ansi('plain') == 'plain'
	assert file_logger_strip_ansi('\x1b[31mred\x1b[0m') == 'red'
	assert file_logger_strip_ansi('a\x1b[1;32mb\x1b[0mc') == 'abc'
	assert file_logger_strip_ansi('tail\x1b[31') == 'tail'
}

fn test_file_logger_queue_and_flush() {
	folder := file_test_dir()
	os.rmdir_all(folder) or {}
	mut l := file_logger_for(folder, 1000)
	l.state.log_folder = folder
	l.queue_message('line 1')
	l.queue_message('line 2')
	assert l.pending() == 2
	l.flush() or { panic(err) }
	assert l.pending() == 0
	assert l.state.writes == 1
	path := l.state.current_filename
	assert path.ends_with('.log')
	content := os.read_file(path) or { panic(err) }
	assert content == 'line 1\nline 2\n'
	os.rmdir_all(folder) or {}
}

fn test_file_logger_interval_zero_flushes_immediately() {
	folder := file_test_dir()
	os.rmdir_all(folder) or {}
	mut l := file_logger_for(folder, 0)
	l.state.log_folder = folder
	l.queue_message('immediate')
	assert l.pending() == 0
	assert l.state.writes == 1
	content := os.read_file(l.state.current_filename) or { panic(err) }
	assert content == 'immediate\n'
	os.rmdir_all(folder) or {}
}

fn test_file_logger_get_filename_uses_date() {
	mut l := file_logger_for('/tmp/logs', 1000)
	l.state.log_folder = '/tmp/logs'
	name := l.get_filename()
	assert name.starts_with('/tmp/logs/moleculer-')
	assert name.ends_with('.log')
	assert name.len == '/tmp/logs/moleculer-2024-01-01.log'.len
}

fn test_file_logger_init_creates_folder() {
	folder := file_test_dir()
	os.rmdir_all(folder) or {}
	mut l := file_logger_for(folder, 1000)
	l.file_init(Dyn(0))
	assert l.state.log_folder == folder
	assert os.is_dir(folder)
	assert l.state.has_timer
	os.rmdir_all(folder) or {}
}

fn test_file_logger_init_no_timer_when_zero() {
	mut l := file_logger_for(file_test_dir(), 0)
	l.file_init(Dyn(0))
	assert !l.state.has_timer
}

fn test_file_logger_stop_flushes() {
	folder := file_test_dir()
	os.rmdir_all(folder) or {}
	mut l := file_logger_for(folder, 1000)
	l.state.log_folder = folder
	l.queue_message('before stop')
	l.file_stop() or { panic(err) }
	assert l.pending() == 0
	assert !l.state.has_timer
	content := os.read_file(l.state.current_filename) or { panic(err) }
	assert content == 'before stop\n'
	os.rmdir_all(folder) or {}
}

fn test_file_logger_append_across_flushes() {
	folder := file_test_dir()
	os.rmdir_all(folder) or {}
	mut l := file_logger_for(folder, 1000)
	l.state.log_folder = folder
	l.queue_message('first')
	l.flush() or { panic(err) }
	l.queue_message('second')
	l.flush() or { panic(err) }
	content := os.read_file(l.state.current_filename) or { panic(err) }
	assert content == 'first\nsecond\n'
	assert l.state.writes == 2
	os.rmdir_all(folder) or {}
}

fn test_file_logger_handler_filters_by_level() {
	folder := file_test_dir()
	os.rmdir_all(folder) or {}
	mut l := file_logger_for(folder, 1000)
	l.state.log_folder = folder
	h := l.get_file_log_handler(map[string]Dyn{}) or {
		assert false, 'ожидался обработчик'
		return
	}
	h('debug', [Dyn('hidden')])
	h('info', [Dyn('shown')])
	assert l.pending() == 1
	os.rmdir_all(folder) or {}
}

fn test_file_logger_handler_none_without_level() {
	mut m := map[string]Dyn{}
	m['db'] = Dyn('debug')
	mut l := new_file_logger(FileLoggerOpts{
		level:    Dyn(m)
		folder:   file_test_dir()
		filename: 'x.log'
	})
	// Для модуля без записи и без "**" уровень не задан.
	assert l.get_file_log_handler({
		'mod': Dyn('api')
	}) == none
	assert l.get_file_log_handler({
		'mod': Dyn('db')
	}) != none
}

fn test_file_logger_renders_node_and_namespace() {
	mut l := new_file_logger(FileLoggerOpts{
		level:    Dyn('info')
		folder:   '/tmp/{namespace}'
		filename: '{nodeID}.log'
	})
	l.broker = Dyn(map[string]Dyn{})
	mut vars := map[string]string{}
	vars['namespace'] = 'prod'
	vars['nodeID'] = 'node-1'
	assert l.render('/tmp/{namespace}', vars) == '/tmp/prod'
	assert l.render('{nodeID}.log', vars) == 'node-1.log'
}

fn test_file_logger_eol_option() {
	folder := file_test_dir()
	os.rmdir_all(folder) or {}
	mut l := new_file_logger(FileLoggerOpts{
		level:    Dyn('info')
		folder:   folder
		filename: 'crlf.log'
		eol:      '\r\n'
		interval: 1000
	})
	l.state.log_folder = folder
	l.queue_message('a')
	l.queue_message('b')
	l.flush() or { panic(err) }
	content := os.read_file(l.state.current_filename) or { panic(err) }
	assert content == 'a\r\nb\r\n'
	os.rmdir_all(folder) or {}
}

fn test_file_logger_empty_flush_is_noop() {
	folder := file_test_dir()
	os.rmdir_all(folder) or {}
	mut l := file_logger_for(folder, 1000)
	l.state.log_folder = folder
	l.flush() or { panic(err) }
	assert l.state.writes == 0
	assert l.state.current_filename == ''
	os.rmdir_all(folder) or {}
}
