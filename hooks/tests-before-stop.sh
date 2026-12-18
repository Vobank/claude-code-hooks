#!/usr/bin/env bash
# Stop hook: Claude may only stop when the project's tests pass.
# Runs the tests once per change; on failure Claude gets the last lines and keeps working.
max_fails=5                                               # then let it stop anyway, so it can't loop forever
input=$(cat)
cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0
cmd=${CLAUDE_TEST_CMD:-}
if [ -z "$cmd" ]; then
  if [ -f package.json ] && grep -q '"test"[[:space:]]*:' package.json; then cmd='npm test --silent'
  elif [ -f go.mod ]; then cmd='go test ./...'
  elif [ -f Cargo.toml ]; then cmd='cargo test --quiet'
  elif [ -f Makefile ] && grep -q '^test:' Makefile; then cmd='make test'
  elif [ -n "$(ls pyproject.toml setup.py setup.cfg pytest.ini tox.ini 2>/dev/null)" ]; then
    for py in python3 python; do "$py" -c 'import pytest' 2>/dev/null && { cmd="$py -m pytest -q"; break; }; done
  fi
fi
[ -n "$cmd" ] || exit 0                                   # no tests found: stop as usual
sid=$(printf '%s' "$input" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
state="${TMPDIR:-/tmp}/tests-before-stop-${sid:-none}"
if git rev-parse --git-dir >/dev/null 2>&1; then          # fingerprint of every change, staged or not
  fp=$({ git diff HEAD; git ls-files -o --exclude-standard -z | xargs -0 cat; } 2>/dev/null | cksum)
else fp="$(date +%s)$RANDOM"; fi
[ "$fp" = "$(sed -n 1p "$state" 2>/dev/null)" ] && exit 0  # nothing changed since the last green run
t=$(command -v timeout || command -v gtimeout)
out=$($t ${t:+${CLAUDE_TEST_TIMEOUT:-600}} bash -c "$cmd" 2>&1) && { printf '%s\n0\n' "$fp" > "$state"; exit 0; }
prev=$(sed -n 2p "$state" 2>/dev/null); fails=$(( ${prev:-0} + 1 ))
printf '%s\n%s\n' "$(sed -n 1p "$state" 2>/dev/null)" "$fails" > "$state"
[ "$fails" -le "$max_fails" ] || exit 0
esc() { tr -d '\r' | tr '\t' ' ' | tr -d '\000-\010\013\014\016-\037' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | awk '{printf "%s\\n", $0}'; }
ecmd=$(printf '%s' "$cmd" | esc); ecmd=${ecmd%\\n}
etail=$(printf '%s\n' "$out" | tail -n 25 | esc)
printf '{"decision": "block", "reason": "The tests fail (%s, try %s of %s). Fix them, run them again, then finish. Last lines:\\n%s"}\n' "$ecmd" "$fails" "$max_fails" "$etail"
