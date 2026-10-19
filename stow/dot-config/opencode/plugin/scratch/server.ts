// V2 port of tools/scratch.ts
import { Plugin } from "@opencode/plugin"
import { mkdir } from "node:fs/promises"
import path from "node:path"
import { z } from "zod"

export default Plugin.define({
	id: "scratch",
	async setup(ctx) {
		await ctx.tool.transform((tools) => {
			tools.add({
				name: "scratch",
				description:
					"Get a per-session scratch directory in /tmp that can be used without confirmation. " +
					"Creates /tmp/opencode-<sessionID>/ if it doesn't exist and returns the path. " +
					"You MUST call this tool before writing any temporary files — never write to /tmp directly.",
				input: z.object({}),
				options: { codemode: false },
				async execute(_input, c) {
					const dir = path.join("/tmp", `opencode-${c.sessionID}`)
					await mkdir(dir, { recursive: true })
					return { content: dir }
				},
			})
		})
	},
})
