module clock

import time

// Deterministic PRNG (xorshift64*) with pinned seed for reproducible law tests.
struct SeededRng {
mut:
	state u64
}

fn new_rng(seed u64) SeededRng {
	return SeededRng{
		state: if seed == 0 { u64(0x9e3779b97f4a7c15) } else { seed }
	}
}

fn (mut r SeededRng) next_u64() u64 {
	mut x := r.state
	x ^= x >> 12
	x ^= x << 25
	x ^= x >> 27
	r.state = x
	return x * u64(0x2545f4914f6cdd1d)
}

fn (mut r SeededRng) next_range(lo int, hi int) int {
	span := u64(hi - lo + 1)
	return lo + int(r.next_u64() % span)
}

fn ref_is_leap(y int) bool {
	if y % 400 == 0 {
		return true
	}
	if y % 100 == 0 {
		return false
	}
	return y % 4 == 0
}

fn ref_days_in_month(y int, m int) int {
	return match m {
		1, 3, 5, 7, 8, 10, 12 { 31 }
		4, 6, 9, 11 { 30 }
		2 {
			if ref_is_leap(y) { 29 } else { 28 }
		}
		else { 0 }
	}
}

fn push_2(mut buf []u8, v int) {
	buf << u8(`0` + (v / 10) % 10)
	buf << u8(`0` + v % 10)
}

fn push_4(mut buf []u8, v int) {
	buf << u8(`0` + (v / 1000) % 10)
	buf << u8(`0` + (v / 100) % 10)
	buf << u8(`0` + (v / 10) % 10)
	buf << u8(`0` + v % 10)
}

fn build_rfc3339_sample(year int, month int, day int, hour int, minute int, second int, frac_digits u8, frac_val int, off_kind OffsetKind, off_min int) string {
	mut buf := []u8{cap: 40}
	push_4(mut buf, year)
	buf << `-`
	push_2(mut buf, month)
	buf << `-`
	push_2(mut buf, day)
	buf << `T`
	push_2(mut buf, hour)
	buf << `:`
	push_2(mut buf, minute)
	buf << `:`
	push_2(mut buf, second)
	if frac_digits > 0 {
		buf << `.`
		mut pow := 1
		for _ in 0 .. int(frac_digits) - 1 {
			pow *= 10
		}
		mut rem := frac_val
		for _ in 0 .. int(frac_digits) {
			buf << u8(`0` + (rem / pow) % 10)
			rem %= pow
			if pow > 1 {
				pow /= 10
			}
		}
	}
	if off_kind == .utc_z {
		buf << `Z`
	} else if off_kind == .unknown_local {
		buf << `-`
		buf << `0`
		buf << `0`
		buf << `:`
		buf << `0`
		buf << `0`
	} else {
		if off_min < 0 {
			buf << `-`
		} else {
			buf << `+`
		}
		abs_m := if off_min < 0 { -off_min } else { off_min }
		push_2(mut buf, abs_m / 60)
		buf << `:`
		push_2(mut buf, abs_m % 60)
	}
	out := buf.bytestr()
	unsafe { buf.free() }
	return out
}

fn test_law_rfc3339_seeded_roundtrip_and_epoch_equivalence() {
	seed := u64(0x4c61775f436c6f63)
	mut rng := new_rng(seed)

	// Test 300 seeded dates across 0000..9999 with varied offsets and 0..9 fractional digits.
	for _ in 0 .. 300 {
		year := rng.next_range(0, 9999)
		month := rng.next_range(1, 12)
		day := rng.next_range(1, ref_days_in_month(year, month))
		hour := rng.next_range(0, 23)
		minute := rng.next_range(0, 59)
		second := rng.next_range(0, 59)
		fdig := u8(rng.next_range(0, 9))
		mut max_frac := 1
		for _ in 0 .. int(fdig) {
			max_frac *= 10
		}
		frac_val := if fdig == 0 { 0 } else { rng.next_range(0, max_frac - 1) }

		kind_pick := rng.next_range(0, 3)
		mut off_kind := OffsetKind.utc_z
		mut off_min := 0
		if kind_pick == 1 {
			off_kind = .unknown_local
			off_min = 0
		} else if kind_pick >= 2 {
			off_kind = .fixed_offset
			oh := rng.next_range(0, 23)
			om := rng.next_range(0, 59)
			sign := if rng.next_range(0, 1) == 0 { 1 } else { -1 }
			// Avoid -00:00 for fixed_offset (since -00:00 is unknown_local).
			if sign == -1 && oh == 0 && om == 0 {
				off_min = 0
			} else {
				off_min = sign * (oh * 60 + om)
			}
		}

		// Skip edge cases where applying offset pushes UTC year outside 0000..9999 for format_rfc3339_utc.
		if (year == 0 && month == 1 && day == 1 && off_min > 0)
			|| (year == 9999 && month == 12 && day == 31 && off_min < 0) {
			continue
		}

		sample := build_rfc3339_sample(year, month, day, hour, minute, second, fdig, frac_val,
			off_kind, off_min)
		ts := parse(sample) or {
			unsafe { err.free() }
			unsafe { sample.free() }
			assert false, 'failed on seed=${seed}'
			return
		}
		assert ts.offset_kind() == off_kind
		assert ts.offset_minutes() == off_min
		assert ts.frac_digits() == fdig

		rt := ts.format_rfc3339() or {
			unsafe { err.free() }
			unsafe { sample.free() }
			assert false
			return
		}
		assert rt == sample, 'roundtrip mismatch seed=${seed}: ${rt} != ${sample}'
		unsafe { rt.free() }
		unsafe { sample.free() }

		utc_str := ts.format_rfc3339_utc() or {
			unsafe { err.free() }
			assert false
			return
		}
		utc_parsed := parse(utc_str) or {
			unsafe { err.free() }
			unsafe { utc_str.free() }
			assert false
			return
		}
		unsafe { utc_str.free() }
		assert ts.equals_instant(utc_parsed)
	}
}

fn test_law_manual_clock_non_regression_and_wall_independence() {
	seed := u64(0x4d616e75616c436c)
	mut rng := new_rng(seed)

	init_wall := new_timestamp(1_700_000_000, 123_000_000, 60, .fixed_offset, 3, .manual) or {
		unsafe { err.free() }
		assert false
		return
	}
	mut mc := new_manual_clock(init_wall, 50_000) or {
		unsafe { err.free() }
		assert false
		return
	}
	defer {
		mc.destroy()
	}

	mut model_mono := u64(50_000)
	start := mc.monotonic_now() or {
		unsafe { err.free() }
		assert false
		return
	}

	for _ in 0 .. 100 {
		step := rng.next_range(0, 1_000_000_000)
		mc.advance(time.Duration(step)) or {
			unsafe { err.free() }
			assert false
			return
		}
		model_mono += u64(step)
		assert mc.monotonic_now_ns() == model_mono
		el := mc.elapsed(start) or {
			unsafe { err.free() }
			assert false
			return
		}
		assert u64(i64(el)) == model_mono - 50_000

		// Negative advance never mutates state.
		neg := -rng.next_range(1, 1_000_000)
		if _ := mc.advance(time.Duration(neg)) {
			assert false
		} else {
			code := err.code()
			unsafe { err.free() }
			assert code == err_negative_advance
		}
		assert mc.monotonic_now_ns() == model_mono

		// Wall jump (forward or backward) never alters monotonic clock.
		jump_sec := i64(rng.next_range(1_000_000, 2_000_000_000))
		new_w := new_timestamp(jump_sec, 0, 0, .utc_z, 0, .manual) or {
			unsafe { err.free() }
			assert false
			return
		}
		mc.set_wall(new_w) or {
			unsafe { err.free() }
			assert false
			return
		}
		assert mc.monotonic_now_ns() == model_mono
		cur_w := mc.now() or {
			unsafe { err.free() }
			assert false
			return
		}
		assert cur_w.unix_seconds() == jump_sec
	}
}

fn assert_cross_year_offset(input string, expected_utc string) {
	ts := parse(input) or {
		unsafe { err.free() }
		assert false
		return
	}
	rt := ts.format_rfc3339() or {
		unsafe { err.free() }
		assert false
		return
	}
	assert rt == input
	unsafe { rt.free() }

	utc_s := ts.format_rfc3339_utc() or {
		unsafe { err.free() }
		assert false
		return
	}
	assert utc_s == expected_utc
	unsafe { utc_s.free() }

	utc_ts := parse(expected_utc) or {
		unsafe { err.free() }
		assert false
		return
	}
	assert ts.equals_instant(utc_ts)
}

fn test_law_rfc3339_cross_year_offset_boundaries() {
	assert_cross_year_offset('2024-01-01T00:30:00+02:00', '2023-12-31T22:30:00Z')
	assert_cross_year_offset('2023-12-31T23:30:00-02:00', '2024-01-01T01:30:00Z')
	assert_cross_year_offset('2000-01-01T00:00:00+23:59', '1999-12-31T00:01:00Z')
	assert_cross_year_offset('1999-12-31T23:59:59-23:59', '2000-01-01T23:58:59Z')
}
