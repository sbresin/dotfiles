// TUI counterpart to server.ts. V2 keeps server and TUI plugin contexts separate.
import { Plugin } from "@opencode/plugin/tui"
import { fetchAllUsage, formatToastMessage, toastVariant } from "./server.js"

export default Plugin.define({
	id: "claude-usage",
	setup(ctx) {
		return ctx.data.on("session.created", () => {
			void (async () => {
				try {
					const providers = await fetchAllUsage()
					ctx.ui.toast.show({
						title: "LLM Usage",
						message: formatToastMessage(providers),
						variant: toastVariant(providers),
						duration: 5000,
					})
				} catch {
					// Usage failures must not interfere with creating a session.
				}
			})()
		})
	},
})
