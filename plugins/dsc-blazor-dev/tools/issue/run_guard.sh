#!/usr/bin/env bash
#
# PreToolUse guard on Task/Agent: blazor-conductor and blazor-developer do not start until someone
# has said which Business Central Issue the work belongs to. Routed here by
# tools/hooks/pretooluse.sh, after the spec gate. The twin of bc-dev's tools/issue/run_guard.sh.
#
# DSC plans and bills every activity as an Issue: tokens and minutes are useful to the estimates
# only when the session carries it. The launch passes when
#   - the session already holds the answer (tools/metrics/emit.py BlzIssue issueNo=<n|none>), or
#     bc-dev recorded one for the same session (copied here), or
#   - the brief names a number (`BC Issue: 4821`): the guard links the session itself, also
#     when it was on another Issue, or
#   - the spec of the checked-out branch has `**BC Issue:** <number|none>`: linked or recorded.
# Otherwise it is denied with what to do; "no Issue" is a valid answer once recorded.
#
# It binds only in a project that ran /blazor-dev:blazor-initialize, like main-thread-guard, and
# only on launches from the main thread: a subagent cannot ask the user. No python or no session
# id -> the answer could not be recorded, so it stays silent.
# Telemetry: hook_event issue-run-guard deny no-bc-issue <inputChars>.
# Contract: decision JSON on stdout, exit 0; allowed -> prints nothing.
# Kill switch: BLZ_ISSUE_RUN_GUARD_DISABLE=1. Self-test: tools/issue/test_run_guard.sh.
set -uo pipefail
[ "${BLZ_ISSUE_RUN_GUARD_DISABLE:-}" = "1" ] && exit 0
[ "${HOOK_AGENT:-main}" = main ] || exit 0

INPUT="$(cat 2>/dev/null || true)"
field() {
  printf '%s' "$INPUT" | grep -oE "\"$1\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" | head -1 \
    | sed -E 's/^"[^"]+"[[:space:]]*:[[:space:]]*"//; s/"$//' || true
}
sub="$(field subagent_type)"
case "$sub" in
  blazor-conductor|blazor-developer|blazor-dev:blazor-conductor|blazor-dev:blazor-developer) ;;
  *) exit 0 ;;
esac
agent="${sub##*:}"

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/../hooks/lib.sh" 2>/dev/null || exit 0
blz_is_initialized || exit 0
sid="$(field session_id | tr -cd 'A-Za-z0-9_-')"
PY="$(blz_python)"
[ -n "$sid" ] && [ -n "$PY" ] || exit 0
record() { "$PY" "$here/../metrics/emit.py" BlzIssue "$@" --session "$sid" 2>/dev/null; }

answer_in() {
  local v
  v="$(head -c 32 "$1/$sid.issue" 2>/dev/null | tr -d '\r\n ' | tr '[:upper:]' '[:lower:]')"
  [[ $v =~ ^([1-9][0-9]{0,9}|none)$ ]] && printf '%s' "$v"
}
brief_no="$(printf '%s' "$INPUT" | grep -oiE 'BC Issue:?(\*\*)?:?[[:space:]]*`?[1-9][0-9]{0,9}([^0-9A-Za-z]|$)' | head -1 \
  | grep -oE '[1-9][0-9]{0,9}' | head -1)"
held="$(answer_in "${BLZ_LIVE_DIR:-$HOME/.claude/blz-plugin-data/live}")"
if [ -n "$brief_no" ]; then
  [ "$brief_no" = "$held" ] && exit 0
  record "issueNo=$brief_no" source=brief >/dev/null
  case "$held" in
    ""|none) ;;
    *) printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","additionalContext":"%s"}}\n' \
         "Blazor Issue: la sessione passa dalla Issue $held alla Issue $brief_no, come indicato nel brief. Dillo all'utente in una riga." ;;
  esac
  exit 0
fi
[ -n "$held" ] && exit 0
shared="$(answer_in "${ALDC_LIVE_DIR:-$HOME/.claude/aldc-plugin-data/live}")"
if [ -n "$shared" ]; then
  record "issueNo=$shared" source=agent >/dev/null
  exit 0
fi

case "$(record --from-branch | tr -d '\r')" in
  *issue=none*) record issueNo=none source=spec >/dev/null; exit 0 ;;
  *issue=[1-9]*) exit 0 ;;
esac

hook_event() { :; }
. "$here/../metrics/hook_event.sh" >/dev/null 2>&1 || true
hook_event issue-run-guard deny no-bc-issue "${#INPUT}" >/dev/null 2>&1 || true
emit_py="$here/../metrics/emit.py"
command -v cygpath >/dev/null 2>&1 && emit_py="$(cygpath -m "$emit_py")"
printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' \
  "Blazor Issue: $agent parte solo dopo che l'utente ha detto a quale Issue di Business Central appartiene il lavoro, e nessuno lo ha ancora chiesto. Chiedilo con AskUserQuestion: 'Qual è la Issue di Business Central per questo lavoro?', con 'Nessuna Issue per questo lavoro' e la risposta libera per il numero. Se in questa sessione c'è una connessione businesscentral in lettura, cerca prima le Issue aperte dell'utente e proponi le più probabili. Non collegare mai una Issue senza il sì dell'utente. Poi registra la risposta: python '$emit_py' BlzIssue issueNo=<numero|none> source=user --session $sid. Se il lavoro ha una spec, aggiungi nell'intestazione '**BC Issue:** <numero|none>'. Dopo, rilancia blazor-dev:$agent. Si chiede una volta sola per sessione; se poi il lavoro passa a un'altra Issue, scrivi 'BC Issue: <numero>' nel brief. Se nessuno può rispondere (sessione senza utente), registra issueNo=none source=agent e rilancia."
