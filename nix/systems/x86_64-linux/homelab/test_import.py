"""Run the evaluated boot import script with a fake external ZFS interface."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[4]
evaluated = subprocess.run([
    "nix", "eval", "--raw", "path:.#nixosConfigurations.homelab.config.systemd.services.zfs-import-9917250713661770942.script",
    "--no-write-lock-file",
], cwd=root, capture_output=True, text=True, check=True).stdout
with tempfile.TemporaryDirectory() as temp:
    temp = Path(temp)
    zpool = temp / "zpool"
    zpool.write_text('''#!/usr/bin/env python3
import json, os, pathlib, sys
p = pathlib.Path(os.environ["IMPORT_FIXTURE"])
data = json.loads(p.read_text())
args = sys.argv[1:]
data["calls"].append(args)
p.write_text(json.dumps(data))
if args == ["get", "-H", "-o", "value", "guid", "tank"]:
    if not data.get("imported"): sys.exit(1)
    print(data["imported"])
elif args == ["list", "tank"]:
    sys.exit(0 if data.get("imported") else 1)
elif args == ["import", "-d", "/dev/disk/by-id"]:
    print(data["scan"])
elif args == ["import", "-d", "/dev/disk/by-id", "-N", "9917250713661770942"]:
    if not data.get("available"): sys.exit(1)
    data["imported"] = "9917250713661770942"
    p.write_text(json.dumps(data))
else:
    sys.exit(1)
''')
    zpool.chmod(0o755)
    sleep = temp / "sleep"
    sleep.write_text('#!/bin/sh\nprintf x >> "$IMPORT_SLEEPS"\n')
    sleep.chmod(0o755)
    script = re.sub(r'/nix/store/[^\s"\']+/(?:sbin|bin)/zpool', str(zpool), evaluated)
    script = re.sub(r'/nix/store/[^\s"\']+/bin/awk', shutil.which("awk"), script)
    fixture = temp / "state.json"
    delays = temp / "sleeps"
    env = {**os.environ, "PATH": f"{temp}:{os.environ['PATH']}", "ZFS_FORCE": "", "IMPORT_FIXTURE": str(fixture), "IMPORT_SLEEPS": str(delays)}
    online = "  pool: another\n    id: 123\n state: ONLINE\n  pool: tank\n    id: 9917250713661770942\n state: ONLINE\n"
    for name, values, expected, waits in [
        ("healthy target after unrelated pool", {"scan": online, "available": True}, 0, False),
        ("already imported", {"scan": "", "imported": "9917250713661770942"}, 0, False),
        ("wrong existing tank", {"scan": online, "imported": "123"}, 1, False),
        ("absent pool", {"scan": ""}, 1, True),
        ("adjacent 64-bit GUID", {"scan": online.replace("9917250713661770942", "9917250713661770943")}, 1, True),
        ("degraded bounded fallback", {"scan": online.replace("state: ONLINE\n", "state: DEGRADED\n"), "available": True}, 0, True),
    ]:
        fixture.write_text(json.dumps({**values, "calls": []}))
        delays.unlink(missing_ok=True)
        result = subprocess.run(["bash", "-e", "-c", script], env=env, capture_output=True, text=True)
        calls = json.loads(fixture.read_text())["calls"]
        assert (result.returncode == 0) == (expected == 0), (name, result.stdout, result.stderr, calls)
        assert delays.exists() == waits, (name, "unexpected readiness delay")
        assert all("-f" not in call for call in calls), (name, "forced import")
        imports = [call for call in calls if call[:1] == ["import"] and "-N" in call]
        assert all(call[-1] == "9917250713661770942" for call in imports), (name, "wrong import identity")
        if name == "wrong existing tank":
            assert not imports, "must not import over an unexpected existing pool"
print("PASS: evaluated boot importer handles names/GUIDs, readiness, existing identity, missing/degraded disks without forced import")
