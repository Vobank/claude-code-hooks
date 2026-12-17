#!/usr/bin/env bash
# PreToolUse hook: refuses a few Bash commands you almost never want an agent to run.
# A seatbelt, not a sandbox: a determined script can still get around it.
input=$(cat | tr '\n' ' ')
cmd=$(printf '%s' "$input" | sed -nE 's/.*"command"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)".*/\1/p')
[ -n "$cmd" ] || exit 0                                   # not a Bash call: no opinion
rules=(
  'rm[[:space:]]+(-[a-z-]*[[:space:]]+)*-[a-z]*r[a-z]*[[:space:]]+(-[a-z-]*[[:space:]]+)*(/|~/?|\$HOME/?|\*|\.|\.\.)([[:space:];&|)]|$) ## recursive delete of /, ~, ., .. or *'
  'git[[:space:]]+push[[:space:]](.*[[:space:]])?(--force|-f)([[:space:]]|$) ## force push (use --force-with-lease, and only if the user asked)'
  'git[[:space:]]+reset[[:space:]]+(.*[[:space:]])?--hard ## git reset --hard throws away uncommitted work'
  'git[[:space:]]+clean[[:space:]]+(-[a-z]*[[:space:]]+)*-[a-z]*f ## git clean deletes untracked files'
  '(curl|wget)[^|;&]*\|[[:space:]]*(sudo[[:space:]]+)?(ba|z)?sh([[:space:]]|$) ## piping a download straight into a shell'
  '(drop|truncate)[[:space:]]+(table|database|schema) ## dropping or truncating a table'
  '(^|[[:space:];&|])(mkfs(\.[a-z0-9]+)?|dd[[:space:]].*of=/dev/) ## writing to a raw disk'
  'git[[:space:]]+(checkout[[:space:]]+([^-[:space:]][^[:space:]]*[[:space:]]+)?(--[[:space:]]+)?|restore[[:space:]]+((-W|--worktree)[[:space:]]+)?)(\.|\*|:/)([[:space:];&|)]|$) ## discarding uncommitted changes in every file'
)
# Optional: start a rule with 'ask ## ' to get a confirmation prompt instead of a refusal.
for rule in "${rules[@]}"; do
  decision=deny verb=blocked tail='If it is really needed, stop and ask the user to run it.'
  [ "${rule%% ## *}" = ask ] && { rule=${rule#ask ## } decision=ask verb=flagged tail='Allow it only if you meant it.'; }
  if printf '%s' "$cmd" | grep -Eiq -- "${rule%% ## *}"; then
    printf '{"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "%s", "permissionDecisionReason": "guard.sh %s this: %s. %s"}}\n' "$decision" "$verb" "${rule##* ## }" "$tail"
    exit 0
  fi
done
exit 0
