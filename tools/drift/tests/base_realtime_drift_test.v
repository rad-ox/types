module main

import drift_v
import time
import base.clock
import base.errors
import base.realtime
import base.resources
import x.json2

struct StatefulMeasureData {
mut:
	mc  &clock.ManualClock = unsafe { nil }
	sum int
}

fn stateful_workload(iter int, user_data voidptr) ! {
	mut st := unsafe { &StatefulMeasureData(user_data) }
	st.sum += iter + 1
	st.mc.advance(time.Duration(10))!
}

fn observe_case(mut ctx drift_v.DriftContext, case_id string, obs_map map[string]json2.Any) ! {
	obs := json2.Any(obs_map).json_str()
	ctx.check_projection(case_id, obs)!
	if !ctx.in_mutation {
		payload := json2.decode[json2.Any](obs)!
		ctx.record_observation_with_writes(case_id, payload, []string{})
	}
}

fn run_realtime_case(mut ctx drift_v.DriftContext, case_id string) ! {
	op := ctx.when_str(case_id, 'operation')!
	match op {
		'new_profile_empty' {
			target := ctx.when_str(case_id, 'input')!
			mut ok := true
			mut err_code := ''
			mut prof := realtime.new_profile(target, 'linux', .gc_none, .best_effort) or {
				ok = false
				err_code = '${errors.code_of(err)}'
				errors.destroy_error(err)
				realtime.ExecutionProfile{}
			}
			prof.destroy()
			observe_case(mut ctx, case_id, {
				'ok':         json2.Any(ok)
				'error_code': json2.Any(err_code)
			})!
		}
		'deadline_eval' {
			start_ns := u64(ctx.when_int(case_id, 'int_arg')!)
			budget_ns := ctx.when_int(case_id, 'int_limit')!
			now_ns := u64(ctx.when_int(case_id, 'int_input')!)
			wall := clock.new_timestamp(1700000000, 0, 0, .utc_z, 0, .manual)!
			mut mc := clock.new_manual_clock(wall, start_ns)!
			defer {
				mc.destroy()
			}
			start_inst := mc.monotonic_now()!
			dl := realtime.new_deadline(.monotonic_manual, start_inst, time.Duration(budget_ns))!
			if now_ns > start_ns {
				mc.advance(time.Duration(now_ns - start_ns))!
			}
			now_inst := mc.monotonic_now()!
			missed := dl.is_missed(now_inst)!
			overrun := dl.overrun_ns(now_inst)!
			slack := dl.slack_ns(now_inst)!
			observe_case(mut ctx, case_id, {
				'ok':            json2.Any(true)
				'error_code':    json2.Any('')
				'bool_output':   json2.Any(missed)
				'int_output':    json2.Any(i64(overrun))
				'int_secondary': json2.Any(slack)
			})!
		}
		'summarize' {
			raw_samples := ctx.when_any(case_id, 'samples')!
			arr := raw_samples.as_array()
			mut samples := []u64{cap: arr.len}
			defer {
				if samples.cap > 0 {
					unsafe { samples.free() }
				}
			}
			for item in arr {
				samples << u64(item.i64())
			}
			budget := u64(ctx.when_int(case_id, 'int_limit')!)
			mut prof := realtime.new_profile('x86_64', 'linux', .gc_none, .soft_deadline)!
			defer {
				prof.destroy()
			}
			mut ok := true
			mut err_code := ''
			mut rep := realtime.summarize_samples(prof, .monotonic_manual, budget, samples) or {
				ok = false
				err_code = '${errors.code_of(err)}'
				errors.destroy_error(err)
				realtime.TimingReport{}
			}
			defer {
				rep.destroy()
			}
			if !ok {
				observe_case(mut ctx, case_id, {
					'ok':         json2.Any(ok)
					'error_code': json2.Any(err_code)
				})!
			} else {
				items := [
					json2.Any(i64(rep.min_ns())),
					json2.Any(i64(rep.p50_ns())),
					json2.Any(i64(rep.p95_ns())),
					json2.Any(i64(rep.p99_ns())),
					json2.Any(i64(rep.max_ns())),
				]
				mono_ok := rep.min_ns() <= rep.p50_ns() && rep.p50_ns() <= rep.p95_ns()
					&& rep.p95_ns() <= rep.p99_ns() && rep.p99_ns() <= rep.max_ns()
				observe_case(mut ctx, case_id, {
					'ok':             json2.Any(true)
					'error_code':     json2.Any('')
					'bool_output':    json2.Any(rep.is_wcet_certified())
					'bool_secondary': json2.Any(mono_ok)
					'int_output':     json2.Any(i64(rep.jitter_ns()))
					'int_secondary':  json2.Any(rep.miss_count())
					'int_tertiary':   json2.Any(rep.sample_count())
					'items':          json2.Any(items)
				})!
			}
		}
		'measure_with_budget_and_data' {
			iters := int(ctx.when_int(case_id, 'int_limit')!)
			budget_ns := ctx.when_int(case_id, 'int_input')!
			wall := clock.new_timestamp(1700000000, 0, 0, .utc_z, 0, .manual)!
			mut mc := clock.new_manual_clock(wall, u64(1000))!
			defer {
				mc.destroy()
			}
			src := mc.monotonic_source()!
			mut prof := realtime.new_profile('x86_64', 'linux', .gc_none, .soft_deadline)!
			defer {
				prof.destroy()
			}
			per_sample := u64(sizeof(realtime.TimingSample)) + u64(sizeof(u64))
			cap_bytes := u64(iters) * per_sample
			mut b := resources.new_budget(resources.BudgetOptions{
				limits:            resources.Limits{
					soft: resources.finite_limit(cap_bytes)
					hard: resources.finite_limit(cap_bytes)
				}
				max_active_leases: 2
			})!
			defer {
				b.destroy()
			}
			mut st := StatefulMeasureData{
				mc: &mc
			}
			mut rep := realtime.measure_with_budget_and_data(realtime.MeasureOptions{
				iterations:        iters
				warmup_iterations: 0
				deadline_budget:   time.Duration(budget_ns)
				profile:           prof
			}, src, mut b, voidptr(&st), stateful_workload)!
			sample_cnt := rep.sample_count()
			wcet := rep.is_wcet_certified()
			rep.destroy()
			used_after := i64(b.used())
			observe_case(mut ctx, case_id, {
				'ok':            json2.Any(true)
				'error_code':    json2.Any('')
				'int_output':    json2.Any(sample_cnt)
				'int_secondary': json2.Any(st.sum)
				'int_tertiary':  json2.Any(used_after)
				'bool_output':   json2.Any(wcet)
			})!
		}
		'measure_with_data_nil' {
			iters := int(ctx.when_int(case_id, 'int_limit')!)
			mut prof := realtime.new_profile('x86_64', 'linux', .gc_none, .soft_deadline)!
			defer {
				prof.destroy()
			}
			sys_src := clock.new_monotonic_clock().monotonic_source()
			mut ok := true
			mut err_code := ''
			mut rep := realtime.measure_with_data(realtime.MeasureOptions{
				iterations:        iters
				warmup_iterations: 0
				deadline_budget:   time.Duration(1000)
				profile:           prof
			}, sys_src, unsafe { nil }, unsafe { nil }) or {
				ok = false
				err_code = '${errors.code_of(err)}'
				errors.destroy_error(err)
				realtime.TimingReport{}
			}
			rep.destroy()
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

fn test_base_realtime_contract() {
	cases := [
		'unset-profile-fails-closed',
		'deadline-overrun-and-slack',
		'deadline-exact-budget-is-not-missed',
		'summarize-samples-all-ranks-jitter-misses-and-non-wcet',
		'empty-samples-rejected',
		'measure-with-budget-and-data-passes-state-and-releases-lease',
		'measure-with-data-rejects-nil-workload',
	]
	drift_v.run_drift_case(drift_v.RunOptions{
		contract: 'base-realtime'
		test:     'tools.drift.tests.base_realtime_drift_test#test_base_realtime_contract'
		cases:    cases
	}, fn (mut ctx drift_v.DriftContext) ! {
		for case_id in ctx.cases {
			run_realtime_case(mut ctx, case_id)!
		}
	}) or {
		panic(err.msg())
	}
}
