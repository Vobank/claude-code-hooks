# claude-code-hooks

Tiny, tested [hooks](https://code.claude.com/docs/en/hooks) for Claude Code. Each hook is one bash file of about 20 lines that you can read in 30 seconds. They need no jq, no Python and no install script: copy a file, add a few lines to `settings.json`, done.

[![tests](https://github.com/Vobank/claude-code-hooks/actions/workflows/test.yml/badge.svg)](https://github.com/Vobank/claude-code-hooks/actions/workflows/test.yml)
![bash only](https://img.shields.io/badge/deps-bash%20only-3fb950)
![license](https://img.shields.io/badge/license-MIT-blue)

| Hook | Runs on | What it does |
|---|---|---|
| [`guard.sh`](hooks/guard.sh) | `PreToolUse` (Bash) | Refuses `rm -rf ~`, force pushes, `git reset --hard`, `curl … \| sh`, `DROP TABLE` and raw disk writes, and tells Claude why. |
| [`keep-going.sh`](hooks/keep-going.sh) | `Stop` | Claude keeps working until every box in `TODO.md` is ticked, with at most 30 pushes per session. |

![guard.sh blocking rm -rf ~ and allowing rm -rf ./build](assets/guard.png)

## Install (2 minutes)

From your project folder:

```bash
mkdir -p .claude/hooks
curl -fsSL https://raw.githubusercontent.com/Vobank/claude-code-hooks/main/hooks/guard.sh -o .claude/hooks/guard.sh
curl -fsSL https://raw.githubusercontent.com/Vobank/claude-code-hooks/main/hooks/keep-going.sh -o .claude/hooks/keep-going.sh
```

Then add the hooks you want to `.claude/settings.json` (the full file is in [`settings.example.json`](settings.example.json)):

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [{ "type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/guard.sh\"" }]
      }
    ],
    "Stop": [
      {
        "hooks": [{ "type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/keep-going.sh\"" }]
      }
    ]
  }
}
```

Restart Claude Code, and `/hooks` lists them.

On Windows, install [Git for Windows](https://git-scm.com/downloads/win). Without it Claude Code runs commands through its PowerShell tool instead of Bash: the hooks need bash to run, and `guard.sh` only watches the Bash tool.

## guard.sh

Before Claude runs a Bash command, the hook checks it against seven rules. A match ends the call with `"permissionDecision": "deny"` and a reason that Claude reads, so it can choose a safer way or ask you.

| Blocked | Still allowed |
|---|---|
| `rm -rf /`, `rm -rf ~`, `rm -rf $HOME`, `rm -fr *`, `rm -rf .` | `rm -rf ./build`, `rm -rf node_modules`, `rm -rf ~/projects/old` |
| `git push --force`, `git push -f` | `git push --force-with-lease` |
| `git reset --hard` | `git reset --soft HEAD~1` |
| `git clean -fd` | `git clean -n` |
| `curl … \| sh`, `wget … \| sudo bash` | `curl … -o install.sh` |
| `DROP TABLE`, `TRUNCATE TABLE` | everything else in SQL |
| `mkfs`, `dd … of=/dev/sda` | `dd if=a.img of=b.img` |

It is a seatbelt, not a sandbox. It reads the command text, so a script that builds the command at run time, or a file Claude writes and then runs, can get past it. It can also be too strict: `echo "never run git reset --hard" >> notes.md` is blocked too. Claude sees the reason and moves on. For a real boundary, run Claude Code in a container.

Want to allow something? Delete its line from the `rules` list. Want to block more? Add a line: `'regex ## reason'`.

The full write-up, with what it does not catch: [article](https://dev.to/vobank/never-let-your-ai-agent-run-these-7-commands-a-22-line-claude-code-hook-stops-them-21og)

## keep-going.sh

Claude Code often says "Done!" while half the plan is still open. This hook runs every time Claude tries to stop. If `TODO.md` still has `- [ ]` items, it blocks the stop and names the next item: "Do it, run the tests, then tick it." When everything is ticked, Claude stops as usual. Items marked `- [!]` count as blocked and are skipped. After 30 forced continues in one session, it lets Claude stop, so a stuck task can't loop forever.

The whole idea, line by line: [article](https://dev.to/vobank/a-20-line-stop-hook-that-keeps-claude-code-working-until-your-todomd-is-done-547h) · [2-minute video](https://youtu.be/m8YXWDQIuts)

## Tests

```bash
bash tests/run.sh
```

The tests feed each hook the same JSON that Claude Code sends and check what comes back: 41 commands for `guard.sh` (blocked and allowed) and the stop rules for `keep-going.sh`. They run on every push on Linux, macOS (bash 3.2) and Windows (Git Bash).

## More hooks

Next on the list: keep Claude out of `.env` and other secret files, run the tests before Claude may stop, and a desktop notification when a long task ends. Have an idea? [Open a hook idea](https://github.com/Vobank/claude-code-hooks/issues/new?template=hook-idea.yml). If a hook saved you once, a star helps other people find it.

If you want the whole loop, plan first, test every step, a second agent reviewing the work and a stop at your usage limit, that is [Autopilot for Claude Code](https://github.com/Vobank/claude-code-autopilot).

Made by [Volodymyr Babaikin](https://github.com/Vobank). Claude helped write the code. MIT license.
