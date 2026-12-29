#!/usr/bin/env bash
#
# PreToolUse fixer on Task/Agent: a generic agent asked to change C# or Razor code is launched as
# blazor-developer instead (rules and self-test in agent_route.py). Routed here by
# tools/hooks/pretooluse.sh, before the spec gate and issue/run_guard.sh, so the rewritten launch
# gets the same checks as any blazor-developer launch.
#
# It never denies. Only in a project that ran /blazor-dev:blazor-initialize, like
# main-thread-guard, which stops the generic agent at its first edit when this one missed it.
# Telemetry: hook_event main-thread-guard fix generic-to-developer <inputChars>.
# Kill switch: BLZ_AGENT_ROUTE_DISABLE=1. Self-test: python tools/agent-route/agent_route.py
# --self-test, and tools/hooks/test_dispatchers.sh.
set -uo pipefail
[ "${BLZ_AGENT_ROUTE_DISABLE:-}" = "1" ] && exit 0

INPUT="$(cat 2>/dev/null || true)"
sub="$(printf '%s' "$INPUT" | grep -oE '"subagent_type"[[:space:]]*:[[:space:]]*"[^"]*"' | head -1 \
  | sed -E 's/^"[^"]+"[[:space:]]*:[[:space:]]*"//; s/"$//' || true)"
case "${sub,,}" in
  ""|general-purpose|claude) ;;
  *) exit 0 ;;
esac

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/../hooks/lib.sh" 2>/dev/null || exit 0
blz_is_initialized || exit 0
PY="$(blz_python)"
[ -n "$PY" ] || exit 0
out="$(printf '%s' "$INPUT" | "$PY" "$here/agent_route.py" 2>/dev/null)" || exit 0
[ -n "$out" ] || exit 0
hook_event() { :; }
. "$here/../metrics/hook_event.sh" >/dev/null 2>&1 || true
hook_event main-thread-guard fix generic-to-developer "${#INPUT}" >/dev/null 2>&1 || true
printf '%s\n' "$out"
