#!/usr/bin/env bash
# Stub tests for the write block, --size routing and the code-last record (no real helpers needed).
# Run from the repo root: bash tests/write-block-test.sh bin
BIN=$(readlink -f "${1:-bin}")
T=$(mktemp -d)
TW=$(cygpath -m "$T" 2>/dev/null || echo "$T")  # Windows node can't open MSYS /tmp paths
export HOME="$T/home" HELPER_STATE_DIR="$T/state"
mkdir -p "$HOME" "$HELPER_STATE_DIR" "$T/stubs"
unset CLAUDE_CODE_REMOTE HARNESS_LEVEL HARNESS_SESSION_ID
for h in gemini grok; do
  printf '#!/usr/bin/env bash\necho "[%s] ARGS: $*"\n' "$h" > "$T/stubs/ask-$h"
  chmod +x "$T/stubs/ask-$h"
done
export PATH="$T/stubs:$BIN:$PATH"
repo="$T/repo"; mkdir -p "$repo" && cd "$repo" && git init -q && echo hi > README.md && git add . \
  && git -c user.name=t -c user.email=t@x commit -qm init
pass=0 fail=0
ok() { if eval "$2"; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi; }

lines() { for i in $(seq 1 "$1"); do printf '    total_%s = compute_value(%s, factor=%s)\\n' "$2$i" "$i" "$i"; done; }
wjson() { # file content-lines prefix [session]
  printf '{"cwd":"%s","session_id":"%s","tool_name":"Write","tool_input":{"file_path":"%s","content":"%s"}}' \
    "$repo" "${4:-s1}" "$repo/$1" "$(lines "$2" "$3")"
}
hook() { harness-hook pre-write; }
blocked() { grep -q '"permissionDecision":"deny"'; }

out=$(wjson app.py 60 a | hook); ok "60 new lines in .py are blocked" 'printf "%s" "$out" | blocked'
ok "reason names the file and ask-helper" 'printf "%s" "$out" | grep -q "app.py" && printf "%s" "$out" | grep -q "ask-helper --task code --size"'
out=$(wjson app.py 30 a | hook); ok "30 new lines pass" '[ -z "$out" ]'
out=$(wjson notes.md 60 a | hook); ok "docs pass" '[ -z "$out" ]'
out=$(wjson config.json 60 a | hook); ok "config passes" '[ -z "$out" ]'
out=$(wjson build/gen.py 60 a | hook); ok "build folder passes" '[ -z "$out" ]'
out=$(HARNESS_LEVEL=conserve bash -c "$(declare -f wjson lines); wjson app.py 60 a" | HARNESS_LEVEL=conserve harness-hook pre-write)
ok "level conserve passes" '[ -z "$out" ]'
out=$(wjson app.py 60 a | CLAUDE_CODE_REMOTE=true harness-hook pre-write); ok "cloud session passes" '[ -z "$out" ]'

# Generated header
gj=$(printf '{"cwd":"%s","session_id":"s1","tool_name":"Write","tool_input":{"file_path":"%s","content":"// GENERATED CODE - DO NOT EDIT\\n%s"}}' "$repo" "$repo/x.dart" "$(lines 60 g)")
out=$(echo "$gj" | hook); ok "generated file passes" '[ -z "$out" ]'

# Extensionless: shebang counts, plain text doesn't
sj=$(printf '{"cwd":"%s","session_id":"s1","tool_name":"Write","tool_input":{"file_path":"%s","content":"#!/usr/bin/env bash\\n%s"}}' "$repo" "$repo/bin/tool" "$(lines 60 s)")
out=$(echo "$sj" | hook); ok "extensionless script is blocked" 'printf "%s" "$out" | blocked'
out=$(wjson LICENSE 60 a | hook); ok "extensionless text passes" '[ -z "$out" ]'

# Edit and MultiEdit
ej=$(printf '{"cwd":"%s","session_id":"s1","tool_name":"Edit","tool_input":{"file_path":"%s","old_string":"x = 1","new_string":"x = 1\\n%s"}}' "$repo" "$repo/app.py" "$(lines 12 e)")
out=$(echo "$ej" | hook); ok "small Edit passes" '[ -z "$out" ]'
mj=$(printf '{"cwd":"%s","session_id":"s1","tool_name":"MultiEdit","tool_input":{"file_path":"%s","edits":[{"old_string":"a","new_string":"%s"},{"old_string":"b","new_string":"%s"}]}}' "$repo" "$repo/app.py" "$(lines 25 m)" "$(lines 25 n)")
out=$(echo "$mj" | hook); ok "MultiEdit adding 50 lines is blocked" 'printf "%s" "$out" | blocked'
# Edit that only rewrites lines already in old_string
rj=$(printf '{"cwd":"%s","session_id":"s1","tool_name":"Edit","tool_input":{"file_path":"%s","old_string":"%s","new_string":"%s\\nprint(1)"}}' "$repo" "$repo/app.py" "$(lines 60 r)" "$(lines 60 r)")
out=$(echo "$rj" | hook); ok "Edit keeping existing lines passes" '[ -z "$out" ]'

# Moved code: the same lines already exist in another file of the repo
printf "$(lines 60 mv)" > "$repo/old_module.py"
out=$(wjson new_module.py 60 mv | hook); ok "moved code passes" '[ -z "$out" ]'
ok "move is logged" 'grep -q "result=allowed-moved" "$HELPER_STATE_DIR/hooks.log"'
rm -f "$repo/old_module.py"

# Both helpers out
now=$(date +%s)
printf 'grok %s quota\ngemini %s quota\n' $((now + 3600)) $((now + 3600)) > "$HELPER_STATE_DIR/state"
out=$(wjson app.py 60 a | hook); ok "both helpers out passes" '[ -z "$out" ]'
printf 'grok %s quota\n' $((now + 3600)) > "$HELPER_STATE_DIR/state"
out=$(wjson app.py 60 a | hook); ok "one helper out still blocks" 'printf "%s" "$out" | blocked'
rm -f "$HELPER_STATE_DIR/state"

# Recent helper code outcome
for o in fail no_changes text; do
  echo "$now $o s1" > "$HELPER_STATE_DIR/code-last"
  out=$(wjson app.py 60 a | hook); ok "after a $o code run, same session passes" '[ -z "$out" ]'
done
echo "$now fail s2" > "$HELPER_STATE_DIR/code-last"
out=$(wjson app.py 60 a s1 | hook); ok "another session's failure still blocks" 'printf "%s" "$out" | blocked'
echo "$now ok s1" > "$HELPER_STATE_DIR/code-last"
out=$(wjson app.py 60 a | hook); ok "after a successful worktree run, still blocks" 'printf "%s" "$out" | blocked'
echo "$((now - 4000)) fail s1" > "$HELPER_STATE_DIR/code-last"
out=$(wjson app.py 60 a | hook); ok "an old failure (past grace) still blocks" 'printf "%s" "$out" | blocked'
rm -f "$HELPER_STATE_DIR/code-last"

# Override word
pj=$(printf '{"cwd":"%s","session_id":"s1","prompt":"fix it fast\\nhelpers: claude"}' "$repo")
note=$(echo "$pj" | harness-hook prompt)
ok "helpers: claude is saved and confirmed" '[ "$(cat "$HELPER_STATE_DIR/sessions/s1")" = claude ] && printf "%s" "$note" | grep -q "lifted the write block"'
out=$(wjson app.py 60 a | hook); ok "override lifts the block" '[ -z "$out" ]'
out=$(wjson app.py 60 a s3 | hook); ok "override is per session" 'printf "%s" "$out" | blocked'
echo "$(printf '{"cwd":"%s","session_id":"s1","prompt":"helpers: auto"}' "$repo")" | harness-hook prompt > /dev/null
out=$(wjson app.py 60 a | hook); ok "helpers: auto puts the block back" 'printf "%s" "$out" | blocked'

# Per-repo opt-out
git -C "$repo" config harness.writeBlock false
out=$(wjson app.py 60 a | hook); ok "git config harness.writeBlock false passes" '[ -z "$out" ]'
git -C "$repo" config --unset harness.writeBlock

# Session start text and default level
ss=$(printf '{"cwd":"%s","session_id":"s9"}' "$repo" | harness-hook session-start)
ok "session-start says level max and write block on" 'printf "%s" "$ss" | grep -q "level for this session: max" && printf "%s" "$ss" | grep -q "Write block is on"'

# --size routing through ask-helper (stub helpers echo their args; the stub gemini answers first)
r=$(ask-helper --task code --size small "spec"); ok "--size small gives gemini effort medium" 'printf "%s" "$r" | grep -q -- "--effort medium"'
r=$(ask-helper --task code --size large "spec"); ok "--size large gives gemini effort high" 'printf "%s" "$r" | grep -q -- "--effort high"'
r=$(ask-helper --task code --size small --effort low "spec"); ok "explicit --effort wins" 'printf "%s" "$r" | grep -q -- "--effort low" && ! printf "%s" "$r" | grep -q -- "--effort medium"'
r=$(ask-helper --task read --size small "q"); ok "--size leaves reads alone" '! printf "%s" "$r" | grep -q -- "--effort"'
r=$(ask-helper --task code --size small --prefer grok "spec"); ok "grok first gets no effort" 'printf "%s" "$r" | head -1 | grep -q "^\[grok\]" && ! printf "%s" "$r" | grep -q -- "--effort"'
r=$(ask-helper --task code --size huge "spec"); ok "bad --size is an error" 'printf "%s" "$r" | grep -q "bad --size"'

# code-last record from the wrappers' exit trap
rec() { # rc worktree no_changes
  ( HELPER=gemini; LIBDIR=$BIN; . "$BIN/helper-lib.sh"; TASK=code; work=$(mktemp -d); WORKTREE=$2; WT_NO_CHANGES=$3
    HARNESS_SESSION_ID=s1 ledger_record "$1" ) > /dev/null 2>&1
  cut -d' ' -f2- "$HELPER_STATE_DIR/code-last"
}
ok "record: failed run" '[ "$(rec 3 wt "")" = "fail s1" ]'
ok "record: text run" '[ "$(rec 0 "" "")" = "text s1" ]'
ok "record: empty worktree" '[ "$(rec 0 wt 1)" = "no_changes s1" ]'
ok "record: worktree with changes" '[ "$(rec 0 wt "")" = "ok s1" ]'

# install-hooks registers PreToolUse
CLAUDE_SETTINGS="$T/settings.json" harness-install-hooks --dry-run > "$T/dry.json" 2> /dev/null
ok "install adds a PreToolUse Write|Edit|MultiEdit hook" 'node -e "const s=require(\"$TW/dry.json\"); const g=s.hooks.PreToolUse[0]; process.exit(g.matcher===\"Write|Edit|MultiEdit\" && g.hooks[0].command.endsWith(\"pre-write\") ? 0 : 1)"'

echo "$pass passed, $fail failed"
rm -rf "$T"
exit $((fail > 0))
