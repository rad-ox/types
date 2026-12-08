module resources

import types.errors

const law_seed = u64(0x5EED_4E50_2026_0001)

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

fn alloc_law_quota(q Quota) &Quota {
	mut p := &Quota{}
	unsafe {
		*p = q
	}
	return p
}

fn alloc_law_budget(b Budget) &Budget {
	mut p := &Budget{}
	unsafe {
		*p = b
	}
	return p
}

fn test_law_quota_conservation_and_no_oversubscription() {
	mut rng := LawRng{
		state: law_seed
	}
	for _ in 0 .. 20 {
		hard := u64(10 + rng.next_int(500))
		q_val := new_quota(finite_limit(hard)) or {
			unsafe { err.free() }
			assert false
			return
		}
		mut q := alloc_law_quota(q_val)
		mut ref_used := u64(0)
		for _ in 0 .. 100 {
			op := rng.next_int(3)
			amt := u64(rng.next_int(int(hard) + 50))
			if op != 2 {
				if amt == 0 {
					if _ := q.try_acquire(0) {
						assert false
					} else {
						assert errors.code_of(err) == err_invalid_amount
						unsafe { err.free() }
					}
				} else {
					ok := q.try_acquire(amt) or {
						unsafe { err.free() }
						assert false
						return
					}
					expected := amt <= hard - ref_used
					assert ok == expected
					if expected {
						ref_used += amt
					}
				}
			} else {
				if amt == 0 || amt > ref_used {
					if _ := q.release(amt) {
						assert false
					} else {
						assert errors.code_of(err) == err_invalid_amount
						unsafe { err.free() }
					}
				} else {
					q.release(amt) or {
						unsafe { err.free() }
						assert false
						return
					}
					ref_used -= amt
				}
			}
			u := q.used()
			rem := q.remaining() or {
				assert false
				return
			}
			assert u == ref_used
			assert u <= hard
			assert u + rem == hard
		}
		unsafe { free(q) }
	}
}

fn test_law_budget_hierarchical_rollback_and_conservation() {
	mut rng := LawRng{
		state: law_seed ^ u64(0xA5A5_5A5A)
	}
	for _ in 0 .. 10 {
		root_hard := u64(50 + rng.next_int(200))
		mid_hard := u64(30 + rng.next_int(200))
		leaf_hard := u64(20 + rng.next_int(200))
		leaf_slots := 1 + rng.next_int(6)

		mut root := new_budget(BudgetOptions{
			limits:            Limits{
				soft: finite_limit(root_hard / 2)
				hard: finite_limit(root_hard)
			}
			max_active_leases: 16
		}) or {
			unsafe { err.free() }
			assert false
			return
		}
		mut mid := new_child_budget(mut root, BudgetOptions{
			limits:            Limits{
				soft: finite_limit(mid_hard / 2)
				hard: finite_limit(mid_hard)
			}
			max_active_leases: 16
		}) or {
			unsafe { err.free() }
			root.destroy()
			assert false
			return
		}
		leaf_val := new_child_budget(mut mid, BudgetOptions{
			limits:            Limits{
				soft: finite_limit(leaf_hard / 2)
				hard: finite_limit(leaf_hard)
			}
			max_active_leases: leaf_slots
		}) or {
			unsafe { err.free() }
			mid.destroy()
			root.destroy()
			assert false
			return
		}
		mut leaf := alloc_law_budget(leaf_val)

		mut leases := []Lease{cap: leaf_slots}
		mut ref_used := u64(0)

		for _ in 0 .. 120 {
			if leases.len > 0 && rng.next_int(3) == 0 {
				idx := rng.next_int(leases.len)
				amt := leases[idx].amount()
				leases[idx].close()
				leases[idx].close()
				leases[idx] = leases[leases.len - 1]
				leases.delete(leases.len - 1)
				ref_used -= amt
			} else {
				amt := u64(1 + rng.next_int(60))
				can_fit := leases.len < leaf_slots && amt <= root_hard - ref_used
					&& amt <= mid_hard - ref_used && amt <= leaf_hard - ref_used
				if rng.next_int(2) == 0 {
					if l := leaf.acquire(amt) {
						assert can_fit
						leases << l
						ref_used += amt
					} else {
						assert !can_fit
						assert errors.code_of(err) == err_limit_exceeded
						unsafe { err.free() }
					}
				} else {
					l, ok := leaf.try_acquire(amt) or {
						unsafe { err.free() }
						assert false
						return
					}
					assert ok == can_fit
					if ok {
						leases << l
						ref_used += amt
					}
				}
			}

			assert root.used() == ref_used
			assert mid.used() == ref_used
			assert leaf.used() == ref_used
			assert leaf.active_leases() == u64(leases.len)
			assert root.used() + (root.remaining() or { u64(0) }) == root_hard
			assert mid.used() + (mid.remaining() or { u64(0) }) == mid_hard
			assert leaf.used() + (leaf.remaining() or { u64(0) }) == leaf_hard
		}

		for i := 0; i < leases.len; i++ {
			leases[i].close()
		}
		unsafe { leases.free() }
		leaf.destroy()
		unsafe { free(leaf) }
		mid.destroy()
		root.destroy()
	}
}

fn law_concurrent_worker(b_in &Budget, seed u64, iters int) {
	mut b := unsafe { b_in }
	mut rng := LawRng{
		state: seed
	}
	for _ in 0 .. iters {
		amt := u64(1 + rng.next_int(8))
		mut l, ok := b.try_acquire(amt) or {
			unsafe { err.free() }
			continue
		}
		assert b.used() <= 24
		if ok {
			assert l.amount() == amt
			l.close()
		}
	}
}

fn test_law_budget_concurrent_conservation() {
	mut root := new_budget(BudgetOptions{
		limits:            Limits{
			soft: finite_limit(16)
			hard: finite_limit(24)
		}
		max_active_leases: 8
	}) or {
		unsafe { err.free() }
		assert false
		return
	}
	defer {
		root.destroy()
	}
	child_val := new_child_budget(mut root, BudgetOptions{
		limits:            Limits{
			soft: finite_limit(16)
			hard: finite_limit(24)
		}
		max_active_leases: 8
	}) or {
		unsafe { err.free() }
		assert false
		return
	}
	mut child := alloc_law_budget(child_val)
	defer {
		child.destroy()
		unsafe { free(child) }
	}

	mut threads := []thread{cap: 4}
	for i in 0 .. 4 {
		threads << spawn law_concurrent_worker(child, law_seed + u64(i + 1), 150)
	}
	for t in threads {
		t.wait()
	}
	unsafe { threads.free() }
	assert root.used() == 0
	assert child.used() == 0
	assert child.active_leases() == 0
}
