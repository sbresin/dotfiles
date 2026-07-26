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

Useful flags: `--detail` lists every tool, `--top N` changes how many per group,
`--offline` skips the count_tokens API and uses calibrated ratios, `--json` emits
machine-readable output, `--file` audits a specific snapshot from
`~/.local/share/opencode/context-audit/`.

Do not edit any configuration as part of this command — report only.
