#!/usr/bin/env bash
# Stop hook: Claude keeps working while TODO.md has unchecked items.
input=$(cat)
todo="${CLAUDE_PROJECT_DIR:-.}/TODO.md"
[ -f "$todo" ] || exit 0                                  # no TODO.md: stop as usual

open=$(grep -c '^[[:space:]]*- \[ \]' "$todo")
[ "$open" -gt 0 ] || exit 0                               # all ticked: stop

# Safety valve: at most 30 forced continues per session.
sid=$(printf '%s' "$input" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
counter="${TMPDIR:-/tmp}/keep-going-${sid:-none}"
n=$(( $(cat "$counter" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$counter"
[ "$n" -le 30 ] || exit 0

next=$(grep -m1 '^[[:space:]]*- \[ \]' "$todo" | sed 's/^[[:space:]]*- \[ \] //')
next=${next//\\/\\\\}; next=${next//\"/\\\"}
cat <<JSON
{"decision": "block", "reason": "TODO.md still has $open unchecked item(s). Next: $next. Do it, run the tests, then tick it. If an item is truly blocked, mark it - [!] with the reason and move on."}
JSON
