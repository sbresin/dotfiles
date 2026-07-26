import { tool } from "@opencode-ai/plugin"

// Note: Bun has no native clipboard API (PR #22956 was closed without merging).
// We use Bun.spawn() instead of Bun.$`` shell because wl-copy forks a background
// daemon to serve clipboard requests, and Bun shell waits for all child processes
// to exit, causing 45-60 second delays. Using Bun.spawn() with proc.unref()
// properly detaches from the forked daemon.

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
    args: (mimeType) => (mimeType ? ["wl-copy", "--type", mimeType] : ["wl-copy"]),
    label: "wl-copy (Wayland)",
    detach: true,
    supportsMime: true,
  },
  {
    cmd: "xclip",
    args: (mimeType) =>
      mimeType
        ? ["xclip", "-selection", "clipboard", "-t", mimeType]
        : ["xclip", "-selection", "clipboard"],
    label: "xclip (X11)",
    detach: true,
    supportsMime: true,
  },
  {
    cmd: "pbcopy",
    args: () => ["pbcopy"],
    label: "pbcopy (macOS)",
    detach: false,
    supportsMime: false,
  },
]

async function hasCommand(cmd: string): Promise<boolean> {
  try {
    await Bun.$`which ${cmd}`.quiet()
    return true
  } catch {
    return false
  }
}

async function pickBackend(): Promise<Backend> {
  for (const backend of BACKENDS) {
    if (await hasCommand(backend.cmd)) return backend
  }
  throw new Error(
    "No clipboard tool available. Install wl-copy (Wayland), xclip (X11), or use macOS (pbcopy).",
  )
}

export default tool({
  description:
    "Copy text or the contents of a file to the system clipboard. " +
    "Pass exactly one of `text` or `path`. " +
    "Uses wl-copy on Wayland, xclip on X11, or pbcopy on macOS.",
  args: {
    text: tool.schema.string().optional().describe("Literal text to copy"),
    path: tool.schema
      .string()
      .optional()
      .describe("Path to a file whose contents to copy"),
    mimeType: tool.schema
      .string()
      .optional()
      .describe(
        "MIME type for the clipboard content (e.g. 'text/html', 'image/png'). " +
          "Defaults to text/plain. Ignored by pbcopy.",
      ),
  },
  async execute({ text, path, mimeType }) {
    if ((text === undefined) === (path === undefined)) {
      throw new Error("Pass exactly one of `text` or `path`.")
    }

    const backend = await pickBackend()
    const stdin = path !== undefined ? Bun.file(path) : new Blob([text!])

    const proc = Bun.spawn(backend.args(mimeType), { stdin })
    if (backend.detach) proc.unref()
    await proc.exited

    const source = path !== undefined ? `contents of ${path}` : "text"
    const mime =
      mimeType === undefined
        ? ""
        : backend.supportsMime
          ? ` as ${mimeType}`
          : ` (mimeType ignored — ${backend.cmd} only supports plain text)`

    return `Copied ${source} to clipboard${mime} using ${backend.label}`
  },
})
