// Server plugin for session-state.
// Registers an RPC that emits events the TUI plugin listens to.
import { Plugin } from "@opencode/plugin"
import { SessionState } from "./rpc.js"

export default Plugin.define({
	id: "session-state",
	async setup(ctx) {
		// Register the RPC so external clients can call the select method
		const registration = await ctx.rpc.register(SessionState, {
			select: async (input) => {
				const { sessionID, pane } = input as { sessionID: string; pane: string }
				await registration.events.emit("selected", { sessionID, pane })
				return { ok: true }
			},
		})

		return () => {
			registration.dispose()
		}
	},
})
