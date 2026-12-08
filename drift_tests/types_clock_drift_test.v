module main

import drift_v
import time
import types.clock
import types.context as tctx
import types.errors
import x.json2

fn observe_case(mut ctx drift_v.DriftContext, case_id string, obs_map map[string]json2.Any) ! {
	obs := json2.Any(obs_map).json_str()
	ctx.check_projection(case_id, obs)!
	if !ctx.in_mutation {
		payload := json2.decode[json2.Any](obs)!
		ctx.record_observation_with_writes(case_id, payload, []string{})
	}
}

fn parse_time_source(s string) !clock.TimeSource {
	return match s {
		'unset' { clock.TimeSource.unset }
		'system_utc' { clock.TimeSource.system_utc }
		'system_local' { clock.TimeSource.system_local }
		'manual' { clock.TimeSource.manual }
		else { error('unknown TimeSource: ${s}') }
	}
}

fn run_clock_case(mut ctx drift_v.DriftContext, case_id string) ! {
	op := ctx.when_str(case_id, 'operation')!
	match op {
		'manual_advance' {
			init_mono := u64(ctx.when_int(case_id, 'int_arg')!)
			delta := ctx.when_int(case_id, 'int_input')!
			wall := clock.new_timestamp(1700000000, 0, 0, .utc_z, 0, .manual)!
			mut mc := clock.new_manual_clock(wall, init_mono)!
			defer {
				mc.destroy()
			}
			mut ok := true
			mut err_code := ''
			mc.advance(time.Duration(delta)) or {
				ok = false
				err_code = '${errors.code_of(err)}'
				errors.destroy_error(err)
			}
			cur_mono := mc.monotonic_now_ns()
			cur_wall := mc.now()!
			observe_case(mut ctx, case_id, {
				'ok':            json2.Any(ok)
				'error_code':    json2.Any(err_code)
				'int_output':    json2.Any(i64(cur_mono))
				'int_secondary': json2.Any(cur_wall.unix_seconds())
			})!
		}
		'wall_jump_backwards' {
			init_mono := u64(ctx.when_int(case_id, 'int_arg')!)
			adv := ctx.when_int(case_id, 'int_input')!
			wall0 := clock.new_timestamp(1700000000, 0, 0, .utc_z, 0, .manual)!
			mut mc := clock.new_manual_clock(wall0, init_mono)!
			defer {
				mc.destroy()
			}
			start := mc.monotonic_now()!
			mc.advance(time.Duration(adv))!
			jumped := clock.new_timestamp(1600000000, 0, 0, .utc_z, 0, .manual)!
			mc.set_wall(jumped)!
			cur_mono := mc.monotonic_now_ns()
			elapsed := mc.elapsed(start)!
			cur_wall := mc.now()!
			observe_case(mut ctx, case_id, {
				'ok':            json2.Any(true)
				'error_code':    json2.Any('')
				'int_output':    json2.Any(i64(cur_mono))
				'int_secondary': json2.Any(i64(elapsed))
				'int_tertiary':  json2.Any(cur_wall.unix_seconds())
			})!
		}
		'rfc3339_roundtrip' {
			input := ctx.when_str(case_id, 'input')!
			ts := clock.parse(input)!
			formatted := ts.format_rfc3339()!
			defer {
				if formatted.len > 0 {
					unsafe { formatted.free() }
				}
			}
			formatted_utc := ts.format_rfc3339_utc()!
			defer {
				if formatted_utc.len > 0 {
					unsafe { formatted_utc.free() }
				}
			}
			vt := ts.to_v_time()!
			eq_epoch := vt.unix() == ts.unix_seconds() && vt.nanosecond == ts.nanoseconds()
			observe_case(mut ctx, case_id, {
				'ok':             json2.Any(true)
				'error_code':     json2.Any('')
				'text_output':    json2.Any(formatted)
				'text_secondary': json2.Any(formatted_utc)
				'int_output':     json2.Any(ts.offset_minutes())
				'int_secondary':  json2.Any(int(ts.frac_digits()))
				'bool_output':    json2.Any(eq_epoch)
			})!
		}
		'rfc3339_parse' {
			input := ctx.when_str(case_id, 'input')!
			mut ok := true
			mut err_code := ''
			_ = clock.parse(input) or {
				ok = false
				err_code = '${errors.code_of(err)}'
				errors.destroy_error(err)
				clock.Timestamp{}
			}
			observe_case(mut ctx, case_id, {
				'ok':         json2.Any(ok)
				'error_code': json2.Any(err_code)
			})!
		}
		'new_system_clock' {
			src_str := ctx.when_str(case_id, 'input')!
			src := parse_time_source(src_str)!
			mut ok := true
			mut err_code := ''
			_ = clock.new_system_clock(src) or {
				ok = false
				err_code = '${errors.code_of(err)}'
				errors.destroy_error(err)
				clock.SystemClock{}
			}
			observe_case(mut ctx, case_id, {
				'ok':         json2.Any(ok)
				'error_code': json2.Any(err_code)
			})!
		}
		'sleep_canceled_context' {
			dur_ms := ctx.when_int(case_id, 'int_input')!
			mut root := tctx.background()
			opts := tctx.ContextOptions{
				max_callbacks: 2
				max_children:  2
			}
			mut cctx, mut cancel := tctx.with_cancel(mut root, opts)!
			defer {
				cancel.close()
				cctx.destroy()
			}
			cancel.cancel()
			mut ok := true
			mut err_code := ''
			clock.sleep(&cctx, dur_ms * time.millisecond, 5 * time.millisecond) or {
				ok = false
				err_code = '${errors.code_of(err)}'
				errors.destroy_error(err)
			}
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

fn test_types_clock_contract() {
	cases := [
		'manual-clock-rejects-negative-advance-atomically',
		'manual-clock-wall-jump-preserves-monotonic-independently',
		'rfc3339-preserves-positive-offset-and-frac-digits',
		'rfc3339-preserves-unknown-local-minus-zero-offset',
		'rfc3339-rejects-non-leap-feb-29',
		'system-clock-rejects-unset-source',
		'sleep-propagates-context-canceled-code',
	]
	drift_v.run_drift_case(drift_v.RunOptions{
		contract: 'types-clock'
		test:     'drift_tests.types_clock_drift_test#test_types_clock_contract'
		cases:    cases
	}, fn (mut ctx drift_v.DriftContext) ! {
		for case_id in ctx.cases {
			run_clock_case(mut ctx, case_id)!
		}
	}) or {
		panic(err.msg())
	}
}
