#!/usr/bin/env bash
#
# mayhem/test.sh — RUN this repo's OWN functional test suite (already built by mayhem/build.sh).
# exit 0 = pass. EDIT per repo. PATCH-grade oracle: after an agent patches the source, the grader
# rebuilds (build.sh) then runs this. DELETE this file if the repo has no meaningful tests.
#
# IMPORTANT:
#  * Must assert BEHAVIOR/OUTPUT, not just exit status. The oracle has to check asserted values /
#    golden-output diffs / known-answer results — so a PATCH that "fixes" a bug by making the program
#    exit(0) (or any no-op) FAILS here. Running inputs and checking only "exit 0 / didn't crash" is
#    NOT a functional test (it's trivially reward-hackable) — use the project's real assertion suite.
#  * Do NOT build here — mayhem/build.sh already compiled the test suite (with the project's normal
#    flags). This script only RUNS the pre-built tests and reports counts. If the test runner is
#    missing, that's a build.sh bug — fail loudly rather than silently rebuilding.
#  * REQUIRED OUTPUT — a CTRF (https://ctrf.io) summary so Mayhem/the PATCH grader reads the counts:
#      - writes a CTRF JSON report to ${CTRF_REPORT:-$SRC/ctrf-report.json}, and
#      - prints a one-line `CTRF {...}` marker to stdout (same JSON, compact).
#    Only `results.summary` (with tests/passed/failed/pending/skipped/other) is required.
#    Use the emit_ctrf helper below; it computes tests = passed+failed+skipped and sets the exit
#    code (0 iff failed==0). Map your framework's output to passed/failed/skipped.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"   # build parallelism; env-overridable, falls back to nproc (use -j"$MAYHEM_JOBS")
cd "$SRC"

# emit_ctrf <tool> <passed> <failed> [skipped] [pending] [other]
# Writes a CTRF report (file + stdout `CTRF {...}` marker) and returns non-zero iff failed>0.
emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

# Known-answer checks over upstream's own fixtures (tests/test_scripts, tests/test_files), run by the
# Godot template binary build.sh produced (the module's classes only exist inside the engine):
# GDScript 4.4 bytecode decompile -> recompile must give back the shipped .gdc byte-for-byte, the
# shipped .gd must compile to it, and .res -> .tres must hold the fixture's values and round-trip.
EXPECTED=20
GODOT="$SRC/mayhem/build/out/godot"
[ -x "$GODOT" ] || { echo "missing $GODOT — mayhem/build.sh did not build it" >&2; emit_ctrf gdre-known-answer 0 "$EXPECTED"; exit 1; }
LOG=$(mktemp)
( cd "$SRC/mayhem/build/out/fuzzproj" && timeout 600 "$GODOT" --headless --path . --script "$SRC/mayhem/test/gdre_test.gd" -- "$SRC" ) > "$LOG" 2>&1
grep '^RESULT ' "$LOG" || true
passed=$(grep -c '^RESULT [^ ]* PASS' "$LOG" || true)
failed=$(grep -c '^RESULT [^ ]* FAIL' "$LOG" || true)
missing=$(( EXPECTED - passed - failed ))
[ "$missing" -gt 0 ] && { echo "$missing check(s) never reported:" >&2; tail -40 "$LOG" >&2; failed=$(( failed + missing )); }
rm -f "$LOG"
emit_ctrf gdre-known-answer "$passed" "$failed"
