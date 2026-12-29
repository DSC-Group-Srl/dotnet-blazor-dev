#!/usr/bin/env bash
# Self-test for run_guard.sh in a throwaway project. Sends no telemetry, touches no real state.
set -u
export BLZ_METRICS_EXCLUDE=1 BLZ_METRICS_APPINSIGHTS_DISABLE=1 HOOK_EVENT_DISABLE=1
unset BLZ_ISSUE_RUN_GUARD_DISABLE BLZ_ASSUME_INITIALIZED CLAUDE_PROJECT_DIR HOOK_AGENT
H="$(cd "$(dirname "$0")" && pwd)/run_guard.sh"
T="$(mktemp -d)"; trap 'cd /; rm -rf "$T"' EXIT
export BLZ_LIVE_DIR="$T/live" ALDC_LIVE_DIR="$T/aldc" CLAUDE_PLUGIN_DATA="$T/data"
mkdir -p "$T/aldc" "$T/p/.claude/rules" "$T/p/requirements/in-progress/0042-x" "$T/plain"
: > "$T/p/.claude/rules/csharp-guidelines.md"
git -c init.defaultBranch=main init -q "$T/p" && git -C "$T/p" checkout -q -b feature/0042-x
FAIL=0
launch() { printf '{"session_id":"%s","tool_name":"Agent","tool_input":{"subagent_type":"%s","prompt":"%s"}}' "$1" "$2" "$3"; }
run() { ( cd "$T/${4:-p}" && launch "$1" "$2" "$3" | bash "$H" ); }
verdict() {
  local got=PASS; case "$3" in *'"deny"'*) got=DENY ;; ?*) got=OTHER ;; esac
  [ "$got" = "$2" ] && echo "ok   $1" || { echo "FAIL $1 (want $2, got ${3:0:200})"; FAIL=1; }
}
holds() { [ "$(cat "$T/live/$2.issue" 2>/dev/null)" = "$3" ] && echo "ok   $1" || { echo "FAIL $1"; FAIL=1; }; }

DEV=blazor-dev:blazor-developer
out="$(run sess-0001 $DEV 'Fix the total')"
verdict "developer without an Issue: asked" DENY "$out"
case "$out" in *AskUserQuestion*"rilancia blazor-dev:blazor-developer"*) echo "ok   says what to do" ;; *) echo "FAIL message"; FAIL=1 ;; esac
verdict "conductor without an Issue: asked" DENY "$(run sess-0001 blazor-conductor 'Run the plan')"
verdict "none only in the brief: asked" DENY "$(run sess-0001 $DEV 'BC Issue: none')"
verdict "number in the brief: starts" PASS "$(run sess-0002 $DEV 'Fix it. BC Issue: 4821')"
holds "number in the brief: recorded" sess-0002 4821
out="$(run sess-0002 $DEV 'Second task. BC Issue: 77')"
case "$out" in *'"deny"'*) echo "FAIL second Issue denied"; FAIL=1 ;; *"dalla Issue 4821 alla Issue 77"*) echo "ok   a second Issue in the brief: starts and says so" ;; *) echo "FAIL second Issue: ${out:0:160}"; FAIL=1 ;; esac
holds "a second Issue in the brief: linked" sess-0002 77
verdict "asked once per session" PASS "$(run sess-0002 $DEV 'Another fix')"
( cd "$T/p" && python "$(dirname "$H")/../metrics/emit.py" BlzIssue issueNo=none source=user --session sess-0003 ) >/dev/null 2>&1
verdict "recorded none: starts" PASS "$(run sess-0003 $DEV 'Fix it')"
printf 77 > "$T/aldc/sess-0004.issue"
verdict "answer given to bc-dev: not asked twice" PASS "$(run sess-0004 $DEV 'Fix it')"
holds "answer given to bc-dev: copied" sess-0004 77
SPEC="$T/p/requirements/in-progress/0042-x/0042-x.spec.md"
printf '# x\n\n**Branch:** `feature/0042-x`\n**BC Issue:** 55\n' > "$SPEC"
verdict "spec of the branch names it: starts" PASS "$(run sess-0005 $DEV 'Fix it')"
holds "spec of the branch: recorded" sess-0005 55
printf '# x\n\n**Branch:** `feature/0042-x`\n**BC Issue:** none\n' > "$SPEC"
verdict "spec says none: starts" PASS "$(run sess-0006 $DEV 'Fix it')"
holds "spec says none: recorded" sess-0006 none
rm "$SPEC"
verdict "other agents are not asked" PASS "$(run sess-0007 blazor-dev:blazor-triage 'Look')"
verdict "bc-dev's agents are not ours" PASS "$(run sess-0007 bc-dev:al-developer 'Fix')"
verdict "launch from a subagent: not asked" PASS "$(HOOK_AGENT=blazor-triage run sess-0007 $DEV 'Fix')"
verdict "project without blazor-dev rules: not asked" PASS "$(run sess-0007 $DEV 'Fix' plain)"
verdict "kill switch" PASS "$(BLZ_ISSUE_RUN_GUARD_DISABLE=1 run sess-0007 $DEV 'Fix')"
exit "$FAIL"
