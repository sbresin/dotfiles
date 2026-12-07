"""Exercise the real guard/export script without mounting or touching real disks."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

script = Path(__file__).with_name("data-ready.sh")
assert script.is_file(), "storage guard is not implemented"
with tempfile.TemporaryDirectory() as temp:
    temp = Path(temp)
    fake = temp / "command"
    fake.write_text('''#!/usr/bin/env python3
import json, os, pathlib, sys
key = " ".join([pathlib.Path(sys.argv[0]).name, *sys.argv[1:]])
data = json.loads(pathlib.Path(os.environ["STORAGE_FIXTURE"]).read_text())
if key not in data:
    sys.exit(1)
print(data[key])
''')
    fake.chmod(0o755)
    for name in ("findmnt", "zpool", "zfs", "install"):
        (temp / name).symlink_to(fake)
    fixture = temp / "fixture.json"
    env = {**os.environ, "PATH": f"{temp}:{os.environ['PATH']}", "STORAGE_FIXTURE": str(fixture)}
    data_key = "findmnt -rn -M /srv/data -o FSTYPE,UUID,SOURCE,FSROOT"
    ssd_key = "findmnt -rn -M /srv/ssd-storage -o FSTYPE,UUID,SOURCE,FSROOT"
    pool_key = "zpool get -H -o value guid tank"
    child_key = "findmnt -rn -M /tank/backups -o FSTYPE,SOURCE"
    datasets_key = "zfs list -H -t filesystem -o name,mountpoint,mounted -r tank"
    good = {
        data_key: "btrfs a7e2ea2a-5d03-4478-9a28-0429ae8ebe2f /dev/sdb1 /",
        ssd_key: "btrfs SSD-UUID /dev/mapper/crypted[/@ssd-storage] /@ssd-storage",
        "findmnt -rn -M /tank -o FSTYPE,SOURCE": "zfs tank",
        child_key: "zfs tank/backups",
        pool_key: "9917250713661770942",
        datasets_key: "tank\t/tank\tyes\ntank/backups\t/tank/backups\tyes",
    }
    cases = [
        ("healthy", good, {"/tank", "/tank/backups", "/srv/data", "/srv/ssd-storage"}),
        ("HDD absent", {ssd_key: good[ssd_key]}, {"/srv/ssd-storage"}),
        ("wrong data UUID", {**good, data_key: "btrfs WRONG /dev/sdb1 /"}, {"/tank", "/tank/backups", "/srv/ssd-storage"}),
        ("wrong SSD device", {**good, ssd_key: "btrfs SSD /dev/sda1 /@ssd-storage"}, {"/tank", "/tank/backups", "/srv/data"}),
        ("wrong SSD subvolume", {**good, ssd_key: "btrfs SSD /dev/mapper/crypted[/@persistent] /@persistent"}, {"/tank", "/tank/backups", "/srv/data"}),
        ("wrong pool GUID", {**good, pool_key: "123"}, {"/srv/data", "/srv/ssd-storage"}),
        ("missing child", {k: v for k, v in good.items() if k != child_key}, {"/srv/data", "/srv/ssd-storage"}),
        ("unexpected dataset", {**good, datasets_key: good[datasets_key] + "\ntank/extra\t/other\tyes"}, {"/srv/data", "/srv/ssd-storage"}),
        ("nothing mounted", {}, set()),
    ]
    for name, data, expected in cases:
        fixture.write_text(json.dumps(data))
        result = subprocess.run(["bash", script, "--exports"], env=env, text=True, capture_output=True)
        assert result.returncode == 0, (name, result.stderr)
        assert {line.split()[0] for line in result.stdout.splitlines()} == expected, (name, result.stdout)
        assert all("root_squash" in line and "sync" in line and "no_root_squash" not in line for line in result.stdout.splitlines())
        for root in ("/tank", "/srv/data", "/srv/ssd-storage"):
            ready = subprocess.run(["bash", script, root], env=env, capture_output=True)
            assert (ready.returncode == 0) == (root in expected), (name, root)
    fixture.write_text("{}")
    assert subprocess.run(["bash", script, "/persistent"], env=env).returncode != 0
    assert subprocess.run(["bash", script, "--prepare-media"], env=env).returncode != 0
print(f"PASS: {len(cases)} storage/export scenarios, unknown root and missing-media setup rejected")
