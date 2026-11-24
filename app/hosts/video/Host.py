import sys, json, struct, subprocess
from pathlib import Path
import re
from urllib.parse import parse_qs, urlsplit

BASE = Path(__file__).parent.resolve()
sys.path.insert(0, str(BASE.parent))
from paths import download_root, playlist_folder

OUTPUT = download_root("Video")
LOG = BASE / "temp" / "host.log"

def log(s):
    try:
        LOG.parent.mkdir(exist_ok=True)
        with open(LOG, "a", encoding="utf-8", errors="ignore") as f:
            f.write(s + "\n")
    except: pass

def send(msg):
    data = json.dumps(msg, ensure_ascii=False).encode('utf-8')
    sys.stdout.buffer.write(struct.pack('I', len(data)))
    sys.stdout.buffer.write(data)
    sys.stdout.buffer.flush()

def read():
    raw = sys.stdin.buffer.read(4)
    if not raw: return None
    ln = struct.unpack('I', raw)[0]
    return json.loads(sys.stdin.buffer.read(ln).decode('utf-8'))

def valid_id(value):
    return isinstance(value, str) and re.fullmatch(r"[A-Za-z0-9_-]{11}", value) is not None


def main():
    try:
        msg = read()
        log(f"RECV: {msg}")
        if not msg:
            send({"status":"error","message":"No message"})
            return
        url = (msg.get('url') or "").strip()
        qtype = msg.get('type') or "single"
        quality = msg.get('quality') or "best"
        log(f"URL: {url} TYPE: {qtype} QUAL: {quality}")
        if not url:
            send({"status":"error","message":"URL empty"})
            return
        parsed = urlsplit(url)
        if parsed.scheme not in {"http", "https"} or parsed.hostname not in {"youtube.com", "www.youtube.com", "m.youtube.com", "youtu.be"}:
            raise ValueError("Expected a YouTube URL")
        if quality not in {"best", "1080", "720"}:
            raise ValueError("Invalid quality")
        if qtype in {"list", "selected"}:
            playlist_id = parse_qs(parsed.query).get("list", [""])[0]
            if not re.fullmatch(r"[A-Za-z0-9_-]{1,128}", playlist_id):
                raise ValueError("Invalid playlist ID")
        if qtype == "list":
            result = subprocess.run([
                str(BASE / "yt-dlp.exe"), "--flat-playlist", "--dump-single-json",
                "--encoding", "utf-8", "--", f"https://www.youtube.com/playlist?list={playlist_id}",
            ], capture_output=True, encoding="utf-8", errors="replace", timeout=90, check=True)
            data = json.loads(result.stdout)
            entries = [
                {"id": item["id"], "title": str(item.get("title") or item["id"])[:250]}
                for item in (data.get("entries") or [])
                if item and valid_id(item.get("id"))
            ]
            if not entries:
                raise ValueError("No videos found")
            send({"status": "success", "entries": entries, "playlistTitle": data.get("title")})
            return
        if qtype == "selected":
            ids = msg.get("selectedIds")
            if not isinstance(ids, list) or not ids or not all(map(valid_id, ids)):
                raise ValueError("Select at least one valid video")
            folder = playlist_folder(OUTPUT, msg.get("playlistTitle"), playlist_id)
            cmd = [sys.executable, str(BASE / "downloader.py"), "--selected", quality, str(folder), *ids]
        elif qtype == "single":
            folder = OUTPUT
            cmd = [sys.executable, str(BASE / "downloader.py"), url, qtype, quality]
        else:
            raise ValueError("Invalid download mode")
        log(f"RUN: {cmd}")
        subprocess.Popen(cmd, cwd=str(BASE), creationflags=subprocess.CREATE_NEW_CONSOLE)
        send({"status":"success","message":f"Downloading: {url}","path":str(folder)})
    except Exception as e:
        log(f"EXC: {e}")
        send({"status":"error","message":str(e)})

if __name__ == "__main__":
    main()


