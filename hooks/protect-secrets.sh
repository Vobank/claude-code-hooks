#!/usr/bin/env bash
# PreToolUse hook: keeps Claude out of secret files: .env, private keys, credentials.
# Reading, editing or naming one in a shell command is refused. Templates like .env.example stay open.
set -f                                                   # never expand * from the command
input=$(cat | tr '\n' ' ')
get() { printf '%s' "$input" | sed -nE 's/.*"'"$1"'"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)".*/\1/p'; }
text="$(get file_path) $(get notebook_path) $(get path) $(get command)"
text=$(printf '%s' "$text" | sed -e 's/\\\\/\//g' -e 's/\\"//g' -e "s/[\"']//g" | tr ';|&<>()' '       ')
secret='^(\.env(\.[[:alnum:]_.-]+)?|.+\.(pem|key|p12|pfx|jks|keystore)|id_(rsa|dsa|ecdsa|ed25519)|\.netrc|\.pgpass|credentials(\.json)?)$'
template='^\.env\.(example|sample|template|dist|defaults?)$'
for word in $text; do
  name=${word##*=}; name=${name##*/}                     # --env-file=.env and /a/b/.env -> .env
  printf '%s' "$name" | grep -Eiq -- "$secret" || continue
  printf '%s' "$name" | grep -Eiq -- "$template" && continue
  printf '{"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": "protect-secrets.sh blocked this: %s looks like a secret file. Do not read, print or change it. If a value is needed, ask the user; for the format, use .env.example."}}\n' "$name"
  exit 0
done
exit 0
