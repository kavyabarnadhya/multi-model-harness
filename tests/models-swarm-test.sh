#!/usr/bin/env bash
# Stand-in tests for newest-model picking and ask-swarm: fake agy and grok CLIs, real wrappers.
# Run from the repo root: bash tests/models-swarm-test.sh bin
BIN=$(readlink -f "${1:-bin}")
command -v cygpath > /dev/null || cygpath() { printf '%s\n' "${@: -1}"; }
T=$(mktemp -d)
export HOME="$T/home" HELPER_STATE_DIR="$T/state" FAKE="$T/fake"
mkdir -p "$HOME" "$HELPER_STATE_DIR" "$FAKE" "$T/stubs"
unset CLAUDE_CODE_REMOTE HARNESS_LEVEL HARNESS_SESSION_ID HELPER_WEB GEMINI_FAMILY HARNESS_GEMINI_RANK
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@x GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@x

# --- fake CLIs. $FAKE holds their model lists and switches; calls.log records what was asked. ---
cat > "$T/stubs/agy" <<'EOF'
#!/usr/bin/env bash
if [ "$1" = models ]; then
  sleep "$(cat "$FAKE/list-sleep" 2> /dev/null || echo 0)"
  echo "Fetching available models..."
  while read -r id; do printf '%s\tSome Name\n' "$id"; done < "$FAKE/gemini-models"
  exit 0
fi
prompt=""
while [ $# -gt 0 ]; do case "$1" in -p) prompt=$2; shift 2 ;; --model) model=$2; shift 2 ;; --mode) mode=$2; shift 2 ;; *) shift ;; esac; done
echo "gemini $model" >> "$FAKE/calls.log"
grep -qx -- "$model" "$FAKE/gemini-reject" 2> /dev/null && { echo "Error: model $model is not recognized as a known model" >&2; exit 1; }
grep -qx -- "$model" "$FAKE/gemini-slow" 2> /dev/null && { sleep 60; exit 0; }
mkdir "$FAKE/running.$$"; ls -d "$FAKE"/running.* | wc -l >> "$FAKE/parallel.log"
sleep "$(cat "$FAKE/work-sleep" 2> /dev/null || echo 0)"
rmdir "$FAKE/running.$$"
case "$prompt" in *FAILME*) echo "Error: something broke" >&2; exit 1 ;; *SLOWME*) sleep 4 ;; esac
[ "$mode" = accept-edits ] && echo "written by gemini" > "made-by-gemini-$$.txt"
printf '{"event":"result","result":{"status":"SUCCESS","response":"gemini answer from %s","finished_reason":"stop"}}\n' "$model"
EOF
cat > "$T/stubs/grok" <<'EOF'
#!/usr/bin/env bash
if [ "$1" = models ]; then
  echo "Default model: grok-4.7"; echo; echo "Available models:"
  while read -r id; do echo "  - $id"; done < "$FAKE/grok-models"
  exit 0
fi
while [ $# -gt 0 ]; do case "$1" in -m) model=$2; shift 2 ;; --cwd) cwd=$2; shift 2 ;; -p) prompt=$2; shift 2 ;; *) shift ;; esac; done
echo "grok $model" >> "$FAKE/calls.log"
printf '%s' "$prompt" > "$FAKE/grok-prompt"; echo "$cwd" > "$FAKE/grok-cwd"
grep -qx -- "$model" "$FAKE/grok-reject" 2> /dev/null && { echo "{\"type\":\"error\",\"message\":\"unknown model $model\"}"; exit 1; }
grep -qx -- "$model" "$FAKE/grok-slow" 2> /dev/null && { sleep 60; exit 0; }
mkdir "$FAKE/grunning.$$"; ls -d "$FAKE"/grunning.* | wc -l >> "$FAKE/grok-parallel.log"
sleep "$(cat "$FAKE/grok-sleep" 2> /dev/null || echo 0)"
rmdir "$FAKE/grunning.$$"
echo "{\"type\":\"text\",\"data\":\"grok answer from $model\"}"
EOF
chmod +x "$T/stubs/agy" "$T/stubs/grok"
export PATH="$T/stubs:$BIN:$PATH" AGY_BIN="$T/stubs/agy"

printf '%s\n' gemini-4-hydrogen-{low,medium,high,xhigh} claude-opus-5-5-high gemini-pro-orchestrator-neon > "$FAKE/gemini-models"
printf '%s\n' grok-4.7 grok-4.7-build-fast grok-4.6 grok-4.5 grok-4.20 > "$FAKE/grok-models"

repo="$T/repo"; mkdir -p "$repo" && cd "$repo" && git init -q && echo hi > README.md && git add . && git commit -qm init
pass=0 fail=0
ok() { if eval "$2"; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi; }
models() { helper-models "$@"; }
newest() { models --brief | grep -qF -- "$1"; }
fresh_state() { rm -rf "$HELPER_STATE_DIR"; mkdir -p "$HELPER_STATE_DIR"; rm -f "$FAKE"/{calls.log,gemini-slow,gemini-reject,grok-slow,grok-reject,parallel.log,grok-parallel.log,work-sleep,grok-sleep,list-sleep}; }
last_call() { tail -1 "$FAKE/calls.log"; }

# --- picking ---
fresh_state; models --refresh > "$T/r.txt" 2>&1
ok "refresh reads both lists" '[ $(wc -l < "$HELPER_STATE_DIR/models-gemini") = 4 ] && [ $(wc -l < "$HELPER_STATE_DIR/models-grok") = 5 ]'
ok "claude and orchestrator ids are not Gemini models" '! grep -qE "claude|orchestrator" "$HELPER_STATE_DIR/models-gemini"'
ok "plain grok-4.7 is newest (not 4.20, not build-fast)" 'newest "grok grok-4.7" && ! newest "build-fast"'
r=$(ask-gemini --task review "q" < /dev/null); ok "review uses the newest Gemini at high effort" '[[ $r == "[gemini: agy gemini-4-hydrogen-high]"* ]]'
r=$(ask-grok --task read "q" < /dev/null); ok "grok uses its newest model" '[[ $r == "[grok: grok-4.7]"* ]]'

# --- learning new models ---
printf '%s\n' gemini-4-neon-{low,medium,high,xhigh} gemini-4-carbon-{low,medium,high} >> "$FAKE/gemini-models"
echo grok-5 >> "$FAKE/grok-models"
new=$(models --refresh 2>&1)
ok "new models are announced" 'grep -q "grok: new model(s): grok-5" <<< "$new" && grep -q "gemini-4-neon-high" <<< "$new"'
ok "neon beats carbon and hydrogen; grok-5 beats 4.7" 'newest "gemini gemini-4-neon, grok grok-5"'
ok "session line lists what is new" 'newest "new this week:"'
r=$(ask-gemini --task read "q" < /dev/null); ok "read uses neon at low effort" '[[ $r == "[gemini: agy gemini-4-neon-low]"* ]]'
echo gemini-4-xenon-high >> "$FAKE/gemini-models"; models --refresh > /dev/null 2>&1
ok "an unlisted new family counts as newer" 'newest "gemini gemini-4-xenon"'
r=$(ask-gemini --task read "q" < /dev/null); ok "a family without that effort gets the closest one" '[[ $r == "[gemini: agy gemini-4-xenon-high]"* ]]'
echo gemini-4.5-hydrogen-high >> "$FAKE/gemini-models"; models --refresh > /dev/null 2>&1
ok "a higher version beats any family" 'newest "gemini gemini-4.5-hydrogen"'
r=$(GEMINI_FAMILY=gemini-4-carbon ask-gemini --task review "q" < /dev/null); ok "GEMINI_FAMILY still pins a family" '[[ $r == "[gemini: agy gemini-4-carbon-high]"* ]]'
r=$(ask-grok --task read --model grok-4.5 "q" < /dev/null); ok "--model still wins" '[[ $r == "[grok: grok-4.5]"* ]]'
printf '%s\n' gemini-3.8-flash-high > "$FAKE/gemini-models"; models --refresh > /dev/null 2>&1
ok "a short, older list does not replace the saved one" 'newest "gemini gemini-4.5-hydrogen"'

# --- names without a version number (agy 1.6.4's real list, 27 Dec 2026) ---
fresh_state; printf '%s\n' gemini-4-hydrogen-{low,medium,high,xhigh} > "$FAKE/gemini-models"; models --refresh > /dev/null 2>&1
printf '%s\n' gemini-helium-{high,xhigh,medium,low} gemini-4-hydrogen-{high,xhigh,medium,low} > "$FAKE/gemini-models"
new=$(models --refresh 2>&1)
ok "an unnumbered new family is announced" 'grep -q "gemini-helium-high" <<< "$new"'
ok "an unnumbered new family beats the numbered older one" 'newest "gemini gemini-helium,"'
r=$(ask-gemini --task review "q" < /dev/null); ok "review uses helium at high effort" '[[ $r == "[gemini: agy gemini-helium-high]"* ]]'
printf '%s\n' gemini-4-neon-high >> "$FAKE/gemini-models"; models --refresh > /dev/null 2>&1
ok "helium is later than neon" 'newest "gemini gemini-helium,"'
printf '%s\n' gemini-4.5-neon-high >> "$FAKE/gemini-models"; models --refresh > /dev/null 2>&1
ok "an unnumbered name counts as the newest version listed, not older" 'newest "gemini gemini-helium,"'
printf '%s\n' gemini-xenon-high gemini-helium-high > "$FAKE/gemini-models"; models --refresh > /dev/null 2>&1
ok "a list with no numbers at all replaces a numbered one" 'newest "gemini gemini-xenon,"'

# --- background refresh never waits ---
# Judged by whether the list is still being read when the run returns, not by the run's own speed: a
# run takes 10 s on a loaded Windows PC.
fresh_state; printf '%s\n' gemini-4-neon-high > "$FAKE/gemini-models"; echo 30 > "$FAKE/list-sleep"
s=$(date +%s); r=$(ask-gemini --task review "q" < /dev/null); t=$(( $(date +%s) - s ))
ok "a run does not wait for the model list (${t}s of a 30 s read)" '[ ! -s "$HELPER_STATE_DIR/models-gemini" ] && [[ $r == *gemini-4-hydrogen-high* ]]'
for i in $(seq 1 90); do [ -s "$HELPER_STATE_DIR/models-gemini" ] && break; sleep 1; done
r=$(ask-gemini --task review "q" < /dev/null); ok "the next run uses the list read in the background" '[[ $r == "[gemini: agy gemini-4-neon-high]"* ]]'
rm -f "$FAKE/list-sleep"

# --- a model that runs out of time ---
fresh_state; printf '%s\n' grok-4.7 grok-4.6 grok-4.5 > "$FAKE/grok-models"; models --refresh > /dev/null 2>&1
echo '{"helper":"grok","task":"review","ok":true,"model":"grok-4.5"}' > "$HELPER_STATE_DIR/usage.jsonl"
echo grok-4.7 > "$FAKE/grok-slow"
r=$(ask-grok --task review --timeout 4 "q" < /dev/null); rc=$?
ok "a timeout says which model comes next (last one that worked)" '[ $rc = 3 ] && grep -q "timeout after 4s on grok-4.7; next review run uses grok-4.5" <<< "$r"'
r=$(ask-grok --task review --timeout 4 "q" < /dev/null)
ok "next run uses it and says why" '[[ $r == "[grok: grok-4.5] (newest grok-4.7 timed out"* ]]'
r=$(ask-grok --task read --timeout 4 "q" < /dev/null); rc=$?
ok "another task still tries the newest" '[ "$(last_call)" = "grok grok-4.7" ]'
rm -f "$FAKE/grok-slow"
r=$(ask-grok --task review --timeout 9 "q" < /dev/null)
ok "a longer time limit tries the newest again" '[[ $r == "[grok: grok-4.7]"* ]]'
r=$(ask-grok --task review --timeout 4 "q" < /dev/null)
ok "once it works it is back for good" '[[ $r == "[grok: grok-4.7]"* ]]'
ok "the session line is quiet about nothing set aside for review" '! models --brief | grep -q "for review"'
echo grok-4.7 > "$FAKE/grok-slow"
r=$(ask-grok --task review --timeout 10 "q" < /dev/null)
r=$(ask-grok --task review --timeout 4 "q" < /dev/null)
ok "one success of the newest does not lose the older good model" '[[ $r == "[grok: grok-4.5]"* ]]'
ok "the session line names what is set aside" 'models --brief | grep -q "set aside after a failure.*grok-4.7 for review"'

printf '%s\n' gemini-4-neon-high gemini-4-hydrogen-high > "$FAKE/gemini-models"; models --refresh > /dev/null 2>&1
echo gemini-4-neon-high > "$FAKE/gemini-slow"
r=$(ask-gemini --task review --timeout 2 "q" < /dev/null); rc=$?
ok "a silent gemini is set aside too" '[ $rc = 3 ] && grep -q "on gemini-4-neon-high; next review run uses gemini-4-hydrogen-high" <<< "$r"'
rm -f "$FAKE/gemini-slow"

# --- a whole family withdrawn ---
printf '%s\n' gemini-5-neon-{low,high} > "$FAKE/gemini-models"; models --refresh > /dev/null 2>&1
printf '%s\n' gemini-4-hydrogen-{low,high} > "$FAKE/gemini-models"; printf '%s\n' gemini-5-neon-{low,high} > "$FAKE/gemini-reject"
r=$(ask-gemini --task review "q" < /dev/null)
ok "a withdrawn newer version gives way in the same run" '[[ $r == "[gemini: agy gemini-4-hydrogen-high]"* ]]'
for i in 1 2 3 4 5 6 7 8 9 10 11 12; do node "$BIN/helper-models.js" mark grok "t$i" grok-4.7 0 x & done; wait
ok "parallel marks are all kept" '[ $(grep -c "^grok.t[0-9]" "$HELPER_STATE_DIR/model-marks") = 12 ]'

# --- a model the CLI rejects ---
fresh_state; printf '%s\n' grok-4.7 grok-4.6 grok-4.5 > "$FAKE/grok-models"; models --refresh > /dev/null 2>&1
echo grok-4.7 > "$FAKE/grok-reject"
r=$(ask-grok --task review "q" < /dev/null)
ok "grok: rejected model, same run uses the next one" '[[ $r == "[grok: grok-4.6] (grok-4.7 was rejected"* ]]'
printf '%s\n' gemini-4-neon-high gemini-4-hydrogen-high > "$FAKE/gemini-models"; models --refresh > /dev/null 2>&1
echo gemini-4-neon-high > "$FAKE/gemini-reject"
r=$(ask-gemini --task review "q" < /dev/null)
ok "gemini: rejected model, same run uses the next one" '[[ $r == "[gemini: agy gemini-4-hydrogen-high] (gemini-4-neon-high was rejected"* ]]'

# --- routing ---
fresh_state; printf '%s\n' gemini-4-neon-{low,high} > "$FAKE/gemini-models"; models --refresh > /dev/null 2>&1
r=$(ask-helper --task review "q" < /dev/null); ok "reviews go to grok first" '[[ $r == "[grok:"* ]]'
r=$(ask-helper --task read "q" < /dev/null); ok "reads go to gemini first" '[[ $r == "[gemini:"* ]]'
r=$(HELPER_WEB=1 ask-helper --task read "q" < /dev/null); ok "web research goes to grok first" '[[ $r == "[grok:"* ]]'
mkdir -p "$HELPER_STATE_DIR/sessions"; echo gemini > "$HELPER_STATE_DIR/sessions/s1"
r=$(HARNESS_SESSION_ID=s1 ask-helper --task review "q" < /dev/null); ok "the session choice still wins" '[[ $r == "[gemini:"* ]]'

# --- swarm ---
fresh_state; printf '%s\n' gemini-4-hydrogen-{low,medium,high} > "$FAKE/gemini-models"; models --refresh > /dev/null 2>&1
echo 3 > "$FAKE/work-sleep"; echo 3 > "$FAKE/grok-sleep"
cat > "$T/jobs.json" <<'EOF'
[ {"name":"one","task":"code","prompt":"write one\nsecond line"},
  {"name":"two","task":"code","size":"small","prompt":"write two"},
  {"name":"three","task":"code","prompt":"write three","review":false},
  {"name":"look","task":"read","prompt":"what is here"},
  {"name":"news","task":"read","web":true,"prompt":"search"} ]
EOF
r=$(ask-swarm --cwd "$repo" "$T/jobs.json" < /dev/null); rc=$?
[ $rc = 0 ] || echo "$r"
ok "swarm: all jobs answer" '[ $rc = 0 ]'
ok "swarm: three code branches, nothing merged" '[ $(git -C "$repo" branch --list "helper/*" | wc -l) = 3 ] && [ $(git -C "$repo" ls-files | wc -l) = 1 ]'
ok "swarm: at most 2 Gemini jobs at once, and they did run side by side" '[ "$(sort -n "$FAKE/parallel.log" | tail -1)" = 2 ]'
ok "swarm: grok reviews the gemini code, not the skipped job" 'grep -q -- "-- review of one --" <<< "$r" && grep -q -- "-- review of two --" <<< "$r" && ! grep -q -- "review of three" <<< "$r"'
# Git Bash hands the CLI a Windows path, with backslashes.
ok "swarm: the review runs inside the worktree with the diff" 'grep -qE "wt[/\\\\]repo-" "$FAKE/grok-cwd" && grep -q "written by gemini" "$FAKE/grok-prompt"'
ok "swarm: web job is grok's" 'grep -A2 "== news" <<< "$r" | grep -q "\[grok"'
ok "swarm: one Grok job at a time" '[ "$(sort -n "$FAKE/grok-parallel.log" | tail -1)" = 1 ] && [ $(wc -l < "$FAKE/grok-parallel.log") = 3 ]'
ok "swarm: a good run keeps the write block on" 'grep -q " ok" "$HELPER_STATE_DIR/code-last"'
r=$(ask-swarm --cwd "$repo" "$T/jobs.json" < /dev/null); rc=$?
ok "swarm: an earlier branch of the same name is left alone" '[ $rc = 4 ] && grep -q "already exists" <<< "$r" && [ $(git -C "$repo" branch --list "helper/*" | wc -l) = 3 ]'
for n in one two three; do ask-gemini --discard $n --cwd "$repo" > /dev/null 2>&1; done

echo 30 > "$FAKE/work-sleep"
echo '[{"name":"long","task":"code","prompt":"q"}]' > "$T/long.json"
ask-swarm --cwd "$repo" "$T/long.json" < /dev/null > "$T/stopped.txt" 2>&1 & swarm_pid=$!
sleep 6; kill -TERM $swarm_pid; wait $swarm_pid 2> /dev/null
ok "swarm: stopping it ends the helpers" '! ps -ef | grep -v grep | grep -q "$T/stubs/agy"'
ok "swarm: stopping it leaves no worktree or branch" '[ -z "$(git -C "$repo" branch --list "helper/*")" ] && [ ! -e "$HOME/wt/repo-long" ]'
rm -rf "$FAKE"/running.*
rm -f "$FAKE/work-sleep" "$FAKE/grok-sleep"

# The failing piece ends first and the good one last, so only ask-swarm's own record can say "fail".
echo '[{"name":"bad","task":"code","prompt":"FAILME"},{"name":"good","task":"code","prompt":"SLOWME","review":false},{"name":"fine","task":"read","prompt":"q"}]' > "$T/jobs.json"
printf 'grok %s quota\n' $(( $(date +%s) + 600 )) > "$HELPER_STATE_DIR/state"
r=$(HARNESS_SESSION_ID=s2 ask-swarm --cwd "$repo" "$T/jobs.json" < /dev/null); rc=$?
ok "swarm: a failed job is reported and the rest still answer" '[ $rc != 0 ] && grep -q "== bad (code):" <<< "$r" && grep -q "== fine (read): ok ==" <<< "$r"'
ok "swarm: a failed code piece lifts the write block" 'grep -q " fail s2" "$HELPER_STATE_DIR/code-last"'
ok "swarm: no worktree left behind by the failure" '[ -z "$(git -C "$repo" branch --list "helper/bad")" ]'
ask-gemini --discard good --cwd "$repo" > /dev/null 2>&1
ok "swarm: an option without its value does not hang" 'timeout 5 ask-swarm --cwd > /dev/null; [ $? = 4 ]'
rm -f "$HELPER_STATE_DIR/state"
mkdir -p "$HELPER_STATE_DIR/sessions"; echo off > "$HELPER_STATE_DIR/sessions/s3"
r=$(HARNESS_SESSION_ID=s3 ask-swarm --cwd "$repo" "$T/jobs.json" < /dev/null); ok "swarm: helpers off means no jobs" '[ $? = 3 ]'
for bad in 'nonsense' '[]' '[{"name":"A b","task":"read","prompt":"q"}]' '[{"name":"a","task":"code","web":true,"prompt":"q"}]'; do
  echo "$bad" | ask-swarm --cwd "$repo" - > /dev/null; ok "swarm: rejects $bad" '[ $? = 4 ]'
done

echo "$pass passed, $fail failed"
cd /; rm -rf "$T"
exit $((fail > 0))
