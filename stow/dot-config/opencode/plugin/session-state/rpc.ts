import { Rpc } from "@opencode/plugin/rpc"

export const SessionState = Rpc.define({
	id: "session-state",
	methods: {
		select: {
			input: {
				type: "object",
				properties: {
					sessionID: { type: "string" },
					pane: { type: "string" },
				},
				required: ["sessionID", "pane"],
				additionalProperties: false,
			},
			output: {
				type: "object",
				properties: {
					ok: { type: "boolean" },
				},
				required: ["ok"],
				additionalProperties: false,
			},
		},
	},
	events: {
		// Broadcast to every TUI on the shared server; only the TUI running in
		// the tmux pane named by `pane` acts on it.
		selected: {
			schema: {
				type: "object",
				properties: {
					sessionID: { type: "string" },
					pane: { type: "string" },
				},
				required: ["sessionID", "pane"],
				additionalProperties: false,
			},
		},
	},
})
