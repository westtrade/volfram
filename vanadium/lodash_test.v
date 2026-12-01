module vanadium

// Тесты для lodash-хелперов (vanadium/lodash.v).

fn m1() map[string]Dyn {
	return map[string]Dyn{
		'a': Dyn(1)
		'b': Dyn(map[string]Dyn{'c': Dyn(2)})
	}
}

fn test_defaults_deep_fills_missing() {
	mut target := m1()
	defaults_deep(mut target, map[string]Dyn{
		'a': Dyn(99)
		'x': Dyn('new')
	})
	assert as_int(target['a']) == 1
	assert as_string(target['x']) == 'new'
}

fn test_defaults_deep_recurses_into_nested() {
	mut target := m1()
	defaults_deep(mut target, map[string]Dyn{
		'b': Dyn(map[string]Dyn{
			'c': Dyn(99)
			'd': Dyn(4)
		})
	})
	b := as_map(target['b'])
	assert as_int(b['c']) == 2
	assert as_int(b['d']) == 4
}

fn test_compact() {
	arr := [Dyn(0), Dyn(1), Dyn(''), Dyn('x'), Dyn(false), Dyn(true), Dyn([]Dyn{})]
	out := compact(arr)
	assert out.len == 3
	assert as_int(out[0]) == 1
	assert as_string(out[1]) == 'x'
	assert as_bool(out[2]) == true
}

fn test_omit_and_pick() {
	m := map[string]Dyn{
		'a': Dyn(1)
		'b': Dyn(2)
		'c': Dyn(3)
	}
	o := omit(m, ['b'])
	assert o.len == 2
	assert 'b' !in o
	p := pick(m, ['a', 'c', 'zzz'])
	assert p.len == 2
	assert 'zzz' !in p
}

fn test_clone_deep_is_independent() {
	src := m1()
	cp := as_map(clone_deep(src))
	mut nested := as_map(cp['b'])
	nested['c'] = Dyn(42)
	orig_nested := as_map(src['b'])
	assert as_int(orig_nested['c']) == 2
}

fn test_get_path() {
	arr := [Dyn(10), Dyn(20)]
	inner := map[string]Dyn{'b': Dyn(arr)}
	m := map[string]Dyn{'a': Dyn(inner)}
	v := get(m, 'a.b.1') or { panic('not found') }
	assert as_int(v) == 20
	assert get(m, 'a.zz') == none
	assert get(m, 'a.b.9') == none
}

fn test_is_equal_deep() {
	one_two := [Dyn(1), Dyn(2)]
	one_three := [Dyn(1), Dyn(3)]
	a := map[string]Dyn{'x': Dyn(one_two)}
	b := map[string]Dyn{'x': Dyn(one_two)}
	c := map[string]Dyn{'x': Dyn(one_three)}
	assert is_equal(a, b)
	assert !is_equal(a, c)
}

fn test_pad_and_repeat() {
	assert pad_start('7', 3, '0') == '007'
	assert pad_end('7', 3, '0') == '700'
	assert pad_start('1234', 2, '0') == '1234'
	assert repeat('ab', 3) == 'ababab'
	assert repeat('ab', 0) == ''
}

fn test_flat_map_and_remove_where() {
	out := flat_map([Dyn(1), Dyn(2)], fn (v Dyn) []Dyn {
		n := as_int(v)
		return [Dyn(n), Dyn(n * 10)]
	})
	assert out.len == 4
	assert as_int(out[3]) == 20

	mut arr := [Dyn(1), Dyn(2), Dyn(3), Dyn(4)]
	removed := remove_where(mut arr, fn (v Dyn) bool {
		return as_int(v) % 2 == 0
	})
	assert removed.len == 2
	assert arr.len == 2
	assert as_int(arr[0]) == 1
	assert as_int(arr[1]) == 3
}

fn test_uniq_by_and_uniq_with() {
	arr := [Dyn('aa'), Dyn('ab'), Dyn('ba')]
	by_first := uniq_by(arr, fn (v Dyn) string {
		return as_string(v)[0..1]
	})
	assert by_first.len == 2

	same := uniq_with([Dyn(1), Dyn(1), Dyn(2)], fn (a Dyn, b Dyn) bool {
		return as_int(a) == as_int(b)
	})
	assert same.len == 2
}
