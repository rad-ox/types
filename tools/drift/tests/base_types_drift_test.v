module main

import drift_v
import math
import strconv
import base.errors
import base.types
import x.json2

struct CoreTestTag {}

fn decode_i64_samples(any_val json2.Any) ![]i64 {
	arr := any_val as []json2.Any
	mut out := []i64{cap: arr.len}
	for item in arr {
		match item {
			i64 { out << item }
			int { out << i64(item) }
			f64 { out << i64(item) }
			else { return error('sample item is not an integer') }
		}
	}
	return out
}

fn run_core_case(mut ctx drift_v.DriftContext, case_id string) ! {
	op := ctx.when_str(case_id, 'operation')!
	mut ok := true
	mut err_code := ''
	mut int_out := i64(0)
	mut int_sec := i64(0)
	mut bool_out := false
	mut text_out := ''
	mut items_out := []json2.Any{}

	match op {
		'typed_id' {
			input := ctx.when_str(case_id, 'input')!
			if mut tid := types.id[CoreTestTag](input) {
				text_out = tid.value().clone()
				bool_out = tid.is_valid()
				tid.destroy()
			} else {
				ok = false
				err_code = '${err.code()}'
				errors.destroy_error(err)
			}
		}
		'positive' {
			int_input := ctx.when_int(case_id, 'int_input')!
			if p := types.positive(int_input) {
				int_out = p.value()
				bool_out = p.is_valid()
			} else {
				ok = false
				err_code = '${err.code()}'
				errors.destroy_error(err)
			}
		}
		'positive_add' {
			int_input := ctx.when_int(case_id, 'int_input')!
			int_arg := ctx.when_int(case_id, 'int_arg')!
			if a := types.positive(int_input) {
				if b := types.positive(int_arg) {
					if sum := a.checked_add(b) {
						int_out = sum.value()
					} else {
						ok = false
						err_code = '${err.code()}'
						errors.destroy_error(err)
					}
				} else {
					ok = false
					err_code = '${err.code()}'
					errors.destroy_error(err)
				}
			} else {
				ok = false
				err_code = '${err.code()}'
				errors.destroy_error(err)
			}
		}
		'positive_add_i64_str' {
			input := ctx.when_str(case_id, 'input')!
			int_arg := ctx.when_int(case_id, 'int_arg')!
			val := strconv.parse_int(input, 10, 64)!
			if a := types.positive(val) {
				if b := types.positive(int_arg) {
					if sum := a.checked_add(b) {
						int_out = sum.value()
					} else {
						ok = false
						err_code = '${err.code()}'
						errors.destroy_error(err)
					}
				} else {
					ok = false
					err_code = '${err.code()}'
					errors.destroy_error(err)
				}
			} else {
				ok = false
				err_code = '${err.code()}'
				errors.destroy_error(err)
			}
		}
		'non_empty_string' {
			input := ctx.when_str(case_id, 'input')!
			if mut s := types.non_empty_string(input) {
				int_out = i64(s.len_bytes())
				int_sec = i64(s.len_runes())
				s.destroy()
			} else {
				ok = false
				err_code = '${err.code()}'
				errors.destroy_error(err)
			}
		}
		'non_empty_string_invalid_utf8' {
			bad_bytes := [u8(0xff), u8(0xfe), u8(0xfd)]
			bad_str := bad_bytes.bytestr()
			defer {
				unsafe {
					bad_str.free()
					bad_bytes.free()
				}
			}
			if mut s := types.non_empty_string(bad_str) {
				int_out = i64(s.len_bytes())
				s.destroy()
			} else {
				ok = false
				err_code = '${err.code()}'
				errors.destroy_error(err)
			}
		}
		'non_empty_array_ops' {
			samples_any := ctx.when_any(case_id, 'samples')!
			int_input := ctx.when_int(case_id, 'int_input')!
			int_arg := ctx.when_int(case_id, 'int_arg')!
			samples := decode_i64_samples(samples_any)!
			defer {
				unsafe { samples.free() }
			}
			if mut arr := types.non_empty[i64](samples) {
				arr.push(int_input) or {
					ok = false
					err_code = '${err.code()}'
					errors.destroy_error(err)
				}
				if ok {
					arr.set(int(int_arg), i64(0)) or {
						ok = false
						err_code = '${err.code()}'
						errors.destroy_error(err)
					}
				}
				int_out = i64(arr.len())
				items_out = []json2.Any{cap: arr.len()}
				for i in 0 .. arr.len() {
					if v := arr.at(i) {
						items_out << json2.Any(v)
					}
				}
				arr.destroy()
			} else {
				ok = false
				err_code = '${err.code()}'
				errors.destroy_error(err)
			}
		}
		'non_empty_array_empty' {
			samples_any := ctx.when_any(case_id, 'samples')!
			samples := decode_i64_samples(samples_any)!
			defer {
				unsafe { samples.free() }
			}
			if mut arr := types.non_empty[i64](samples) {
				int_out = i64(arr.len())
				arr.destroy()
			} else {
				ok = false
				err_code = '${err.code()}'
				errors.destroy_error(err)
			}
		}
		'range_eval' {
			int_input := ctx.when_int(case_id, 'int_input')!
			int_arg := ctx.when_int(case_id, 'int_arg')!
			int_limit := ctx.when_int(case_id, 'int_limit')!
			if r := types.range[i64](int_arg, int_limit) {
				bool_out = r.contains(int_input)
				if span := types.span_i64(r) {
					int_out = span
				} else {
					ok = false
					err_code = '${err.code()}'
					errors.destroy_error(err)
				}
			} else {
				ok = false
				err_code = '${err.code()}'
				errors.destroy_error(err)
			}
		}
		'range_new' {
			int_arg := ctx.when_int(case_id, 'int_arg')!
			int_limit := ctx.when_int(case_id, 'int_limit')!
			if r := types.range[i64](int_arg, int_limit) {
				bool_out = r.is_valid()
			} else {
				ok = false
				err_code = '${err.code()}'
				errors.destroy_error(err)
			}
		}
		'bounded_float_nonfinite' {
			input := ctx.when_str(case_id, 'input')!
			val := if input == 'nan' {
				math.nan()
			} else if input == '-inf' {
				math.inf(-1)
			} else {
				math.inf(1)
			}
			if b := types.bounded[f64](val, 0.0, 100.0) {
				bool_out = b.is_valid()
			} else {
				ok = false
				err_code = '${err.code()}'
				errors.destroy_error(err)
			}
		}
		'bounded_zero' {
			b := types.Bounded[i64]{}
			if v := b.value() {
				int_out = v
			} else {
				ok = false
				err_code = '${err.code()}'
				errors.destroy_error(err)
			}
		}
		'validated_zero' {
			v := types.Validated[i64]{}
			if val := v.value() {
				int_out = val
			} else {
				ok = false
				err_code = '${err.code()}'
				errors.destroy_error(err)
			}
		}
		'positive_checked_value' {
			n := ctx.when_int(case_id, 'int_input')!
			if p := types.positive(n) {
				if val := p.checked_value() {
					int_out = val
				} else {
					ok = false
					err_code = '${err.code()}'
					errors.destroy_error(err)
				}
			} else {
				ok = false
				err_code = '${err.code()}'
				errors.destroy_error(err)
			}
		}
		'positive_checked_value_zero' {
			p := types.PositiveInt{}
			if val := p.checked_value() {
				int_out = val
			} else {
				ok = false
				err_code = '${err.code()}'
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
	obs_map['int_secondary'] = json2.Any(int_sec)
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

fn test_base_types_contract() ! {
	cases := [
		'typed-id-valid',
		'typed-id-empty-rejected',
		'typed-id-control-byte-rejected',
		'positive-valid-and-checked-add',
		'positive-zero-rejected',
		'positive-overflow-rejected',
		'non-empty-string-utf8',
		'non-empty-string-invalid-utf8-rejected',
		'non-empty-array-push-and-failed-set-atomicity',
		'non-empty-array-rejects-empty',
		'range-half-open-bounds-and-span',
		'range-inverted-rejected',
		'bounded-nan-and-inf-rejected',
		'bounded-zero-value-fails-closed',
		'validated-zero-value-fails-closed',
		'positive-checked-value-valid',
		'positive-checked-value-zero-fails-closed',
	]
	outcome := drift_v.run_drift_case(drift_v.RunOptions{
		contract: 'base-types'
		test:     'tools.drift.tests.base_types_drift_test#test_base_types_contract'
		cases:    cases
	}, fn (mut ctx drift_v.DriftContext) ! {
		for cid in ctx.cases {
			run_core_case(mut ctx, cid)!
		}
	})!
	assert outcome == 'passed'
}
