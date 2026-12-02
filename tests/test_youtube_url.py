import json
from pathlib import Path
import unittest
import test_hosts as helpers
from test_hosts import music, video
from native import parse_media_url

FIXTURES = json.loads(Path(__file__).with_name('youtube_url_fixtures.json').read_text(encoding='utf-8'))


class YouTubeURLTests(unittest.TestCase):
    def test_shared_fixtures(self):
        for case in FIXTURES:
            with self.subTest(value=case['input']):
                if case['expected'] is None:
                    with self.assertRaises(ValueError):
                        parse_media_url(case['input'])
                else:
                    self.assertEqual(parse_media_url(case['input']), case['expected'])

    def test_hosts_use_canonical_targets(self):
        helper = helpers.Tests()
        helper.setUp()
        self.addCleanup(helper.doCleanups)
        for case in FIXTURES:
            expected = case['expected']
            if not expected:
                continue
            if expected['videoId']:
                job = music.prepare({'url': case['input'], 'title': 'track'})
                self.assertEqual(job['url'], expected['videoUrl'])
                response, _, popen, _ = helper.call(video, {'url': case['input'], 'type': 'single'})
                self.assertEqual(response['status'], 'success')
                self.assertEqual(popen.call_args.args[0][-3], expected['videoUrl'])
            if expected['playlistId']:
                job = music.prepare({'url': case['input'], 'playlist': True})
                self.assertEqual(job['url'], expected['playlistUrl'])
                response, run, _, _ = helper.call(video, {'url': case['input'], 'type': 'list'})
                self.assertEqual(response['status'], 'success')
                self.assertEqual(run.call_args.args[0][-1], expected['playlistUrl'])

    def test_playlist_only_is_not_single_video(self):
        value = 'https://www.youtube.com/playlist?list=PLexample'
        with self.assertRaises(ValueError):
            music.prepare({'url': value})
        helper = helpers.Tests()
        helper.setUp()
        self.addCleanup(helper.doCleanups)
        response, _, popen, _ = helper.call(video, {'url': value, 'type': 'single'})
        self.assertEqual(response['status'], 'error')
        popen.assert_not_called()
