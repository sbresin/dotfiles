---
description: Break down where this session's context window is being spent.
---

Run the context audit and interpret the result for me.

```bash
opencode-context-audit $ARGUMENTS
```

Then summarise:

1. The three largest single line items, with their token cost and share of the total.
2. Whether the `unreconciled delta` is small (under ~2%). If it is not, say so plainly
   and treat the breakdown as incomplete — do not present it as authoritative.
3. Any `UNATTRIBUTED SYSTEM TEXT` previews, with your best identification of what
   they are and where they come from.
4. Concrete reductions worth making, cheapest-first, with the tokens each would
   save. Prefer changes that remove whole categories (a disabled MCP server, a
   pruned skill directory) over shaving individual descriptions.

The report has three sections. `SYSTEM PROMPT` and `TOOL SCHEMAS` are the fixed
cost you pay on every request. `MESSAGES` is the conversation, and it separates
real content from per-request injections — the superpowers preamble, the
plan-mode reminder, and opencode re-injecting AGENTS.md as a `<system-reminder>`
on read results. An injection that recurs is worth far more attention than its
single-occurrence cost suggests.

Useful flags: `--first-request` reports the session's first request, which is
pure startup overhead with no accumulated transcript; `--detail` lists every
tool; `--top N` changes how many per group; `--offline` skips the count_tokens
API and uses calibrated ratios; `--json` emits machine-readable output; `--file`
audits a specific capture from `~/.local/share/opencode/context-audit/wire/`.

Do not edit any configuration as part of this command — report only.
