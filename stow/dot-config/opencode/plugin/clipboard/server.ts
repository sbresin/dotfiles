// V2 port of tools/clipboard.ts
//
// wl-copy forks a background daemon to serve clipboard requests; spawn it
// detached (stdio ignored) so the tool call returns as soon as stdin is
// consumed instead of waiting on the daemon.
import { Plugin } from "@opencode/plugin"
import { spawn } from "node:child_process"
import { readFile } from "node:fs/promises"
import { z } from "zod"
import { hasCommand } from "../_lib/proc.js"

type Backend = {
	cmd: string
	args: (mimeType?: string) => string[]
	label: string
	detach: boolean
	supportsMime: boolean
}

const BACKENDS: Backend[] = [
	{
		cmd: "wl-copy",
		args: (mimeType) => (mimeType ? ["--type", mimeType] : []),
		label: "wl-copy (Wayland)",
		detach: true,
		supportsMime: true,
	},
	{
		cmd: "xclip",
		args: (mimeType) =>
			mimeType ? ["-selection", "clipboard", "-t", mimeType] : ["-selection", "clipboard"],
		label: "xclip (X11)",
		detach: true,
		supportsMime: true,
	},
	{
		cmd: "pbcopy",
		args: () => [],
		label: "pbcopy (macOS)",
		detach: false,
		supportsMime: false,
	},
]

async function pickBackend(): Promise<Backend> {
	for (const backend of BACKENDS) {
		if (await hasCommand(backend.cmd)) return backend
	}
	throw new Error(
		"No clipboard tool available. Install wl-copy (Wayland), xclip (X11), or use macOS (pbcopy).",
	)
}

function pipeTo(backend: Backend, args: string[], data: Buffer): Promise<void> {
	return new Promise((resolve, reject) => {
		const child = spawn(backend.cmd, args, {
			detached: backend.detach,
			stdio: ["pipe", "ignore", "ignore"],
		})
		child.on("error", reject)
		if (backend.detach) {
			// Resolve once stdin is flushed; don't wait for the daemon to exit.
			child.stdin.on("finish", () => {
				child.unref()
				resolve()
			})
		} else {
			child.on("close", () => resolve())
		}
		child.stdin.end(data)
	})
}

export default Plugin.define({
	id: "clipboard",
	async setup(ctx) {
		await ctx.tool.transform((tools) => {
			tools.add({
				name: "clipboard",
				description:
					"Copy text or the contents of a file to the system clipboard. " +
					"Pass exactly one of `text` or `path`. " +
					"Uses wl-copy on Wayland, xclip on X11, or pbcopy on macOS.",
				input: z.object({
					text: z.string().optional().describe("Literal text to copy"),
					path: z.string().optional().describe("Path to a file whose contents to copy"),
					mimeType: z
						.string()
						.optional()
						.describe(
							"MIME type for the clipboard content (e.g. 'text/html', 'image/png'). " +
								"Defaults to text/plain. Ignored by pbcopy.",
						),
				}),
				options: { codemode: false },
				async execute({ text, path, mimeType }) {
					if ((text === undefined) === (path === undefined)) {
						throw new Error("Pass exactly one of `text` or `path`.")
					}
					const backend = await pickBackend()
					const data = path !== undefined ? await readFile(path) : Buffer.from(text!, "utf8")
					await pipeTo(backend, backend.args(mimeType), data)

					const source = path !== undefined ? `contents of ${path}` : "text"
					const mime =
						mimeType === undefined
							? ""
							: backend.supportsMime
								? ` as ${mimeType}`
								: ` (mimeType ignored — ${backend.cmd} only supports plain text)`
					return { content: `Copied ${source} to clipboard${mime} using ${backend.label}` }
				},
			})
		})
	},
})
