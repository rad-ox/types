module types

import base.errors

// Deterministic SplitMix64 PRNG for seeded law tests.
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

fn (mut rng SplitMix64) next_i64_range(lo i64, hi i64) i64 {
	span := u64(hi - lo) + 1
	return lo + i64(rng.next_u64() % span)
}

fn oracle_i64_add_overflows(a i64, b i64) bool {
	if a <= 0 || b <= 0 {
		return false
	}
	return u64(a) + u64(b) > u64(max_i64)
}

fn test_law_positivity_and_overflow_safety() {
	seed := u64(0x5eed0001)
	mut rng := SplitMix64{
		state: seed
	}
	for i := 0; i < 500; i++ {
		raw := i64(rng.next_u64())
		if raw > 0 {
			p := positive(raw) or {
				errors.destroy_error(err)
				assert false, 'seed=${seed} iter=${i}: expected positive(${raw}) to succeed'
				return
			}
			assert p.is_valid()
			assert p.value() == raw
		} else {
			if _ := positive(raw) {
				assert false, 'seed=${seed} iter=${i}: expected positive(${raw}) to fail'
			} else {
				code := err.code()
				errors.destroy_error(err)
				assert code == err_non_positive
			}
		}

		// Positive addition vs independent u64 oracle.
		a_raw := rng.next_i64_range(1, max_i64)
		b_raw := if i % 3 == 0 {
			rng.next_i64_range(1, max_i64)
		} else {
			rng.next_i64_range(1, 1000)
		}
		pa := positive(a_raw) or {
			errors.destroy_error(err)
			assert false
			return
		}
		pb := positive(b_raw) or {
			errors.destroy_error(err)
			assert false
			return
		}
		if oracle_i64_add_overflows(a_raw, b_raw) {
			if _ := pa.checked_add(pb) {
				assert false, 'seed=${seed} iter=${i}: expected overflow for ${a_raw} + ${b_raw}'
			} else {
				code := err.code()
				errors.destroy_error(err)
				assert code == err_overflow
			}
		} else {
			sum := pa.checked_add(pb) or {
				errors.destroy_error(err)
				assert false, 'seed=${seed} iter=${i}: unexpected error for ${a_raw} + ${b_raw}'
				return
			}
			assert u64(sum.value()) == u64(a_raw) + u64(b_raw)
		}
	}
}

fn test_law_non_emptiness_preservation() {
	seed := u64(0x5eed0002)
	mut rng := SplitMix64{
		state: seed
	}
	init_arr := [1]
	mut arr := non_empty(init_arr) or {
		errors.destroy_error(err)
		unsafe { init_arr.free() }
		assert false
		return
	}
	unsafe { init_arr.free() }
	mut model := []int{cap: 128}
	model << 1

	for i := 0; i < 100; i++ {
		val := int(rng.next_i64_range(-1000, 1000))
		if i % 3 == 0 {
			arr.push(val) or {
				errors.destroy_error(err)
				arr.destroy()
				unsafe { model.free() }
				assert false, 'seed=${seed} iter=${i}: push failed'
				return
			}
			model << val
		} else if i % 3 == 1 {
			idx := int(rng.next_i64_range(0, model.len - 1))
			arr.set(idx, val) or {
				errors.destroy_error(err)
				arr.destroy()
				unsafe { model.free() }
				assert false, 'seed=${seed} iter=${i}: valid set failed'
				return
			}
			model[idx] = val
		} else {
			bad_idx := if i % 2 == 0 { -1 } else { model.len + 5 }
			if _ := arr.set(bad_idx, val) {
				arr.destroy()
				unsafe { model.free() }
				assert false, 'seed=${seed} iter=${i}: invalid set succeeded'
				return
			} else {
				code := err.code()
				errors.destroy_error(err)
				assert code == err_out_of_bounds
			}
		}
		assert arr.is_valid()
		assert arr.len() >= 1
		assert arr.len() == model.len
		assert (arr.first() or { -999999 }) == model[0]
		assert (arr.last() or { -999999 }) == model[model.len - 1]
	}

	arr.destroy()
	unsafe { model.free() }
}

fn test_law_half_open_range_algebra() {
	seed := u64(0x5eed0003)
	mut rng := SplitMix64{
		state: seed
	}
	for i := 0; i < 400; i++ {
		a1 := rng.next_i64_range(-50, 50)
		b1 := rng.next_i64_range(-50, 50)
		a2 := rng.next_i64_range(-50, 50)
		b2 := rng.next_i64_range(-50, 50)

		if a1 > b1 {
			if _ := range[i64](a1, b1) {
				assert false, 'seed=${seed} iter=${i}: inverted range(${a1}, ${b1}) succeeded'
			} else {
				code := err.code()
				errors.destroy_error(err)
				assert code == err_invalid_range
			}
			continue
		}

		lo1 := a1
		hi1 := b1
		lo2 := if a2 <= b2 { a2 } else { b2 }
		hi2 := if a2 <= b2 { b2 } else { a2 }

		r := range[i64](lo1, hi1) or {
			errors.destroy_error(err)
			assert false
			return
		}
		s := range[i64](lo2, hi2) or {
			errors.destroy_error(err)
			assert false
			return
		}

		// Idempotence: r.intersect(r) == r when non-empty, none when empty.
		self_int := r.intersect(r)
		if r.is_empty() {
			assert self_int == none
		} else {
			si := self_int or {
				assert false
				return
			}
			assert si.start() == r.start() && si.end() == r.end()
		}

		// Commutativity: r.intersect(s) == s.intersect(r) and overlaps equivalence.
		rs := r.intersect(s)
		sr := s.intersect(r)
		assert r.overlaps(s) == (rs != none)
		if rs_val := rs {
			sr_val := sr or {
				assert false
				return
			}
			assert rs_val.start() == sr_val.start() && rs_val.end() == sr_val.end()
		} else {
			assert sr == none
		}

		// Independent containment oracle across [-55, 55].
		for x := i64(-55); x <= 55; x++ {
			in_r := lo1 <= x && x < hi1
			in_s := lo2 <= x && x < hi2
			assert r.contains(x) == in_r
			assert s.contains(x) == in_s
			in_rs := if rs_val := rs { rs_val.contains(x) } else { false }
			assert in_rs == (in_r && in_s)
		}
	}
}

fn test_law_bounded_and_neg_zero() {
	seed := u64(0x5eed0004)
	mut rng := SplitMix64{
		state: seed
	}
	for i := 0; i < 200; i++ {
		lo := rng.next_i64_range(-100, 100)
		hi := rng.next_i64_range(lo, 100)
		v := rng.next_i64_range(-120, 120)
		if v >= lo && v <= hi {
			b := bounded[i64](v, lo, hi) or {
				errors.destroy_error(err)
				assert false, 'seed=${seed} iter=${i}: bounded(${v}, ${lo}, ${hi}) failed'
				return
			}
			assert b.is_valid()
			assert (b.value() or {
				errors.destroy_error(err)
				assert false
				return
			}) == v
		} else {
			if _ := bounded[i64](v, lo, hi) {
				assert false, 'seed=${seed} iter=${i}: bounded(${v}, ${lo}, ${hi}) succeeded'
			} else {
				code := err.code()
				errors.destroy_error(err)
				assert code == err_out_of_bounds
			}
		}
	}

	// -0.0 normalization via IEEE-754 ordering.
	neg_zero := -0.0
	b0 := bounded[f64](neg_zero, 0.0, 1.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert (b0.value() or {
		errors.destroy_error(err)
		assert false
		return
	}) == 0.0
	r0 := range[f64](neg_zero, 0.0) or {
		errors.destroy_error(err)
		assert false
		return
	}
	assert r0.is_empty()
}
