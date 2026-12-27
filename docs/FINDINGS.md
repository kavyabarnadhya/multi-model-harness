# Findings (November 2026)

## Update, 27 Dec 2026: newest models picked automatically, and a swarm by default
- **Owner's ask:** always use the latest Grok and Gemini models, learn new ones as the CLIs offer them, and work as a swarm of agents from now on.
- **Model lists.** `helper-models` keeps what `agy models` and `grok models` last offered in the state folder. A list older than 6 h (`HARNESS_MODELS_TTL`) is read again in the background, so no run or hook waits; a new model is used from the run after that. `helper-models --refresh` reads both at once. An empty or unreadable answer keeps the old list, and so does one whose best version is lower than the saved one (agy 1.5.10 was reported to answer with a short built-in list: google-antigravity/antigravity-cli issue 1608).
- **What "newest" means.** The lists carry no dates, so: highest version number first (compared as decimals, because xAI's 4.20 came before 4.5; a Gemini name without a number counts as the highest listed). Within one Grok version the plain id beats `-fast` and other variants. Within one Gemini version a family not in the known order is taken to be newer; the known order is helium, neon, carbon, hydrogen, argon (`HARNESS_GEMINI_RANK` changes it); flash, lite, mini and nano come last. `claude-*`, `gpt-*` and orchestrator entries in agy's list are ignored.
- **Names without a number.** The first run against the real CLI (agy 1.6.4, 27 Dec) listed `gemini-helium-{low,medium,high,xhigh}` beside `gemini-4-hydrogen-*`, and no Neon or Carbon. The first version of this change read a missing number as version 0 and kept Hydrogen. An unnumbered name now counts as the newest version in the list, so its family decides, and Helium is used.
- **Helium** (released 18 Dec) is reported as Hydrogen's successor at the same API price (vibecoderslife.com/post/gemini-helium-antigravity-orchestrator). Published figures, not measured here. Neon scores higher on Artificial Analysis's index (61 vs 55) but this account does not list it, and if it ever does, Helium stays first as the later release.
- **A model that fails.** Timeout or stuck: set aside for that task for 24 h, up to the time limit it failed at (a longer `--timeout` tries it again), and the last model that worked for the task is used. Rejected as unknown: the list is read again and the same run retries. The first output line always says which model was used and why. `helper-models --reset` clears this. `--model` and session pins are used as given.
- **What that means for Grok.** grok-4.7 is grok's newest and timed out on a review at 600 s on 5 Dec. It is now tried first anyway; if it still times out, the first run of each task is lost to it (the other helper answers) and later runs use grok-4.5.
- **Swarm.** `ask-swarm` takes a JSON list of independent jobs and runs them at once: at most 2 Gemini and 1 Grok (`HARNESS_SWARM_GEMINI`, `HARNESS_SWARM_GROK`), because Grok's weekly pool is shared with chat. Each code job gets its own worktree and then a review by the other model with that worktree open. Nothing is merged.
- **Order changed for two tasks.** Reviews (including the automatic one) and web research now go to Grok first, so a different model checks what Gemini wrote and Grok's plan gets used. Code and reads stay Gemini first.
- **Claude side.** `templates/agents/` adds `Explore` and `chores` on Haiku and `opus-advisor` on Opus. A user sub-agent named `Explore` replaces the built-in one, which otherwise runs on Opus for subscriptions (code.claude.com/docs/en/sub-agents, read 27 Dec 2026). Claude Code's advisor tool switches off for subscriptions on 5 Jan 2027, so nothing here uses it.
- **Sonnet for the main session.** `templates/CLAUDE.md` now carries the line the live file already had: Sonnet day to day (`opusplan`), an Opus sub-agent for planning, tricky bugs and big reviews. Without it, a deploy leaves a live `CLAUDE.md` that has the line unchanged, so the new swarm rules never arrive.
- **Saving usage.** Two rules in `templates/CLAUDE.md`: one session per piece of work, and no polling while waiting. Long sessions reread their context on every reply, and most replies came from waking to notices and sleep loops.
- **Tested** with stand-in CLIs in the cloud (`tests/models-swarm-test.sh`, 60 checks) and with the real CLIs on the PC (27 Dec, agy 1.6.4, grok 1.0.70): `helper-smoke` 18/18, with Helium used for code and reads, and `tests/models-swarm-test.sh` 60/60.
- **grok-4.7 on the PC** timed out at `helper-smoke`'s 110 s on both a tiny code job and a review. It was set aside and grok-4.5 did the work, with the note on the first line. Real code jobs get 900 s and reviews 600 s, and a longer limit tries 4.7 again.
- **Speed on the PC.** A wrapper run with a stand-in CLI took about 10 s, hooks that do nothing took 8-12 s, and the automatic review in `helper-smoke` took 446 s of the hook's 620 s. So the tests judge "did not wait for the model list" by whether the list was still being read when the run returned, not by seconds.
- **Git Bash paths.** The CLIs get Windows paths (`C:\...\wt\repo-name`); tests that match a path accept both slashes.

## Update, 17 Dec 2026: HELPER_WEB brought into the repo; write-block test runs on Windows

- **`HELPER_WEB=1` (web research for read-only runs)** had been added to the PC's `~/bin/ask-gemini` and `ask-grok` and to the live `~/.claude/CLAUDE.md` only, so a repo deploy would have dropped it. It is now in the repo and the template. Off by default; ignored in worktree (code) runs, where web search stays off. Grok gets `web_search` + `web_fetch`; Gemini (agy) gets `search_web`, `read_url_content` and `view_content_chunk`, with the shell still denied. Never use it for reviews of private code.
- **`tests/write-block-test.sh` passed 40 of 41 on the PC** and failed only the install check: Windows `node` can't open the MSYS `/tmp/...` path. The test now converts it with `cygpath -m`.

## Update, 16 Dec 2026: helpers write the code first (max default, write block, effort tiers)
- **What we saw:** Claude's quota still ran out first while Gemini and Grok sat mostly unused. Only the Stop review was forced; everything else was left to Claude, the default level (conserve) kept coding with Claude, and max was only reached through the desktop app's 80% usage check.
- **Change 1, max by default.** Helpers write any well-specified code; Claude plans, keeps the hard core logic and verifies.
- **Change 2, the write block (new PreToolUse hook `pre-write`).** At level max a Write, Edit or MultiEdit that adds 40+ new lines to a code file is denied with `permissionDecision: deny` and a reason that gives the `ask-helper` command. Guards, chosen by the owner so the block can't trap a session:
  - only new hand-written code counts: lines already in the old text, lines found elsewhere in the repo by `git grep` (moves, renames), docs, config, generated files and build folders are left out;
  - it lifts when both helpers are out, or when the session's last helper code call in 30 minutes failed, made no changes or answered in text (the wrappers now write `code-last` in the state folder);
  - override: `helpers: claude` for the rest of the session; per repo `git config harness.writeBlock false`.
- **Change 3, effort by task size.** `ask-helper --size small|medium|large` for code: Gemini medium for small, high for medium and large. Claude's own sub-agents should use Haiku or Sonnet for searches and mechanical edits, Opus for planning and the final check (a template rule; Claude Code has no hook for it).
- **Which helper first, checked against public benchmarks (16 Dec 2026).** The owner expected Grok to be the better coder. The public numbers don't settle it, because the two were measured on different tests:

  | | Gemini 4 Hydrogen | Grok 4.5 |
  |---|---|---|
  | Terminal-Bench 4.1 (public leaderboard) | 56.4% (Google's own: 57.0%) | 12.4% |
  | Terminal-Bench 2.1 | none found | 83.3% (xAI's own), 67.8% (Vals AI) |
  | SWE-bench Pro | none found | 64.7% (xAI's own) |
  | LiveCodeBench | none found | 87.4% (Vals AI) |
  | Artificial Analysis Intelligence Index | 27 / 41 / 51 / 54 (low / medium / high / xhigh) | not compared here |

  Sources: benchlm.ai and emergent.sh (Hydrogen), apidog and benchlm.ai (Grok 4.5), artificialanalysis.ai. SWE-bench Verified and Aider scores weren't published for either. Grok 4.7 scores 46 on the AA index at xhigh but used about 81k output tokens a task and timed out at 600 s here (5 Dec), so the wrapper stays on grok-4.5.
  - On the one test both took (Terminal-Bench 4.1), Gemini is far ahead, and on our own review test (5 Dec) Gemini high found more real bugs, faster. So **Gemini stays first** for code, Grok second, and Grok is used for second opinions on tricky code so a different model checks it.
  - **Still to do on the PC:** a head-to-head coding test (the same two or three specs through `ask-gemini` and `ask-grok` in worktrees, tests run by Claude). If Grok wins, use `helpers: grok` per session, or flip the default order in `ask-helper`.
- **Cloud sessions stay on Claude** (owner's choice): Google AI Pro includes no Gemini API access outside AI Studio, and xAI API calls are billed separately, so the cloud would need paid keys. The hooks still exit when `CLAUDE_CODE_REMOTE=true`.
- **Tested** with stub helpers in the cloud only: `tests/write-block-test.sh` (41 checks: block, size threshold, docs/config/build/generated, extensionless scripts, Edit and MultiEdit, moved code, helpers out, failed/empty/text runs per session and grace period, `helpers: claude` and `auto`, `harness.writeBlock`, cloud, level, `--size` routing, the `code-last` record, the installed PreToolUse entry). Not yet measured: whether Claude, once blocked, writes good specs or tries to split edits under 40 lines; check `hooks.log` (`event=pre-write`) after a week.

## Update, 6 Dec 2026: per-session helper choice
- The user can pin a helper (and an effort or model) for one session by typing `helpers: grok|gemini [effort|model]`, or `helpers: off` / `helpers: auto`. Asked for so Grok or Gemini can be used for a whole session, or from the middle of one.
- How it reaches every call: SessionStart writes `export HARNESS_SESSION_ID=<id>` to `CLAUDE_ENV_FILE`, so the Bash tool's `ask-helper` reads `~/.cache/ask-helpers/sessions/<id>`; the Stop hook sets the same variable from its input's `session_id`. No new flags for Claude to remember.
- Fallback is kept on purpose: the pinned effort or model goes to the chosen helper only, and the other helper runs with its defaults when the chosen one is out (stub test: grok down, gemini answered with plain args).
- `--effort xhigh` is now accepted (Gemini has `gemini-4-hydrogen-xhigh`); `ask-grok` refuses it, and the hook rejects `helpers: grok xhigh` before saving.
- Not yet measured on the PC: whether `CLAUDE_ENV_FILE` exports reach the Bash tool when the shell is Git Bash on Windows. `helper-smoke` checks the hook side; check the Bash side once with `echo $HARNESS_SESSION_ID` in a session.

## Update, 5 Dec 2026: Gemini 4 Hydrogen replaces Flash; Gemini leads every task
- **Flash is gone.** After the account was verified, agy rejected `gemini-3.8-flash-low` (`model ... is not recognized as a known model`). `agy models` now lists only `gemini-4-hydrogen-low`, `-medium`, `-high` and `-xhigh`.
- **Grok's own default moved to `grok-4.7`** (`grok models`: grok-4.7, grok-4.7-build-fast, grok-4.6, grok-4.5). On the review below **grok-4.7 timed out at 600 s** without an answer, so `ask-grok` stays pinned to `grok-4.5`. If it followed grok's default, every automatic review (Stop hook limit 620 s) would time out.
- **Measurement:** one real 354-line diff (a map-rendering commit from another project; no secrets), piped with no repo context, prompt "Review this diff. Real bugs only, max 5 bullets." Each finding was checked against the code. Known real bugs: 3 found and fixed in a later commit (rows past the poles, rings under 3 points, glow carried over between frames), plus 2 that Gemini high found (a partial download left as a corrupt zip, highlighted countries without a border before the highlight fades in).

  | Model | Seconds | Tokens in / out (thinking) | Flagged | Real |
  |---|---|---|---|---|
  | gemini-4-hydrogen-low | 21 | 16.8K / 1.9K (1.8K) | 1 | 0 |
  | gemini-4-hydrogen-medium | 55 | 16.8K / 7.8K (7.5K) | 3 | 2 |
  | gemini-4-hydrogen-high | 74 | 16.8K / 15.2K (14.7K) | 4 | 3 |
  | grok-4.5 | 158 | 36.6K / 10.7K (10.4K) | 3 | 1 |
  | grok-4.7 | 601 (timeout) | 14.8K / 6.3K (6.3K) | 0 | 0 |

  - The common false positive (every model that answered flagged it): "TIFF file handle left open before `unlink`". Pillow does keep TIFF handles open after loading, but the code had already run on Windows without error. grok-4.5 also flagged a wrap-around at 180° longitude that is correct.
  - No model found the rings or glow bugs from the diff alone; the run that did (grok-4.5, 30 Nov) had repo context.
  - One diff only: indicative, not a benchmark.
- **Second round, with the hook's new review input** (diff plus the full current text of the 5 changed files, 1,554 lines; the hook's own review prompt). Both runs went in parallel, so the times are wall clock under shared load.

  | Model | Seconds | Tokens in / out (thinking) | Flagged | Real |
  |---|---|---|---|---|
  | gemini-4-hydrogen-high | 140 | 48.4K / 28.0K (27.0K) | 4 | 3 |
  | grok-4.5 | 112 | 31.7K / 6.6K (6.4K) | 3 | 2 |

  - Context helped Grok: it now found the missing border (1 to 2 real). Gemini found the same 3 real bugs as from the diff alone, with a sharper fix for the border; it still flagged the TIFF handle.
  - **Neither model caught the rings-under-3-points or glow-carried-over bugs, even with the full files.** Only the 30 Nov grok-4.5 run that explored the repo itself found them. Full files are cheap context, not a substitute for a reviewer that follows calls across files.
- **New defaults:** `ask-gemini` uses `gemini-4-hydrogen-<effort>` with effort read=low, review=high, code=high (`--effort`, `--model` or `GEMINI_FAMILY` override). `ask-helper` tries Gemini first for every task, Grok as backup. Reviews by Gemini are labelled "Gemini Hydrogen review".
- **Model fallback:** if agy rejects the default model and no `--model` was given, `ask-gemini` reads `agy models`, picks the same effort (else the first listed), retries once, and adds "(default X not offered; picked from agy models)" to its first line. An explicit `--model` that agy rejects still fails with exit 3.

## Update, 5 Dec 2026: two review practices adopted in the Stop hook
- **Review input = diff + changed files.** A bare diff hides the code around each hunk, so the reviewer guesses at callers and state. `make_diff` now appends the full current text of each tracked file the diff modifies, under `=== Full file (context): path ===`, after the diff: same exclusions as the diff (secrets, lockfiles, `HANDOFF.md`), text files under 200 KB only, deleted files left out, about 4,000 lines in all (`HARNESS_REVIEW_MAX_LINES`). Files that don't fit are named at the end. The prompt says the files are context and asks only for bugs in, or caused by, the changed lines. Measured effect: see the second table above.
- **No review when Claude ends on a question.** A blocking review on a turn that ends with a question to the user makes the user wait for an answer to nothing. The Stop hook input carries `last_assistant_message` (the text of Claude's final reply); when its last non-empty line ends with `?`, the hook exits without reviewing and without touching the review record, so the review runs at the next real finish. Logged as `result=skipped-question`; `helper-smoke` checks it.
- **Source:** Claude Code hooks reference, Stop input (`stop_hook_active`, `last_assistant_message`): https://code.claude.com/docs/en/hooks#stop (read 5 Dec 2026). Both practices were the owner's request; no other outside source was used.
- **Test trap:** in Claude Code's Bash tool on this PC, a doubled backslash inside a command (even in a quoted heredoc) reached the program as a single backslash, so hand-made hook JSON with escaped Windows paths was invalid and the hook silently did nothing. Use forward slashes (`C:/tmp/x`) in test JSON.

## Update, 4 Dec 2026: rules alone didn't make Claude delegate, so hooks do it
- **What we saw:** three weeks after the CLAUDE.md rules went live, a sample of recent sessions on the PC (the last 100 replies in each of 4 project sessions) had **no helper calls at all**. The only helper calls were in the session that worked on this repo. Claude's quota still ran out first.
- **Why:**
  - Delegation was left to Claude's judgement, and the default level (normal) kept all coding with Claude.
  - The usage check that raised the level only works in the desktop app.
  - Some sessions run their commands in PowerShell, where the Git Bash wrappers in `~/bin` may not be on PATH.
  - Cloud sessions have no signed-in helpers.
- **Fix: hooks, which Claude Code runs whatever the model decides.** `harness-install-hooks` registers `harness-hook` for `SessionStart` (level, helper status, usage split, HANDOFF.md reminder), `UserPromptSubmit` (one-line reminder) and `Stop` (automatic helper review of 50+ changed lines). The default level is now conserve.
- **Hook details that matter** (from the official hooks reference, checked 4 Dec 2026):
  - `"shell": "bash"` runs a hook in Git Bash on Windows, even when the session's own shell is PowerShell.
  - A Stop hook blocks with root-level `{"decision": "block", "reason": ...}`. `stop_hook_active` is true while Claude is continuing because of a Stop hook, so the hook returns early then (no review loops).
  - `hookSpecificOutput.additionalContext` on Stop adds a note without blocking; it's used for clean reviews, so they cost Claude no extra turn.
  - `CLAUDE_CODE_REMOTE=true` marks cloud sessions; the hook exits there.
  - **Git outside the usual folder breaks every `"shell": "bash"` hook** with `Hook requires bash but Git Bash was not found` (seen with Git in `C:\Git`), even though the Bash tool works. Setting `env.CLAUDE_CODE_GIT_BASH_PATH` in `settings.json` to Git's `bin\bash.exe` fixes it; `harness-install-hooks` now does that on Windows when it isn't set.
  - The hook timeout is in seconds (default 600); the Stop hook gets 620 s, and each helper 270 s.
- **agy account eligibility (5 Dec 2026):** agy stopped with `Eligibility check failed: Your current account is not eligible for Antigravity. Verify your account to continue.` (exit 1 after about 6 s) until the Google account was verified in a browser. The wrappers treated it as a plain error (exit 4), so the hooks kept reporting "gemini ok" and the router retried Gemini every time. It now counts as an auth failure: exit 3, remembered until `ask-gemini --reset`, and shown in the hooks' status line.
- **Review bookkeeping:** one file per repo and branch in `~/.cache/ask-helpers/review/` holds the base commit and the lines already reviewed. A review runs when the diff from that base (committed, uncommitted and new files) has grown by 50+ lines. Committing reviewed work doesn't trigger a second review. A rebase or reset starts again from HEAD.
- **Not verified on Windows yet:** the hooks were tested on Linux with stub helpers (all paths: issues, clean, both out, opt-out, level off, secret files, 1,500-line cap, backslash paths). `helper-smoke` now runs both hooks against the real helpers; run it on the PC before trusting them.

## Update, 12 Nov 2026: usage tracking and usage-based delegation
- **Baseline:** one week of normal use (5–12 Nov) shows Claude producing about 2.9M output tokens. Over the same week Grok ran 19 jobs (209K output) and Gemini 11 (5K output): **helpers wrote about 7% of all output**, almost all of it reviews. That's the number `helper-stats` now tracks.
- **Where the data comes from:**
  - **Claude:** token counts from the local transcripts (`~/.claude/projects/**/*.jsonl`, each message counted once). The plan's 5-hour/weekly % is only available inside the desktop app (`get_usage`), not from a shell.
  - **Grok:** one `usage` event per turn in `streaming-json`. The X plan's % is only on X's website, so a `402` is the signal that it's empty.
  - **Gemini (agy):** one `result.usage` per turn in `stream-json`. agy shows its % only interactively (`/usage`).
- **Ledger:** the wrappers keep only the last 30 run folders, so each run now appends one line to `~/.cache/ask-helpers/usage.jsonl` on exit (an EXIT trap), including why it failed. `helper-stats` also backfills from run folders that aren't in the ledger yet.
- **Trap: a stdin pipe that never closes.** An agent harness can give a command an open stdin pipe that never delivers data, and a plain `cat` then blocks forever. The wrappers and `ask-helper` now give a pipe 5 s to deliver its first line, and treat silence as no input.
- **Trap: node and MSYS paths.** With `MSYS_NO_PATHCONV=1` set, MSYS-style paths in environment variables reach node unconverted (`/c/tmp/x` becomes `C:\c\tmp\x`). Paths are converted with `cygpath -w` before calling node.

## Update, 10 Nov 2026: agy read-only runs with `--cwd` returned nothing
`ask-gemini --task read --cwd <repo>` on a repo audit exited 4 with `no output produced — a tool required the "command" permission`. The run log showed one `read_file`, then `run_command` with `Get-ChildItem -Recurse ...`, then an empty result.

| Symptom | Cause | Fix in the wrapper |
|---|---|---|
| Empty answer after agy tried to list the repo with a shell command, although the prompt said not to | In `--mode plan` agy's top level has no list or search tool, only `read_file`, `run_command` and subagents, so the shell is its only way to find files. A command that needs approval is auto-denied in headless mode **and that ends the turn** | Read-only runs pass `permissions.deny: ["command(*)"]`. A call that matches a deny rule is refused back to the model and the turn carries on. The wrapper also puts the file list (`git ls-files -co --exclude-standard`, at most 1,500 names, secret-looking names left out) in the prompt, and tells agy: `read_file` only, no subagents, no plan, no questions |
| Same dead turn can still happen in a worktree run | There only read-only git is pre-allowed; any other command is auto-denied | If a turn ends with an empty response and `denied_actions`, the wrapper continues the same conversation once (`--conversation <id>`) with every command denied by rule. The first attempt is kept as `out.1`/`err.1` |

Notes:
- **Deny beats allow.** With `deny: ["command(*)"]`, an allowed `command(git status*)` is refused too, so read-only runs have no git. Pipe the diff in instead. Worktree runs keep the git allow-rules and no blanket deny.
- Without the "no subagents" line, a denied agy hands the job to a research subagent and replies "I will provide the list as soon as it completes", which never arrives in a one-turn headless run.
- The wrapper never uses `--dangerously-skip-permissions` and adds no allow-rule for general shell commands.
- Verified on agy 1.5.4: the read call that failed now answers in about 50 s using `read_file` only; a worktree task forced to call `dir` first recovered through the retry; `helper-smoke` passes for both helpers.

## Update, 5 Nov 2026: every helper mode failed on real work, and the fixes
A real session with a ~350-line Python file got timeouts or no output from every mode. Tiny prompts still worked, so the problems only showed up at real size.

| Symptom | Cause | Fix in the wrappers |
|---|---|---|
| Grok review/code timed out at 5–15 min with no answer or edits | `--permission-mode plan` puts Grok into its planning workflow in a real repo: `enter_plan_mode`, then `ask_user_question` (never answered headless), then a plan file. Separately, grok-4.7, 4.6 and 4.7-build-fast reasoned for 10+ min on a 350-line review; `--reasoning-effort low` didn't help | No plan mode. Read-only runs get `--tools read_file,grep,list_dir`; worktrees add `search_replace,write` plus the scoped `Edit(...)` rule. Also `--no-plan --no-subagents --disable-web-search`. Default model **grok-4.5** (review in 2–3 min). Limits 10 min, or 15 min for code |
| Grok explored the whole repo for a piped review | It follows the repo's CLAUDE.md ("read SPEC.md first"), reads tests and so on, which is slow at its speed | Piped input without `--cwd` runs in an empty folder |
| agy review: no events for 5 min, then a timeout | agy 1.5.1 (auto-updated from 1.4.12) with Flash-**high** never finished; Flash-medium used 63K thinking tokens and took 7 min | Default **gemini-3.8-flash-low** (20–30 s); `--effort medium/high` is opt-in |
| agy raw "say ok" in plan mode wrote `plan.md` and asked to "Proceed" | agy 1.5 plan mode turns some prompts into an implementation plan | The wrapper's "answer as text" preamble avoids it; a plan reply is reported as `HELPER_ERROR` |
| agy worktree: `no output produced — a tool required the "read_file"/"command" permission` | A denied tool ends a headless agy turn with no output. It tried to read the repo venv (git-ignored, so outside the worktree) and to run `git diff` | Read-only `git diff/status/log/show` pre-allowed via `--settings`; the prompt says shell is blocked, don't run tests, don't look for venvs |
| Error text ended in `(e.g. )` | The wrapper cut the message at 200 characters, then added its own `)` | Cut at 400 characters, marked with `...` |
| Nothing to debug afterwards | No logs | Every run keeps `~/.cache/ask-helpers/runs/<time>-<helper>-<task>/` (prompt, raw stream, run.txt), and failures print `LOG:`. The last 30 runs are kept |

Other notes:
- A Grok run that streams nothing for 180 s is stopped as `stuck` (the watchdog). Grok's `streaming-json` emits a `thought` every few words, so slow is distinguishable from stuck. agy streams no thinking, so for agy only the overall timeout applies.
- **Timeouts are not remembered** as unavailable: they depend on the task, not on the account. `--status` shows the last run's result instead.
- `helper-smoke` checks both helpers end to end (a tiny review plus a worktree task that must produce a one-file diff) in under 2 minutes.
- Verified after the fixes: the 350-line review took 137 s with Grok and 32 s with Gemini. A real worktree task (unify KB units and add tests) took 47 s with Grok and 63 s with Gemini, and both branches passed the repo's own unittests.

These are things we found while building this on Windows 11. Each was verified by running the tool, unless it says otherwise. The CLIs change often, so re-check before relying on any of this.

## Gemini CLI no longer works with consumer plans
- Since 18 June 2026, "Sign in with Google" in Gemini CLI fails for Google AI Pro, Ultra and free accounts with:
  `This client is no longer supported for Gemini Code Assist for individuals ... migrate to the Antigravity suite`
- Gemini CLI still works with paid API keys and enterprise Code Assist licences only.
- The consumer successor is the **Antigravity CLI (`agy`)**. It installs with Google Antigravity at `~/.gemini/bin/agy.exe` on Windows.
- On Google AI Pro in our test, agy offered only **Gemini 3.8 Flash** (low/medium/high). The Pro model was not selectable, so reviews default to Grok and Flash is the labelled backup.
- agy's quota comes in two windows, a **weekly limit and a 5-hour limit**, shared by Gemini Flash and Pro. Claude and GPT models in agy have a separate quota.

## agy headless behaviour
- Run it as `agy -p "..." --output-format json --model ID --print-timeout 300s`. The JSON contains `status`, `response`, `error`, `finished_reason` and `usage`, **but not the model that answered**. Pass `--model` explicitly; headless mode refuses unknown models with exit 1 instead of falling back.
- ⚠️ A **timeout reports `status:"SUCCESS"` with exit 0**, plus `finished_reason:"print_timeout"` and an empty response. Check `finished_reason`.
- Even "hi" costs about 7 K input tokens of built-in agent prompt, and calls take 10–70 s.
- Headless mode cannot prompt for permissions. A tool that needs approval is soft-denied, and the run can end with **no output at all**. Telling the model "do not run shell commands, reply with text" helps but is not enough (see the 10 Nov update): a deny rule is what keeps the turn alive.
- `--mode plan` kept agy read-only. `--mode accept-edits` allowed edits in the working folder, while reads and writes outside it were denied by default.
- **`useG1Credits` (paid-credit overflow) can't be stored as `false` in settings.json.** agy marks the key `omitempty`, so it deletes `false` and a missing key means off. To be sure, the wrapper passes `--settings '{"useG1Credits":false}'` on every call. agy also rewrites settings.json when an interactive session exits, so edit it only while agy is closed.
- One agy run sat for 10 minutes in a very long temp folder path. Short paths are fine.

## Grok Build (`grok`) behaviour
- Windows install: `irm https://x.ai/cli/install.ps1 | iex`. It puts `grok.exe` and `agent.exe` in `~/.grok/bin`, adds that folder to the user PATH, and bundles its own MinGit.
- **X Plus is accepted for Grok Build,** but usage is a **single weekly pool shared with Grok chat, Imagine and Cursor**. When it is spent, every call fails with
  `API error (status 402 Payment Required): Grok Build usage balance exhausted`. That is the plan quota, not a billing problem. Keep paid credits at $0 and auto top-up off.
- Run it as `grok -p "..." --output-format plain|json -m MODEL --cwd DIR`. Errors are exit 1, with `{"type":"error","message":...}` on stdout and the same text on stderr.
- `--permission-mode plan` kept Grok read-only.
- ⚠️ **Edits in headless mode:**
  - `--permission-mode acceptEdits` still refused edits ("a headless run cannot ask for approval").
  - `--permission-mode auto` allowed edits **and ran shell commands**.
  - Unscoped `--allow Edit --allow Write` let Grok write **outside the working folder**.
  - `--sandbox workspace` did **not** stop that on Windows; the docs only describe Linux/macOS enforcement.
  - **What worked:** `--permission-mode default --allow "Edit(C:/path/to/worktree/**)"`. Edits and new files inside were allowed, writes outside were denied, and shell commands were denied.

## Windows traps
- **A new PATH needs a full app restart.** The Claude desktop app's shells inherit PATH from when the app started. Closing the window is not enough; quit it from the tray. The `ask-grok` wrapper also adds `~/.grok/bin` to PATH itself.
- **PowerShell blocks npm's `.ps1` shims** by default (`running scripts is disabled on this system`). Use the `.cmd` shim, Git Bash, or `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`.
- **MSYS rewrites `/paths` in arguments** passed to native `.exe` files, which can mangle prompts. The wrappers set `MSYS_NO_PATHCONV=1` and convert their own paths with `cygpath`.
- **A Windows command line maxes out near 32 K characters.** The wrappers send prompts over 24 KB through a file.
- Claude Code's Bash tool on Windows is Git Bash, so the wrappers are Bash. A PowerShell session can call them via `bash`.

## Claude Code side
- Merging `Bash(ask-gemini:*)`, `Bash(ask-grok:*)` and `Bash(git diff:*)` into `permissions.allow` stops the prompts. Piped commands are checked part by part.
- Keep secrets out of `settings.json` allow-rules. An approved command that contains a token gets saved there in plain text.
- With the desktop app's Remote Control ("Let your phone and claude.ai start sessions here" + "Keep this computer awake"), phone sessions run on the PC, so the wrappers and local HANDOFF.md notes work from your phone. Cloud sessions that run from GitHub can't use them.
