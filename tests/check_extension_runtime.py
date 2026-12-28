"""Actual installed extension + native messaging, in Chrome for Testing on disposable Windows CI."""
import base64
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
import urllib.request

ROOT = Path(__file__).resolve().parents[1]


def main():
    if os.environ.get("GITHUB_ACTIONS") != "true":
        raise RuntimeError("Use this check on disposable CI only")
    installed = Path(os.environ["LOCALAPPDATA"]) / "MediaToolkit"
    manifest = json.loads((installed / "manifest.json").read_text(encoding="utf-8"))
    extension_id = (installed / "extension-id.txt").read_text().strip()
    digest = hashlib.sha256(base64.b64decode(manifest["key"])).hexdigest()[:32]
    assert "".join(chr(97 + int(x, 16)) for x in digest) == extension_id
    assert set(manifest["permissions"]) == {"activeTab", "nativeMessaging", "scripting", "tabs"}
    assert "background" not in manifest
    chrome = Path(os.environ["MT_CHROME_TEST"])
    assert chrome.is_file()
    with tempfile.TemporaryDirectory(prefix="mt-extension-") as profile:
        browser = subprocess.Popen([
            str(chrome), "--headless=new", "--no-first-run", "--no-default-browser-check",
            "--disable-background-networking", "--no-proxy-server",
            "--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1",
            "--remote-debugging-port=0", "--user-data-dir=" + profile,
            "--load-extension=" + str(installed), "about:blank",
        ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            port_file = Path(profile) / "DevToolsActivePort"
            for _ in range(100):
                if browser.poll() is not None:
                    raise RuntimeError("Chrome exited early")
                if port_file.is_file():
                    break
                time.sleep(0.2)
            port = int(port_file.read_text().splitlines()[0])
            subprocess.run(["node", str(ROOT / "tests/check_extension_runtime.cjs"), str(port), extension_id], check=True, timeout=90)
        finally:
            browser.terminate()
            try:
                browser.wait(timeout=15)
            except subprocess.TimeoutExpired:
                browser.kill()
                browser.wait()


if __name__ == "__main__":
    main()
