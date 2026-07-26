import type { Plugin } from "@opencode-ai/plugin"
import { mkdir, writeFile, readdir, unlink } from "fs/promises"
import path from "path"
import os from "os"

// Capture the parts of an LLM request that opencode never persists.
//
// The database records per-message token totals (message.data.tokens) and every
// message part, but it does NOT store the system prompt or the tool schemas —
// session_input and session_context_epoch are both empty. Those two are the
// entire fixed overhead of a session, so context bloat is invisible from the DB
// alone.
//
// Three hooks expose the real payload:
//   experimental.chat.system.transform  -> the final system text
//   tool.definition                     -> final description+parameters per tool
//   chat.params                         -> session, agent, provider, model
//
// We snapshot system+tools to disk; `opencode-context-audit` joins that with the
// DB (for messages and ground-truth totals) and prints the breakdown.
//
// Caveat worth knowing when reading the numbers: the anthropic-auth plugin
// rewrites the body at the fetch layer *after* these hooks (identity swap,
// OpenCode-branding removal, `mcp_` tool-name prefixes), so a snapshot differs
// from the wire payload by well under a percent. The audit reconciles against
// the DB total and prints the delta, so any drift is visible rather than hidden.

const DIR = path.join(
	process.env.XDG_DATA_HOME || path.join(os.homedir(), ".local", "share"),
	"opencode",
	"context-audit",
)

// tool.definition fires once per tool per request, with no request-start signal
// and no guaranteed ordering relative to the other hooks. Rather than assume an
// order, stamp each definition and keep only those seen in the same burst as
// the flush. Stale entries (e.g. tools from an MCP server since disabled) age
// out instead of lingering.
const BURST_MS = 5_000
const FLUSH_DEBOUNCE_MS = 150
const KEEP_SNAPSHOTS = 40

type ToolDef = { id: string; description: string; parameters: unknown; at: number }

export const ContextAuditPlugin: Plugin = async ({ client, directory }) => {
	const tools = new Map<string, ToolDef>()
	let system: string | undefined
	let meta: Record<string, unknown> = {}
	let timer: ReturnType<typeof setTimeout> | undefined

	async function flush(): Promise<void> {
		if (!system && tools.size === 0) return
		const now = Date.now()
		const fresh = [...tools.values()]
			.filter((t) => now - t.at <= BURST_MS)
			.map(({ at: _at, ...rest }) => rest)

		let mcp: unknown
		try {
			mcp = (await client.mcp.status({ query: { directory } })).data
		} catch {
			// Non-fatal: grouping tools by server just degrades to "unknown".
		}

		const snapshot = {
			capturedAt: new Date(now).toISOString(),
			directory,
			...meta,
			mcp,
			system: system ?? "",
			tools: fresh,
		}

		const sid = typeof meta.sessionID === "string" ? meta.sessionID : "unknown"
		await mkdir(DIR, { recursive: true })
		const body = JSON.stringify(snapshot, null, 1)
		await writeFile(path.join(DIR, `${sid}-${now}.json`), body)
		await writeFile(path.join(DIR, "latest.json"), body)
		await prune()
	}

	async function prune(): Promise<void> {
		try {
			const files = ((await readdir(DIR)) as string[])
				.filter((f: string) => f.endsWith(".json") && f !== "latest.json")
				.sort()
			for (const f of files.slice(0, Math.max(0, files.length - KEEP_SNAPSHOTS))) {
				await unlink(path.join(DIR, f)).catch(() => {})
			}
		} catch {
			// Pruning is best-effort.
		}
	}

	function schedule(): void {
		if (timer) clearTimeout(timer)
		timer = setTimeout(() => {
			void flush().catch(() => {})
		}, FLUSH_DEBOUNCE_MS)
	}

	return {
		"tool.definition": async ({ toolID }, output) => {
			try {
				tools.set(toolID, {
					id: toolID,
					description: output.description,
					parameters: output.parameters,
					at: Date.now(),
				})
				schedule()
			} catch {
				// Never let auditing break request construction.
			}
		},

		"experimental.chat.system.transform": async (input, output) => {
			try {
				system = (output.system ?? []).join("\n")
				meta = {
					...meta,
					sessionID: input.sessionID,
					model: input.model,
				}
				schedule()
			} catch {
				// ignore
			}
		},

		"chat.params": async (input) => {
			try {
				meta = {
					...meta,
					sessionID: input.sessionID,
					agent: input.agent,
					model: input.model,
					providerID: input.provider?.info?.id,
				}
				schedule()
			} catch {
				// ignore
			}
		},
	}
}
