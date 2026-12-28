import io, json, sys, tempfile, unittest, importlib.util, subprocess
from pathlib import Path
from unittest.mock import patch, Mock
root=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root/'app/hosts'))
from native import read_message, write_message, MAX_MESSAGE

def load(name):
    s=importlib.util.spec_from_file_location(name,root/f'app/hosts/{name}/Host.py')
    m=importlib.util.module_from_spec(s); s.loader.exec_module(m); return m
music,video=load('music'),load('video')
url='https://www.youtube.com/watch?v=abcdefghijk'
pl='https://www.youtube.com/playlist?list=PLexample'
entries=[{'id':'abcdefghijk','title':'한글 곡'},{'id':'invalid','title':'invalid'}]

class Tests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory(); self.addCleanup(self.tmp.cleanup)
        self.root=Path(self.tmp.name)
    def call(self,m,payload=None,raw=None):
        inp=io.BytesIO(); out=io.BytesIO()
        if raw is None: write_message(payload,inp); inp.seek(0)
        else: inp=io.BytesIO(raw)
        result=Mock(stdout=json.dumps({'title':'테스트 목록','entries':entries}))
        with patch.object(sys,'stdin',Mock(buffer=inp)),patch.object(sys,'stdout',Mock(buffer=out)),patch.object(m,'OUTPUT',self.root/'out'),patch.object(subprocess,'CREATE_NEW_CONSOLE',16,create=True),patch.object(subprocess,'run',return_value=result) as run,patch.object(subprocess,'Popen') as popen:
            if m is video:
                with patch.object(video,'LOG',self.root/'logs'/'host.log'): video.main()
            else: music.serve()
            job=None
            if m is music and popen.called:
                path=Path(popen.call_args.args[0][-1]); job=json.loads(path.read_text()); path.unlink()
            out.seek(0); response=read_message(out); self.assertEqual(out.read(),b'')
            return response,run,popen,job
    def test_music_progress_on_legacy_windows_stdout(self):
        raw = io.BytesIO()
        with io.TextIOWrapper(raw, encoding='cp1252', errors='strict') as stream:
            with patch.object(sys, 'stdout', stream), patch.object(sys, 'stderr', stream), patch.object(subprocess, 'run') as run:
                music.stage('한글 제목 🎵', ['ffmpeg'])
                run.assert_called_once_with(['ffmpeg'], check=True)
                self.assertIn(b'\\ud55c', raw.getvalue())
                # UTF-8 worker output should retain all characters, not escape them.
                music.configure_worker_stdio()
                music.log('한글 제목 🎵')
                self.assertIn('한글 제목 🎵'.encode('utf-8'), raw.getvalue())

    def test_music_single_formats(self):
        for quality in music.FORMATS:
            r,run,p,job=self.call(music,{'url':url,'title':'곡','split':False,'tracks':[['00:00','곡']],'quality':quality,'cover':True})
            self.assertEqual(r['status'],'ok'); self.assertEqual(r['count'],1); self.assertEqual(job['tracks'],[]); self.assertEqual(job['quality'],quality); self.assertTrue(job['cover']); p.assert_called_once(); run.assert_not_called()
    def test_music_default_original(self):
        r,_,_,job=self.call(music,{'url':url,'title':'default'})
        self.assertEqual(r['status'],'ok'); self.assertEqual(job['quality'],'original')
    def test_music_split(self):
        r,_,p,j=self.call(music,{'url':url,'title':'앨범','split':True,'tracks':[['00:00','곡 1'],['03:15','곡 2']]})
        self.assertEqual(r['count'],2); self.assertEqual(j['tracks'],[[0,'곡 1'],[195,'곡 2']]); p.assert_called_once()
    def test_music_list(self):
        r,run,p,_=self.call(music,{'url':pl,'playlist':True,'listOnly':True})
        self.assertEqual(r,{'status':'ok','entries':entries[:1],'playlistTitle':'테스트 목록'}); run.assert_called_once(); p.assert_not_called()
    def test_music_selected(self):
        r,_,p,j=self.call(music,{'url':pl,'playlist':True,'selectedIds':['abcdefghijk'],'playlistTitle':'앨범','titles':{'abcdefghijk':'곡'},'quality':'m4a','cover':False})
        self.assertEqual(r['status'],'ok'); self.assertEqual(j['titles'],{'abcdefghijk':'곡'}); self.assertTrue(Path(r['folder']).is_dir()); p.assert_called_once()
    def test_video_single(self):
        for q in ('best','1080','720'):
            r,run,p,_=self.call(video,{'url':url,'type':'single','quality':q})
            self.assertEqual(r['status'],'success'); self.assertEqual(p.call_args.args[0][-3:],[url,'single',q]); run.assert_not_called()
    def test_video_list(self):
        r,run,p,_=self.call(video,{'url':pl,'type':'list'})
        self.assertEqual(r,{'status':'success','entries':entries[:1],'playlistTitle':'테스트 목록'}); run.assert_called_once(); p.assert_not_called()
    def test_video_selected(self):
        r,_,p,_=self.call(video,{'url':pl,'type':'selected','selectedIds':['abcdefghijk'],'quality':'1080','playlistTitle':'앨범'})
        self.assertEqual(r['status'],'success'); self.assertEqual(p.call_args.args[0][-4:],['--selected','1080',r['path'],'abcdefghijk'])
    def test_invalid(self):
        for m in (music,video):
            for payload in ({'url':[]},{'url':url,'quality':[]},{'url':'https://www.youtube.com.evil.test/'},{'url':pl,'playlist':True,'type':'selected','selectedIds':['bad']}):
                r,run,p,_=self.call(m,payload); self.assertEqual(r['status'],'error'); run.assert_not_called(); p.assert_not_called()
            for raw in (b'\x01', (MAX_MESSAGE+1).to_bytes(4,'little'), b'\x02\0\0\0[]'):
                r,run,p,_=self.call(m,raw=raw); self.assertEqual(r['status'],'error'); run.assert_not_called(); p.assert_not_called()
    def test_log_rotation_privacy(self):
        path=self.root/'logs'/'host.log'; path.parent.mkdir(); path.write_text('x'*(256*1024),encoding='utf-8')
        r,_,_,_=self.call(video,{'url':url,'type':'single','quality':'best'})
        self.assertEqual(r['status'],'success'); self.assertTrue(path.with_suffix('.log.1').is_file()); self.assertLess(path.stat().st_size,256*1024)
        self.assertNotIn(url,path.read_text()); self.assertIn('RUN: single',path.read_text())
    def test_preserve_existing_file(self):
        from paths import publish
        folder=self.root/'target'; folder.mkdir(); original=folder/'a.mp3'; original.write_bytes(b'old'); source=self.root/'a.mp3'; source.write_bytes(b'new'); publish(source,folder)
        self.assertEqual(original.read_bytes(),b'old'); self.assertEqual((folder/'a (1).mp3').read_bytes(),b'new')

if __name__=='__main__': unittest.main(verbosity=2)
