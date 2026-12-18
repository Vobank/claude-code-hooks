# claude-code-hooks

Tiny, tested [hooks](https://code.claude.com/docs/en/hooks) for Claude Code. Each hook is one bash file of 20 to 65 lines that you can read in a minute or two. They need no jq, no Python and no install script: copy a file, add a few lines to `settings.json`, done.

[![tests](https://github.com/Vobank/claude-code-hooks/actions/workflows/test.yml/badge.svg)](https://github.com/Vobank/claude-code-hooks/actions/workflows/test.yml)
![bash only](https://img.shields.io/badge/deps-bash%20only-3fb950)
![license](https://img.shields.io/badge/license-MIT-blue)

| Hook | Runs on | What it does |
|---|---|---|
| [`guard.sh`](hooks/guard.sh) | `PreToolUse` (Bash) | Refuses `rm -rf ~`, force pushes, `git reset --hard`, `git checkout -- .`, `curl … \| sh`, `DROP TABLE` and raw disk writes, and tells Claude why. |
| [`protect-secrets.sh`](hooks/protect-secrets.sh) | `PreToolUse` (Read, Edit, Write, Grep, Bash) | Keeps Claude out of `.env`, private keys and credential files: no reading, no printing, no editing. `.env.example` stays open. |
| [`keep-going.sh`](hooks/keep-going.sh) | `Stop` | Claude keeps working until every box in `TODO.md` is ticked, with at most 30 pushes per session. |
| [`tests-before-stop.sh`](hooks/tests-before-stop.sh) | `Stop` | Claude may only say "Done" when your tests pass. Runs them once per change and hands Claude the failing lines. |
| [`stay-in-project.sh`](hooks/stay-in-project.sh) | `PreToolUse` | Shell commands may write and delete only inside the project (and temp folders): `rm -rf ../other`, `cp x ~/`, `> /etc/hosts`, `cd ..` are refused. The file tools have a built-in switch for that; the shell does not. |
| [`notify.sh`](hooks/notify.sh) | `Notification` | Tells you when Claude needs your OK or is waiting for you: a desktop notification on macOS, Linux and Windows, and on your phone if you want. |

![guard.sh blocking rm -rf ~ and allowing rm -rf ./build](assets/guard.png)

## Install (2 minutes)

From your project folder:

```bash
mkdir -p .claude/hooks
curl -fsSL https://raw.githubusercontent.com/Vobank/claude-code-hooks/main/hooks/guard.sh -o .claude/hooks/guard.sh
curl -fsSL https://raw.githubusercontent.com/Vobank/claude-code-hooks/main/hooks/protect-secrets.sh -o .claude/hooks/protect-secrets.sh
curl -fsSL https://raw.githubusercontent.com/Vobank/claude-code-hooks/main/hooks/keep-going.sh -o .claude/hooks/keep-going.sh
curl -fsSL https://raw.githubusercontent.com/Vobank/claude-code-hooks/main/hooks/tests-before-stop.sh -o .claude/hooks/tests-before-stop.sh
curl -fsSL https://raw.githubusercontent.com/Vobank/claude-code-hooks/main/hooks/notify.sh -o .claude/hooks/notify.sh
curl -fsSL https://raw.githubusercontent.com/Vobank/claude-code-hooks/main/hooks/stay-in-project.sh -o .claude/hooks/stay-in-project.sh
```

Then add the hooks you want to `.claude/settings.json` (the full file is in [`settings.example.json`](settings.example.json)):

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [{ "type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/guard.sh\"" }]
      },
      {
        "matcher": "Read|Edit|MultiEdit|Write|NotebookEdit|Grep|Bash",
        "hooks": [{ "type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/protect-secrets.sh\"" }]
      },
      {
        "matcher": "Bash",
        "hooks": [{ "type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/stay-in-project.sh\"" }]
      }
    ],
    "Stop": [
      {
        "hooks": [
          { "type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/keep-going.sh\"" },
          { "type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/tests-before-stop.sh\"" }
        ]
      }
    ],
    "Notification": [
      {
        "hooks": [{ "type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/notify.sh\"", "async": true }]
      }
    ]
  }
}
```

Restart Claude Code, and `/hooks` lists them.

On Windows, install [Git for Windows](https://git-scm.com/downloads/win). Without it Claude Code runs commands through its PowerShell tool instead of Bash: the hooks need bash to run, and `guard.sh` only watches the Bash tool.

## guard.sh

Before Claude runs a Bash command, the hook checks it against eight rules. A match ends the call with `"permissionDecision": "deny"` and a reason that Claude reads, so it can choose a safer way or ask you.

| Blocked | Still allowed |
|---|---|
| `rm -rf /`, `rm -rf ~`, `rm -rf $HOME`, `rm -fr *`, `rm -rf .` | `rm -rf ./build`, `rm -rf node_modules`, `rm -rf ~/projects/old` |
| `git push --force`, `git push -f` | `git push --force-with-lease` |
| `git reset --hard` | `git reset --soft HEAD~1` |
| `git clean -fd` | `git clean -n` |
| `curl … \| sh`, `wget … \| sudo bash` | `curl … -o install.sh` |
| `DROP TABLE`, `TRUNCATE TABLE` | everything else in SQL |
| `mkfs`, `dd … of=/dev/sda` | `dd if=a.img of=b.img` |
| `git checkout -- .`, `git restore .` | `git restore --staged .`, `git checkout ./one-file.py` |

It is a seatbelt, not a sandbox. It reads the command text, so a script that builds the command at run time, or a file Claude writes and then runs, can get past it. It can also be too strict: `echo "never run git reset --hard" >> notes.md` is blocked too. Claude sees the reason and moves on. For a real boundary, run Claude Code in a container.

Want to allow something? Delete its line from the `rules` list. Want to block more? Add a line: `'regex ## reason'`.

Rather be asked than refused? Start a rule with `ask ## `, for example `'ask ## git[[:space:]]+reset… ## …'`. Claude Code then shows you a confirmation prompt with the reason. In a `-p` run, where nobody can answer, Claude Code refuses the call, so unattended runs stay safe. Rules are hard by default, because the hook exists for runs you are not watching.

Rule 8 (`git checkout -- .` / `git restore .`) came from Alex Morgan and Yorozuya IT in the comments on the article, and the `ask` option from Nilesh Sharma. Thank you.

The full write-up, with what it does not catch: [article](https://dev.to/vobank/never-let-your-ai-agent-run-these-7-commands-a-22-line-claude-code-hook-stops-them-21og)

## protect-secrets.sh

Before Claude reads, edits or greps a file, or runs a shell command, the hook looks at every path and word in the call. If one is a secret file, the call is refused and Claude is told to ask you for the value instead.

| Refused | Still open |
|---|---|
| `.env`, `.env.local`, `.env.production`, any `.env.*` | `.env.example`, `.env.sample`, `.env.template`, `.env.dist` |
| private keys: `id_rsa`, `id_ed25519`, `*.pem`, `*.key`, `*.p12`, `*.pfx` | public keys: `id_rsa.pub` |
| `~/.aws/credentials`, `credentials.json`, `.netrc`, `.pgpass` | `src/credentials_form.tsx` and other code |
| `cat .env`, `grep KEY .env.local`, `cp ~/.ssh/id_rsa …`, `--env-file=.env` | `npm test`, `process.env.API_KEY` in code |

Limits, so you know what you get: it matches file names, so a secret in a file with an ordinary name is not caught, and `env` or `printenv` can still print variables that are already loaded. It is strict on purpose: even `cp .env.example .env` is refused, because it names `.env`. Do that step yourself. Claude Code's own `permissions.deny` rules (for example `Read(./.env)`) work well next to it.

The full write-up: [article](https://dev.to/vobank/your-ai-agent-can-read-your-env-an-18-line-claude-code-hook-stops-it-3542)

## keep-going.sh

Claude Code often says "Done!" while half the plan is still open. This hook runs every time Claude tries to stop. If `TODO.md` still has `- [ ]` items, it blocks the stop and names the next item: "Do it, run the tests, then tick it." When everything is ticked, Claude stops as usual. Items marked `- [!]` count as blocked and are skipped. After 30 forced continues in one session, it lets Claude stop, so a stuck task can't loop forever.

The whole idea, line by line: [article](https://dev.to/vobank/a-20-line-stop-hook-that-keeps-claude-code-working-until-your-todomd-is-done-547h) · [2-minute video](https://youtu.be/m8YXWDQIuts)

## tests-before-stop.sh

"Done!" is cheap. "Done, and the tests pass" is what you wanted. Every time Claude tries to stop, this hook runs your tests. Green: Claude stops. Red: the stop is blocked and Claude gets the last 25 lines of the output with "Fix them, run them again, then finish."

- **Which tests:** `npm test` if `package.json` has a test script, then `go test ./...`, `cargo test`, `make test`, or `pytest` in a Python project. Set `CLAUDE_TEST_CMD` to use anything else, for example `CLAUDE_TEST_CMD="pnpm vitest run"`.
- **Not on every stop:** it keeps a fingerprint of your changes (git diff plus new files) and skips the run when nothing changed since the last green run.
- **Can't loop forever:** after 5 failed runs in one session it lets Claude stop, so a test that can't be fixed doesn't burn your whole limit.
- **Slow suites:** runs are capped at 10 minutes (`CLAUDE_TEST_TIMEOUT`, in seconds; needs `timeout`, which macOS lacks by default). If your full suite takes longer, point `CLAUDE_TEST_CMD` at the fast part.

It pairs well with `keep-going.sh`: one makes Claude finish the list, the other makes sure the finished list actually works.

The full write-up, with what it can't protect you from: [article](https://dev.to/vobank/claude-code-said-done-the-tests-said-otherwise-a-32-line-hook-that-settles-it-12b6) · [6-second Short](https://youtube.com/shorts/AyIFnoeB204)

## notify.sh

You ask Claude for something, go make tea, and Claude sits there waiting for your OK on step one. This hook tells you, on your screen and, if you want, on your phone.

- **When:** Claude needs your OK for a tool (in the terminal, Claude Code sends this once the prompt has waited about 6 seconds), and Claude has finished and you haven't typed for about 60 seconds. Sign-in and MCP bookkeeping notifications stay quiet. The title names the project, so with three sessions open you know which one wants you.
- **Desktop:** `notify-send` on Linux, `osascript` on macOS, a Windows notification through PowerShell (Git Bash). The title and text reach them as arguments or environment variables and are never pasted into code, so a message with quotes or `$( )` in it is shown, never run.
- **Phone:** install the free [ntfy](https://ntfy.sh) app, subscribe to a long random topic name (`openssl rand -hex 12` makes one) and give the hook the same name. Nothing leaves your computer while `CLAUDE_NTFY_TOPIC` is unset. Anyone who knows the topic can read what is posted to it on ntfy.sh, so treat it like a password, or point `CLAUDE_NTFY_SERVER` at your own ntfy server. The text is at most 150 characters.
- **Never in the way:** `"async": true` lets Claude carry on without waiting for it, and the hook always exits 0.

Notifications are personal, so the hook fits best in your user settings, `~/.claude/settings.json`, where it works in every project and your topic stays out of git:

```bash
mkdir -p ~/.claude/hooks
curl -fsSL https://raw.githubusercontent.com/Vobank/claude-code-hooks/main/hooks/notify.sh -o ~/.claude/hooks/notify.sh
```

```json
{
  "hooks": {
    "Notification": [
      {
        "hooks": [{ "type": "command", "command": "CLAUDE_NTFY_TOPIC=your-long-random-topic bash \"$HOME/.claude/hooks/notify.sh\"", "async": true }]
      }
    ]
  }
}
```

Want a ping the second Claude stops? Add the same command under `Stop` too, but not together with `keep-going.sh` or `tests-before-stop.sh`: `Stop` fires on every attempt, also on the ones another hook then blocks, so you would hear "done" while Claude keeps working. The 60-second "waiting for you" only comes when Claude really is waiting.

Limits: on macOS the notification comes from Script Editor, and if Script Editor has no notification permission nothing appears (System Settings, Notifications). `notify-send` needs a desktop, so over SSH, in containers and in WSL use the phone.

## stay-in-project.sh

Claude Code already keeps its **file tools** inside your project if you ask it to: two settings, no hook needed.

```json
{
  "permissions": {
    "blockReadsOutsideWorkingDirectories": true,
    "blockWritesOutsideWorkingDirectories": true
  }
}
```

They do not cover the **shell**. Claude Code's Bash sandbox does, but it is off until you turn it on, and it runs on
macOS, Linux and WSL2, not on Windows itself. This hook closes the gap for the commands that change things: before a Bash command runs, it finds where it writes and deletes, and refuses
anything outside the project.

- **What it reads:** redirections (`>`, `>>`, `2>`), `rm`, `rmdir`, `touch`, `mkdir`, `tee`, `truncate`, `shred`,
  `unlink`, `chmod`/`chown`/`chgrp` targets, the destination of `cp`, `mv`, `ln`, `rsync`, `install`, `dd of=`, and
  `cd` (a later `rm -rf ../x` is judged from where that `cd` went).
- **Paths it understands:** relative paths and `..`, `~`, `$HOME`, `$PWD` and `$CLAUDE_PROJECT_DIR`, quoted paths,
  and Windows spellings (`C:\Users\me\proj` and `/c/Users/me/proj` are the same folder).
- **Always allowed:** the project, `/tmp`, `/var/tmp`, `$TMPDIR` and `/dev/null`. More folders:
  `CLAUDE_EXTRA_DIRS=/path/one:/path/two`.
- **Behind another variable or a pattern** (`rm -rf $OUT`, `rm build/*`): it cannot know, so it asks you. A headless
  run (`-p`) treats that as no.
- **Reads** are not its business: `cat /etc/hosts` passes (the read setting above covers the file tools).

Limits: it matches the command text, not what a program does. A script, `find -exec`, `python -c` or a variable can
still write anywhere, and a commit message with a `;` before `rm -rf /` reads as a command and is refused. For a
real boundary, run Claude Code in a container or a virtual machine.

## Tests

```bash
bash tests/run.sh
```

The tests feed each hook the same JSON that Claude Code sends and check what comes back: 50 commands for `guard.sh`, 36 file names and commands for `protect-secrets.sh` (blocked and allowed) the stop rules for `keep-going.sh` and `tests-before-stop.sh`, what `notify.sh` sends where (with stand-ins for `notify-send`, `osascript`, PowerShell and `curl`; on the macOS and Windows runners the real notification command runs as well), and 40 commands for `stay-in-project.sh` (inside and outside, `~`, `..`, `cd`, variables, Windows paths). They run on every push on Linux, macOS (bash 3.2) and Windows (Git Bash).

## More hooks

Have an idea? [Open a hook idea](https://github.com/Vobank/claude-code-hooks/issues/new?template=hook-idea.yml). If a hook saved you once, a star helps other people find it.

If you want the whole loop, plan first, test every step, a second agent reviewing the work and a stop at your usage limit, that is [Autopilot for Claude Code](https://github.com/Vobank/claude-code-autopilot).

Made by [Volodymyr Babaikin](https://github.com/Vobank). Claude helped write the code. MIT license.
