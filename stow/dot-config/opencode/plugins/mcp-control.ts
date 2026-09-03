import { type Plugin, tool } from "@opencode-ai/plugin"

// Runtime MCP server control.
//
// Heavy MCP servers cost a lot of context purely by existing: their tool
// schemas are injected into every request. Re-measured on 2026-07-27:
//
//   google-workspace  58,816 tok
//   atlassian         20,670 tok
//   github            19,229 tok
//   slack             18,402 tok
//   chrome-devtools    8,244 tok
//   playwright         5,628 tok
//   terraform          4,760 tok
//   nixos              3,726 tok  (2 tools; ~567 of it is the instructions block)
//
// Method: flip exactly one server to `enabled: true`, start a fresh headless
// session (`opencode run --agent plan "hi"`), and read the first assistant
// message's `input + cache.read + cache.write` out of opencode.db. That is what
// the API billed. The 22,934 tok baseline reproduced exactly across all runs and
// the marginals are additive with no interaction term, checked two ways for
// playwright and nixos.
//
// `opencode-context-audit` now reads the real request body (plugins/
// wire-capture.ts) and sees MCP tool schemas directly, so it can break a server
// down tool by tool rather than only giving a total. The measurements above
// remain the authority for the *total*, because they are what the API billed;
// use the audit to find out which tools inside a server are expensive.
//
// The warning that used to live here applied to the previous hook-based audit,
// which reconstructed the payload from `tool.definition`. It never saw MCP tools
// at all and stored built-in parameters as Effect Schema AST instead of wire
// JSON Schema, so count_tokens rejected them and it fell back to bytes/3.4.
//
// So the heavy ones are marked `enabled: false` in opencode.jsonc and turned on
// only when needed. This is safe because `MCP.connect(name)` in opencode
// re-reads the stored config and forces `enabled: true`, i.e. the config flag
// only controls whether a server is dialed at startup — it is not a hard gate.
// Tool availability is derived from live client state (`status === "connected"`),
// so tools appear and disappear at runtime.
//
// Servers are discovered, never hardcoded: `client.mcp.status()` returns every
// entry in the merged config regardless of its enabled flag. Adding a server to
// opencode.jsonc makes it manageable here with no change to this file.

type McpStatus = {
	status:
		| "connected"
		| "disabled"
		| "failed"
		| "needs_auth"
		| "needs_client_registration"
	error?: string
}

type StatusMap = Record<string, McpStatus>

const ACTIONS = ["list", "enable", "disable"] as const

// The tool.definition hook runs while opencode is assembling a request, and
// querying status calls back into the same server. Cache briefly and bound the
// wait so a slow or wedged reply can never stall request construction.
const CACHE_TTL_MS = 5_000
const STATUS_TIMEOUT_MS = 2_000

export const McpControlPlugin: Plugin = async ({ client, directory }) => {
	let cache: { at: number; value: StatusMap } | undefined

	async function status(opts?: { fresh?: boolean }): Promise<StatusMap> {
		if (!opts?.fresh && cache && Date.now() - cache.at < CACHE_TTL_MS) {
			return cache.value
		}
		const res = await client.mcp.status({
			query: { directory },
			signal: AbortSignal.timeout(STATUS_TIMEOUT_MS),
		})
		const value = (res.data ?? {}) as StatusMap
		cache = { at: Date.now(), value }
		return value
	}

	function describe(name: string, s: McpStatus): string {
		return s.error ? `${name}=${s.status} (${s.error})` : `${name}=${s.status}`
	}

	function summarise(servers: StatusMap): string {
		const names = Object.keys(servers).sort()
		if (names.length === 0) return "no MCP servers configured"
		return names.map((n) => describe(n, servers[n])).join(", ")
	}

	function hint(name: string, s: McpStatus): string {
		switch (s.status) {
			case "connected":
				return `Its tools become available on the next step, not this one.`
			case "needs_auth":
				return `Not authenticated — run \`opencode mcp auth ${name}\` in a terminal, then retry.`
			case "needs_client_registration":
				return `Needs OAuth client registration — run \`opencode mcp debug ${name}\` to diagnose.`
			case "failed":
				return `Connection failed: ${s.error ?? "unknown error"}`
			default:
				return ""
		}
	}

	return {
		// Rewrite the description on every request so the model always sees the
		// current server list and statuses. ToolRegistry.tools() triggers this
		// per request, not once at init.
		"tool.definition": async ({ toolID }, output) => {
			if (toolID !== "mcp") return
			try {
				output.description = [
					"Enable or disable MCP servers at runtime.",
					"Heavy servers are left disabled at startup to keep context small;",
					"enable one before using its tools, and disable it when finished to",
					"free context. Newly enabled tools appear on the NEXT step, not the",
					"current one. Current servers:",
					summarise(await status()),
				].join(" ")
			} catch {
				// Server unreachable — leave the static description in place.
			}
		},

		tool: {
			mcp: tool({
				description:
					"Enable or disable MCP servers at runtime. " +
					"Call with action=list to see the available servers and their status.",
				args: {
					action: tool.schema
						.enum(ACTIONS)
						.describe("list all servers, or enable/disable one"),
					server: tool.schema
						.string()
						.optional()
						.describe("server name; required for enable and disable"),
				},
				async execute({ action, server }) {
					const servers = await status({ fresh: true })
					const names = Object.keys(servers).sort()

					if (action === "list") {
						if (names.length === 0) return "No MCP servers are configured."
						return names.map((n) => describe(n, servers[n])).join("\n")
					}

					if (!server) {
						return `\`server\` is required for action=${action}. Available: ${names.join(", ")}`
					}
					if (!(server in servers)) {
						return `Unknown MCP server "${server}". Available: ${names.join(", ")}`
					}

					const before = servers[server].status
					const wanted = action === "enable" ? "connected" : "disabled"
					if (before === wanted) {
						return `MCP server "${server}" is already ${before}.`
					}

					const res =
						action === "enable"
							? await client.mcp.connect({
									path: { name: server },
									query: { directory },
								})
							: await client.mcp.disconnect({
									path: { name: server },
									query: { directory },
								})

					if (res.error) {
						return `Failed to ${action} MCP server "${server}": ${JSON.stringify(res.error)}`
					}

					// Re-query: connect() can succeed at the transport level while the
					// server still reports needs_auth or failed.
					const after = (await status({ fresh: true }))[server] ?? {
						status: "disabled" as const,
					}
					const note = hint(server, after)
					return [
						`MCP server "${server}": ${before} -> ${after.status}.`,
						note,
					]
						.filter(Boolean)
						.join(" ")
				},
			}),
		},
	}
}
