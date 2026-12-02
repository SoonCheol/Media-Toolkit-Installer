"""Check actual installed launchers with an invalid request; no download is started."""
import json
import os
import pathlib
import struct
import subprocess
import sys

root = pathlib.Path(sys.argv[1])
payload = json.dumps({"url": []}).encode("utf-8")
frame = struct.pack("<I", len(payload)) + payload
for feature in ("music", "video"):
    launcher = root / "hosts" / feature / "launch.cmd"
    result = subprocess.run(
        [os.environ["COMSPEC"], "/d", "/c", str(launcher)],
        input=frame, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=30,
    )
    assert result.returncode == 0, (feature, result.returncode, result.stderr)
    assert len(result.stdout) >= 4, (feature, result.stdout, result.stderr)
    size = struct.unpack("<I", result.stdout[:4])[0]
    assert size == len(result.stdout) - 4, (feature, size, result.stdout)
    response = json.loads(result.stdout[4:].decode("utf-8"))
    assert response["status"] == "error", (feature, response)
    print(f"PASS: installed {feature} launcher framing")
