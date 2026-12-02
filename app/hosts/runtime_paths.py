"""Resolve a single directory for yt-dlp and the matching FFmpeg tools."""
from pathlib import Path

MEDIA_TOOLS = ("yt-dlp.exe", "ffmpeg.exe", "ffprobe.exe")


def media_bin(host_dir):
    """Prefer a complete shared runtime; retain the original host-local layout."""
    host_dir = Path(host_dir).resolve()
    shared = host_dir.parent.parent / "runtime" / "bin"
    if all((shared / name).is_file() for name in MEDIA_TOOLS):
        return shared
    return host_dir
