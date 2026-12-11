// End-to-end example exercising all 8 submodules of radoxv/base under both default GC
// and `-gc none` (0 leaks verified by `make lsan`):
//   config -> types -> validate + errors -> clock + context -> resources -> realtime
module main

import time
import base.types
import base.clock
import base.config
import base.context as bctx
import base.errors
import base.realtime
import base.resources
import base.validate

struct ServiceTag {}

struct TelemetryJob {
	device_id string
	samples   i64
	bytes     u64
}

struct CancelAudit {
mut:
	triggered bool
	cause     int
}

struct WorkloadState {
mut:
	mc             &clock.ManualClock = unsafe { nil }
	processed_jobs int
}

fn on_worker_cancel(cause_code int, user_data voidptr) {
	mut audit := unsafe { &CancelAudit(user_data) }
	audit.triggered = true
	audit.cause = cause_code
}

fn check_telemetry_job(job TelemetryJob, mut vc validate.ValidationContext) ! {
	vc.enter('job')!
	defer {
		vc.leave()
	}
	vc.step()!
	if job.device_id.len == 0 {
		vc.add_violation('device_id', types.err_empty_input, 'device_id must not be empty')!
	}
	vc.step()!
	if job.samples <= 0 {
		vc.add_violation('samples', types.err_non_positive, 'samples must be positive')!
	}
	vc.step()!
	if job.bytes == 0 {
		vc.add_violation('bytes', resources.err_invalid_amount, 'bytes must be positive')!
	}
}

fn validate_job(job TelemetryJob) !validate.Report {
	return validate.run_with_context[TelemetryJob](job, validate.ValidationLimits{
		max_violations: 8
		max_steps:      16
		max_depth:      4
	}, check_telemetry_job)!
}

fn telemetry_workload(iter int, user_data voidptr) ! {
	mut st := unsafe { &WorkloadState(user_data) }
	st.processed_jobs++
	// Advance deterministic manual clock: 100ns + (iter % 4) * 50ns per iteration.
	st.mc.advance(time.Duration(100 + (iter % 4) * 50))!
}

fn print_owned(line string) {
	println(line)
	unsafe { line.free() }
}

fn run_pipeline() ! {
	// 1. base.config: explicit source precedence (defaults < cli) + strict schema + redaction.
	mut base_pairs := []config.EntryView{cap: 4}
	base_pairs << config.EntryView{
		key:       'service_id'
		raw_value: 'telemetry-ingest-01'
	}
	base_pairs << config.EntryView{
		key:       'port'
		raw_value: '8080'
	}
	base_pairs << config.EntryView{
		key:       'budget_bytes'
		raw_value: '8192'
	}
	base_pairs << config.EntryView{
		key:       'api_token'
		raw_value: 'tok-live-secret-999'
	}
	defer {
		unsafe { base_pairs.free() }
	}

	mut cli_args := []string{cap: 1}
	cli_args << '--port=9090'
	defer {
		cli_args.clear()
		unsafe { cli_args.free() }
	}

	mut sources := []config.SourceSpec{cap: 2}
	sources << config.SourceSpec(config.MemorySource{
		source_name: 'defaults'
		pairs:       base_pairs
	})
	sources << config.SourceSpec(config.ArgsSource{
		source_name: 'cli'
		args:        cli_args
	})
	defer {
		unsafe { sources.free() }
	}

	mut fields := []config.FieldSpec{cap: 4}
	fields << config.string_field('service_id', true, true)
	fields << config.int_range_field('port', 1, 65535, true)
	fields << config.int_range_field('budget_bytes', 512, 1048576, true)
	fields << config.secret_string_field('api_token', true)
	defer {
		unsafe { fields.free() }
	}

	schema := config.Schema{
		fields:         fields
		allow_unknown:  false
		max_violations: 8
	}
	mut snap := config.load_snapshot(sources, schema, config.LoadOptions{ max_entries: 16 })!
	defer {
		snap.destroy()
	}

	raw_service := snap.get_string('service_id')!
	raw_port := snap.get_int('port')!
	raw_budget := snap.get_int('budget_bytes')!
	port_origin := snap.origin_of('port') or { 'unknown' }
	redacted_cfg := snap.format_redacted('[MASKED]')!
	defer {
		unsafe { redacted_cfg.free() }
	}
	assert raw_port == 9090
	assert port_origin == 'cli'
	assert !redacted_cfg.contains('tok-live-secret-999')
	print_owned('[config] port=${raw_port} origin=${port_origin} redacted=${redacted_cfg}')

	// 2. base.types: lift raw config into verified domain value types.
	mut service_id := types.id[ServiceTag](raw_service)!
	defer {
		service_id.destroy()
	}
	port := types.bounded[int](int(raw_port), 1, 65535)!
	port_val := port.value()!
	budget_cap := types.positive(raw_budget)!
	budget_val := budget_cap.checked_value()!
	print_owned('[types] service=${service_id.value()} port=${port_val} budget_bytes=${budget_val}')

	// 3. base.validate + base.errors: boundary validation, error wrapping, and policy redaction.
	valid_job := TelemetryJob{
		device_id: 'sensor-a1'
		samples:   4
		bytes:     256
	}
	mut ok_report := validate_job(valid_job)!
	defer {
		ok_report.destroy()
	}
	assert ok_report.is_valid()

	bad_job := TelemetryJob{
		device_id: ''
		samples:   0
		bytes:     0
	}
	mut bad_report := validate_job(bad_job)!
	defer {
		bad_report.destroy()
	}
	assert !bad_report.is_valid()
	assert bad_report.len() == 3

	if boundary_err := bad_report.to_error() {
		mut wrapped := errors.wrap_with_code(boundary_err, validate.err_validation_failed,
			.invalid_input, 'telemetry job rejected at boundary')
		assert errors.has_code(wrapped, validate.err_validation_failed)
		assert errors.has_category(wrapped, .invalid_input)
		errors.destroy_error(wrapped)
	}

	mut sens_keys := []string{cap: 1}
	sens_keys << 'token'
	defer {
		sens_keys.clear()
		unsafe { sens_keys.free() }
	}
	policy := errors.RedactionPolicy{
		sensitive_keys: sens_keys
		replacement:    '[MASKED]'
	}
	audit_err := make_audit_error(service_id.value(), policy)!
	defer {
		errors.destroy_error(audit_err)
	}

	safe_msg := errors.format_safe(audit_err)
	defer {
		unsafe { safe_msg.free() }
	}
	print_owned('[validate+errors] violations=${bad_report.len()} safe=${safe_msg}')

	// 4. base.clock + base.context: RFC3339 civil time + deterministic monotonic deadline & cancel.
	start_wall := clock.parse('2026-12-09T10:00:00.250+01:00')!
	wall_text := start_wall.format_rfc3339()!
	defer {
		unsafe { wall_text.free() }
	}
	mut manual := clock.new_manual_clock(start_wall, u64(1_000_000))!
	defer {
		manual.destroy()
	}
	manual_src := manual.monotonic_source()!

	mut root_ctx := bctx.background_with_clock(manual_src)!
	defer {
		root_ctx.destroy()
	}
	mut req_ctx, mut req_cancel := bctx.with_timeout_bounded(mut root_ctx, 50 * time.millisecond,
		4, 4)!
	defer {
		req_cancel.close()
		req_ctx.destroy()
	}
	mut audit := CancelAudit{}
	mut reg := req_ctx.on_cancel(on_worker_cancel, voidptr(&audit))!
	defer {
		reg.close()
	}
	req_ctx.check()!
	manual.advance(10 * time.millisecond)!
	rem_before := req_ctx.remaining() or { time.Duration(0) }
	assert rem_before == 40 * time.millisecond

	dl_start := manual.monotonic_now()!
	dl := realtime.new_deadline(.monotonic_manual, dl_start, 20 * time.millisecond)!
	manual.advance(5 * time.millisecond)!
	dl_now := manual.monotonic_now()!
	dl.check(dl_now)!
	slack_ns := dl.slack_ns(dl_now)!
	rem_ms := i64(rem_before) / i64(time.millisecond)
	print_owned('[clock+context] wall=${wall_text} remaining_ms=${rem_ms} deadline_slack_ms=${slack_ns / 1_000_000}')

	// 5. base.resources: hierarchical budget, lease reservation, and atomic rollback on overflow.
	total_limit := u64(budget_cap.value())
	mut root_budget := resources.new_budget(resources.BudgetOptions{
		limits:            resources.Limits{
			soft: resources.finite_limit(total_limit / 2)
			hard: resources.finite_limit(total_limit)
		}
		max_active_leases: 4
	})!
	defer {
		root_budget.destroy()
	}
	mut worker_budget := resources.new_child_budget(mut root_budget, resources.BudgetOptions{
		limits:            resources.Limits{
			soft: resources.finite_limit(total_limit / 4)
			hard: resources.finite_limit(total_limit / 2)
		}
		max_active_leases: 4
	})!
	defer {
		worker_budget.destroy()
	}

	mut job_lease := worker_budget.acquire(valid_job.bytes)!
	assert root_budget.used() == valid_job.bytes
	assert worker_budget.used() == valid_job.bytes
	if _ := worker_budget.acquire(total_limit) {
		assert false, 'oversized reservation must fail closed'
	} else {
		assert errors.code_of(err) == resources.err_limit_exceeded
		errors.destroy_error(err)
	}
	// Atomic rollback verified: failed acquire left usage completely untouched.
	assert worker_budget.used() == valid_job.bytes
	job_lease.close()
	assert worker_budget.used() == 0
	print_owned('[resources] hierarchical_rollback=ok active_after_close=${worker_budget.active_leases()}')

	// 6. base.realtime: deterministic budgeted measurement with user_data (0 closure alloc, honest WCET flag).
	mut profile := realtime.new_profile('x86_64', 'linux', .gc_none, .soft_deadline)!
	defer {
		profile.destroy()
	}
	mut wstate := WorkloadState{
		mc: &manual
	}
	mut timing := realtime.measure_with_budget_and_data(realtime.MeasureOptions{
		iterations:        16
		warmup_iterations: 4
		deadline_budget:   time.Duration(220)
		profile:           profile
	}, manual_src, mut worker_budget, voidptr(&wstate), telemetry_workload)!
	assert wstate.processed_jobs == 20
	assert worker_budget.used() > 0
	assert !timing.is_wcet_certified()
	print_owned('[realtime] samples=${timing.sample_count()} p50_ns=${timing.p50_ns()} p99_ns=${timing.p99_ns()} jitter_ns=${timing.jitter_ns()} misses=${timing.miss_count()} wcet_certified=${timing.is_wcet_certified()}')
	timing.destroy()
	assert worker_budget.used() == 0

	// Cooperative cancellation cleans up registered callbacks cleanly.
	req_cancel.cancel()
	assert audit.triggered && audit.cause == bctx.err_canceled
}

fn make_audit_error(service string, policy errors.RedactionPolicy) !IError {
	secret := errors.secret_field('api_token', policy)!
	mut fields := []errors.Field{cap: 2}
	fields << errors.field('service', service)
	fields << secret
	defer {
		errors.destroy_fields(mut fields)
	}
	return errors.with_fields(validate.err_validation_failed, .invalid_input, 'audit sample', fields)
}

fn main() {
	run_pipeline() or {
		msg := err.msg()
		errors.destroy_error(err)
		panic(msg)
	}
}
