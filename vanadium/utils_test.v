module vanadium

// Порт `test/unit/utils.spec.js` из MoleculerJS.

fn test_match_exact() {
	assert match('users.get', 'users.get')
	assert !match('users.get', 'users.other')
	assert !match('users', 'users.get')
}

fn test_match_star_single_segment() {
	assert match('users.get', 'users.*')
	assert !match('users.get.id', 'users.*')
	assert !match('users', 'users.*')
	assert match('posts.list', 'posts.*')
}

fn test_match_double_star() {
	assert match('users.get', 'users.**')
	assert match('users.get.id', 'users.**')
	assert !match('users', 'users.**')
	assert match('users.a', 'users.**')
	assert match('anything.at.all', '**')
	assert match('single', '**')
}

fn test_match_question_mark() {
	assert match('users.get', 'users.ge?')
	assert !match('users.gt', 'users.ge?')
}

fn test_match_star_alone_matches_single_segment() {
	assert match('users', '*')
	assert !match('users.get', '*')
}

fn test_humanize() {
	assert humanize(0.5) == '500μs'
	assert humanize(0.0005) == '500ns'
	assert humanize(1500.0) == '1s'
	assert humanize(60000.0) == '1m'
	assert humanize(3600000.0) == '1h'
	assert humanize(none) == '?'
}

fn test_parse_byte_string() {
	assert parse_byte_string('1kb') or { -1 } == 1024
	assert parse_byte_string('1mb') or { -1 } == 1048576
	assert parse_byte_string('2.5 kb') or { -1 } == 2560
	assert parse_byte_string('1gb') or { -1 } == 1073741824
	assert parse_byte_string(512) or { -1 } == 512
	assert parse_byte_string('not-a-size') == none
}

fn test_uniq_and_remove() {
	assert uniq(['a', 'b', 'a', 'c', 'b']).join(',') == 'a,b,c'
	assert remove_from_array(['a', 'b', 'c'], 'b').join(',') == 'a,c'
	assert remove_from_array(['a', 'b', 'c'], 'z').join(',') == 'a,b,c'
}

fn test_dot_set() {
	mut obj := map[string]Dyn{}
	dot_set(mut obj, 'a.b.c', Dyn(42)) or { panic(err) }
	a := as_map(obj['a'] or { Dyn('') })
	b := as_map(a['b'] or { Dyn('') })
	assert as_int(b['c'] or { Dyn(0) }) == 42
}

fn test_dot_set_overwrites_scalar() {
	mut obj := map[string]Dyn{'a': Dyn(1)}
	if _ := dot_set(mut obj, 'a.b', Dyn(2)) {
		assert false
	} else {
		assert true
	}
}

fn test_random_int_in_range() {
	for _ in 0 .. 100 {
		v := random_int(1, 6)
		assert v >= 1 && v <= 6
	}
}

fn test_generate_token_format() {
	t := generate_token()
	parts := t.split('-')
	assert parts.len == 5
	assert parts[0].len == 8
	assert parts[1].len == 4
	assert parts[2].len == 4
	assert parts[3].len == 4
	assert parts[4].len == 12
	assert parts[2].starts_with('4')
}

fn test_get_node_id() {
	id := get_node_id()
	assert id.contains('-')
	assert id.len > 2
}

fn test_is_string() {
	assert is_string(Dyn('x'))
	assert !is_string(Dyn(1))
	assert !is_string(Dyn(true))
}
