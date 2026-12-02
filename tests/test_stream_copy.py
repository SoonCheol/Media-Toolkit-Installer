import hashlib
import json
import os
from pathlib import Path
import shutil
import statistics
import subprocess
import tempfile
import time
import unittest
from unittest.mock import patch
from test_hosts import music, url
from media_info import stream_codec, audio_duration


class CopyFallbackTests(unittest.TestCase):
    def test_failed_copy_retries_original_encoding(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            calls = []
            def stage(label, args, **kwargs):
                if '--print-to-file' in args:
                    source = Path(args[args.index('-o') + 1]).parent / 'source.m4a'
                    source.write_bytes(b'fixture')
                    source.with_name('source.txt').write_text(str(source), encoding='utf-8')
                    return
                calls.append(args)
                output = Path(args[-1])
                if args[args.index('-c:a') + 1] == 'copy':
                    output.write_bytes(b'partial')
                    raise RuntimeError('simulated copy failure')
                self.assertFalse(output.exists())
                output.write_bytes(b'encoded')
            with patch.object(music, 'stage', side_effect=stage), patch.object(music, 'stream_codec', return_value='aac'):
                self.assertEqual(music.extract_audio({'quality':'m4a','cover':False,'title':'track'}, url, folder), 1)
            self.assertEqual([a[a.index('-c:a')+1] for a in calls], ['copy','aac'])
            self.assertEqual((folder/'track.m4a').read_bytes(), b'encoded')


@unittest.skipUnless(os.environ.get('MT_FFMPEG_BIN'), 'Set MT_FFMPEG_BIN for real FFmpeg tests')
class RealCopyTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.folder = Path(self.temp.name)
        self.bin = Path(os.environ['MT_FFMPEG_BIN'])
        self.ffmpeg = str(self.bin/'ffmpeg.exe')
        self.ffprobe = self.bin/'ffprobe.exe'

    def ff(self, *args):
        return subprocess.run([self.ffmpeg, '-v','error','-nostdin','-y',*map(str,args)], capture_output=True, check=True)

    def fixture(self, codec, duration=5):
        source = self.folder / ('input.m4a' if codec == 'aac' else 'input.webm')
        self.ff('-f','lavfi','-i',f'sine=frequency=440:duration={duration}','-c:a',codec,source)
        return source

    def extract(self, source, job, cover=None):
        old_stage = music.stage
        commands = []
        def stage(label, args, **kwargs):
            if '--print-to-file' in args:
                work = Path(args[args.index('-o')+1]).parent
                target = work / ('source'+source.suffix)
                shutil.copyfile(source,target)
                (work/'source.txt').write_text(str(target),encoding='utf-8')
                if cover: shutil.copyfile(cover,work/'source.jpg')
            else:
                commands.append(args)
                old_stage(label,args,**kwargs)
        with patch.object(music,'BIN',self.bin),patch.object(music,'stage',side_effect=stage):
            music.extract_audio(job,url,self.folder)
        return commands

    def packet_hashes(self, file, selector):
        run = subprocess.run([str(self.ffprobe),'-v','error','-select_streams',selector,'-show_packets','-show_entries','packet=data_hash','-show_data_hash','sha256','-of','json',str(file)], capture_output=True,text=True,check=True)
        return [p['data_hash'] for p in json.loads(run.stdout)['packets']]

    def test_complete_aac_copied_without_packet_changes(self):
        source=self.fixture('aac')
        commands=self.extract(source,{'quality':'m4a','cover':False,'title':'whole'})
        self.assertEqual(commands[0][commands[0].index('-c:a')+1],'copy')
        output=self.folder/'whole.m4a'
        self.assertEqual(self.packet_hashes(source,'a:0'), self.packet_hashes(output,'a:0'))
        self.assertAlmostEqual(audio_duration(source,self.ffprobe),audio_duration(output,self.ffprobe),places=2)
        print('PASS: AAC packet hashes preserved')

    def test_opus_transcodes_and_aac_split_keeps_boundaries(self):
        source=self.fixture('libopus')
        commands=self.extract(source,{'quality':'m4a','cover':False,'title':'converted'})
        self.assertEqual(commands[0][commands[0].index('-c:a')+1],'aac')
        self.assertEqual(stream_codec(self.folder/'converted.m4a',self.ffprobe,'a:0'),'aac')
        source=self.fixture('aac')
        commands=self.extract(source,{'quality':'m4a','cover':False,'title':'split','tracks':[(0,'first'),(2,'second')]})
        self.assertTrue(all(a[a.index('-c:a')+1]=='aac' for a in commands))
        for name, duration in [('01. first.m4a',2),('02. second.m4a',3)]:
            self.assertAlmostEqual(audio_duration(self.folder/name,self.ffprobe),duration,delta=0.06)
        print('PASS: non-AAC conversion and AAC split accuracy')

    def test_mjpeg_cover_copied_without_packet_changes(self):
        source=self.fixture('aac')
        cover=self.folder/'cover.jpg'
        self.ff('-f','lavfi','-i','color=c=blue:s=128x128','-frames:v','1','-update','1',cover)
        commands=self.extract(source,{'quality':'mp3-192','cover':True,'title':'art'},cover)
        self.assertEqual(commands[0][commands[0].index('-c:v')+1],'copy')
        self.assertEqual(self.packet_hashes(cover,'v:0'),self.packet_hashes(self.folder/'art.mp3','v:0'))
        print('PASS: MP3 album art JPEG packets preserved')

    def test_measure_aac_copy_against_reencode(self):
        source=self.fixture('aac',60)
        samples={'copy':[],'aac':[]}
        for i in range(3):
            for codec in (('aac','copy') if i%2 else ('copy','aac')):
                out=self.folder/f'benchmark-{codec}.m4a'
                args=['-i',source,'-map','0:a:0','-c:a',codec]
                if codec=='aac': args+=['-b:a','192k']
                start=time.perf_counter()
                self.ff(*args,out)
                samples[codec].append(time.perf_counter()-start)
                self.assertTrue(out.stat().st_size)
        baseline=statistics.median(samples['aac'])
        copied=statistics.median(samples['copy'])
        print(f'BENCH AAC 60s: encode={baseline:.3f}s copy={copied:.3f}s ratio={baseline/copied:.2f}x (median of 3)')
