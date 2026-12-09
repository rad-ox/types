module main

import drift_v
import time
import base.clock
import base.context as bctx
import base.errors
import x.json2

fn inc_cancel_count(_ int, data voidptr) {
	if data != unsafe { nil } {
		unsafe {
			*(&int(data)) += 1
		}
	}
}

struct ReentrantRegData {
mut:
	calls int
	reg   &bctx.CancellationRegistration = unsafe { nil }
}

fn reentrant_close_cb(_ int, data voidptr) {
	if data != unsafe { nil } {
		mut rd := unsafe { &ReentrantRegData(data) }
		rd.calls++
		if rd.reg != unsafe { nil } {
			rd.reg.close()
		}
	}
}

fn observe_case(mut ctx drift_v.DriftContext, case_id string, obs_map map[string]json2.Any) ! {
	obs := json2.Any(obs_map).json_str()
	ctx.check_projection(case_id, obs)!
	if !ctx.in_mutation {
		payload := json2.decode[json2.Any](obs)!
		ctx.record_observation_with_writes(case_id, payload, []string{})
	}
}

fn run_context_case(mut ctx drift_v.DriftContext, case_id string) ! {
	op := ctx.when_str(case_id, 'operation')!
	match op {
		'context_zero' {
			z := bctx.Context{}
			is_done := z.is_done()
			mut ok := true
			mut err_code := ''
			z.check() or {
				ok = false
				err_code = '${errors.code_of(err)}'
				errors.destroy_error(err)
			}
			observe_case(mut ctx, case_id, {
				'ok':          json2.Any(ok)
				'error_code':  json2.Any(err_code)
				'bool_output': json2.Any(is_done)
			})!
		}
		'deadline_clamp' {
			parent_dl := u64(ctx.when_int(case_id, 'int_arg')!)
			child_dl := u64(ctx.when_int(case_id, 'int_input')!)
			wall := clock.new_timestamp(1700000000, 0, 0, .utc_z, 0, .manual)!
			mut mc := clock.new_manual_clock(wall, 0)!
			defer {
				mc.destroy()
			}
			src := mc.monotonic_source()!
			mut root := bctx.background_with_clock(src)!
			opts := bctx.ContextOptions{
				max_callbacks: 4
				max_children:  4
			}
			mut parent, mut p_cancel := bctx.with_deadline(mut root, parent_dl, opts)!
			defer {
				p_cancel.close()
				parent.destroy()
			}
			mut child, mut c_cancel := bctx.with_deadline(mut parent, child_dl, opts)!
			defer {
				c_cancel.close()
				child.destroy()
			}
			eff_dl := child.deadline_ns() or { u64(0) }
			observe_case(mut ctx, case_id, {
				'ok':         json2.Any(true)
				'error_code': json2.Any('')
				'int_output': json2.Any(i64(eff_dl))
			})!
		}
		'with_timeout' {
			timeout_ns := ctx.when_int(case_id, 'int_input')!
			mut root := bctx.background()
			opts := bctx.ContextOptions{
				max_callbacks: 4
				max_children:  4
			}
			mut ok := true
			mut err_code := ''
			mut child, mut cancel := bctx.with_timeout(mut root, time.Duration(timeout_ns),
				opts) or {
				ok = false
				err_code = '${errors.code_of(err)}'
				errors.destroy_error(err)
				bctx.Context{}, bctx.Cancel{}
			}
			cancel.close()
			child.destroy()
			observe_case(mut ctx, case_id, {
				'ok':         json2.Any(ok)
				'error_code': json2.Any(err_code)
			})!
		}
		'with_cancel_invalid_options' {
			limit := int(ctx.when_int(case_id, 'int_limit')!)
			mut root := bctx.background()
			opts := bctx.ContextOptions{
				max_callbacks: limit
				max_children:  limit
			}
			mut ok := true
			mut err_code := ''
			mut child, mut cancel := bctx.with_cancel(mut root, opts) or {
				ok = false
				err_code = '${errors.code_of(err)}'
				errors.destroy_error(err)
				bctx.Context{}, bctx.Cancel{}
			}
			cancel.close()
			child.destroy()
			observe_case(mut ctx, case_id, {
				'ok':         json2.Any(ok)
				'error_code': json2.Any(err_code)
			})!
		}
		'advance_past_deadline' {
			dl_ns := ctx.when_int(case_id, 'int_arg')!
			adv_ns := ctx.when_int(case_id, 'int_input')!
			wall := clock.new_timestamp(1700000000, 0, 0, .utc_z, 0, .manual)!
			mut mc := clock.new_manual_clock(wall, 0)!
			defer {
				mc.destroy()
			}
			src := mc.monotonic_source()!
			mut root := bctx.background_with_clock(src)!
			opts := bctx.ContextOptions{
				max_callbacks: 4
				max_children:  4
			}
			mut child, mut cancel := bctx.with_timeout(mut root, time.Duration(dl_ns), opts)!
			defer {
				cancel.close()
				child.destroy()
			}
			mc.advance(time.Duration(adv_ns))!
			rem := child.remaining() or { time.Duration(-1) }
			cause := child.cause_code()
			observe_case(mut ctx, case_id, {
				'ok':            json2.Any(true)
				'error_code':    json2.Any('')
				'int_output':    json2.Any(i64(rem))
				'int_secondary': json2.Any(cause)
			})!
		}
		'cancel_parent_n_times' {
			n := int(ctx.when_int(case_id, 'int_input')!)
			mut root := bctx.background()
			opts := bctx.ContextOptions{
				max_callbacks: 4
				max_children:  4
			}
			mut parent, mut p_cancel := bctx.with_cancel(mut root, opts)!
			defer {
				p_cancel.close()
				parent.destroy()
			}
			mut child, mut c_cancel := bctx.with_cancel(mut parent, opts)!
			defer {
				c_cancel.close()
				child.destroy()
			}
			mut count := 0
			mut reg := child.on_cancel(inc_cancel_count, voidptr(&count))!
			defer {
				reg.close()
			}
			for _ in 0 .. n {
				p_cancel.cancel()
			}
			observe_case(mut ctx, case_id, {
				'ok':            json2.Any(true)
				'error_code':    json2.Any('')
				'bool_output':   json2.Any(child.is_done())
				'int_output':    json2.Any(child.cause_code())
				'int_secondary': json2.Any(count)
			})!
		}
		'unregister_before_cancel' {
			n := int(ctx.when_int(case_id, 'int_input')!)
			mut root := bctx.background()
			opts := bctx.ContextOptions{
				max_callbacks: 4
				max_children:  4
			}
			mut child, mut cancel := bctx.with_cancel(mut root, opts)!
			defer {
				cancel.close()
				child.destroy()
			}
			mut count := 0
			mut reg := child.on_cancel(inc_cancel_count, voidptr(&count))!
			reg.close()
			for _ in 0 .. n {
				cancel.cancel()
			}
			observe_case(mut ctx, case_id, {
				'ok':         json2.Any(true)
				'error_code': json2.Any('')
				'int_output': json2.Any(count)
			})!
		}
		'reentrant_close_inside_callback' {
			mut root := bctx.background()
			opts := bctx.ContextOptions{
				max_callbacks: 4
				max_children:  4
			}
			mut child, mut cancel := bctx.with_cancel(mut root, opts)!
			defer {
				cancel.close()
				child.destroy()
			}
			mut rd := ReentrantRegData{}
			mut reg := child.on_cancel(reentrant_close_cb, voidptr(&rd))!
			defer {
				reg.close()
			}
			rd.reg = &reg
			cancel.cancel()
			observe_case(mut ctx, case_id, {
				'ok':          json2.Any(true)
				'error_code':  json2.Any('')
				'int_output':  json2.Any(rd.calls)
				'bool_output': json2.Any(reg.is_active())
			})!
		}
		'with_timeout_bounded' {
			parent_dl := u64(ctx.when_int(case_id, 'int_arg')!)
			child_timeout := ctx.when_int(case_id, 'int_input')!
			lim := int(ctx.when_int(case_id, 'int_limit')!)
			wall := clock.new_timestamp(1700000000, 0, 0, .utc_z, 0, .manual)!
			mut mc := clock.new_manual_clock(wall, u64(0))!
			defer {
				mc.destroy()
			}
			src := mc.monotonic_source()!
			mut root := bctx.background_with_clock(src)!
			defer {
				root.destroy()
			}
			mut parent, mut p_cancel := bctx.with_deadline_bounded(mut root, parent_dl,
				lim, lim)!
			defer {
				p_cancel.close()
				parent.destroy()
			}
			mut child, mut c_cancel := bctx.with_timeout_bounded(mut parent, time.Duration(child_timeout),
				lim, lim)!
			defer {
				c_cancel.close()
				child.destroy()
			}
			eff := child.deadline_ns() or { u64(0) }
			observe_case(mut ctx, case_id, {
				'ok':         json2.Any(true)
				'error_code': json2.Any('')
				'int_output': json2.Any(i64(eff))
			})!
		}
		'with_cancel_bounded' {
			lim := int(ctx.when_int(case_id, 'int_limit')!)
			mut root := bctx.background()
			mut ok := true
			mut err_code := ''
			mut child, mut cancel := bctx.with_cancel_bounded(mut root, lim, lim) or {
				ok = false
				err_code = '${errors.code_of(err)}'
				errors.destroy_error(err)
				bctx.Context{}, bctx.Cancel{}
			}
			cancel.close()
			child.destroy()
			observe_case(mut ctx, case_id, {
				'ok':         json2.Any(ok)
				'error_code': json2.Any(err_code)
			})!
		}
		else {
			return error('unsupported operation: ${op}')
		}
	}
}

fn test_base_context_contract() {
	cases := [
		'zero-context-fails-closed',
		'child-cannot-extend-parent-deadline',
		'negative-timeout-rejected',
		'invalid-options-rejected',
		'remaining-never-negative-after-expiry',
		'cancel-propagates-and-is-idempotent',
		'registration-close-prevents-callback',
		'registration-reentrant-close-does-not-deadlock',
		'with-timeout-bounded-clamps-to-parent',
		'with-cancel-bounded-rejects-non-positive-bounds',
	]
	drift_v.run_drift_case(drift_v.RunOptions{
		contract: 'base-context'
		test:     'tools.drift.tests.base_context_drift_test#test_base_context_contract'
		cases:    cases
	}, fn (mut ctx drift_v.DriftContext) ! {
		for case_id in ctx.cases {
			run_context_case(mut ctx, case_id)!
		}
	}) or {
		panic(err.msg())
	}
}
