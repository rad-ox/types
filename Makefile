SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c
export V_C_ERROR_BUG_REPORT_DISABLED := 1

# If bootstrapping a compiler archive, pin its SHA-256 in toolchain.lock, verify
# it before extraction, and remove .toolchain/v/AGENTS.md after unzipping.
V ?= $(or $(wildcard .toolchain/v/v),$(shell command -v v))
VLINT ?= $(shell command -v vlint)
DRIFT ?= $(shell command -v drift)
VERSION := $(shell sed -n "s/^[[:space:]]*version: '\(.*\)'$$/\1/p" v.mod)
EPOCH := $(shell git log -1 --format=%ct 2>/dev/null || date +%s)
OUT ?= .build/dist
BIN ?=
MODULE_DIRS := errors validate resources context clock config realtime
FMT_TARGETS := types.v $(wildcard *_test.v) $(MODULE_DIRS) examples

.PHONY: test fmt vet lsan lint check-imports ext-probe drift-check drift-gate bridge-provenance check package clean

test:
	V='$(V)' python3 tools/test.py

fmt:
	'$(V)' fmt -verify $(FMT_TARGETS)

vet:
	@out=$$(VMODULES="$$(dirname '$(CURDIR)')" '$(V)' vet $(FMT_TARGETS) 2>&1); \
	if [ -n "$$out" ]; then echo "$$out" >&2; exit 1; fi

# Compile and run every module test binary AND public example directly under
# -gc none + ASan/LSan/UBSan to verify 0 leaks without instrumenting vtest.
lsan:
	@mkdir -p .build/lsan
	@mapfile -t test_files < <(find . -maxdepth 2 \( -name '*_test.v' \) ! -path './drift_tests/*' ! -path './bridges/*' ! -path './.build/*' ! -path './.vendor/*' | sed 's|^\./||' | sort); \
	if [ "$${#test_files[@]}" -eq 0 ]; then echo "no *_test.v files found" >&2; exit 1; fi; \
	for f in "$${test_files[@]}"; do \
		slug="$${f%.v}"; \
		slug="$${slug//\//_}"; \
		out=".build/lsan/$$slug"; \
		echo "[lsan] $$f"; \
		VMODULES="$$(dirname '$(CURDIR)')" '$(V)' -nocache -skip-running -gc none -cc gcc -cflags '-O0 -fsanitize=address,leak,undefined' -o "$$out" "$$f"; \
		ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 LSAN_OPTIONS=exitcode=23 \
		UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 "$$out"; \
	done
	@echo "[lsan] examples/basic/main.v"
	@VMODULES="$$(dirname '$(CURDIR)')" '$(V)' -nocache -gc none -cc gcc -cflags '-O0 -fsanitize=address,leak,undefined' -o .build/lsan/example_basic examples/basic
	@ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 LSAN_OPTIONS=exitcode=23 \
		UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 .build/lsan/example_basic >/dev/null

# Verify external VMODULES consumer can import types and all 7 submodules cleanly.
ext-probe:
	@tmp=$$(mktemp -d); \
	trap 'rm -rf "$$tmp"' EXIT; \
	printf 'module main\nimport types\nimport types.errors\nimport types.validate\nimport types.resources\nimport types.context as tctx\nimport types.clock\nimport types.config\nimport types.realtime\nfn main() {\n\t_ = types.err_invalid_input\n\t_ = errors.Code.invalid_input\n\t_ = validate.err_validation_failed\n\t_ = resources.err_limit_exceeded\n\tbg := tctx.background()\n\t_ = bg.is_done()\n\t_ = clock.new_monotonic_clock()\n\t_ = config.err_missing_key\n\t_ = realtime.err_deadline_missed\n}\n' > "$$tmp/ext_probe.v"; \
	VMODULES="$$(dirname '$(CURDIR)')" '$(V)' -W -check "$$tmp/ext_probe.v"; \
	VMODULES="$$(dirname '$(CURDIR)')" '$(V)' -W -gc none -check "$$tmp/ext_probe.v"

lint:
	@test -n '$(VLINT)' || { echo 'vlint not found in PATH' >&2; exit 2; }
	'$(VLINT)' check-config --config vlint.toml .
	'$(VLINT)' --config vlint.toml .

check-imports:
	python3 tools/check_imports.py

drift-check:
	@test -n '$(DRIFT)' || { echo 'drift not found in PATH' >&2; exit 2; }
	'$(DRIFT)' check .drift

drift-gate:
	@test -n '$(DRIFT)' || { echo 'drift not found in PATH' >&2; exit 2; }
	@rm -rf .build/events .build/mut-events .build/resolved
	@mkdir -p .build/resolved .build/events .build/mut-events
	'$(DRIFT)' show .drift/contracts --as json --out .build/resolved >/dev/null
	'$(DRIFT)' mutants .drift/contracts --out .build/mutants.json >/dev/null
	VJOBS=1 VMODULES="$$(dirname '$(CURDIR)'):$(CURDIR)/bridges" DRIFT_CLI='$(DRIFT)' \
		DRIFT_RESOLVED=.build/resolved DRIFT_EVENTS=.build/events \
		DRIFT_MUTANTS=.build/mutants.json DRIFT_MUTATION_EVENTS=.build/mut-events \
		'$(V)' -W -gc none test drift_tests
	'$(DRIFT)' gate .drift/contracts --events .build/events \
		--mutants .build/mutants.json --mutation-events .build/mut-events --explain

bridge-provenance:
	sha256sum -c --quiet bridges/drift_v/PROVENANCE.sha256

check: check-imports ext-probe fmt vet test lsan lint drift-check drift-gate bridge-provenance

package:
	scripts/package.sh types '$(VERSION)' '$(EPOCH)' '$(OUT)' $(if $(BIN),'$(BIN)')

clean:
	rm -rf .build dist
