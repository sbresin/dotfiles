"""Offline native-package startup and non-destructive initialization check."""
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

package = Path(sys.argv[1])
assert (package / "bin/teddycloud").is_file(), "native package is not installed"
help_text = subprocess.run([package / "bin/teddycloud", "--help"], capture_output=True).stdout
assert b"--base_path" in help_text
assert (package / "share/teddycloud/data/www/web/index.html").is_file()

with tempfile.TemporaryDirectory() as temp:
    state = Path(temp)
    for attempt in range(2):
        subprocess.run([package / "bin/teddycloud-init", state], check=True)
        sentinel = state / "config/nix-sentinel"
        if attempt == 0:
            sentinel.write_text("retain operator settings\n")
        assert sentinel.read_text() == "retain operator settings\n"
        with (state / "server.log").open("wb") as log:
            server = subprocess.Popen([
                package / "bin/teddycloud", "--base_path", state, "--config-set",
                "core.tonies_json_auto_update=false,core.server.http_port=18080,"
                "core.server.https_web_port=18443,core.server.https_api_port=19443,"
                "frontend.web_auth_enabled=true",
            ], cwd=state, stdout=log, stderr=subprocess.STDOUT, env={**os.environ, "TMPDIR": str(state / "tmp")})
            try:
                for _ in range(900):
                    assert server.poll() is None, (state / "server.log").read_text()
                    try:
                        response = urllib.request.urlopen("http://127.0.0.1:18080/web/", timeout=1)
                        assert response.status == 200
                        break
                    except (urllib.error.URLError, TimeoutError):
                        time.sleep(1)
                else:
                    raise AssertionError((state / "server.log").read_text())
            finally:
                server.terminate()
                try:
                    server.wait(timeout=15)
                except subprocess.TimeoutExpired:
                    server.kill()
                    server.wait()
        cert = state / "certs/server/ca-root.pem"
        assert cert.is_file(), (state / "server.log").read_text()
        digest = hashlib.sha256(cert.read_bytes()).digest()
        if attempt == 0:
            first_cert = digest
        assert digest == first_cert, "initialization replaced generated certificates"
        for directory in ("data/content", "data/library", "data/cache", "data/firmware", "data/www/custom_img", "data/www/plugins", "tmp"):
            assert (state / directory).is_dir(), directory
print("PASS: native CLI/assets, offline HTTP startup, state directories and repeat initialization")
