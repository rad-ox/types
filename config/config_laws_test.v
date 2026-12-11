module config

import os
import base.context
import base.errors

struct LawRng {
mut:
	state u64
}

fn (mut r LawRng) next_u32() u32 {
	r.state = r.state * 6364136223846793005 + 1442695040888963407
	return u32(r.state >> 32)
}

fn (mut r LawRng) next_int(bound int) int {
	return int(r.next_u32() % u32(bound))
}

fn test_law_precedence_determinism_and_reversal() {
	seed := u64(0x517cc1b727220a95)
	mut rng := LawRng{
		state: seed
	}
	keys := ['k0', 'k1', 'k2', 'k3', 'k4']
	schema := Schema{
		fields:         [
			FieldSpec{
				key:        'k0'
				value_type: .int_val
			},
			FieldSpec{
				key:        'k1'
				value_type: .int_val
			},
			FieldSpec{
				key:        'k2'
				value_type: .int_val
			},
			FieldSpec{
				key:        'k3'
				value_type: .int_val
			},
			FieldSpec{
				key:        'k4'
				value_type: .int_val
			},
		]
		max_violations: 8
	}
	src_names := ['s0', 's1', 's2', 's3', 's4']
	val_strs := ['10', '20', '30', '40', '50', '60', '70', '80', '90', '100']
	defer {
		unsafe {
			(&array(&keys)).free()
			schema.fields.free()
			(&array(&src_names)).free()
			(&array(&val_strs)).free()
		}
	}
	for trial in 0 .. 25 {
		num_sources := 2 + rng.next_int(4)
		mut specs := []SourceSpec{cap: num_sources}
		mut exp_has := [false, false, false, false, false]
		mut exp_val := [i64(0), 0, 0, 0, 0]
		mut exp_org := ['', '', '', '', '']
		for s_idx in 0 .. num_sources {
			mut pairs := []EntryView{cap: keys.len}
			for k_idx in 0 .. keys.len {
				if rng.next_int(2) == 1 {
					v_idx := rng.next_int(val_strs.len)
					pairs << EntryView{
						key:       keys[k_idx]
						raw_value: val_strs[v_idx]
						origin:    src_names[s_idx]
					}
					exp_has[k_idx] = true
					exp_val[k_idx] = i64((v_idx + 1) * 10)
					exp_org[k_idx] = src_names[s_idx]
				}
			}
			specs << SourceSpec(MemorySource{
				source_name: src_names[s_idx]
				pairs:       pairs
			})
		}
		mut snap := load_snapshot(specs, schema, LoadOptions{ max_entries: 16 })!
		for k_idx in 0 .. keys.len {
			if exp_has[k_idx] {
				assert snap.has(keys[k_idx])
				assert snap.get_int(keys[k_idx])! == exp_val[k_idx]
				assert snap.origin_of(keys[k_idx]) or { '' } == exp_org[k_idx]
			} else {
				assert !snap.has(keys[k_idx])
			}
		}
		snap.destroy()

		// Reverse sources and compute independent reversed oracle.
		mut rev_specs := []SourceSpec{cap: num_sources}
		mut rev_has := [false, false, false, false, false]
		mut rev_val := [i64(0), 0, 0, 0, 0]
		mut rev_org := ['', '', '', '', '']
		for r_i := num_sources - 1; r_i >= 0; r_i-- {
			rev_specs << specs[r_i]
			sp := specs[r_i]
			if sp is MemorySource {
				for p in sp.pairs {
					for k_idx in 0 .. keys.len {
						if p.key == keys[k_idx] {
							rev_has[k_idx] = true
							rev_val[k_idx] = parse_strict_i64(p.raw_value) or { 0 }
							rev_org[k_idx] = p.origin
						}
					}
				}
			}
		}
		mut rev_snap := load_snapshot(rev_specs, schema, LoadOptions{ max_entries: 16 })!
		for k_idx in 0 .. keys.len {
			if rev_has[k_idx] {
				assert rev_snap.get_int(keys[k_idx])! == rev_val[k_idx]
				assert rev_snap.origin_of(keys[k_idx]) or { '' } == rev_org[k_idx]
			} else {
				assert !rev_snap.has(keys[k_idx])
			}
		}
		rev_snap.destroy()
		for sp in specs {
			if sp is MemorySource {
				unsafe { sp.pairs.free() }
			}
		}
		unsafe {
			specs.free()
			rev_specs.free()
			exp_has.free()
			exp_val.free()
			(&array(&exp_org)).free()
			rev_has.free()
			rev_val.free()
			(&array(&rev_org)).free()
		}
	}
}

fn assert_canceled_reload_preserves(mut w Watcher, mut bg context.Context) ! {
	mut cctx, mut cancel := context.with_cancel(mut bg, context.ContextOptions{
		max_callbacks: 2
		max_children:  2
	})!
	cancel.cancel()
	if mut cs := w.reload(cctx) {
		cs.destroy()
		assert false
	} else {
		assert err.code() == context.err_canceled
		errors.destroy_error(err)
	}
	cctx.destroy()
	cancel.close()
}

fn test_law_atomic_reload_preservation() {
	run_atomic_reload_law()!
}

fn make_law_temp_path(tag string) string {
	tmp := os.temp_dir()
	pid := os.getpid()
	clean := if tmp.len > 1 && (tmp[tmp.len - 1] == `/` || tmp[tmp.len - 1] == `\\`) {
		tmp[..tmp.len - 1]
	} else {
		tmp
	}
	res := '${clean}/types_law_${tag}_${pid}.cfg'
	if tmp.len > 0 {
		unsafe { tmp.free() }
	}
	return res
}

fn run_atomic_reload_law() ! {
	path := make_law_temp_path('watcher')
	defer {
		os.rm(path) or { unsafe { err.free() } }
		unsafe { path.free() }
	}
	os.write_file(path, 'port = 8000\nenabled = true\n')!
	schema := Schema{
		fields:         [
			FieldSpec{
				key:        'port'
				value_type: .int_val
				required:   true
				has_min:    true
				min_val:    1
				has_max:    true
				max_val:    65535
			},
			FieldSpec{
				key:        'enabled'
				value_type: .bool_val
				required:   true
			},
		]
		max_violations: 8
	}
	w_sources := [
		SourceSpec(FileSource{
			path:        path
			max_bytes:   4096
			max_entries: 16
		}),
	]
	defer {
		unsafe {
			w_sources.free()
			schema.fields.free()
		}
	}
	mut w := open_watcher(w_sources, schema, LoadOptions{ max_entries: 16 })!
	mut bg := context.background()
	defer {
		w.destroy()
		bg.destroy()
	}
	run_atomic_reload_loop(mut w, mut bg, path)!
}

fn run_atomic_reload_loop(mut w Watcher, mut bg context.Context, path string) ! {
	mut rng := LawRng{
		state: u64(0x9e3779b97f4a7c15)
	}
	mut exp_ver := u64(1)
	mut exp_port := i64(8000)
	mut exp_enabled := true

	valid_ports := [i64(8000), 8080, 9000, 9090]
	valid_true := [
		'port = 8000\nenabled = true\n',
		'port = 8080\nenabled = true\n',
		'port = 9000\nenabled = true\n',
		'port = 9090\nenabled = true\n',
	]
	valid_false := [
		'port = 8000\nenabled = false\n',
		'port = 8080\nenabled = false\n',
		'port = 9000\nenabled = false\n',
		'port = 9090\nenabled = false\n',
	]
	invalid_payloads := [
		'port = not_int\nenabled = true\n',
		'port = 70000\nenabled = true\n',
		'port = 8080\nenabled = maybe\n',
		'enabled = true\n',
		'port = 8080\nenabled = true\nextra = 1\n',
		'port = "unterminated\n',
	]
	defer {
		unsafe {
			valid_ports.free()
			(&array(&valid_true)).free()
			(&array(&valid_false)).free()
			(&array(&invalid_payloads)).free()
		}
	}

	for _ in 0 .. 20 {
		op := rng.next_int(3)
		if op == 0 {
			// Valid update (may or may not change values)
			pi := rng.next_int(valid_ports.len)
			nb := rng.next_int(2) == 1
			payload := if nb { valid_true[pi] } else { valid_false[pi] }
			os.write_file(path, payload)!
			mut s := w.reload(bg)!
			defer {
				s.destroy()
			}
			if valid_ports[pi] != exp_port || nb != exp_enabled {
				exp_ver++
				exp_port = valid_ports[pi]
				exp_enabled = nb
			}
			assert s.version() == exp_ver
			assert s.get_int('port')! == exp_port
			assert s.get_bool('enabled')! == exp_enabled
		} else if op == 1 {
			// Invalid file -> must fail and preserve exp_ver, exp_port, exp_enabled
			bad_idx := rng.next_int(invalid_payloads.len)
			os.write_file(path, invalid_payloads[bad_idx])!
			if mut bad := w.reload(bg) {
				bad.destroy()
				assert false
			} else {
				errors.destroy_error(err)
			}
		} else {
			// Canceled context -> must fail with 5001 and preserve state
			assert_canceled_reload_preserves(mut w, mut bg)!
		}
		mut cur := w.snapshot()!
		defer {
			cur.destroy()
		}
		assert cur.version() == exp_ver
		assert cur.get_int('port')! == exp_port
		assert cur.get_bool('enabled')! == exp_enabled
	}
}
