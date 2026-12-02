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

YOUTUBE_HOSTS = {"www.youtube.com", "youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be"}


def parse_media_url(value):
    from urllib.parse import parse_qs
    if not isinstance(value, str):
        raise ValueError("Expected a YouTube URL")
    value = value.strip()
    if re.search(r"[\x00-\x20\\]", value):
        raise ValueError("Expected a YouTube URL")
    parsed = youtube_url(value, YOUTUBE_HOSTS, ("https", "http"))
    if not re.fullmatch(r"[A-Za-z0-9.-]+(?::[0-9]+)?", parsed.netloc):
        raise ValueError("Expected a YouTube URL")
    query = parse_qs(parsed.query, keep_blank_values=True)
    path = parsed.path
    if parsed.hostname == "youtu.be":
        match = re.fullmatch(r"/([A-Za-z0-9_-]{11})/?", path)
        video_id = match.group(1) if match else ""
    elif path == "/watch":
        video_id = query.get("v", [""])[0]
    else:
        match = re.fullmatch(r"/(?:shorts|live|embed)/([A-Za-z0-9_-]{11})/?", path)
        video_id = match.group(1) if match else ""
    if not valid_video_id(video_id):
        video_id = ""
    playlist_id = query.get("list", [""])[0]
    if not (video_id or (parsed.hostname != "youtu.be" and path in ("/watch", "/playlist"))) or not re.fullmatch(r"[A-Za-z0-9_-]{1,128}", playlist_id):
        playlist_id = ""
    if not video_id and not playlist_id:
        raise ValueError("Expected a YouTube video or playlist URL")
    return {
        "videoId": video_id,
        "playlistId": playlist_id,
        "videoUrl": f"https://www.youtube.com/watch?v={video_id}" if video_id else "",
        "playlistUrl": f"https://www.youtube.com/playlist?list={playlist_id}" if playlist_id else "",
    }
