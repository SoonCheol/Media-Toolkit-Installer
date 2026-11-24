import ctypes
import os
from pathlib import Path
import re
import uuid


def download_root(kind):
    path = Path.home() / "Downloads"
    if hasattr(ctypes, "windll"):
        guid = (ctypes.c_ubyte * 16).from_buffer_copy(uuid.UUID("374DE290-123F-4565-9164-39C4925E467B").bytes_le)
        value = ctypes.c_wchar_p()
        if ctypes.windll.shell32.SHGetKnownFolderPath(ctypes.byref(guid), 0, None, ctypes.byref(value)) == 0:
            try:
                path = Path(value.value)
            finally:
                ctypes.windll.ole32.CoTaskMemFree(value)
    return path / "Youtube Download" / kind


def safe_name(value, fallback="YouTube"):
    name = re.sub(r'[<>:"/\\|?*\x00-\x1f%]', "_", str(value or "")).strip()[:100].rstrip(" .")
    if not name or name in {".", ".."}:
        return fallback
    if re.fullmatch(r"(?i)(CON|PRN|AUX|NUL|COM[0-9¹²³]|LPT[0-9¹²³])", name.split(".")[0].rstrip()):
        return "_" + name
    return name


def playlist_folder(root, title, playlist_id):
    root.mkdir(parents=True, exist_ok=True)
    fallback = f"Playlist_{playlist_id}"
    base = safe_name(title, fallback)
    index = 0
    while True:
        suffix = "" if index == 0 else f" [{playlist_id}]" + (f" ({index})" if index > 1 else "")
        folder = root / (base + suffix)
        try:
            folder.mkdir()
        except FileExistsError:
            marker = folder / ".media-toolkit-playlist"
            if marker.is_file() and marker.read_text(encoding="ascii") == playlist_id:
                return folder
            index += 1
            continue
        (folder / ".media-toolkit-playlist").write_text(playlist_id, encoding="ascii")
        return folder


def publish(source, folder):
    index = 0
    while True:
        name = source.name if index == 0 else f"{source.stem} ({index}){source.suffix}"
        try:
            if os.name == "nt":
                source.rename(folder / name)
            else:
                (folder / name).hardlink_to(source)
            return
        except FileExistsError:
            index += 1

