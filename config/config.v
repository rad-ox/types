// Module config provides typed, fail-closed configuration loading with explicit source
// precedence, origin tracking, policy-driven secret redaction, immutable Snapshots,
// and atomic Watcher reload. Mechanism separated from policy: zero hidden defaults.
module config

import os
import sync
import time
import base.context
import base.errors
import base.validate

// Local stable error codes for module config (7000..7099).
// Context cancellation and deadline expiration propagate context.err_canceled (5001)
// and context.err_deadline_exceeded (5002) directly.
pub const err_missing_source = 7001
pub const err_parse_failed = 7002
pub const err_unknown_key = 7003
pub const err_missing_key = 7004
pub const err_type_mismatch = 7005
pub const err_ambiguous_key = 7006
pub const err_validation_failed = 7007
pub const err_closed = 7008
pub const err_invalid_schema = 7009
pub const err_limit_exceeded = 7011
pub const err_io_failed = 7012
pub const err_invalid_input = 7013

// SourceKind identifies the provenance class of a configuration entry.
pub enum SourceKind {
	memory
	file
	env
	args
}

// Entry represents a single raw configuration key/value pair tagged with its source origin.
// Single owner of cloned strings; call destroy() under -gc none.
pub struct Entry {
	k   string
	val string
	org string
	knd SourceKind
}

// EntryView is a non-owning read-only view of an Entry (no destroy() method).
pub struct EntryView {
pub:
	key       string
	raw_value string
	origin    string
	kind      SourceKind
}

// new_entry constructs an owned Entry by cloning key, raw_value, and origin.
pub fn new_entry(key string, raw_value string, origin string, kind SourceKind) Entry {
	return Entry{
		k:   key.clone()
		val: raw_value.clone()
		org: origin.clone()
		knd: kind
	}
}

// key returns a borrowed view of the entry key.
pub fn (e Entry) key() string {
	return e.k
}

// raw_value returns a borrowed view of the raw string value.
pub fn (e Entry) raw_value() string {
	return e.val
}

// origin returns a borrowed view of the source origin name.
pub fn (e Entry) origin() string {
	return e.org
}

// kind returns the SourceKind of e.
pub fn (e Entry) kind() SourceKind {
	return e.knd
}

// view returns a non-owning EntryView borrowing e's strings.
pub fn (e Entry) view() EntryView {
	return EntryView{
		key:       e.k
		raw_value: e.val
		origin:    e.org
		kind:      e.knd
	}
}

// clone returns an independent owned copy of e.
pub fn (e Entry) clone() Entry {
	return Entry{
		k:   e.k.clone()
		val: e.val.clone()
		org: e.org.clone()
		knd: e.knd
	}
}

// destroy releases owned string buffers idempotently under -gc none.
pub fn (mut e Entry) destroy() {
	if e.k.len > 0 {
		unsafe { e.k.free() }
	}
	if e.val.len > 0 {
		unsafe { e.val.free() }
	}
	if e.org.len > 0 {
		unsafe { e.org.free() }
	}
	e = Entry{}
}

// RawEntries owns a private slice of Entry records returned by source reads.
// Single owner; call destroy() under -gc none.
pub struct RawEntries {
mut:
	items []Entry
}

// len returns the number of entries in r.
pub fn (r RawEntries) len() int {
	return r.items.len
}

// at returns a non-owning EntryView at index, or none if out of bounds.
pub fn (r RawEntries) at(index int) ?EntryView {
	if index < 0 || index >= r.items.len {
		return none
	}
	return r.items[index].view()
}

// destroy releases every owned Entry and backing storage idempotently under -gc none.
pub fn (mut r RawEntries) destroy() {
	for i in 0 .. r.items.len {
		mut e := r.items[i]
		e.destroy()
	}
	if r.items.cap > 0 {
		unsafe { r.items.free() }
	}
	r = RawEntries{}
}

// Source produces a complete set of raw configuration entries from an input medium.
// Implemented by MemorySource, FileSource, EnvSource, and ArgsSource.
pub interface Source {
	name() string
	kind() SourceKind
	read_all() !RawEntries
}

// MemorySource provides deterministic in-memory configuration entries.
pub struct MemorySource {
pub:
	source_name string
	pairs       []EntryView
}

// name returns the declared source name.
pub fn (s MemorySource) name() string {
	return s.source_name
}

// kind returns SourceKind.memory.
pub fn (s MemorySource) kind() SourceKind {
	return .memory
}

// read_all returns owned Entry copies of s.pairs, rejecting duplicate keys with err_ambiguous_key.
pub fn (s MemorySource) read_all() !RawEntries {
	mut items := []Entry{cap: s.pairs.len}
	for i in 0 .. s.pairs.len {
		p := s.pairs[i]
		if p.key.len == 0 || has_control_bytes(p.key) {
			destroy_entries(mut items)
			return errors.new_literal(err_parse_failed, .invalid_input, 'invalid memory entry key')
		}
		for j in 0 .. items.len {
			if items[j].k == p.key {
				destroy_entries(mut items)
				return errors.new_literal(err_ambiguous_key, .conflict, 'duplicate key in memory source')
			}
		}
		origin := if p.origin.len > 0 { p.origin } else { s.source_name }
		items << new_entry(p.key, p.raw_value, origin, .memory)
	}
	return RawEntries{
		items: items
	}
}

// FileSource reads a flat/sectioned key-value file with explicit byte and entry ceilings.
// Grammar: [section] headers, key = "string" | integer | true/false, # comments.
// Rejects missing files (err_missing_source), syntax errors (err_parse_failed),
// duplicate keys (err_ambiguous_key), and oversized inputs (err_limit_exceeded).
pub struct FileSource {
pub:
	path        string
	max_bytes   int
	max_entries int
}

// name returns the configured file path.
pub fn (s FileSource) name() string {
	return s.path
}

// kind returns SourceKind.file.
pub fn (s FileSource) kind() SourceKind {
	return .file
}

// read_all opens and strictly parses s.path within max_bytes and max_entries.
pub fn (s FileSource) read_all() !RawEntries {
	if s.path.len == 0 || has_nul_byte(s.path) {
		return errors.new_literal(err_missing_source, .not_found, 'empty config file path')
	}
	if s.max_bytes <= 0 || s.max_bytes >= max_int || s.max_entries <= 0 {
		return errors.new_literal(err_invalid_schema, .invalid_input, 'file source limits must be valid positive bounds')
	}
	mut f := os.open(s.path) or {
		msg := err.msg()
		unsafe {
			err.free()
			msg.free()
		}
		return errors.new_literal(err_missing_source, .not_found, 'config file not found')
	}
	$if windows {
		if os.is_dir(s.path) {
			f.close()
			return errors.new_literal(err_missing_source, .not_found, 'config path is not a regular file')
		}
	} $else {
		mut st := unsafe { &C.stat(vcalloc(int(sizeof(C.stat)))) }
		res := unsafe { C.fstat(f.fd, st) }
		mode := u32(st.st_mode)
		unsafe { free(st) }
		if res != 0 || (mode & u32(C.S_IFMT)) != u32(C.S_IFREG) {
			f.close()
			return errors.new_literal(err_missing_source, .not_found, 'config path is not a regular file')
		}
	}
	mut buf := []u8{len: s.max_bytes + 1}
	mut total := 0
	for total <= s.max_bytes {
		mut chunk := unsafe { buf[total..] }
		n := f.read(mut chunk) or {
			is_eof := err is os.Eof
			unsafe { err.free() }
			if is_eof {
				break
			}
			f.close()
			unsafe { buf.free() }
			return errors.new_literal(err_io_failed, .unavailable, 'failed to read config file')
		}
		if n == 0 {
			break
		}
		total += n
	}
	f.close()
	if total > s.max_bytes {
		unsafe { buf.free() }
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'config file exceeds max_bytes')
	}
	for i := 0; i < total; i++ {
		if buf[i] == 0 {
			unsafe { buf.free() }
			return errors.new_literal(err_parse_failed, .invalid_input, 'embedded NUL byte in config file')
		}
	}
	content := unsafe { tos(buf.data, total) }
	mut items := []Entry{cap: s.max_entries}
	res := parse_file_content(content, s.path, s.max_entries, mut items)
	unsafe { buf.free() }
	res or {
		destroy_entries(mut items)
		return err
	}
	return RawEntries{
		items: items
	}
}

fn parse_file_content(content string, path string, max_entries int, mut items []Entry) ! {
	mut section := ''
	parse_file_lines(content, path, max_entries, mut items, &section) or {
		if section != '' {
			unsafe { section.free() }
		}
		return err
	}
	if section != '' {
		unsafe { section.free() }
	}
}

fn parse_file_lines(content string, path string, max_entries int, mut items []Entry, section_ptr &string) ! {
	mut sec_ref := unsafe { section_ptr }
	mut pos := 0
	for pos < content.len {
		mut line_end := pos
		for line_end < content.len && content[line_end] != `\n` {
			line_end++
		}
		next_pos := if line_end < content.len { line_end + 1 } else { line_end }
		if line_end > pos && content[line_end - 1] == `\r` {
			line_end--
		}
		mut p := skip_hws(content, pos, line_end)
		if p >= line_end || content[p] == `#` {
			pos = next_pos
			continue
		}
		if content[p] == `[` {
			mut close_idx := -1
			for q := p + 1; q < line_end; q++ {
				if content[q] == `]` {
					close_idx = q
					break
				}
				if content[q] == `#` {
					break
				}
			}
			if close_idx < 0 {
				return errors.new_literal(err_parse_failed, .invalid_input, 'unterminated section header')
			}
			trail := skip_hws(content, close_idx + 1, line_end)
			if trail < line_end && content[trail] != `#` {
				return errors.new_literal(err_parse_failed, .invalid_input, 'trailing tokens after section header')
			}
			sec_start := skip_hws(content, p + 1, close_idx)
			sec_end := trim_right_hws(content, sec_start, close_idx)
			if !is_valid_ident_span(content, sec_start, sec_end) {
				return errors.new_literal(err_parse_failed, .invalid_input, 'invalid section name')
			}
			if *sec_ref != '' {
				unsafe { (*sec_ref).free() }
			}
			unsafe {
				*sec_ref = alloc_sub_string(content, sec_start, sec_end)
			}
			pos = next_pos
			continue
		}
		k_start := p
		for p < line_end && content[p] != ` ` && content[p] != `\t` && content[p] != `=` {
			p++
		}
		k_end := p
		if !is_valid_ident_span(content, k_start, k_end) {
			return errors.new_literal(err_parse_failed, .invalid_input, 'invalid config key')
		}
		p = skip_hws(content, p, line_end)
		if p >= line_end || content[p] != `=` {
			return errors.new_literal(err_parse_failed, .invalid_input, 'expected = after config key')
		}
		p = skip_hws(content, p + 1, line_end)
		if p >= line_end || content[p] == `#` {
			return errors.new_literal(err_parse_failed, .invalid_input, 'missing config value')
		}
		if items.len >= max_entries {
			return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'config entry count exceeds max_entries')
		}
		for j in 0 .. items.len {
			if slice_eq_section_key(content, *sec_ref, k_start, k_end, items[j].k) {
				return errors.new_literal(err_ambiguous_key, .conflict, 'duplicate key in config file')
			}
		}
		mut val_owned := ''
		if content[p] == `"` {
			val_owned = parse_quoted_value(content, p, line_end)!
		} else {
			mut v_end := p
			for v_end < line_end && content[v_end] != `#` {
				v_end++
			}
			v_end = trim_right_hws(content, p, v_end)
			if v_end <= p {
				return errors.new_literal(err_parse_failed, .invalid_input, 'missing config value')
			}
			for q := p; q < v_end; q++ {
				if content[q] == ` ` || content[q] == `\t` || content[q] == `"` {
					return errors.new_literal(err_parse_failed, .invalid_input, 'invalid unquoted value')
				}
			}
			val_owned = alloc_sub_string(content, p, v_end)
		}
		key_owned := alloc_joined_key(*sec_ref, content, k_start, k_end)
		items << Entry{
			k:   key_owned
			val: val_owned
			org: own_str(path)
			knd: .file
		}
		pos = next_pos
	}
}

// EnvMapping maps an exact environment variable name to a canonical config key.
pub struct EnvMapping {
pub:
	env_name   string
	config_key string
}

// EnvPair provides an injected (env_name, value) pair for deterministic testing when use_os_env == false.
pub struct EnvPair {
pub:
	env_name string
	value    string
}

// EnvSource reads explicitly mapped environment variables (either from OS env when use_os_env == true,
// or from override_vals when use_os_env == false). Rejects duplicate mappings with err_ambiguous_key.
pub struct EnvSource {
pub:
	source_name   string
	mappings      []EnvMapping
	override_vals []EnvPair
	use_os_env    bool
}

// name returns the declared environment source name.
pub fn (s EnvSource) name() string {
	return s.source_name
}

// kind returns SourceKind.env.
pub fn (s EnvSource) kind() SourceKind {
	return .env
}

// read_all extracts mapped environment values into owned RawEntries.
pub fn (s EnvSource) read_all() !RawEntries {
	for i in 0 .. s.mappings.len {
		m := s.mappings[i]
		if m.env_name.len == 0 || has_control_bytes(m.env_name) || m.config_key.len == 0
			|| has_control_bytes(m.config_key) {
			return errors.new_literal(err_parse_failed, .invalid_input, 'invalid env mapping')
		}
		for j in 0 .. i {
			prev := s.mappings[j]
			if prev.env_name == m.env_name || prev.config_key == m.config_key {
				return errors.new_literal(err_ambiguous_key, .conflict, 'duplicate env mapping')
			}
		}
	}
	if !s.use_os_env {
		for i in 0 .. s.override_vals.len {
			ov := s.override_vals[i]
			if ov.env_name.len == 0 || has_control_bytes(ov.env_name) {
				return errors.new_literal(err_parse_failed, .invalid_input, 'invalid env override name')
			}
			for j in 0 .. i {
				if s.override_vals[j].env_name == ov.env_name {
					return errors.new_literal(err_ambiguous_key, .conflict, 'duplicate env override')
				}
			}
		}
	}
	mut items := []Entry{cap: s.mappings.len}
	for i in 0 .. s.mappings.len {
		m := s.mappings[i]
		if s.use_os_env {
			if val := os.getenv_opt(m.env_name) {
				items << new_entry(m.config_key, val, s.source_name, .env)
				if val.len > 0 {
					unsafe { val.free() }
				}
			}
		} else {
			for j in 0 .. s.override_vals.len {
				if s.override_vals[j].env_name == m.env_name {
					items << new_entry(m.config_key, s.override_vals[j].value, s.source_name,
						.env)
					break
				}
			}
		}
	}
	return RawEntries{
		items: items
	}
}

// ArgsSource parses explicit --key=value flags from a caller-supplied argument list.
// Rejects malformed tokens (err_parse_failed) and duplicate keys (err_ambiguous_key).
pub struct ArgsSource {
pub:
	source_name string
	args        []string
}

// name returns the declared args source name.
pub fn (s ArgsSource) name() string {
	return s.source_name
}

// kind returns SourceKind.args.
pub fn (s ArgsSource) kind() SourceKind {
	return .args
}

// read_all parses s.args into owned RawEntries.
pub fn (s ArgsSource) read_all() !RawEntries {
	mut items := []Entry{cap: s.args.len}
	for i in 0 .. s.args.len {
		arg := s.args[i]
		if arg.len < 4 || arg[0] != `-` || arg[1] != `-` || has_control_bytes(arg) {
			destroy_entries(mut items)
			return errors.new_literal(err_parse_failed, .invalid_input, 'invalid cli argument')
		}
		mut eq_idx := -1
		for p := 2; p < arg.len; p++ {
			if arg[p] == `=` {
				eq_idx = p
				break
			}
		}
		if eq_idx <= 2 {
			destroy_entries(mut items)
			return errors.new_literal(err_parse_failed, .invalid_input, 'invalid cli argument key')
		}
		for j in 0 .. items.len {
			if slice_eq_str(arg, 2, eq_idx, items[j].k) {
				destroy_entries(mut items)
				return errors.new_literal(err_ambiguous_key, .conflict, 'duplicate key in args source')
			}
		}
		items << Entry{
			k:   alloc_sub_string(arg, 2, eq_idx)
			val: alloc_sub_string(arg, eq_idx + 1, arg.len)
			org: own_str(s.source_name)
			knd: .args
		}
	}
	return RawEntries{
		items: items
	}
}

// SourceSpec is a closed sum type of built-in concrete sources enabling deep ownership and
// leak-free cloning inside long-lived Watchers without interface boxing under -gc none.
pub type SourceSpec = ArgsSource | EnvSource | FileSource | MemorySource

// ValueType declares the expected scalar type for a Schema field.
// Zero value is .unset (fail-closed in Schema.validate()).
pub enum ValueType {
	unset
	str_val
	int_val
	bool_val
}

// FieldSpec defines a single typed configuration key without hidden fallback defaults.
pub struct FieldSpec {
pub:
	key        string
	value_type ValueType
	required   bool
	sensitive  bool
	has_min    bool
	min_val    i64
	has_max    bool
	max_val    i64
	non_empty  bool
}

// string_field constructs an explicit string FieldSpec (required and non_empty are explicit).
pub fn string_field(key string, required bool, non_empty bool) FieldSpec {
	return FieldSpec{
		key:        key
		value_type: .str_val
		required:   required
		non_empty:  non_empty
	}
}

// secret_string_field constructs a sensitive non-empty string FieldSpec redacted by format_redacted().
pub fn secret_string_field(key string, required bool) FieldSpec {
	return FieldSpec{
		key:        key
		value_type: .str_val
		required:   required
		sensitive:  true
		non_empty:  true
	}
}

// int_field constructs an explicit integer FieldSpec without numeric range bounds.
pub fn int_field(key string, required bool) FieldSpec {
	return FieldSpec{
		key:        key
		value_type: .int_val
		required:   required
	}
}

// int_range_field constructs an explicit integer FieldSpec bounded by [min_val, max_val].
// Inverted bounds (min_val > max_val) are rejected fail-closed by Schema.validate().
pub fn int_range_field(key string, min_val i64, max_val i64, required bool) FieldSpec {
	return FieldSpec{
		key:        key
		value_type: .int_val
		required:   required
		has_min:    true
		min_val:    min_val
		has_max:    true
		max_val:    max_val
	}
}

// bool_field constructs an explicit boolean FieldSpec.
pub fn bool_field(key string, required bool) FieldSpec {
	return FieldSpec{
		key:        key
		value_type: .bool_val
		required:   required
	}
}

// Schema declares the allowed/required configuration fields and strictness rules.
// Fail-closed: allow_unknown defaults to false, ValueType defaults to .unset, max_violations must be > 0.
pub struct Schema {
pub:
	fields         []FieldSpec
	allow_unknown  bool
	max_violations int
}

// validate verifies that s has unique non-empty field keys, non-unset value_type on every field,
// valid integer bounds (min_int <= max_int when both set), and max_violations > 0.
pub fn (s Schema) validate() ! {
	if s.max_violations <= 0 {
		return errors.new_literal(err_invalid_schema, .invalid_input, 'max_violations must be positive')
	}
	for i in 0 .. s.fields.len {
		f := s.fields[i]
		if f.key.len == 0 || has_control_bytes(f.key) {
			return errors.new_literal(err_invalid_schema, .invalid_input, 'invalid schema field key')
		}
		if f.value_type == .unset {
			return errors.new_literal(err_invalid_schema, .invalid_input, 'field value_type cannot be unset')
		}
		if f.has_min && f.has_max && f.min_val > f.max_val {
			return errors.new_literal(err_invalid_schema, .invalid_input, 'min_val cannot exceed max_val')
		}
		for j in 0 .. i {
			if s.fields[j].key == f.key {
				return errors.new_literal(err_invalid_schema, .invalid_input, 'duplicate schema field key')
			}
		}
	}
}

// LoadOptions specifies explicit positive resource bounds for loading and merging sources.
pub struct LoadOptions {
pub:
	max_entries int
}

// validate verifies LoadOptions are strictly positive.
pub fn (o LoadOptions) validate() ! {
	if o.max_entries <= 0 {
		return errors.new_literal(err_invalid_schema, .invalid_input, 'max_entries must be positive')
	}
}

struct ResolvedValue {
	key        string
	value_type ValueType
	str_val    string
	int_val    i64
	bool_val   bool
	origin     string
	kind       SourceKind
	sensitive  bool
}

// Snapshot is an immutable, validated configuration view with zero mutable aliases.
// Zero value Snapshot{} has version() == 0 and len() == 0.
// Single owner; call destroy() under -gc none.
pub struct Snapshot {
	ver    u64
	values []ResolvedValue
}

// load_snapshot reads built-in SourceSpecs in explicit precedence order (later overrides earlier),
// validates against schema fail-closed, and returns an owned immutable Snapshot at version 1.
pub fn load_snapshot(sources []SourceSpec, schema Schema, opts LoadOptions) !Snapshot {
	if sources.len == 0 {
		return errors.new_literal(err_missing_source, .not_found, 'at least one source is required')
	}
	schema.validate()!
	opts.validate()!
	mut merged := []Entry{cap: opts.max_entries}
	for i in 0 .. sources.len {
		mut raw := read_source_spec(sources[i]) or {
			destroy_entries(mut merged)
			return err
		}
		merge_raw_into(mut merged, raw, opts.max_entries) or {
			raw.destroy()
			destroy_entries(mut merged)
			return err
		}
		raw.destroy()
	}
	snap := build_snapshot_from_merged(merged, schema) or {
		destroy_entries(mut merged)
		return err
	}
	destroy_entries(mut merged)
	return snap
}

// load_from_sources reads borrowed custom Source implementations for the duration of the call,
// applying explicit slice precedence order and returning an owned immutable Snapshot at version 1.
pub fn load_from_sources(sources []Source, schema Schema, opts LoadOptions) !Snapshot {
	if sources.len == 0 {
		return errors.new_literal(err_missing_source, .not_found, 'at least one source is required')
	}
	schema.validate()!
	opts.validate()!
	mut merged := []Entry{cap: opts.max_entries}
	for i in 0 .. sources.len {
		mut raw := sources[i].read_all() or {
			destroy_entries(mut merged)
			return err
		}
		merge_raw_into(mut merged, raw, opts.max_entries) or {
			raw.destroy()
			destroy_entries(mut merged)
			return err
		}
		raw.destroy()
	}
	snap := build_snapshot_from_merged(merged, schema) or {
		destroy_entries(mut merged)
		return err
	}
	destroy_entries(mut merged)
	return snap
}

// validate_entries validates merged EntryViews against schema without echoing sensitive values,
// returning an owned validate.Report.
pub fn validate_entries(entries []EntryView, schema Schema) !validate.Report {
	schema.validate()!
	mut rep := validate.new_report(schema.max_violations)!
	validate_entries_into(entries, schema, mut rep) or {
		if err.code() == validate.err_report_full {
			unsafe { err.free() }
			return rep
		}
		rep.destroy()
		return err
	}
	return rep
}

fn validate_entries_into(entries []EntryView, schema Schema, mut rep validate.Report) ! {
	for i in 0 .. entries.len {
		e := entries[i]
		f_idx := find_field_index(schema.fields, e.key)
		if f_idx < 0 {
			if !schema.allow_unknown {
				rep.add(e.key, err_unknown_key, 'unknown configuration key')!
			}
			continue
		}
		f := schema.fields[f_idx]
		match f.value_type {
			.str_val {
				if f.non_empty && e.raw_value.len == 0 {
					rep.add(f.key, err_validation_failed, 'configuration value must not be empty')!
				}
			}
			.int_val {
				iv := parse_strict_i64(e.raw_value) or {
					unsafe { err.free() }
					rep.add(f.key, err_type_mismatch, 'expected integer value')!
					continue
				}
				if (f.has_min && iv < f.min_val) || (f.has_max && iv > f.max_val) {
					rep.add(f.key, err_validation_failed, 'integer value out of bounds')!
				}
			}
			.bool_val {
				_ = parse_strict_bool(e.raw_value) or {
					unsafe { err.free() }
					rep.add(f.key, err_type_mismatch, 'expected boolean value')!
					continue
				}
			}
			.unset {}
		}
	}
	for i in 0 .. schema.fields.len {
		f := schema.fields[i]
		if !f.required {
			continue
		}
		mut found := false
		for j in 0 .. entries.len {
			if entries[j].key == f.key {
				found = true
				break
			}
		}
		if !found {
			rep.add(f.key, err_missing_key, 'missing required configuration key')!
		}
	}
}

// version returns the monotonic snapshot revision (>= 1 on loaded snapshots; 0 on zero value).
pub fn (s Snapshot) version() u64 {
	return s.ver
}

// len returns the number of resolved keys in s.
pub fn (s Snapshot) len() int {
	return s.values.len
}

// has reports whether key is present in s.
pub fn (s Snapshot) has(key string) bool {
	return find_resolved_index(s.values, key) >= 0
}

// find_string returns a borrowed string view if key is present with ValueType.str_val, else none.
pub fn (s Snapshot) find_string(key string) ?string {
	idx := find_resolved_index(s.values, key)
	if idx < 0 || s.values[idx].value_type != .str_val {
		return none
	}
	return s.values[idx].str_val
}

// find_int returns the i64 value if key is present with ValueType.int_val, else none.
pub fn (s Snapshot) find_int(key string) ?i64 {
	idx := find_resolved_index(s.values, key)
	if idx < 0 || s.values[idx].value_type != .int_val {
		return none
	}
	return s.values[idx].int_val
}

// find_bool returns the bool value if key is present with ValueType.bool_val, else none.
pub fn (s Snapshot) find_bool(key string) ?bool {
	idx := find_resolved_index(s.values, key)
	if idx < 0 || s.values[idx].value_type != .bool_val {
		return none
	}
	return s.values[idx].bool_val
}

// get_string returns a borrowed view of the string value for key.
// Fails with err_missing_key if absent or err_type_mismatch if not ValueType.str_val.
pub fn (s Snapshot) get_string(key string) !string {
	idx := find_resolved_index(s.values, key)
	if idx < 0 {
		return errors.new_literal(err_missing_key, .not_found, 'configuration key not found')
	}
	if s.values[idx].value_type != .str_val {
		return errors.new_literal(err_type_mismatch, .invalid_input, 'configuration key is not a string')
	}
	return s.values[idx].str_val
}

// get_int returns the i64 value for key.
// Fails with err_missing_key if absent or err_type_mismatch if not ValueType.int_val.
pub fn (s Snapshot) get_int(key string) !i64 {
	idx := find_resolved_index(s.values, key)
	if idx < 0 {
		return errors.new_literal(err_missing_key, .not_found, 'configuration key not found')
	}
	if s.values[idx].value_type != .int_val {
		return errors.new_literal(err_type_mismatch, .invalid_input, 'configuration key is not an integer')
	}
	return s.values[idx].int_val
}

// get_bool returns the bool value for key.
// Fails with err_missing_key if absent or err_type_mismatch if not ValueType.bool_val.
pub fn (s Snapshot) get_bool(key string) !bool {
	idx := find_resolved_index(s.values, key)
	if idx < 0 {
		return errors.new_literal(err_missing_key, .not_found, 'configuration key not found')
	}
	if s.values[idx].value_type != .bool_val {
		return errors.new_literal(err_type_mismatch, .invalid_input, 'configuration key is not a boolean')
	}
	return s.values[idx].bool_val
}

// origin_of returns a borrowed view of the winning source origin for key, or none if absent.
pub fn (s Snapshot) origin_of(key string) ?string {
	idx := find_resolved_index(s.values, key)
	if idx < 0 {
		return none
	}
	return s.values[idx].origin
}

// source_kind_of returns the winning SourceKind for key, or none if absent.
pub fn (s Snapshot) source_kind_of(key string) ?SourceKind {
	idx := find_resolved_index(s.values, key)
	if idx < 0 {
		return none
	}
	return s.values[idx].kind
}

// equals_values reports whether s and other have identical resolved keys, types, and values
// (independent of version and provenance).
pub fn (s Snapshot) equals_values(other Snapshot) bool {
	if s.values.len != other.values.len {
		return false
	}
	for i in 0 .. s.values.len {
		a := s.values[i]
		b := other.values[i]
		if a.key != b.key || a.value_type != b.value_type {
			return false
		}
		match a.value_type {
			.str_val {
				if a.str_val != b.str_val {
					return false
				}
			}
			.int_val {
				if a.int_val != b.int_val {
					return false
				}
			}
			.bool_val {
				if a.bool_val != b.bool_val {
					return false
				}
			}
			.unset {}
		}
	}
	return true
}

// clone returns a deep independent owned copy of s.
pub fn (s Snapshot) clone() Snapshot {
	mut cloned := []ResolvedValue{cap: s.values.len}
	for i in 0 .. s.values.len {
		rv := s.values[i]
		cloned << ResolvedValue{
			key:        own_str(rv.key)
			value_type: rv.value_type
			str_val:    own_str(rv.str_val)
			int_val:    rv.int_val
			bool_val:   rv.bool_val
			origin:     own_str(rv.origin)
			kind:       rv.kind
			sensitive:  rv.sensitive
		}
	}
	return Snapshot{
		ver:    s.ver
		values: cloned
	}
}

// format_redacted formats all entries deterministically in key order, replacing every
// sensitive value with the caller-supplied non-empty replacement string.
// Fails closed with err_invalid_input if replacement is empty.
// Caller owns the returned string under -gc none.
pub fn (s Snapshot) format_redacted(replacement string) !string {
	if replacement == '' {
		return errors.new_literal(err_invalid_input, .invalid_input, 'redaction replacement must be non-empty')
	}
	if s.values.len == 0 {
		return ''
	}
	mut num_buf := [32]u8{}
	mut total_len := u64(0)
	for i in 0 .. s.values.len {
		rv := s.values[i]
		if i > 0 {
			total_len++
		}
		total_len += u64(rv.key.len) + 1
		if rv.sensitive {
			total_len += u64(replacement.len)
		} else {
			match rv.value_type {
				.str_val { total_len += u64(rv.str_val.len) }
				.int_val { total_len += u64(format_i64_buf(rv.int_val, mut num_buf)) }
				.bool_val { total_len += if rv.bool_val { u64(4) } else { u64(5) } }
				.unset {}
			}
		}
		if total_len >= u64(max_int) {
			return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'formatted snapshot exceeds max_int')
		}
	}
	out_len := int(total_len)
	unsafe {
		mut out := malloc_noscan(out_len + 1)
		mut pos := 0
		for i in 0 .. s.values.len {
			rv := s.values[i]
			if i > 0 {
				out[pos] = `\n`
				pos++
			}
			if rv.key.len > 0 {
				vmemcpy(out + pos, rv.key.str, rv.key.len)
				pos += rv.key.len
			}
			out[pos] = `=`
			pos++
			if rv.sensitive {
				vmemcpy(out + pos, replacement.str, replacement.len)
				pos += replacement.len
			} else {
				match rv.value_type {
					.str_val {
						if rv.str_val.len > 0 {
							vmemcpy(out + pos, rv.str_val.str, rv.str_val.len)
							pos += rv.str_val.len
						}
					}
					.int_val {
						n := format_i64_buf(rv.int_val, mut num_buf)
						vmemcpy(out + pos, &num_buf[0], n)
						pos += n
					}
					.bool_val {
						if rv.bool_val {
							vmemcpy(out + pos, c'true', 4)
							pos += 4
						} else {
							vmemcpy(out + pos, c'false', 5)
							pos += 5
						}
					}
					.unset {}
				}
			}
		}
		out[out_len] = 0
		return tos(out, out_len)
	}
}

// destroy releases all owned ResolvedValue strings and backing storage idempotently under -gc none.
pub fn (mut s Snapshot) destroy() {
	destroy_resolved_values(mut s.values)
	s = Snapshot{}
}

struct OwnedSourceSpec {
	spec SourceSpec
}

struct WatcherState {
mut:
	mtx        &sync.Mutex = unsafe { nil }
	reload_mtx &sync.Mutex = unsafe { nil }
	sources    []OwnedSourceSpec
	schema     Schema
	opts       LoadOptions
	current    Snapshot
	closed     bool
}

// Watcher manages atomic configuration reloads while preserving the last valid Snapshot on error.
// Owns deep-copied SourceSpecs and Schema inside a single WatcherState pointer (no copy-fork,
// no dangling caller borrows). Call close() and destroy() under -gc none after in-flight calls finish.
pub struct Watcher {
mut:
	state &WatcherState = unsafe { nil }
}

// open_watcher performs an initial strict load from sources (I/O boundary) and constructs an active
// Watcher owning deep copies of sources and schema. Fails closed if initial load fails.
pub fn open_watcher(sources []SourceSpec, schema Schema, opts LoadOptions) !Watcher {
	mut snap := load_snapshot(sources, schema, opts)!
	mut ok := false
	mut owned_sources := clone_source_specs(sources)
	mut owned_schema := clone_schema(schema)
	mut mtx := sync.new_mutex()
	mut reload_mtx := sync.new_mutex()
	mut st := unsafe { &WatcherState(vcalloc(int(sizeof(WatcherState)))) }
	defer {
		if !ok {
			snap.destroy()
			free_owned_sources(mut owned_sources)
			free_owned_schema(mut owned_schema)
			if mtx != unsafe { nil } {
				mtx.destroy()
				unsafe { free(mtx) }
			}
			if reload_mtx != unsafe { nil } {
				reload_mtx.destroy()
				unsafe { free(reload_mtx) }
			}
			if st != unsafe { nil } {
				unsafe { free(st) }
			}
		}
	}
	if mtx == unsafe { nil } || reload_mtx == unsafe { nil } || st == unsafe { nil } {
		return errors.new_literal(err_io_failed, .unavailable, 'failed to allocate watcher state')
	}
	st.mtx = mtx
	st.reload_mtx = reload_mtx
	st.sources = owned_sources
	st.schema = owned_schema
	st.opts = opts
	st.current = snap
	st.closed = false
	ok = true
	return Watcher{
		state: st
	}
}

// snapshot returns an independent cloned copy of the latest valid Snapshot (no mutable alias).
// Fails with err_closed if watcher is closed or uninitialized.
pub fn (w &Watcher) snapshot() !Snapshot {
	if w.state == unsafe { nil } {
		return errors.new_literal(err_closed, .closed, 'watcher is closed')
	}
	w.state.mtx.lock()
	if w.state.closed {
		w.state.mtx.unlock()
		return errors.new_literal(err_closed, .closed, 'watcher is closed')
	}
	snap := w.state.current.clone()
	w.state.mtx.unlock()
	return snap
}

// reload re-reads and validates all sources under ctx without holding the state lock during source I/O.
// Serializes concurrent reloads via reload_mtx so commits never regress to an older source state.
// Error atomicity: on any failure (context canceled/expired, source error, validation error, or closed),
// preserves the previous valid Snapshot and version completely untouched.
// Commits version++ ONLY when newly loaded values differ from the current snapshot.
pub fn (mut w Watcher) reload(ctx &context.Context) !Snapshot {
	if w.state == unsafe { nil } {
		return errors.new_literal(err_closed, .closed, 'watcher is closed')
	}
	ctx.check()!
	w.state.reload_mtx.lock()
	defer {
		w.state.reload_mtx.unlock()
	}
	w.state.mtx.lock()
	if w.state.closed {
		w.state.mtx.unlock()
		return errors.new_literal(err_closed, .closed, 'watcher is closed')
	}
	w.state.mtx.unlock()
	mut candidate := load_snapshot_from_owned(w.state.sources, w.state.schema, w.state.opts)!
	ctx.check() or {
		candidate.destroy()
		return err
	}
	w.state.mtx.lock()
	if w.state.closed {
		w.state.mtx.unlock()
		candidate.destroy()
		return errors.new_literal(err_closed, .closed, 'watcher is closed')
	}
	if w.state.current.equals_values(candidate) {
		candidate.destroy()
		out := w.state.current.clone()
		w.state.mtx.unlock()
		return out
	}
	if w.state.current.ver == max_u64 {
		w.state.mtx.unlock()
		candidate.destroy()
		return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'snapshot version overflow')
	}
	new_ver := w.state.current.ver + 1
	mut old := w.state.current
	w.state.current = Snapshot{
		ver:    new_ver
		values: candidate.values
	}
	out := w.state.current.clone()
	w.state.mtx.unlock()
	old.destroy()
	return out
}

// wait_change cooperatively polls reload every poll_interval until resolved values change
// from the current snapshot, ctx terminates (propagating 5001/5002/5006), watcher closes
// (err_closed), or reload fails (preserving the last valid snapshot and version untouched).
// Rejects poll_interval <= 0 with err_invalid_input.
pub fn (mut w Watcher) wait_change(ctx &context.Context, poll_interval time.Duration) !Snapshot {
	if poll_interval <= 0 {
		return errors.new_literal(err_invalid_input, .invalid_input, 'poll_interval must be positive')
	}
	if w.state == unsafe { nil } {
		return errors.new_literal(err_closed, .closed, 'watcher is closed')
	}
	w.state.mtx.lock()
	if w.state.closed {
		w.state.mtx.unlock()
		return errors.new_literal(err_closed, .closed, 'watcher is closed')
	}
	initial_ver := w.state.current.ver
	w.state.mtx.unlock()
	for {
		ctx.check()!
		mut snap := w.reload(ctx)!
		if snap.version() != initial_ver {
			return snap
		}
		snap.destroy()
		mut remaining := poll_interval
		for remaining > 0 {
			ctx.check()!
			w.state.mtx.lock()
			is_closed := w.state.closed
			w.state.mtx.unlock()
			if is_closed {
				return errors.new_literal(err_closed, .closed, 'watcher is closed')
			}
			step := if remaining > 10 * time.millisecond {
				10 * time.millisecond
			} else {
				remaining
			}
			time.sleep(step)
			remaining -= step
		}
	}
	return errors.new_literal(err_closed, .closed, 'watcher is closed')
}

// close marks the watcher closed idempotently.
pub fn (mut w Watcher) close() {
	if w.state == unsafe { nil } {
		return
	}
	w.state.mtx.lock()
	w.state.closed = true
	w.state.mtx.unlock()
}

// destroy closes the watcher and releases its mutex, stored snapshot, and owned deep-copied
// sources/schema idempotently under -gc none (requires external quiescence of concurrent callers).
pub fn (mut w Watcher) destroy() {
	if w.state == unsafe { nil } {
		return
	}
	mut st := w.state
	w.state = unsafe { nil }
	st.mtx.lock()
	st.closed = true
	st.mtx.unlock()
	st.current.destroy()
	free_owned_sources(mut st.sources)
	free_owned_schema(mut st.schema)
	st.mtx.destroy()
	unsafe { free(st.mtx) }
	st.reload_mtx.destroy()
	unsafe { free(st.reload_mtx) }
	unsafe { free(st) }
}

fn has_nul_byte(s string) bool {
	for i := 0; i < s.len; i++ {
		if s[i] == 0 {
			return true
		}
	}
	return false
}

fn own_str(s string) string {
	if s == '' {
		return ''
	}
	return s.clone()
}

fn has_control_bytes(s string) bool {
	for i := 0; i < s.len; i++ {
		b := s[i]
		if b < 0x20 || b == 0x7f {
			return true
		}
	}
	return false
}

fn skip_hws(s string, start int, end int) int {
	mut p := start
	for p < end && (s[p] == ` ` || s[p] == `\t`) {
		p++
	}
	return p
}

fn trim_right_hws(s string, start int, end int) int {
	mut e := end
	for e > start && (s[e - 1] == ` ` || s[e - 1] == `\t`) {
		e--
	}
	return e
}

fn is_ident_char(b u8) bool {
	return (b >= `a` && b <= `z`) || (b >= `A` && b <= `Z`) || (b >= `0` && b <= `9`)
		|| b == `_` || b == `-` || b == `.`
}

fn is_valid_ident_span(s string, start int, end int) bool {
	if end <= start {
		return false
	}
	if s[start] == `.` || s[end - 1] == `.` {
		return false
	}
	for i := start; i < end; i++ {
		if !is_ident_char(s[i]) {
			return false
		}
	}
	return true
}

fn slice_eq_str(buf string, start int, end int, target string) bool {
	n := end - start
	if n != target.len {
		return false
	}
	for i := 0; i < n; i++ {
		if buf[start + i] != target[i] {
			return false
		}
	}
	return true
}

fn slice_eq_section_key(buf string, sec string, k_start int, k_end int, target string) bool {
	if sec == '' {
		return slice_eq_str(buf, k_start, k_end, target)
	}
	k_len := k_end - k_start
	if sec.len + 1 + k_len != target.len {
		return false
	}
	for i := 0; i < sec.len; i++ {
		if sec[i] != target[i] {
			return false
		}
	}
	if target[sec.len] != `.` {
		return false
	}
	for i := 0; i < k_len; i++ {
		if buf[k_start + i] != target[sec.len + 1 + i] {
			return false
		}
	}
	return true
}

fn alloc_sub_string(src string, start int, end int) string {
	n := end - start
	if n <= 0 {
		return ''
	}
	unsafe {
		mut p := malloc_noscan(n + 1)
		vmemcpy(p, src.str + start, n)
		p[n] = 0
		return tos(p, n)
	}
}

fn alloc_joined_key(sec string, src string, k_start int, k_end int) string {
	if sec == '' {
		return alloc_sub_string(src, k_start, k_end)
	}
	k_len := k_end - k_start
	n := sec.len + 1 + k_len
	unsafe {
		mut p := malloc_noscan(n + 1)
		vmemcpy(p, sec.str, sec.len)
		p[sec.len] = `.`
		vmemcpy(p + sec.len + 1, src.str + k_start, k_len)
		p[n] = 0
		return tos(p, n)
	}
}

fn parse_quoted_value(content string, start int, line_end int) !string {
	mut p := start + 1
	mut decoded_len := 0
	mut close_idx := -1
	for p < line_end {
		b := content[p]
		if b == `"` {
			close_idx = p
			break
		}
		if b == `\\` {
			p++
			if p >= line_end {
				return errors.new_literal(err_parse_failed, .invalid_input, 'unterminated escape in string')
			}
			esc := content[p]
			if esc != `"` && esc != `\\` && esc != `n` && esc != `t` && esc != `r` {
				return errors.new_literal(err_parse_failed, .invalid_input, 'unknown escape sequence')
			}
			decoded_len++
			p++
			continue
		}
		decoded_len++
		p++
	}
	if close_idx < 0 {
		return errors.new_literal(err_parse_failed, .invalid_input, 'unterminated quoted string')
	}
	trail := skip_hws(content, close_idx + 1, line_end)
	if trail < line_end && content[trail] != `#` {
		return errors.new_literal(err_parse_failed, .invalid_input, 'trailing tokens after quoted string')
	}
	if decoded_len == 0 {
		return ''
	}
	unsafe {
		mut out := malloc_noscan(decoded_len + 1)
		mut wp := 0
		mut rp := start + 1
		for rp < close_idx {
			b := content[rp]
			if b == `\\` {
				rp++
				esc := content[rp]
				out[wp] = match esc {
					`"` { u8(`"`) }
					`\\` { u8(`\\`) }
					`n` { u8(`\n`) }
					`t` { u8(`\t`) }
					`r` { u8(`\r`) }
					else { esc }
				}
				wp++
				rp++
				continue
			}
			out[wp] = b
			wp++
			rp++
		}
		out[decoded_len] = 0
		return tos(out, decoded_len)
	}
}

fn parse_strict_i64(raw string) !i64 {
	if raw == '' {
		return errors.new_literal(err_type_mismatch, .invalid_input, 'expected integer value')
	}
	mut idx := 0
	mut neg := false
	if raw[0] == `-` {
		neg = true
		idx = 1
	} else if raw[0] == `+` {
		idx = 1
	}
	if idx >= raw.len {
		return errors.new_literal(err_type_mismatch, .invalid_input, 'expected integer value')
	}
	limit := if neg { u64(9223372036854775808) } else { u64(9223372036854775807) }
	mut acc := u64(0)
	for idx < raw.len {
		b := raw[idx]
		if b < `0` || b > `9` {
			return errors.new_literal(err_type_mismatch, .invalid_input, 'expected integer value')
		}
		d := u64(b - `0`)
		if acc > (limit - d) / 10 {
			return errors.new_literal(err_type_mismatch, .invalid_input, 'integer overflow')
		}
		acc = acc * 10 + d
		idx++
	}
	if neg {
		if acc == u64(9223372036854775808) {
			return i64(-9223372036854775807 - 1)
		}
		return -i64(acc)
	}
	return i64(acc)
}

fn parse_strict_bool(raw string) !bool {
	if raw == 'true' {
		return true
	}
	if raw == 'false' {
		return false
	}
	return errors.new_literal(err_type_mismatch, .invalid_input, 'expected boolean value')
}

fn format_i64_buf(v i64, mut buf [32]u8) int {
	if v == 0 {
		buf[0] = `0`
		return 1
	}
	mut neg := false
	mut mag := u64(0)
	if v < 0 {
		neg = true
		if v == i64(-9223372036854775807 - 1) {
			mag = u64(9223372036854775808)
		} else {
			mag = u64(-v)
		}
	} else {
		mag = u64(v)
	}
	mut rev := [32]u8{}
	mut rn := 0
	for mag > 0 {
		rev[rn] = u8(`0` + (mag % 10))
		mag /= 10
		rn++
	}
	mut pos := 0
	if neg {
		buf[pos] = `-`
		pos++
	}
	for i := rn - 1; i >= 0; i-- {
		buf[pos] = rev[i]
		pos++
	}
	return pos
}

fn destroy_entries(mut items []Entry) {
	for i in 0 .. items.len {
		mut e := items[i]
		e.destroy()
	}
	if items.cap > 0 {
		unsafe { items.free() }
	}
	items = []Entry{}
}

fn destroy_resolved_values(mut items []ResolvedValue) {
	for i in 0 .. items.len {
		mut rv := items[i]
		if rv.key.len > 0 {
			unsafe { rv.key.free() }
		}
		if rv.str_val.len > 0 {
			unsafe { rv.str_val.free() }
		}
		if rv.origin.len > 0 {
			unsafe { rv.origin.free() }
		}
	}
	if items.cap > 0 {
		unsafe { items.free() }
	}
	items = []ResolvedValue{}
}

fn read_source_spec(spec SourceSpec) !RawEntries {
	return match spec {
		MemorySource { spec.read_all() }
		FileSource { spec.read_all() }
		EnvSource { spec.read_all() }
		ArgsSource { spec.read_all() }
	}
}

fn merge_raw_into(mut merged []Entry, raw RawEntries, max_entries int) ! {
	for j in 0 .. raw.items.len {
		ev := raw.items[j].view()
		mut found_idx := -1
		for idx in 0 .. merged.len {
			if merged[idx].k == ev.key {
				found_idx = idx
				break
			}
		}
		if found_idx >= 0 {
			mut old := merged[found_idx]
			old.destroy()
			merged[found_idx] = raw.items[j].clone()
		} else {
			if merged.len >= max_entries {
				return errors.new_literal(err_limit_exceeded, .limit_exceeded, 'merged entry count exceeds max_entries')
			}
			merged << raw.items[j].clone()
		}
	}
}

fn find_field_index(fields []FieldSpec, key string) int {
	for i in 0 .. fields.len {
		if fields[i].key == key {
			return i
		}
	}
	return -1
}

fn find_resolved_index(values []ResolvedValue, key string) int {
	mut lo := 0
	mut hi := values.len - 1
	for lo <= hi {
		mid := lo + (hi - lo) / 2
		k := values[mid].key
		if k == key {
			return mid
		}
		if k < key {
			lo = mid + 1
		} else {
			hi = mid - 1
		}
	}
	return -1
}

fn build_snapshot_from_merged(merged []Entry, schema Schema) !Snapshot {
	if !schema.allow_unknown {
		for i in 0 .. merged.len {
			if find_field_index(schema.fields, merged[i].k) < 0 {
				return errors.new_literal(err_unknown_key, .invalid_input, 'unknown configuration key')
			}
		}
	}
	mut resolved := []ResolvedValue{cap: merged.len}
	populate_resolved_from_merged(merged, schema, mut resolved) or {
		destroy_resolved_values(mut resolved)
		return err
	}
	for i := 1; i < resolved.len; i++ {
		item := resolved[i]
		mut j := i - 1
		for j >= 0 && resolved[j].key > item.key {
			resolved[j + 1] = resolved[j]
			j--
		}
		resolved[j + 1] = item
	}
	return Snapshot{
		ver:    1
		values: resolved
	}
}

fn populate_resolved_from_merged(merged []Entry, schema Schema, mut resolved []ResolvedValue) ! {
	for i in 0 .. schema.fields.len {
		f := schema.fields[i]
		mut e_idx := -1
		for j in 0 .. merged.len {
			if merged[j].k == f.key {
				e_idx = j
				break
			}
		}
		if e_idx < 0 {
			if f.required {
				return errors.new_literal(err_missing_key, .not_found, 'missing required configuration key')
			}
			continue
		}
		e := merged[e_idx]
		match f.value_type {
			.str_val {
				if f.non_empty && e.val.len == 0 {
					return errors.new_literal(err_validation_failed, .invalid_input, 'configuration value must not be empty')
				}
				resolved << ResolvedValue{
					key:        e.k.clone()
					value_type: .str_val
					str_val:    e.val.clone()
					origin:     e.org.clone()
					kind:       e.knd
					sensitive:  f.sensitive
				}
			}
			.int_val {
				iv := parse_strict_i64(e.val)!
				if (f.has_min && iv < f.min_val) || (f.has_max && iv > f.max_val) {
					return errors.new_literal(err_validation_failed, .invalid_input, 'integer value out of bounds')
				}
				resolved << ResolvedValue{
					key:        e.k.clone()
					value_type: .int_val
					int_val:    iv
					origin:     e.org.clone()
					kind:       e.knd
					sensitive:  f.sensitive
				}
			}
			.bool_val {
				bv := parse_strict_bool(e.val)!
				resolved << ResolvedValue{
					key:        e.k.clone()
					value_type: .bool_val
					bool_val:   bv
					origin:     e.org.clone()
					kind:       e.knd
					sensitive:  f.sensitive
				}
			}
			.unset {
				return errors.new_literal(err_invalid_schema, .invalid_input, 'field value_type cannot be unset')
			}
		}
	}
	if schema.allow_unknown {
		for i in 0 .. merged.len {
			e := merged[i]
			if find_field_index(schema.fields, e.k) < 0 {
				resolved << ResolvedValue{
					key:        e.k.clone()
					value_type: .str_val
					str_val:    e.val.clone()
					origin:     e.org.clone()
					kind:       e.knd
					sensitive:  false
				}
			}
		}
	}
}

fn load_snapshot_from_owned(sources []OwnedSourceSpec, schema Schema, opts LoadOptions) !Snapshot {
	if sources.len == 0 {
		return errors.new_literal(err_missing_source, .not_found, 'at least one source is required')
	}
	schema.validate()!
	opts.validate()!
	mut merged := []Entry{cap: opts.max_entries}
	for i in 0 .. sources.len {
		mut raw := read_source_spec(sources[i].spec) or {
			destroy_entries(mut merged)
			return err
		}
		merge_raw_into(mut merged, raw, opts.max_entries) or {
			raw.destroy()
			destroy_entries(mut merged)
			return err
		}
		raw.destroy()
	}
	snap := build_snapshot_from_merged(merged, schema) or {
		destroy_entries(mut merged)
		return err
	}
	destroy_entries(mut merged)
	return snap
}

fn clone_source_specs(sources []SourceSpec) []OwnedSourceSpec {
	mut out := []OwnedSourceSpec{cap: sources.len}
	for i in 0 .. sources.len {
		out << OwnedSourceSpec{
			spec: clone_source_spec(sources[i])
		}
	}
	return out
}

fn clone_source_spec(spec SourceSpec) SourceSpec {
	return match spec {
		MemorySource {
			mut pairs := []EntryView{cap: spec.pairs.len}
			for i in 0 .. spec.pairs.len {
				p := spec.pairs[i]
				pairs << EntryView{
					key:       own_str(p.key)
					raw_value: own_str(p.raw_value)
					origin:    own_str(p.origin)
					kind:      p.kind
				}
			}
			SourceSpec(MemorySource{
				source_name: own_str(spec.source_name)
				pairs:       pairs
			})
		}
		FileSource {
			SourceSpec(FileSource{
				path:        own_str(spec.path)
				max_bytes:   spec.max_bytes
				max_entries: spec.max_entries
			})
		}
		EnvSource {
			mut mappings := []EnvMapping{cap: spec.mappings.len}
			for i in 0 .. spec.mappings.len {
				m := spec.mappings[i]
				mappings << EnvMapping{
					env_name:   own_str(m.env_name)
					config_key: own_str(m.config_key)
				}
			}
			mut overrides := []EnvPair{cap: spec.override_vals.len}
			for i in 0 .. spec.override_vals.len {
				ov := spec.override_vals[i]
				overrides << EnvPair{
					env_name: own_str(ov.env_name)
					value:    own_str(ov.value)
				}
			}
			SourceSpec(EnvSource{
				source_name:   own_str(spec.source_name)
				mappings:      mappings
				override_vals: overrides
				use_os_env:    spec.use_os_env
			})
		}
		ArgsSource {
			mut args := []string{cap: spec.args.len}
			for i in 0 .. spec.args.len {
				args << own_str(spec.args[i])
			}
			SourceSpec(ArgsSource{
				source_name: own_str(spec.source_name)
				args:        args
			})
		}
	}
}

fn free_owned_sources(mut items []OwnedSourceSpec) {
	for i in 0 .. items.len {
		spec := items[i].spec
		match spec {
			MemorySource {
				if spec.source_name.len > 0 {
					unsafe { spec.source_name.free() }
				}
				for j in 0 .. spec.pairs.len {
					p := spec.pairs[j]
					if p.key.len > 0 {
						unsafe { p.key.free() }
					}
					if p.raw_value.len > 0 {
						unsafe { p.raw_value.free() }
					}
					if p.origin.len > 0 {
						unsafe { p.origin.free() }
					}
				}
				if spec.pairs.cap > 0 {
					unsafe { spec.pairs.free() }
				}
			}
			FileSource {
				if spec.path.len > 0 {
					unsafe { spec.path.free() }
				}
			}
			EnvSource {
				if spec.source_name.len > 0 {
					unsafe { spec.source_name.free() }
				}
				for j in 0 .. spec.mappings.len {
					m := spec.mappings[j]
					if m.env_name.len > 0 {
						unsafe { m.env_name.free() }
					}
					if m.config_key.len > 0 {
						unsafe { m.config_key.free() }
					}
				}
				if spec.mappings.cap > 0 {
					unsafe { spec.mappings.free() }
				}
				for j in 0 .. spec.override_vals.len {
					ov := spec.override_vals[j]
					if ov.env_name.len > 0 {
						unsafe { ov.env_name.free() }
					}
					if ov.value.len > 0 {
						unsafe { ov.value.free() }
					}
				}
				if spec.override_vals.cap > 0 {
					unsafe { spec.override_vals.free() }
				}
			}
			ArgsSource {
				if spec.source_name.len > 0 {
					unsafe { spec.source_name.free() }
				}
				unsafe {
					mut args := spec.args
					for j in 0 .. args.len {
						if args[j].len > 0 {
							args[j].free()
						}
					}
					args.clear()
					if args.cap > 0 {
						args.free()
					}
				}
			}
		}
	}
	if items.cap > 0 {
		unsafe { items.free() }
	}
	items = []OwnedSourceSpec{}
}

fn clone_schema(s Schema) Schema {
	mut fields := []FieldSpec{cap: s.fields.len}
	for i in 0 .. s.fields.len {
		f := s.fields[i]
		fields << FieldSpec{
			key:        own_str(f.key)
			value_type: f.value_type
			required:   f.required
			sensitive:  f.sensitive
			has_min:    f.has_min
			min_val:    f.min_val
			has_max:    f.has_max
			max_val:    f.max_val
			non_empty:  f.non_empty
		}
	}
	return Schema{
		fields:         fields
		allow_unknown:  s.allow_unknown
		max_violations: s.max_violations
	}
}

fn free_owned_schema(mut s Schema) {
	for i in 0 .. s.fields.len {
		if s.fields[i].key.len > 0 {
			unsafe { s.fields[i].key.free() }
		}
	}
	if s.fields.cap > 0 {
		unsafe { s.fields.free() }
	}
	s = Schema{}
}
