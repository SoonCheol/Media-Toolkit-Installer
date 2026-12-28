"""Probe actual audio duration and reject invalid split boundaries."""
import json
import math
import subprocess


def audio_duration(source, ffprobe):
    result = subprocess.run([
        str(ffprobe), "-v", "error", "-select_streams", "a:0",
        "-show_entries", "stream=duration:format=duration", "-of", "json", str(source),
    ], capture_output=True, encoding="utf-8", errors="replace", check=True, timeout=30)
    info = json.loads(result.stdout)
    streams = info.get("streams") or []
    if not streams:
        raise ValueError("Downloaded source has no audio stream")
    for value in (streams[0].get("duration"), (info.get("format") or {}).get("duration")):
        try:
            duration = float(value)
        except (TypeError, ValueError):
            continue
        if math.isfinite(duration) and duration > 0:
            return duration
    raise ValueError("Cannot determine source audio duration; cannot split safely")


def validate_boundaries(tracks, duration):
    previous = -1
    for start, _ in tracks:
        if type(start) is not int or start <= previous or start < 0 or start >= duration:
            raise ValueError(f"Invalid track boundary: {start}s (source duration {duration:.3f}s)")
        previous = start

def stream_codec(source, ffprobe, selector):
    """Return the detected codec, or an empty string if probing fails."""
    try:
        result = subprocess.run([
            str(ffprobe), "-v", "error", "-select_streams", selector,
            "-show_entries", "stream=codec_name", "-of", "json", str(source),
        ], capture_output=True, encoding="utf-8", errors="replace", check=True, timeout=30)
        streams = json.loads(result.stdout).get("streams") or []
        return streams[0].get("codec_name", "") if streams else ""
    except (OSError, subprocess.SubprocessError, ValueError, TypeError, AttributeError):
        return ""

def audio_bitrate(source, ffprobe):
    """Audio stream average bps, excluding container/video overhead when VBR has no bitrate."""
    try:
        result = subprocess.run([
            str(ffprobe), "-v", "error", "-select_streams", "a:0",
            "-show_entries", "stream=bit_rate", "-of", "json", str(source),
        ], capture_output=True, encoding="utf-8", errors="replace", check=True, timeout=30)
        streams = json.loads(result.stdout).get("streams") or []
        if not streams:
            raise ValueError("Downloaded source has no audio stream")
        try:
            bitrate = float(streams[0].get("bit_rate"))
        except (TypeError, ValueError):
            bitrate = 0
        if math.isfinite(bitrate) and bitrate > 0:
            return int(bitrate)
        duration = audio_duration(source, ffprobe)
        result = subprocess.run([
            str(ffprobe), "-v", "error", "-select_streams", "a:0",
            "-show_packets", "-show_entries", "packet=size", "-of", "json", str(source),
        ], capture_output=True, encoding="utf-8", errors="replace", check=True, timeout=120)
        sizes = sum(int(packet["size"]) for packet in json.loads(result.stdout).get("packets", []))
        if sizes > 0:
            return int(sizes * 8 / duration)
    except (OSError, subprocess.SubprocessError, ValueError, TypeError, KeyError):
        pass
    raise ValueError("Cannot determine source audio bitrate; choose Original instead of forcing a bitrate")
