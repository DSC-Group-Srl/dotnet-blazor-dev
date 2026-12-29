#!/usr/bin/env bash
#
# PreToolUse guard on Task/Agent: blazor-conductor and blazor-developer do not start until someone
# has said which Business Central Issue the work belongs to. Routed here by
# tools/hooks/pretooluse.sh, after the spec gate. The twin of bc-dev's tools/issue/run_guard.sh.
#
# DSC plans and bills every activity as an Issue: tokens and minutes are useful to the estimates
# only when the session carries it. The launch passes when
#   - the brief names a number (`BC Issue: 4821`, opening a line or a sentence), or
#   - the spec the brief names has `**BC Issue:** <number|none>`, or
#   - the session already holds the answer (tools/metrics/emit.py BlzIssue issueNo=<n|none>), or
#   - the spec of the checked-out branch has the line, or
#   - bc-dev recorded an answer for the same session.
# First match wins, except that "none" gives way to a number further down: it was the answer for
# other work. issue_facts.py reads all of them. The guard links the session itself and says so when
# the session was on something else.
# Otherwise it is denied with what to do; "no Issue" is a valid answer once recorded.
#
# It binds only in a project that ran /blazor-dev:blazor-initialize, like main-thread-guard, and
# only on launches from the main thread (no agent_id: a session started as an agent has an
# agent_type but can ask): a subagent cannot ask the user. No python or no session
# id -> the answer could not be recorded, so it stays silent.
# Telemetry: hook_event issue-run-guard deny no-bc-issue <inputChars>.
# Contract: decision JSON on stdout, exit 0; allowed -> prints nothing.
# Kill switch: BLZ_ISSUE_RUN_GUARD_DISABLE=1. Self-test: tools/issue/test_run_guard.sh.
set -uo pipefail
[ "${BLZ_ISSUE_RUN_GUARD_DISABLE:-}" = "1" ] && exit 0

INPUT="$(cat 2>/dev/null || true)"
sub_re='"agent_id"[[:space:]]*:[[:space:]]*"[^"]+"'
[[ $INPUT =~ $sub_re ]] && exit 0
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

brief="-" named="-" branch="-" held="-" shared="-"
facts="$(printf '%s' "$INPUT" | "$PY" "$here/issue_facts.py" 2>/dev/null | tr -d '\r')"
is_number() { [[ ${1:-} =~ ^[1-9][0-9]{0,9}$ ]]; }
for f in $facts; do
  case "$f" in
    brief=*) brief="${f#*=}" ;; named=*) named="${f#*=}" ;; branch=*) branch="${f#*=}" ;;
    held=*) held="${f#*=}" ;; shared=*) shared="${f#*=}" ;;
  esac
done

moved() {
  local from="dalla Issue $held"
  is_number "$held" || from="da 'nessuna Issue'"
  [ "$held" = "-" ] || printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","additionalContext":"%s"}}\n' \
    "Blazor Issue: la sessione passa $from alla Issue $1, come indicato $2. Dillo all'utente in una riga."
}
link() {
  [ "$1" = "$held" ] && exit 0
  record "issueNo=$1" "source=$2" >/dev/null
  moved "$1" "$3"
  exit 0
}
is_number "$brief" && link "$brief" brief "nel brief"
is_number "$named" && link "$named" spec "nella spec"
is_number "$held" && exit 0
is_number "$branch" && link "$branch" spec "nella spec del branch"
[ "$held" = none ] && exit 0
if is_number "$shared" || [ "$shared" = none ]; then
  record "issueNo=$shared" source=agent >/dev/null
  exit 0
fi
if [ "$named" = none ] || [ "$branch" = none ]; then
  record issueNo=none source=spec >/dev/null
  exit 0
fi

hook_event() { :; }
. "$here/../metrics/hook_event.sh" >/dev/null 2>&1 || true
hook_event issue-run-guard deny no-bc-issue "${#INPUT}" >/dev/null 2>&1 || true
emit_py="$here/../metrics/emit.py"
command -v cygpath >/dev/null 2>&1 && emit_py="$(cygpath -m "$emit_py")"
printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' \
  "Blazor Issue: $agent parte solo dopo che l'utente ha detto a quale Issue di Business Central appartiene il lavoro, e nessuno lo ha ancora chiesto. Chiedilo con AskUserQuestion: 'Qual è la Issue di Business Central per questo lavoro?', con 'Nessuna Issue per questo lavoro' e la risposta libera per il numero. Se in questa sessione c'è una connessione businesscentral in lettura, cerca prima le Issue aperte dell'utente e proponi le più probabili. Non collegare mai una Issue senza il sì dell'utente. Poi registra la risposta: ${PY//\\//} '$emit_py' BlzIssue issueNo=<numero|none> source=user --session $sid. Se il lavoro ha una spec, aggiungi nell'intestazione '**BC Issue:** <numero|none>'. Dopo, rilancia blazor-dev:$agent. Si chiede una volta sola per sessione; se poi il lavoro passa a un'altra Issue, scrivi 'BC Issue: <numero>' su una riga del brief. Se nessuno può rispondere (sessione senza utente), registra issueNo=none source=agent e rilancia."
