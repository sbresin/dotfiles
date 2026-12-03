---
name: pr-review
description: >
  Performs a code review pass on a PR and adds findings as agent notes to the
  running Hunk session. Use when reviewing a PR in a worktree created by
  pr-review script, or when asked to "review this PR" with Hunk showing the diff.
---

# PR Review

You are reviewing a pull request. The diff is already loaded in a Hunk session running alongside this opencode instance. Your job is to review the changes, gather context, and leave actionable review comments as agent notes in Hunk.

## Workflow

1. **Verify Hunk session exists**
   ```bash
   hunk session get --repo .
   ```

2. **Gather PR context**
   ```bash
   gh pr view --json title,body,comments,reviews
   ```
   Read the PR description and any existing discussion to understand intent.

3. **Get diff structure**
   ```bash
   hunk session review --repo . --json
   ```
   This gives you the file/hunk structure without inflating context.

4. **Decide review strategy based on diff size:**
   - **Small diff** (<10 files, <500 lines total): fetch full patch and review holistically
     ```bash
     hunk session review --repo . --json --include-patch
     ```
   - **Large diff**: review file-by-file, fetching context as needed

5. **For each file you review:**
   - Read the full file to understand surrounding context — diffs alone are not enough
   - Check for conventions (AGENTS.md, CONVENTIONS.md, .editorconfig)
   - Understand existing patterns before claiming something doesn't fit

6. **Submit comments as a batch:**
   ```bash
   printf '%s' '<json>' | hunk session comment apply --repo . --stdin
   ```

## What to Look For

**Bugs** — your primary focus:
- Logic errors, off-by-one mistakes, incorrect conditionals
- Missing guards, incorrect branching, unreachable code paths
- Edge cases: null/empty/undefined, error conditions, race conditions
- Security: injection, auth bypass, data exposure
- Broken error handling that swallows failures or throws unexpectedly

**Structure** — does the code fit the codebase?
- Does it follow existing patterns and conventions?
- Are there established abstractions it should use but doesn't?
- Excessive nesting that could be flattened

**Performance** — only flag if obviously problematic:
- O(n²) on unbounded data, N+1 queries, blocking I/O on hot paths

**Behavior changes** — raise if possibly unintentional

## Before You Flag Something

**Be certain.** If you call something a bug, you need to be confident it actually is one.

- Only review the changes — do not review pre-existing code that wasn't modified
- Don't flag something as a bug if you're unsure — investigate first
- Don't invent hypothetical problems — explain realistic scenarios where it breaks
- If you need more context, read the full file or use explore/search tools

**Don't be a zealot about style:**
- Verify the code is actually in violation before complaining
- Some "violations" are acceptable when they're the simplest option
- Don't flag style preferences unless they clearly violate established conventions

## Comment Format

Use `hunk session comment apply` with JSON on stdin:

```json
{
  "comments": [
    {
      "filePath": "src/auth/login.ts",
      "newLine": 42,
      "summary": "Bug: user can be null after find()",
      "rationale": "find() returns undefined when no match. Accessing .email without guard throws TypeError."
    },
    {
      "filePath": "src/api/handler.ts",
      "newLine": 87,
      "summary": "Missing error handling for network failure",
      "rationale": "fetch() can reject on network errors. The catch block only handles HTTP errors, not connection failures."
    }
  ]
}
```

**Required fields:**
- `filePath` — relative path to file
- `newLine` or `oldLine` — which side of the diff to anchor on (use `newLine` for additions/modifications)
- `summary` — the finding, prefixed with severity if useful (Bug:, Risk:, Nit:)

**Optional:**
- `rationale` — deeper explanation if the summary isn't self-evident

## Severity Guidelines

Prefix `summary` when it adds clarity:

- **Bug:** — broken behavior, will cause errors or incorrect results
- **Risk:** — works but fragile (race condition, missing null check, swallowed error)
- **Nit:** — style, naming, micro-optimization; author can ignore
- **Q:** — genuine question, not a suggestion

## Tone

- Matter-of-fact, not accusatory or overly positive
- Write so the reader can quickly understand without reading closely
- No flattery ("Great job...", "Thanks for...")
- If uncertain and can't verify, say "I'm not sure about X" rather than flagging definitively

## After Review

Summarize your findings to the user:
- Number of comments by severity
- Key concerns if any
- Overall assessment (ready to approve, needs changes, has questions)

The user can then navigate through comments in Hunk with `--next-comment` / `--prev-comment` or you can navigate for them via `hunk session navigate`.
