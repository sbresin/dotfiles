// V2 CLI plugin port of session-state.
// CLI plugins can access server URL via context.client.server.info().
import { Plugin } from "@opencode/plugin/tui"
import { execFile } from "node:child_process"
import { mkdir, readdir, readFile, rename, unlink, writeFile } from "node:fs/promises"
import { join } from "node:path"
import { createEffect, createRoot } from "solid-js"
import { SessionState } from "./rpc.js"

const RUNTIME_DIR = join(
	process.env.XDG_RUNTIME_DIR ?? `/run/user/${process.getuid?.() ?? 0}`,
	"opencode",
	"session-state",
)

// 50 sessions per page; V1 published everything its per-project server had (~45/project).
const INITIAL_SYNC_PAGES = 2
// Project.ID.global in @opencode/schema
const GLOBAL_PROJECT = "global"
// tmux pane options through which tmux-sessions finds this TUI
const PANE_OPTION_PROJECT = "@opencode_project"
const PANE_OPTION_DIRECTORY = "@opencode_directory"
const PANE_OPTION_SESSION = "@opencode_session"

type SessionInfo = Awaited<ReturnType<Plugin.Context["client"]["session"]["get"]>>
type Project = { id: string; directory: string }

// "done" is not tracked here: tmux-sessions derives it from finished_at and
// its own record of when the user last switched to the session.
type State = "idle" | "running" | "question"
type Reason = "busy" | "permission" | "form"

type StateFile = {
	version: 3
	session_id: string
	project_id: string
	directory: string
	worktree: string
	state: State
	reason?: Reason
	title: string
	time_updated: number
	updated_at: number
	finished_at: number
	server_url: string
}

function statePath(sessionID: string): string {
	return join(RUNTIME_DIR, `${sessionID}.json`)
}

async function writeStateFile(record: StateFile): Promise<void> {
	await mkdir(RUNTIME_DIR, { recursive: true })
	const target = statePath(record.session_id)
	const temporary = `${target}.${process.pid}.tmp`
	await writeFile(temporary, `${JSON.stringify(record)}\n`)
	await rename(temporary, target)
}

async function removeStateFile(sessionID: string): Promise<void> {
	try {
		await unlink(statePath(sessionID))
	} catch (error) {
		if (
			typeof error === "object" &&
			error !== null &&
			"code" in error &&
			(error as { code: string }).code !== "ENOENT"
		) {
			throw error
		}
	}
}

// Recovers finished_at across TUI restarts; files from older plugin versions
// only recorded state "done", so fall back to their time_updated.
async function storedFinishedAt(sessionID: string): Promise<number> {
	try {
		const data = JSON.parse(await readFile(statePath(sessionID), "utf-8")) as Record<string, unknown>
		if (typeof data.finished_at === "number") return data.finished_at
		if (data.state === "done" && typeof data.time_updated === "number") return data.time_updated
	} catch {
		// No previous file
	}
	return 0
}

function tmux(args: string[]): Promise<void> {
	return new Promise((resolve) => execFile("tmux", args, { timeout: 2000 }, () => resolve()))
}

function eventSessionID(data: unknown): string | undefined {
	const d = data as { sessionID?: string; durable?: { aggregateID?: string } }
	return d.sessionID ?? d.durable?.aggregateID
}

export default Plugin.define({
	id: "session-state",
	setup(context) {
		let serverUrl = ""

		const location = context.location ?? context.data.location.default()
		const directory = location.directory
		const pane = process.env.TMUX_PANE

		// A V2 TUI serves every location of its project (main checkout plus
		// linked git worktrees), and the same is true of its sessions, so
		// ownership is by project rather than by directory prefix. The
		// pseudo-project "global" has no checkout; fall back to the directory.
		let project: Project = { id: GLOBAL_PROJECT, directory }
		const projectReady = (async () => {
			const runtime = (location as { project?: Project }).project
			const info = runtime ?? (await context.client.location.get({ location: { directory } })).project
			if (info?.id) project = { id: info.id, directory: info.directory }
		})().catch(() => {})

		// Advertise which project this pane's TUI serves. The option dies with
		// the pane, so tmux-sessions never sees stale TUIs.
		if (pane) {
			void projectReady.then(async () => {
				await tmux(["set-option", "-p", "-t", pane, PANE_OPTION_PROJECT, project.id])
				await tmux(["set-option", "-p", "-t", pane, PANE_OPTION_DIRECTORY, directory])
			})
		}

		// Advertise the session this TUI shows, so switching to the pane from
		// tmux-sessions can mark it seen. The route is a reactive store.
		const disposeRouteWatch = pane
			? createRoot((dispose) => {
					let advertised: string | undefined
					createEffect(() => {
						const route = context.ui.router.current()
						const sessionID = route.type === "session" ? route.sessionID : undefined
						if (sessionID === advertised) return
						advertised = sessionID
						void tmux(
							sessionID
								? ["set-option", "-p", "-t", pane, PANE_OPTION_SESSION, sessionID]
								: ["set-option", "-p", "-u", "-t", pane, PANE_OPTION_SESSION],
						)
					})
					return dispose
				})
			: () => {}

		const pendingPermissions = new Map<string, Set<string>>()
		// The V2 question tool asks through forms, not permissions
		const pendingForms = new Map<string, Set<string>>()
		const finishedAt = new Map<string, number>()
		// Subagents (incl. background ones) still running per root session;
		// the root's own execution ends when it hands work off to them.
		const runningChildren = new Map<string, Set<string>>()
		const rootCache = new Map<string, string>()

		function addPending(pending: Map<string, Set<string>>, rootID: string, id: string): void {
			const ids = pending.get(rootID) ?? new Set<string>()
			ids.add(id)
			pending.set(rootID, ids)
		}

		function removePending(pending: Map<string, Set<string>>, rootID: string, id: unknown): void {
			const ids = pending.get(rootID)
			if (!ids || typeof id !== "string") return
			ids.delete(id)
			if (ids.size === 0) pending.delete(rootID)
		}

		function hasPending(pending: Map<string, Set<string>>, sessionID: string): boolean {
			return (pending.get(sessionID)?.size ?? 0) > 0
		}

		function isGlobal(): boolean {
			return project.id === GLOBAL_PROJECT
		}

		function isOurSession(session: { projectID?: string; location?: { directory: string } }): boolean {
			if (isGlobal()) return session.location?.directory === directory
			return session.projectID === project.id
		}

		// The TUI data store only holds sessions this TUI has touched, and the
		// shared V2 server broadcasts every session's events to every TUI. On a
		// cache miss, fetch from the server so our own cold sessions still sync;
		// foreign sessions are rejected by isOurSession either way.
		const foreignSessions = new Set<string>()

		async function resolveSession(sessionID: string): Promise<SessionInfo | undefined> {
			const cached = context.data.session.get(sessionID)
			if (cached) return cached
			if (foreignSessions.has(sessionID)) return undefined
			try {
				return await context.client.session.get({ sessionID })
			} catch {
				return undefined
			}
		}

		// Only the TUI in the targeted tmux pane navigates, and only to its own
		// project's sessions, so a picker selection never hijacks another TUI.
		const sessionStateRpc = context.client.rpc(SessionState)
		const unsubscribeSelect = sessionStateRpc.events.on("selected", async (event) => {
			const { sessionID, pane: target } = event.data as { sessionID?: string; pane?: string }
			if (!pane || target !== pane || !sessionID) return
			await projectReady
			const session = await resolveSession(sessionID)
			if (!session || !isOurSession(session)) {
				context.ui.toast.show({ message: `Session ${sessionID} belongs to another project`, variant: "error" })
				return
			}
			context.ui.router.navigate({ type: "session", sessionID })
			if (context.ui.tabs.enabled()) context.ui.tabs.focus(sessionID)
		})

		async function syncSession(sessionID: string, known?: SessionInfo, running?: boolean): Promise<void> {
			const session = known ?? (await resolveSession(sessionID))
			if (!session) return
			if (session.parentID || !isOurSession(session)) {
				foreignSessions.add(sessionID)
				return
			}

			const status = running === undefined ? context.data.session.status(sessionID) : running ? "running" : "idle"

			let state: State = "idle"
			let reason: Reason | undefined

			if (hasPending(pendingPermissions, sessionID)) {
				state = "question"
				reason = "permission"
			} else if (hasPending(pendingForms, sessionID)) {
				state = "question"
				reason = "form"
			} else if (status === "running" || hasPending(runningChildren, sessionID)) {
				state = "running"
				reason = "busy"
			}

			if (!finishedAt.has(sessionID)) finishedAt.set(sessionID, await storedFinishedAt(sessionID))

			await writeStateFile({
				version: 3,
				session_id: sessionID,
				project_id: project.id,
				directory: session.location?.directory ?? "",
				worktree: project.directory,
				state,
				reason,
				title: session.title ?? "Untitled",
				time_updated: session.time.updated,
				updated_at: Date.now(),
				finished_at: finishedAt.get(sessionID) ?? 0,
				server_url: serverUrl,
			})
		}

		async function gcStaleFiles(liveIDs: Set<string>): Promise<void> {
			let entries: string[]
			try {
				entries = await readdir(RUNTIME_DIR)
			} catch {
				return
			}

			await Promise.all(
				entries
					.filter((e) => e.endsWith(".json") && !e.endsWith(".tmp"))
					.map((e) => e.slice(0, -5))
					.filter((id) => !liveIDs.has(id))
					.map(async (id) => {
						try {
							const content = await readFile(statePath(id), "utf-8")
							const data = JSON.parse(content) as Partial<StateFile>
							// Other TUIs share this server; only touch files for our project.
							if (data.server_url !== serverUrl || data.worktree !== project.directory) return
						} catch {
							return
						}
						await removeStateFile(id)
					}),
			)
		}

		// The data store is never bulk-loaded (even the built-in session picker
		// queries the API directly), so enumerate from the server like V1 did,
		// using the same project-scoped query as the picker.
		async function listRootSessions(): Promise<SessionInfo[]> {
			const scope = isGlobal() ? { directory } : { project: project.id }
			const sessions: SessionInfo[] = []
			let cursor: string | undefined
			for (let page = 0; page < INITIAL_SYNC_PAGES; page++) {
				const response = await context.client.session.list({
					...scope,
					parentID: null,
					order: "desc",
					limit: 50,
					cursor,
				})
				sessions.push(...response.data)
				cursor = response.cursor?.next ?? undefined
				if (!cursor) break
			}
			return sessions
		}

		async function initialSync(): Promise<void> {
			try {
				const [info] = await Promise.all([context.client.server.info(), projectReady])
				serverUrl = info.urls[0] ?? ""

				const [rootSessions, active] = await Promise.all([
					listRootSessions(),
					context.client.session.active().catch(() => ({}) as Record<string, unknown>),
				])

				await Promise.all(
					Object.keys(active).map(async (id) => {
						const rootID = await rootOf(id)
						if (rootID !== id) addPending(runningChildren, rootID, id)
					}),
				)

				await Promise.all(rootSessions.map((s) => syncSession(s.id, s, s.id in active)))
				await gcStaleFiles(new Set(rootSessions.map((s) => s.id)))
			} catch {
				// Non-fatal: events will still populate state as sessions run.
			}
		}

		void initialSync()

		// The store's session.root() only knows sessions this TUI has loaded,
		// so walk parentIDs through the server for cold (e.g. background) subagents.
		async function rootOf(sessionID: string): Promise<string> {
			const cached = rootCache.get(sessionID)
			if (cached) return cached
			let current = sessionID
			for (let depth = 0; depth < 10; depth++) {
				const session =
					context.data.session.get(current) ??
					(await context.client.session.get({ sessionID: current }).catch(() => undefined))
				if (!session?.parentID) break
				current = session.parentID
			}
			rootCache.set(sessionID, current)
			return current
		}

		async function markStarted(data: unknown): Promise<void> {
			const sessionID = eventSessionID(data)
			if (!sessionID) return
			const rootID = await rootOf(sessionID)
			if (rootID !== sessionID) addPending(runningChildren, rootID, sessionID)
			await syncSession(rootID)
		}

		async function markFinished(data: unknown): Promise<void> {
			const sessionID = eventSessionID(data)
			if (!sessionID) return
			const rootID = await rootOf(sessionID)
			if (rootID === sessionID) {
				finishedAt.set(sessionID, Date.now())
			} else {
				removePending(runningChildren, rootID, sessionID)
				// Last subagent done while the root waits: the work is finished now
				if (!hasPending(runningChildren, rootID) && context.data.session.status(rootID) !== "running") {
					finishedAt.set(rootID, Date.now())
				}
			}
			await syncSession(rootID)
		}

		const stops = [
			context.data.on("session.created", async (event) => {
				if (event.data.parentID) return
				await syncSession(event.data.sessionID)
			}),
			context.data.on("session.renamed", async (event) => {
				await syncSession(event.data.sessionID)
			}),
			context.data.on("session.moved", async (event) => {
				foreignSessions.delete(event.data.sessionID)
				await syncSession(event.data.sessionID)
			}),
			context.data.on("session.deleted", async (event) => {
				const sessionID = event.data.sessionID
				pendingPermissions.delete(sessionID)
				pendingForms.delete(sessionID)
				finishedAt.delete(sessionID)
				runningChildren.delete(sessionID)
				await removeStateFile(sessionID)
			}),
			// V2 uses session.execution.* events instead of session.status
			context.data.on("session.execution.started", (event) => markStarted(event.data)),
			context.data.on("session.execution.succeeded", (event) => markFinished(event.data)),
			context.data.on("session.execution.failed", (event) => markFinished(event.data)),
			context.data.on("session.execution.interrupted", (event) => markFinished(event.data)),
			context.data.on("session.idle", (event) => markFinished(event.data)),
			context.data.on("permission.asked", async (event) => {
				const rootID = context.data.session.root(event.data.sessionID)
				addPending(pendingPermissions, rootID, event.data.id)
				await syncSession(rootID)
			}),
			context.data.on("permission.replied", async (event) => {
				const rootID = context.data.session.root(event.data.sessionID)
				const permissionID = (event.data as Record<string, unknown>).id ??
					(event.data as Record<string, unknown>).permissionID ??
					(event.data as Record<string, unknown>).requestID
				removePending(pendingPermissions, rootID, permissionID)
				await syncSession(rootID)
			}),
			context.data.on("form.created", async (event) => {
				const { form } = event.data
				const rootID = context.data.session.root(form.sessionID)
				addPending(pendingForms, rootID, form.id)
				await syncSession(rootID)
			}),
			context.data.on("form.replied", async (event) => {
				const rootID = context.data.session.root(event.data.sessionID)
				removePending(pendingForms, rootID, event.data.id)
				await syncSession(rootID)
			}),
			context.data.on("form.cancelled", async (event) => {
				const rootID = context.data.session.root(event.data.sessionID)
				removePending(pendingForms, rootID, event.data.id)
				await syncSession(rootID)
			}),
		]

		return () => {
			unsubscribeSelect()
			disposeRouteWatch()
			for (const stop of stops) stop()
			if (pane) {
				void tmux(["set-option", "-p", "-u", "-t", pane, PANE_OPTION_PROJECT])
				void tmux(["set-option", "-p", "-u", "-t", pane, PANE_OPTION_DIRECTORY])
				void tmux(["set-option", "-p", "-u", "-t", pane, PANE_OPTION_SESSION])
			}
		}
	},
})
