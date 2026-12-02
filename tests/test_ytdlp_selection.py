"""Offline selection checks with real yt-dlp. No media URLs are contacted."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from test_shared_commands import load_downloader


@unittest.skipUnless(os.environ.get('MT_FFMPEG_BIN'), 'Set MT_FFMPEG_BIN for real yt-dlp tests')
class RealYtDlpTests(unittest.TestCase):
    def test_resolution_before_codec(self):
        executable = Path(os.environ['MT_FFMPEG_BIN']) / 'yt-dlp.exe'
        if not executable.is_file():
            self.skipTest('yt-dlp fixture executable is missing')
        module = load_downloader()
        with tempfile.TemporaryDirectory() as temp:
            for top in ('vp9', 'av01.0.12M.08'):
                formats = [
                    {'format_id': 'avc1080', 'url': 'https://example.invalid/1080.mp4', 'ext': 'mp4', 'height': 1080, 'width': 1920, 'vcodec': 'avc1.640028', 'acodec': 'none', 'tbr': 4000},
                    {'format_id': 'avc720', 'url': 'https://example.invalid/720.mp4', 'ext': 'mp4', 'height': 720, 'width': 1280, 'vcodec': 'avc1.64001f', 'acodec': 'none', 'tbr': 2000},
                    {'format_id': 'top2160', 'url': 'https://example.invalid/2160.webm', 'ext': 'webm' if top == 'vp9' else 'mp4', 'height': 2160, 'width': 3840, 'vcodec': top, 'acodec': 'none', 'tbr': 8000},
                    {'format_id': 'aac', 'url': 'https://example.invalid/audio.m4a', 'ext': 'm4a', 'vcodec': 'none', 'acodec': 'mp4a.40.2', 'abr': 128},
                ]
                info = Path(temp) / 'fixture.json'
                info.write_text(json.dumps({'id': 'fixture', 'title': 'fixture', 'formats': formats, 'extractor': 'generic', 'extractor_key': 'Generic'}), encoding='utf-8')
                for quality, expected in [('best', 'top2160+aac'), ('1080', 'avc1080+aac'), ('720', 'avc720+aac')]:
                    result = subprocess.run([str(executable), '--ignore-config', '--simulate', '--no-warnings', '--print', 'format_id', '--load-info-json', str(info), *module.format_options(quality)], capture_output=True, text=True, check=True, timeout=30)
                    self.assertEqual(result.stdout.strip(), expected)
                    print(f'PASS: {top} {quality} -> {expected}')
