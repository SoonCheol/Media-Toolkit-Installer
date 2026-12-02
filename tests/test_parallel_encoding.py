import hashlib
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
from media_info import audio_duration


class ParallelFailureTests(unittest.TestCase):
    def test_failure_does_not_publish_partial_batch(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            existing = folder/'01. first.wav'
            existing.write_bytes(b'old')
            def stage(label, args, **kwargs):
                if '--print-to-file' in args:
                    source = Path(args[args.index('-o')+1]).parent/'source.wav'
                    source.write_bytes(b'fixture')
                    source.with_name('source.txt').write_text(str(source), encoding='utf-8')
                    return
                output=Path(args[-1])
                output.write_bytes(b'partial')
                if 'second' in output.name:
                    raise RuntimeError('encoder failure')
            job={'quality':'wav','cover':False,'title':'test','tracks':[(0,'first'),(2,'second')]}
            with patch.object(music,'stage',side_effect=stage), patch.object(music,'audio_duration',return_value=4.0), patch.object(music.os,'cpu_count',return_value=8):
                with self.assertRaises(RuntimeError):
                    music.extract_audio(job,url,folder)
            self.assertEqual(list(folder.iterdir()),[existing])
            self.assertEqual(existing.read_bytes(),b'old')


@unittest.skipUnless(os.environ.get('MT_FFMPEG_BIN'), 'Set MT_FFMPEG_BIN for real FFmpeg tests')
class RealParallelTests(unittest.TestCase):
    def test_same_output_and_measure_parallel(self):
        bin_dir=Path(os.environ['MT_FFMPEG_BIN'])
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp)
            fixture=root/'fixture.wav'
            subprocess.run([str(bin_dir/'ffmpeg.exe'),'-v','error','-y','-f','lavfi','-i','sine=frequency=440:duration=60','-ac','2',str(fixture)],check=True)
            original_stage=music.stage
            def stage(label,args,**kwargs):
                if '--print-to-file' in args:
                    source=Path(args[args.index('-o')+1]).parent/'source.wav'
                    shutil.copyfile(fixture,source)
                    source.with_name('source.txt').write_text(str(source),encoding='utf-8')
                else:
                    original_stage(label,args,**kwargs)
            job={'quality':'mp3-320','cover':False,'title':'fixture','tracks':[(i*15,f'track{i}') for i in range(4)]}
            samples={1:[],2:[],4:[]}
            hashes=None
            for repeat in range(3):
                for workers in ((1,2,4) if repeat%2==0 else (4,2,1)):
                    out=root/f'run-{workers}-{repeat}'
                    out.mkdir()
                    with patch.object(music,'BIN',bin_dir),patch.object(music,'stage',side_effect=stage),patch.object(music.os,'cpu_count',return_value=workers*2):
                        start=time.perf_counter()
                        self.assertEqual(music.extract_audio(job,url,out),4)
                        samples[workers].append(time.perf_counter()-start)
                    files=sorted(out.glob('*.mp3'))
                    self.assertEqual(len(files),4)
                    current=[hashlib.sha256(f.read_bytes()).hexdigest() for f in files]
                    if hashes is None: hashes=current
                    self.assertEqual(current,hashes)
                    for f in files:
                        self.assertAlmostEqual(audio_duration(f,bin_dir/'ffprobe.exe'),15,delta=0.12)
            print('BENCH MP3 4x15s: '+', '.join(f'{n} worker(s)={statistics.median(v):.3f}s' for n,v in samples.items())+'; all output SHA256 identical')
