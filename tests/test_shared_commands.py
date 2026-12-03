import importlib.util

from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch, Mock
import test_hosts as helpers
from test_hosts import music, video, url, pl


def load_downloader():
    spec = importlib.util.spec_from_file_location('video_downloader', Path(__file__).resolve().parents[1] / 'app/hosts/video/downloader.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class SharedCommandTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.bin = self.root / 'runtime' / 'bin'
        self.bin.mkdir(parents=True)

    def test_playlist_commands_use_shared_executable(self):
        helper = helpers.Tests()
        helper.setUp()
        self.addCleanup(helper.doCleanups)
        for module, payload in [(music, {'url': pl, 'playlist': True, 'listOnly': True}), (video, {'url': pl, 'type': 'list'})]:
            with patch.object(module, 'BIN', self.bin):
                response, run, _, _ = helper.call(module, payload)
                self.assertIn(response['status'], ('success', 'ok'))
                self.assertEqual(run.call_args.args[0][0], str(self.bin / 'yt-dlp.exe'))

    def test_video_worker_uses_shared_bin(self):
        module = load_downloader()
        with patch.object(module, 'BIN', self.bin), patch.object(module.subprocess, 'run', return_value=Mock(returncode=0)) as run:
            self.assertEqual(module.download([url], '1080', self.root), 0)
            args = run.call_args.args[0]
            self.assertEqual(args[0], str(self.bin / 'yt-dlp.exe'))
            self.assertEqual(args[args.index('--ffmpeg-location') + 1], str(self.bin))

    def test_music_worker_uses_shared_bin(self):
        def stage(label, args, **kwargs):
            calls.append(args)
            if '--print-to-file' in args:
                source = Path(args[args.index('-o') + 1]).parent / 'source.wav'
                source.write_bytes(b'test')
                source.with_name('source.txt').write_text(str(source), encoding='utf-8')
            else:
                Path(args[-1]).write_bytes(b'encoded')
        calls = []
        with patch.object(music, 'BIN', self.bin), patch.object(music, 'stage', side_effect=stage), patch.object(music, 'audio_bitrate', return_value=98000):
            self.assertEqual(music.extract_audio({'quality': 'mp3-320', 'cover': False, 'title': 'track'}, url, self.root), 1)
        self.assertEqual(calls[0][0], str(self.bin / 'yt-dlp.exe'))
        self.assertEqual(calls[0][calls[0].index('--ffmpeg-location') + 1], str(self.bin))
        self.assertEqual(calls[1][0], str(self.bin / 'ffmpeg.exe'))
        self.assertEqual((self.root / 'track.mp3').read_bytes(), b'encoded')
