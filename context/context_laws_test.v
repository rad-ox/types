module context

import time

const context_law_seed = u64(0x5EED_C0DE_2026_004B)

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

struct LawClock {
mut:
	now u64
}

fn law_clock_now(p voidptr) u64 {
	if p == unsafe { nil } {
		return 0
	}
	c := unsafe { &LawClock(p) }
	return c.now
}

struct LawCounter {
mut:
	count int
}

fn law_cb(_ int, ud voidptr) {
	if ud == unsafe { nil } {
		return
	}
	mut c := unsafe { &LawCounter(ud) }
	c.count++
}

fn test_law_deadline_monotonic_clamping_seeded() {
	mut rng := LawRng{
		state: context_law_seed
	}
	opts := ContextOptions{
		max_callbacks: 2
		max_children:  2
	}

	for trial in 0 .. 40 {
		mut clk := &LawClock{
			now: rng.next_u64() % 1000
		}
		src := new_monotonic_source(law_clock_now, voidptr(clk), u64(trial + 1)) or {
			unsafe { err.free() }
			unsafe { free(clk) }
			assert false
			return
		}
		mut root := background_with_clock(src) or {
			unsafe { err.free() }
			unsafe { free(clk) }
			assert false
			return
		}

		depth := 1 + rng.next_int(12)
		mut ctxs := []Context{cap: depth}
		mut cancels := []Cancel{cap: depth}
		mut oracle_has_dl := []bool{len: depth, cap: depth}
		mut oracle_dl := []u64{len: depth, cap: depth}
		mut cur_has_dl := false
		mut cur_dl := u64(0)

		for d in 0 .. depth {
			want_dl := rng.next_int(3) != 0
			if want_dl {
				req_dl := clk.now + 10 + (rng.next_u64() % 5000)
				if !cur_has_dl || req_dl < cur_dl {
					cur_has_dl = true
					cur_dl = req_dl
				}
				c, can := if d == 0 {
					with_deadline(mut root, req_dl, opts) or {
						unsafe { err.free() }
						assert false
						return
					}
				} else {
					with_deadline(mut ctxs[d - 1], req_dl, opts) or {
						unsafe { err.free() }
						assert false
						return
					}
				}
				ctxs << c
				cancels << can
			} else {
				c, can := if d == 0 {
					with_cancel(mut root, opts) or {
						unsafe { err.free() }
						assert false
						return
					}
				} else {
					with_cancel(mut ctxs[d - 1], opts) or {
						unsafe { err.free() }
						assert false
						return
					}
				}
				ctxs << c
				cancels << can
			}
			oracle_has_dl[d] = cur_has_dl
			oracle_dl[d] = cur_dl

			got_dl := ctxs[d].deadline_ns()
			if cur_has_dl {
				assert got_dl or { u64(0) } == cur_dl, 'seed=${context_law_seed} trial=${trial} depth=${d}'
				rem := ctxs[d].remaining() or {
					assert false
					return
				}
				expected_rem := if cur_dl > clk.now { cur_dl - clk.now } else { u64(0) }
				assert rem == time.Duration(expected_rem)
			} else {
				assert got_dl == none
				assert ctxs[d].remaining() == none
			}
		}

		if cur_has_dl {
			clk.now = cur_dl
			for d in 0 .. depth {
				if oracle_has_dl[d] && clk.now >= oracle_dl[d] {
					assert ctxs[d].is_done()
					assert ctxs[d].cause_code() == err_deadline_exceeded
					assert ctxs[d].remaining() or { time.Duration(-1) } == time.Duration(0)
				} else {
					assert !ctxs[d].is_done()
				}
			}
		}

		for i := depth - 1; i >= 0; i-- {
			cancels[i].close()
			ctxs[i].destroy()
		}
		if oracle_has_dl.cap > 0 {
			unsafe { oracle_has_dl.free() }
		}
		if oracle_dl.cap > 0 {
			unsafe { oracle_dl.free() }
		}
		if cancels.cap > 0 {
			unsafe { cancels.free() }
		}
		if ctxs.cap > 0 {
			unsafe { ctxs.free() }
		}
		root.destroy()
		unsafe { free(clk) }
	}
}

fn test_law_cancel_propagation_and_idempotence_seeded() {
	mut rng := LawRng{
		state: context_law_seed ^ u64(0xA5A5_5A5A_1234_5678)
	}
	opts := ContextOptions{
		max_callbacks: 2
		max_children:  2
	}

	for _ in 0 .. 30 {
		mut bg := background()
		depth := 2 + rng.next_int(14)
		mut ctxs := []Context{cap: depth}
		mut cancels := []Cancel{cap: depth}
		mut regs := []CancellationRegistration{cap: depth}
		mut counters := []LawCounter{len: depth, cap: depth}
		mut unregistered := []bool{len: depth, cap: depth}

		for d in 0 .. depth {
			c, can := if d == 0 {
				with_cancel(mut bg, opts) or {
					unsafe { err.free() }
					assert false
					return
				}
			} else {
				with_cancel(mut ctxs[d - 1], opts) or {
					unsafe { err.free() }
					assert false
					return
				}
			}
			ctxs << c
			cancels << can
		}

		for d in 0 .. depth {
			mut r := ctxs[d].on_cancel(law_cb, unsafe { voidptr(&counters[d]) }) or {
				unsafe { err.free() }
				assert false
				return
			}
			if rng.next_int(3) == 0 {
				r.close()
				unregistered[d] = true
			}
			regs << r
		}

		cancel_idx := rng.next_int(depth)
		repeats := 1 + rng.next_int(4)
		for _ in 0 .. repeats {
			cancels[cancel_idx].cancel()
		}

		for d in 0 .. depth {
			if d >= cancel_idx {
				assert ctxs[d].is_done()
				assert ctxs[d].cause_code() == err_canceled
				expected := if unregistered[d] { 0 } else { 1 }
				assert counters[d].count == expected
			} else {
				assert !ctxs[d].is_done()
				assert counters[d].count == 0
			}
		}

		for i := depth - 1; i >= 0; i-- {
			regs[i].close()
			cancels[i].close()
			ctxs[i].destroy()
		}
		if regs.cap > 0 {
			unsafe { regs.free() }
		}
		if cancels.cap > 0 {
			unsafe { cancels.free() }
		}
		if ctxs.cap > 0 {
			unsafe { ctxs.free() }
		}
		if counters.cap > 0 {
			unsafe { counters.free() }
		}
		if unregistered.cap > 0 {
			unsafe { unregistered.free() }
		}
	}
}
