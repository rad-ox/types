module main

import base.types

struct User {}

fn main() {
	mut uid := types.id[User]('user-42') or { panic(err) }
	defer {
		uid.destroy()
	}
	port := types.bounded[int](8080, 1, 65535) or { panic(err) }
	port_val := port.value() or { panic(err) }
	line := '${uid.value()}:${port_val}'
	defer {
		unsafe { line.free() }
	}
	println(line)
}
