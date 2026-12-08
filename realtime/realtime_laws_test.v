module realtime

struct Rng64 {
mut:
	state u64
}

fn (mut r Rng64) next_u64() u64 {
	r.state ^= r.state << 13
	r.state ^= r.state >> 7
	r.state ^= r.state << 17
	return r.state
}

fn (mut r Rng64) intn(bound int) int {
	return int(r.next_u64() % u64(bound))
}

fn oracle_sort_u64(input []u64) []u64 {
	mut out := []u64{cap: input.len}
	for v in input {
		out << v
	}
	// Simple deterministic O(n^2) selection sort as independent oracle
	for i in 0 .. out.len {
		mut min_idx := i
		for j in i + 1 .. out.len {
			if out[j] < out[min_idx] {
				min_idx = j
			}
		}
		if min_idx != i {
			tmp := out[i]
			out[i] = out[min_idx]
			out[min_idx] = tmp
		}
	}
	return out
}

fn oracle_percentile(sorted []u64, p u64) u64 {
	n := u64(sorted.len)
	rank := (p * n + 99) / 100
	idx := if rank == 0 { 0 } else { int(rank - 1) }
	return sorted[idx]
}

fn test_law_quantile_jitter_misses_and_non_wcet() {
	mut rng := Rng64{
		state: u64(0x2026_0404_DEAD_BEEF)
	}

	mut prof := new_profile('riscv64', 'linux', .gc_none, .periodic_observed) or {
		unsafe { err.free() }
		assert false
		return
	}
	defer {
		prof.destroy()
	}

	for trial in 0 .. 40 {
		n := 1 + rng.intn(64)
		mut samples := []u64{cap: n}
		for _ in 0 .. n {
			// Include ties and wide range
			samples << u64(rng.intn(500)) + u64(1)
		}
		budget := u64(1 + rng.intn(500))

		mut rep := summarize_samples(prof, .monotonic_manual, budget, samples) or {
			unsafe { samples.free() }
			unsafe { err.free() }
			assert false
			return
		}

		mut sorted_oracle := oracle_sort_u64(samples)
		mut exp_misses := 0
		for v in samples {
			if v > budget {
				exp_misses++
			}
		}

		assert !rep.is_wcet_certified(), 'trial ${trial}: is_wcet_certified must always be false'
		assert rep.sample_count() == n
		assert rep.min_ns() <= rep.p50_ns()
		assert rep.p50_ns() <= rep.p95_ns()
		assert rep.p95_ns() <= rep.p99_ns()
		assert rep.p99_ns() <= rep.max_ns()
		assert rep.min_ns() == sorted_oracle[0]
		assert rep.max_ns() == sorted_oracle[n - 1]
		assert rep.p50_ns() == oracle_percentile(sorted_oracle, 50)
		assert rep.p95_ns() == oracle_percentile(sorted_oracle, 95)
		assert rep.p99_ns() == oracle_percentile(sorted_oracle, 99)
		assert rep.jitter_ns() == rep.max_ns() - rep.min_ns()
		if n == 1 {
			assert rep.jitter_ns() == 0
		}
		assert rep.miss_count() == exp_misses
		assert rep.miss_count() >= 0 && rep.miss_count() <= rep.sample_count()

		unsafe { sorted_oracle.free() }
		unsafe { samples.free() }
		rep.destroy()
	}
}

fn test_law_permutation_invariance_and_non_mutation() {
	mut rng := Rng64{
		state: u64(0x1122_3344_5566_7788)
	}

	mut prof := new_profile('x86_64', 'linux', .gc_none, .soft_deadline) or {
		unsafe { err.free() }
		assert false
		return
	}
	defer {
		prof.destroy()
	}

	mut base := [u64(15), 300, 42, 300, 999, 1, 77, 300, 180, 500]
	defer {
		unsafe { base.free() }
	}
	budget := u64(300) // equality 300 == 300 must NOT count as a miss

	mut base_rep := summarize_samples(prof, .monotonic_local, budget, base) or {
		unsafe { err.free() }
		assert false
		return
	}
	defer {
		base_rep.destroy()
	}

	for _ in 0 .. 25 {
		mut perm := []u64{cap: base.len}
		for v in base {
			perm << v
		}
		// Fisher-Yates shuffle
		mut i := perm.len - 1
		for i > 0 {
			j := rng.intn(i + 1)
			tmp := perm[i]
			perm[i] = perm[j]
			perm[j] = tmp
			i--
		}
		mut snapshot := []u64{cap: perm.len}
		for v in perm {
			snapshot << v
		}

		mut prep := summarize_samples(prof, .monotonic_local, budget, perm) or {
			unsafe { snapshot.free() }
			unsafe { perm.free() }
			unsafe { err.free() }
			assert false
			return
		}

		assert perm == snapshot, 'summarize_samples must not mutate input slice'
		assert prep.min_ns() == base_rep.min_ns()
		assert prep.p50_ns() == base_rep.p50_ns()
		assert prep.p95_ns() == base_rep.p95_ns()
		assert prep.p99_ns() == base_rep.p99_ns()
		assert prep.max_ns() == base_rep.max_ns()
		assert prep.jitter_ns() == base_rep.jitter_ns()
		assert prep.miss_count() == base_rep.miss_count()
		assert !prep.is_wcet_certified()

		prep.destroy()
		unsafe { snapshot.free() }
		unsafe { perm.free() }
	}
}

fn verify_golden_case(prof ExecutionProfile, input []u64, budget u64, exp_min u64, exp_p50 u64, exp_p95 u64, exp_p99 u64, exp_max u64, exp_jitter u64, exp_misses int) {
	mut rep := summarize_samples(prof, .monotonic_manual, budget, input) or {
		unsafe { err.free() }
		assert false
		return
	}
	defer {
		rep.destroy()
	}
	assert rep.sample_count() == input.len
	assert rep.min_ns() == exp_min
	assert rep.p50_ns() == exp_p50
	assert rep.p95_ns() == exp_p95
	assert rep.p99_ns() == exp_p99
	assert rep.max_ns() == exp_max
	assert rep.jitter_ns() == exp_jitter
	assert rep.miss_count() == exp_misses
	assert !rep.is_wcet_certified()
}

fn test_golden_nearest_rank_oracle() {
	mut prof := new_profile('x86_64', 'linux', .gc_none, .soft_deadline) or {
		unsafe { err.free() }
		assert false
		return
	}
	defer {
		prof.destroy()
	}

	// Size 1
	mut s1 := [u64(42)]
	defer {
		unsafe { s1.free() }
	}
	verify_golden_case(prof, s1, 42, 42, 42, 42, 42, 42, 0, 0)

	// Size 2 (unsorted)
	mut s2 := [u64(30), 10]
	defer {
		unsafe { s2.free() }
	}
	verify_golden_case(prof, s2, 20, 10, 10, 30, 30, 30, 20, 1)

	// Size 5 (unsorted)
	mut s5 := [u64(50), 10, 40, 20, 30]
	defer {
		unsafe { s5.free() }
	}
	verify_golden_case(prof, s5, 30, 10, 30, 50, 50, 50, 40, 2)

	// All-equal values (size 7)
	mut eq7 := [u64(777), 777, 777, 777, 777, 777, 777]
	defer {
		unsafe { eq7.free() }
	}
	verify_golden_case(prof, eq7, 777, 777, 777, 777, 777, 777, 0, 0)
	verify_golden_case(prof, eq7, 776, 777, 777, 777, 777, 777, 0, 7)

	// Reverse-sorted size 100 (100..1), budget=95 -> misses: 96,97,98,99,100 (5)
	mut rev100 := []u64{cap: 100}
	defer {
		unsafe { rev100.free() }
	}
	for i := 100; i >= 1; i-- {
		rev100 << u64(i)
	}
	verify_golden_case(prof, rev100, 95, 1, 50, 95, 99, 100, 99, 5)

	// Reverse-sorted size 1000 (1000..1), budget=990 -> misses: 991..1000 (10)
	mut rev1000 := []u64{cap: 1000}
	defer {
		unsafe { rev1000.free() }
	}
	for i := 1000; i >= 1; i-- {
		rev1000 << u64(i)
	}
	verify_golden_case(prof, rev1000, 990, 1, 500, 950, 990, 1000, 999, 10)
}
