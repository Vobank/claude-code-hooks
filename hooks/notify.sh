#!/usr/bin/env bash
# Notification/Stop hook: tells you when Claude Code needs you or is done, on this computer
# and, if CLAUDE_NTFY_TOPIC is set, on your phone (ntfy.sh). Never blocks, never fails Claude.
input=$(cat | tr '\r\n' '  ')
soh=$(printf '\001')
field() {   # the JSON string value of key $1: unescaped, one line, at most 150 characters
  local v
  v=$(printf '%s' "$input" | sed -nE 's/.*"'"$1"'"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)".*/\1/p' |
    sed -e "s/\\\\\\\\/$soh/g" -e 's/\\[nrt]/ /g' -e 's/\\"/"/g' -e "s/$soh/\\\\/g")
  printf '%s' "${v:0:150}"
}
msg=$(field message)
case "$(field hook_event_name):$(field notification_type)" in
  Notification:auth_*|Notification:elicitation_complete|Notification:elicitation_response) exit 0 ;;
  Notification:permission_prompt) title='Claude Code needs your OK' ;;
  Notification:idle_prompt)       title='Claude Code is waiting for you' ;;
  Notification:*)                 title='Claude Code' ;;
  Stop:*) title='Claude Code is done'; msg=$(field last_assistant_message) ;;
  *) exit 0 ;;
esac
project=$(field cwd); project=${project%[/\\]}; project=${project##*[/\\]}
[ -n "$project" ] && title="$title ($project)"
msg=${msg:-$title}

if [ -n "${CLAUDE_NTFY_TOPIC:-}" ]; then   # --data-raw: a message that starts with @ is text, not a file to upload
  curl -sS -m 10 -H "Title: $title" -H 'Tags: robot' --data-raw "$msg" \
    "${CLAUDE_NTFY_SERVER:-https://ntfy.sh}/$CLAUDE_NTFY_TOPIC" >/dev/null 2>&1
fi
[ "${CLAUDE_NOTIFY_DESKTOP:-1}" = 0 ] && exit 0
case "$(uname -s)" in   # title and text go in as arguments or variables, never into code, so nothing needs quoting
  Darwin) osascript -e 'on run a' -e 'display notification (item 2 of a) with title (item 1 of a)' -e 'end run' \
            "$title" "$msg" >/dev/null 2>&1 ;;
  Linux)  command -v notify-send >/dev/null 2>&1 && notify-send -a 'Claude Code' -- "$title" "$msg" >/dev/null 2>&1 ;;
  MINGW*|MSYS*|CYGWIN*) CN_TITLE=$title CN_MSG=$msg powershell.exe -NoProfile -NonInteractive -Command \
    'Add-Type -AssemblyName System.Windows.Forms; $n = New-Object System.Windows.Forms.NotifyIcon; $n.Icon = [System.Drawing.SystemIcons]::Information; $n.Visible = $true; $n.ShowBalloonTip(8000, $env:CN_TITLE, $env:CN_MSG, "None"); Start-Sleep 9; $n.Dispose()' \
    </dev/null >/dev/null 2>&1 ;;
esac
exit 0
