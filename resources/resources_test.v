module resources

import base.errors

fn test_limit_and_limits_validation() {
	unset := Limit{}
	assert unset.kind() == .unset
	assert unset.value() == 0
	if _ := unset.validate() {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_limit
		unsafe { err.free() }
	}

	bad_unlim := Limit{
		k:   .unlimited
		val: 5
	}
	if _ := bad_unlim.validate() {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_limit
		unsafe { err.free() }
	}

	f0 := finite_limit(0)
	f100 := finite_limit(100)
	u := unlimited_limit()
	f0.validate() or {
		unsafe { err.free() }
		assert false
		return
	}
	f100.validate() or {
		unsafe { err.free() }
		assert false
		return
	}
	u.validate() or {
		unsafe { err.free() }
		assert false
		return
	}
	assert f100.kind() == .finite
	assert f100.value() == 100
	assert u.kind() == .unlimited
	assert u.value() == 0

	bad_soft_gt := Limits{
		soft: finite_limit(200)
		hard: finite_limit(100)
	}
	if _ := bad_soft_gt.validate() {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_limit
		unsafe { err.free() }
	}

	bad_soft_unlim := Limits{
		soft: unlimited_limit()
		hard: finite_limit(100)
	}
	if _ := bad_soft_unlim.validate() {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_limit
		unsafe { err.free() }
	}

	good_soft_finite_hard_unlim := Limits{
		soft: finite_limit(50)
		hard: unlimited_limit()
	}
	good_soft_finite_hard_unlim.validate() or {
		unsafe { err.free() }
		assert false
		return
	}

	good_both_unlim := Limits{
		soft: unlimited_limit()
		hard: unlimited_limit()
	}
	good_both_unlim.validate() or {
		unsafe { err.free() }
		assert false
		return
	}
}

fn test_cost_constructors() {
	c0 := Cost{}
	cu := unavailable_cost()
	assert c0.kind() == .unavailable
	assert cu.kind() == .unavailable
	assert !cu.is_available()
	if _ := cu.amount() {
		assert false
	}

	cm0 := measured_cost(0)
	assert cm0.kind() == .measured
	assert cm0.is_available()
	assert cm0.amount() or {
		assert false
		return
	} == 0

	ce := estimated_cost(42)
	assert ce.kind() == .estimated
	assert ce.is_available()
	assert ce.amount() or {
		assert false
		return
	} == 42
}

fn alloc_quota(q Quota) &Quota {
	mut p := &Quota{}
	unsafe {
		*p = q
	}
	return p
}

fn alloc_budget(b Budget) &Budget {
	mut p := &Budget{}
	unsafe {
		*p = b
	}
	return p
}

fn test_quota_basic_boundaries_and_errors() {
	mut q0 := &Quota{}
	defer {
		unsafe { free(q0) }
	}
	assert q0.limit().kind() == .unset
	assert q0.used() == 0
	if _ := q0.remaining() {
		assert false
	}
	if _ := q0.try_acquire(1) {
		assert false
	} else {
		assert errors.code_of(err) == err_uninitialized
		unsafe { err.free() }
	}
	if _ := q0.release(1) {
		assert false
	} else {
		assert errors.code_of(err) == err_uninitialized
		unsafe { err.free() }
	}

	if _ := new_quota(Limit{}) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_limit
		unsafe { err.free() }
	}

	q_val := new_quota(finite_limit(100)) or {
		unsafe { err.free() }
		assert false
		return
	}
	mut q := alloc_quota(q_val)
	defer {
		unsafe { free(q) }
	}
	if _ := q.try_acquire(0) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_amount
		unsafe { err.free() }
	}
	if _ := q.release(0) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_amount
		unsafe { err.free() }
	}

	ok1 := q.try_acquire(60) or {
		unsafe { err.free() }
		assert false
		return
	}
	assert ok1
	assert q.used() == 60
	assert q.remaining() or {
		assert false
		return
	} == 40

	ok2 := q.try_acquire(60) or {
		unsafe { err.free() }
		assert false
		return
	}
	assert !ok2
	assert q.used() == 60
	assert q.remaining() or {
		assert false
		return
	} == 40

	if _ := q.release(70) {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_amount
		unsafe { err.free() }
	}
	assert q.used() == 60

	q.release(60) or {
		unsafe { err.free() }
		assert false
		return
	}
	assert q.used() == 0
	assert q.remaining() or {
		assert false
		return
	} == 100

	qu_val := new_quota(unlimited_limit()) or {
		unsafe { err.free() }
		assert false
		return
	}
	mut qu := alloc_quota(qu_val)
	defer {
		unsafe { free(qu) }
	}
	if _ := qu.remaining() {
		assert false
	}
	assert qu.try_acquire(max_u64 - 10) or {
		unsafe { err.free() }
		assert false
		return
	}
	if _ := qu.try_acquire(11) {
		assert false
	} else {
		assert errors.code_of(err) == err_overflow
		unsafe { err.free() }
	}
	assert qu.used() == max_u64 - 10
	assert qu.try_acquire(10) or {
		unsafe { err.free() }
		assert false
		return
	}
	assert qu.used() == max_u64
}

fn quota_worker(q_in &Quota, iters int) {
	mut q := unsafe { q_in }
	for _ in 0 .. iters {
		acquired := q.try_acquire(3) or {
			unsafe { err.free() }
			continue
		}
		assert q.used() <= 6
		if acquired {
			q.release(3) or { unsafe { err.free() } }
		}
	}
}

fn test_quota_concurrent_contention() {
	q_val := new_quota(finite_limit(6)) or {
		unsafe { err.free() }
		assert false
		return
	}
	mut q := alloc_quota(q_val)
	defer {
		unsafe { free(q) }
	}
	mut threads := []thread{cap: 4}
	for _ in 0 .. 4 {
		threads << spawn quota_worker(q, 200)
	}
	for t in threads {
		t.wait()
	}
	unsafe { threads.free() }
	assert q.used() == 0
	assert q.remaining() or {
		assert false
		return
	} == 6
}

fn test_budget_options_and_uninitialized() {
	bad_opts := BudgetOptions{
		limits:            Limits{
			soft: finite_limit(10)
			hard: finite_limit(20)
		}
		max_active_leases: 0
	}
	if _ := bad_opts.validate() {
		assert false
	} else {
		assert errors.code_of(err) == err_invalid_limit
		unsafe { err.free() }
	}

	mut b0 := Budget{}
	assert b0.used() == 0
	if _ := b0.remaining() {
		assert false
	}
	assert !b0.is_over_soft_limit()
	assert b0.active_leases() == 0
	assert b0.is_closed()
	if _ := b0.acquire(1) {
		assert false
	} else {
		assert errors.code_of(err) == err_uninitialized
		unsafe { err.free() }
	}
	if _, _ := b0.try_acquire(1) {
		assert false
	} else {
		assert errors.code_of(err) == err_uninitialized
		unsafe { err.free() }
	}
	b0.close()
	b0.destroy()
}

fn test_budget_3level_hierarchy_rollback_and_soft_limit() {
	mut root := new_budget(BudgetOptions{
		limits:            Limits{
			soft: finite_limit(60)
			hard: finite_limit(100)
		}
		max_active_leases: 4
	}) or {
		unsafe { err.free() }
		assert false
		return
	}
	defer {
		root.destroy()
	}

	mut mid := new_child_budget(mut root, BudgetOptions{
		limits:            Limits{
			soft: finite_limit(50)
			hard: finite_limit(90)
		}
		max_active_leases: 4
	}) or {
		unsafe { err.free() }
		assert false
		return
	}
	defer {
		mid.destroy()
	}

	mut leaf := new_child_budget(mut mid, BudgetOptions{
		limits:            Limits{
			soft: finite_limit(30)
			hard: finite_limit(80)
		}
		max_active_leases: 2
	}) or {
		unsafe { err.free() }
		assert false
		return
	}
	defer {
		leaf.destroy()
	}

	mut l1 := leaf.acquire(50) or {
		unsafe { err.free() }
		assert false
		return
	}
	assert root.used() == 50
	assert mid.used() == 50
	assert leaf.used() == 50
	assert leaf.is_over_soft_limit()
	assert !mid.is_over_soft_limit()
	assert !root.is_over_soft_limit()
	assert leaf.active_leases() == 1

	// Fails on leaf hard limit (80): all 3 levels unchanged.
	if _ := leaf.acquire(40) {
		assert false
	} else {
		assert errors.code_of(err) == err_limit_exceeded
		unsafe { err.free() }
	}
	assert root.used() == 50
	assert mid.used() == 50
	assert leaf.used() == 50
	assert leaf.active_leases() == 1

	// Consume 30 from another child under root so root has 20 left.
	mut sibling := new_child_budget(mut root, BudgetOptions{
		limits:            Limits{
			soft: finite_limit(30)
			hard: finite_limit(50)
		}
		max_active_leases: 2
	}) or {
		unsafe { err.free() }
		assert false
		return
	}
	defer {
		sibling.destroy()
	}
	mut ls := sibling.acquire(30) or {
		unsafe { err.free() }
		assert false
		return
	}
	assert root.used() == 80

	// Fails on root hard limit (100): all levels unchanged.
	if _ := leaf.acquire(25) {
		assert false
	} else {
		assert errors.code_of(err) == err_limit_exceeded
		unsafe { err.free() }
	}
	_, ok_try := leaf.try_acquire(25) or {
		unsafe { err.free() }
		assert false
		return
	}
	assert !ok_try
	assert root.used() == 80
	assert mid.used() == 50
	assert leaf.used() == 50

	// Fill leaf's 2nd slot, then verify slot exhaustion rolls back cleanly.
	mut l2 := leaf.acquire(10) or {
		unsafe { err.free() }
		assert false
		return
	}
	assert leaf.active_leases() == 2
	if _ := leaf.acquire(1) {
		assert false
	} else {
		assert errors.code_of(err) == err_limit_exceeded
		unsafe { err.free() }
	}
	_, ok_slot := leaf.try_acquire(1) or {
		unsafe { err.free() }
		assert false
		return
	}
	assert !ok_slot
	assert root.used() == 90
	assert mid.used() == 60
	assert leaf.used() == 60

	l2.close()
	l1.close()
	ls.close()
	assert root.used() == 0
	assert mid.used() == 0
	assert leaf.used() == 0
	assert leaf.active_leases() == 0
}

fn test_budget_max_hierarchy_depth_boundary() {
	opts := BudgetOptions{
		limits:            Limits{
			soft: finite_limit(100)
			hard: finite_limit(100)
		}
		max_active_leases: 2
	}
	mut chain := []Budget{cap: max_hierarchy_depth}
	root := new_budget(opts) or {
		unsafe { err.free() }
		assert false
		return
	}
	chain << root
	for i := 1; i < max_hierarchy_depth; i++ {
		child := new_child_budget(mut chain[i - 1], opts) or {
			unsafe { err.free() }
			assert false
			return
		}
		chain << child
	}
	// Depth 31 reached; depth 32 must fail with err_overflow.
	if _ := new_child_budget(mut chain[max_hierarchy_depth - 1], opts) {
		assert false
	} else {
		assert errors.code_of(err) == err_overflow
		unsafe { err.free() }
	}

	mut l := chain[max_hierarchy_depth - 1].acquire(25) or {
		unsafe { err.free() }
		assert false
		return
	}
	assert chain[0].used() == 25
	assert chain[max_hierarchy_depth - 1].used() == 25
	l.close()
	assert chain[0].used() == 0

	// Destroy in root-to-leaf order to verify ref-counting keeps parents alive until children destroy.
	for i := 0; i < chain.len; i++ {
		chain[i].destroy()
	}
	unsafe { chain.free() }
}

fn test_lease_release_returns_quota_once() {
	mut budget := new_budget(BudgetOptions{
		limits:            Limits{
			soft: finite_limit(8)
			hard: finite_limit(10)
		}
		max_active_leases: 1
	})!
	defer {
		budget.destroy()
	}
	mut lease := budget.acquire(4)!
	assert budget.used() == 4
	lease.release()
	assert !lease.is_active()
	assert budget.used() == 0
	lease.close()
	lease.release()
	assert budget.used() == 0
	assert budget.active_leases() == 0
}

fn test_lease_lifecycle_idempotence_aliasing_and_destroy_order() {
	opts := BudgetOptions{
		limits:            Limits{
			soft: finite_limit(80)
			hard: finite_limit(100)
		}
		max_active_leases: 2
	}
	mut b := new_budget(opts) or {
		unsafe { err.free() }
		assert false
		return
	}
	mut l := b.acquire(40) or {
		unsafe { err.free() }
		b.destroy()
		assert false
		return
	}
	assert l.amount() == 40
	assert l.is_active()

	// Alias copy closed while BudgetState is still alive returns quota at most once.
	mut alias_l := l
	l.close()
	l.close()
	alias_l.close()
	assert !l.is_active()
	assert l.amount() == 0
	assert b.used() == 0
	assert b.active_leases() == 0

	// Acquire, close budget, verify new acquire rejected, then close lease.
	mut l2 := b.acquire(30) or {
		unsafe { err.free() }
		b.destroy()
		assert false
		return
	}
	b.close()
	assert b.is_closed()
	if _ := b.acquire(10) {
		assert false
	} else {
		assert errors.code_of(err) == err_closed
		unsafe { err.free() }
	}
	if _, _ := b.try_acquire(10) {
		assert false
	} else {
		assert errors.code_of(err) == err_closed
		unsafe { err.free() }
	}
	l2.close()
	assert b.used() == 0
	assert b.active_leases() == 0

	// Acquire on child, destroy both parent and child BEFORE closing lease -> 0 UAF & 0 leaks.
	mut root := new_budget(opts) or {
		unsafe { err.free() }
		b.destroy()
		assert false
		return
	}
	mut child := new_child_budget(mut root, opts) or {
		unsafe { err.free() }
		root.destroy()
		b.destroy()
		assert false
		return
	}
	mut l3 := child.acquire(25) or {
		unsafe { err.free() }
		child.destroy()
		root.destroy()
		b.destroy()
		assert false
		return
	}
	root.destroy()
	child.destroy()
	l3.close()
	l3.close()
	b.destroy()
}

fn budget_worker(b_in &Budget, iters int) {
	mut b := unsafe { b_in }
	for _ in 0 .. iters {
		mut l, ok := b.try_acquire(5) or {
			unsafe { err.free() }
			continue
		}
		assert b.used() <= 15
		if ok {
			l.close()
		}
	}
}

fn test_budget_concurrent_acquire_and_close() {
	mut root := new_budget(BudgetOptions{
		limits:            Limits{
			soft: finite_limit(10)
			hard: finite_limit(15)
		}
		max_active_leases: 4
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
			soft: finite_limit(10)
			hard: finite_limit(15)
		}
		max_active_leases: 4
	}) or {
		unsafe { err.free() }
		assert false
		return
	}
	mut child := alloc_budget(child_val)
	defer {
		child.destroy()
		unsafe { free(child) }
	}

	mut threads := []thread{cap: 4}
	for _ in 0 .. 4 {
		threads << spawn budget_worker(child, 150)
	}
	for t in threads {
		t.wait()
	}
	unsafe { threads.free() }
	assert root.used() == 0
	assert child.used() == 0
	assert child.active_leases() == 0
}
