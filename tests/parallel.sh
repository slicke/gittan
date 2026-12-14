#!/bin/sh
# Runs every test of the test binary as a process of its own, JOBS at a
# time, each with a temporary folder (TMPDIR) of its own, so two tests
# never meet in /tmp. Prints the output of the tests that failed and a
# count, and exits 1 when one failed. make test calls it; see the
# Makefile for when it runs the tests in one process instead.
#
#   tests/parallel.sh tests/gittantests [JOBS]
set -u

if [ "${1:-}" = --one ]; then
  # One test: $2 is Suite.Test, RUN the run's folder.
  dir=$(mktemp -d "$RUN/t.XXXXXX") || exit 1
  # FPC's GetTempDir reads TEMP and TMP before TMPDIR: unset, so the
  # test's folder is the one used. Not set to it, since TestTempDirUtf8
  # sets TMPDIR and expects it to be read.
  unset TEMP TMP
  if TMPDIR="$dir/" "$BIN" --suite="$2" --format=plain > "$dir/out" 2>&1 &&
     grep -q '^Number of run tests: 1$' "$dir/out"; then
    : > "$dir/ok"
  fi
  echo "$2" > "$dir/name"
  exit 0
fi

BIN=$1
JOBS=${2:-}
[ -n "$JOBS" ] || JOBS=$(getconf _NPROCESSORS_ONLN 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)
TMP=${TMPDIR:-/tmp}
RUN=$(mktemp -d "${TMP%/}/gittan-tests.XXXXXX") || exit 1
export BIN RUN
trap 'rm -rf "$RUN"' EXIT
trap 'exit 130' INT TERM

"$BIN" --list | awk -F'"' '/<Suite /{s=$2} /<Test /{print s "." $2}' > "$RUN/list"
total=$(wc -l < "$RUN/list" | tr -d ' ')
if [ "$total" -eq 0 ]; then
  echo "$BIN --list named no tests" >&2
  exit 1
fi

start=$(date +%s)
xargs -P "$JOBS" -n 1 "$0" --one < "$RUN/list"
secs=$(( $(date +%s) - start ))

failed=0
for d in "$RUN"/t.*; do
  [ -e "$d/ok" ] && continue
  failed=$((failed + 1))
  echo "=== $(cat "$d/name" 2>/dev/null || echo "$d")"
  cat "$d/out" 2>/dev/null
done
ran=$(ls -d "$RUN"/t.* 2>/dev/null | wc -l | tr -d ' ')
if [ "$ran" -ne "$total" ]; then
  echo "$((total - ran)) of $total tests did not start" >&2
  failed=$((failed + total - ran))
fi

echo "$total tests in ${secs}s, $JOBS at a time: $failed failed"
[ "$failed" -eq 0 ]
