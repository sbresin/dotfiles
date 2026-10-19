// Shared process helpers for V2 plugins. V2 loads plugins through node-style
// module hooks, so no Bun.$ / Bun.spawn / Bun.file here.
import { spawn, type SpawnOptions } from "node:child_process"

export type RunResult = { code: number | null; stdout: string; stderr: string }

/** Run a command to completion, capturing output. Never throws on non-zero exit. */
export function run(
	cmd: string,
	args: string[],
	opts: { stdin?: string | Buffer; cwd?: string; timeoutMs?: number } = {},
): Promise<RunResult> {
	return new Promise((resolve, reject) => {
		const child = spawn(cmd, args, {
			cwd: opts.cwd,
			stdio: ["pipe", "pipe", "pipe"],
		})
		let stdout = ""
		let stderr = ""
		let timer: ReturnType<typeof setTimeout> | undefined
		if (opts.timeoutMs) {
			timer = setTimeout(() => child.kill("SIGKILL"), opts.timeoutMs)
		}
		child.stdout.on("data", (d) => (stdout += d))
		child.stderr.on("data", (d) => (stderr += d))
		child.on("error", (err) => {
			if (timer) clearTimeout(timer)
			reject(err)
		})
		child.on("close", (code) => {
			if (timer) clearTimeout(timer)
			resolve({ code, stdout, stderr })
		})
		if (opts.stdin !== undefined) child.stdin.end(opts.stdin)
		else child.stdin.end()
	})
}

/** True if `cmd` resolves on PATH. */
export async function hasCommand(cmd: string): Promise<boolean> {
	try {
		const res = await run("which", [cmd])
		return res.code === 0
	} catch {
		return false
	}
}

/** Spawn a long-lived process fully detached from the plugin host. */
export function spawnDetached(cmd: string, args: string[], opts: SpawnOptions = {}): number | undefined {
	const child = spawn(cmd, args, { detached: true, stdio: "ignore", ...opts })
	child.unref()
	return child.pid
}

export const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms))
