// V2 port of plugins/claude-usage.ts
//
// Reads credentials from the `credential` table of opencode.db (read-only).
// Does NOT refresh tokens — that's the auth plugin's job. If the token is
// expired, we surface an error rather than risk invalidating a shared refresh
// chain.
//
// Claude's usage endpoint rate-limits each access token after a handful of
// requests, so the last successful response is cached on disk (shared with
// ~/.local/bin/rage-limit) and served as stale data when a request fails.
import { Plugin } from "@opencode/plugin"
import { mkdirSync, readFileSync, renameSync, writeFileSync } from "node:fs"
import { homedir } from "node:os"
import { dirname, join } from "node:path"
import { DatabaseSync } from "node:sqlite"
import { z } from "zod"

// ── Constants ───────────────────────────────────────────────────────

const DB_PATH = join(homedir(), ".local", "share", "opencode", "opencode.db")

const CLAUDE_USAGE_URL = "https://api.anthropic.com/api/oauth/usage"
// The endpoint applies a stricter rate-limit bucket to non-Claude-Code clients.
const CLAUDE_USER_AGENT = "claude-code/2.1.80"
const CLAUDE_CACHE_PATH = join(homedir(), ".cache", "rage-limit", "claude-usage.json")
const CLAUDE_CACHE_FRESH_MS = 5 * 60 * 1000
const CODEX_USAGE_URL = "https://chatgpt.com/backend-api/wham/usage"

const WARN_THRESHOLD = 60
const ALERT_THRESHOLD = 85
const WEEKLY_WARN_THRESHOLD = 75

// ── Types ───────────────────────────────────────────────────────────

interface UsageWindow {
	label: string
	utilization: number
	resetsInSeconds: number
}

interface ProviderUsage {
	name: string
	windows: UsageWindow[]
	error?: string
	staleReason?: string
}

// ── Credential Reading ──────────────────────────────────────────────

/** Get the access token of the active OAuth credential for an integration from the V2 database. */
function getAccessToken(integrationID: "anthropic" | "openai"): string | null {
	let db: DatabaseSync | undefined
	try {
		db = new DatabaseSync(DB_PATH, { readOnly: true })
		// Match OpenCode's own selection: the newest credential by creation time
		// is the one in use (the `active` column is not consulted).
		const row = db
			.prepare(
				`SELECT value FROM credential
				 WHERE integration_id = ?
				 ORDER BY time_created DESC
				 LIMIT 1`,
			)
			.get(integrationID) as { value: string } | undefined
		if (!row) return null
		const credential = JSON.parse(row.value) as { type?: string; access?: string; expires?: number }
		if (credential.type !== "oauth" || !credential.access) return null
		// Expired tokens are not refreshed here — that's the auth plugin's job.
		if (credential.expires && credential.expires <= Date.now()) return null
		return credential.access
	} catch {
		return null
	} finally {
		db?.close()
	}
}

// ── Usage Fetch ─────────────────────────────────────────────────────

type ClaudeUsageResponse = Record<string, { utilization?: number; resets_at?: string } | null>

function parseClaudeWindows(data: ClaudeUsageResponse): UsageWindow[] {
	const windows: UsageWindow[] = []
	const windowMap: [string, string][] = [
		["five_hour", "5-hour"],
		["seven_day", "7-day"],
		["seven_day_sonnet", "Sonnet"],
		["seven_day_opus", "Opus"],
	]

	for (const [key, label] of windowMap) {
		const w = data[key]
		if (w) {
			let resetsInSeconds = 0
			if (w.resets_at) {
				resetsInSeconds = Math.max(0, Math.floor((new Date(w.resets_at).getTime() - Date.now()) / 1000))
			}
			windows.push({ label, utilization: w.utilization ?? 0, resetsInSeconds })
		}
	}
	return windows
}

/** Last successful Claude response, stored as {fetched_at: epoch seconds, data}. */
function readClaudeCache(): { fetchedAtMs: number; data: ClaudeUsageResponse } | null {
	try {
		const cached = JSON.parse(readFileSync(CLAUDE_CACHE_PATH, "utf8")) as { fetched_at?: number; data?: ClaudeUsageResponse }
		if (typeof cached.fetched_at !== "number" || !cached.data) return null
		return { fetchedAtMs: cached.fetched_at * 1000, data: cached.data }
	} catch {
		return null
	}
}

function writeClaudeCache(data: ClaudeUsageResponse): void {
	try {
		mkdirSync(dirname(CLAUDE_CACHE_PATH), { recursive: true })
		const tmp = `${CLAUDE_CACHE_PATH}.${process.pid}.tmp`
		writeFileSync(tmp, JSON.stringify({ fetched_at: Date.now() / 1000, data }))
		renameSync(tmp, CLAUDE_CACHE_PATH)
	} catch {
		// Caching is best-effort.
	}
}

async function fetchClaudeUsage(): Promise<ProviderUsage> {
	const token = await getAccessToken("anthropic")
	if (!token) return { name: "Claude", windows: [], error: "No auth" }

	const cached = readClaudeCache()
	if (cached && Date.now() - cached.fetchedAtMs < CLAUDE_CACHE_FRESH_MS) {
		return { name: "Claude", windows: parseClaudeWindows(cached.data) }
	}

	let data: ClaudeUsageResponse
	try {
		const resp = await fetch(CLAUDE_USAGE_URL, {
			headers: {
				Authorization: `Bearer ${token}`,
				"anthropic-beta": "oauth-2025-04-20",
				"User-Agent": CLAUDE_USER_AGENT,
			},
		})
		if (!resp.ok) throw new Error(`${resp.status} ${resp.statusText}`)
		data = (await resp.json()) as ClaudeUsageResponse
	} catch (e) {
		if (cached) {
			// Windows whose reset already passed no longer reflect reality.
			const windows = parseClaudeWindows(cached.data).filter((w) => w.resetsInSeconds > 0)
			if (windows.length > 0) {
				const age = formatRemaining(Math.floor((Date.now() - cached.fetchedAtMs) / 1000))
				return { name: "Claude", windows, staleReason: `${age} old, ${String(e)}` }
			}
		}
		return { name: "Claude", windows: [], error: String(e) }
	}

	writeClaudeCache(data)
	return { name: "Claude", windows: parseClaudeWindows(data) }
}

async function fetchCodexUsage(): Promise<ProviderUsage> {
	const token = await getAccessToken("openai")
	if (!token) return { name: "Codex", windows: [], error: "No auth" }

	try {
		const resp = await fetch(CODEX_USAGE_URL, {
			headers: { Authorization: `Bearer ${token}` },
		})
		if (!resp.ok) throw new Error(`${resp.status} ${resp.statusText}`)
		const data = (await resp.json()) as { rate_limit?: Record<string, { used_percent?: number; reset_after_seconds?: number }> }

		const windows: UsageWindow[] = []
		const rateLimit = data.rate_limit ?? {}
		const windowKeys = ["primary_window", "secondary_window"].filter((k) => rateLimit[k])

		for (const key of windowKeys) {
			const w = rateLimit[key]!
			const resetsInSeconds = w.reset_after_seconds ?? 0
			let label: string
			if (key === "secondary_window") label = "7-day"
			else if (windowKeys.length === 1 && resetsInSeconds > 5 * 3600) label = "7-day"
			else label = "5-hour"
			windows.push({ label, utilization: w.used_percent ?? 0, resetsInSeconds })
		}

		return { name: "Codex", windows }
	} catch (e) {
		return { name: "Codex", windows: [], error: String(e) }
	}
}

export async function fetchAllUsage(): Promise<ProviderUsage[]> {
	return Promise.all([fetchClaudeUsage(), fetchCodexUsage()])
}

// ── Formatting ──────────────────────────────────────────────────────

function formatRemaining(seconds: number): string {
	if (seconds <= 0) return "<1m"
	const days = Math.floor(seconds / 86400)
	const hours = Math.floor((seconds % 86400) / 3600)
	const minutes = Math.floor((seconds % 3600) / 60)
	if (days > 0) return `${days}d${hours}h`
	if (hours > 0) return `${hours}h${String(minutes).padStart(2, "0")}m`
	if (minutes > 0) return `${minutes}m`
	return "<1m"
}

function formatBar(pct: number, width = 16): string {
	const filled = Math.max(0, Math.min(width, Math.round((pct / 100) * width)))
	return "\u2588".repeat(filled) + "\u2591".repeat(width - filled)
}

function formatUsageTable(providers: ProviderUsage[]): string {
	const lines: string[] = []
	for (let i = 0; i < providers.length; i++) {
		const provider = providers[i]
		if (i > 0) lines.push("")
		lines.push(provider.staleReason ? `${provider.name} (stale: ${provider.staleReason})` : provider.name)
		lines.push("\u2500".repeat(48))
		if (provider.error) {
			lines.push(`  Error: ${provider.error}`)
			continue
		}
		if (provider.windows.length === 0) {
			lines.push("  No data")
			continue
		}
		for (const window of provider.windows) {
			const pct = window.utilization
			const remaining = formatRemaining(window.resetsInSeconds)
			const bar = formatBar(pct)
			lines.push(`  ${window.label.padEnd(10)} ${bar}  ${String(Math.round(pct)).padStart(3)}%   resets in ${remaining}`)
		}
	}
	return lines.join("\n")
}

export function formatToastMessage(providers: ProviderUsage[]): string {
	const parts: string[] = []
	for (const provider of providers) {
		if (provider.error || provider.windows.length === 0) continue
		const primary = provider.windows[0]
		if (primary) {
			const pct = Math.round(primary.utilization)
			const remaining = formatRemaining(primary.resetsInSeconds)
			parts.push(`${provider.name}: ${pct}% (${remaining})${provider.staleReason ? "*" : ""}`)
		}
		const weekly = provider.windows.find((w) => w.label === "7-day")
		if (weekly && weekly.utilization >= WEEKLY_WARN_THRESHOLD) {
			parts.push(`${provider.name} 7d: ${Math.round(weekly.utilization)}%`)
		}
	}
	if (parts.length > 0) return parts.join(" \u00b7 ")
	const errors = providers.filter((p) => p.error).map((p) => `${p.name}: ${p.error}`)
	return errors.join(" \u00b7 ") || "No usage data"
}

export function toastVariant(providers: ProviderUsage[]): "info" | "warning" | "error" {
	let worst: "info" | "warning" | "error" = "info"
	for (const provider of providers) {
		if (provider.error || provider.windows.length === 0) continue
		const primary = provider.windows[0]
		if (primary) {
			if (primary.utilization >= ALERT_THRESHOLD) return "error"
			if (primary.utilization >= WARN_THRESHOLD && worst === "info") worst = "warning"
		}
	}
	return worst
}

// ── Plugin ──────────────────────────────────────────────────────────

export default Plugin.define({
	id: "claude-usage",
	async setup(ctx) {
		// Tool: rage_limit
		await ctx.tool.transform((tools) => {
			tools.add({
				name: "rage_limit",
				description:
					"Check LLM subscription usage for Claude and Codex. Shows utilization " +
					"percentages and reset times for rate limit windows.",
				input: z.object({}),
				options: { codemode: false },
				async execute() {
					const providers = await fetchAllUsage()
					return { content: formatUsageTable(providers) }
				},
			})
		})

	},
})
