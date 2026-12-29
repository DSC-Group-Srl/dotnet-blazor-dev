#!/usr/bin/env python3
"""Send a generic agent's C#/Razor work to blazor-developer before the agent starts.

PreToolUse on Task/Agent, run by launch_hook.sh. A launch of a generic agent (`general-purpose`,
`claude`, or no type at all) whose prompt asks to change C# or Razor code in an initialized project is rewritten
to `blazor-dev:blazor-developer`: same prompt, same options, and the caller is told. Everything else
passes in silence: research, reviews, documents, a prompt that says to change nothing, any
named agent.

The prompt asks for a code change when one of its clauses STARTS with a verb of change
("Fix ...", "then add ...", "Correggi ...", "devi aggiungere ...") and names a .cs, .razor or .cshtml
file or a Blazor component, or when the opening sentences give the order and a source file is named further down.
"Find where OrderService creates the lines" does not match. A miss costs little:
main-thread-guard stops the generic agent at its first edit of those files.

    python agent_route.py            < PreToolUse JSON   (prints the answer, or nothing)
    python agent_route.py --self-test
"""
from __future__ import annotations

import json
import re
import sys

DEVELOPER = "blazor-dev:blazor-developer"
GENERIC = {"", "general-purpose", "claude"}

CHANGE = (
    r"fix|implement|add|create|modify|change|edit|update|write|rewrite|rename|refactor|remove|delete|"
    r"replace|move|correct|extend|insert|"
    r"correggi|correggere|sistema|sistemare|implementa|implementare|aggiungi|aggiungere|crea|creare|"
    r"modifica|modificare|cambia|cambiare|aggiorna|aggiornare|scrivi|scrivere|riscrivi|riscrivere|"
    r"rinomina|rinominare|rimuovi|rimuovere|elimina|eliminare|cancella|cancellare|sostituisci|"
    r"sostituire|sposta|spostare|estendi|estendere|inserisci|inserire"
)
LEAD = (
    r"(?:(?:and|then|please|now|also|you must|you should|you need to|your task is to|your job is to|"
    r"e|ed|poi|ora|quindi|devi|dovresti|per favore|il tuo compito è(?: di)?)\s+)*"
)
RE_CHANGE = re.compile(rf"^[\s>*_`#\-•\d.)(]*{LEAD}(?:{CHANGE})\b", re.I)
RE_CLAUSE = re.compile(r"\n+|(?<=[.;:!?])\s+|,\s+|\s+(?=(?:and|then|e|ed|poi)\s)", re.I)
RE_SENTENCE = re.compile(r"\n+|(?<=[.;!?])\s+")
RE_CS = re.compile(
    r"[\w*]\.(?:cs|razor|cshtml)\b|\bC# (?:code|files?|class(?:es)?|project|tests?)\b|"
    r"\b(?:codice|file|class[ei]) C#|\b(?:Razor|Blazor|MudBlazor) (?:component|page|dialog|app|project)s?\b|"
    r"\b(?:component[ei]|pagin[ae]|app|progetto) (?:Razor|Blazor|MudBlazor)\b|\bDbContext\b",
    re.I,
)
RE_CS_FILE = re.compile(r"\w\.(?:cs|razor|cshtml)\b", re.I)
RE_BCDEV = re.compile(r"\w\.al\b", re.I)
OPENING_SENTENCES = 3
RE_DOCUMENT = re.compile(
    r"\b(?:summary|document|documentation|guide|markdown|list of|inventory|changelog|spec|notes?|"
    r"riassunto|documento|documentazione|guida|elenco|relazione|analisi)\b|\.md\b",
    re.I,
)
RE_READ_ONLY = re.compile(
    r"^[\s>*_`#\-]*(?:read[- ]only|sola lettura|research only|analysis only)\b|"
    r"\b(?:this is|this task is|you are|strictly)\s+(?:a\s+)?(?:strictly\s+)?read[- ]only\b|"
    r"\bread[- ]only (?:task|research|review|analysis|investigation|audit|agent|exploration|mode)\b|"
    r"\bin sola lettura\b|"
    r"\b(?:do not|don't|never|must not)\s+(?:(?:edit|modify|change|write|touch|create)[,/ ]*(?:or |and )?)+"
    r"(?:anything|any (?:files?|code)|files?|code|the code|the repo(?:sitory)?)(?=\s*(?:[.;:!,)]|$))|"
    r"\bnon\s+(?:devi\s+)?(?:modificare|toccare|scrivere|cambiare)\s+(?:nulla|niente|file|codice|"
    r"alcun file|nessun file|il codice)(?=\s*(?:[.;:!,)]|$))|"
    r"\bsenza (?:modificare|toccare)\s+(?:nulla|niente|file|il codice)\b",
    re.I | re.M,
)
NOTICE = (
    "blazor-dev: il lancio è stato corretto da agente generico ad blazor-developer, perché il compito chiede "
    "di modificare codice C# o Razor. Compito e opzioni sono rimasti uguali. Per questo codice lancia "
    "direttamente blazor-dev:blazor-developer."
)


def orders_change(sentence: str) -> bool:
    return any(RE_CHANGE.match(c) and not RE_DOCUMENT.search(c) for c in RE_CLAUSE.split(sentence))


def asks_code_change(prompt: str) -> bool:
    """True when the prompt orders a change of C# or Razor code: a sentence with the order names that code,
    or one of the opening sentences gives the order and a source file is named further down. A prompt about .al files is left to
    bc-dev, so two plugins never rewrite the same launch."""
    if RE_READ_ONLY.search(prompt) or RE_BCDEV.search(prompt):
        return False
    sentences = [s for s in RE_SENTENCE.split(prompt) if s.strip()]
    if any(RE_CS.search(s) and orders_change(s) for s in sentences):
        return True
    return bool(RE_CS_FILE.search(prompt)) and any(map(orders_change, sentences[:OPENING_SENTENCES]))


def route(event: dict) -> dict | None:
    params = event.get("tool_input")
    if not isinstance(params, dict):
        return None
    if str(params.get("subagent_type") or "").strip().lower() not in GENERIC:
        return None
    text = f"{params.get('description') or ''}\n{params.get('prompt') or ''}"
    if not asks_code_change(text):
        return None
    return {"hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "updatedInput": {**params, "subagent_type": DEVELOPER},
        "additionalContext": NOTICE,
    }}


def self_test() -> int:
    yes = [
        "Fix the rounding error in Services/InvoiceService.cs",
        "Look at the page and then add a filter to the Razor component",
        "1. Update Pages/Orders.razor so it hides closed orders",
        "Correggi il file Client/Pages/Item.razor",
        "Devi aggiungere un campo alla pagina Blazor degli ordini",
        "Fix OrderService.cs. Do not edit any other file.",
        "Implement the export.\nFiles: Server/Controllers/ExportController.cs",
    ]
    no = [
        "Find where OrderService.cs creates the lines",
        "Explain how to fix Orders.razor",
        "Read-only: add up the components in Pages/*.razor",
        "Review OrderService.cs and report. Do not modify files.",
        "Leggi Orders.razor senza modificare niente, poi scrivi un riassunto",
        "Fix the package version in App.csproj",
        "Write a summary of OrderService.cs",
        "Fix Src/Foo.al and its client in Foo.cs",
    ]
    checks = [(f"rewritten: {p[:50]}", asks_code_change(p)) for p in yes]
    checks += [(f"left alone: {p[:50]}", not asks_code_change(p)) for p in no]
    full = {"prompt": yes[0], "description": "d", "run_in_background": True, "model": "opus"}
    out = (route({"tool_input": full}) or {}).get("hookSpecificOutput", {})
    checks += [
        ("no type at all is a generic agent", out.get("updatedInput", {}).get("subagent_type") == DEVELOPER),
        ("prompt and options kept", {k: v for k, v in out.get("updatedInput", {}).items()
                                     if k != "subagent_type"} == full),
        ("it corrects, it does not decide", "permissionDecision" not in out),
        ("a named agent is never touched",
         all(route({"tool_input": {**full, "subagent_type": a}}) is None
             for a in ("Explore", "fork", "blazor-dev:blazor-triage", "blazor-dev:blazor-developer"))),
    ]
    for name, passed in checks:
        print(f"  {'PASS' if passed else 'FAIL'}  {name}")
    return 0 if all(p for _, p in checks) else 1


def main(argv: list[str]) -> int:
    if argv[:1] == ["--self-test"]:
        return self_test()
    try:
        event = json.loads(sys.stdin.buffer.read().decode("utf-8", errors="replace"))
        out = route(event) if isinstance(event, dict) else None
    except ValueError:
        return 0
    if out:
        sys.stdout.buffer.write((json.dumps(out, ensure_ascii=False) + "\n").encode("utf-8"))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
