// Spawn an independent top-level session (no parentID) with a kickoff prompt,
// optionally in another project directory. Fire-and-forget: does not wait.
import { Plugin } from "@opencode/plugin"
import { stat } from "node:fs/promises"
import os from "node:os"
import path from "node:path"
import { z } from "zod"

export default Plugin.define({
	id: "session-spawn",
	async setup(ctx) {
		await ctx.tool.transform((tools) => {
			tools.add({
				name: "session_spawn",
				description:
					"Start a new, independent top-level OpenCode session and send it a kickoff prompt. " +
					"The session runs on its own (it is not a subagent) and shows up in the session list. " +
					"Use `directory` to start it in another project or a worktree. Returns immediately.",
				input: z.object({
					prompt: z.string().min(1).describe("Kickoff prompt; must be self-contained"),
					title: z.string().optional().describe("Session title"),
					directory: z
						.string()
						.optional()
						.describe(
							"Working directory: absolute, ~/..., or relative to the current session's directory. Defaults to the current session's directory.",
						),
					agent: z.string().optional().describe("Agent ID, e.g. 'build' or 'plan'. Defaults to 'plan'."),
					model: z
						.string()
						.optional()
						.describe("Model as providerID/modelID. Defaults to the calling session's model, including its variant."),
				}),
				options: { codemode: false },
				async execute({ prompt, title, directory, agent, model }, c) {
					const current = await ctx.session.get({ sessionID: c.sessionID })
					const base = current.location.directory
					const dir = !directory
						? base
						: path.resolve(base, directory.replace(/^~(?=$|\/)/, os.homedir()))
					if (!(await stat(dir).catch(() => undefined))?.isDirectory()) {
						throw new Error(`Directory does not exist: ${dir}`)
					}

					let modelRef = current.model
					if (model) {
						const i = model.indexOf("/")
						if (i <= 0 || i === model.length - 1) {
							throw new Error(`model must be providerID/modelID, got: ${model}`)
						}
						modelRef = { providerID: model.slice(0, i), id: model.slice(i + 1) }
					}

					const session = await ctx.session.create({
						title,
						agent: agent ?? "plan",
						model: modelRef,
						location: { directory: dir },
					})
					await ctx.session.prompt({ sessionID: session.id, text: prompt })
					return {
						content: JSON.stringify({ sessionID: session.id, title: session.title, directory: dir }),
					}
				},
			})
		})
	},
})
