module main

import drift_v
import types.errors
import types.resources
import x.json2

fn decode_u64_samples(any_val json2.Any) ![]u64 {
	arr := any_val as []json2.Any
	mut out := []u64{cap: arr.len}
	for item in arr {
		match item {
			i64 { out << u64(item) }
			int { out << u64(item) }
			f64 { out << u64(item) }
			else { return error('sample item is not an integer') }
		}
	}
	return out
}

fn run_resources_case(mut ctx drift_v.DriftContext, case_id string) ! {
	op := ctx.when_str(case_id, 'operation')!
	mut ok := true
	mut err_code := ''
	mut int_out := i64(0)
	mut int_sec := i64(0)
	mut int_ter := i64(0)
	mut bool_out := false

	match op {
		'validate_unset_limit' {
			lim := resources.Limit{}
			lim.validate() or {
				ok = false
				err_code = '${errors.code_of(err)}'
				errors.destroy_error(err)
			}
		}
		'validate_limits' {
			soft_v := u64(ctx.when_int(case_id, 'int_input')!)
			hard_v := u64(ctx.when_int(case_id, 'int_limit')!)
			lims := resources.Limits{
				soft: resources.finite_limit(soft_v)
				hard: resources.finite_limit(hard_v)
			}
			lims.validate() or {
				ok = false
				err_code = '${errors.code_of(err)}'
				errors.destroy_error(err)
			}
		}
		'quota_sequence' {
			lim_v := u64(ctx.when_int(case_id, 'int_limit')!)
			samples_any := ctx.when_any(case_id, 'samples')!
			samples := decode_u64_samples(samples_any)!
			defer {
				unsafe { samples.free() }
			}
			mut q := resources.new_quota(resources.finite_limit(lim_v))!
			for amt in samples {
				bool_out = q.try_acquire(amt) or {
					ok = false
					err_code = '${errors.code_of(err)}'
					errors.destroy_error(err)
					break
				}
			}
			int_out = i64(q.used())
			int_sec = i64(q.remaining() or { u64(0) })
		}
		'child_acquire' {
			parent_req := u64(ctx.when_int(case_id, 'int_input')!)
			child_req := u64(ctx.when_int(case_id, 'int_arg')!)
			lim_v := u64(ctx.when_int(case_id, 'int_limit')!)
			opts := resources.BudgetOptions{
				limits:            resources.Limits{
					soft: resources.finite_limit(lim_v)
					hard: resources.finite_limit(lim_v)
				}
				max_active_leases: 4
			}
			mut parent := resources.new_budget(opts)!
			mut child := resources.new_child_budget(mut parent, opts)!
			mut p_lease := parent.acquire(parent_req)!
			if mut c_lease := child.acquire(child_req) {
				c_lease.close()
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				errors.destroy_error(err)
			}
			p_lease.close()
			int_out = i64(parent.used())
			int_sec = i64(child.used())
			int_ter = i64(child.active_leases())
			child.destroy()
			parent.destroy()
		}
		'double_close_lease' {
			req := u64(ctx.when_int(case_id, 'int_input')!)
			lim_v := u64(ctx.when_int(case_id, 'int_limit')!)
			opts := resources.BudgetOptions{
				limits:            resources.Limits{
					soft: resources.finite_limit(lim_v)
					hard: resources.finite_limit(lim_v)
				}
				max_active_leases: 4
			}
			mut b := resources.new_budget(opts)!
			mut l := b.acquire(req)!
			l.close()
			l.close()
			int_out = i64(b.used())
			int_sec = i64(b.active_leases())
			bool_out = l.is_active()
			b.destroy()
		}
		'acquire_after_budget_close' {
			req := u64(ctx.when_int(case_id, 'int_input')!)
			lim_v := u64(ctx.when_int(case_id, 'int_limit')!)
			opts := resources.BudgetOptions{
				limits:            resources.Limits{
					soft: resources.finite_limit(lim_v)
					hard: resources.finite_limit(lim_v)
				}
				max_active_leases: 4
			}
			mut b := resources.new_budget(opts)!
			b.close()
			if mut l := b.acquire(req) {
				l.close()
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				errors.destroy_error(err)
			}
			b.destroy()
		}
		'release_after_budget_close' {
			req := u64(ctx.when_int(case_id, 'int_input')!)
			lim_v := u64(ctx.when_int(case_id, 'int_limit')!)
			opts := resources.BudgetOptions{
				limits:            resources.Limits{
					soft: resources.finite_limit(lim_v)
					hard: resources.finite_limit(lim_v)
				}
				max_active_leases: 4
			}
			mut b := resources.new_budget(opts)!
			mut l := b.acquire(req)!
			b.close()
			l.close()
			int_out = i64(b.used())
			int_sec = i64(b.active_leases())
			b.destroy()
		}
		else {
			return error('unsupported operation: ${op}')
		}
	}

	mut obs_map := map[string]json2.Any{}
	obs_map['ok'] = json2.Any(ok)
	obs_map['error_code'] = json2.Any(err_code)
	obs_map['int_output'] = json2.Any(int_out)
	obs_map['int_secondary'] = json2.Any(int_sec)
	obs_map['int_tertiary'] = json2.Any(int_ter)
	obs_map['bool_output'] = json2.Any(bool_out)
	obs := json2.Any(obs_map).json_str()
	defer {
		unsafe {
			obs.free()
			err_code.free()
		}
	}
	ctx.check_projection(case_id, obs)!
	if !ctx.in_mutation {
		payload := json2.decode[json2.Any](obs)!
		ctx.record_observation_with_writes(case_id, payload, []string{})
	}
}

fn test_types_resources_contract() ! {
	cases := [
		'unset-limit-fails-closed',
		'soft-exceeding-hard-rejected',
		'quota-conservation-and-no-oversubscription',
		'budget-hierarchical-rollback-on-parent-limit',
		'lease-close-idempotent-same-owner',
		'acquire-rejected-after-budget-close',
		'lease-close-after-budget-close-returns-quota',
	]
	outcome := drift_v.run_drift_case(drift_v.RunOptions{
		contract: 'types-resources'
		test:     'drift_tests.types_resources_drift_test#test_types_resources_contract'
		cases:    cases
	}, fn (mut ctx drift_v.DriftContext) ! {
		for cid in ctx.cases {
			run_resources_case(mut ctx, cid)!
		}
	})!
	assert outcome == 'passed'
}
