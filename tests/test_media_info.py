import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import Mock, patch
from test_hosts import music, url
from test_shared_commands import load_downloader
from media_info import audio_duration, validate_boundaries


class MediaInfoTests(unittest.TestCase):
    def test_audio_stream_duration_preferred(self):
        result = Mock(stdout=json.dumps({'streams': [{'duration': '8.25'}], 'format': {'duration': '10'}}))
        with patch('media_info.subprocess.run', return_value=result) as run:
            self.assertEqual(audio_duration('source', 'ffprobe'), 8.25)
            self.assertIn('a:0', run.call_args.args[0])

    def test_container_fallback_and_missing_duration(self):
        result = Mock(stdout=json.dumps({'streams': [{}], 'format': {'duration': '5.0'}}))
        with patch('media_info.subprocess.run', return_value=result):
            self.assertEqual(audio_duration('source', 'ffprobe'), 5.0)
            for data in ({'streams': [], 'format': {'duration': '5'}}, {'streams': [{'duration': 'NaN'}]}, {'streams': [{'duration': '0'}]}):
                result.stdout = json.dumps(data)
                with self.assertRaises(ValueError):
                    audio_duration('source', 'ffprobe')

    def test_boundary_validation(self):
        validate_boundaries([(0, 'a'), (4, 'b')], 4.01)
        for tracks in ([(4, 'a')], [(5, 'a')], [(-1, 'a')], [(2, 'a'), (2, 'b')], [(3, 'a'), (2, 'b')]):
            with self.assertRaises(ValueError):
                validate_boundaries(tracks, 4.0)

    def test_bad_boundary_aborts_before_encoding(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            existing = folder / '01. first.wav'
            existing.write_bytes(b'old')
            def stage(label, args, **kwargs):
                source = Path(args[args.index('-o') + 1]).parent / 'source.wav'
                source.write_bytes(b'fixture')
                source.with_name('source.txt').write_text(str(source), encoding='utf-8')
            job = {'quality': 'wav', 'cover': False, 'title': 't', 'tracks': [(0, 'first'), (4, 'second')]}
            with patch.object(music, 'stage', side_effect=stage) as run, patch.object(music, 'audio_duration', return_value=4.0):
                with self.assertRaises(ValueError):
                    music.extract_audio(job, url, folder)
                self.assertEqual(run.call_count, 1)
            self.assertEqual(existing.read_bytes(), b'old')
            self.assertEqual(list(folder.iterdir()), [existing])

    def test_video_options(self):
        module = load_downloader()
        for quality in ('best', '1080', '720'):
            args = module.format_options(quality)
            fmt = args[args.index('-f') + 1]
            self.assertNotIn('vcodec^=avc', fmt)
            self.assertTrue(args[args.index('-S') + 1].startswith('res,'))
            self.assertIn('--format-sort-force', args)
            self.assertIn('--no-post-overwrites', args)
            self.assertEqual(args[args.index('--remux-video') + 1], 'mp4')
            if quality != 'best':
                self.assertEqual(fmt.count(f'[height<={quality}]'), 3)
        with self.assertRaises(ValueError):
            module.format_options('999')


@unittest.skipUnless(os.environ.get('MT_FFMPEG_BIN'), 'Set MT_FFMPEG_BIN for real FFmpeg tests')
class RealMediaTests(unittest.TestCase):
    def test_exact_split_and_existing_file_preservation(self):
        bin_dir = Path(os.environ['MT_FFMPEG_BIN'])
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            fixture = folder / 'fixture.wav'
            subprocess.run([str(bin_dir / 'ffmpeg.exe'), '-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'sine=frequency=440:duration=5', str(fixture)], check=True)
            original_stage = music.stage
            def stage(label, args, **kwargs):
                if '--print-to-file' in args:
                    source = Path(args[args.index('-o') + 1]).parent / 'source.wav'
                    shutil.copyfile(fixture, source)
                    source.with_name('source.txt').write_text(str(source), encoding='utf-8')
                else:
                    return original_stage(label, args, **kwargs)
            existing = folder / '01. first.wav'
            existing.write_bytes(b'old')
            job = {'quality': 'wav', 'cover': False, 'title': 't', 'tracks': [(0, 'first'), (2, 'second')]}
            with patch.object(music, 'BIN', bin_dir), patch.object(music, 'stage', side_effect=stage):
                self.assertEqual(music.extract_audio(job, url, folder), 2)
            self.assertEqual(existing.read_bytes(), b'old')
            self.assertAlmostEqual(audio_duration(folder / '01. first (1).wav', bin_dir / 'ffprobe.exe'), 2, places=3)
            self.assertAlmostEqual(audio_duration(folder / '02. second.wav', bin_dir / 'ffprobe.exe'), 3, places=3)

    def test_vp9_av1_mp4_mux_and_decode(self):
        bin_dir = Path(os.environ['MT_FFMPEG_BIN'])
        with tempfile.TemporaryDirectory() as temp:
            for encoder, codec in [('libvpx-vp9', 'vp9'), ('libaom-av1', 'av1')]:
                source = Path(temp) / f'{codec}.webm'
                output = Path(temp) / f'{codec}.mp4'
                ffmpeg = str(bin_dir / 'ffmpeg.exe')
                subprocess.run([ffmpeg, '-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'color=size=64x64:rate=5:duration=1', '-c:v', encoder, '-threads', '1', str(source)], check=True)
                subprocess.run([ffmpeg, '-hide_banner', '-loglevel', 'error', '-y', '-i', str(source), '-f', 'lavfi', '-i', 'sine=frequency=440:duration=1', '-c:v', 'copy', '-c:a', 'aac', '-shortest', str(output)], check=True)
                result = subprocess.run([str(bin_dir / 'ffprobe.exe'), '-v', 'error', '-show_entries', 'stream=codec_name', '-of', 'json', str(output)], capture_output=True, text=True, check=True)
                self.assertEqual([s['codec_name'] for s in json.loads(result.stdout)['streams']], [codec, 'aac'])
                subprocess.run([ffmpeg, '-v', 'error', '-i', str(output), '-f', 'null', '-'], check=True)


class BitrateTests(unittest.TestCase):
    def test_supported_mp3_rate_does_not_exceed_source_or_cap(self):
        for bps,cap,expected in [(98000,320,96),(128000,320,128),(256000,192,192),(256000,320,256),(98000,128,96),(31000,320,24)]:
            self.assertEqual(music.mp3_target(bps,cap),expected)
        with self.assertRaises(ValueError):
            music.mp3_target(7000,320)

    def test_vbr_packet_average_excludes_container(self):
        from media_info import audio_bitrate
        responses = [Mock(stdout=json.dumps({'streams':[{}]})), Mock(stdout=json.dumps({'streams':[{'duration':'2'}]})), Mock(stdout=json.dumps({'packets':[{'size':'12000'},{'size':'12500'}]}))]
        with patch('media_info.subprocess.run',side_effect=responses):
            self.assertEqual(audio_bitrate('source','ffprobe'),98000)

    def test_aac_selection_and_conversion_cap(self):
        self.assertIn('acodec^=mp4a',music.audio_format('m4a'))
        self.assertEqual(music.audio_format('original'),'bestaudio')
        self.assertEqual(music.encoding_args('m4a',98000)[3],'98k')
