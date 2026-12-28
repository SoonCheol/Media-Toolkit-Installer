"""Produce an installable source-only ZIP from the exact CI source archive.

No third-party binary, generated host registration, logs or user files are bundled.
The source archive must be the same immutable commit used by the CI tests.
"""
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import sys
import zipfile

ROOT_FILES = {"Install-Media-Toolkit.cmd", "Install.ps1", "README.md", "설치-안내.md",
              "docs/BUILD.md", "docs/CURRENT-STATUS.md", "docs/TEST-CHECKLIST.md"}


def main():
    archive, output, sha = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
    if not re.fullmatch(r"[0-9a-f]{40}", sha):
        raise ValueError("Expected full candidate SHA")
    output.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(archive) as source:
        files = {}
        for item in source.infolist():
            if item.is_dir():
                continue
            parts = PurePosixPath(item.filename).parts
            if len(parts) < 2 or any(p in ("..", "/") for p in parts):
                raise ValueError(f"Unexpected archive entry: {item.filename}")
            rel = "/".join(parts[1:])
            if rel not in ROOT_FILES and not rel.startswith("app/"):
                continue
            if rel.startswith("app/runtime/") and rel != "app/runtime/python/LICENSE.txt":
                raise ValueError(f"Unexpected bundled runtime: {rel}")
            if PurePosixPath(rel).suffix.lower() in {".exe", ".dll", ".pyc", ".log", ".key", ".pfx", ".token"} or PurePosixPath(rel).name in {"launch.cmd", "native-host.json"}:
                raise ValueError(f"Unexpected runtime/generated file: {rel}")
            files[rel] = source.read(item)
        assert ROOT_FILES <= files.keys()
        manifest = json.loads(files["app/manifest.json"])
        version = manifest["version"]
        assert re.fullmatch(r"\d+\.\d+\.\d+", version) and manifest["version_name"] == f"{version} Beta"
        assert files["app/extension-id.txt"].decode().strip() == "eachehcgdlahklfcoakccolipldafmdi"
        files["SOURCE-COMMIT.txt"] = (sha + "\n").encode("ascii")
        target = output / f"Media-Toolkit-{version}-Beta-source.zip"
        with zipfile.ZipFile(target, "x", compression=zipfile.ZIP_DEFLATED) as package:
            for name, data in sorted(files.items()):
                package.writestr(name, data)
    with zipfile.ZipFile(target) as package:
        assert package.testzip() is None
        assert set(package.namelist()) == set(files)
        assert all(package.read(name) == data for name, data in files.items())
    digest = hashlib.sha256(target.read_bytes()).hexdigest()
    (output / "SHA256SUMS.txt").write_text(f"{digest}  {target.name}\n", encoding="ascii")
    print(f"PASS: source-only package {target.name}, {len(files)} files, SHA256={digest}")


if __name__ == "__main__":
    main()
