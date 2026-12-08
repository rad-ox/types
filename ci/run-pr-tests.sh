#!/usr/bin/env bash
# Candidate upstream hook. Runner must install pinned V, DRIFT and bridge first.
set -euo pipefail
export V_C_ERROR_BUG_REPORT_DISABLED=1
cd "$(dirname "$0")/.."
: "${DRIFT_EVENTS_DIR:?trusted runner must set events directory}"
: "${DRIFT_RESOLVED:?trusted runner must export resolved views}"
[[ $(git -C .vendor/drift rev-parse HEAD) == "$(cat .drift-revision)" ]]
export DRIFT_EVENTS="$DRIFT_EVENTS_DIR"
v -path "$PWD/.vendor/drift/bridges/v|@vlib|@vmodules|$PWD" test drift_tests
