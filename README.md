# claude-code-hooks

Tiny, tested [hooks](https://code.claude.com/docs/en/hooks) for Claude Code. Each hook is one bash file of about 20 lines that you can read in 30 seconds. They need no jq, no Python and no install script: copy a file, add a few lines to `settings.json`, done.

[![tests](https://github.com/Vobank/claude-code-hooks/actions/workflows/test.yml/badge.svg)](https://github.com/Vobank/claude-code-hooks/actions/workflows/test.yml)
![bash only](https://img.shields.io/badge/deps-bash%20only-3fb950)
![license](https://img.shields.io/badge/license-MIT-blue)

| Hook | Runs on | What it does |
|---|---|---|
| [`guard.sh`](hooks/guard.sh) | `PreToolUse` (Bash) | Refuses `rm -rf ~`, force pushes, `git reset --hard`, `git checkout -- .`, `curl … \| sh`, `DROP TABLE` and raw disk writes, and tells Claude why. |
| [`protect-secrets.sh`](hooks/protect-secrets.sh) | `PreToolUse` (Read, Edit, Write, Grep, Bash) | Keeps Claude out of `.env`, private keys and credential files: no reading, no printing, no editing. `.env.example` stays open. |
| [`keep-going.sh`](hooks/keep-going.sh) | `Stop` | Claude keeps working until every box in `TODO.md` is ticked, with at most 30 pushes per session. |
| [`tests-before-stop.sh`](hooks/tests-before-stop.sh) | `Stop` | Claude may only say "Done" when your tests pass. Runs them once per change and hands Claude the failing lines. |

![guard.sh blocking rm -rf ~ and allowing rm -rf ./build](assets/guard.png)

## Install (2 minutes)

From your project folder:

```bash
mkdir -p .claude/hooks
curl -fsSL https://raw.githubusercontent.com/Vobank/claude-code-hooks/main/hooks/guard.sh -o .claude/hooks/guard.sh
curl -fsSL https://raw.githubusercontent.com/Vobank/claude-code-hooks/main/hooks/protect-secrets.sh -o .claude/hooks/protect-secrets.sh
curl -fsSL https://raw.githubusercontent.com/Vobank/claude-code-hooks/main/hooks/keep-going.sh -o .claude/hooks/keep-going.sh
curl -fsSL https://raw.githubusercontent.com/Vobank/claude-code-hooks/main/hooks/tests-before-stop.sh -o .claude/hooks/tests-before-stop.sh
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
      }
    ],
    "Stop": [
      {
        "hooks": [
          { "type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/keep-going.sh\"" },
          { "type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/tests-before-stop.sh\"" }
        ]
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

## Tests

```bash
bash tests/run.sh
```

The tests feed each hook the same JSON that Claude Code sends and check what comes back: 50 commands for `guard.sh`, 36 file names and commands for `protect-secrets.sh` (blocked and allowed) and the stop rules for `keep-going.sh` and `tests-before-stop.sh`. They run on every push on Linux, macOS (bash 3.2) and Windows (Git Bash).

## More hooks

Next on the list: a desktop notification when a long task ends, and a hook that keeps Claude inside the project folder. Have an idea? [Open a hook idea](https://github.com/Vobank/claude-code-hooks/issues/new?template=hook-idea.yml). If a hook saved you once, a star helps other people find it.

If you want the whole loop, plan first, test every step, a second agent reviewing the work and a stop at your usage limit, that is [Autopilot for Claude Code](https://github.com/Vobank/claude-code-autopilot).

Made by [Volodymyr Babaikin](https://github.com/Vobank). Claude helped write the code. MIT license.
