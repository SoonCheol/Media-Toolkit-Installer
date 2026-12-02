"""Shared Native Messaging framing and validation for Windows hosts."""
import json
import sys
from urllib.parse import urlsplit
import re

MAX_MESSAGE = 1024 * 1024


def read_message(stream=None):
    stream = sys.stdin.buffer if stream is None else stream
    header = stream.read(4)
    if len(header) != 4:
        raise ValueError("Incomplete native message header")
    size = int.from_bytes(header, "little")
    if not 0 < size <= MAX_MESSAGE:
        raise ValueError("Invalid native message size")
    data = stream.read(size)
    if len(data) != size:
        raise ValueError("Incomplete native message body")
    value = json.loads(data.decode("utf-8"))
    if not isinstance(value, dict):
        raise ValueError("Native message must be an object")
    return value


def write_message(value, stream=None):
    stream = sys.stdout.buffer if stream is None else stream
    data = json.dumps(value, ensure_ascii=False).encode("utf-8")
    if not 0 < len(data) <= MAX_MESSAGE:
        raise ValueError("Native response too large; reduce playlist size")
    stream.write(len(data).to_bytes(4, "little") + data)
    stream.flush()


def youtube_url(value, hosts, schemes=("https",)):
    if not isinstance(value, str) or not value.strip():
        raise ValueError("Expected a YouTube URL")
    parsed = urlsplit(value.strip())
    if (parsed.scheme not in schemes or parsed.hostname not in hosts
            or parsed.username is not None or parsed.password is not None
            or parsed.port not in (None, 80 if parsed.scheme == "http" else 443)):
        raise ValueError("Expected a YouTube URL")
    return parsed


def valid_video_id(value):
    return isinstance(value, str) and re.fullmatch(r"[A-Za-z0-9_-]{11}", value) is not None


def validate_titles(value):
    if not isinstance(value, dict) or not all(
        valid_video_id(key) and isinstance(title, str) for key, title in value.items()
    ):
        raise ValueError("Invalid playlist titles")
    return value


def validate_tracks(value):
    if not isinstance(value, list) or not all(
        isinstance(track, list) and len(track) == 2
        and all(isinstance(field, str) for field in track) for track in value
    ):
        raise ValueError("Invalid track list")
    return value
