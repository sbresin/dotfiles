import os
from pathlib import Path
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "stow/dot-config/hypr/scripts/monitor_toggle.sh"


class MonitorToggleTest(unittest.TestCase):
    def test_lid_power_preserves_an_enabled_output(self):
        # Catch missing DPMS off/on, disabling the only output, and dock regressions.
        for lid, external, manual, monitors, disabled, power in [
            ("closed", False, False, None, False, "off"),
            ("open", False, False, None, False, "on"),
            ("closed", False, True, None, False, "off"),
            ("closed", True, False, None, True, None),
            ("open", True, False, None, False, "on"),
            ("open", True, True, None, True, None),
            ("closed", False, False, "invalid JSON", False, "off"),
            (None, False, False, None, False, "on"),
            ("unknown", False, False, None, False, "on"),
            ("", False, False, None, False, "on"),
            ("not closed", False, False, None, False, "on"),
        ]:
            with self.subTest(lid=lid, external=external, manual=manual, monitors=monitors):
                with tempfile.TemporaryDirectory() as directory:
                    root = Path(directory)
                    lid_file = root / "lid"
                    if lid is not None:
                        lid_file.write_text(f"state:      {lid}\n")
                    flag = root / "hypr/internal-monitor-manually-disabled"
                    if manual:
                        flag.parent.mkdir()
                        flag.touch()
                    commands = root / "commands"
                    hyprctl = root / "hyprctl"
                    hyprctl.write_text("""#!/usr/bin/env bash
case "$*" in
  'monitors all -j') printf '%s\n' "$TEST_MONITORS" ;;
  eval\ *) printf '%s\n' "$2" >> "$TEST_COMMANDS" ;;
  *) exit 2 ;;
esac
""")
                    hyprctl.chmod(0o755)
                    layout = '[{"name":"eDP-1","disabled":false}'
                    if external:
                        layout += ',{"name":"DP-1","disabled":false}'
                    layout += "]"
                    subprocess.run(
                        ["bash", str(SCRIPT)],
                        env={
                            **os.environ,
                            "PATH": f"{root}:{os.environ['PATH']}",
                            "XDG_RUNTIME_DIR": str(root),
                            "LID_STATE_FILE": str(lid_file),
                            "TEST_MONITORS": layout if monitors is None else monitors,
                            "TEST_COMMANDS": str(commands),
                        },
                        check=True,
                        capture_output=True,
                        text=True,
                    )
                    calls = commands.read_text()
                    self.assertIn(f"disabled = {str(disabled).lower()}", calls)
                    if power is None:
                        self.assertNotIn("dpms", calls)
                    else:
                        self.assertIn(
                            f"hl.dispatch(hl.dsp.dpms({{ action = '{power}', monitor = 'eDP-1' }}))",
                            calls,
                        )
                    if not external and monitors is None:
                        self.assertFalse(flag.exists())


if __name__ == "__main__":
    unittest.main()
