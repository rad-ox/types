#!/usr/bin/env bash
# Candidate upstream hook. Runner must install pinned V and DRIFT first.
set -euo pipefail
export V_C_ERROR_BUG_REPORT_DISABLED=1
cd "$(dirname "$0")/.."
: "${DRIFT_EVENTS_DIR:?trusted runner must set events directory}"
: "${DRIFT_RESOLVED:?trusted runner must export resolved views}"
sha256sum -c --quiet bridges/drift_v/PROVENANCE.sha256
mkdir -p "$PWD/.build/vmodules"
ln -sfn "$PWD" "$PWD/.build/vmodules/base"
export DRIFT_EVENTS="$DRIFT_EVENTS_DIR"
VJOBS=1 VMODULES="$PWD/.build/vmodules:$PWD/bridges" v -W -gc none test drift_tests
