// V2 port of tools/chrome.ts
import { Plugin } from "@opencode/plugin"
import { connect } from "node:net"
import { z } from "zod"
import { run, sleep, spawnDetached } from "../_lib/proc.js"

const CHROMIUM_BIN = "io.github.ungoogled_software.ungoogled_chromium"
const DEFAULT_PORT = 9222

function isPortInUse(port: number): Promise<boolean> {
	return new Promise((resolve) => {
		const sock = connect({ host: "127.0.0.1", port })
		sock.once("connect", () => {
			sock.end()
			resolve(true)
		})
		sock.once("error", () => resolve(false))
		sock.setTimeout(500, () => {
			sock.destroy()
			resolve(false)
		})
	})
}

async function getPidOnPort(port: number): Promise<number | null> {
	const attempts: [string, string[], (out: string) => number | null][] = [
		["ss", ["-tlnp", `sport = :${port}`], (o) => {
			const m = o.match(/pid=(\d+)/)
			return m ? parseInt(m[1], 10) : null
		}],
		["lsof", ["-ti", `:${port}`], (o) => parseInt(o.trim(), 10)],
		["fuser", [`${port}/tcp`], (o) => parseInt(o.trim(), 10)],
	]
	for (const [cmd, args, parse] of attempts) {
		try {
			const res = await run(cmd, args)
			const pid = parse(res.stdout)
			if (pid != null && !Number.isNaN(pid)) return pid
		} catch {
			// command missing, try next
		}
	}
	return null
}

async function isChromiumDebugging(port: number): Promise<string | null> {
	try {
		const res = await fetch(`http://localhost:${port}/json/version`)
		if (!res.ok) return null
		const data = (await res.json()) as { Browser?: string }
		return data.Browser ?? "unknown"
	} catch {
		return null
	}
}

async function waitFor(pred: () => Promise<boolean>, timeoutMs: number): Promise<boolean> {
	const start = Date.now()
	while (Date.now() - start < timeoutMs) {
		if (await pred()) return true
		await sleep(250)
	}
	return false
}

async function start(port: number): Promise<string> {
	if (await isPortInUse(port)) {
		const browser = await isChromiumDebugging(port)
		if (browser) {
			return `Chromium is already running with remote debugging on port ${port} (${browser}).`
		}
		return `Port ${port} is already in use by another process — cannot start Chromium debugging.`
	}
	const pid = spawnDetached(CHROMIUM_BIN, [
		`--remote-debugging-port=${port}`,
		"--disable-features=WaylandWpColorManagerV1",
	])
	if (!(await waitFor(() => isPortInUse(port), 5000))) {
		return `Chromium was launched but port ${port} did not become available within 5 seconds. Check manually.`
	}
	return `Chromium launched with remote debugging on port ${port} (pid ${pid}).`
}

async function stop(port: number): Promise<string> {
	const pid = await getPidOnPort(port)
	if (!pid) return `Nothing is listening on port ${port} — no instance to stop.`
	try {
		process.kill(pid, "SIGTERM")
	} catch (e: any) {
		throw new Error(`Failed to kill pid ${pid}: ${e.message}`)
	}
	if (await waitFor(async () => !(await isPortInUse(port)), 3000)) {
		return `Stopped Chromium debugging instance (pid ${pid}) on port ${port}.`
	}
	return `Sent SIGTERM to pid ${pid} but port ${port} is still in use after 3 seconds.`
}

export default Plugin.define({
	id: "chrome",
	async setup(ctx) {
		await ctx.tool.transform((tools) => {
			tools.add({
				name: "chrome",
				description:
					"Start or stop Ungoogled Chromium with remote debugging, for Chrome DevTools " +
					"Protocol work. Only needed for CDP debugging — use the Playwright MCP for " +
					"normal browsing.",
				input: z.object({
					action: z
						.enum(["start", "stop"])
						.describe("start launches Chromium and waits for the port; stop kills it"),
					port: z.number().optional().describe(`Remote debugging port (default: ${DEFAULT_PORT})`),
				}),
				options: { codemode: false },
				async execute({ action, port }) {
					const target = port ?? DEFAULT_PORT
					return { content: action === "start" ? await start(target) : await stop(target) }
				},
			})
		})
	},
})
