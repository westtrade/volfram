module main

import foo

fn main() {
	f := foo.Foo{names: ['action']}
	labels := map[string]foo.Any{'action': foo.Any('find')}
	v := f.pick(labels, 'action')
	println('out: ${v} isstr=${v is string}')
}
