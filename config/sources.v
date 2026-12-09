module config

import os
import base.errors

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

fn read_source_spec(spec SourceSpec) !RawEntries {
	return match spec {
		MemorySource { spec.read_all() }
		FileSource { spec.read_all() }
		EnvSource { spec.read_all() }
		ArgsSource { spec.read_all() }
	}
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
