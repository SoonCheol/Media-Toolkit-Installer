import subprocess
import sys
from pathlib import Path

BASE = Path(__file__).resolve().parent
sys.path.insert(0, str(BASE.parent))
from paths import download_root
from runtime_paths import media_bin

BIN = media_bin(BASE)


def download(urls, quality, output):
    print("[1] Reading video information and downloading streams", flush=True)
    limit = "" if quality == "best" else f"[height<={quality}]"
    formats = f"bv*[vcodec^=avc][ext=mp4]{limit}+ba[ext=m4a]/b[ext=mp4]{limit}/bv*{limit}+ba/b{limit}"
    return subprocess.run([
        str(BIN / "yt-dlp.exe"), "--no-playlist", "--no-overwrites", "--progress", "--ffmpeg-location", str(BIN),
        "-P", str(output), "-f", formats, "-S", "res,ext:mp4:m4a,vcodec:avc",
        "--merge-output-format", "mp4", "-o", "%(title)s [%(id)s].%(ext)s", "--", *urls,
    ], cwd=BASE).returncode


if __name__ == "__main__":
    if sys.argv[1] == "--selected":
        quality = sys.argv[2]
        output = Path(sys.argv[3])
        urls = [f"https://www.youtube.com/watch?v={video_id}" for video_id in sys.argv[4:]]
    else:
        output = download_root("Video")
        urls, quality = [sys.argv[1]], sys.argv[3]
    code = download(urls, quality, output)
    print(f"Download {'completed' if code == 0 else 'failed'} (exit code {code}).")
    if code == 0:
        print(f"[2] Stream merge and cleanup complete. Location: {output}", flush=True)
    input("Press Enter to close...")
    sys.exit(code)

