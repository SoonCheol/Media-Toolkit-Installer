import json
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

BASE = Path(__file__).resolve().parent
sys.path.insert(0, str(BASE.parent))
from paths import download_root, playlist_folder, publish, safe_name
from runtime_paths import media_bin
from media_info import audio_duration, validate_boundaries, stream_codec
from native import read_message, write_message, parse_media_url, valid_video_id, validate_titles, validate_tracks

BIN = media_bin(BASE)

OUTPUT = download_root("Audio")
FORMATS = {
    "mp3-320": ("mp3", ["-c:a", "libmp3lame", "-b:a", "320k"]),
    "mp3-192": ("mp3", ["-c:a", "libmp3lame", "-b:a", "192k"]),
    "wav": ("wav", ["-c:a", "pcm_s16le"]),
    "m4a": ("m4a", ["-c:a", "aac", "-b:a", "192k"]),
}


def seconds(value):
    if not re.fullmatch(r"\d{1,4}:[0-5]\d(?::[0-5]\d)?", value):
        raise ValueError(f"Invalid timestamp: {value}")
    total = 0
    for part in value.split(":"):
        total = total * 60 + int(part)
    return total


def prepare(message):
    parsed = parse_media_url(message.get("url"))
    url = parsed["videoUrl"]
    quality = message.get("quality", "mp3-320")
    if not isinstance(quality, str) or quality not in FORMATS:
        raise ValueError("Invalid audio format")
    for field in ("cover", "playlist", "listOnly", "split"):
        if field in message and not isinstance(message[field], bool):
            raise ValueError(f"Invalid {field} flag")
    for field in ("title", "playlistTitle"):
        if message.get(field) is not None and not isinstance(message[field], str):
            raise ValueError(f"Invalid {field}")
    job = {"url": url, "quality": quality, "cover": message.get("cover") is True}
    if message.get("playlist"):
        playlist_id = parsed["playlistId"]
        if not playlist_id:
            raise ValueError("Invalid YouTube playlist ID")
        job.update(url=parsed["playlistUrl"], playlist=playlist_id,
                   title=message.get("playlistTitle"), selectedIds=message.get("selectedIds"))
        return job
    if not url:
        raise ValueError("Expected a YouTube video URL")
    tracks = [(seconds(time), safe_name(name)) for time, name in validate_tracks(message.get("tracks", []))]
    split = message.get("split", bool(tracks))
    if split and (not tracks or any(a[0] >= b[0] for a, b in zip(tracks, tracks[1:]))):
        raise ValueError("Track timestamps must be unique and in ascending order")
    job.update(title=safe_name(message.get("title")), tracks=tracks if split else [])
    return job


def stage(label, args, **kwargs):
    print(label, flush=True)
    try:
        return subprocess.run(args, check=True, **kwargs)
    except subprocess.CalledProcessError as error:
        raise RuntimeError(f"{label} (exit {error.returncode})") from error


def extract_audio(job, url, folder, prefix=""):
    extension, codec = FORMATS[job["quality"]]
    with tempfile.TemporaryDirectory(prefix=".media-toolkit-", dir=folder) as directory:
        work = Path(directory)
        art = job["cover"] and extension == "mp3"
        args = [str(BIN / "yt-dlp.exe"), "--no-playlist", "--ffmpeg-location", str(BIN),
                "--no-simulate", "--progress", "-f", "bestaudio/best", "--print-to-file", "after_move:filepath", str(work / "source.txt"),
                "-o", str(work / "source.%(ext)s")]
        if art:
            args += ["--write-thumbnail", "--convert-thumbnails", "jpg"]
        stage("[1] Reading video information and downloading source audio", args + ["--", url])
        source = Path((work / "source.txt").read_text(encoding="utf-8").strip())
        if source.parent != work or not source.is_file():
            raise RuntimeError("Downloaded source audio was not found")
        cover = work / "source.jpg"
        if art and not cover.is_file():
            print("Thumbnail unavailable; saving without cover art.", flush=True)
        tracks = job.get("tracks") or [(0, job["title"])]
        if job.get("tracks"):
            validate_boundaries(tracks, audio_duration(source, BIN / "ffprobe.exe"))
        # Copy AAC only for a complete, unsplit track. Accurate split boundaries
        # continue to use the original encoding path.
        probe = BIN / "ffprobe.exe"
        copy_audio = extension == "m4a" and not job.get("tracks") and stream_codec(source, probe, "a:0") == "aac"
        has_cover = art and cover.is_file()
        copy_cover = has_cover and stream_codec(cover, probe, "v:0") == "mjpeg"
        def encode_track(item):
            index, (start, name) = item
            number = f"{index + 1:02}. " if job.get("tracks") else prefix
            output = work / f"{number}{name}.{extension}"
            label = f"[2] Encoding {index + 1}/{len(tracks)}: {name}"

            def command(use_audio_copy, use_cover_copy):
                ffmpeg = [str(BIN / "ffmpeg.exe"), "-nostdin"]
                if not use_audio_copy:
                    ffmpeg += ["-ss", str(start)]
                ffmpeg += ["-i", str(source)]
                if has_cover:
                    ffmpeg += ["-i", str(cover), "-map", "0:a:0", "-map", "1:v:0",
                               "-c:v", "copy" if use_cover_copy else "mjpeg", "-disposition:v", "attached_pic"]
                else:
                    ffmpeg += ["-map", "0:a:0"]
                if index + 1 < len(tracks):
                    ffmpeg += ["-t", str(tracks[index + 1][0] - start)]
                return ffmpeg + (["-c:a", "copy"] if use_audio_copy else codec) + [str(output)]

            try:
                stage(label, command(copy_audio, copy_cover))
                if not output.is_file() or not output.stat().st_size:
                    raise RuntimeError(f"Empty output: {output.name}")
            except RuntimeError:
                if not (copy_audio or copy_cover):
                    raise
                # Never publish a partial copy. Retry only inside our private work dir.
                output.unlink(missing_ok=True)
                stage(label + " (copy fallback)", command(False, False))
                if not output.is_file() or not output.stat().st_size:
                    raise RuntimeError(f"Empty output: {output.name}")
            return output
        workers = min(len(tracks), 4, max(1, (os.cpu_count() or 1) // 2))
        if workers == 1:
            outputs = [encode_track(item) for item in enumerate(tracks)]
        else:
            # All workers finish in the private directory before any output is published.
            # map preserves track order, including when encoders finish out of order.
            with ThreadPoolExecutor(max_workers=workers) as executor:
                outputs = list(executor.map(encode_track, enumerate(tracks)))
        print("[3] Saving verified outputs and cleaning temporary files", flush=True)
        for output in outputs:
            publish(output, folder)
    return len(outputs)


def extract(job):
    folder = Path(job["folder"])
    folder.mkdir(parents=True, exist_ok=True)
    if job.get("playlist"):
        count = 0
        for index, video_id in enumerate(job["selectedIds"], 1):
            title = job.get("titles", {}).get(video_id) or video_id
            print(f"Playlist {index}/{len(job['selectedIds'])}: {title}", flush=True)
            count += extract_audio({**job, "title": safe_name(title)}, f"https://www.youtube.com/watch?v={video_id}",
                                   folder, f"{index:03}. ")
    else:
        count = extract_audio(job, job["url"], folder)
    print(f"Completed: {count} audio file(s)\nLocation: {folder}", flush=True)


def respond(message):
    write_message(message)


def serve():
    try:
        message = read_message()
        job = prepare(message)
        if job.get("playlist") and message.get("listOnly"):
            result = subprocess.run([
                str(BIN / "yt-dlp.exe"), "--flat-playlist", "--dump-single-json", "--encoding", "utf-8", "--", job["url"],
            ], capture_output=True, encoding="utf-8", errors="replace", timeout=90, check=True)
            data = json.loads(result.stdout)
            entries = [
                {"id": item["id"], "title": str(item.get("title") or item["id"])[:250]}
                for item in (data.get("entries") or []) if item and valid_video_id(item.get("id"))
            ]
            if not entries:
                raise ValueError("No videos found in the playlist")
            respond({"status": "ok", "entries": entries, "playlistTitle": data.get("title")})
            return
        if job.get("playlist"):
            ids = job["selectedIds"]
            if not isinstance(ids, list) or not ids or not all(map(valid_video_id, ids)):
                raise ValueError("Select at least one valid playlist video")
            job["titles"] = validate_titles(message.get("titles", {}))
            folder = playlist_folder(OUTPUT, job["title"], job["playlist"])
        else:
            folder = OUTPUT / job["title"] if job["tracks"] else OUTPUT
        job["folder"] = str(folder)
        with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", delete=False) as file:
            json.dump(job, file)
        try:
            subprocess.Popen([sys.executable, str(Path(__file__).resolve()), "--worker", file.name],
                             cwd=BASE, creationflags=subprocess.CREATE_NEW_CONSOLE)
        except OSError:
            Path(file.name).unlink()
            raise
        respond({"status": "ok", "count": len(job.get("tracks") or job.get("selectedIds") or [None]), "folder": str(folder)})
    except Exception as error:
        respond({"status": "error", "error": str(error)[:2000]})


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--worker":
        job_file = Path(sys.argv[2])
        try:
            job = json.loads(job_file.read_text(encoding="utf-8"))
        finally:
            job_file.unlink()
        try:
            extract(job)
        except Exception as error:
            print(f"Extraction failed: {error}. Temporary files cleaned; existing downloads preserved.", file=sys.stderr)
            input("Press Enter to close...")
            sys.exit(1)
        input("Press Enter to close...")
    else:
        serve()

