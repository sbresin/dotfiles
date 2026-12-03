// Run: node --test tests/test_session_spawn.mjs
import assert from "node:assert/strict"
import { test } from "node:test"
import plugin from "../stow/dot-config/opencode/plugin/session-spawn/server.ts"

async function spawn(input = {}, model = { providerID: "openai", id: "gpt-6.1-sol", variant: "high" }) {
	let tool
	let created
	let prompted
	await plugin.setup({
		tool: { transform: async (edit) => edit({ add: (value) => { tool = value } }) },
		session: {
			get: async ({ sessionID }) => {
				assert.equal(sessionID, "caller")
				return { location: { directory: process.cwd() }, agent: "build", model }
			},
			create: async (options) => {
				created = options
				return { id: "spawned", title: options.title }
			},
			prompt: async (options) => { prompted = options },
		},
	})
	await tool.execute(tool.input.parse({ prompt: "Review this project", ...input }), { sessionID: "caller" })
	assert.deepEqual(prompted, { sessionID: "spawned", text: "Review this project" })
	assert.equal(created.parentID, undefined)
	return created
}

test("inherits the caller's provider, model, and variant", async () => {
	assert.deepEqual((await spawn()).model, { providerID: "openai", id: "gpt-6.1-sol", variant: "high" })
})

test("defaults to plan even when the caller is build", async () => {
	assert.equal((await spawn()).agent, "plan")
})

test("explicit agent and model override the defaults without leaking the caller's variant", async () => {
	const created = await spawn({ agent: "build", model: "anthropic/claude-opus-5-5" })
	assert.equal(created.agent, "build")
	assert.deepEqual(created.model, { providerID: "anthropic", id: "claude-opus-5-5" })
})
