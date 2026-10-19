import type { HunkExtensionAPI } from "hunkdiff/extension";

export default function (hunk: HunkExtensionAPI) {
  hunk.registerFileLanguage("cls", "apex");
  hunk.registerFileLanguage("trigger", "apex");
}
