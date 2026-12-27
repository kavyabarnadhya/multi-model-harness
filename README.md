# multi-model-harness

Use **Claude Code** as the lead agent and let it hand jobs to **Gemini** (through Google's Antigravity CLI, `agy`) and **Grok** (through xAI's Grok Build CLI, `grok`). Every model runs on the subscription you already pay for. There are no API keys and no per-token billing.

Claude stays in charge. The helpers run headless through two small Bash wrappers, `ask-gemini` and `ask-grok`. Claude uses them for code review, for reading large repos and logs, and for writing self-contained code. When a helper is out of quota, Claude falls back to the other helper and then to itself, and tells you in one line.

```
you ──► Claude Code ──┬─► ask-grok   ──► grok -p ...  (X / SuperGrok subscription)
                      ├─► ask-gemini ──► agy -p ...   (Google AI Pro / Ultra)
                      └─► does it itself when both are unavailable
```

> Tested in November 2026 on Windows 11 with Git Bash, Claude Code 2.1, agy 1.4.12 and grok 1.0.70.
> The scripts carry fallbacks for macOS/Linux, but they are **untested** there (`date -d` needs GNU date).
> These CLIs change fast: check [docs/FINDINGS.md](docs/FINDINGS.md) before trusting a flag.

## What you get

**Claude leads.** It plans, designs, writes the code and verifies. The helpers take the support work that costs tokens without needing Claude's judgement:

| Job | Default | Backup | Both unavailable |
|---|---|---|---|
| Reading and exploring: repo surveys, logs, docs, test-failure triage, prose drafts | Gemini | Grok | Claude does it |
| Code review / second opinion, web research | Grok | Gemini | Claude does it |
| Writing code (any well-specified code at the default level max) | Gemini | Grok | Claude writes it |

**Always the newest models.** Both wrappers use the newest model their CLI lists and pick up new ones by themselves. See [Models](#models).

**It works as a swarm.** Claude splits a task into independent pieces and runs them at the same time. See [The swarm](#the-swarm).

**It runs on its own.** `harness-install-hooks` adds four Claude Code hooks to `~/.claude/settings.json`, so every local session uses the helpers without being asked:
- **Session start:** Claude gets the delegation level, which helpers are up and last week's usage split, and is told to read `HANDOFF.md` if the repo has one.
- **Every prompt:** a one-line reminder (`[helpers] level max | grok ok, gemini quota until 18:20`).
- **Before Claude writes code (write block):** at level max, a Write, Edit or MultiEdit that adds 40+ new lines to a code file is refused, and Claude is told to send it to `ask-helper --task code --size ... --worktree NAME` instead. See [The write block](#the-write-block).
- **Before Claude finishes a turn:** if the repo has 50+ changed lines since the last review, the Stop hook sends the diff, plus the full changed files as context (about 4,000 lines at most), to a helper and hands Claude the result to act on. A reply that ends with a question to the user is not held up: the review waits for the next real finish. Lockfiles, `.env` and secret-looking files are never sent. If both helpers are out, Claude reviews it itself.

The level is **max** by default (it was conserve until 16 Dec 2026; see [findings](docs/FINDINGS.md#update-16-dec-2026-helpers-write-the-code-first-max-default-write-block-effort-tiers)):
- **normal:** helpers read, triage and draft.
- **conserve:** helpers also draft tests and boilerplate.
- **max:** helpers write any well-specified code in worktrees, and the write block is on; Claude keeps planning, architecture, the hard core logic and verification.
- **off:** the hooks stay silent.

Change it with `echo conserve > ~/.cache/ask-helpers/level` (or `HARNESS_LEVEL`), per task in your prompt ("helpers: max", "no helpers"), or per repo with `git config harness.autoReview false`. Cloud sessions (Claude Code on the web without your computer) have no signed-in helpers, so the hooks do nothing there; use Remote Control to run phone and web sessions on your computer.

### The write block
At level max, the PreToolUse hook refuses Claude's own Write, Edit or MultiEdit when it adds **40 or more new lines to a code file**, and tells Claude to hand the job to a helper in a worktree. It never blocks when:
- the file isn't code (docs, config, JSON, YAML and other non-code extensions; files with no extension unless they start with `#!`), or is generated (`node_modules`, `build`, `dist`, `.dart_tool`, `vendor`, `*.g.dart`, `*.min.*`, an `@generated` / `DO NOT EDIT` header);
- the lines are not new: lines already in the old text, or code moved from elsewhere in the repo (lines of 12+ characters found by `git grep`, so a rename or a move passes);
- both helpers are out (quota, rate limit, auth);
- in this session, the last `ask-helper --task code` call in the last 30 minutes failed, timed out, made no changes, or answered in text instead of a worktree;
- the session says `helpers: claude` (the override for urgent fixes: Claude may write code itself for the rest of the session) or `helpers: off`;
- the repo has `git config harness.writeBlock false`, or the level isn't max.

Tune it with `HARNESS_BLOCK_MIN_LINES` (default 40) and `HARNESS_BLOCK_GRACE` (seconds, default 1800). Every decision goes to `hooks.log`.

### Models
Nothing is pinned. `helper-models` keeps the lists `agy models` and `grok models` last gave (read again in the background when older than 6 h) and the wrappers take the newest: highest version first (a name without a number counts as the highest listed); within a Gemini version, a family it doesn't know yet, then helium, neon, carbon, hydrogen, argon; within a Grok version, the plain id before `-fast` variants. A model that times out or is rejected is set aside for 24 h, the last one that worked is used, and the first output line says so.

```
helper-models             what would be used now, and what the CLIs offer
helper-models --refresh   read both lists now
helper-models --reset     try set-aside models again
```

### The swarm
`ask-swarm --cwd REPO jobs.json` runs independent jobs side by side, at most 2 Gemini and 1 Grok at once:

```json
[ {"name": "parser", "task": "code", "size": "medium", "prompt": "..."},
  {"name": "research", "task": "read", "web": true, "prompt": "..."} ]
```

Each code job gets its own worktree and branch `helper/NAME`, then the other model reviews the diff with that worktree open. Nothing is merged: Claude reviews, merges one branch at a time and tests. On the Claude side, `templates/agents/` gives sub-agents for reading and chores (Haiku) and for design advice (Opus).

### Effort by task size
`ask-helper --task code --size small|medium|large` picks Gemini's effort: small → medium, medium and large → high. An explicit `--effort` or `--model`, or a session pin, wins. Claude keeps the hard parts (design, tricky core logic, final checks); `templates/CLAUDE.md` tells it to use cheaper Claude models (Haiku or Sonnet) for its own sub-agents doing searches and mechanical edits.

`helper-stats` shows runs and tokens for all three (Claude from its local transcripts, the helpers from a usage ledger) so you can see whether the shift is happening. `ask-helper` routes each task to the right helper and falls back automatically.

What the wrappers do:
- **Read-only by default.** Gemini runs with `--mode plan` and Grok with `--permission-mode plan`. The helper replies with text and Claude applies any changes.
- **Worktree mode for real code.** `--task code --worktree NAME` lets the helper edit a throwaway branch `helper/NAME` in `~/wt/<repo>-NAME`. The wrapper commits the edits and prints a diff stat. Claude reviews the diff, then squash-merges it or discards it.
- **Unavailability is never silent.** A quota, rate-limit, auth, timeout or wrong-model error prints `HELPER_UNAVAILABLE: <helper> (<reason>)` with exit code 3. Any other failure prints `HELPER_ERROR` with exit code 4.
- **Exhausted helpers are remembered.** Quota is remembered for 5 hours, rate limits for 15 minutes, and auth until `--reset`, so Claude stops retrying them.
- **No paid fallback.** The wrappers clear `GEMINI_API_KEY`, `GOOGLE_API_KEY`, `XAI_API_KEY` and similar before every call, and pass `useG1Credits:false` to agy.

## Requirements

- [Claude Code](https://claude.com/claude-code) on any paid Claude plan. The desktop app makes phone access easy through Remote Control.
- **Gemini:** a Google AI Pro or Ultra plan, and the Antigravity CLI `agy` (installed with Google Antigravity).
  Gemini CLI no longer accepts consumer Google sign-in. See [findings](docs/FINDINGS.md#gemini-cli-no-longer-works-with-consumer-plans).
- **Grok:** a SuperGrok or X Premium+/Plus plan that includes Grok Build, and the `grok` CLI from [x.ai](https://x.ai/cli).
- Git, Bash and Node.js. Node parses agy's JSON output.

Either helper is optional. If you only have one, the fallback rules still work.

## Setup

1. **Install and sign in to each helper interactively once.**
   - Gemini: open Antigravity, or run `agy`, sign in with your Google account, and check that the banner names your plan.
     In `/config`, make sure **Use G1 Credits** is off.
   - Grok on Windows: `irm https://x.ai/cli/install.ps1 | iex`. On macOS/Linux: `curl -fsSL https://x.ai/cli/install.sh | bash`.
     Then run `grok login` and choose the account that holds your subscription. Afterwards, `grok models` should list models.
2. **Install the wrappers.** Use any folder on Git Bash's PATH; `~/bin` is on it by default.
   ```bash
   mkdir -p ~/bin && cp bin/* ~/bin/ && chmod +x ~/bin/ask-* ~/bin/helper-* ~/bin/harness-*
   ask-gemini --status && ask-grok --status
   ```
3. **Try a call each:**
   ```bash
   ask-gemini --task read "In one sentence, what is in this folder?"
   git diff | ask-grok --task review "Review this diff. Max 3 bullet points."
   ```
4. **Teach Claude the rules.** Copy [templates/CLAUDE.md](templates/CLAUDE.md) into `~/.claude/CLAUDE.md`, or append it to your existing file. Edit the job table to suit you. Copy the sub-agents with `mkdir -p ~/.claude/agents && cp -n templates/agents/*.md ~/.claude/agents/`, and run `helper-models --refresh` once.
5. **Stop the permission prompts.** Merge [templates/settings-allow.json](templates/settings-allow.json) into `permissions.allow` in `~/.claude/settings.json`.
6. **Turn on the hooks** so every session delegates without being asked:
   ```bash
   harness-install-hooks          # safe to re-run; --remove takes them out, --dry-run shows the result
   ```
   It keeps a backup of `settings.json` and leaves your other hooks alone. Open a new session and run `/hooks` to see them; every hook run is logged in `~/.cache/ask-helpers/hooks.log`.
7. **Optional:** git-ignore progress notes everywhere with `echo HANDOFF.md >> ~/.config/git/ignore`.

New Claude Code sessions pick up the rules. Override them per repo in that repo's CLAUDE.md/AGENTS.md, or per task in your prompt ("use Grok", "no helpers").

## Usage

```
ask-helper --task review|read|code [--size small|medium|large] [--prefer grok|gemini] [any ask-<helper> option] PROMPT...
                                             (routes to a helper, falls back to the other, prints ROUTE:)
helper-stats [--days N] [--brief] [--json]   (runs and tokens for Claude, Grok and Gemini; default 7 days)
helper-models [--refresh|--reset|--brief]    (the models in use and on offer)
ask-swarm [--cwd REPO] [--timeout SECONDS] JOBS.json|-
ask-<helper> [--task review|read|code] [--cwd DIR] [--timeout SECONDS] [--model ID] PROMPT...
ask-<helper> --task code --worktree NAME [--cwd REPO] PROMPT...
ask-<helper> --list-worktrees | --discard NAME   [--cwd REPO]
ask-<helper> --status | --reset          (add --effort low|medium|high to change thinking effort; xhigh: Gemini only)
helper-smoke                                 (end-to-end check of both helpers and the hooks, a few minutes)
harness-install-hooks [--remove] [--dry-run] (register the hooks in ~/.claude/settings.json)
harness-hook session-start|prompt|pre-write|stop  (called by Claude Code, hook JSON on stdin)
```

- Piped input is appended to the prompt.
- Prompts over 24 KB go through a file, because Windows caps command lines near 32 K characters.
- The first output line names the helper and model, e.g. `[grok: grok-4.7]`.
- Models are the newest on offer (see [Models](#models)); effort is low for Gemini reads and high for review and code. Override with `--model` or `--effort`.
- Every run keeps a log in `~/.cache/ask-helpers/runs/`, and a failure prints `LOG: <folder>`. A Grok run that streams nothing for 180 s is stopped as stuck. Run `agy models` and `grok models` to see what your plan offers.

### Choosing the helper for one session
Type a line on its own in any message of a local session (start or middle):

| You type | Effect for the rest of this session |
|---|---|
| `helpers: grok` / `helpers: gemini` | That helper first, the other as backup, then Claude |
| `helpers: gemini xhigh`, `helpers: grok medium` | Same, with that effort for the chosen helper |
| `helpers: grok grok-4.7`, `helpers: gemini gemini-4-hydrogen-medium` | Same, with that model for the chosen helper |
| `helpers: claude` | Helpers as usual, but no write block: Claude may write code itself (for urgent fixes) |
| `helpers: off` | No helper calls, no automatic reviews and no write block |
| `helpers: auto` | Back to the default order above |

- The UserPromptSubmit hook saves it in `~/.cache/ask-helpers/sessions/<session id>` (removed after 14 days) and shows it on every reminder line: `[helpers] level max | session: grok first (grok-4.7), gemini backup | ...`.
- The session-start hook puts `HARNESS_SESSION_ID` in the environment of the session's Bash commands, so `ask-helper` follows the choice without extra flags; the Stop hook passes it to the automatic review.
- The effort or model goes to the chosen helper only; the backup runs with its defaults. An explicit `--prefer`, `--model` or `--effort` on a call wins.
- Other sessions are not affected. A mention inside a sentence ("use helpers: grok") is ignored; the line must hold only the command.

Worktree flow, as Claude follows it from CLAUDE.md:
```bash
ask-grok --task code --worktree add-median "Add median() to calc.py with pytest tests"
#   ... WORKTREE: ~/wt/repo-add-median   BRANCH: helper/add-median   (diff stat)
git diff HEAD...helper/add-median      # review it, and run the tests in the worktree
git merge --squash helper/add-median && git commit -m "Add median (written by Grok helper)"
ask-grok --discard add-median
```

## Safety notes

- **Grok's sandbox is not enforced on Windows,** and its `acceptEdits` mode refuses edits in headless runs. The only setup that kept Grok inside the worktree in testing was a path-scoped rule: `--allow "Edit(<worktree>/**)"` with `--permission-mode default`. Unscoped `--allow Edit` let it write anywhere on disk. The wrapper uses the scoped rule.
- Shell commands stay blocked for both helpers. Claude runs the tests, not the helper.
- Helper output is treated as data, not instructions. The CLAUDE.md template says so, and tells Claude never to send secrets to a helper.

## What we learned

See [docs/FINDINGS.md](docs/FINDINGS.md). It covers the Gemini CLI retirement, agy reporting timeouts as success, Grok's shared weekly usage pool, Windows PATH and execution-policy traps, and more.

## Status

**Last verified: 27 December 2026, in the cloud with stand-in CLIs only** (newest-model picking and `ask-swarm`: 60 checks in `tests/models-swarm-test.sh` and 41 in `tests/write-block-test.sh` pass; Claude Code 2.1.358; agy and grok versions not read; `helper-smoke` with the real helpers is still to run on the PC). Last run with the real helpers: 17 December 2026 (write block, max default and `--size` tiers: `helper-smoke` all pass on the PC with real Gemini and Grok; `HELPER_WEB` added. Per-session helper choice 6 December 2026, cloud; 5 December 2026 on the PC). Tested on Windows 11 with Git Bash (Git in `C:\Git`), Claude Code 2.1.341, agy 1.5.24 (not re-read on 17 Dec) and grok 1.0.70.

- **Working:** read, review and code tasks for both helpers; worktree mode; quota, timeout and model-error detection; the 5-hour quota memory.
- **Help wanted: macOS and Linux.** The scripts include fallbacks but haven't been run there. Please open an issue with what you find.
- **Expect drift.** Model names and speeds (agy auto-updates itself), CLI flags and plan limits change often. If a call starts failing, check `agy --help` and `grok --help` against [docs/FINDINGS.md](docs/FINDINGS.md), and send a PR with the date you verified it.

## License

MIT. See [LICENSE](LICENSE).
