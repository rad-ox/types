module validate

import types.errors

struct SplitMix64 {
mut:
	state u64
}

fn (mut rng SplitMix64) next_u64() u64 {
	rng.state += 0x9e3779b97f4a7c15
	mut z := rng.state
	z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ^ (z >> 27)) * 0x94d049bb133111eb
	return z ^ (z >> 31)
}

fn (mut rng SplitMix64) next_int_range(lo int, hi int) int {
	span := u64(hi - lo) + 1
	return lo + int(rng.next_u64() % span)
}

struct LawInput {
	flags []int
}

fn rule_if_flag_0(val LawInput, mut r Report) ! {
	if val.flags.len > 0 && val.flags[0] == 1 {
		r.add('f0', 4001, 'flag 0 triggered')!
	}
}

fn rule_if_flag_1(val LawInput, mut r Report) ! {
	if val.flags.len > 1 && val.flags[1] == 1 {
		r.add('f1', 4002, 'flag 1 triggered')!
	}
}

fn rule_if_flag_2(val LawInput, mut r Report) ! {
	if val.flags.len > 2 && val.flags[2] == 1 {
		r.add('f2', 4003, 'flag 2 triggered')!
	}
}

fn test_law_non_mutation_and_deterministic_order() {
	seed := u64(0x5eed3001)
	mut rng := SplitMix64{
		state: seed
	}
	mut rules := []fn (LawInput, mut Report) !{cap: 3}
	defer {
		unsafe { rules.free() }
	}
	rules << rule_if_flag_0
	rules << rule_if_flag_1
	rules << rule_if_flag_2

	for i := 0; i < 200; i++ {
		f0 := rng.next_int_range(0, 1)
		f1 := rng.next_int_range(0, 1)
		f2 := rng.next_int_range(0, 1)
		mut flags := []int{cap: 3}
		flags << f0
		flags << f1
		flags << f2
		input := LawInput{
			flags: flags
		}
		mut expected := []int{cap: 3}
		if f0 == 1 {
			expected << 4001
		}
		if f1 == 1 {
			expected << 4002
		}
		if f2 == 1 {
			expected << 4003
		}

		mut rep := check_all[LawInput](input, rules, 4) or {
			unsafe { err.free() }
			unsafe {
				flags.free()
				expected.free()
			}
			assert false, 'seed=${seed} iter=${i}: check_all failed'
			return
		}
		assert rep.len() == expected.len
		assert rep.is_valid() == (expected.len == 0)
		assert !rep.is_truncated()
		for j := 0; j < expected.len; j++ {
			v := rep.at(j) or {
				rep.destroy()
				unsafe {
					flags.free()
					expected.free()
				}
				assert false
				return
			}
			assert v.code == expected[j]
		}
		// Input flags must remain unmutated.
		assert input.flags[0] == f0
		assert input.flags[1] == f1
		assert input.flags[2] == f2

		rep.destroy()
		unsafe {
			flags.free()
			expected.free()
		}
	}
}

fn test_law_bounded_truncation_atomicity() {
	seed := u64(0x5eed3002)
	mut rng := SplitMix64{
		state: seed
	}
	paths := ['p0', 'p1', 'p2', 'p3', 'p4', 'p5']!

	for i := 0; i < 150; i++ {
		cap_lim := rng.next_int_range(1, 5)
		ops := rng.next_int_range(1, 10)
		mut rep := new_report(cap_lim) or {
			unsafe { err.free() }
			assert false, 'seed=${seed} iter=${i}: new_report failed'
			return
		}
		mut oracle_codes := []int{cap: cap_lim}
		mut expected_truncated := false

		for step := 0; step < ops; step++ {
			p := paths[step % paths.len]
			code_val := 5000 + step
			if oracle_codes.len < cap_lim {
				rep.add(p, code_val, 'msg') or {
					unsafe { err.free() }
					rep.destroy()
					unsafe { oracle_codes.free() }
					assert false, 'seed=${seed} iter=${i} step=${step}: unexpected add error'
					return
				}
				oracle_codes << code_val
			} else {
				if _ := rep.add(p, code_val, 'msg') {
					rep.destroy()
					unsafe { oracle_codes.free() }
					assert false, 'seed=${seed} iter=${i} step=${step}: expected err_report_full'
					return
				} else {
					err_code := err.code()
					errors.destroy_error(err)
					assert err_code == err_report_full
				}
				expected_truncated = true
			}
			assert rep.len() <= rep.cap()
			assert rep.len() == oracle_codes.len
			assert rep.is_truncated() == expected_truncated
			assert !rep.is_valid()
			for k := 0; k < oracle_codes.len; k++ {
				vw := rep.at(k) or {
					rep.destroy()
					unsafe { oracle_codes.free() }
					assert false
					return
				}
				assert vw.code == oracle_codes[k]
			}
		}
		rep.destroy()
		unsafe { oracle_codes.free() }
	}
}
