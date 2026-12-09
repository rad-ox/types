module main

import drift_v
import base.errors
import base.validate
import x.json2

struct CrossOrderPair {
	min_val i64
	max_val i64
}

fn check_cross_order(p CrossOrderPair, mut vc validate.ValidationContext) ! {
	if p.min_val > p.max_val {
		vc.add_violation('range', validate.err_validation_failed, 'min exceeds max')!
	}
}

fn check_job_ctx(p CrossOrderPair, mut vc validate.ValidationContext) ! {
	vc.enter('job')!
	defer {
		vc.leave()
	}
	vc.step()!
	if p.min_val <= 0 {
		vc.add_violation('samples', validate.err_validation_failed, 'samples must be positive')!
	}
	vc.step()!
	if p.max_val <= 0 {
		vc.add_violation('bytes', validate.err_validation_failed, 'bytes must be positive')!
	}
}

fn decode_str_samples(any_val json2.Any) ![]string {
	arr := any_val as []json2.Any
	mut out := []string{cap: arr.len}
	for item in arr {
		match item {
			string { out << item.clone() }
			else { return error('sample item is not a string') }
		}
	}
	return out
}

fn run_validate_case(mut ctx drift_v.DriftContext, case_id string) ! {
	op := ctx.when_str(case_id, 'operation')!
	mut ok := true
	mut err_code := ''
	mut int_out := i64(0)
	mut bool_out := false
	mut text_out := ''
	mut items_out := []json2.Any{}

	match op {
		'new_report' {
			lim := int(ctx.when_int(case_id, 'int_limit')!)
			if mut rep := validate.new_report(lim) {
				int_out = i64(rep.cap())
				rep.destroy()
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				errors.destroy_error(err)
			}
		}
		'report_zero' {
			mut rep := validate.Report{}
			bool_out = rep.is_valid()
			rep.add('field', validate.err_validation_failed, 'invalid') or {
				ok = false
				err_code = '${errors.code_of(err)}'
				errors.destroy_error(err)
			}
		}
		'add_violations', 'add_violations_overflow' {
			lim := int(ctx.when_int(case_id, 'int_limit')!)
			samples_any := ctx.when_any(case_id, 'samples')!
			samples := decode_str_samples(samples_any)!
			defer {
				unsafe { samples.free() }
			}
			mut rep := validate.new_report(lim)!
			for path in samples {
				rep.add(path, validate.err_validation_failed, 'invalid') or {
					ok = false
					err_code = '${errors.code_of(err)}'
					errors.destroy_error(err)
					break
				}
			}
			int_out = i64(rep.len())
			bool_out = rep.is_truncated()
			items_out = []json2.Any{cap: rep.len()}
			for i in 0 .. rep.len() {
				if v := rep.at(i) {
					items_out << json2.Any(v.path.clone())
					if i == 0 {
						text_out = v.path.clone()
					}
				}
			}
			rep.destroy()
		}
		'context_steps' {
			lim := int(ctx.when_int(case_id, 'int_limit')!)
			steps := int(ctx.when_int(case_id, 'int_input')!)
			mut vc := validate.new_context(validate.ValidationLimits{
				max_violations: 4
				max_steps:      lim
				max_depth:      4
			})!
			for _ in 0 .. steps {
				vc.step() or {
					ok = false
					err_code = '${errors.code_of(err)}'
					errors.destroy_error(err)
					break
				}
			}
			int_out = i64(vc.steps_used())
			vc.destroy()
		}
		'context_enter' {
			lim := int(ctx.when_int(case_id, 'int_limit')!)
			samples_any := ctx.when_any(case_id, 'samples')!
			samples := decode_str_samples(samples_any)!
			defer {
				unsafe { samples.free() }
			}
			mut vc := validate.new_context(validate.ValidationLimits{
				max_violations: 4
				max_steps:      4
				max_depth:      lim
			})!
			for seg in samples {
				vc.enter(seg) or {
					ok = false
					err_code = '${errors.code_of(err)}'
					errors.destroy_error(err)
					break
				}
				unsafe { text_out.free() }
				text_out = seg.clone()
			}
			int_out = i64(vc.depth())
			vc.destroy()
		}
		'cross_field_order' {
			min_v := ctx.when_int(case_id, 'int_input')!
			max_v := ctx.when_int(case_id, 'int_arg')!
			pair := CrossOrderPair{
				min_val: min_v
				max_val: max_v
			}
			rules := [
				validate.CrossFieldRule[CrossOrderPair]{
					name:     'order'
					fields:   ['min_val', 'max_val']
					check_fn: check_cross_order
				},
			]
			mut rep := validate.check_cross_field[CrossOrderPair](pair, rules, validate.ValidationLimits{
				max_violations: 4
				max_steps:      4
				max_depth:      4
			})!
			bool_out = pair.min_val == min_v && pair.max_val == max_v
			int_out = i64(rep.len())
			if v := rep.at(0) {
				text_out = v.path.clone()
			}
			rep.destroy()
		}
		'run_with_context' {
			lim := int(ctx.when_int(case_id, 'int_limit')!)
			v1 := ctx.when_int(case_id, 'int_input')!
			v2 := ctx.when_int(case_id, 'int_arg')!
			pair := CrossOrderPair{
				min_val: v1
				max_val: v2
			}
			mut rep := validate.run_with_context[CrossOrderPair](pair, validate.ValidationLimits{
				max_violations: lim
				max_steps:      lim
				max_depth:      lim
			}, check_job_ctx)!
			int_out = i64(rep.len())
			bool_out = rep.is_valid()
			items_out = []json2.Any{cap: rep.len()}
			for i in 0 .. rep.len() {
				if v := rep.at(i) {
					items_out << json2.Any(v.path.clone())
				}
			}
			rep.destroy()
		}
		'run_with_context_nil' {
			lim := int(ctx.when_int(case_id, 'int_limit')!)
			pair := CrossOrderPair{
				min_val: 1
				max_val: 2
			}
			if mut rep := validate.run_with_context[CrossOrderPair](pair, validate.ValidationLimits{
				max_violations: lim
				max_steps:      lim
				max_depth:      lim
			}, unsafe { nil })
			{
				rep.destroy()
			} else {
				ok = false
				err_code = '${errors.code_of(err)}'
				errors.destroy_error(err)
			}
		}
		else {
			return error('unsupported operation: ${op}')
		}
	}

	mut obs_map := map[string]json2.Any{}
	obs_map['ok'] = json2.Any(ok)
	obs_map['error_code'] = json2.Any(err_code)
	obs_map['int_output'] = json2.Any(int_out)
	obs_map['bool_output'] = json2.Any(bool_out)
	obs_map['text_output'] = json2.Any(text_out)
	obs_map['items'] = json2.Any(items_out)
	obs := json2.Any(obs_map).json_str()
	defer {
		unsafe {
			obs.free()
			text_out.free()
			err_code.free()
		}
	}
	ctx.check_projection(case_id, obs)!
	if !ctx.in_mutation {
		payload := json2.decode[json2.Any](obs)!
		ctx.record_observation_with_writes(case_id, payload, []string{})
	}
}

fn test_base_validate_contract() ! {
	cases := [
		'report-rejects-zero-limit',
		'report-zero-value-fails-closed',
		'report-deterministic-order',
		'report-truncates-atomically-preserving-first',
		'context-enforces-step-budget',
		'context-enforces-depth-limit-and-rejects-dot',
		'cross-field-reports-violation-without-mutating-input',
		'run-with-context-collects-violations-without-mutating-input',
		'run-with-context-rejects-nil-check-fn',
	]
	outcome := drift_v.run_drift_case(drift_v.RunOptions{
		contract: 'base-validate'
		test:     'tools.drift.tests.base_validate_drift_test#test_base_validate_contract'
		cases:    cases
	}, fn (mut ctx drift_v.DriftContext) ! {
		for cid in ctx.cases {
			run_validate_case(mut ctx, cid)!
		}
	})!
	assert outcome == 'passed'
}
