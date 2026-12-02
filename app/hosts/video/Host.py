import sys, json, subprocess
import logging
from logging.handlers import RotatingFileHandler
from pathlib import Path
import re
from urllib.parse import parse_qs

BASE = Path(__file__).parent.resolve()
sys.path.insert(0, str(BASE.parent))
from paths import download_root, playlist_folder
from runtime_paths import media_bin
from native import read_message, write_message, youtube_url, valid_video_id

BIN = media_bin(BASE)

OUTPUT = download_root("Video")
LOG = BASE / "temp" / "host.log"

def log(event):
    handler = None
    try:
        LOG.parent.mkdir(exist_ok=True)
        handler = RotatingFileHandler(LOG, maxBytes=256 * 1024, backupCount=1, encoding="utf-8")
        handler.setFormatter(logging.Formatter("%(asctime)s %(message)s"))
        handler.handle(logging.LogRecord(__name__, logging.INFO, __file__, 0, event, (), None))
    except OSError:
        pass
    finally:
        if handler is not None:
            handler.close()


def send(msg):
    write_message(msg)


def main():
    try:
        msg = read_message()
        log("RECV")
        parsed = youtube_url(msg.get("url"), {"youtube.com", "www.youtube.com", "m.youtube.com", "youtu.be"},
                             ("https", "http"))
        url = parsed.geturl()
        qtype = msg.get("type", "single")
        quality = msg.get("quality", "best")
        if not isinstance(qtype, str) or qtype not in {"single", "list", "selected"}:
            raise ValueError("Invalid download mode")
        if not isinstance(quality, str) or quality not in {"best", "1080", "720"}:
            raise ValueError("Invalid quality")
        if msg.get("playlistTitle") is not None and not isinstance(msg["playlistTitle"], str):
            raise ValueError("Invalid playlist title")
        if qtype in {"list", "selected"}:
            playlist_id = parse_qs(parsed.query).get("list", [""])[0]
            if not re.fullmatch(r"[A-Za-z0-9_-]{1,128}", playlist_id):
                raise ValueError("Invalid playlist ID")
        if qtype == "list":
            result = subprocess.run([
                str(BIN / "yt-dlp.exe"), "--flat-playlist", "--dump-single-json",
                "--encoding", "utf-8", "--", f"https://www.youtube.com/playlist?list={playlist_id}",
            ], capture_output=True, encoding="utf-8", errors="replace", timeout=90, check=True)
            data = json.loads(result.stdout)
            entries = [
                {"id": item["id"], "title": str(item.get("title") or item["id"])[:250]}
                for item in (data.get("entries") or [])
                if item and valid_video_id(item.get("id"))
            ]
            if not entries:
                raise ValueError("No videos found")
            send({"status": "success", "entries": entries, "playlistTitle": data.get("title")})
            return
        if qtype == "selected":
            ids = msg.get("selectedIds")
            if not isinstance(ids, list) or not ids or not all(map(valid_video_id, ids)):
                raise ValueError("Select at least one valid video")
            folder = playlist_folder(OUTPUT, msg.get("playlistTitle"), playlist_id)
            cmd = [sys.executable, str(BASE / "downloader.py"), "--selected", quality, str(folder), *ids]
        elif qtype == "single":
            folder = OUTPUT
            cmd = [sys.executable, str(BASE / "downloader.py"), url, qtype, quality]
        else:
            raise ValueError("Invalid download mode")
        log(f"RUN: {qtype}")
        subprocess.Popen(cmd, cwd=str(BASE), creationflags=subprocess.CREATE_NEW_CONSOLE)
        send({"status":"success","message":f"Downloading: {url}","path":str(folder)})
    except Exception as e:
        log(f"EXC: {type(e).__name__}")
        send({"status":"error","message":str(e)[:2000]})

if __name__ == "__main__":
    main()


