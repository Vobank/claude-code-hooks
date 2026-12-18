#!/usr/bin/env bash
# PreToolUse hook (Bash): shell commands may write and delete only inside the project folder (and temp folders).
# Claude Code can keep its file tools inside the project by itself (permissions.blockWritesOutsideWorkingDirectories);
# that switch does not cover the shell. A seatbelt, not a sandbox: a script or a variable can still write anywhere.
input=$(cat | tr '\r\n' '  ')
cmd=$(printf '%s' "$input" | sed -nE 's/.*"command"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)".*/\1/p' | sed -e 's/\\"/"/g' -e 's/\\\\/\\/g')
[ -n "$cmd" ] || exit 0
set -f
norm() {   # P: the path $1 made absolute (against $dir), with ~, $HOME, . and .. resolved; /c/ and C:\ as c:/
  local p="$1" out="" seg lead="" IFS=/
  p="${p//\"/}"; p="${p//\'/}"
  # shellcheck disable=SC2088  # a literal ~ from the command
  case "$p" in "~"|"~/"*) p="$HOME${p#\~}" ;; esac
  local PWD="$dir"   # in the command, $PWD is where that command runs (after its cd), not where this hook runs
  for v in HOME PWD CLAUDE_PROJECT_DIR; do   # the variables whose place is known
    case "$p" in "\$$v"|"\$$v/"*) p="${!v:-$dir}${p#\$$v}" ;; "\${$v}"|"\${$v}/"*) p="${!v:-$dir}${p#\$\{$v\}}" ;; esac
  done
  case "$p" in *'$'*|*'`'*|*'*'*) return 1 ;; esac          # a variable or a pattern: no way to tell where it points
  p="${p//\\//}"
  case "$p" in /cygdrive/[A-Za-z]/*) p="${p:10:1}:${p:11}" ;; /[A-Za-z]/*|/[A-Za-z]) p="${p:1:1}:${p:2}" ;; esac
  case "$p" in /*|[A-Za-z]:*) ;; *) p="$dir/$p" ;; esac
  case "$p" in [A-Za-z]:*) lead=$(printf '%s' "${p:0:2}" | tr 'A-Z' 'a-z'); p="${p:2}" ;; esac
  for seg in $p; do case "$seg" in ''|.) ;; ..) out="${out%/*}" ;; *) out="$out/$seg" ;; esac; done
  P="$lead${out:-/}"; [ -z "$lead" ] || P=$(printf '%s' "$P" | tr 'A-Z' 'a-z')
  return 0
}
dir="${CLAUDE_PROJECT_DIR:-$PWD}"; norm "$dir"; root="$P"; dir="$root"
allowed=("$root" /tmp /private/tmp /var/tmp /dev/null /dev/stdout /dev/stderr /dev/tty)
[ -n "${TMPDIR:-}" ] && norm "$TMPDIR" && allowed+=("$P")
IFS=':;' read -ra extra <<< "${CLAUDE_EXTRA_DIRS:-}"; for e in "${extra[@]}"; do [ -n "$e" ] && norm "$e" && allowed+=("$P"); done
say() {   # say deny|ask <why>
  local why="$2" r="$root"; why="${why//\\/\\\\}"; why="${why//\"/\\\"}"; r="${r//\"/\\\"}"
  printf '{"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "%s", "permissionDecisionReason": "stay-in-project.sh: %s. Work inside the project (%s); if the task needs that place, ask the user."}}\n' "$1" "$why" "$r"
  exit 0
}
check() {   # check <word> <what it is>: a write target must be inside the project or an allowed folder
  local a
  norm "$1" || { unknown="$2 $1"; return 0; }
  for a in "${allowed[@]}"; do case "$P/" in "$a"/*) return 0 ;; esac; done
  say deny "$2 $1 is outside the project"
}
unknown=""
# one simple command per line; redirections as separate words
sep=$(printf '\001')   # BSD sed (macOS) has no \n in a replacement: split on a control character, then tr
segs=$(printf '%s' "$cmd" | sed -E -e 's/[0-9&]*>>?[[:space:]]*/ > /g' -e "s/(&&|\\|\\||[;|&()])/$sep/g" | tr '\001' '\n')
while IFS= read -r seg; do
  read -ra w <<< "$seg"; [ "${#w[@]}" -gt 0 ] || continue
  i=0; while [ "$i" -lt "${#w[@]}" ]; do [ "${w[$i]}" = ">" ] && check "${w[$((i + 1))]:-}" "writing to"; i=$((i + 1)); done
  k=0; while [[ ${w[$k]:-} =~ ^([A-Za-z_][A-Za-z0-9_]*=.*|sudo|env|command|nohup|time|nice)$ ]]; do k=$((k + 1)); done
  verb="${w[$k]:-}"; verb="${verb##*/}"; args=(); last=""; skip=0
  for a in "${w[@]:$((k + 1))}"; do
    [ "$skip" = 1 ] && { skip=0; continue; }
    case "$a" in ">") skip=1; continue ;; -*|"") continue ;; esac
    a="${a//\"/}"; a="${a//\'/}"; args+=("$a"); last="$a"
  done
  case "$verb" in
    cd) [ -n "$last" ] || last="$HOME"; check "$last" "cd to"; norm "$last" && dir="$P" ;;
    chmod|chown|chgrp) for a in "${args[@]:1}"; do check "$a" "$verb"; done ;;   # the first word is the mode or the owner
    rm|rmdir|touch|mkdir|tee|truncate|shred|unlink) for a in "${args[@]}"; do check "$a" "$verb"; done ;;
    cp|mv|ln|rsync|install) [ "${#args[@]}" -ge 2 ] && check "$last" "$verb into" ;;
    dd) for a in "${args[@]}"; do case "$a" in of=*) check "${a#of=}" "dd writing to" ;; esac; done ;;
  esac
done <<< "$segs"
[ -n "$unknown" ] && say ask "cannot tell where $unknown points (a variable or a pattern)"
exit 0
