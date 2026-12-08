module errors

const law_seed = u64(0x5EED_E440_2026_0001)

struct LawRng {
mut:
	state u64
}

fn (mut r LawRng) next_u64() u64 {
	r.state += u64(0x9e3779b97f4a7c15)
	mut z := r.state
	z = (z ^ (z >> 30)) * u64(0xbf58476d1ce4e5b9)
	z = (z ^ (z >> 27)) * u64(0x94d049bb133111eb)
	return z ^ (z >> 31)
}

fn (mut r LawRng) next_int(bound int) int {
	return int(r.next_u64() % u64(bound))
}

fn free_law_str(s string) {
	if s != '' {
		unsafe { s.free() }
	}
}

fn test_law_causal_and_category_preservation() {
	mut rng := LawRng{
		state: law_seed
	}
	all_codes := [
		Code.invalid_input,
		.not_found,
		.closed,
		.canceled,
		.timeout,
		.conflict,
		.unavailable,
		.limit_exceeded,
		.unsupported,
		.corrupt,
		.internal,
	]!
	for trial in 0 .. 25 {
		depth := 1 + rng.next_int(max_cause_depth)
		mut oracle_codes := []int{cap: depth}
		mut oracle_cats := []Code{cap: depth}

		root_cat := all_codes[rng.next_int(all_codes.len)]
		root_code := root_cat.int()
		mut cur := new_categorized(root_code, root_cat, 'root_msg')
		oracle_codes << root_code
		oracle_cats << root_cat

		for _ in 1 .. depth {
			c := all_codes[rng.next_int(all_codes.len)]
			cur = wrap_with_code(cur, c.int(), c, 'wrap_msg')
			oracle_codes << c.int()
			oracle_cats << c
		}

		root := root_cause(cur)
		assert code_of(root) == root_code
		assert category_of(root) == root_cat
		assert root.msg() == 'root_msg'

		for c in all_codes {
			mut expected_code := false
			for oc in oracle_codes {
				if oc == c.int() {
					expected_code = true
					break
				}
			}
			mut expected_cat := false
			for ocat in oracle_cats {
				if ocat == c {
					expected_cat = true
					break
				}
			}
			assert has_code(cur, c.int()) == expected_code, 'seed=${law_seed} trial=${trial} code=${c.int()}'
			assert has_category(cur, c) == expected_cat, 'seed=${law_seed} trial=${trial} cat=${c}'
		}

		assert !has_code(cur, 9999)
		unsafe { oracle_codes.free() }
		unsafe { oracle_cats.free() }
		destroy_error(cur)
	}
}

fn test_law_policy_driven_secret_redaction() {
	mut rng := LawRng{
		state: law_seed ^ u64(0xA5A5_5A5A)
	}
	mut patterns := ['token', 'password', 'secret', 'api_key']
	defer {
		patterns.clear()
		unsafe { patterns.free() }
	}
	mixed_keys := ['TOKEN', 'my_ToKeN_v2', 'db_PassWord', 'client_SECRET_id', 'x_API_KEY']!
	safe_keys := ['host', 'port', 'region', 'timeout_ms', 'user_id']!
	secrets := ['sec_alpha_111', 'hunter2_secret', 'tok_live_999', 'p@ssw0rd!']!

	pol := RedactionPolicy{
		sensitive_keys: patterns
		replacement:    '[REDACTED]'
	}

	for trial in 0 .. 40 {
		secret_val := secrets[rng.next_int(secrets.len)]
		key_sensitive := mixed_keys[rng.next_int(mixed_keys.len)]
		key_safe := safe_keys[rng.next_int(safe_keys.len)]

		mut sf := secret_field(key_sensitive, pol) or {
			unsafe { err.free() }
			assert false
			return
		}
		assert sf.is_redacted(), 'seed=${law_seed} trial=${trial}'
		assert sf.value() == '[REDACTED]'
		sf.destroy()

		mut rf := field_with_policy(key_sensitive, secret_val, pol) or {
			unsafe { err.free() }
			assert false
			return
		}
		assert rf.is_redacted(), 'seed=${law_seed} trial=${trial}'
		assert rf.value() == '[REDACTED]'
		assert !rf.value().contains(secret_val)
		rf.destroy()

		mut pf := field_with_policy(key_safe, 'public_val', pol) or {
			unsafe { err.free() }
			assert false
			return
		}
		assert !pf.is_redacted(), 'seed=${law_seed} trial=${trial}'
		assert pf.value() == 'public_val'
		pf.destroy()

		mut fields := []Field{cap: 2}
		fields << field_with_policy(key_sensitive, secret_val, pol) or {
			unsafe { fields.free() }
			unsafe { err.free() }
			assert false
			return
		}
		fields << field_with_policy(key_safe, 'public_val', pol) or {
			fields[0].destroy()
			unsafe { fields.free() }
			unsafe { err.free() }
			assert false
			return
		}
		err := with_fields(Code.invalid_input.int(), .invalid_input, 'bad req', fields)
		for i in 0 .. fields.len {
			fields[i].destroy()
		}
		unsafe { fields.free() }

		if err is StructuredError {
			formatted := err.format_safe()
			assert !formatted.contains(secret_val)
			assert formatted.contains('[REDACTED]')
			assert formatted.contains('public_val')
			free_law_str(formatted)
		} else {
			assert false
		}
		destroy_error(err)
	}
}

fn test_law_bounded_group_atomicity_and_order() {
	mut rng := LawRng{
		state: law_seed ^ u64(0x1234_5678)
	}
	for trial in 0 .. 30 {
		cap_val := 1 + rng.next_int(16)
		attempts := cap_val + 1 + rng.next_int(8)
		mut oracle := []int{cap: cap_val}
		mut g := new_group(cap_val) or {
			unsafe { oracle.free() }
			unsafe { err.free() }
			assert false
			return
		}

		for step in 0 .. attempts {
			code := 2001 + rng.next_int(11)
			e := new(code, 'err')
			if _ := g.add(e) {
				assert step < cap_val, 'seed=${law_seed} trial=${trial} step=${step}'
				oracle << code
			} else {
				assert code_of(err) == Code.limit_exceeded.int()
				destroy_error(err)
				destroy_error(e)
				assert g.len() == oracle.len
			}
			assert g.len() >= 0 && g.len() <= g.cap()
		}

		assert g.len() == oracle.len
		for i in 0 .. oracle.len {
			assert g.code_at(i) or { -1 } == oracle[i]
		}
		unsafe { oracle.free() }
		g.destroy()
	}
}
